extends Node
## Screen-facing lounge controller. Net authenticates sender slots; this service owns all awards.
signal changed(view: Dictionary)
signal notice(message: String)
signal failed(code: String)

const Rules = preload("res://Scripts/lounge/table_rules.gd")
const Session = preload("res://Scripts/lounge/table_session.gd")
const Wallet = preload("res://Scripts/lounge/table_wallet.gd")
const Proto = preload("res://Networking/protocol.gd")
const CHANNEL := "velvet1"
const TURN_SECONDS := 45.0
const ACK_SECONDS := 12.0

var wallet := Wallet.new()
var engine: Session
var _save: Object
var _net: Object
var _host := true
var _slot := 0
var _opened := false
var _view: Dictionary = {}
var _pending: Dictionary = {}
var _intents: Dictionary = {}
var _settlements: Dictionary = {}
var _completed: Dictionary = {}
var _refunds: Dictionary = {}
var _sequence := 0
var _turn_key := ""
var _turn_age := 0.0
var _retry_age := 0.0


func configure(profile_store: Object, network: Object = null) -> void:
	_save = profile_store
	wallet.bind(profile_store)
	_net = network
	if _net != null:
		if _net.has_signal("lounge_message") and not _net.is_connected("lounge_message", _receive):
			_net.connect("lounge_message", _receive)
		if _net.has_signal("lobby_changed") and not _net.is_connected("lobby_changed", _lobby_changed):
			_net.connect("lobby_changed", _lobby_changed)
		if _net.has_signal("room_error") and not _net.is_connected("room_error", _room_error):
			_net.connect("room_error", _room_error)
		if _net.has_signal("peer_left") and not _net.is_connected("peer_left", _peer_left):
			_net.connect("peer_left", _peer_left)


func open(options: Dictionary = {}) -> Dictionary:
	if _save == null:
		return _fail("save")
	if _opened:
		return {"ok": true}
	_host = _net == null or bool(_net.call("is_host"))
	_slot = 0 if _net == null else int(_net.call("local_slot"))
	_opened = true
	if not _host:
		_send({"kind": "hello", "session": ""}, 0)
		return {"ok": true, "pending": true}
	engine = Session.new()
	var configured := engine.configure(options)
	if not configured.ok:
		_opened = false
		return _fail(str(configured.error))
	var opened := wallet.open_session(engine.session_id, engine.free_play, engine.session_limit)
	if not opened.ok:
		_opened = false
		return _fail(str(opened.get("error", "save")))
	engine.set_player(0, _identity(), wallet.balance())
	if _net != null:
		_lobby_changed(_net.get("lobby"))
	_publish(true)
	return {"ok": true}


func view() -> Dictionary:
	var output := _view.duplicate(true)
	output["pending"] = not _pending.is_empty() or not _intents.is_empty() or not _settlements.is_empty()
	output["balance"] = wallet.balance()
	output["spent"] = wallet.spent()
	if output.pending:
		output["legal_actions"] = []
	return output


func submit(command: Dictionary) -> Dictionary:
	if not _opened or _view.is_empty():
		return _fail("not_ready")
	var action := str(command.get("action", ""))
	if action == "sync":
		if _host:
			_publish()
		else:
			_send_hello()
		return {"ok": true}
	if action == "settings":
		return _settings(command)
	if not _intents.is_empty():
		return _fail("busy")
	_sequence += 1
	var cmd := command.duplicate(true)
	cmd["id"] = "%d-%d" % [_slot, _sequence]
	cmd["round"] = int(_view.get("round_id", 1))
	var cost := 0
	if action == "ready":
		if not Rules.integer(cmd.get("amount"), Rules.MIN_BET, Rules.MAX_BET):
			return _fail("wager")
		cost = int(cmd.amount)
	elif action in ["double", "split"]:
		var player := _local_player()
		var hand_index := int(_view.get("turn", {}).get("hand", -1))
		if hand_index < 0 or hand_index >= player.get("hands", []).size():
			return _fail("turn")
		cost = int(player.hands[hand_index].bet)
	if cost > 0 and cmd.get("confirm", false) != true:
		return _fail("confirmation")
	_intents[cmd.id] = {"command": cmd, "cost": cost, "round": str(_view.get("round_key", "")), "age": 0.0}
	if _host:
		return _command(_slot, cmd)
	_send({"kind": "command", "command": cmd, "session": wallet.session_id()}, 0)
	_emit_changed()
	return {"ok": true, "pending": true}


func close() -> Dictionary:
	if not _opened:
		return {"ok": true}
	if _view.get("phase", "") == "playing" or not _pending.is_empty() or not _intents.is_empty():
		return _fail("round_active")
	var recovered := wallet.recover()
	if not recovered.ok:
		return _fail("save")
	if _host:
		for slot: int in engine.players:
			if slot != 0:
				_send({"kind": "closed", "session": engine.session_id}, slot)
	else:
		_send({"kind": "leave", "session": wallet.session_id()}, 0)
	_opened = false
	_view["phase"] = "closed"
	_emit_changed()
	return {"ok": true}


func _settings(command: Dictionary) -> Dictionary:
	if not _host or not _pending.is_empty() or not _settlements.is_empty() or engine.phase == "playing" or not engine._participants().is_empty() and engine.phase == "betting":
		return _fail("phase")
	var options := {"game": command.get("game", engine.game), "free_play": command.get("free_play", engine.free_play), "session_limit": command.get("session_limit", engine.session_limit), "max_bet": command.get("max_bet", engine.max_bet)}
	if not Rules.integer(options.session_limit, Rules.MIN_BET, engine.session_limit):
		return _fail("limit")
	var checked := Session.new()
	var check := checked.configure(options)
	if not check.ok:
		return _fail(str(check.error))
	if options.free_play == engine.free_play:
		var limited := wallet.lower_limit(int(options.session_limit))
		if not limited.ok:
			return _fail(str(limited.error))
		engine.game = str(options.game)
		engine.session_limit = int(options.session_limit)
		engine.max_bet = int(options.max_bet)
		if engine.phase == "settled":
			engine.apply(0, {"action": "next", "id": "settings-%d" % _sequence, "round": engine.round_id})
		engine.revision += 1
		_publish()
		return {"ok": true}
	_opened = false
	_intents.clear()
	return open(options)


func _command(slot: int, command: Dictionary) -> Dictionary:
	var id := str(command.get("id", ""))
	if not _pending.is_empty() and int(_pending.get("slot", -1)) == slot and _pending.get("id", "") == id:
		return {"ok": true, "pending": true}
	if not _pending.is_empty() or (command.get("action") == "next" and not _settlements.is_empty()):
		_reply(slot, id, false, "busy")
		return {"ok": false, "error": "busy"}
	var quote := engine.quote(slot, command)
	if not quote.ok:
		_reply(slot, id, false, str(quote.error))
		return quote
	if quote.get("duplicate", false):
		_reply(slot, id, true)
		_publish()
		return quote
	var action := str(command.action)
	if int(quote.cost) > 0 or action == "cancel":
		var stage := "fund" if int(quote.cost) > 0 else "refund"
		_pending = {"stage": stage, "slot": slot, "command": command.duplicate(true), "id": id, "cost": int(quote.cost), "round": engine.round_key(), "age": 0.0}
		_wallet_request(slot, {"kind": "wallet", "stage": stage, "op": id, "cost": int(quote.cost), "command": command, "round": engine.round_key(), "game": engine.game, "session": engine.session_id})
		return {"ok": true, "pending": not _pending.is_empty()}
	if action == "deal":
		var waiting: Dictionary = {}
		for player_slot: int in engine._participants():
			waiting[player_slot] = true
		_pending = {"stage": "lock", "slot": slot, "command": command.duplicate(true), "id": id, "round": engine.round_key(), "waiting": waiting, "age": 0.0}
		for player_slot: int in waiting.keys():
			if _pending.is_empty():
				break
			_wallet_request(player_slot, {"kind": "wallet", "stage": "lock", "op": id, "round": engine.round_key(), "session": engine.session_id})
		return {"ok": true, "pending": not _pending.is_empty()}
	var applied := engine.apply(slot, command)
	_reply(slot, id, applied.ok, str(applied.get("error", "")))
	_publish()
	return applied


func _wallet_request(slot: int, packet: Dictionary) -> void:
	if slot == _slot:
		_handle_wallet(packet)
	else:
		_send(packet, slot)


func _handle_wallet(packet: Dictionary) -> void:
	var stage := str(packet.get("stage", ""))
	var op := str(packet.get("op", ""))
	var round_key := str(packet.get("round", ""))
	if packet.get("session", "") != wallet.session_id():
		return
	var response := {"ok": false, "error": "authorization"}
	match stage:
		"fund":
			var intent: Dictionary = _intents.get(op, {})
			if not intent.is_empty() and intent.command == packet.get("command") and intent.round == round_key and Rules.integer(packet.get("cost"), Rules.MIN_BET, Rules.MAX_BET * 2) and int(intent.cost) == int(packet.cost):
				response = wallet.reserve(round_key, str(packet.get("game", "")), _slot, op, int(packet.cost), intent.command.get("choice"))
		"lock":
			if _view.get("phase", "") == "betting" and _view.get("round_key", "") == round_key:
				response = wallet.lock_round(round_key)
		"refund":
			response = wallet.refund(round_key)
		"rollback":
			response = wallet.refund(round_key, op)
		"abort":
			var held := wallet.active()
			if held.is_empty():
				response = {"ok": true, "duplicate": true}
			elif held.get("round", "") == round_key and (not held.get("locked", false) or _view.get("phase", "") == "betting"):
				response = wallet.abort_unstarted(round_key)
	var ack := {"kind": "ack", "session": wallet.session_id(), "stage": stage, "op": op, "round": round_key, "ok": response.ok, "error": str(response.get("error", "")), "balance": wallet.balance()}
	if _host:
		_ack(_slot, ack)
	else:
		_send(ack, 0)
	if not response.ok:
		failed.emit(str(response.get("error", "save")))


func _ack(slot: int, packet: Dictionary) -> void:
	var stage := str(packet.get("stage", ""))
	if stage in ["rollback", "abort"]:
		if packet.get("ok", false) == true:
			_refunds.erase(str(slot) + ":" + str(packet.get("op", "")))
		return
	if stage == "settle":
		if packet.get("ok", false) == true and _settlements.get(slot, "") == packet.get("round", ""):
			_settlements.erase(slot)
		return
	if _pending.is_empty() or stage != _pending.stage or packet.get("op", "") != _pending.id or packet.get("round", "") != _pending.round:
		return
	if stage == "lock":
		if not _pending.waiting.has(slot):
			return
	elif slot != int(_pending.slot):
		return
	if packet.get("ok", false) != true:
		_abort_pending(str(packet.get("error", "save")))
		return
	if stage == "lock":
		_pending.waiting.erase(slot)
		if not _pending.waiting.is_empty():
			return
	var pending := _pending.duplicate(true)
	_pending = {}
	var applied := engine.apply(int(pending.slot), pending.command)
	if not applied.ok and pending.stage == "fund":
		_queue_refund(int(pending.slot), "rollback", str(pending.id), str(pending.round))
	_reply(int(pending.slot), str(pending.id), applied.ok, str(applied.get("error", "")))
	_publish()


func _abort_pending(error: String) -> void:
	if _pending.is_empty():
		return
	var pending := _pending.duplicate(true)
	_pending = {}
	if pending.stage == "fund":
		_queue_refund(int(pending.slot), "rollback", str(pending.id), str(pending.round))
	elif pending.stage == "lock":
		for slot: int in engine._participants():
			_queue_refund(slot, "abort", str(pending.id), str(pending.round))
			engine.apply(slot, {"action": "cancel", "id": "abort-%d-%s" % [slot, pending.id], "round": engine.round_id})
	_reply(int(pending.slot), str(pending.id), false, error)
	_publish()


func _queue_refund(slot: int, stage: String, op: String, round_key: String) -> void:
	var packet := {"kind": "wallet", "stage": stage, "op": op, "round": round_key, "session": engine.session_id}
	_refunds[str(slot) + ":" + op] = {"slot": slot, "packet": packet}
	_wallet_request(slot, packet)


func _reply(slot: int, id: String, ok: bool, error: String = "") -> void:
	var packet := {"kind": "reply", "id": id, "ok": ok, "error": error, "session": engine.session_id}
	if slot == _slot:
		_accept_reply(packet)
	else:
		_send(packet, slot)


func _accept_reply(packet: Dictionary) -> void:
	_intents.erase(str(packet.get("id", "")))
	if packet.get("ok", false) != true:
		failed.emit(str(packet.get("error", "action")))
	_emit_changed()


func _publish(welcome: bool = false) -> void:
	if engine == null:
		return
	if engine.phase == "settled" and not _completed.has(engine.round_key()):
		_completed[engine.round_key()] = engine.result.duplicate(true)
		for row: Dictionary in engine.result.players:
			if engine.players[int(row.slot)].connected:
				_settlements[int(row.slot)] = engine.round_key()
	for slot: int in engine.players:
		var state := engine.snapshot(slot)
		if slot == _slot:
			_accept_state(state)
		elif engine.players[slot].connected:
			_send({"kind": "welcome" if welcome else "state", "state": state, "session": engine.session_id}, slot)


func _accept_state(state: Dictionary) -> void:
	if state.get("local_slot", -1) != _slot or str(state.get("game", "")) not in Rules.GAMES or not state.get("players") is Array:
		return
	var session := str(state.get("session_id", ""))
	if session != wallet.session_id():
		if not Rules.integer(state.get("session_limit"), Rules.MIN_BET, Rules.MAX_SESSION) or not state.get("free_play") is bool:
			return
		var opened := wallet.open_session(session, state.free_play, int(state.session_limit))
		if not opened.ok:
			failed.emit("save")
			return
		_intents.clear()
	elif not _view.is_empty() and _view.get("session_id", "") == session and int(state.get("revision", -1)) < int(_view.get("revision", -1)):
		return
	_view = state.duplicate(true)
	var held := wallet.active()
	if not held.is_empty():
		var round_key := str(held.get("round", ""))
		if state.get("phase", "") == "settled" and state.get("round_key", "") == round_key:
			_accept_result(state.get("result", {}))
		else:
			for past: Variant in state.get("history", []):
				if past is Dictionary and past.get("round_key", "") == round_key:
					_accept_result(past)
	elif state.get("phase", "") == "settled":
		# Receipt already committed: acknowledge a retried result without awarding it again.
		var round_result: Dictionary = state.get("result", {})
		for row: Variant in round_result.get("players", []):
			if row is Dictionary and int(row.get("slot", -1)) == _slot:
				_accept_result(round_result)
	_emit_changed()


func _accept_result(round_result: Dictionary) -> void:
	var round_key := str(round_result.get("round_key", ""))
	var settled := wallet.settle(round_key, round_result)
	var ack := {"kind": "ack", "stage": "settle", "round": round_key, "session": wallet.session_id(), "ok": settled.ok}
	if _host:
		_ack(_slot, ack)
	else:
		_send(ack, 0)
	if not settled.ok:
		failed.emit(str(settled.get("error", "save")))


func _receive(sender: int, packet: Dictionary) -> void:
	if not _opened or packet.get("channel", "") != CHANNEL or sender < 0 or sender >= Rules.MAX_SEATS:
		return
	var kind := str(packet.get("kind", ""))
	if _host:
		if sender == 0 or engine == null or not engine.players.has(sender):
			return
		if kind == "hello":
			if packet.get("session", "") == engine.session_id and Rules.integer(packet.get("balance"), 0, Rules.COIN_LIMIT):
				var row: Dictionary = engine.players[sender]
				row.connected = true
				if int(row.stake) == 0 and (_pending.is_empty() or int(_pending.get("slot", -1)) != sender):
					row.balance = int(packet.balance)
				var held_round := str(packet.get("round", ""))
				if _completed.has(held_round):
					_send({"kind": "result", "result": _completed[held_round], "session": engine.session_id}, sender)
				for refund: Dictionary in _refunds.values():
					if int(refund.slot) == sender:
						_send(refund.packet, sender)
				_send({"kind": "state", "state": engine.snapshot(sender), "session": engine.session_id}, sender)
			else:
				_send({"kind": "welcome", "state": engine.snapshot(sender), "session": engine.session_id}, sender)
			return
		if packet.get("session", "") != engine.session_id:
			return
		match kind:
			"command":
				if packet.get("command") is Dictionary:
					_command(sender, packet.command)
			"ack":
				_ack(sender, packet)
			"leave":
				_disconnect_slot(sender)
				_settlements.erase(sender)
				_publish()
	elif sender == 0:
		if kind == "welcome" and packet.get("state") is Dictionary:
			_accept_state(packet.state)
			_send_hello()
			return
		if packet.get("session", "") != wallet.session_id():
			return
		match kind:
			"state":
				if packet.get("state") is Dictionary:
					_accept_state(packet.state)
			"wallet":
				_handle_wallet(packet)
			"reply":
				_accept_reply(packet)
			"result":
				if packet.get("result") is Dictionary:
					_accept_result(packet.result)
			"closed":
				_host_lost()


func _send(packet: Dictionary, target: int) -> void:
	if _net == null:
		return
	var wire := packet.duplicate(true)
	wire["channel"] = CHANNEL
	# Net refuses a message over its limits, which would leave the table stuck. A long session
	# drops its oldest history first. The current round is always sent.
	while not Proto.lounge_ok(wire) and not wire.get("state", {}).get("history", []).is_empty():
		var history: Array = wire.state.history
		wire.state["history"] = history.slice(history.size() / 2 + 1)
	_net.call("send_lounge", wire, target)


func _send_hello() -> void:
	_send({"kind": "hello", "session": wallet.session_id(), "balance": wallet.balance(), "round": wallet.active().get("round", "")}, 0)


func _identity() -> Dictionary:
	var profile: Dictionary = _save.get("profile")
	return {"name": str(profile.get("username", "Player")), "char": str(profile.get("equipped", {}).get("char", "noel")), "connected": true}


func _local_player() -> Dictionary:
	for row: Dictionary in _view.get("players", []):
		if int(row.get("slot", -1)) == _slot:
			return row
	return {}


func _lobby_changed(lobby: Dictionary) -> void:
	if not _opened or not _host or engine == null:
		return
	var present: Array = []
	var rows: Array = lobby.get("players", [])
	for index: int in rows.size():
		if not rows[index] is Dictionary or rows[index].get("kind", "human") == "cpu":
			continue
		var row: Dictionary = rows[index]
		var slot := int(row.get("slot", index))
		present.append(slot)
		if slot != 0 and row.get("connected", true) == false:
			_disconnect_slot(slot)
			_settlements.erase(slot)
		else:
			var is_new := not engine.players.has(slot)
			engine.set_player(slot, row, wallet.balance() if slot == 0 else 0)
			if is_new and slot != 0:
				_send({"kind": "welcome", "state": engine.snapshot(slot), "session": engine.session_id}, slot)
	for slot: int in engine.players:
		if slot != 0 and slot not in present:
			_disconnect_slot(slot)
			_settlements.erase(slot)
	_publish()


func _disconnect_slot(slot: int) -> void:
	if engine.players.has(slot) and engine.phase == "betting" and engine.players[slot].ready:
		_queue_refund(slot, "abort", "disconnect-%d-%d" % [slot, engine.round_id], engine.round_key())
	engine.leave_seat(slot)


func _peer_left(_reason: String) -> void:
	if _opened and not _host:
		_host_lost()


func _room_error(_kind: String, _message: String) -> void:
	if _opened and not _host:
		_host_lost()


func _host_lost() -> void:
	var recovered := wallet.recover()
	if not recovered.ok:
		failed.emit("save")
	else:
		notice.emit("Room closed. Unstarted wagers were returned; unresolved locked wagers are forfeited under the table rules.")
	_opened = false
	_intents.clear()
	_view["phase"] = "closed"
	_emit_changed()


func _process(delta: float) -> void:
	poll(delta)


func poll(delta: float) -> void:
	if not _opened:
		return
	_retry_age += delta
	if not _host:
		for intent: Dictionary in _intents.values():
			intent.age = float(intent.age) + delta
		if _retry_age >= 3.0:
			_retry_age = 0.0
			_send_hello()
			for intent: Dictionary in _intents.values():
				_send({"kind": "command", "command": intent.command, "session": wallet.session_id()}, 0)
		return
	if not _pending.is_empty():
		_pending.age = float(_pending.age) + delta
		if float(_pending.age) >= ACK_SECONDS:
			_abort_pending("timeout")
	if engine.phase == "playing" and _pending.is_empty():
		var key := str(engine.round_id) + ":" + str(engine.turn)
		if key != _turn_key:
			_turn_key = key
			_turn_age = 0.0
		_turn_age += delta
		if _turn_age >= TURN_SECONDS:
			_turn_age = 0.0
			engine.timeout_turn()
			_publish()
	if _retry_age >= 2.0:
		_retry_age = 0.0
		for refund: Dictionary in _refunds.values():
			_wallet_request(int(refund.slot), refund.packet)
		if not _settlements.is_empty():
			_publish()


func _emit_changed() -> void:
	changed.emit(view())


func _fail(code: String) -> Dictionary:
	failed.emit(code)
	return {"ok": false, "error": code}
