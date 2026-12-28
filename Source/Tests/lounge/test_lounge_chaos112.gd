extends SceneTree
## Random play with lost connections and failed saves. Every coin must match the published results.
const Harness = preload("res://Tests/meta/harness.gd")
const Tables = preload("res://Tests/lounge/test_tables.gd")
const Service = preload("res://Scripts/lounge/lounge_service.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const SEATS := 4
const START := 200000
const BUDGET_MS := 40000

var t := Harness.new()
var rng := RandomNumberGenerator.new()
var hub: Tables.Bus
var services: Array = []
var saves: Array = []
var lobby: Dictionary = {}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires isolated temporary profile")
		t.finish(self)
		return
	var began := Time.get_ticks_msec()
	var first := 112000
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("seed="):
			first = int(argument.get_slice("=", 1))
	var tables := 0
	var rounds := 0
	for number: int in 12:
		if Time.get_ticks_msec() - began > BUDGET_MS:
			break
		rng.seed = first + number
		rounds += _table(["blackjack", "roulette", "high_card"][number % 3], number)
		tables += 1
	t.check(tables >= 3 and rounds >= 30, "all three games were played (%d tables, %d rounds)" % [tables, rounds])
	t.finish(self)


func pump() -> void:
	while not hub.queue.is_empty():
		var packet: Dictionary = hub.queue.pop_front()
		if lobby.players[int(packet.sender)].connected and lobby.players[int(packet.target)].connected:
			hub.peers[int(packet.target)].lounge_message.emit(int(packet.sender), packet.message.duplicate(true))


func connect_seat(slot: int, on: bool) -> void:
	lobby.players[slot].connected = on
	hub.peers[0].lobby_changed.emit(lobby.duplicate(true))


func _table(game: String, number: int) -> int:
	hub = Tables.Bus.new()
	services = []
	saves = []
	lobby = {"lounge": true, "players": []}
	for slot: int in SEATS:
		lobby.players.append({"slot": slot, "name": "Player %d" % slot, "char": "noel", "kind": "human", "connected": true})
	for slot: int in SEATS:
		var net := Tables.FakeNet.new()
		net.slot = slot
		net.hub = hub
		net.lobby = lobby.duplicate(true)
		hub.peers.append(net)
		var save := Tables.MemorySave.new()
		save.profile.coins = START
		saves.append(save)
		var service := Service.new()
		service.configure(save, net)
		services.append(service)
		service.open({"game": game, "free_play": false, "session_limit": 50000})
	pump()
	var negative := false
	for turn: int in 260:
		var slot := rng.randi_range(0, SEATS - 1)
		var chance := rng.randf()
		if chance < 0.04 and slot > 0:
			connect_seat(slot, not lobby.players[slot].connected)
		elif chance < 0.07:
			saves[slot].fail = not saves[slot].fail
		elif chance < 0.12:
			for service: Service in services:
				service.poll(3.0)
		else:
			_act(slot)
		if rng.randf() < 0.7:
			pump()
		for save: Tables.MemorySave in saves:
			negative = negative or int(save.profile.coins) < 0
	# Everybody comes back, saves work again, and the last round is played out.
	for slot: int in SEATS:
		saves[slot].fail = false
		if slot > 0:
			connect_seat(slot, true)
	for i: int in 80:
		pump()
		for service: Service in services:
			service.poll(3.0)
		pump()
		if services[0].engine.phase == "betting":
			for slot: int in SEATS:
				services[slot].submit({"action": "cancel"})
				pump()
	var exact := true
	var clear := true
	for slot: int in SEATS:
		var expected := START
		for result: Dictionary in services[0]._completed.values():
			for row: Dictionary in result.players:
				if int(row.slot) == slot:
					expected += int(row.net)
		if int(saves[slot].profile.coins) != expected:
			exact = false
			print("  seat %d has %d, results say %d" % [slot, saves[slot].profile.coins, expected])
		clear = clear and services[slot].wallet.active().is_empty() and not services[slot].view().pending
	var rounds: int = services[0]._completed.size()
	t.check(exact and not negative, "%s table %d: every balance equals its %d results" % [game, number, rounds])
	t.check(clear, "%s table %d: no stake or command is left hanging" % [game, number])
	for service: Service in services:
		service.free()
	hub.queue.clear()
	for peer: Tables.FakeNet in hub.peers:
		peer.hub = null
	hub.peers.clear()
	return rounds


func _act(slot: int) -> void:
	var legal: Array = services[slot].view().get("legal_actions", [])
	legal = legal.filter(func(action: String) -> bool: return action != "settings" and (action != "cancel" or rng.randf() < 0.1))
	if legal.is_empty():
		return
	var action: String = legal[rng.randi_range(0, legal.size() - 1)]
	services[slot].submit({"action": action, "amount": 2 * rng.randi_range(5, 200), "choice": ["red", "dozen2", {"type": "straight", "number": rng.randi_range(0, 36)}][rng.randi_range(0, 2)], "confirm": true} if action == "ready" else {"action": action, "confirm": true})
