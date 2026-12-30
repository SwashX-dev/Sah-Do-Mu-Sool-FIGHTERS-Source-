extends Node
## Persistent relationships and transient signed presence. A request token
## identifies one friendship. Removing it also invalidates old accepts and invites.
const Store := preload("res://Scripts/social/friend_store.gd")
const Wire := preload("res://Scripts/social/friend_wire.gd")
const Transport := preload("res://Scripts/social/friend_transport.gd")
const Box := preload("res://Networking/crypto_box.gd")
const KeyWork := preload("res://Networking/key_work.gd")
const Proto := preload("res://Networking/protocol.gd")
const Policy := preload("res://Scripts/social/chat_policy.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const ZERO := "00000000000000000000000000000000"
const BEAT_MS := 14000
const STALE_MS := 40000
const STATES := {"online":"Online", "menu":"Main Menu", "training":"In Training", "story":"In Story Mode",
	"team":"In Cooperative Story Mode", "trials":"In Grandmaster Trials", "endless":"In Endless Dojo",
	"lobby":"In a Multiplayer Lobby", "match":"In a Match", "dnd":"Do Not Disturb", "invisible":"Invisible"}
const MODES := {"match":"Private match", "minigames":"Minigames", "lounge":"The Velvet Lounge",
	"story":"Co-op Story", "trials":"Co-op Grandmaster Trials", "endless":"Co-op Endless Dojo"}
const INVITE_SECONDS := 90
const CACHE_AGE := 7 * 86400

signal changed()
signal notice(text: String, error: bool)
signal invitation(id: String)
signal join_confirmed(code: String)

var _store := Store.new()
var _loader: RefCounted # Thread, or key_work.gd in builds without threads
var _folder := ""
var _transport: Transport
var _active := false
var _cfg := {}
var _shop: Shop
var _my_profile := {}
var _next_poll := 0
var _session := ""
var _seq := 0
var _presence_stamp := ""
var _sessions := {}
var _due := {}
var _cooldowns := {}
var _room := {}
var _host_visit := ""
var _offers := {}
var _pending := {}
var _dismissed := {}
var live := {}
var invites := {}
var party := {}
var _visits := {}


func start(folder: String, config: Dictionary) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cfg = config
	_folder = folder
	if not KeyWork.has_threads():
		# Reading a file is quick. Only a new identity needs time, and the page makes its key.
		_loader = KeyWork.rsa() if Store.needs_key(folder) else KeyWork.nothing()
	else:
		_loader = Thread.new()
	if _loader is Thread and _loader.start(_store.start.bind(folder)) != OK:
		_loader = null
		_store.error = "Unable to load your friend profile."
	Net.lobby_changed.connect(_room_event)
	Net.state_changed.connect(_room_event)
	Save.profile_changed.connect(_profile_event)


func _exit_tree() -> void:
	if _loader != null:
		_loader.wait_to_finish()
	if _transport != null:
		_transport.close()


func identity() -> String:
	return "" if _loader != null else _store.id


func wire_code() -> String:
	return identity() if option("enabled") and option("room") and option("status") != "invisible" else ""


func friend_code() -> String:
	return Wire.display(identity())


func is_online() -> bool:
	return _active and _transport != null and _transport.online()


func status() -> String:
	if _loader != null:
		return "Preparing friend code…"
	if _store.error != "":
		return _store.error
	if not option("enabled"):
		return "Offline"
	if not is_online():
		return "Connecting to friends…"
	return STATES[option("status")]


func online_count() -> int:
	return live.size()


func invite_count() -> int:
	return invites.size()


func request_count() -> int:
	return entries("incoming").size()


func entries(bucket: String) -> Dictionary:
	if _loader != null or not Store.LIMITS.has(bucket):
		return {}
	return _store.data[bucket]


func option(k: String) -> Variant:
	return Store.OPTIONS[k][0] if _loader != null else _store.data.options[k]


func _save() -> bool:
	if not _store.commit():
		notice.emit(_store.error, true)
		changed.emit()
		return false
	changed.emit()
	return true


func set_option(k: String, v: Variant) -> bool:
	if identity() == "" or not Store.valid_option(k, v):
		return false
	if v == option(k):
		return true
	_store.data.options[k] = v
	if k == "remember" and not v:
		entries("recent").clear()
	if not _save():
		return false
	if k == "enabled":
		_connect_routes()
	if k == "status" or k == "invites" and not v:
		invites.clear()
		_pending.clear()
	if k == "status" and v == "invisible":
		_offers.clear()
		for id: String in entries("friends"):
			if _transport != null:
				_transport.discard(id)
				_seq += 1
				_send(id, entries("friends")[id], {"t":"offline", "session":_session, "seq":_seq})
	if k == "room" and not v or k == "status" and v == "invisible":
		_visits.clear()
		party.clear()
	_presence_stamp = ""
	_next_poll = 0
	changed.emit()
	return true


func _connect_routes() -> void:
	if _transport != null:
		_transport.close()
		_transport = null
	_active = false
	_session = Box.random_hex(16)
	_sessions.clear()
	live.clear()
	invites.clear()
	_offers.clear()
	_pending.clear()
	_visits.clear()
	party.clear()
	if option("enabled") and identity() != "":
		_transport = Transport.new()
		_transport.received.connect(_receive)
		_transport.open(_cfg, _store.key)
	changed.emit()


func _profile_event() -> void:
	_my_profile = {}
	_next_poll = 0


func _room_event(_v: Variant) -> void:
	_next_poll = 0


func _process(_delta: float) -> void:
	if _loader != null:
		if _loader.is_alive():
			return
		var made: Variant = _loader.wait_to_finish()
		if not _loader is Thread:
			_store.start(_folder, made)
		_loader = null
		_connect_routes()
	if _transport == null:
		return
	_transport.poll()
	var now := Time.get_ticks_msec()
	if now < _next_poll:
		return
	_next_poll = now + 400
	_update_party(now)
	_update_room()
	if _active != _transport.online():
		if not _pending.is_empty():
			notice.emit("Connection lost while checking the room.", true)
		_active = not _active
		_due.clear()
		_session = Box.random_hex(16)
		_sessions.clear()
		live.clear()
		invites.clear()
		_offers.clear()
		_pending.clear()
		changed.emit()
	if not _active:
		return
	for id: String in live.keys():
		if now - live[id].seen > STALE_MS:
			_forget(id)
			changed.emit()
	for id: String in invites.keys():
		if remaining(id) == 0:
			invites.erase(id)
			changed.emit()
	for id: String in _offers.keys():
		if _offers[id].until <= _unix():
			_offers.erase(id)
			changed.emit()
		elif now >= _offers[id].retry and not _offers[id].delivered:
			_dispatch_offer(id)
	if not _pending.is_empty() and now > _pending.timeout:
		_pending.clear()
		notice.emit("The host didn’t respond. Check that the room is still open.", true)
		changed.emit()
	if option("status") == "invisible":
		return
	var stamp := str([_profile(), _state(), _room.get("room"), _room.get("slots"), option("join")])
	if stamp != _presence_stamp:
		_presence_stamp = stamp
		for id: String in entries("friends"):
			_due.erase(id)
	for id: String in entries("friends"):
		if now >= _due.get(id, 0):
			_announce(id)
	for id: String in entries("outgoing").keys():
		var rec: Dictionary = entries("outgoing")[id]
		if _unix() - rec.at > CACHE_AGE:
			end(id)
		elif now >= _due.get(id, 0):
			_request_again(id)
	for id: String in entries("incoming").keys():
		if _unix() - entries("incoming")[id].at > CACHE_AGE:
			end(id)


static func _unix() -> int:
	return int(Time.get_unix_time_from_system())


func _allowed(k: String, ms: int) -> bool:
	var now := Time.get_ticks_msec()
	if _cooldowns.get(k, 0) > now:
		return false
	if _cooldowns.size() >= 512:
		_cooldowns.erase(_cooldowns.keys().front())
	_cooldowns[k] = now + ms
	return true


static func clean(p: Dictionary) -> Dictionary:
	var fighter: String = p.get("char", "noel") if Proto.is_id(p.get("char"), 32) else "noel"
	return {"name":Policy.safe_name(p.get("name")), "char":fighter,
		"title":Policy.display(str(p.get("title", "")).left(48), true), "at":_unix()}


func _profile() -> Dictionary:
	if _my_profile.is_empty():
		var fighter := str(Save.equipped().get("char", "noel"))
		if _shop == null:
			_shop = Shop.new()
		var title := _shop.effective_id(fighter, "title", _shop.gear_for(fighter))
		_my_profile = clean({"name":Save.username(), "char":fighter, "title":_shop.item("title", title).get("name", "")})
		_my_profile.erase("at")
	return _my_profile


func profile(id: String) -> Dictionary:
	for list: Dictionary in [live, entries("friends"), entries("incoming"), entries("outgoing"), party, entries("recent"), entries("blocked")]:
		if list.has(id):
			return clean(list[id])
	return clean({})


func _state() -> String:
	if option("status") != "online":
		return option("status")
	if not option("activity"):
		return "online"
	if Net.lobby.has("coop"):
		return "team" if Net.lobby.coop.mode == "story" else Net.lobby.coop.mode
	if App.match_view != null:
		return "training" if App.match_cfg.get("mode") == "training" else "match"
	if Net.minigame_playing:
		return "match"
	if Net.in_room():
		return "lobby"
	match App.current:
		&"menu": return "menu"
		&"training": return "training"
		&"story", &"dojo_hub": return "story"
		&"story_match": return "trials" if App._args.has("boss") else "story"
		&"boss": return "trials"
		&"endless", &"endless_run": return "endless"
	return "online"


func _send(id: String, rec: Dictionary, msg: Dictionary) -> bool:
	msg.token = rec.token
	return is_online() and _transport.send(id, rec.pub, msg)


func blocked(id: String) -> bool:
	return entries("blocked").has(id)


func request(id: String, player: Dictionary = {}) -> String:
	if not Proto.is_hex(id, 20) or id == identity():
		return "Enter another player’s full friend code."
	if identity() == "" or not option("enabled") or option("status") == "invisible":
		return "Go online and turn off Invisible to send a request."
	if blocked(id):
		return "Unblock this player in Privacy first."
	if entries("friends").has(id):
		return "You’re already friends."
	if entries("incoming").has(id):
		return "They sent you a request. Open Requests to respond."
	if entries("outgoing").has(id):
		return "Request already pending."
	for bucket: String in ["outgoing", "friends"]:
		if entries(bucket).size() >= Store.LIMITS[bucket]:
			return "Your friends or pending requests list is full."
	if not _allowed("request", 1200) or not _allowed("ask" + id, 30000):
		return "Please wait before sending another request."
	var rec := clean(player if not player.is_empty() else profile(id))
	rec.merge({"token":Box.random_hex(16), "pub":""})
	entries("outgoing")[id] = rec
	if not _save():
		return _store.error
	_request_again(id)
	return ""


func _request_again(id: String) -> void:
	var rec: Dictionary = entries("outgoing")[id]
	if rec.pub == "":
		_send(id, rec, {"t":"knock"})
	else:
		_send(id, rec, _profile().merged({"t":"ask"}))
	_due[id] = Time.get_ticks_msec() + 20000


func accept(id: String) -> String:
	if not entries("incoming").has(id) or blocked(id):
		return "This request is no longer available."
	if entries("friends").size() >= Store.LIMITS.friends:
		return "Your friends list is full."
	if option("status") == "invisible":
		return "Turn off Invisible to accept a request."
	var rec: Dictionary = entries("incoming")[id]
	entries("friends")[id] = rec
	entries("incoming").erase(id)
	if not _save():
		return _store.error
	_send(id, rec, _profile().merged({"t":"accept"}))
	_announce(id)
	return ""


func _forget(id: String) -> void:
	live.erase(id)
	invites.erase(id)
	_offers.erase(id)
	if _pending.get("id") == id:
		_pending.clear()
		notice.emit("The host is no longer available.", true)


func _remember_closed(id: String, record: Dictionary) -> void:
	var list := entries("closed")
	list.erase(id)
	if list.size() >= Store.LIMITS.closed:
		list.erase(list.keys().front())
	list[id] = {"pub":record.pub, "token":record.token, "at":_unix()}


func end(id: String, block: bool = false, notify_peer: bool = true, player: Dictionary = {}) -> String:
	if not Proto.is_hex(id, 20) or id == identity() or identity() == "":
		return "Invalid player."
	if block:
		if entries("blocked").size() >= Store.LIMITS.blocked and not blocked(id):
			return "Your block list is full."
		entries("blocked")[id] = clean(player) if not player.is_empty() else profile(id)
		entries("recent").erase(id)
	var rec := {}
	for k: String in ["incoming", "outgoing", "friends"]:
		if entries(k).has(id):
			rec = entries(k)[id]
			entries(k).erase(id)
			_remember_closed(id, rec)
	if not _save():
		return _store.error
	if _transport != null:
		_transport.discard(id)
	_forget(id)
	_due.erase(id)
	_sessions.erase(id)
	if notify_peer and not rec.is_empty() and rec.pub != "":
		_send(id, rec, {"t":"end"})
	changed.emit()
	return ""


func unblock(id: String) -> String:
	entries("blocked").erase(id)
	return "" if _save() else _store.error


func _receive(id: String, pub: String, msg: Dictionary) -> void:
	if blocked(id) or not is_online() or id == identity():
		return
	var relation: Dictionary = entries("friends").get(id, {})
	var outgoing: Dictionary = entries("outgoing").get(id, {})
	var incoming: Dictionary = entries("incoming").get(id, {})
	var closed: Dictionary = entries("closed").get(id, {})
	for rec: Dictionary in [relation, outgoing, incoming]:
		if rec.get("pub", "") != "" and rec.pub != pub:
			return
	if msg.t == "end":
		for rec: Dictionary in [relation, outgoing, incoming]:
			if rec.get("token") == msg.token:
				end(id, false, false)
				return
		return
	if option("status") == "invisible":
		return
	if closed.get("token") == msg.token:
		if _allowed("closed" + id, 10000):
			_send(id, {"pub":pub, "token":msg.token}, {"t":"end"})
		return
	match msg.t:
		"knock":
			var known: bool = relation.get("token") == msg.token or incoming.get("token") == msg.token
			if (known or option("requests")) and _allowed("knock" + id, 5000) and _allowed("knock", 400):
				_send(id, {"pub":pub, "token":msg.token}, {"t":"key"})
		"key":
			if outgoing.get("token") == msg.token and _allowed("key" + id, 2000):
				outgoing.pub = pub
				_request_again(id)
		"ask":
			if relation.get("token") == msg.token:
				if _allowed("accept" + id, 5000):
					_send(id, relation, _profile().merged({"t":"accept"}))
				return
			if not option("requests") or not relation.is_empty() or not incoming.is_empty() \
					or entries("incoming").size() >= Store.LIMITS.incoming or not _allowed("incoming" + id, 30000):
				return
			# Simultaneous requests converge on one pending request. Neither
			# direction accepts without an explicit choice in Requests.
			if not outgoing.is_empty():
				if identity() < id:
					return
				entries("outgoing").erase(id)
			incoming = clean(msg).merged({"pub":pub, "token":msg.token})
			entries("incoming")[id] = incoming
			if _save() and option("alerts") and option("status") == "online" and _allowed("alert", 2000):
				notice.emit(Policy.display(incoming.name, true) + " sent a friend request.", false)
		"accept":
			if outgoing.get("token") != msg.token or entries("friends").size() >= Store.LIMITS.friends:
				return
			entries("outgoing").erase(id)
			entries("friends")[id] = clean(msg).merged({"pub":pub, "token":msg.token})
			if _save():
				_announce(id)
				if option("alerts") and option("status") == "online":
					notice.emit(Policy.display(msg.name, true) + " accepted your friend request.", false)
		_:
			if relation.get("token") != msg.token:
				return
			if msg.t in ["presence", "offline"]:
				_receive_presence(id, msg)
			else:
				_receive_invite(id, msg)


func _announce(id: String) -> void:
	if option("status") == "invisible" or not is_online() or not entries("friends").has(id):
		return
	var room := _room if can_offer() and option("join") and option("activity") and option("status") == "online" else {}
	_seq += 1
	var msg := _profile().merged({"t":"presence", "seq":_seq, "session":_session, "version":Content.game_version(),
		"echo":_sessions.get(id, {}).get("id", ZERO), "state":_state(),
		"mode":room.get("mode", "none"), "room":room.get("room", ""), "slots":room.get("slots", 0)})
	if _send(id, entries("friends")[id], msg):
		_due[id] = Time.get_ticks_msec() + BEAT_MS


func _receive_presence(id: String, m: Dictionary) -> void:
	var last: Dictionary = _sessions.get(id, {})
	var fresh: bool = last.get("id") != m.session
	if not fresh and m.seq <= last.seq:
		return
	if m.t == "offline":
		if not fresh:
			_sessions[id].seq = m.seq
			_forget(id)
			changed.emit()
		return
	if m.state not in STATES or m.state == "invisible":
		return
	if m.room != "" and (not Proto.is_hex(m.room, 32) or not MODES.has(m.mode) or m.slots < 1):
		return
	_sessions[id] = {"id":m.session, "seq":m.seq}
	# Require a response to *this* connection's fresh challenge before
	# reporting online. Signed traffic captured before a restart isn't enough.
	if fresh or m.echo != _session:
		if _allowed("echo" + id, 1000):
			_announce(id)
	if m.echo != _session:
		return
	var p := clean(m).merged({"state":m.state, "room":m.room, "mode":m.mode, "slots":m.slots, "version":m.version})
	p.erase("at")
	var different := not live.has(id)
	if not different:
		for k: String in p:
			if live[id].get(k) != p[k]:
				different = true
				break
	p.seen = Time.get_ticks_msec()
	live[id] = p
	if different:
		changed.emit()


# Room codes and invitation capabilities never enter persistent storage.
# Roster codes are hints for starting a request, never proof of friendship.
func _update_party(_now: int) -> void:
	var visits := {}
	var current := {}
	var save_recent := false
	if Net.in_room():
		for p: Dictionary in Net.lobby.get("players", []):
			if p.get("kind") != "human" or not p.get("connected") or p.slot == Net.local_slot():
				continue
			var id: Variant = p.get("friend_code")
			if not Proto.is_hex(id, 20) or id == identity() or not Proto.is_hex(p.get("id"), 16):
				continue
			visits[p.id] = id
			var who := clean(p)
			who.erase("at")
			current[id] = who
			if _visits.get(p.id) != id and option("remember") and not blocked(id):
				var list := entries("recent")
				list.erase(id)
				if list.size() >= Store.LIMITS.recent:
					list.erase(list.keys().front())
				list[id] = clean(p)
				save_recent = true
	_visits = visits
	if current != party:
		party = current
		changed.emit()
	if save_recent:
		_save()


func room_contact(visit: String) -> String:
	return _visits.get(visit, "")


func _withdraw_offers() -> void:
	for id: String in _offers:
		if entries("friends").has(id):
			_send(id, entries("friends")[id], {"t":"withdraw", "nonce":_offers[id].nonce})
	_offers.clear()


func _update_room() -> void:
	var info: Dictionary = Net.room_info() if Net.has_method("room_info") else {}
	var host_visit := ""
	var mode := ""
	var slots := 0
	if info.get("host") and info.get("joinable"):
		host_visit = Net.lobby.players[0].id
		mode = info.mode if info.kind == "coop" else info.kind
		slots = Net.invite_slots()
	if host_visit == "" or slots <= 0 or not MODES.has(mode):
		if not _room.is_empty():
			_host_visit = ""
			_room = {}
			_withdraw_offers()
			changed.emit()
		return
	if _host_visit != host_visit or _room.get("mode") != mode:
		_withdraw_offers()
		_host_visit = host_visit
		_room = {"room":Box.random_hex(16), "mode":mode}
	if _room.get("slots") != slots:
		_room.slots = slots
		for offer: Dictionary in _offers.values():
			offer.delivered = false
			offer.retry = 0
		changed.emit()


func can_offer() -> bool:
	return is_online() and option("status") != "invisible" and not _room.is_empty()


func offered(id: String) -> bool:
	return _offers.has(id)


func delivery_status(id: String) -> String:
	return "Delivered" if _offers.get(id, {}).get("delivered", false) else "Sending…"


func _dispatch_offer(id: String) -> bool:
	# Brokers deliver at most once per publication. Retry until the destination
	# acknowledges the exact nonce. Retries never extend the deadline.
	var rec: Dictionary = _offers[id]
	rec.retry = Time.get_ticks_msec() + 5000
	var msg := _room.merged({"t":"invite", "nonce":rec.nonce, "until":rec.until, "version":Content.game_version()})
	return _send(id, entries("friends")[id], msg)


func remaining(id: String) -> int:
	if not invites.has(id):
		return 0
	var m: Dictionary = invites[id]
	return maxi(0, mini(m.until - _unix(), ceili((m.deadline - Time.get_ticks_msec()) / 1000.0)))


func invite(id: String) -> String:
	_update_room()
	if not can_offer():
		return "Host a room with an open seat to invite friends."
	if blocked(id) or not live.has(id) or not entries("friends").has(id) or live[id].state == "dnd":
		return "Your friend is unavailable."
	if party.has(id):
		return "Your friend is already in this room."
	if live[id].version != Content.game_version():
		return "You need the same game version to play together."
	if offered(id) or not _allowed("offer" + id, 15000):
		return "Wait before inviting them again."
	_offers[id] = _room.merged({"nonce":Box.random_hex(16), "until":_unix() + INVITE_SECONDS, "delivered":false})
	if not _dispatch_offer(id):
		_offers.erase(id)
		return "Couldn’t send this invite. Check your connection."
	changed.emit()
	return ""


func decline(id: String) -> String:
	if not invites.has(id):
		return "This invitation has expired."
	var offer: Dictionary = invites[id]
	invites.erase(id)
	if _pending.get("id") == id:
		_pending = {}
	if entries("friends").has(id):
		_send(id, entries("friends")[id], {"t":"decline", "nonce":offer.nonce})
	changed.emit()
	return ""


func joining() -> bool:
	return not _pending.is_empty()


# Only reached after the user explicitly chooses Accept or Join. A fresh signed
# challenge prevents unsolicited joins, expired invitations and room recycling.
func join(id: String, public_room: bool = false) -> String:
	if joining():
		return "Already checking a room."
	if not is_online() or not live.has(id) or blocked(id) or not entries("friends").has(id):
		return "The host is no longer available."
	if not public_room and remaining(id) <= 0:
		return "This invitation has expired."
	var offer: Dictionary = live[id] if public_room else invites[id]
	if not Proto.is_hex(offer.room, 32) or offer.slots <= 0:
		return "This room is full or no longer open."
	if offer.version != Content.game_version():
		return "You need the same game version to play together."
	if App.match_view != null or App.current == &"lounge" or Net.state in [Net.S.CREATING, Net.S.CONNECTING, Net.S.IN_MATCH]:
		return "Finish your current activity first."
	var query := {"t":"check", "challenge":Box.random_hex(16), "room":offer.room, "version":Content.game_version(),
		"nonce":ZERO if public_room else offer.nonce}
	if not _send(id, entries("friends")[id], query):
		return "Couldn’t reach the host. Try again."
	_pending = {"id":id, "challenge":query.challenge, "nonce":query.nonce, "room":query.room,
		"timeout":Time.get_ticks_msec() + 10000, "screen":App.screen, "state":Net.state}
	changed.emit()
	return ""


func cancel_join() -> void:
	_pending.clear()


func _receive_invite(id: String, m: Dictionary) -> void:
	match m.t:
		"invite":
			if not option("invites") or option("status") != "online" or not live.has(id) or party.has(id) \
					or m.mode not in MODES or m.until <= _unix() or m.until > _unix() + INVITE_SECONDS:
				return
			if invites.get(id, {}).get("nonce") == m.nonce:
				_send(id, entries("friends")[id], {"t":"delivered", "nonce":m.nonce})
				if invites[id].slots != m.slots:
					invites[id].slots = m.slots
					changed.emit()
				return
			if _dismissed.has(m.nonce) or not _allowed("invite" + id, 15000):
				return
			if m.version != Content.game_version():
				notice.emit("An invitation needs a different game version.", true)
				return
			if _dismissed.size() >= 256:
				_dismissed.erase(_dismissed.keys()[0])
			_dismissed[m.nonce] = true
			m.deadline = Time.get_ticks_msec() + (m.until - _unix()) * 1000
			invites[id] = m
			_send(id, entries("friends")[id], {"t":"delivered", "nonce":m.nonce})
			changed.emit()
			if option("alerts"):
				invitation.emit(id)
		"delivered":
			if _offers.get(id, {}).get("nonce") == m.nonce:
				_offers[id].delivered = true
				changed.emit()
		"withdraw":
			if invites.get(id, {}).get("nonce") == m.nonce:
				invites.erase(id)
				if _pending.get("id") == id:
					_pending.clear()
					notice.emit("The room is full or no longer open.", true)
				changed.emit()
		"decline":
			if _offers.get(id, {}).get("nonce") == m.nonce:
				_offers.erase(id)
				changed.emit()
		"check":
			if not _allowed("check" + id, 1000):
				return
			_update_room()
			var reason := "ok"
			var sent: Dictionary = _offers.get(id, {})
			if m.version != Content.game_version():
				reason = "version"
			elif not can_offer() or _room.get("room") != m.room:
				reason = "closed"
			elif m.nonce == ZERO:
				if not option("join") or not option("activity") or option("status") != "online":
					reason = "private"
			elif sent.get("nonce") != m.nonce or sent.get("until", 0) <= _unix() or sent.room != m.room:
				reason = "expired"
			var sent_ok := _send(id, entries("friends")[id], {"t":"answer", "challenge":m.challenge, "room":m.room, "reason":reason,
				"code":Net.lobby.code if reason == "ok" else "", "version":Content.game_version()})
			if sent_ok and reason == "ok" and _offers.erase(id):
				changed.emit()
		"answer":
			if _pending.get("id") != id or m.challenge != _pending.challenge or m.room != _pending.room:
				return
			var q := _pending
			_pending = {}
			var current: bool = live.has(id) and Time.get_ticks_msec() <= q.timeout and Net.state == q.state \
				and App.match_view == null and App.screen == q.screen
			if q.nonce != ZERO:
				current = current and remaining(id) > 0 and invites[id].nonce == q.nonce
				invites.erase(id)
			else:
				current = current and live[id].room == q.room
			changed.emit()
			if not current or m.reason != "ok" or m.version != Content.game_version() or Proto.normalise_code(m.code) == "":
				notice.emit("This room is full, expired or no longer available.", true)
				return
			join_confirmed.emit(m.code)
