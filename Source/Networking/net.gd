extends Node
## Online play: rooms, signaling, the connection to the other player, lobby sync and match sessions.
##
## Screens call the functions and listen to the signals. Nothing here blocks: slow key work runs on a
## worker thread and all traffic is polled once per frame.
##
## room_error kinds: network, invalid_code, not_found, full, version, protocol, content, connect_failed,
## unsupported, closed. Every kind comes with a sentence that can be shown as is.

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
signal lounge_message(sender: int, message: Dictionary)
## A private delivery to this player. The sender is the room visit ID, not a persistent account ID.
signal gift_message(sender_id: String, message: Dictionary)
## Host setup/start/frame, or one guest's hello/ready/input, only in a minigame room.
signal minigame_message(sender: int, message: Dictionary)
signal match_aborted(reason: String)
## The arena vote, see arena_vote(). closed carries the winner, or "" when the vote was stopped.
signal arena_vote_opened(vote: Dictionary)
signal arena_vote_changed(vote: Dictionary)
signal arena_vote_closed(arena: String)
## Private to the two players of a cooperative room. Net knows the sender and the size, not the meaning.
signal coop_message(sender: int, message: Dictionary)
## The partner is not coming back to this fight. It stands still until continue_coop_alone() or leave_room().
signal coop_partner_lost(slot: int, reason: String)
## This player's own choice (or a CPU the host picked) was refused or replaced. kind: no_george, no_custom, bad_custom.
signal loadout_rejected(kind: String, message: String)
## One line from somebody in the room, this player included. player_id stays the same for the whole visit, slots can move.
signal room_text(sender: int, player_id: String, text: String, team_only: bool)
## The own team line shown last reached nobody, because the teams or connections changed while it was on its way.
signal room_text_refused(reason: String)
## One opaque voice frame. seq counts 0..65535 and wraps. Frames can be missing, doubled or out of order.
signal voice_packet(sender: int, player_id: String, seq: int, payload: PackedByteArray, team_only: bool)
signal result_checked(agreed: bool, detail: Dictionary) ## both results compared after a match

const Proto := preload("res://Networking/protocol.gd")
const Box := preload("res://Networking/crypto_box.gd")
const NetConfig := preload("res://Networking/net_config.gd")
const Signaling := preload("res://Networking/signaling.gd")
const PeerLink := preload("res://Networking/peer_link.gd")
const Browser := preload("res://Networking/browser.gd")
const KeyWork := preload("res://Networking/key_work.gd")
const Rollback := preload("res://Networking/rollback_session.gd")
const ArenaBook := preload("res://Scripts/meta/arena_book.gd")
const COOP_RULES := "res://Scripts/coop/coop_rules.gd"
const COOP_SESSION := "res://Scripts/coop/coop_session.gd"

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
## Nobody loses to a cooperative partner who drops out, so there is more time to come back into the fight.
const COOP_GRACE_MS := 45000
## The winner of an arena vote stays on the screen this long before the match loads.
const REVEAL_MS := 2600
## Loading a match blocks the other player's game for a while. That is not a lost connection.
const LOADING_MS := 12000
const START_TIMEOUT_MS := 6000
const LINGER_MS := 3000
const PING_EVERY_MS := 400
## Longer than any frame: this machine slept, or its browser tab was hidden during a match.
const STALL_MS := 2000
const RECHECK_MS := 3000
const OFFLINE_AFTER_MS := 2500
const PAGE_GOODBYE_MS := 250
const MAX_CTL_PER_SECOND := 120
const MAX_BAD_MESSAGES := 20
## [per second, at once]. Senders keep to the first of each pair of limits, receivers allow for bunched arrivals.
const TEXT_RATE := [1.0, 5.0]
const TEXT_RATE_IN := [1.5, 8.0]
const GIFT_RATE := [8.0, 24.0]
const GIFT_RATE_IN := [10.0, 32.0]
const MINI_INPUT_RATE := [45.0, 45.0] # 30 guest inputs/s
const MINI_COMMAND_RATE := [6.0, 10.0]
# The host sends 20 snapshots/s plus roster and readiness changes from all five guests.
const MINI_HOST_RATE_IN := [60.0, 120.0]
const VOTE_RATE := [5.0, 8.0]
const VOTE_RATE_IN := [7.5, 12.0]
const COOP_RATE := [20.0, 40.0]
const COOP_RATE_IN := [25.0, 60.0]
const VOICE_RATE := [60.0, 30.0]
const VOICE_BYTES := [24000.0, 12000.0]
const VOICE_RATE_IN := [75.0, 60.0]
const VOICE_BYTES_IN := [30000.0, 24000.0]
## Far above the 130 packets a match needs, even when a stalled line delivers seconds of them together.
const UNRELIABLE_RATE_IN := [1500.0, 3000.0]

const TEXT := {
	"network": "Could not reach the matchmaking network. Check your internet connection.",
	"invalid_code": "That is not a valid room code.",
	"not_found": "Room not found. Check the code and make sure the host is still waiting.",
	"full": "That room is full.",
	"version": "Different game versions. Yours is %s, the host has %s.",
	"protocol": "Different network versions. Both players need the latest update.",
	"content": "Game files do not match the host's. Both players need the same, unmodified version.",
	"connect_failed": "Room found, but the direct connection failed. Try joining again or switch to another trusted network.",
	"unsupported": "Online play needs WebRTC, which is not available on this system.",
	"offline": "This device is offline. Check your internet connection.",
	"insecure": "The matchmaking server has an unencrypted ws:// address, which browsers block on secure pages. It needs wss://.",
	"closed": "The host closed the room.",
	"left_page": "You left the room when this page was closed.",
}
const REJECTED := {
	"no_george": ["", "Master George is not allowed in this room.", "Master George and Young George are not allowed in this room."],
	"no_custom": "Custom fighters are not allowed in this room.",
	"bad_custom": "This custom fighter is not complete. Open it in the creator and save it again.",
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
var _jobs: Array = [] ## [key_work.gd, callback, generation]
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
var _poll_at := 0
var _awake_at := 0 ## end of the last stall. Silence before that says nothing about the others.
var _ctl_extra := 0 ## messages that piled up during it
var _recheck_at := 0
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
var _slot := 0
var _lounge := false
var _minigames := false
var _minigame_locked := false # host admission gate, reconnects still allowed
var minigame_playing := false # set by the room adapter on every player's side while a round runs
var _peers: Dictionary = {} # slot -> authenticated human link, reconnect identity and timers
var _attempts: Dictionary = {} # host handshake nonce -> independent connection attempt
var _pending: Dictionary = {} # opened link -> attempt, awaiting hello
var _results: Dictionary = {}
var _multi := false
var _polling := false
var _gear_catalog: Dictionary = {}
var _budgets: Dictionary = {} # "kind:player id" -> [left, at ms]
## Arena vote that is running or being revealed: {vid, n or commit, options, picks, done, ends, result, tied, reveal}.
var _ballot := {}
var _ballot_serial := 0
var _coop_options := {} # host only, until the room is open
var _partner_gone := false
var _voice_on := false # the player's choice, kept from room to room
var _voice_seq := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100
	process_physics_priority = -100
	config = NetConfig.load_config()
	Browser.watch(_poll_hidden, _page_closing, _back_online)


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
			j[0].wait_to_finish()
		_jobs.clear()


# ---- Public API ----

## opts (all optional): "name", "char", "rarity", "settings".
func create_room(opts: Dictionary = {}) -> void:
	leave_room()
	_host = true
	_lounge = opts.get("lounge") == true
	_minigames = not _lounge and opts.get("minigames") == true
	_coop_options = Proto.clean_coop(opts.coop) if opts.has("coop") and not _lounge and not _minigames else {}
	_load_identity(opts)
	_settings = Proto.clean_settings(opts.get("settings"), DEFAULT_SETTINGS, _content_ids("arena_ids"))
	_code_tries = 0
	_fixed_code = Proto.normalise_code(str(opts.get("code", "")))
	diagnostics = {"role": "host", "began": Time.get_ticks_msec()}
	_set_state(S.CREATING)
	if not _can_connect():
		return
	_new_code()


func join_room(code: String) -> void:
	leave_room()
	_tries = 0
	var clean := Proto.normalise_code(code)
	if clean == "":
		_fail("invalid_code")
		return
	_host = false
	_slot = 1
	_load_identity({})
	_cid = Box.random_hex(16)
	_tries = 0
	diagnostics = {"role": "guest", "began": Time.get_ticks_msec()}
	_set_state(S.CONNECTING)
	if not _can_connect():
		return
	_enter_phase("keys")
	_open_signaling(PackedStringArray(["j"]))
	_run_job(KeyWork.room(clean),
	func(r: Dictionary) -> void:
		_room = {"code": clean, "master": r.master, "topic": r.topic}
		_sig.set_room(_room)
		_keys_done())
	_run_job(KeyWork.rsa(),
	func(key: CryptoKey) -> void:
		if key == null:
			_fail("unsupported")
			return
		_rsa = key
		_pub = _rsa.save_to_string(true)
		_keys_done())


func leave_room() -> void:
	if state == S.OFFLINE and _link == null and _sig == null and _peers.is_empty():
		return
	_send({"t": "bye", "why": "forfeit" if state == S.IN_MATCH else "left"})
	_reset()
	_set_state(S.OFFLINE)


## With `custom` (CustomFighter.active()) the other two are ignored. What the room does not allow is refused
## with loadout_rejected and the previous choice stays.
func set_loadout(char_id: String, rarity_id: String, custom: Dictionary = {}) -> void:
	if state in [S.IN_MATCH, S.RESULTS] or _minigame_locked or not _ballot.is_empty():
		return
	if custom.is_empty() and (not Proto.is_id(char_id, 32) or not Proto.is_id(rarity_id, 24)):
		return
	var next := {"name": _me.name, "char": char_id, "rarity": rarity_id, "gear": {}}
	if custom.is_empty():
		next.gear = _local_gear(char_id)
	else:
		next["custom"] = custom
	var why := _check_ids(next) if lobby.is_empty() else _check_rules(next, _seat_rules())
	if why != "":
		loadout_rejected.emit(why, _rejection(why, _seat_rules()))
		return
	_me = next
	if lobby.is_empty():
		return
	_apply_loadout(local_slot(), _me)
	_take_friend_code(lobby.players[local_slot()], {"friend_code": _friend_code()})
	if _host:
		_invalidate_start()
		_sync_lobby()
	else:
		_send(_loadout_message())
		lobby_changed.emit(lobby)


func set_ready(ready: bool) -> void:
	if state not in [S.LOBBY, S.WAITING] or lobby.is_empty() or _lounge or _minigames or local_slot() >= lobby.players.size():
		return
	if not _ballot.is_empty():
		# Everybody is ready while the vote runs. Taking it back ends the vote for the whole room.
		if not ready:
			if _host:
				_stop_vote("unready")
			else:
				_send({"t": "ready", "on": false})
		return
	if not ready:
		_invalidate_start()
	lobby.players[local_slot()].ready = ready
	if _host:
		_sync_lobby()
		_check_all_ready()
	else:
		_send({"t": "ready", "on": ready})
		lobby_changed.emit(lobby)


func set_match_settings(settings: Dictionary) -> void:
	if not _can_edit():
		return
	var next := Proto.clean_settings(settings, _settings, _content_ids("arena_ids"))
	if next == _settings:
		return
	_settings = next
	lobby.settings = next.duplicate(true)
	# A stricter rule can exclude somebody who is already seated. Guests answer the new lobby with a choice of their own.
	for p: Dictionary in lobby.players:
		_check_rules(p, _seat_rules())
	_obey_rules()
	_roster_changed()


func is_host() -> bool:
	return _host


func local_slot() -> int:
	return 0 if _host or state == S.OFFLINE else _slot


func ping_ms() -> int:
	return maxi(0, roundi(_ping))


## The session for the match announced by match_starting. Pass it to App.start_match.
func create_session() -> RefCounted:
	return _session


func report_result(result: Dictionary) -> void:
	if state != S.IN_MATCH or _session == null:
		return
	var stocks := []
	var kos := []
	for p: Dictionary in result.get("players", []):
		if stocks.size() >= Proto.MAX_PLAYERS:
			break
		stocks.append(clampi(int(p.get("stocks", 0)), 0, 99))
		kos.append(clampi(int(p.get("kos", 0)), 0, 999))
	_my_result = {"t": "result", "mid": _session.match_id, "winner": clampi(int(result.get("winner", -1)), -1, Proto.MAX_PLAYERS - 1),
		"stocks": stocks, "kos": kos, "ticks": clampi(int(result.get("duration_ticks", 0)), 0, 10000000)}
	_end_session()
	_set_state(S.RESULTS)
	_send(_my_result)
	_compare_results()
	rematch_changed.emit(_votes.duplicate())


func vote_rematch(yes: bool) -> void:
	if state != S.RESULTS or _session == null:
		return
	if _host and not yes:
		_invalidate_start()
	_votes[local_slot()] = yes
	if _host:
		_broadcast_votes()
	else:
		_send({"t": "rematch", "mid": _session.match_id, "yes": yes})
	rematch_changed.emit(_votes.duplicate())
	_check_rematch()


func return_to_lobby() -> void:
	if state not in [S.IN_MATCH, S.RESULTS]:
		return
	if not _host and not has_peer():
		leave_room()
		returned_to_lobby.emit()
		return
	_send({"t": "to_lobby", "mid": _session.match_id if _session != null else 0, "forfeit": state == S.IN_MATCH})
	if _multi and state == S.IN_MATCH:
		_abort_match("forfeit")
	else:
		_go_lobby()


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
	_me["gear"] = _local_gear(_me.char)
	if opts.get("custom") is Dictionary and not opts.custom.is_empty():
		_me["custom"] = opts.custom
	_check_ids(_me)


func _keys_done() -> void:
	if not _room.is_empty() and _rsa != null:
		_mark("keys_ms")
		_begin_find()


func _new_code() -> void:
	_code_tries += 1
	var code := _fixed_code if _fixed_code != "" else Box.random_code(Proto.ALPHABET, Proto.CODE_LENGTH)
	_open_signaling(PackedStringArray(["h", "j"]))
	_enter_phase("route")
	_run_job(KeyWork.room(code),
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
	lobby = {"code": _room.code, "host_slot": 0, "settings": _settings.duplicate(true), "lounge": _lounge,
		"minigames": _minigames, "players": [_new_player(0, _me)], "recent": ArenaBook.recent(_save()).slice(0, Proto.RECENT_MAX)}
	if not _coop_options.is_empty():
		lobby["coop"] = _coop_options
	_take_friend_code(lobby.players[0], {"friend_code": _friend_code()})
	lobby.players[0].voice = _voice_on
	_mark("room_ms")
	_set_state(S.WAITING)
	_obey_rules()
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
			if _host and _attempts.has(m.nj):
				var a: Dictionary = _attempts[m.nj]
				var d: Dictionary = a.box.open_json(Marshalls.base64_to_raw(m.box), "sh")
				if _sdp_ok(d) and a.has("link") and not a.link.remote_set:
					a.link.set_remote("answer", d.sdp)
					_add_candidates(d, a)
		"cand":
			var a: Dictionary = _attempts.get(m.nj, {}) if _host else _attempt
			if m.nj == a.get("nj") and a.has("box"):
				_add_candidates(a.box.open_json(Marshalls.base64_to_raw(m.box), "sh" if _host else "sj"), a)


func _mismatch(m: Dictionary) -> String:
	# The version first: its message names both numbers, so the player knows who has to update.
	if m.ver != _version():
		return "version"
	if m.proto != Proto.PROTOCOL:
		return "protocol"
	return "content" if m.hash != _content_hash() else ""


func _on_find(m: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	if now - _find_window > 1000:
		_find_window = now
		_finds = 0
	_finds += 1
	if _finds > 24:
		return
	var why := _mismatch(m)
	var slot := -1
	for candidate: int in _peers.keys():
		var peer: Dictionary = _peers[candidate]
		# The resume token is bound to the original public key and connection ID.
		if m.token != "" and m.token == peer.token and m.cid == peer.cid and m.pub == peer.pub:
			slot = candidate
			break
		# The same caller without a token: a late copy of a search that was answered, or its welcome got lost.
		if m.token == "" and m.cid == peer.cid and m.pub == peer.pub:
			if m.nj == peer.get("nj"):
				return
			slot = candidate
			break
	if why == "":
		if _attempts.has(m.nj):
			_send_offer(true, _attempts[m.nj])
			return
		if slot < 0 and (m.token != "" or not _can_edit() or not _start.is_empty()):
			why = "full"
		elif slot < 0:
			# Replace this caller's expired/retried attempt, never another guest's.
			for nonce: String in _attempts.keys():
				if _attempts[nonce].cid == m.cid:
					_drop_host_attempt(nonce)
			for link: RefCounted in _pending.keys():
				if _pending[link].cid == m.cid and _pending[link].pub == m.pub:
					if _pending[link].nj == m.nj:
						return
					link.close()
					_pending.erase(link)
			if lobby.players.size() + _reserved_joins() >= _seats():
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
	if slot >= 0:
		for nonce: String in _attempts.keys():
			if _attempts[nonce].get("slot", -1) == slot:
				_drop_host_attempt(nonce)
	var a := {"nj": m.nj, "cid": m.cid, "pub": m.pub, "slot": slot, "at": now, "resume": slot >= 0,
		"key": Marshalls.raw_to_base64(wrapped), "box": _session_box(secret, m.nj), "cands": []}
	_attempts[m.nj] = a
	_make_link(true, a)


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


func _make_link(as_host: bool, attempt: Dictionary = {}) -> bool:
	var a: Dictionary = attempt if as_host else _attempt
	var link := PeerLink.new()
	link.candidate_filter = candidate_filter
	a["link"] = link
	link.local_description.connect(func(_type: String, sdp: String) -> void:
		if _attempt_live(a, as_host):
			a["sdp"] = sdp
			if as_host:
				_send_offer(false, a)
			else:
				_send_answer())
	link.local_candidates.connect(func(list: Array) -> void:
		if _attempt_live(a, as_host):
			for c: Array in list:
				_count_ice("local", c[2])
			a.cands.append_array(list)
			if _sig != null:
				var to := "j" if as_host else "h"
				_sig.send(to, {"t": "cand", "nj": a.nj, "box": Marshalls.raw_to_base64(a.box.seal_json({"c": list}, "s" + to))}))
	link.opened.connect(func() -> void: _on_link_open(link))
	link.closed.connect(func(_reason: String) -> void: _on_link_closed(link))
	link.input_packet.connect(func(b: PackedByteArray) -> void: _on_input_channel(link, b))
	link.ctl_packet.connect(func(b: PackedByteArray) -> void: _on_ctl_channel(link, b))
	link.voice_packet.connect(func(b: PackedByteArray) -> void: _on_voice_channel(link, b))
	if not link.open(NetConfig.ice_servers(config, _sig.turn if _sig != null else []), config.force_relay, as_host):
		push_warning("Net: WebRTC is not available on this system.")
		link.close()
		if as_host:
			_attempts.erase(a.nj)
		else:
			_attempt = {}
			_fail("unsupported")
		return false
	return true


func _send_offer(with_candidates: bool, a: Dictionary = {}) -> void:
	if _sig == null or not a.has("sdp"):
		return
	var body := {"sdp": a.sdp, "c": a.cands if with_candidates else []}
	_sig.send("j", {"t": "offer", "nj": a.nj, "key": a.key, "box": Marshalls.raw_to_base64(a.box.seal_json(body, "sj"))})


func _send_answer() -> void:
	if _sig == null or not _attempt.has("sdp"):
		return
	_attempt["answer_at"] = Time.get_ticks_msec()
	_sig.send("h", {"t": "answer", "nj": _attempt.nj, "box": Marshalls.raw_to_base64(_attempt.box.seal_json({"sdp": _attempt.sdp, "c": _attempt.cands}, "sh"))})


static func _sdp_ok(d: Dictionary) -> bool:
	return d.get("sdp") is String and (d.sdp as String).length() <= Proto.SDP_MAX and (d.sdp as String).begins_with("v=0")


func _add_candidates(d: Dictionary, attempt: Dictionary = {}) -> void:
	var a: Dictionary = _attempt if attempt.is_empty() else attempt
	if a.has("link"):
		for c: Array in PeerLink.clean_candidates(d.get("c")):
			_count_ice("remote", c[2])
			a.link.add_remote_candidate(c[0], c[1], c[2])


## Count ICE announcements, including retransmissions. Never log addresses or candidate lines.
func _count_ice(side: String, line: String) -> void:
	for kind: String in ["host", "srflx", "relay"]:
		if line.contains(" typ " + kind):
			var key := side + "_" + kind
			diagnostics[key] = int(diagnostics.get(key, 0)) + 1
			return


func _drop_attempt() -> void:
	if _attempt.has("link"):
		_attempt.link.close()
	_attempt = {}


# ---- Link lifecycle ----

func _on_link_open(link: RefCounted) -> void:
	if _host:
		for nonce: String in _attempts.keys():
			var a: Dictionary = _attempts[nonce]
			if a.get("link") != link:
				continue
			_attempts.erase(nonce)
			if a.resume and _peers.has(int(a.slot)):
				var peer: Dictionary = _peers[int(a.slot)]
				if peer.link != null:
					peer.link.close()
				peer.link = link
				peer["nj"] = a.nj
				peer.at = Time.get_ticks_msec()
				peer.bad = 0
				_send_welcome(int(a.slot))
				_restored(int(a.slot))
			else:
				a.at = Time.get_ticks_msec()
				_pending[link] = a
			return
		return
	if _attempt.get("link") != link:
		return
	diagnostics["link_ms"] = link.opened_after_ms
	_mark("connected_ms")
	_attempt = {}
	if _link != null:
		_link.close()
	_link = link
	_bad = 0
	_ping = -1.0
	_ping_at = 0
	_welcomed = false
	_enter_phase("hello")
	if _token == "":
		var hello := _loadout_message()
		hello.merge({"t": "hello", "ver": _version(), "proto": Proto.PROTOCOL, "hash": _content_hash()}, true)
		_send(hello)


func _on_link_closed(link: RefCounted) -> void:
	if _host:
		if _pending.has(link):
			_pending.erase(link)
			return
		for nonce: String in _attempts.keys():
			if _attempts[nonce].get("link") == link:
				_attempts.erase(nonce)
				return
		var slot := _slot_for(link)
		if slot > 0:
			_interrupt(slot)
	elif _attempt.get("link") == link:
		_retry_or_fail()
	elif link == _link:
		if not _welcomed and _token == "":
			_link = null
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


func _interrupt(slot: int = -1) -> void:
	if _host:
		if not _peers.has(slot) or _peers[slot].interrupted:
			return
		var p: Dictionary = _peers[slot]
		p.interrupted = true
		p.lost = maxi(p.link.last_rx_ms, _awake_at) if p.link != null else Time.get_ticks_msec()
		_set_connected(false, slot)
		_session_peer(slot, Rollback.Peer.INTERRUPTED)
		_send({"t": "peer_state", "slot": slot, "state": Rollback.Peer.INTERRUPTED})
		_sync_lobby()
		return
	if _interrupted or (_token == "" and not _welcomed):
		return
	_interrupted = true
	_lost_since = maxi(_link.last_rx_ms, _awake_at) if _link != null else Time.get_ticks_msec()
	_quality = 0
	_session_peer(0, Rollback.Peer.INTERRUPTED)
	_set_connected(false)
	ping_changed.emit(ping_ms(), 0)


func _restored(slot: int = -1) -> void:
	if _host:
		if not _peers.has(slot):
			return
		_peers[slot].interrupted = false
		_session_peer(slot, Rollback.Peer.OK)
		_set_connected(true, slot)
		_send({"t": "peer_state", "slot": slot, "state": Rollback.Peer.OK})
		_sync_lobby()
		_repeat_vote(slot)
		_linger_again()
		if state == S.RESULTS:
			if not _my_result.is_empty():
				_send_to(slot, _my_result)
			_broadcast_votes()
		_check_rematch()
		return
	_interrupted = false
	_session_peer(0, Rollback.Peer.OK)
	_set_connected(true)
	_linger_again()
	if state in [S.LOBBY, S.WAITING] and not lobby.is_empty():
		_send(_loadout_message())
		if not _lounge and not _minigames:
			_send({"t": "ready", "on": lobby.players[local_slot()].ready})
	if state == S.RESULTS:
		if not _my_result.is_empty():
			_send(_my_result)
		if _votes[local_slot()] != null:
			_send({"t": "rematch", "mid": _session.match_id, "yes": _votes[local_slot()]})


## A match can end while somebody reconnects. They still need the last inputs of everyone who finished.
func _linger_again() -> void:
	if _session != null and _session.finished and state != S.IN_MATCH:
		_linger_until = Time.get_ticks_msec() + LINGER_MS


func _set_connected(on: bool, slot: int = -1) -> void:
	var other := slot if _host else 0
	if not lobby.is_empty() and other >= 0 and other < lobby.players.size() and lobby.players[other].connected != on:
		lobby.players[other].connected = on
		lobby_changed.emit(lobby)


func _peer_gone(reason: String, slot: int = -1, asked: bool = false) -> void:
	var hold := _coop_running()
	var abort_multi := _multi and state == S.IN_MATCH and not hold
	var gone: int = {"left": Rollback.Peer.LEFT, "forfeit": Rollback.Peer.FORFEIT}.get(reason, Rollback.Peer.LOST)
	if _host:
		if not _peers.has(slot):
			return
		var p: Dictionary = _peers[slot]
		if p.link != null:
			_retire(p.link)
		_peers.erase(slot)
		for nonce: String in _attempts.keys():
			if _attempts[nonce].get("slot", -1) == slot:
				_drop_host_attempt(nonce)
		_invalidate_start()
		_stop_vote("left")
		_session_peer(slot, gone)
		_send({"t": "peer_state", "slot": slot, "state": gone})
		_set_connected(false, slot)
		if state in [S.IN_MATCH, S.RESULTS] or _lounge:
			if slot < _votes.size():
				_votes[slot] = false
		else:
			_remove_slot(slot)
			for player: Dictionary in lobby.players:
				player.ready = player.get("kind") == "cpu"
			_set_state(S.LOBBY if has_peer() else S.WAITING)
		_sync_lobby()
		if state == S.RESULTS:
			_broadcast_votes()
		if abort_multi:
			_abort_match(reason)
		elif hold:
			_partner_gone = true
			if not asked:
				coop_partner_lost.emit(slot, reason)
		else:
			peer_left.emit(reason)
		return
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
	_session_peer(0, gone)
	_set_connected(false)
	if state == S.RESULTS and not _votes.is_empty():
		_votes[0] = false
		rematch_changed.emit(_votes.duplicate())
	if abort_multi:
		# There is no lobby to go back to, so close the room before anyone hears about it.
		_end_session()
		leave_room()
		match_aborted.emit(reason)
		return
	if hold:
		_partner_gone = true
		_enter_phase("")
		_close_signaling()
		if not asked:
			coop_partner_lost.emit(0, reason)
		return
	peer_left.emit(reason)
	if state not in [S.IN_MATCH, S.RESULTS]:
		_fail("closed")
	else:
		_enter_phase("")
		_close_signaling()


func has_peer() -> bool:
	return not _peers.is_empty() if _host else _welcomed and _link != null


func _retire(link: RefCounted) -> void:
	_closing.append([link, Time.get_ticks_msec() + 400])


# ---- Frame loop ----

func _poll() -> void:
	if _polling:
		return
	_polling = true
	var now := Time.get_ticks_msec()
	if _poll_at != 0 and now - _poll_at > STALL_MS and state != S.OFFLINE:
		_after_stall(now, now - _poll_at)
	_poll_at = now
	_reap_jobs()
	for i in range(_closing.size() - 1, -1, -1):
		_closing[i][0].poll()
		if now >= _closing[i][1]:
			_closing[i][0].close()
			_closing.remove_at(i)
	if state != S.OFFLINE:
		if _sig != null:
			_sig.poll()
		if _host:
			for a: Dictionary in _attempts.values():
				if a.has("link"):
					a.link.poll()
			for pending_link: RefCounted in _pending.keys():
				pending_link.poll()
			for p: Dictionary in _peers.values():
				if p.link != null:
					p.link.poll()
		else:
			if _attempt.has("link"):
				_attempt.link.poll()
			if _link != null:
				_link.poll()
		_check_timers(now)
		_check_line(now)
		if state == S.IN_MATCH and _session != null and _session.failed:
			if _multi:
				_abort_match("desync")
			elif has_peer():
				_send({"t": "bye", "why": "desync"})
				if _host:
					for slot: int in _peers.keys():
						_peer_gone("desync", slot)
				else:
					_peer_gone("desync")
		if _session != null and _session.finished and now < _linger_until and now - _linger_at >= 40:
			_linger_at = now
			if not _session.linger():
				_linger_until = 0
	_polling = false


## Time during which nothing here ran does not count against anybody. Without this, a guest whose connection
## could be repaired would be given up in the same instant this machine wakes up.
func _after_stall(now: int, gap: int) -> void:
	_awake_at = now
	_ctl_extra = mini(gap, COOP_GRACE_MS) * MAX_CTL_PER_SECOND / 1000
	_phase_at += gap
	_lost_since += gap
	for waiting: Dictionary in [_attempt, _start] + _attempts.values() + _pending.values():
		for key: String in ["at", "sent_at", "answer_at"]:
			if waiting.has(key):
				waiting[key] += gap
	for p: Dictionary in _peers.values():
		p.lost += gap
	if _sig != null:
		_sig.recheck()


## Keeps a room open while the tab is hidden. Not during a match: the simulation cannot go on without frames,
## and the others should not wait longer for a hidden tab than for any other player who is gone.
func _poll_hidden() -> void:
	if state not in [S.OFFLINE, S.IN_MATCH]:
		_poll()


## The page is gone as soon as this returns, and what is still in the browser's send queue with it.
func _page_closing() -> void:
	if state == S.OFFLINE:
		return
	_send({"t": "bye", "why": "forfeit" if state == S.IN_MATCH else "left"})
	OS.delay_msec(PAGE_GOODBYE_MS)
	# The browser may bring the page back later. Then the screens must know that the room is gone.
	_fail("closed", "", "left_page")


func _back_online() -> void:
	if _sig != null:
		_sig.recheck()


func _can_connect() -> bool:
	if Browser.has_webrtc():
		return true
	_fail("unsupported")
	return false


func _no_route() -> void:
	_fail("network", "", "insecure" if _sig != null and not _sig.blocked.is_empty() else "offline" if Browser.offline() else "")


func _check_timers(now: int) -> void:
	if _sig != null and _phase in ["keys", "route", "find"] and _sig.ready_count() == 0 and _token == "" \
			and (_sig.is_hopeless() and not _sig.blocked.is_empty() or now - _phase_at > OFFLINE_AFTER_MS and Browser.offline()):
		_no_route()
		return
	if _sig != null and _any_interrupted() and now - _recheck_at > RECHECK_MS:
		_recheck_at = now
		_sig.recheck()
	var age := now - _phase_at
	match _phase:
		"route":
			if age > ROUTE_TIMEOUT_MS:
				_no_route()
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
					_no_route()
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
	if _host:
		for nonce: String in _attempts.keys():
			if now - int(_attempts[nonce].at) > LINK_TIMEOUT_MS + 4000:
				_drop_host_attempt(nonce)
		for pending_link: RefCounted in _pending.keys():
			if now - int(_pending[pending_link].at) > WELCOME_TIMEOUT_MS:
				pending_link.close()
				_pending.erase(pending_link)
		# Highest first: a freed seat moves the ones above it down.
		var slots := _peers.keys()
		slots.sort()
		slots.reverse()
		for slot: int in slots:
			var p: Dictionary = _peers.get(slot, {})
			if p.get("interrupted", false) and now - int(p.lost) > _grace():
				_peer_gone("timeout", slot)
		_run_vote(now)
	if _interrupted:
		if now - _lost_since > _grace():
			_peer_gone("timeout")
		elif not _host and _attempt.is_empty() and (_link == null or _link.is_dead() or now - _lost_since > RESUME_AFTER_MS):
			_begin_find()
	if not _start.is_empty() and now - int(_start.at) > START_TIMEOUT_MS:
		_invalidate_start()


func _check_line(now: int) -> void:
	if _host:
		var worst := 0.0
		var jitter := 0.0
		for slot: int in _peers.keys():
			var p: Dictionary = _peers[slot]
			if p.link == null:
				continue
			if now - int(p.ping_at) >= PING_EVERY_MS:
				p.ping_at = now
				p.link.send_input(Proto.encode_ping(Proto.PK_PING, now))
			var loading: bool = state == S.IN_MATCH and _session != null and not _session.has_begun()
			var quiet: int = now - maxi(p.link.last_rx_ms, _awake_at)
			if quiet > (LOADING_MS if loading else INTERRUPT_MS) or p.link.is_dead():
				_interrupt(slot)
			elif p.interrupted:
				_restored(slot)
			worst = maxf(worst, float(p.ping))
			jitter = maxf(jitter, float(p.jitter))
		_ping = worst
		_jitter = jitter
	else:
		if _link == null or not _link.is_open:
			return
		if now - _ping_at >= PING_EVERY_MS:
			_ping_at = now
			_link.send_input(Proto.encode_ping(Proto.PK_PING, now))
		if not _welcomed:
			return
		var quiet: int = now - maxi(_link.last_rx_ms, _awake_at)
		var loading: bool = state == S.IN_MATCH and _session != null and not _session.has_begun()
		if quiet > (LOADING_MS if loading else INTERRUPT_MS):
			_interrupt()
		elif _interrupted:
			_drop_attempt()
			_enter_phase("open")
			_close_signaling()
			_restored()
	if _any_interrupted():
		_quality = 0
	elif _ping >= 0.0:
		var q := 4 if _ping <= 60.0 else 3 if _ping <= 110.0 else 2 if _ping <= 180.0 else 1
		_quality = clampi(q - (1 if _jitter > 25.0 else 0), 1, 4)
	if now - _ping_shown_at >= 1000:
		_ping_shown_at = now
		ping_changed.emit(ping_ms(), _quality)
	if _session != null:
		_session.ping_ms = ping_ms()
		_session.jitter_ms = roundi(_jitter)
		_session.quality = _quality


func _on_input_channel(link: RefCounted, b: PackedByteArray) -> void:
	var sender := _slot_for(link) if _host else 0
	if b.is_empty() or (_host and sender < 1) or (not _host and link != _link):
		return
	if not _spend("unreliable", _player_id(sender), 1.0, UNRELIABLE_RATE_IN):
		return
	match b[0]:
		Proto.PK_PING:
			if b.size() == 5:
				link.send_input(Proto.encode_ping(Proto.PK_PONG, b.decode_u32(1)))
		Proto.PK_PONG:
			if b.size() == 5:
				var rtt := (Time.get_ticks_msec() & 0xFFFFFFFF) - b.decode_u32(1)
				if rtt >= 0 and rtt < 10000:
					if _host:
						var p: Dictionary = _peers[sender]
						p.jitter = 0.0 if p.ping < 0.0 else lerpf(p.jitter, absf(rtt - p.ping), 0.2)
						p.ping = float(rtt) if p.ping < 0.0 else lerpf(p.ping, rtt, 0.25)
					else:
						_jitter = 0.0 if _ping < 0.0 else lerpf(_jitter, absf(rtt - _ping), 0.2)
						_ping = float(rtt) if _ping < 0.0 else lerpf(_ping, rtt, 0.25)
		Proto.PK_INPUT:
			if _session != null and not _multi and (_host or _welcomed):
				_session.on_input_packet(sender, b)
		Proto.PK_RELAY:
			_receive_session_packet(b, sender, false)


func _send(msg: Dictionary) -> void:
	if _host:
		for slot: int in _peers.keys():
			_send_to(slot, msg)
	elif _link != null:
		_link.send_ctl(Proto.encode_ctl(msg))


func _on_ctl_channel(link: RefCounted, b: PackedByteArray) -> void:
	if b.is_empty():
		return
	var sender := _slot_for(link) if _host else 0
	if _host and sender < 1:
		if _pending.has(link):
			var m := Proto.parse_ctl(b)
			if m.get("t") == "hello":
				_on_hello(m, link)
			else:
				link.close()
				_pending.erase(link)
		return
	if not _host and link != _link:
		return
	var now := Time.get_ticks_msec()
	if _host:
		var peer: Dictionary = _peers[sender]
		if now - int(peer.ctl_window) > 1000:
			peer.ctl_window = now
			peer.ctl_count = 0
		peer.ctl_count += 1
		if peer.ctl_count > MAX_CTL_PER_SECOND + (_ctl_extra if now - _awake_at < STALL_MS else 0):
			_peer_gone("protocol", sender)
			return
	else:
		if now - _ctl_window > 1000:
			_ctl_window = now
			_ctl_count = 0
		_ctl_count += 1
		if _ctl_count > (MAX_CTL_PER_SECOND + (_ctl_extra if now - _awake_at < STALL_MS else 0)) * Proto.MAX_PLAYERS:
			_peer_gone("protocol")
			return
	if b[0] == Proto.PK_RELAY:
		_receive_session_packet(b, sender, true)
		return
	if b[0] == Proto.PK_STATE and _session != null and not _host and not _multi and _welcomed:
		_session.on_state_packet(b)
		return
	var m := Proto.parse_ctl(b)
	if m.is_empty():
		if _host:
			_peers[sender].bad += 1
			if _peers[sender].bad > MAX_BAD_MESSAGES:
				_peer_gone("protocol", sender)
		else:
			_bad += 1
			if _bad > MAX_BAD_MESSAGES:
				_peer_gone("protocol")
		return
	if not _host and not _welcomed:
		if m.t == "welcome":
			_on_welcome(m)
		elif m.t == "deny":
			_fail(m.why if TEXT.has(m.why) else "connect_failed", m.info)
		return
	_on_message(m, sender)


func _on_hello(m: Dictionary, link: RefCounted = null) -> void:
	if link == null or not _pending.has(link):
		return
	var a: Dictionary = _pending[link]
	_pending.erase(link)
	var why := _mismatch(m)
	if why == "" and (lobby.players.size() >= _seats() or not _can_edit() or not _start.is_empty()):
		why = "full"
	if why != "":
		link.send_ctl(Proto.encode_ctl({"t": "deny", "why": why, "info": _version()}))
		_retire(link)
		return
	var slot: int = lobby.players.size()
	var player := _new_player(slot, m)
	_take_friend_code(player, m)
	_check_rules(player, _seat_rules()) # the guest sees the rules in the welcome and picks somebody else
	lobby.players.append(player)
	_peers[slot] = {"slot": slot, "link": link, "token": Box.random_hex(16), "cid": a.cid, "pub": a.pub, "nj": a.get("nj", ""),
		"at": Time.get_ticks_msec(), "interrupted": false, "lost": 0, "ping": -1.0, "jitter": 0.0,
		"ping_at": 0, "bad": 0, "ctl_window": 0, "ctl_count": 0}
	for p: Dictionary in lobby.players:
		p.ready = p.get("kind") == "cpu"
	_set_state(S.LOBBY)
	_send_welcome(slot)
	_sync_lobby()
	peer_joined.emit(player.duplicate(true))


func _on_welcome(m: Dictionary) -> void:
	if m.lobby.players.size() < 2 or m.slot >= m.lobby.players.size() or m.lobby.players[m.slot].get("kind") != "human":
		_fail("connect_failed")
		return
	var resumed := _token != ""
	_welcomed = true
	_token = m.token
	_slot = m.slot
	_take_lobby(m.lobby)
	_mark("lobby_ms")
	_enter_phase("open")
	_close_signaling()
	if resumed:
		diagnostics["reconnects"] = int(diagnostics.get("reconnects", 0)) + 1
		diagnostics["reconnect_ms"] = Time.get_ticks_msec() - _lost_since
		_catch_up(m)
		_restored()
	else:
		_set_state(S.LOBBY)
		peer_joined.emit((lobby.players[0] as Dictionary).duplicate(true))
	if lobby.players[_slot].voice != _voice_on:
		_send({"t": "voice", "on": _voice_on})
		lobby.players[_slot].voice = _voice_on
	_obey_rules()
	lobby_changed.emit(lobby)


## Compares where the host is with where this side was when the connection dropped. Messages sent in
## between are gone, and the host would wait forever for a player who never got them.
func _catch_up(m: Dictionary) -> void:
	var mine: int = _session.match_id if _session != null else 0
	if m.phase in [S.LOBBY, S.WAITING]:
		_abort_match("connection")
	elif m.mid != mine:
		# The go-ahead for this match was lost. Without this player it cannot be played.
		_start = {}
		_send({"t": "start_fail", "mid": m.mid, "why": "connection"})
		_abort_match("connection")
	elif state == S.LOBBY:
		_send({"t": "to_lobby", "mid": mine, "forfeit": _my_result.is_empty()})
	if _multi and state == S.IN_MATCH:
		for p: Dictionary in lobby.players:
			if p.slot != 0 and p.slot != local_slot() and p.get("kind") != "cpu":
				_session_peer(p.slot, Rollback.Peer.OK if p.connected else Rollback.Peer.INTERRUPTED)


func _on_message(m: Dictionary, sender: int = 0) -> void:
	match m.t:
		"bye":
			_peer_gone(m.why if m.why in ["forfeit", "desync"] else "left", sender)
		"lobby":
			if not _host and m.lobby.players.size() >= 2 and int(m.lobby.get("you", _slot)) < m.lobby.players.size():
				_take_lobby(m.lobby)
				_obey_rules()
				lobby_changed.emit(lobby)
		"loadout":
			if _host and _can_edit() and _peers.has(sender):
				_invalidate_start()
				_apply_loadout(sender, m)
				_sync_lobby()
		"ready":
			if _host and not _ballot.is_empty() and _peers.has(sender):
				if not m.on:
					_stop_vote("unready")
			elif _host and _can_edit() and not _lounge and not _minigames and _peers.has(sender):
				if not m.on:
					_invalidate_start()
				lobby.players[sender].ready = m.on
				_sync_lobby()
				_check_all_ready()
		"start":
			if not _host and not _lounge and not _minigames:
				_on_start(m)
		"start_ack":
			if _host and _start.get("mid") == m.mid and _peers.has(sender):
				_on_start_ack(m, sender)
		"start_go":
			if not _host and _start.get("mid") == m.mid:
				_on_start_go(m)
		"start_fail":
			if _start.get("mid") == m.mid:
				if _host:
					_send(m)
				_cancel_start()
			elif state == S.IN_MATCH and _session != null and _session.match_id == m.mid:
				if _multi:
					_abort_match("start_failed")
				else:
					_go_lobby()
		"resync":
			if _host and not _multi and _session != null and _session.match_id == m.mid:
				_session.on_resync_request(m.req)
		"result":
			if _session != null and _session.match_id == m.mid:
				_results[sender] = m
				_compare_results()
		"rematch":
			if _host and not _ballot.is_empty() and not m.yes:
				_stop_vote("unready") # said no while the vote for the rematch was already opening
			elif _host and _session != null and _session.match_id == m.mid and state in [S.RESULTS, S.IN_MATCH] and sender < _votes.size():
				# Somebody who changes their mind must not be pulled into a start that is still being agreed.
				if not m.yes:
					_invalidate_start()
				_votes[sender] = m.yes
				_broadcast_votes()
				_check_rematch()
		"votes":
			if not _host and _session != null and _session.match_id == m.mid and m.votes.size() == lobby.players.size():
				_votes = m.votes.duplicate()
				rematch_changed.emit(_votes.duplicate())
		"to_lobby":
			if _session == null or _session.match_id != m.mid:
				return
			# Without "forfeit" that player has a result already. This side is a few ticks behind and gets its own.
			if _multi and state == S.IN_MATCH and m.forfeit:
				_abort_match("forfeit")
			elif state == S.IN_MATCH and not m.forfeit:
				if sender < _votes.size():
					_votes[sender] = false
			elif state == S.IN_MATCH:
				_session.set_peer_state(Rollback.Peer.FORFEIT)
				peer_left.emit("forfeit")
			elif state == S.RESULTS:
				if _host:
					_send(m)
				_go_lobby()
		"peer_state":
			if not _host and m.slot < lobby.players.size() and m.slot != local_slot() and lobby.players[m.slot].get("kind") != "cpu":
				lobby.players[m.slot].connected = m.state == Rollback.Peer.OK
				_session_peer(m.slot, m.state)
				lobby_changed.emit(lobby)
		"match_abort":
			if _session != null and _session.match_id == m.mid and state in [S.IN_MATCH, S.RESULTS]:
				if not _host or (_multi and m.why == "desync"):
					_abort_match(m.why)
		"say":
			if _host and _peers.has(sender) and _spend("text", _player_id(sender), 1.0, TEXT_RATE_IN):
				if not _pass_text(sender, Proto.clean_text(m.text), m.team, m.aud) and m.team:
					_send_to(sender, {"t": "unsaid", "why": "changed"})
		"said":
			if not _host:
				var from := _slot_of_player(m.id)
				var line := Proto.clean_text(m.text)
				if from == local_slot() and m.team and line != "" and m.aud == team_audience():
					room_text.emit(from, m.id, line, true)
				elif from != local_slot() and line != "" and _may_hear(from, local_slot(), m.team) and (not m.team or m.aud == team_audience()) \
						and _spend("text", m.id, 1.0, TEXT_RATE_IN):
					room_text.emit(from, m.id, line, m.team)
		"unsaid":
			if not _host:
				room_text_refused.emit(m.why)
		"voice":
			if _host and _peers.has(sender) and lobby.players[sender].voice != m.on:
				lobby.players[sender].voice = m.on
				_sync_lobby()
		"lounge":
			if _lounge:
				lounge_message.emit(sender if _host else 0, m.message.duplicate(true))
		"gift":
			if _host and _present(sender) and _spend("gift", _player_id(sender), 1.0, GIFT_RATE_IN):
				_pass_gift(sender, m.target, m.message)
		"gift_from":
			if not _host and _link != null and m.target == _player_id(local_slot()) and m.id != m.target \
					and _present(local_slot()) and _present(_slot_of_player(m.id)) and _spend("gift", m.id, 1.0, GIFT_RATE_IN):
				_receive_gift(m.id, m.message)
		"vote_open", "vote_cast", "vote_state", "vote_end", "vote_stop":
			_on_vote(m, sender)
		"coop":
			if is_coop() and _present(sender) and _spend("coop", _player_id(sender), 1.0, COOP_RATE_IN):
				coop_message.emit(sender, m.message)
		"minigame":
			if _minigames and state in [S.WAITING, S.LOBBY] and _present(sender) and (m.message.op in Proto.HOST_OPS) != _host \
					and _spend_minigame(sender, m.message.op):
				minigame_message.emit(sender, m.message)


func _take_lobby(l: Dictionary) -> void:
	for p: Dictionary in l.players:
		_check_ids(p)
	l["code"] = _room.get("code", "")
	l.settings = Proto.clean_settings(l.settings, DEFAULT_SETTINGS, _content_ids("arena_ids"))
	_slot = int(l.get("you", _slot))
	l.erase("you")
	l.players[0].connected = not _interrupted
	l.players[_slot].connected = true
	lobby = l
	_settings = l.settings
	_lounge = l.get("lounge", false)
	_minigames = l.get("minigames", false)


func _apply_loadout(slot: int, wanted: Dictionary) -> void:
	if slot < 0 or slot >= lobby.players.size():
		return
	var p: Dictionary = lobby.players[slot]
	p.name = Proto.clean_name(wanted.name)
	_take_friend_code(p, wanted)
	var next := {"kind": p.get("kind", "human")}
	_copy_loadout(wanted, next)
	# Refused: the seat keeps what it has. The sender finds out from the rules in the next lobby.
	if _check_rules(next, _seat_rules()) != "" or _same_loadout(next, p):
		return
	_copy_loadout(next, p)
	p.ready = false


static func _copy_loadout(from: Dictionary, to: Dictionary) -> void:
	to["char"] = from.char
	to["rarity"] = from.rarity
	to["gear"] = from.get("gear", {}).duplicate()
	if from.has("custom"):
		to["custom"] = from.custom.duplicate(true)
	else:
		to.erase("custom")


static func _same_loadout(a: Dictionary, b: Dictionary) -> bool:
	return a.char == b.char and a.rarity == b.rarity and a.get("gear", {}) == b.get("gear", {}) and a.get("custom", {}) == b.get("custom", {})


## Replaces everything unknown. "bad_custom" when a custom fighter was sent that breaks the budget or names
## something that does not exist. Numbers in it never count unless the creator could have produced them.
func _check_ids(p: Dictionary) -> String:
	var why := ""
	if p.has("custom"):
		var build: Dictionary = {}
		if p.custom is Dictionary and p.get("kind", "human") != "cpu":
			build = load("res://Scripts/story/custom_fighter.gd").validated(p.custom)
		p.erase("custom")
		if not build.is_empty():
			p["custom"] = build
			p.char = build.base
			p.rarity = "standard"
			p["gear"] = build.gear.duplicate()
			return ""
		why = "bad_custom"
	var chars := _content_ids("character_ids")
	var rarities := _content_ids("rarity_ids")
	if not chars.is_empty() and not chars.has(p.char) and not (p.char == "random" and p.get("kind") == "cpu"):
		p.char = "noel" if chars.has("noel") else chars[0]
	if p.char == Proto.GEORGES[0]:
		p.rarity = Proto.GRANDMASTER
	elif not rarities.is_empty() and not rarities.has(p.rarity):
		p.rarity = "standard" if rarities.has("standard") else rarities[0]
	p["gear"] = _clean_gear(p.get("gear", {}), p.char)
	return why


## A fighter the rules exclude is replaced as well. Returns why, or "" when the choice stands.
func _check_rules(p: Dictionary, rules: Dictionary) -> String:
	var why := _check_ids(p)
	if p.has("custom") and not rules.custom_fighters:
		why = "no_custom"
	elif not Proto.character_allowed(p.char, rules.no_george):
		why = "no_george"
	if why != "":
		p.erase("custom")
		p.merge({"char": "random" if p.get("kind") == "cpu" else "noel", "rarity": "standard", "gear": {}}, true)
	return why


## Nobody fights in the lounge, so everybody may sit there.
func _seat_rules(settings: Dictionary = {}) -> Dictionary:
	if _lounge:
		return {"no_george": 0, "custom_fighters": true}
	var from: Dictionary = settings if not settings.is_empty() else lobby.get("settings", DEFAULT_SETTINGS)
	return {"no_george": int(from.get("no_george", DEFAULT_SETTINGS.no_george)), "custom_fighters": from.get("custom_fighters") == true}


static func _rejection(why: String, rules: Dictionary) -> String:
	return REJECTED.no_george[clampi(rules.no_george, 1, 2)] if why == "no_george" else REJECTED[why]


## The host has the last word on the rules, so a choice made before they were known may have to go.
func _obey_rules() -> void:
	if lobby.is_empty() or state not in [S.LOBBY, S.WAITING]:
		return
	var rules := _seat_rules()
	var why := _check_rules(_me.duplicate(true), rules)
	if why == "":
		return
	var next := {"name": _me.name, "char": "noel", "rarity": "standard"}
	var save := get_node_or_null("/root/Save")
	if save != null:
		next.merge(save.equipped(), true)
	next["gear"] = _local_gear(str(next.char))
	if _check_rules(next, rules) != "":
		next["gear"] = _local_gear(next.char)
	_me = next
	_apply_loadout(local_slot(), _me)
	if not _host:
		_send(_loadout_message())
	var content := get_node_or_null("/root/Content")
	var who: String = content.character(_me.char).get("name", "") if content != null else ""
	loadout_rejected.emit(why, _rejection(why, rules) + (" You are playing %s now." % who if who != "" else ""))


func _sync_lobby() -> void:
	for slot: int in _peers.keys():
		var snapshot := lobby.duplicate(true)
		snapshot["you"] = slot
		_send_to(slot, {"t": "lobby", "lobby": snapshot})
	lobby_changed.emit(lobby)


func _check_all_ready() -> void:
	if not _host or state not in [S.LOBBY, S.WAITING] or _lounge or _minigames or not _start.is_empty() or _any_interrupted() or lobby.players.size() < 2:
		return
	for p: Dictionary in lobby.players:
		if not p.ready or not p.connected:
			return
	if is_coop():
		if _coop_can_start():
			_begin_match()
		return
	if not _opponents_exist():
		return
	_choose_arena()


## `pick`: the arena everybody agreed on. Empty when the settings decide alone.
func _begin_match(pick: String = "") -> void:
	_match_counter = (_match_counter % 65000) + 1
	if _match_counter == 1:
		_match_counter = 1 + randi() % 30000
	var nonce := Box.random_hex(16)
	_start = {"mid": _match_counter, "n": nonce, "lobby": lobby.duplicate(true), "at": Time.get_ticks_msec(), "acks": {}}
	if pick != "":
		_start.lobby["pick"] = pick
	_send({"t": "start", "mid": _match_counter, "commit": nonce.sha256_text(), "lobby": _start.lobby})
	_finish_start()


func _on_start(m: Dictionary) -> void:
	var mine_slot := local_slot()
	var willing: bool = (state == S.LOBBY and lobby.players[mine_slot].ready) or (state == S.RESULTS and _votes[mine_slot] == true)
	if not willing or m.lobby.players.size() != lobby.players.size() or m.lobby.get("lounge", false) or m.lobby.get("minigames", false):
		_send({"t": "start_fail", "mid": m.mid, "why": "not_ready"})
		return
	var l: Dictionary = m.lobby
	if l.settings != lobby.settings or l.get("coop", {}) != lobby.get("coop", {}):
		_send({"t": "start_fail", "mid": m.mid, "why": "rules"})
		return
	if not _pick_ok(l):
		_send({"t": "start_fail", "mid": m.mid, "why": "arena"})
		return
	for i in l.players.size():
		var current: Dictionary = lobby.players[i]
		var proposed: Dictionary = l.players[i]
		for key: String in ["char", "rarity", "gear", "kind", "team", "difficulty", "custom"]:
			if proposed.get(key) != current.get(key):
				_send({"t": "start_fail", "mid": m.mid, "why": "loadout"})
				return
		# The host's word is not enough: nobody is made to fight somebody the agreed rules exclude.
		if _check_rules(proposed.duplicate(true), _seat_rules(l.settings)) != "":
			_send({"t": "start_fail", "mid": m.mid, "why": "rules"})
			return
	var mine := {}
	_copy_loadout(_me, mine)
	_check_ids(mine)
	if not _same_loadout(l.players[mine_slot], mine):
		_send({"t": "start_fail", "mid": m.mid, "why": "loadout"})
		return
	_start = {"mid": m.mid, "n": Box.random_hex(16), "commit": m.commit, "lobby": l.duplicate(true), "at": Time.get_ticks_msec()}
	_send({"t": "start_ack", "mid": m.mid, "n": _start.n})


func _on_start_ack(m: Dictionary, sender: int = 1) -> void:
	if _start.acks.has(sender):
		return
	_start.acks[sender] = m.n
	_finish_start()


func _on_start_go(m: Dictionary) -> void:
	if (m.n as String).sha256_text() != _start.commit:
		_send({"t": "start_fail", "mid": m.mid, "why": "commit"})
		_cancel_start()
		return
	var nonces: Array = m.get("nonces", [])
	if nonces.size() != _start.lobby.players.size() or nonces[local_slot()] != _start.n or nonces[0] != m.n:
		_send({"t": "start_fail", "mid": m.mid, "why": "commit"})
		_cancel_start()
		return
	for i in nonces.size():
		if (_start.lobby.players[i].get("kind") == "cpu") != (nonces[i] == ""):
			_send({"t": "start_fail", "mid": m.mid, "why": "commit"})
			_cancel_start()
			return
	var cfg := _build_cfg(_start.lobby, _seed_nonces(nonces))
	if cfg.is_empty():
		_send({"t": "start_fail", "mid": m.mid, "why": "coop"})
		_cancel_start()
		return
	if _cfg_check(cfg) != m.check:
		_send({"t": "start_fail", "mid": m.mid, "why": "mismatch"})
		_cancel_start()
		_fail("content")
		return
	# The host locked these fighters. A change made while the go-ahead was on its way comes too late,
	# and keeping it would make this side refuse every rematch.
	var agreed: Dictionary = _start.lobby.players[local_slot()]
	_copy_loadout(agreed, _me)
	_copy_loadout(agreed, lobby.players[local_slot()])
	_enter_match(cfg, m.mid)


func _cancel_start() -> void:
	_start = {}
	if _host and not _ballot.is_empty():
		_stop_vote("start")
		return
	if state in [S.LOBBY, S.WAITING] and not lobby.is_empty():
		for p: Dictionary in lobby.players:
			p.ready = p.get("kind") == "cpu"
		if _host:
			_sync_lobby()
		else:
			lobby_changed.emit(lobby)
	elif state == S.RESULTS:
		_reset_votes()
		_broadcast_votes()


static func _seed_from(host_nonce: String, guest_nonce: String) -> int:
	return (host_nonce + guest_nonce).sha256_text().left(8).hex_to_int() & 0x7FFFFFFF


func _build_cfg(l: Dictionary, rng_seed: int) -> Dictionary:
	var arena: String = l.get("pick", "")
	if arena == "":
		arena = l.settings.arena
		if arena == "random" or l.settings.arena_mode == "random":
			var ids := _arena_pool(l.settings, l.get("recent", []), 1)
			ids.sort()
			arena = "dojo" if ids.is_empty() else str(ids[rng_seed % ids.size()])
	var players := []
	var rules := _seat_rules(l.settings)
	var chars := Array(_content_ids("character_ids")).filter(func(id: String) -> bool: return Proto.character_allowed(id, rules.no_george))
	chars.sort()
	for p: Dictionary in l.players:
		var cpu: bool = p.get("kind") == "cpu"
		var char_id: String = p.char
		if char_id == "random":
			char_id = "noel" if chars.is_empty() else str(chars[(rng_seed + int(p.slot) * 7919) % chars.size()])
		# A custom fighter only borrows the body. The tier belongs to Master George himself.
		var rarity: String = "standard" if p.has("custom") else Proto.GRANDMASTER if char_id == Proto.GEORGES[0] else p.rarity
		players.append({"name": p.name, "char": char_id, "rarity": rarity,
			"kind": "cpu" if cpu else "human" if p.slot == local_slot() else "remote", "local_slot": 0,
			"team": int(p.get("team", 0)), "difficulty": p.get("difficulty", "normal"), "gear": p.get("gear", {}).duplicate()})
		if p.has("custom"):
			players[-1]["custom"] = p.custom.duplicate(true)
	var cfg := Proto.clean_settings(l.settings, DEFAULT_SETTINGS, _content_ids("arena_ids"))
	cfg.merge({"seed": rng_seed, "arena": arena, "mode": "online", "players": players}, true)
	if l.has("coop"):
		# After a round, both sides work out the next one from the result their own session holds.
		return load(COOP_RULES).build(cfg, l.coop, _session if state == S.RESULTS else null)
	return cfg


func _cfg_check(cfg: Dictionary) -> String:
	var content := get_node_or_null("/root/Content")
	var parts := [cfg.seed, cfg.arena, cfg.stocks, cfg.time, cfg.balanced, cfg.weapons, cfg.weapon_interval,
		cfg.get("ultimates", true), cfg.get("bonuses", true), cfg.get("friendly_fire", false), cfg.get("difficulty", "normal"),
		cfg.get("no_george", DEFAULT_SETTINGS.no_george), cfg.get("custom_fighters", false)]
	for p: Dictionary in cfg.players:
		parts.append([p.name, p.char, p.rarity, p.get("kind") == "cpu", p.get("team", 0), p.get("difficulty", "normal"), p.get("gear", {}), p.get("custom", {})])
	if cfg.has("coop"):
		# Everything the cooperative rules added: enemies, objectives, the carried state. Only the seat view differs.
		var whole := cfg.duplicate()
		whole.erase("local_slot")
		whole.players = cfg.players.map(func(p: Dictionary) -> Dictionary: return p.merged({"kind": p.get("kind") == "cpu"}, true))
		parts.append(whole)
	if content != null:
		parts.append(content.loadouts_for(cfg))
	return JSON.stringify(parts, "", true).sha256_text()


func _enter_match(cfg: Dictionary, mid: int) -> void:
	_start = {}
	_my_result = {}
	_peer_result = {}
	_results = {}
	_reset_votes()
	_ballot = {}
	_partner_gone = false
	if not is_coop():
		_note_arena(str(cfg.arena))
	_multi = cfg.players.size() != 2 or cfg.has("coop")
	for p: Dictionary in lobby.players:
		p.ready = p.get("kind") == "cpu"
		_multi = _multi or p.get("kind") == "cpu"
	if _multi:
		_session = load(COOP_SESSION if cfg.has("coop") else "res://Networking/multi_session.gd").new()
		_session.outgoing.connect(_send_session_packet)
	else:
		_session = Rollback.new()
		_session.send_unreliable = func(b: PackedByteArray) -> void:
			if _host:
				for peer: Dictionary in _peers.values():
					if peer.link != null:
						peer.link.send_input(b)
			elif _link != null:
				_link.send_input(b)
		_session.send_reliable = func(what: Variant) -> void:
			if what is PackedByteArray:
				if _host:
					for peer: Dictionary in _peers.values():
						if peer.link != null:
							peer.link.send_ctl(what)
				elif _link != null:
					_link.send_ctl(what)
			else:
				_send(what)
	_session.configure(mid, local_slot(), cfg.players.size(), _host)
	_session.ping_ms = ping_ms()
	_session.jitter_ms = roundi(_jitter)
	_session.quality = _quality
	_session.pump_network = _poll
	_set_state(S.IN_MATCH)
	match_starting.emit(cfg.duplicate(true), local_slot())


func _end_session() -> void:
	if _session != null and not _session.finished:
		_session.finish()
		_linger_until = Time.get_ticks_msec() + LINGER_MS


# ---- Results ----

func _compare_results() -> void:
	if _my_result.is_empty():
		return
	for slot: int in _results.keys():
		var other: Dictionary = _results[slot]
		var agreed: bool = _my_result.winner == other.winner and _my_result.stocks == other.stocks and _my_result.kos == other.kos
		result_checked.emit(agreed, {"mine": _my_result.duplicate(), "peer": other.duplicate(), "slot": slot})
		_results.erase(slot)


func _check_rematch() -> void:
	if not _host or state != S.RESULTS or not _start.is_empty() or _any_interrupted():
		return
	for p: Dictionary in lobby.players:
		if not p.connected or _votes[p.slot] != true:
			return
	if not is_coop():
		_choose_arena()
	elif _coop_can_start():
		_begin_match()


func _go_lobby() -> void:
	_end_session()
	_start = {}
	_ballot = {}
	_partner_gone = false
	if _host and not _lounge:
		for i in range(lobby.players.size() - 1, 0, -1):
			if lobby.players[i].get("kind") != "cpu" and not _peers.has(i):
				_remove_slot(i)
	_reset_votes()
	for p: Dictionary in lobby.players:
		p.ready = p.get("kind") == "cpu"
	_set_state(S.LOBBY if has_peer() or not _host else S.WAITING)
	if _host:
		_sync_lobby()
	else:
		lobby_changed.emit(lobby)
	returned_to_lobby.emit()


func _set_state(s: int) -> void:
	if state != s:
		state = s
		state_changed.emit(s)


func _enter_phase(p: String) -> void:
	_phase = p
	_phase_at = Time.get_ticks_msec()


func _mark(key: String) -> void:
	diagnostics[key] = Time.get_ticks_msec() - int(diagnostics.get("began", 0))


## `text_key`: another entry of TEXT that explains this case better.
func _fail(kind: String, info: String = "", text_key: String = "") -> void:
	var text := message_for(kind if text_key == "" else text_key, _version(), info, Browser.active())
	_reset()
	_set_state(S.OFFLINE)
	room_error.emit(kind, text)


static func message_for(key: String, mine: String, theirs: String, web: bool) -> String:
	var text: String = Browser.TEXT.get(key, TEXT[key]) if web else TEXT[key]
	if key == "version":
		text = text % [mine, Proto.clean_name(theirs)]
		if web:
			# A page is as old as the browser's copy of it. The updater of the other builds does not exist here.
			text += " The host has to update." if mine.naturalnocasecmp_to(theirs) > 0 else " Reload this page to update."
	return text


func _reset() -> void:
	_generation += 1
	_close_signaling()
	_drop_attempt()
	for nonce: String in _attempts.keys():
		_drop_host_attempt(nonce)
	for link: RefCounted in _pending.keys():
		link.close()
	_pending.clear()
	for p: Dictionary in _peers.values():
		if p.link != null:
			_retire(p.link)
	_peers.clear()
	if _link != null:
		_retire(_link)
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
	_results = {}
	_votes = [null, null]
	_ping = -1.0
	_jitter = 0.0
	_quality = 0
	lobby = {}
	_budgets.clear()
	_host = false
	_lounge = false
	_minigames = false
	_minigame_locked = false
	minigame_playing = false
	_ballot = {}
	_coop_options = {}
	_partner_gone = false
	_multi = false
	_slot = 0


func _run_job(work: RefCounted, done: Callable) -> void:
	_jobs.append([work, done, _generation])


func _reap_jobs() -> void:
	for i in range(_jobs.size() - 1, -1, -1):
		var j: Array = _jobs[i]
		if not j[0].is_alive():
			_jobs.remove_at(i)
			var made: Variant = j[0].wait_to_finish()
			if j[2] == _generation:
				j[1].call(made)


func _content_ids(method: String) -> PackedStringArray:
	var content := get_node_or_null("/root/Content")
	return content.call(method) if content != null else PackedStringArray()


func _version() -> String:
	var content := get_node_or_null("/root/Content")
	return str(content.game_version()).left(24) if content != null else "0"


func _content_hash() -> String:
	var content := get_node_or_null("/root/Content")
	return str(content.content_hash()).left(128) if content != null else ""

func _can_edit() -> bool:
	return _host and not _minigame_locked and _ballot.is_empty() and not lobby.is_empty() and state in [S.LOBBY, S.WAITING]


func add_cpu(char_id: String, difficulty: String, team: int = 0) -> void:
	if not _can_edit() or _lounge or is_coop() or lobby.players.size() + _reserved_joins() >= _seats():
		return
	if not Proto.is_id(char_id, 32) or difficulty not in Proto.DIFFICULTIES or team < 0 or team > 3 or not _cpu_allowed(char_id):
		return
	var p := _new_player(lobby.players.size(), {"name": "CPU", "char": char_id, "rarity": "standard"})
	p.kind = "cpu"
	p.difficulty = difficulty
	p.team = team
	_check_rules(p, _seat_rules())
	lobby.players.append(p)
	_roster_changed()


func _cpu_allowed(char_id: String) -> bool:
	var rules := _seat_rules()
	if Proto.character_allowed(char_id, rules.no_george):
		return true
	loadout_rejected.emit("no_george", _rejection("no_george", rules))
	return false


func remove_cpu(slot: int) -> void:
	if not _can_edit() or slot <= 0 or slot >= lobby.players.size() or lobby.players[slot].get("kind") != "cpu":
		return
	_remove_slot(slot)
	_roster_changed()


func set_cpu(slot: int, char_id: String, difficulty: String, team: int) -> void:
	if not _can_edit() or slot <= 0 or slot >= lobby.players.size() or lobby.players[slot].get("kind") != "cpu":
		return
	if not Proto.is_id(char_id, 32) or difficulty not in Proto.DIFFICULTIES or team < 0 or team > 3 or not _cpu_allowed(char_id):
		return
	var p: Dictionary = lobby.players[slot]
	p.char = char_id
	p.rarity = "standard" # a CPU that was Master George does not keep his tier
	p.difficulty = difficulty
	p.team = team
	_check_rules(p, _seat_rules())
	_roster_changed()


func set_team(slot: int, team: int) -> void:
	if not _can_edit() or is_coop() or slot < 0 or slot >= lobby.players.size() or team < 0 or team > 3:
		return
	if lobby.players[slot].get("team", 0) == team:
		return
	lobby.players[slot].team = team
	_roster_changed()


func _new_player(slot: int, identity: Dictionary) -> Dictionary:
	var p := {"slot": slot, "id": Box.random_hex(8), "name": Proto.clean_name(identity.get("name", "Player")), "char": identity.get("char", "noel"),
		"rarity": identity.get("rarity", "standard"), "gear": identity.get("gear", {}).duplicate(), "kind": "human",
		"team": 0, "difficulty": "normal", "ready": false, "connected": true, "voice": false}
	if identity.has("custom"):
		p["custom"] = identity.custom.duplicate(true)
	return p


func _roster_changed() -> void:
	_invalidate_start()
	for p: Dictionary in lobby.players:
		p.ready = p.get("kind") == "cpu"
	_sync_lobby()


func _invalidate_start() -> void:
	if not _start.is_empty():
		_send({"t": "start_fail", "mid": _start.mid, "why": "rules"})
		_cancel_start()


func _remove_slot(slot: int) -> void:
	lobby.players.remove_at(slot)
	var shifted := {}
	for old: int in _peers.keys():
		if old != slot:
			var next := old - 1 if old > slot else old
			var peer: Dictionary = _peers[old]
			peer.slot = next
			shifted[next] = peer
	_peers = shifted
	for a: Dictionary in _attempts.values() + _pending.values():
		if int(a.get("slot", -1)) > slot:
			a.slot -= 1
	for i in lobby.players.size():
		lobby.players[i].slot = i


func _local_gear(char_id: String) -> Dictionary:
	var save := get_node_or_null("/root/Save")
	return _clean_gear(save.gear_for(char_id), char_id) if save != null and save.has_method("gear_for") else {}


func _clean_gear(raw: Variant, char_id: String) -> Dictionary:
	if not Proto.gear_shape_ok(raw):
		return {}
	if _gear_catalog.is_empty():
		# Only IDs from shipped definitions can select modifiers. Peers never supply stats.
		if FileAccess.file_exists("res://Data/shop.json"):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://Data/shop.json"))
			if parsed is Dictionary and parsed.get("items") is Array:
				for item: Variant in parsed.items:
					if item is Dictionary and item.get("category") in Proto.GEAR_KEYS and Proto.is_id(item.get("id"), 40):
						_gear_catalog[str(item.category) + ":" + str(item.id)] = true
		_gear_catalog["outfit:classic"] = true
		_gear_catalog["outfit:quarter_zip"] = true
	var out := {}
	for key: String in raw:
		var id: String = raw[key]
		if id == "" or not _gear_catalog.has(key + ":" + id):
			continue
		if key == "outfit" and id == "quarter_zip" and char_id != "kyle":
			continue
		out[key] = id
	return out


func _loadout_message() -> Dictionary:
	var m := {"t": "loadout", "char": _me.char, "rarity": _me.rarity, "name": _me.name, "gear": _me.get("gear", {})}
	if _me.has("custom"):
		m["custom"] = _me.custom
	var code := _friend_code()
	if code != "":
		m["friend_code"] = code
	return m


## The public half of a persistent identity. It proves nothing by itself, Friends checks who is behind it.
func _friend_code() -> String:
	var friends := get_node_or_null("/root/Friends")
	var code: Variant = friends.wire_code() if friends != null and friends.has_method("wire_code") else ""
	return code if Proto.is_hex(code, Proto.FRIEND_CODE) else ""


## The first code stays for the visit, and nobody can take the one of somebody who is already here.
func _take_friend_code(seat: Dictionary, from: Dictionary) -> void:
	var code: Variant = from.get("friend_code")
	if seat.has("friend_code") or not Proto.is_hex(code, Proto.FRIEND_CODE):
		return
	for p: Dictionary in lobby.get("players", []):
		if p.get("friend_code") == code:
			return
	seat["friend_code"] = code


func _save() -> Node:
	return get_node_or_null("/root/Save")


func send_lounge(message: Dictionary, target: int = -1) -> void:
	if not _lounge or lobby.is_empty() or not Proto.lounge_ok(message):
		return
	var packet := {"t": "lounge", "message": message.duplicate(true)}
	if _host:
		if target < -1 or target >= lobby.players.size():
			return
		if target == -1:
			_send(packet)
		elif target > 0:
			_send_to(target, packet)
		if target in [-1, 0]:
			lounge_message.emit(0, message.duplicate(true))
	elif target in [-1, 0] and _welcomed:
		_send(packet)


# ---- Addressed gifts ----

func _receive_gift(id: String, message: Dictionary) -> void:
	# Signed offers retry automatically. Keep wallet I/O off the combat clock
	# and limit expensive incoming payments separately from handshakes.
	if state == S.IN_MATCH or minigame_playing:
		return
	gift_message.emit(id, message)


func allow_new_payment(id: String) -> bool:
	return _spend("gift_payment", id, 1.0, [1.0 / 3.0, 1.0])


## True only means the link accepted the message. Only the recipient's signed receipt proves delivery.
func send_gift(target_id: String, message: Dictionary) -> bool:
	var me := local_slot()
	if not in_room() or not _present(me) or target_id == _player_id(me) or not _present(_slot_of_player(target_id)):
		return false
	var clean := Proto.clean_gift(message)
	if clean.is_empty() or not _spend("gift", _player_id(me), 1.0, GIFT_RATE):
		return false
	if _host:
		return _pass_gift(me, target_id, clean)
	return _link != null and _link.send_ctl(Proto.encode_ctl({"t": "gift", "target": target_id, "message": clean}))


## Only the host relays. Resolve the visit ID at delivery time, since seats can move or be reused.
func _pass_gift(sender: int, target_id: String, message: Dictionary) -> bool:
	var target := _slot_of_player(target_id)
	if sender == target or not _present(target):
		return false
	var id := _player_id(sender)
	if target == 0:
		_receive_gift(id, message)
		return true
	return _send_to(target, {"t": "gift_from", "id": id, "target": target_id, "message": message})


# ---- Host-run minigames ----

func set_minigames(on: bool) -> bool:
	if not _can_edit() or _lounge or is_coop() or not _start.is_empty():
		return false
	if _minigames != on:
		_minigames = on
		lobby.minigames = on
		_roster_changed()
	return true


## Freeze new admissions and loadout edits during a round. An interrupted player keeps their seat.
func set_minigame_locked(on: bool) -> bool:
	if not _host or not _minigames or not in_room():
		return false
	_minigame_locked = on
	return true


## The host may address one guest or all connected guests. Guest commands always go to the host.
func send_minigame(message: Dictionary, target: int = -1) -> bool:
	if not _minigames or state not in [S.WAITING, S.LOBBY] or not in_room() or target < -1 or target >= lobby.players.size():
		return false
	var clean := Proto.clean_minigame(message)
	if clean.is_empty() or (clean.op in Proto.HOST_OPS) != _host:
		return false
	var packet := Proto.encode_ctl({"t": "minigame", "message": clean})
	if not _host:
		return target in [-1, 0] and _present(0) and _link != null and _spend_minigame(local_slot(), clean.op) and _link.send_ctl(packet)
	var sent := false
	for slot: int in _peers:
		if (target == -1 or slot == target) and _present(slot):
			if _peers[slot].link.send_ctl(packet):
				sent = true
	return sent


func _spend_minigame(slot: int, op: String) -> bool:
	if slot == 0:
		return _spend("mini_host", _player_id(0), 1.0, MINI_HOST_RATE_IN)
	var rate := MINI_INPUT_RATE if op == "input" else MINI_COMMAND_RATE
	return _spend("mini_" + op, _player_id(slot), 1.0, rate)


# ---- Arena voting ----
# The host keeps the count. The order is: open, picks, end (with the number that settles ties), then the normal start.

## {} when nothing is voted on, else {vid, options, picks, done, ends_ms, result, tied}. picks and done have one entry per
## slot, a pick is an arena id or "". `result` is set as soon as the winner is known, ends_ms is in Time.get_ticks_msec().
func arena_vote() -> Dictionary:
	if _ballot.is_empty():
		return {}
	return {"vid": _ballot.vid, "options": _ballot.options.duplicate(), "picks": _ballot.picks.duplicate(), "done": _ballot.done.duplicate(),
		"ends_ms": _ballot.ends, "result": _ballot.result, "tied": _ballot.tied.duplicate()}


## `arena` "" takes the pick back. done = this player needs no more time. False when it was not counted.
func cast_arena_vote(arena: String, done: bool = true) -> bool:
	if _ballot.is_empty() or _ballot.result != "" or (arena != "" and arena not in _ballot.options) or not in_room():
		return false
	var me := local_slot()
	if _ballot.picks[me] == arena and _ballot.done[me] == done:
		return true
	if not _spend("vote", _player_id(me), 1.0, VOTE_RATE):
		return false
	if _host:
		_count_vote(me, arena, done)
		return true
	if not _link.send_ctl(Proto.encode_ctl({"t": "vote_cast", "vid": _ballot.vid, "arena": arena, "done": done})):
		return false
	_ballot.picks[me] = arena
	_ballot.done[me] = done
	arena_vote_changed.emit(arena_vote())
	return true


## Host only. Everybody goes back to the lobby.
func cancel_arena_vote() -> void:
	if _host and _start.is_empty():
		_stop_vote("host")


## The arenas these rules allow. With arena_fresh, the ones played last are left out while at least `keep` remain.
func _arena_pool(settings: Dictionary, recent: Array, keep: int = 3) -> Array:
	return ArenaBook.pool(settings, recent, get_node_or_null("/root/Content"), keep)


func _choose_arena() -> void:
	if lobby.settings.arena_mode != "vote":
		_begin_match()
		return
	var options := _arena_pool(lobby.settings, lobby.recent)
	if options.size() < 2:
		_begin_match("dojo" if options.is_empty() else str(options[0]))
		return
	var count := int(lobby.settings.arena_count)
	if count > 0 and options.size() > count:
		var drawn := options.duplicate()
		drawn.shuffle()
		drawn = drawn.slice(0, count)
		options = options.filter(func(id: String) -> bool: return id in drawn)
	_ballot_serial = (_ballot_serial % 65000) + 1
	_ballot = _new_ballot(_ballot_serial, options, int(lobby.settings.vote_time) * 1000)
	_ballot["n"] = Box.random_hex(16)
	for slot: int in _peers.keys():
		_send_ballot(slot)
	_vote_opened()


func _new_ballot(vid: int, options: Array, ms: int) -> Dictionary:
	var ballot := {"vid": vid, "options": options, "picks": [], "done": [], "ends": Time.get_ticks_msec() + ms, "result": "", "tied": [], "reveal": 0}
	for p: Dictionary in lobby.players:
		ballot.picks.append("")
		ballot.done.append(p.get("kind") == "cpu")
	return ballot


## A rematch votes again. The room is a lobby for that time, with everybody ready.
func _vote_opened() -> void:
	if state == S.RESULTS:
		_end_session()
		_my_result = {}
		_results.clear()
		_reset_votes()
		for p: Dictionary in lobby.players:
			p.ready = true
		_set_state(S.LOBBY if has_peer() or not _host else S.WAITING)
	arena_vote_opened.emit(arena_vote())


func _send_ballot(slot: int) -> void:
	_send_to(slot, {"t": "vote_open", "vid": _ballot.vid, "commit": (_ballot.n as String).sha256_text(),
		"ms": _ballot_left(), "options": _ballot.options})


func _ballot_left() -> int:
	return clampi(int(_ballot.ends) - Time.get_ticks_msec(), 0, 60000)


## Somebody who was gone for a moment gets the vote as it stands now.
func _repeat_vote(slot: int) -> void:
	if _ballot.is_empty():
		return
	_send_ballot(slot)
	if _ballot.result != "":
		_send_to(slot, _vote_result())
	else:
		_send_to(slot, _vote_count())


func _vote_count() -> Dictionary:
	return {"t": "vote_state", "vid": _ballot.vid, "ms": _ballot_left(), "picks": _ballot.picks, "done": _ballot.done}


func _vote_result() -> Dictionary:
	return {"t": "vote_end", "vid": _ballot.vid, "n": _ballot.n, "arena": _ballot.result, "picks": _ballot.picks}


func _count_vote(slot: int, arena: String, done: bool) -> void:
	_ballot.picks[slot] = arena
	_ballot.done[slot] = done
	_send(_vote_count())
	arena_vote_changed.emit(arena_vote())
	if not _ballot.done.has(false):
		_close_vote()


func _run_vote(now: int) -> void:
	if _ballot.is_empty():
		return
	if _ballot.result == "":
		if now >= _ballot.ends:
			_close_vote()
	elif now >= _ballot.reveal and _start.is_empty() and not _any_interrupted():
		_begin_match(_ballot.result)


func _close_vote() -> void:
	var won := Proto.vote_winner(_ballot.options, _ballot.picks, _ballot.n)
	_ballot.result = won.arena
	_ballot.tied = won.tied
	_ballot.reveal = Time.get_ticks_msec() + REVEAL_MS
	_send(_vote_result())
	arena_vote_closed.emit(_ballot.result)


func _stop_vote(why: String) -> void:
	if not _host or _ballot.is_empty():
		return
	_send({"t": "vote_stop", "vid": _ballot.vid, "why": why})
	_ballot = {}
	for p: Dictionary in lobby.players:
		p.ready = p.get("kind") == "cpu"
	_sync_lobby()
	arena_vote_closed.emit("")


func _on_vote(m: Dictionary, sender: int) -> void:
	if _host:
		if m.t == "vote_cast" and not _ballot.is_empty() and m.vid == _ballot.vid and _ballot.result == "" and _peers.has(sender) \
				and (m.arena == "" or m.arena in _ballot.options) and _spend("vote", _player_id(sender), 1.0, VOTE_RATE_IN):
			_count_vote(sender, m.arena, m.done)
		return
	match m.t:
		"vote_open":
			var known: bool = _ballot.get("vid") == m.vid and _ballot.get("commit") == m.commit
			if known:
				_ballot.ends = Time.get_ticks_msec() + int(m.ms)
				return
			if not _vote_expected(m.options):
				_send({"t": "ready", "on": false})
				return
			_ballot = _new_ballot(m.vid, m.options, m.ms)
			_ballot["commit"] = m.commit
			_vote_opened()
		"vote_state", "vote_end":
			if m.vid != _ballot.get("vid") or _ballot.result != "" or m.picks.size() != lobby.players.size() \
					or not m.picks.all(func(id: String) -> bool: return id == "" or id in _ballot.options):
				return
			_ballot.picks = m.picks
			if m.t == "vote_state":
				if m.done.size() == lobby.players.size():
					_ballot.done = m.done
				_ballot.ends = Time.get_ticks_msec() + int(m.ms)
				arena_vote_changed.emit(arena_vote())
				return
			var won := Proto.vote_winner(_ballot.options, m.picks, m.n)
			if (m.n as String).sha256_text() != _ballot.commit or won.arena != m.arena:
				_send({"t": "ready", "on": false}) # not what was agreed before the vote
				return
			_ballot.result = won.arena
			_ballot.tied = won.tied
			arena_vote_closed.emit(won.arena)
		"vote_stop":
			if m.vid == _ballot.get("vid"):
				_ballot = {}
				for p: Dictionary in lobby.players:
					p.ready = p.get("kind") == "cpu"
				arena_vote_closed.emit("")
			elif state == S.RESULTS:
				_go_lobby() # refused the rematch while the host was already opening the vote


## Only what the agreed rules offer can be voted on, and only by somebody who is ready.
func _vote_expected(options: Array) -> bool:
	var willing: bool = (state == S.LOBBY and lobby.players[local_slot()].ready) or (state == S.RESULTS and _votes[local_slot()] == true)
	if not willing or is_coop() or _lounge or _minigames or lobby.settings.arena_mode != "vote" or options.size() < 2:
		return false
	var pool := _arena_pool(lobby.settings, lobby.recent)
	var seen := {}
	for id: String in options:
		if seen.has(id) or id not in pool:
			return false
		seen[id] = true
	return true


func _pick_ok(l: Dictionary) -> bool:
	var pick: String = l.get("pick", "")
	if l.has("coop") or l.settings.arena_mode != "vote":
		return pick == ""
	return pick != "" and (pick == _ballot.get("result", "") or _arena_pool(l.settings, l.get("recent", [])) in [[pick], []])


## Both sides note the same arena, so "avoid recently played" means the same for everybody in the room.
func _note_arena(id: String) -> void:
	var list: Array = lobby.get("recent", []).duplicate()
	list.erase(id)
	list.push_front(id)
	lobby["recent"] = list.slice(0, Proto.RECENT_MAX)
	ArenaBook.note_played(_save(), id)


# ---- Cooperative rooms ----

## A private room for two. `extra` takes the options of create_room. False when `options` are not valid.
func host_coop(options: Dictionary, extra: Dictionary = {}) -> bool:
	if Proto.clean_coop(options).is_empty():
		return false
	create_room(extra.merged({"coop": options}, true))
	return true


func is_coop() -> bool:
	return lobby.has("coop")


## Host only, in the lobby or between two rounds. Both players have to agree again afterwards.
func set_coop(options: Dictionary) -> bool:
	if not _host or not is_coop() or state not in [S.WAITING, S.LOBBY, S.RESULTS]:
		return false
	var next := Proto.clean_coop(options)
	if next.is_empty():
		return false
	_invalidate_start()
	lobby.coop = next
	for p: Dictionary in lobby.players:
		p.ready = false
	_sync_lobby()
	if state == S.RESULTS:
		_reset_votes()
		_broadcast_votes()
	return true


## To the other player only, never echoed. True means that the link took it.
func send_coop(message: Dictionary) -> bool:
	if not is_coop() or not in_room() or not Proto.coop_ok(message):
		return false
	var other := 1 if _host else 0
	if not _present(other) or not _spend("coop", _player_id(local_slot()), 1.0, COOP_RATE):
		return false
	var packet := {"t": "coop", "message": message}
	return _send_to(other, packet) if _host else _link.send_ctl(Proto.encode_ctl(packet))


## "ok", "interrupted" while they can still come back, or "gone".
func coop_partner_state() -> String:
	if not is_coop() or _partner_gone or not has_peer():
		return "gone"
	return "interrupted" if _any_interrupted() else "ok"


## False for good once they are out of this fight, also when a CPU took over.
func coop_partner_present() -> bool:
	return coop_partner_state() != "gone"


## A CPU takes the seat of a partner who is gone, and the fight goes on from the tick where it stopped. During the
## reconnect window this ends the window. Works on both sides: without a host, this machine runs the CPUs.
func continue_coop_alone(difficulty: String = "hard") -> bool:
	if not _coop_running() or difficulty not in Proto.DIFFICULTIES or coop_partner_state() == "ok":
		return false
	var other := 1 if _host else 0
	if not _partner_gone:
		_peer_gone("timeout", other, true)
	return _session.take_over(other, difficulty)


## True once both have played a tick. Before that there is nothing to continue and a loss just ends the match.
func _coop_running() -> bool:
	return is_coop() and state == S.IN_MATCH and _session != null and not _session.finished and _session.tick > 0


func _coop_can_start() -> bool:
	return lobby.players.size() == Proto.COOP_SEATS and int(lobby.coop.get("page", -1)) < 0


func _seats() -> int:
	return Proto.COOP_SEATS if is_coop() else Proto.MAX_PLAYERS


func _grace() -> int:
	return COOP_GRACE_MS if _coop_running() else GRACE_MS


# ---- What others may know about the room ----

## Free seats somebody could take right now. 0 for guests and while the room is closed to newcomers.
func invite_slots() -> int:
	if not _can_edit() or not _start.is_empty() or _phase != "open":
		return 0
	return maxi(0, _seats() - lobby.players.size() - _reserved_joins())


## {} outside a room, else {code, kind, mode, players, max, joinable, host}.
func room_info() -> Dictionary:
	if lobby.is_empty() or state not in [S.WAITING, S.LOBBY, S.IN_MATCH, S.RESULTS]:
		return {}
	var kind := "coop" if is_coop() else "lounge" if _lounge else "minigames" if _minigames else "match"
	var count: int = lobby.players.size()
	var open: bool = invite_slots() > 0 if _host else state == S.LOBBY and _ballot.is_empty() and count < _seats()
	return {"code": lobby.code, "kind": kind, "mode": str(lobby.coop.get("mode", "")) if is_coop() else "",
		"players": count, "max": _seats(), "joinable": open, "host": _host}


# ---- Room text and voice ----
# Both go through the host, who knows every sender by their connection. Nothing is stored or logged.

## Everybody with a seat, without the CPUs: {slot, id, name, char, team, connected, voice, me}.
func room_members() -> Array:
	var out := []
	var players: Variant = lobby.get("players")
	if not players is Array:
		return out
	for slot in players.size():
		var p: Variant = players[slot]
		# A state change can expose a partial seat. Never invent a recipient ID or infer a connection.
		if not p is Dictionary or p.get("kind", "human") != "human" or p.get("slot") != slot or not Proto.is_hex(p.get("id"), 16):
			continue
		out.append({"slot": slot, "id": p.id, "name": p.get("name", "Player"), "char": p.get("char", "noel"),
				"team": p.get("team", 0), "connected": p.get("connected") == true, "voice": p.get("voice") == true, "me": slot == local_slot()})
	return out


func in_room() -> bool:
	return not lobby.is_empty() and state in [S.WAITING, S.LOBBY, S.IN_MATCH, S.RESULTS] and (_host or (_welcomed and not _interrupted))


## True when this player is in a team and one of the others in it is a connected person.
func can_team_talk() -> bool:
	for p: Dictionary in lobby.get("players", []):
		if p.get("kind") != "cpu" and p.slot != local_slot() and _same_side(p.slot, local_slot()) and _present(p.slot):
			return true
	return false


## Changes with every change of teams, connections or people. Take it when the player starts to write to the team
## and hand it to send_room_text: what was meant for the old team is then not sent to a new one.
func team_audience() -> String:
	return Proto.audience(lobby.get("players", []))


## The same for speech, where it also matters who has voice on. For send_voice, to the room as well as to the team.
func voice_audience() -> String:
	return Proto.audience(lobby.get("players", []), true)


## Returns "" when sent, otherwise offline, empty, no_team, changed or rate. The own line comes back through room_text.
func send_room_text(text: String, team_only: bool = false, audience: String = "") -> String:
	if not in_room():
		return "offline"
	var line := Proto.clean_text(text)
	if line == "":
		return "empty"
	if team_only and not can_team_talk():
		return "no_team"
	var now := team_audience() if team_only else ""
	if team_only and audience not in ["", now]:
		return "changed"
	var me := local_slot()
	if not _spend("text", _player_id(me), 1.0, TEXT_RATE):
		return "rate"
	if _host:
		_pass_text(me, line, team_only, now)
	else:
		_send({"t": "say", "text": line, "team": team_only, "aud": now})
		# Team delivery can be refused after a roster change. Wait for the host's echo.
		if not team_only:
			room_text.emit(me, _player_id(me), line, false)
	return ""


## The player's own switch. While it is off nothing is sent, and the host sends this player no voice either.
func set_voice(on: bool) -> void:
	if _voice_on == on:
		return
	_voice_on = on
	if lobby.is_empty() or local_slot() >= lobby.players.size():
		return
	lobby.players[local_slot()].voice = on
	if _host:
		_sync_lobby()
	else:
		_send({"t": "voice", "on": on})
		lobby_changed.emit(lobby)


## `payload`: one encoded frame, at most Proto.VOICE_MAX bytes. False when it was not sent.
func send_voice(payload: PackedByteArray, team_only: bool = false, audience: String = "") -> bool:
	if not _voice_on or payload.is_empty() or payload.size() > Proto.VOICE_MAX or not in_room() or not has_peer():
		return false
	var now := voice_audience()
	if (team_only and not can_team_talk()) or audience not in ["", now]:
		return false
	_voice_seq = (_voice_seq + 1) & 0xFFFF # a frame that is held back leaves a gap, like a lost one
	if not _spend_voice(_player_id(local_slot()), payload.size(), VOICE_RATE, VOICE_BYTES):
		return false
	if _host:
		return _pass_voice(0, payload, _voice_seq, team_only, now)
	return _link.send_voice(Proto.encode_voice(payload, _voice_seq, team_only, now))


## Host only. False when nobody but the sender may have it.
func _pass_text(sender: int, line: String, team_only: bool, aud: String) -> bool:
	if line == "" or (team_only and aud != team_audience()):
		return false
	var id := _player_id(sender)
	var heard := false
	for slot: int in _peers.keys():
		if slot != sender and _may_hear(sender, slot, team_only):
			_send_to(slot, {"t": "said", "id": id, "text": line, "team": team_only, "aud": aud})
			heard = true
	if sender == 0 or _may_hear(sender, 0, team_only):
		room_text.emit(sender, id, line, team_only)
		heard = heard or sender != 0
	if heard and team_only and sender != 0:
		_send_to(sender, {"t": "said", "id": id, "text": line, "team": true, "aud": aud})
	return heard


func _pass_voice(sender: int, payload: PackedByteArray, seq: int, team_only: bool, aud: String) -> bool:
	var packet := Proto.encode_voice(payload, seq, team_only, aud, _player_id(sender))
	var sent := false
	for slot: int in _peers.keys():
		if slot != sender and lobby.players[slot].voice and _may_hear(sender, slot, team_only):
			sent = _peers[slot].link.send_voice(packet) or sent
	return sent


## Both ends have to be connected right now, and in the same team for a team message.
func _may_hear(sender: int, listener: int, team_only: bool) -> bool:
	return _present(sender) and _present(listener) and (not team_only or _same_side(sender, listener))


func _present(slot: int) -> bool:
	var players: Array = lobby.get("players", [])
	if slot < 0 or slot >= players.size() or players[slot].get("kind") == "cpu" or not players[slot].connected:
		return false
	if not _host:
		return _welcomed and not _interrupted
	return slot == 0 or (_peers.has(slot) and not _peers[slot].interrupted and _peers[slot].link != null)


func _on_voice_channel(link: RefCounted, b: PackedByteArray) -> void:
	if lobby.is_empty():
		return
	if _host:
		var sender := _slot_for(link)
		if sender < 1 or not lobby.players[sender].voice or not _spend_voice(_player_id(sender), b.size(), VOICE_RATE_IN, VOICE_BYTES_IN):
			return
		var frame := Proto.decode_voice(b, false)
		if frame.is_empty() or frame.aud != voice_audience():
			return # spoken to other people than those who are listening now
		_pass_voice(sender, frame.bytes, frame.seq, frame.team, frame.aud)
		if _voice_on and _may_hear(sender, 0, frame.team):
			voice_packet.emit(sender, _player_id(sender), frame.seq, frame.bytes, frame.team)
		return
	if link != _link or not _welcomed or not _voice_on:
		return
	var frame := Proto.decode_voice(b, true)
	if frame.is_empty() or frame.aud != voice_audience():
		return # it overtook the lobby with the change, or was overtaken by it
	var from := _slot_of_player(frame.id)
	if from == local_slot() or not _may_hear(from, local_slot(), frame.team):
		return
	if _spend_voice(frame.id, b.size(), VOICE_RATE_IN, VOICE_BYTES_IN):
		voice_packet.emit(from, frame.id, frame.seq, frame.bytes, frame.team)


func _player_id(slot: int) -> String:
	var players: Array = lobby.get("players", [])
	return str(players[slot].get("id", "")) if slot >= 0 and slot < players.size() else ""


func _slot_of_player(id: String) -> int:
	if id != "":
		for p: Dictionary in lobby.get("players", []):
			if p.get("id") == id and p.get("kind") != "cpu":
				return p.slot
	return -1


func _same_side(a: int, b: int) -> bool:
	var players: Array = lobby.get("players", [])
	if a < 0 or b < 0 or a >= players.size() or b >= players.size():
		return false
	return a == b or (int(players[a].get("team", 0)) > 0 and players[a].team == players[b].get("team", 0))


func _spend_voice(id: String, bytes: int, rate: Array, byte_rate: Array) -> bool:
	return _spend("voice", id, 1.0, rate) and _spend("voice_bytes", id, bytes, byte_rate)


## A budget that refills over time, one per kind and player. False when it is used up.
func _spend(kind: String, id: String, cost: float, rate: Array) -> bool:
	var key := kind + ":" + id
	var now := Time.get_ticks_msec()
	var budget: Array = _budgets.get(key, [rate[1], now])
	var left: float = minf(rate[1], budget[0] + (now - budget[1]) * rate[0] / 1000.0)
	_budgets[key] = [left - cost if left >= cost else left, now]
	return left >= cost


func _attempt_live(a: Dictionary, as_host: bool) -> bool:
	return _attempts.get(a.nj, {}).get("link") == a.get("link") if as_host else _attempt.get("link") == a.get("link")


func _drop_host_attempt(nonce: String) -> void:
	var a: Dictionary = _attempts.get(nonce, {})
	_attempts.erase(nonce)
	if a.has("link"):
		a.link.close()


func _reserved_joins() -> int:
	var count := 0
	for a: Dictionary in _attempts.values() + _pending.values():
		if not a.get("resume", false):
			count += 1
	return count


func _slot_for(link: RefCounted) -> int:
	for slot: int in _peers.keys():
		if _peers[slot].link == link:
			return slot
	return -1


func _any_interrupted() -> bool:
	if not _host:
		return _interrupted
	for p: Dictionary in _peers.values():
		if p.interrupted:
			return true
	return false


func _session_peer(slot: int, peer_state: int) -> void:
	if _session == null:
		return
	if _multi:
		_session.set_slot_state(slot, peer_state)
	else:
		_session.set_peer_state(peer_state)


func _send_to(slot: int, msg: Dictionary) -> bool:
	return _peers.has(slot) and _peers[slot].link != null and _peers[slot].link.send_ctl(Proto.encode_ctl(msg))


func _send_welcome(slot: int) -> void:
	_send_to(slot, {"t": "welcome", "slot": slot, "token": _peers[slot].token, "lobby": lobby, "phase": state,
		"mid": _session.match_id if _session != null and state in [S.IN_MATCH, S.RESULTS] else 0})


func _send_session_packet(bytes: PackedByteArray, reliable: bool, target: int = -1) -> void:
	if bytes.is_empty() or bytes.size() > (Proto.STATE_MAX if reliable else Proto.RELAY_INPUT_MAX):
		return
	if _host:
		var packet := Proto.encode_relay(bytes, 0, target)
		for slot: int in _peers.keys():
			if target in [-1, slot]:
				var link: RefCounted = _peers[slot].link
				if link != null:
					if reliable:
						link.send_ctl(packet)
					else:
						link.send_input(packet)
	elif _link != null and target in [-1, 0]:
		var packet := Proto.encode_relay(bytes, local_slot(), target)
		if reliable:
			_link.send_ctl(packet)
		else:
			_link.send_input(packet)


func _receive_session_packet(bytes: PackedByteArray, authenticated_sender: int, reliable: bool) -> void:
	if not _multi or _session == null or (not _host and not _welcomed):
		return
	var packet := Proto.decode_relay(bytes, reliable)
	if packet.is_empty():
		return
	if _host:
		# The only valid source is the link owner. Never trust a client-supplied seat.
		if packet.sender != authenticated_sender or packet.target not in [-1, 0]:
			return
		_session.receive(packet.bytes, authenticated_sender)
		if packet.target == -1:
			for slot: int in _peers.keys():
				if slot != authenticated_sender:
					var link: RefCounted = _peers[slot].link
					if link != null:
						if reliable:
							link.send_ctl(bytes)
						else:
							link.send_input(bytes)
	elif packet.target in [-1, local_slot()] and packet.sender < lobby.players.size() and packet.sender != local_slot() and lobby.players[packet.sender].get("kind") != "cpu":
		_session.receive(packet.bytes, packet.sender)

func _finish_start() -> void:
	if _start.is_empty():
		return
	var nonces := []
	for p: Dictionary in _start.lobby.players:
		if p.slot == 0:
			nonces.append(_start.n)
		elif p.get("kind") == "cpu":
			nonces.append("")
		else:
			if not _start.acks.has(p.slot):
				return
			nonces.append(_start.acks[p.slot])
	var cfg := _build_cfg(_start.lobby, _seed_nonces(nonces))
	if cfg.is_empty():
		push_warning("Net: the cooperative rules could not build this match.")
		_invalidate_start()
		return
	var mid: int = _start.mid
	_send({"t": "start_go", "mid": mid, "n": _start.n, "nonces": nonces, "check": _cfg_check(cfg)})
	_enter_match(cfg, mid)


static func _seed_nonces(nonces: Array) -> int:
	return ("".join(nonces)).sha256_text().left(8).hex_to_int() & 0x7FFFFFFF


func _reset_votes() -> void:
	_votes = []
	for p: Dictionary in lobby.get("players", []):
		_votes.append(true if p.get("kind") == "cpu" else null)


func rematch_votes() -> Array:
	return _votes.duplicate(true)


func _broadcast_votes() -> void:
	if _host and _session != null:
		_send({"t": "votes", "mid": _session.match_id, "votes": _votes})
	rematch_changed.emit(_votes.duplicate())


func _abort_match(reason: String) -> void:
	if state not in [S.IN_MATCH, S.RESULTS]:
		return
	var playing := state == S.IN_MATCH
	if _session != null and (_host or reason == "desync"):
		_send({"t": "match_abort", "mid": _session.match_id, "why": reason})
	_end_session()
	_linger_until = 0
	_my_result = {}
	_results.clear()
	_go_lobby()
	# Whoever finished has a valid, already rewarded result and only goes back to the lobby.
	if playing:
		match_aborted.emit(reason)

func _opponents_exist() -> bool:
	if lobby.players.size() < 2:
		return false
	var first: int = lobby.players[0].get("team", 0)
	for p: Dictionary in lobby.players.slice(1):
		if first == 0 or int(p.get("team", 0)) != first:
			return true
	return false
