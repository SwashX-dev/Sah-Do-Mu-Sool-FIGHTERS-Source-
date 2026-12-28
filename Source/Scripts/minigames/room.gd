extends RefCounted
## Adapter for the existing private room transport. Host owns the roster and clock.
## A vote is only valid for the exact configuration and visit that displayed it.
const Game := preload("res://Scripts/minigames/round.gd")
const Wire := preload("res://Scripts/minigames/snapshot.gd")
signal changed()
signal started(game: Game)
signal completed(game: Game)
signal cancelled()
var mode := "dojo"
var teams := false
var seats := []
var ready_mask := 0
var current: Game
var revision := 0
var me := 0
var host := false
var interrupted := false
var net: Node
var _inputs := [0,0,0,0,0,0]
var _expires := [0,0,0,0,0,0]
var _buttons := 0
var _frames := 0
var _agreed := 0
var _withdrawing := false
var _ended := 0
var _ids := []


func attach(transport: Node, game: String, paired: bool) -> void:
	net = transport
	host = net.is_host()
	mode = game
	teams = paired
	net.minigame_message.connect(_message)
	net.lobby_changed.connect(_lobby)
	_lobby(net.lobby)
	if not host:
		net.send_minigame({"op":"hello"})


func close() -> void:
	if net == null:
		return
	net.minigame_message.disconnect(_message)
	net.lobby_changed.disconnect(_lobby)
	if host:
		net.set_minigame_locked(false)
	net.minigame_playing = false
	current = null
	net = null


func _lobby(lobby: Dictionary) -> void:
	if not lobby.get("minigames",false) or lobby.get("players",[]).is_empty():
		return
	me = net.local_slot()
	seats = lobby.players.duplicate(true)
	var roster := []
	var lost := false
	for p: Dictionary in seats:
		roster.append([p.id, p.char, p.rarity, p.get("gear",{})])
		lost = lost or not p.connected
	if _ids != roster:
		_ids = roster
		if current != null:
			_cancel()
		_agreed = 0
		ready_mask = 0
		if host:
			_new_setup()
	var restored := interrupted and not lost
	interrupted = lost
	if restored and current != null and host:
		_resync(-1)
	changed.emit()


func configure(game: String, paired: bool) -> void:
	if not host or current != null or game not in Game.MODES:
		return
	mode = game
	teams = paired
	_new_setup()
	changed.emit()


func _new_setup() -> void:
	revision = (revision % 2147483647) + 1
	ready_mask = 0
	_send_setup()


func _send_setup(target: int = -1) -> void:
	net.send_minigame({"op":"setup","id":revision,"mode":mode,"teams":teams,"ready":ready_mask},target)


func _resync(target: int) -> void:
	_send_setup(target)
	if current != null:
		net.send_minigame({"op":"start","id":revision,"seed":current.round_seed},target)
		net.send_minigame({"op":"frame","id":revision,"data":Wire.pack(current)},target)


func can_start() -> bool:
	if not host or current != null or interrupted or seats.size() < 2:
		return false
	for i in range(1,seats.size()):
		if seats[i].kind != "cpu" and not ready_mask & (1 << i):
			return false
	return true


func vote(yes: bool) -> bool:
	if host or current != null or interrupted or revision <= _ended:
		return false
	var accepted: bool = net.send_minigame({"op":"ready","id":revision,"yes":yes})
	# The host may already have launched the game when a vote is withdrawn.
	# Keep the vote until its cancellation is acknowledged in ordered setup.
	if accepted:
		_withdrawing = not yes
		if yes:
			_agreed = revision
	return accepted


func start() -> bool:
	if not can_start() or not net.set_minigame_locked(true):
		return false
	_begin(randi_range(1,2147483647))
	_resync(-1)
	return true


func _begin(seed_value: int) -> void:
	current = Game.new(mode,seats,teams,seed_value)
	net.minigame_playing = true
	_inputs.fill(0)
	_expires.fill(0)
	_buttons = 0
	started.emit(current)


func _cancel() -> void:
	current = null
	net.minigame_playing = false
	if host:
		net.set_minigame_locked(false)
	cancelled.emit()


func _finish() -> void:
	var ended := current
	_ended = revision
	current = null
	net.minigame_playing = false
	_agreed = 0
	ready_mask = 0
	if host:
		net.set_minigame_locked(false)
		_new_setup()
	completed.emit(ended)


func pump(bits: int) -> void:
	_frames += 1
	if current == null:
		if host and _frames % 60 == 0:
			_send_setup()
		return
	if interrupted or not net.in_room():
		return
	if host:
		_inputs[0] = bits
		for i in range(1,seats.size()):
			if _expires[i] < _frames:
				_inputs[i] = 0
		current.step(_inputs)
		if current.tick % 3 == 0 or current.finished:
			net.send_minigame({"op":"frame","id":revision,"data":Wire.pack(current)})
		if current.finished:
			_finish()
	else:
		# Preserve a single physics tick tap between input packets.
		_buttons |= bits & Game.INPUT_MASK
		if _frames % 2 == 0:
			net.send_minigame({"op":"input","id":revision,"bits":_buttons})
			_buttons = 0


func _message(sender: int, msg: Dictionary) -> void:
	if sender < 0 or sender >= seats.size() or sender == me or seats[sender].kind == "cpu":
		return
	if host:
		if msg.op == "hello":
			_resync(sender)
			return
		if msg.get("id",0) != revision:
			return
		if msg.op == "input" and current != null:
			_inputs[sender] = int(msg.bits) & Game.INPUT_MASK
			_expires[sender] = _frames + 20
		elif msg.op == "ready" and current == null:
			ready_mask = (ready_mask | (1 << sender)) if msg.yes else (ready_mask & ~(1 << sender))
			_send_setup()
			changed.emit()
		return
	if sender != 0 or int(msg.get("id",0)) < revision:
		return
	if msg.op == "setup":
		if msg.id == revision and (msg.mode != mode or msg.teams != teams):
			return
		if current != null and msg.id != revision:
			_cancel()
		if revision == msg.id and ready_mask == msg.ready:
			return
		mode = msg.mode
		teams = msg.teams
		revision = msg.id
		ready_mask = msg.ready
		if _withdrawing and not (ready_mask & (1 << me)):
			_agreed = 0
			_withdrawing = false
		changed.emit()
	elif msg.get("id",0) == revision and revision > _ended:
		if msg.op == "start" and current == null and _agreed == revision and seats.size() >= 2:
			_begin(msg.seed)
		elif msg.op == "frame" and current != null and Wire.apply(current,msg.data) and current.finished:
			_finish()
