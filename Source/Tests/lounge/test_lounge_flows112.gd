extends SceneTree
## 1.1.2 audit: table flows with several people, lost connections and interrupted saves.
const Harness = preload("res://Tests/meta/harness.gd")
const Tables = preload("res://Tests/lounge/test_tables.gd")
const Rules = preload("res://Scripts/lounge/table_rules.gd")
const Service = preload("res://Scripts/lounge/lounge_service.gd")
const Wallet = preload("res://Scripts/lounge/table_wallet.gd")
const Files = preload("res://Scripts/meta/user_files.gd")

var t := Harness.new()
var hub: Tables.Bus
var services: Array = []
var saves: Array = []
var lobby: Dictionary = {}
var serial := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires isolated temporary profile")
		t.finish(self)
		return
	_test_engine()
	_test_ready_together()
	_test_return_to_seat()
	_test_personal_limit()
	_test_leave_during_lock()
	_test_leave_during_funding()
	_test_ready_after_reconnect()
	_test_unsaved_result()
	_test_spectator_leaves()
	_test_host_offline()
	_test_mode_switch()
	_test_recovery_notices()
	t.finish(self)


func table(count: int, game: String, limits: Dictionary = {}) -> void:
	hub = Tables.Bus.new()
	services = []
	saves = []
	lobby = {"lounge": true, "players": []}
	for slot: int in count:
		lobby.players.append({"slot": slot, "name": "Player %d" % slot, "char": "noel", "kind": "human", "connected": true})
	for slot: int in count:
		var net := Tables.FakeNet.new()
		net.slot = slot
		net.hub = hub
		net.lobby = lobby.duplicate(true)
		hub.peers.append(net)
		saves.append(Tables.MemorySave.new())
		services.append(null)
		seat(slot, {"game": game, "free_play": false, "session_limit": limits.get(slot, 5000)})
	hub.pump()


func seat(slot: int, options: Dictionary) -> void:
	var service := Service.new()
	service.configure(saves[slot], hub.peers[slot])
	services[slot] = service
	service.open(options)


func clear_table() -> void:
	for service: Variant in services:
		if is_instance_valid(service):
			service.free()
	hub.queue.clear()
	for peer: Tables.FakeNet in hub.peers:
		peer.hub = null
	hub.peers.clear()


func set_connected(slot: int, on: bool) -> void:
	lobby.players[slot].connected = on
	hub.peers[0].lobby_changed.emit(lobby.duplicate(true))


## Delivers one packet, so a test can stop between two network messages.
func step() -> void:
	var packet: Dictionary = hub.queue.pop_front()
	hub.peers[int(packet.target)].lounge_message.emit(int(packet.sender), packet.message.duplicate(true))


func ready(slot: int, amount: int = 100) -> Dictionary:
	return services[slot].submit({"action": "ready", "amount": amount, "choice": "red", "confirm": true})


func coins(slot: int) -> int:
	return int(saves[slot].profile.coins)


func cmd(action: String, extra: Dictionary = {}) -> Dictionary:
	serial += 1
	var command := {"action": action, "id": str(serial), "round": 1}
	command.merge(extra)
	return command


func session(game: String, count: int, cards: Array) -> Tables.FixedSession:
	var s := Tables.FixedSession.new()
	s.configure({"game": game, "free_play": false})
	s.cards = cards
	for slot: int in count:
		s.set_player(slot, {"name": "Seat %d" % slot}, 5000)
	return s


func _test_engine() -> void:
	var s := session("blackjack", 2, [12, 7, 6, 8, 3, 8, 0, 1])
	for slot: int in 2:
		s.apply(slot, cmd("ready", {"amount": 100, "confirm": true}))
	s.apply(0, cmd("deal"))
	t.check(s.players[0].hands[0].status == "blackjack" and s.snapshot(0).players[0].hands[0].status == "blackjack", "a natural is shown to its own player")
	t.check(s.phase == "playing" and s.snapshot(1).players[0].hands[0].status != "blackjack", "a hidden natural is not given away by the hand status")
	s = session("blackjack", 2, [12, 7, 6, 25, 3, 8, 1, 2, 3, 4])
	for slot: int in 2:
		s.apply(slot, cmd("ready", {"amount": 100, "confirm": true}))
	s.apply(0, cmd("deal"))
	s.apply(0, cmd("split", {"confirm": true}))
	t.check(s.phase == "playing" and s.snapshot(1).players[0].hands[0].get("split_aces", false) == false, "split aces stay hidden from other seats")
	s = session("blackjack", 1, [8, 3, 7, 4, 21, 0, 1, 2, 3])
	s.apply(0, cmd("ready", {"amount": 100, "confirm": true}))
	s.apply(0, cmd("deal"))
	s.apply(0, cmd("hit"))
	t.check(s.phase == "settled" and s.result.players[0].payout == 0 and s.result.dealer == [3, 4], "dealer takes no card when every hand is already bust")
	s = session("blackjack", 1, [])
	s.apply(0, cmd("ready", {"amount": 100, "confirm": true, "choice": "x".repeat(3000)}))
	t.check(str(s.snapshot(0).players[0].choice).length() < 50, "unused choice text is not repeated to the whole table")
	s = session("roulette", 1, [])
	s.apply(0, cmd("ready", {"amount": 100, "confirm": true, "choice": {"type": "straight", "number": 5, "note": "x".repeat(3000)}}))
	t.check(Rules.roulette_bet(s.players[0].choice).get("numbers") == [5] and not s.players[0].choice.has("note"), "a roulette choice keeps only its bet")


func _test_ready_together() -> void:
	table(6, "roulette")
	for slot: int in 6:
		ready(slot)
	hub.pump()
	var all_in := true
	for slot: int in 6:
		all_in = all_in and coins(slot) == 4900 and services[0].engine.players[slot].ready
	t.check(all_in, "six people can press Ready at the same moment")
	services[0].submit({"action": "deal"})
	hub.pump()
	var settled := true
	for service: Service in services:
		settled = settled and service.view().phase == "settled" and service.wallet.active().is_empty()
	t.check(settled, "the shared round settles after simultaneous Ready")
	clear_table()


func _test_return_to_seat() -> void:
	table(2, "roulette")
	ready(1)
	hub.pump()
	services[0].submit({"action": "deal"})
	hub.pump()
	services[0].submit({"action": "next"})
	hub.pump()
	var before := coins(1)
	services[1].close()
	hub.pump()
	services[1].free()
	set_connected(1, true)
	seat(1, {"game": "roulette", "free_play": false})
	hub.pump()
	services[1].poll(3.0)
	hub.pump()
	t.check(int(services[0].engine.players[1].spent) == 100 and int(services[1].view().get("spent", -1)) == 100, "session spending survives leaving and returning")
	ready(1)
	hub.pump()
	t.check(coins(1) == before - 100 and services[0].engine.players[1].ready, "the first Ready after returning is not mistaken for an old command")
	clear_table()


func _test_personal_limit() -> void:
	table(2, "roulette", {1: 200})
	t.check(int(services[1].view().session_limit) == 200 and int(services[0].view().session_limit) == 5000, "a guest keeps the lower spending limit chosen in setup")
	var errors: Array = []
	services[1].failed.connect(func(code: String) -> void: errors.append(code))
	ready(1, 500)
	hub.pump()
	t.check(coins(1) == 5000 and "limit" in errors and not services[0].engine.players[1].ready, "a stake over the guest's own limit is refused")
	ready(1, 200)
	hub.pump()
	t.check(coins(1) == 4800 and services[0].engine.players[1].ready, "a stake inside the guest's own limit is accepted")
	clear_table()


func _test_leave_during_lock() -> void:
	table(3, "roulette")
	for slot: int in 3:
		ready(slot)
		hub.pump()
	services[0].submit({"action": "deal"})
	set_connected(2, false)
	hub.queue = hub.queue.filter(func(packet: Dictionary) -> bool: return int(packet.target) != 2)
	hub.pump()
	t.check(services[0].view().phase == "settled" and services[1].view().phase == "settled", "a player who drops out of the deal does not cancel it for the others")
	set_connected(2, true)
	services[0].poll(2.0)
	hub.pump()
	t.check(coins(2) == 5000 and services[2].wallet.active().is_empty(), "the dropped player gets the unstarted stake back")
	clear_table()


func _test_leave_during_funding() -> void:
	table(3, "roulette")
	ready(2)
	step()
	t.check(not services[0]._pending.is_empty(), "host is waiting for the guest's stake")
	set_connected(2, false)
	t.check(services[0]._pending.is_empty(), "a lost guest frees the table at once")
	hub.pump()
	t.check(coins(2) == 5000 and services[2].wallet.active().is_empty(), "the lost guest's stake is returned")
	clear_table()


## The refund for a dropped connection can arrive after the same player has already bet again.
func _test_ready_after_reconnect() -> void:
	table(2, "roulette")
	ready(1, 100)
	hub.pump()
	set_connected(1, false)
	hub.queue.clear()
	set_connected(1, true)
	hub.pump()
	ready(1, 200)
	hub.pump()
	t.check(coins(1) == 4800 and int(services[1].wallet.active().get("stake", 0)) == 200, "a new stake replaces the cancelled one instead of adding to it")
	services[0].submit({"action": "deal"})
	while not hub.queue.is_empty() and services[0].engine.phase != "settled":
		step()
	hub.queue = hub.queue.filter(func(packet: Dictionary) -> bool: return packet.message.kind != "state")
	services[0].poll(2.0)
	hub.pump()
	var row: Dictionary = services[0].engine.result.get("players", [{}])[0]
	t.check(int(row.get("stake", 0)) == 200 and coins(1) == 5000 + int(row.get("net", 0)), "a late refund cannot return a stake that is in play")
	clear_table()


func _test_unsaved_result() -> void:
	table(2, "roulette")
	ready(1)
	hub.pump()
	services[0].submit({"action": "deal"})
	while not hub.queue.is_empty() and services[0].engine.phase != "settled":
		step()
	saves[1].fail = true
	hub.pump()
	for i: int in 10:
		services[0].poll(2.0)
		hub.pump()
	t.check("next" in services[0].view().legal_actions, "one guest who cannot save does not hold the table forever")
	saves[1].fail = false
	services[0].submit({"action": "next"})
	hub.pump()
	services[1].poll(3.0)
	hub.pump()
	var result: Dictionary = services[0].engine.history[0]
	t.check(services[1].wallet.active().is_empty() and coins(1) == 4900 + int(result.players[0].payout), "that guest still receives the exact result later")
	clear_table()


## Deals until somebody has a decision to make. A natural ends a round at once.
func play_until_turn(slots: Array) -> bool:
	for attempt: int in 30:
		for slot: int in slots:
			ready(slot, 10)
			hub.pump()
		services[0].submit({"action": "deal"})
		hub.pump()
		if services[0].view().phase == "playing":
			return true
		services[0].submit({"action": "next"})
		hub.pump()
	return false


func _test_spectator_leaves() -> void:
	table(3, "blackjack")
	t.check(play_until_turn([0, 1]), "a round is in play")
	t.check(not services[1].close().ok, "a seated player cannot leave a locked stake")
	t.check(services[2].close().ok, "somebody who is only watching can leave")
	hub.pump()
	t.check(services[0].view().phase == "playing", "the round goes on without the spectator")
	clear_table()


func _test_host_offline() -> void:
	table(2, "roulette")
	ready(0)
	ready(1)
	hub.pump()
	services[0].submit({"action": "deal"})
	while not hub.queue.is_empty() and services[0].engine.phase != "settled":
		step()
	hub.queue.clear()
	hub.peers[0].room_error.emit("network", "offline")
	var view: Dictionary = services[0].view()
	t.check(not view.pending and "next" in view.legal_actions, "a host whose room fails is not left waiting for absent guests")
	t.check(not services[0].engine.players[1].connected, "guests of a failed room are no longer seated")
	clear_table()


func _test_mode_switch() -> void:
	var save := Tables.MemorySave.new()
	var service := Service.new()
	service.configure(save)
	service.open({"game": "roulette", "free_play": true})
	save.fail = true
	t.check(not service.submit({"action": "settings", "free_play": false}).ok, "a mode change that cannot be saved is refused")
	save.fail = false
	t.check(service.submit({"action": "ready", "amount": 100, "choice": "red", "confirm": true}).ok and service.view().free_play, "the table still works after a refused mode change")
	service.close()
	service.free()
	var tested := false
	var fair := false
	for attempt: int in 40:
		service = Service.new()
		service.configure(Tables.MemorySave.new())
		service.open({"game": "blackjack", "free_play": true})
		if solo_turn(service):
			service.poll(40.0)
			while service.view().phase == "playing":
				service.submit({"action": "stand"})
			service.submit({"action": "settings", "free_play": false})
			if solo_turn(service):
				service.poll(10.0)
				tested = true
				fair = service.view().phase == "playing"
		service.free()
		if tested:
			break
	t.check(tested and fair, "a new table starts with a full turn timer")


func solo_turn(service: Service) -> bool:
	service.submit({"action": "ready", "amount": 100, "confirm": true})
	service.submit({"action": "deal"})
	return service.view().phase == "playing"


func _test_recovery_notices() -> void:
	var save := Tables.MemorySave.new()
	var wallet := Wallet.new()
	wallet.bind(save)
	wallet.open_session("before", false, 500)
	wallet.reserve("before:1", "roulette", 0, "a", 100, "red")
	wallet.lock_round("before:1")
	var service := Service.new()
	var notes: Array = []
	service.notice.connect(func(message: String) -> void: notes.append(message))
	service.configure(save)
	service.open({"game": "roulette", "free_play": false})
	t.check(notes.size() == 1 and str(notes[0]).contains("100"), "opening a table says when an interrupted stake was forfeited")
	service.free()
	table(2, "roulette")
	ready(1)
	hub.pump()
	notes.clear()
	services[1].notice.connect(func(message: String) -> void: notes.append(message))
	hub.peers[1].peer_left.emit("closed")
	t.check(coins(1) == 5000 and notes.size() == 1 and str(notes[0]).contains("100") and not str(notes[0]).contains("forfeit"), "a closed room says exactly that the stake came back")
	clear_table()
