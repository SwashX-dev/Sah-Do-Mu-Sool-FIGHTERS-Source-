extends Node
## Online play: rooms, signaling, the connection to the other player, lobby sync and match sessions.
##
## Screens call the functions and listen to the signals. Nothing here blocks: slow key work runs on a
## worker thread and all traffic is polled once per frame.
##
## room_error kinds: network, invalid_code, not_found, full, version, protocol, content, connect_failed,
## closed. Every kind comes with a sentence that can be shown as is.

enum S { OFFLINE, CREATING, WAITING, CONNECTING, LOBBY, IN_MATCH, RESULTS }

signal state_changed(state: int)
signal room_created(code: String)
signal room_error(kind: String, message: String)
signal peer_joined(info: Dictionary)
## left, forfeit, timeout, protocol, desync. After "forfeit" the other player may still be in the room (see lobby).
signal peer_left(reason: String)
signal lobby_changed(lobby: Dictionary)
signal ping_changed(ms: int, quality: int) ## quality: 0 interrupted, 1 poor, 2 fair, 3 good, 4 excellent
signal match_starting(cfg: Dictionary, local_slot: int)
signal rematch_changed(votes: Array) ## one entry per slot: true, false or null while undecided
signal returned_to_lobby()
signal result_checked(agreed: bool, detail: Dictionary) ## both results compared after a match

const Proto := preload("res://Networking/protocol.gd")
const Box := preload("res://Networking/crypto_box.gd")
const NetConfig := preload("res://Networking/net_config.gd")
const Signaling := preload("res://Networking/signaling.gd")
const PeerLink := preload("res://Networking/peer_link.gd")
const Rollback := preload("res://Networking/rollback_session.gd")

const DEFAULT_SETTINGS := Proto.DEFAULT_SETTINGS
const ROUTE_TIMEOUT_MS := 16000
const PROBE_MS := 900
const FIND_TIMEOUT_MS := 14000
const LINK_TIMEOUT_MS := 12000
const WELCOME_TIMEOUT_MS := 8000
const LINK_TRIES := 2
const INTERRUPT_MS := 1500
const RESUME_AFTER_MS := 4000
const GRACE_MS := 15000
## Loading a match blocks the other player's game for a while. That is not a lost connection.
const LOADING_MS := 12000
const START_TIMEOUT_MS := 6000
const LINGER_MS := 3000
const PING_EVERY_MS := 400
const MAX_CTL_PER_SECOND := 120
const MAX_BAD_MESSAGES := 20

const TEXT := {
	"network": "Could not reach the matchmaking network. Check your internet connection.",
	"invalid_code": "That is not a valid room code.",
	"not_found": "Room not found. Check the code and make sure the host is still waiting.",
	"full": "That room is full.",
	"version": "Different game versions. Yours is %s, the host has %s.",
	"protocol": "Different network versions. Both players need the latest update.",
	"content": "Game files do not match the host's. Both players need the same, unmodified version.",
	"connect_failed": "Found the room but could not connect directly. One of the networks blocks peer-to-peer traffic.",
	"closed": "The host closed the room.",
}

var state: int = S.OFFLINE
var lobby: Dictionary = {}
## Overrides the profile name. Empty = Save.username().
var player_name := ""
var config: Dictionary = {}
## Timings and routes of the last connection, for logs and the diagnostics view.
var diagnostics: Dictionary = {}
## Test hook, see peer_link.gd.
var candidate_filter := ""

var _host := false
var _me := {"name": "Player", "char": "noel", "rarity": "standard"}
var _settings := {}
var _room := {}
var _rsa: CryptoKey
var _pub := ""
var _sig: RefCounted
var _generation := 0
var _jobs: Array = [] ## [task id, result holder, callback, generation]
var _phase := ""
var _phase_at := 0
var _probe := ""
var _code_tries := 0
var _fixed_code := ""

var _attempt := {} ## connection being set up: {nj, cid, box, link, at, tries, resume, offer, cands, ..}
var _cid := ""
var _token := ""
var _find_at := 0
var _finds := 0
var _find_window := 0
var _tries := 0

var _link: RefCounted
var _welcomed := false
var _interrupted := false
var _lost_since := 0
var _closing: Array = [] ## [link, close at ms]
var _bad := 0
var _ctl_count := 0
var _ctl_window := 0

var _ping := -1.0
var _jitter := 0.0
var _quality := 0
var _ping_at := 0
var _ping_shown_at := 0

var _start := {}
var _match_counter := 0
var _session: RefCounted
var _linger_until := 0
var _linger_at := 0
var _my_result := {}
var _peer_result := {}
var _votes: Array = [null, null]
var _peer_in_lobby := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100
	process_physics_priority = -100
	config = NetConfig.load_config()


func _process(_delta: float) -> void:
	_poll()


func _physics_process(_delta: float) -> void:
	_poll()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		if state != S.OFFLINE:
			leave_room()
		if not _closing.is_empty():
			for _i in 4:
				OS.delay_msec(15)
				for c: Array in _closing:
					c[0].poll()
			for c: Array in _closing:
				c[0].close()
			_closing.clear()
		for j: Array in _jobs:
			WorkerThreadPool.wait_for_task_completion(j[0])
		_jobs.clear()


# ---- Public API ----

## opts (all optional): "name", "char", "rarity", "settings".
func create_room(opts: Dictionary = {}) -> void:
	leave_room()
	_host = true
	_load_identity(opts)
	_settings = Proto.clean_settings(opts.get("settings"), DEFAULT_SETTINGS, _content_ids("arena_ids"))
	_code_tries = 0
	_fixed_code = Proto.normalise_code(str(opts.get("code", "")))
	diagnostics = {"role": "host", "began": Time.get_ticks_msec()}
	_set_state(S.CREATING)
	_new_code()


func join_room(code: String) -> void:
	leave_room()
	_tries = 0
	var clean := Proto.normalise_code(code)
	if clean == "":
		_fail("invalid_code")
		return
	_host = false
	_load_identity({})
	_cid = Box.random_hex(16)
	_tries = 0
	diagnostics = {"role": "guest", "began": Time.get_ticks_msec()}
	_set_state(S.CONNECTING)
	_enter_phase("keys")
	_open_signaling(PackedStringArray(["j"]))
	_run_job(func() -> Dictionary: return Box.derive_room(clean),
	func(r: Dictionary) -> void:
		_room = {"code": clean, "master": r.master, "topic": r.topic}
		_sig.set_room(_room)
		_keys_done())
	_run_job(func() -> Dictionary: return {"rsa": Crypto.new().generate_rsa(Box.RSA_BITS)},
	func(r: Dictionary) -> void:
		_rsa = r.rsa
		_pub = _rsa.save_to_string(true)
		_keys_done())


func leave_room() -> void:
	if state == S.OFFLINE and _link == null and _sig == null:
		return
	if _link != null:
		_send({"t": "bye", "why": "forfeit" if state == S.IN_MATCH else "left"})
		_retire(_link)
	_reset()
	_set_state(S.OFFLINE)


func set_loadout(char_id: String, rarity_id: String) -> void:
	if state in [S.IN_MATCH, S.RESULTS] or not Proto.is_id(char_id, 32) or not Proto.is_id(rarity_id, 24):
		return
	_me.char = char_id
	_me.rarity = rarity_id
	if lobby.is_empty():
		return
	_apply_loadout(local_slot(), _me.name, char_id, rarity_id)
	if _host:
		_sync_lobby()
	else:
		_send({"t": "loadout", "char": char_id, "rarity": rarity_id, "name": _me.name})
		lobby_changed.emit(lobby)


func set_ready(ready: bool) -> void:
	if state != S.LOBBY and state != S.WAITING:
		return
	lobby.players[local_slot()].ready = ready
	if _host:
		_sync_lobby()
		_check_all_ready()
	else:
		_send({"t": "ready", "on": ready})
		lobby_changed.emit(lobby)


## Host only. Takes any subset of DEFAULT_SETTINGS and clears both ready flags on change.
func set_match_settings(settings: Dictionary) -> void:
	if not _host or lobby.is_empty() or (state != S.LOBBY and state != S.WAITING):
		return
	var next := Proto.clean_settings(settings, _settings, _content_ids("arena_ids"))
	if next == _settings:
		return
	# A late start acknowledgement must never launch the previous rules.
	if not _start.is_empty():
		_send({"t": "start_fail", "mid": _start.mid, "why": "rules"})
		_start = {}
	_settings = next
	lobby.settings = next.duplicate()
	for p: Dictionary in lobby.players:
		p.ready = false
	_sync_lobby()


func is_host() -> bool:
	return _host


func local_slot() -> int:
	return 0 if _host or state == S.OFFLINE else 1


func ping_ms() -> int:
	return maxi(0, roundi(_ping))


## The session for the match announced by match_starting. Pass it to App.start_match.
func create_session() -> RefCounted:
	return _session


func report_result(result: Dictionary) -> void:
	if state != S.IN_MATCH:
		return
	var stocks := []
	var kos := []
	for p: Dictionary in result.get("players", []):
		stocks.append(clampi(int(p.get("stocks", 0)), 0, 99))
		kos.append(clampi(int(p.get("kos", 0)), 0, 999))
	_my_result = {"t": "result", "mid": _session.match_id, "winner": clampi(int(result.get("winner", -1)), -1, 3),
			"stocks": stocks, "kos": kos, "ticks": maxi(0, int(result.get("duration_ticks", 0)))}
	_end_session()
	_set_state(S.RESULTS)
	_send(_my_result)
	_compare_results()
	if _peer_in_lobby or _link == null:
		_votes[1 - local_slot()] = false
		rematch_changed.emit(_votes.duplicate())


func vote_rematch(yes: bool) -> void:
	if state != S.RESULTS:
		return
	_votes[local_slot()] = yes
	_send({"t": "rematch", "mid": _session.match_id, "yes": yes})
	rematch_changed.emit(_votes.duplicate())
	_check_rematch()


## From the results screen, or during a match to give up. With nobody left in the room a guest goes offline.
func return_to_lobby() -> void:
	if state != S.IN_MATCH and state != S.RESULTS:
		return
	if not has_peer():
		if _host:
			_go_lobby()
		else:
			leave_room()
			returned_to_lobby.emit()
		return
	_send({"t": "to_lobby", "mid": _session.match_id if _session != null else 0, "forfeit": state == S.IN_MATCH})
	_go_lobby()


# ---- Setup ----

func _load_identity(opts: Dictionary) -> void:
	var save := get_node_or_null("/root/Save")
	var who := player_name
	var eq := {}
	if save != null:
		if who == "":
			who = str(save.username())
		eq = save.equipped()
	_me = {"name": Proto.clean_name(opts.get("name", who)), "char": str(opts.get("char", eq.get("char", "noel"))),
			"rarity": str(opts.get("rarity", eq.get("rarity", "standard")))}
	if not Proto.is_id(_me.char, 32):
		_me.char = "noel"
	if not Proto.is_id(_me.rarity, 24):
		_me.rarity = "standard"


func _keys_done() -> void:
	if not _room.is_empty() and _rsa != null:
		_mark("keys_ms")
		_begin_find()


func _new_code() -> void:
	_code_tries += 1
	var code := _fixed_code if _fixed_code != "" else Box.random_code(Proto.ALPHABET, Proto.CODE_LENGTH)
	_open_signaling(PackedStringArray(["h", "j"]))
	_enter_phase("route")
	_run_job(func() -> Dictionary: return Box.derive_room(code),
	func(r: Dictionary) -> void:
		_room = {"code": code, "master": r.master, "topic": r.topic}
		_mark("keys_ms")
		_sig.set_room(_room))


func _open_signaling(listen: PackedStringArray) -> void:
	_close_signaling()
	_sig = Signaling.new()
	_sig.message.connect(_on_signal)
	_sig.route_ready.connect(_on_route_ready)
	_sig.open(config, listen)
	if not _room.is_empty():
		_sig.set_room(_room)


func _close_signaling() -> void:
	if _sig != null:
		if not diagnostics.has("routes"):
			diagnostics["routes"] = _sig.routes()
		_sig.close()
		_sig = null


func _on_route_ready(count: int) -> void:
	if count == 1 and not diagnostics.has("first_route_ms"):
		_mark("first_route_ms")
	if _host and (_phase == "route" or _phase == "probe"):
		if _phase == "route":
			_probe = Box.random_hex(8)
			_enter_phase("probe")
		_sig.send("h", {"t": "probe", "np": _probe})
	elif not _host and _phase == "find":
		_send_find()


func _open_room() -> void:
	_enter_phase("open")
	_token = ""
	lobby = {"code": _room.code, "host_slot": 0, "settings": _settings.duplicate(),
			"players": [{"slot": 0, "name": _me.name, "char": _me.char, "rarity": _me.rarity, "ready": false, "connected": true}]}
	_mark("room_ms")
	_set_state(S.WAITING)
	room_created.emit(_room.code)
	lobby_changed.emit(lobby)


func _begin_find() -> void:
	_drop_attempt()
	_attempt = {"nj": Box.random_hex(16), "at": Time.get_ticks_msec()}
	_enter_phase("find")
	if _sig == null:
		_open_signaling(PackedStringArray(["j"]))
	elif _sig.ready_count() > 0:
		_send_find()


func _send_find() -> void:
	_find_at = Time.get_ticks_msec()
	if not _attempt.has("sent_at"):
		_attempt["sent_at"] = _find_at
	_sig.send("h", {"t": "find", "nj": _attempt.nj, "cid": _cid, "pub": _pub, "proto": Proto.PROTOCOL,
			"ver": _version(), "hash": _content_hash(), "token": _token})


# ---- Signaling messages ----

func _on_signal(m: Dictionary) -> void:
	match m.t:
		"probe":
			if _host and _phase == "open" and m.np != _probe:
				_sig.send("j", {"t": "taken", "np": m.np})
		"taken":
			if _host and _phase == "probe" and m.np == _probe:
				_room = {}
				if _code_tries >= 5 or _fixed_code != "":
					_fail("network")
				else:
					_new_code()
		"find":
			if _host and _phase == "open":
				_on_find(m)
		"no":
			if not _host and _phase == "find" and m.nj == _attempt.get("nj"):
				if _token != "":
					_peer_gone("timeout")
				else:
					_fail(m.why if m.why in ["full", "version", "protocol", "content"] else "not_found", m.info)
		"offer":
			if not _host and m.nj == _attempt.get("nj"):
				_on_offer(m)
		"answer":
			if _host and m.nj == _attempt.get("nj"):
				var d: Dictionary = _attempt.box.open_json(Marshalls.base64_to_raw(m.box), "sh")
				if _sdp_ok(d) and not _attempt.link.remote_set:
					_attempt.link.set_remote("answer", d.sdp)
					_add_candidates(d)
		"cand":
			if m.nj == _attempt.get("nj") and _attempt.has("box"):
				_add_candidates(_attempt.box.open_json(Marshalls.base64_to_raw(m.box), "sh" if _host else "sj"))


## The discovery, reconnect and direct-link handshakes must agree on compatibility.
func _mismatch(m: Dictionary) -> String:
	if m.proto != Proto.PROTOCOL:
		return "protocol"
	if m.ver != _version():
		return "version"
	return "content" if m.hash != _content_hash() else ""


func _on_find(m: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	if now - _find_window > 1000:
		_find_window = now
		_finds = 0
	_finds += 1
	if _finds > 8:
		return
	var why := _mismatch(m)
	var resume: bool = _token != "" and m.token == _token
	if why == "":
		if not resume and (lobby.players.size() > 1 or state != S.WAITING):
			why = "full"
		elif _attempt.get("nj") == m.nj:
			_send_offer(true)
			return
		elif not _attempt.is_empty() and _attempt.cid != m.cid and now - int(_attempt.at) < LINK_TIMEOUT_MS:
			why = "full"
	if why != "":
		_sig.send("j", {"t": "no", "nj": m.nj, "why": why, "info": _version() if why == "version" else ""})
		return
	if not (m.pub as String).begins_with("-----BEGIN PUBLIC KEY-----"):
		return
	var pub := CryptoKey.new()
	if pub.load_from_string(m.pub, true) != OK:
		return
	var secret := Crypto.new().generate_random_bytes(32)
	var wrapped := Crypto.new().encrypt(pub, secret)
	if wrapped.is_empty():
		return
	_drop_attempt()
	_attempt = {"nj": m.nj, "cid": m.cid, "at": now, "resume": resume, "key": Marshalls.raw_to_base64(wrapped), "box": _session_box(secret, m.nj), "cands": []}
	_make_link(true)


func _on_offer(m: Dictionary) -> void:
	if _attempt.has("link"):
		_send_answer()
		return
	var secret := Crypto.new().decrypt(_rsa, Marshalls.base64_to_raw(m.key))
	if secret.size() != 32:
		return
	var box := _session_box(secret, m.nj)
	var d: Dictionary = box.open_json(Marshalls.base64_to_raw(m.box), "sj")
	if not _sdp_ok(d):
		return
	_mark("offer_ms")
	_attempt["box"] = box
	_attempt["cands"] = []
	_attempt["at"] = Time.get_ticks_msec()
	_enter_phase("link")
	if not _make_link(false):
		return
	if _attempt.link.set_remote("offer", d.sdp):
		_add_candidates(d)


func _session_box(secret: PackedByteArray, nonce: String) -> RefCounted:
	var all := secret.duplicate()
	all.append_array(nonce.hex_decode())
	return Box.from_secret(all, "session")


func _make_link(as_host: bool) -> bool:
	var link := PeerLink.new()
	link.candidate_filter = candidate_filter
	_attempt["link"] = link
	link.local_description.connect(func(_type: String, sdp: String) -> void:
		if _attempt.get("link") == link:
			_attempt["sdp"] = sdp
			if as_host:
				_send_offer(false)
			else:
				_send_answer())
	link.local_candidates.connect(func(list: Array) -> void:
		if _attempt.get("link") == link:
			_attempt.cands.append_array(list)
			if _sig != null:
				var to := "j" if as_host else "h"
				_sig.send(to, {"t": "cand", "nj": _attempt.nj, "box": Marshalls.raw_to_base64(_attempt.box.seal_json({"c": list}, "s" + to))}))
	link.opened.connect(func() -> void: _on_link_open(link))
	link.closed.connect(func(_reason: String) -> void: _on_link_closed(link))
	link.input_packet.connect(func(b: PackedByteArray) -> void: _on_input_channel(link, b))
	link.ctl_packet.connect(func(b: PackedByteArray) -> void: _on_ctl_channel(link, b))
	if not link.open(NetConfig.ice_servers(config, _sig.turn if _sig != null else []), config.force_relay, as_host):
		push_warning("Net: WebRTC is not available on this system.")
		link.close()
		_attempt = {}
		if not _host:
			_fail("connect_failed")
		return false
	return true


func _send_offer(with_candidates: bool) -> void:
	if _sig == null or not _attempt.has("sdp"):
		return
	var body := {"sdp": _attempt.sdp, "c": _attempt.cands if with_candidates else []}
	_sig.send("j", {"t": "offer", "nj": _attempt.nj, "key": _attempt.key, "box": Marshalls.raw_to_base64(_attempt.box.seal_json(body, "sj"))})


func _send_answer() -> void:
	if _sig == null or not _attempt.has("sdp"):
		return
	_attempt["answer_at"] = Time.get_ticks_msec()
	_sig.send("h", {"t": "answer", "nj": _attempt.nj, "box": Marshalls.raw_to_base64(_attempt.box.seal_json({"sdp": _attempt.sdp, "c": _attempt.cands}, "sh"))})


static func _sdp_ok(d: Dictionary) -> bool:
	return d.get("sdp") is String and (d.sdp as String).length() <= Proto.SDP_MAX and (d.sdp as String).begins_with("v=0")


func _add_candidates(d: Dictionary) -> void:
	if _attempt.has("link"):
		for c: Array in PeerLink.clean_candidates(d.get("c")):
			_attempt.link.add_remote_candidate(c[0], c[1], c[2])


func _drop_attempt() -> void:
	if _attempt.has("link"):
		_attempt.link.close()
	_attempt = {}


# ---- Link lifecycle ----

func _on_link_open(link: RefCounted) -> void:
	if _attempt.get("link") != link:
		return
	var resume: bool = _attempt.get("resume", false) or (not _host and _token != "")
	diagnostics["link_ms"] = link.opened_after_ms
	_mark("connected_ms")
	_attempt = {}
	if _link != null:
		_link.close()
	_link = link
	_bad = 0
	_ping = -1.0
	_ping_at = 0
	if resume:
		diagnostics["reconnects"] = int(diagnostics.get("reconnects", 0)) + 1
		diagnostics["reconnect_ms"] = Time.get_ticks_msec() - _lost_since
		_restored()
		if not _host:
			_enter_phase("open")
			_close_signaling()
	else:
		_welcomed = false
		if not _host:
			_enter_phase("hello")
			_send({"t": "hello", "name": _me.name, "char": _me.char, "rarity": _me.rarity, "ver": _version(), "proto": Proto.PROTOCOL, "hash": _content_hash()})


func _on_link_closed(link: RefCounted) -> void:
	if _attempt.get("link") == link:
		if _host:
			_attempt = {}
		else:
			_retry_or_fail()
	elif link == _link:
		if not _welcomed:
			_link = null
			if not _host:
				_retry_or_fail()
		else:
			_interrupt()


func _retry_or_fail() -> void:
	_drop_attempt()
	if _token != "":
		_begin_find()
		return
	_tries += 1
	if _tries >= LINK_TRIES:
		_fail("connect_failed")
	else:
		_begin_find()


func _interrupt() -> void:
	if _interrupted or not _welcomed:
		return
	_interrupted = true
	_lost_since = _link.last_rx_ms if _link != null else Time.get_ticks_msec()
	_quality = 0
	if _session != null:
		_session.set_peer_state(Rollback.Peer.INTERRUPTED)
	_set_connected(false)
	ping_changed.emit(ping_ms(), 0)


## Traffic is back, on the old connection or on a new one.
func _restored() -> void:
	_interrupted = false
	if _session != null:
		_session.set_peer_state(Rollback.Peer.OK)
	_set_connected(true)
	if _host:
		_sync_lobby()
		_check_rematch()
	elif state == S.LOBBY and not lobby.is_empty():
		# Anything the host may have missed while the line was down.
		_send({"t": "loadout", "char": _me.char, "rarity": _me.rarity, "name": _me.name})
		_send({"t": "ready", "on": lobby.players[1].ready})
	if state == S.RESULTS:
		if not _my_result.is_empty():
			_send(_my_result)
		if _votes[local_slot()] != null:
			_send({"t": "rematch", "mid": _session.match_id, "yes": _votes[local_slot()]})


func _set_connected(on: bool) -> void:
	var other := 1 - local_slot()
	if not lobby.is_empty() and other < lobby.players.size() and lobby.players[other].connected != on:
		lobby.players[other].connected = on
		lobby_changed.emit(lobby)


func _peer_gone(reason: String) -> void:
	if _link != null:
		_retire(_link)
	_link = null
	_drop_attempt()
	_token = ""
	_welcomed = false
	_interrupted = false
	_start = {}
	_ping = -1.0
	_quality = 0
	if _session != null:
		_session.set_peer_state({"left": Rollback.Peer.LEFT, "forfeit": Rollback.Peer.FORFEIT}.get(reason, Rollback.Peer.LOST))
	var busy := state == S.IN_MATCH or state == S.RESULTS
	if busy:
		_set_connected(false)
	elif _host:
		lobby.players.resize(1)
		lobby.players[0].ready = false
		_set_state(S.WAITING)
		lobby_changed.emit(lobby)
	if state == S.RESULTS:
		_votes[1 - local_slot()] = false
		rematch_changed.emit(_votes.duplicate())
	peer_left.emit(reason)
	if not busy and not _host:
		_fail("closed")
	elif not _host:
		# The guest may stay on the results screen indefinitely. Stop the reconnect timer.
		_enter_phase("")
		_close_signaling()


func has_peer() -> bool:
	return _welcomed and _link != null


## Keeps a link alive for a moment so the last reliable message gets out.
func _retire(link: RefCounted) -> void:
	_closing.append([link, Time.get_ticks_msec() + 400])


# ---- Frame loop ----

func _poll() -> void:
	var now := Time.get_ticks_msec()
	_reap_jobs()
	for i in range(_closing.size() - 1, -1, -1):
		_closing[i][0].poll()
		if now >= _closing[i][1]:
			_closing[i][0].close()
			_closing.remove_at(i)
	if state == S.OFFLINE:
		return
	if _sig != null:
		_sig.poll()
	if _attempt.has("link"):
		_attempt.link.poll()
	if _link != null:
		_link.poll()
	_check_timers(now)
	if _link != null and _link.is_open:
		_check_line(now)
	if state == S.IN_MATCH and _session != null and _session.failed and has_peer():
		_send({"t": "bye", "why": "desync"})
		_peer_gone("desync")
	if _session != null and _session.finished and now < _linger_until and now - _linger_at >= 40:
		_linger_at = now
		if not _session.linger():
			_linger_until = 0


func _check_timers(now: int) -> void:
	var age := now - _phase_at
	match _phase:
		"route":
			if age > ROUTE_TIMEOUT_MS:
				_fail("network")
				return
		"probe":
			if age > PROBE_MS:
				_open_room()
		"find":
			if _token == "":
				if _attempt.has("sent_at"):
					if now - int(_attempt.sent_at) > FIND_TIMEOUT_MS:
						_fail("not_found" if _tries == 0 else "connect_failed")
						return
				elif age > ROUTE_TIMEOUT_MS:
					_fail("network")
					return
			if _sig != null and _sig.ready_count() > 0 and now - _find_at > (1000 if age < 6000 else 2000):
				_send_find()
		"link":
			if now - int(_attempt.get("at", now)) > LINK_TIMEOUT_MS:
				_retry_or_fail()
				return
			if _attempt.has("answer_at") and not _attempt.link.is_open and now - int(_attempt.answer_at) > 2500:
				_send_answer()
		"hello":
			if age > WELCOME_TIMEOUT_MS:
				_fail("connect_failed")
				return
	if _host and not _attempt.is_empty() and now - int(_attempt.at) > LINK_TIMEOUT_MS + 4000:
		_drop_attempt()
	if _interrupted:
		if now - _lost_since > GRACE_MS:
			_peer_gone("timeout")
		elif not _host and _attempt.is_empty() and (_link == null or _link.is_dead() or now - _lost_since > RESUME_AFTER_MS):
			_begin_find()
	if not _start.is_empty() and now - int(_start.at) > START_TIMEOUT_MS:
		_cancel_start()


func _check_line(now: int) -> void:
	if now - _ping_at >= PING_EVERY_MS:
		_ping_at = now
		_link.send_input(Proto.encode_ping(Proto.PK_PING, now))
	if not _welcomed:
		return
	var quiet: int = now - _link.last_rx_ms
	var loading: bool = state == S.IN_MATCH and _session != null and not _session.has_begun()
	if quiet > (LOADING_MS if loading else INTERRUPT_MS):
		_interrupt()
	elif _interrupted:
		if not _host:
			_drop_attempt()
			_enter_phase("open")
			_close_signaling()
		_restored()
	if not _interrupted and _ping >= 0.0 and now - _ping_shown_at >= 1000:
		_ping_shown_at = now
		var q := 4 if _ping <= 60.0 else 3 if _ping <= 110.0 else 2 if _ping <= 180.0 else 1
		_quality = clampi(q - (1 if _jitter > 25.0 else 0), 1, 4)
		ping_changed.emit(ping_ms(), _quality)
	if _session != null:
		_session.ping_ms = ping_ms()
		_session.jitter_ms = roundi(_jitter)
		_session.quality = _quality


func _on_input_channel(link: RefCounted, b: PackedByteArray) -> void:
	if link != _link or b.is_empty():
		return
	match b[0]:
		Proto.PK_PING:
			if b.size() == 5:
				_link.send_input(Proto.encode_ping(Proto.PK_PONG, b.decode_u32(1)))
		Proto.PK_PONG:
			if b.size() == 5:
				var rtt := (Time.get_ticks_msec() & 0xFFFFFFFF) - b.decode_u32(1)
				if rtt >= 0 and rtt < 10000:
					if _ping < 0.0:
						_ping = rtt
						_jitter = 0.0
					else:
						_jitter = lerpf(_jitter, absf(rtt - _ping), 0.2)
						_ping = lerpf(_ping, rtt, 0.25)
		Proto.PK_INPUT:
			if _session != null and _welcomed:
				_session.on_input_packet(1 - local_slot(), b)


# ---- Reliable messages ----

func _send(msg: Dictionary) -> void:
	if _link != null:
		_link.send_ctl(Proto.encode_ctl(msg))


func _on_ctl_channel(link: RefCounted, b: PackedByteArray) -> void:
	if link != _link or b.is_empty():
		return
	var now := Time.get_ticks_msec()
	if now - _ctl_window > 1000:
		_ctl_window = now
		_ctl_count = 0
	_ctl_count += 1
	if b[0] == Proto.PK_STATE and _session != null and not _host:
		_session.on_state_packet(b)
		return
	var m := Proto.parse_ctl(b)
	if m.is_empty():
		_bad += 1
	if _bad > MAX_BAD_MESSAGES or _ctl_count > MAX_CTL_PER_SECOND:
		if _welcomed:
			_peer_gone("protocol")
		else:
			_link.close()
			_link = null
		return
	if m.is_empty():
		return
	if not _welcomed:
		if _host and m.t == "hello":
			_on_hello(m)
		elif not _host and m.t == "welcome":
			_on_welcome(m)
		elif not _host and m.t == "deny":
			_fail(m.why if TEXT.has(m.why) else "connect_failed", m.info)
		return
	_on_message(m)


func _on_hello(m: Dictionary) -> void:
	var why := _mismatch(m)
	if why != "":
		_send({"t": "deny", "why": why, "info": _version()})
		_retire(_link)
		_link = null
		return
	_welcomed = true
	_token = Box.random_hex(16)
	lobby.players.resize(1)
	lobby.players.append({"slot": 1, "name": Proto.clean_name(m.name), "char": "", "rarity": "", "ready": false, "connected": true})
	_apply_loadout(1, m.name, m.char, m.rarity)
	lobby.players[0].ready = false
	_send({"t": "welcome", "slot": 1, "token": _token, "lobby": lobby})
	_set_state(S.LOBBY)
	peer_joined.emit((lobby.players[1] as Dictionary).duplicate())
	lobby_changed.emit(lobby)


func _on_welcome(m: Dictionary) -> void:
	if m.lobby.players.size() != 2 or m.slot != 1:
		_fail("connect_failed")
		return
	_welcomed = true
	_token = m.token
	_take_lobby(m.lobby)
	_mark("lobby_ms")
	_enter_phase("open")
	_close_signaling()
	_set_state(S.LOBBY)
	peer_joined.emit((lobby.players[0] as Dictionary).duplicate())
	lobby_changed.emit(lobby)


func _on_message(m: Dictionary) -> void:
	match m.t:
		"bye":
			_peer_gone(m.why if m.why in ["forfeit", "desync"] else "left")
		"lobby":
			if not _host and m.lobby.players.size() == 2:
				var ready: bool = lobby.players[1].ready
				_take_lobby(m.lobby)
				if state == S.LOBBY and ready and not lobby.players[1].ready:
					pass # the host changed a setting, so ready up again
				lobby_changed.emit(lobby)
		"loadout":
			if _host and state == S.LOBBY:
				_apply_loadout(1, m.name, m.char, m.rarity)
				_sync_lobby()
		"ready":
			if _host and state == S.LOBBY:
				lobby.players[1].ready = m.on
				_sync_lobby()
				_check_all_ready()
		"start":
			if not _host:
				_on_start(m)
		"start_ack":
			if _host and _start.get("mid") == m.mid:
				_on_start_ack(m)
		"start_go":
			if not _host and _start.get("mid") == m.mid:
				_on_start_go(m)
		"start_fail":
			if _start.get("mid") == m.mid:
				_cancel_start()
			elif state == S.IN_MATCH and _session.match_id == m.mid:
				_go_lobby()
		"resync":
			if _session != null and _session.match_id == m.mid:
				_session.on_resync_request(m.req)
		"result":
			if _session != null and _session.match_id == m.mid:
				_peer_result = m
				_compare_results()
		"rematch":
			if _session != null and _session.match_id == m.mid and (state == S.RESULTS or state == S.IN_MATCH):
				_votes[1 - local_slot()] = m.yes
				if state == S.RESULTS:
					rematch_changed.emit(_votes.duplicate())
					_check_rematch()
		"to_lobby":
			_peer_in_lobby = true
			if state == S.IN_MATCH and m.forfeit:
				_session.set_peer_state(Rollback.Peer.FORFEIT)
				peer_left.emit("forfeit")
			elif state == S.RESULTS:
				_go_lobby()


# ---- Lobby ----

func _take_lobby(l: Dictionary) -> void:
	for p: Dictionary in l.players:
		_check_ids(p)
	l["code"] = _room.code
	l.settings = Proto.clean_settings(l.settings, DEFAULT_SETTINGS, _content_ids("arena_ids"))
	l.players[0].connected = not _interrupted
	l.players[1].connected = true
	lobby = l
	_settings = l.settings


func _apply_loadout(slot: int, who: Variant, char_id: String, rarity_id: String) -> void:
	if slot >= lobby.players.size():
		return
	var p: Dictionary = lobby.players[slot]
	var before := [p.char, p.rarity]
	p.name = Proto.clean_name(who)
	p.char = char_id
	p.rarity = rarity_id
	_check_ids(p)
	if before != [p.char, p.rarity]:
		p.ready = false


## A character or rarity this copy of the game does not have falls back to a known one.
func _check_ids(p: Dictionary) -> void:
	var chars := _content_ids("character_ids")
	var rarities := _content_ids("rarity_ids")
	if not chars.is_empty() and not chars.has(p.char):
		p.char = chars[0]
	if not rarities.is_empty() and not rarities.has(p.rarity):
		p.rarity = "standard" if rarities.has("standard") else rarities[0]


func _sync_lobby() -> void:
	if _welcomed:
		_send({"t": "lobby", "lobby": lobby})
	lobby_changed.emit(lobby)


func _check_all_ready() -> void:
	if not _host or state != S.LOBBY or not _start.is_empty() or _interrupted or not has_peer():
		return
	for p: Dictionary in lobby.players:
		if not p.ready or not p.connected:
			return
	_begin_match()


# ---- Match start: neither side can choose the seed alone (commit, then reveal) ----

func _begin_match() -> void:
	_match_counter = (_match_counter + 1) % 65000
	if _match_counter == 1:
		_match_counter = 1 + randi() % 30000
	var nonce := Box.random_hex(16)
	_start = {"mid": _match_counter, "n": nonce, "lobby": lobby.duplicate(true), "at": Time.get_ticks_msec()}
	_send({"t": "start", "mid": _match_counter, "commit": nonce.sha256_text(), "lobby": _start.lobby})


func _on_start(m: Dictionary) -> void:
	var willing: bool = (state == S.LOBBY and lobby.players[1].ready) or (state == S.RESULTS and _votes[1] == true)
	if not willing or m.lobby.players.size() != 2:
		_send({"t": "start_fail", "mid": m.mid, "why": "not_ready"})
		return
	var l: Dictionary = m.lobby
	if l.settings != lobby.settings:
		_send({"t": "start_fail", "mid": m.mid, "why": "rules"})
		return
	var mine := {"char": _me.char, "rarity": _me.rarity}
	_check_ids(mine)
	if l.players[1].char != mine.char or l.players[1].rarity != mine.rarity:
		_send({"t": "start_fail", "mid": m.mid, "why": "loadout"})
		return
	_take_lobby(l)
	_start = {"mid": m.mid, "n": Box.random_hex(16), "commit": m.commit, "lobby": lobby.duplicate(true), "at": Time.get_ticks_msec()}
	_send({"t": "start_ack", "mid": m.mid, "n": _start.n})


func _on_start_ack(m: Dictionary) -> void:
	var cfg := _build_cfg(_start.lobby, _seed_from(_start.n, m.n))
	_send({"t": "start_go", "mid": m.mid, "n": _start.n, "check": _cfg_check(cfg)})
	_enter_match(cfg, m.mid)


func _on_start_go(m: Dictionary) -> void:
	if (m.n as String).sha256_text() != _start.commit:
		_send({"t": "start_fail", "mid": m.mid, "why": "commit"})
		_cancel_start()
		return
	var cfg := _build_cfg(_start.lobby, _seed_from(m.n, _start.n))
	if _cfg_check(cfg) != m.check:
		_send({"t": "start_fail", "mid": m.mid, "why": "mismatch"})
		_cancel_start()
		_fail("content")
		return
	_enter_match(cfg, m.mid)


func _cancel_start() -> void:
	_start = {}
	if state == S.LOBBY:
		for p: Dictionary in lobby.players:
			p.ready = false
		if _host:
			_sync_lobby()
		else:
			lobby_changed.emit(lobby)
	elif state == S.RESULTS:
		_votes = [null, null]
		rematch_changed.emit(_votes.duplicate())


static func _seed_from(host_nonce: String, guest_nonce: String) -> int:
	return (host_nonce + guest_nonce).sha256_text().left(8).hex_to_int() & 0x7FFFFFFF


func _build_cfg(l: Dictionary, rng_seed: int) -> Dictionary:
	var arena: String = l.settings.arena
	if arena == "random":
		var ids := Array(_content_ids("arena_ids"))
		ids.sort()
		arena = "dojo" if ids.is_empty() else str(ids[rng_seed % ids.size()])
	var players := []
	for p: Dictionary in l.players:
		players.append({"name": p.name, "char": p.char, "rarity": p.rarity, "kind": "human" if p.slot == local_slot() else "remote", "local_slot": 0})
	return {"seed": rng_seed, "arena": arena, "stocks": l.settings.stocks, "time": l.settings.time, "balanced": l.settings.balanced,
			"weapons": l.settings.get("weapons", DEFAULT_SETTINGS.weapons), "weapon_interval": l.settings.get("weapon_interval", DEFAULT_SETTINGS.weapon_interval),
			"mode": "online", "difficulty": "normal", "players": players}


## Covers the config and both compiled loadouts, so different numbers are caught before the first tick.
func _cfg_check(cfg: Dictionary) -> String:
	var content := get_node_or_null("/root/Content")
	var parts := [cfg.seed, cfg.arena, cfg.stocks, cfg.time, cfg.balanced, cfg.weapons, cfg.weapon_interval]
	for p: Dictionary in cfg.players:
		parts.append([p.name, p.char, p.rarity])
		if content != null:
			parts.append(content.loadout(p.char, p.rarity, cfg.balanced))
	return JSON.stringify(parts, "", true).sha256_text()


func _enter_match(cfg: Dictionary, mid: int) -> void:
	_start = {}
	_my_result = {}
	_peer_result = {}
	_votes = [null, null]
	_peer_in_lobby = false
	for p: Dictionary in lobby.players:
		p.ready = false
	_session = Rollback.new()
	_session.configure(mid, local_slot(), cfg.players.size(), _host)
	_session.ping_ms = ping_ms()
	_session.jitter_ms = roundi(_jitter)
	_session.quality = _quality
	_session.send_unreliable = func(b: PackedByteArray) -> void:
		if _link != null:
			_link.send_input(b)
	_session.send_reliable = func(what: Variant) -> void:
		if what is PackedByteArray:
			if _link != null:
				_link.send_ctl(what)
		else:
			_send(what)
	_session.pump_network = _poll
	_set_state(S.IN_MATCH)
	match_starting.emit(cfg.duplicate(true), local_slot())


func _end_session() -> void:
	if _session != null and not _session.finished:
		_session.finish()
		_linger_until = Time.get_ticks_msec() + LINGER_MS


# ---- Results ----

func _compare_results() -> void:
	if _my_result.is_empty() or _peer_result.is_empty():
		return
	var agreed: bool = _my_result.winner == _peer_result.winner and _my_result.stocks == _peer_result.stocks and _my_result.kos == _peer_result.kos
	result_checked.emit(agreed, {"mine": _my_result.duplicate(), "peer": _peer_result.duplicate()})
	_peer_result = {}


func _check_rematch() -> void:
	if _host and state == S.RESULTS and _start.is_empty() and not _interrupted and has_peer() and _votes[0] == true and _votes[1] == true:
		_begin_match()


func _go_lobby() -> void:
	_end_session()
	_start = {}
	_votes = [null, null]
	_peer_in_lobby = false
	for p: Dictionary in lobby.players:
		p.ready = false
	if has_peer():
		_set_state(S.LOBBY)
		if _host:
			_sync_lobby()
		else:
			lobby_changed.emit(lobby)
	else:
		lobby.players.resize(1)
		_set_state(S.WAITING)
		lobby_changed.emit(lobby)
	returned_to_lobby.emit()


# ---- Helpers ----

func _set_state(s: int) -> void:
	if state != s:
		state = s
		state_changed.emit(s)


func _enter_phase(p: String) -> void:
	_phase = p
	_phase_at = Time.get_ticks_msec()


func _mark(key: String) -> void:
	diagnostics[key] = Time.get_ticks_msec() - int(diagnostics.get("began", 0))


func _fail(kind: String, info: String = "") -> void:
	var text: String = TEXT[kind]
	if kind == "version":
		text = text % [_version(), Proto.clean_name(info)]
	if _link != null:
		_retire(_link)
	_close_signaling()
	_reset()
	_set_state(S.OFFLINE)
	room_error.emit(kind, text)


func _reset() -> void:
	_generation += 1
	_close_signaling()
	_drop_attempt()
	if _session != null and not _session.finished:
		_session.set_peer_state(Rollback.Peer.LEFT)
	_link = null
	_session = null
	_room = {}
	_rsa = null
	_pub = ""
	_token = ""
	_phase = ""
	_probe = ""
	_welcomed = false
	_interrupted = false
	_start = {}
	_my_result = {}
	_peer_result = {}
	_votes = [null, null]
	_peer_in_lobby = false
	_ping = -1.0
	_jitter = 0.0
	_quality = 0
	lobby = {}
	_host = false


func _run_job(work: Callable, done: Callable) -> void:
	var holder := {}
	var id := WorkerThreadPool.add_task(func() -> void: holder["r"] = work.call(), false, "room keys")
	_jobs.append([id, holder, done, _generation])


func _reap_jobs() -> void:
	for i in range(_jobs.size() - 1, -1, -1):
		var j: Array = _jobs[i]
		if WorkerThreadPool.is_task_completed(j[0]):
			WorkerThreadPool.wait_for_task_completion(j[0])
			_jobs.remove_at(i)
			if j[3] == _generation:
				j[2].call(j[1].r)


func _content_ids(method: String) -> PackedStringArray:
	var content := get_node_or_null("/root/Content")
	return content.call(method) if content != null else PackedStringArray()


func _version() -> String:
	var content := get_node_or_null("/root/Content")
	return str(content.game_version()).left(24) if content != null else "0"


func _content_hash() -> String:
	var content := get_node_or_null("/root/Content")
	return str(content.content_hash()).left(128) if content != null else ""
