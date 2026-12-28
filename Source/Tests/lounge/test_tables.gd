extends SceneTree
const Harness = preload("res://Tests/meta/harness.gd")
const Rules = preload("res://Scripts/lounge/table_rules.gd")
const Session = preload("res://Scripts/lounge/table_session.gd")
const Wallet = preload("res://Scripts/lounge/table_wallet.gd")
const Service = preload("res://Scripts/lounge/lounge_service.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Proto = preload("res://Networking/protocol.gd")

class MemorySave extends RefCounted:
	var profile: Dictionary = {"coins": 5000, "username": "Tester", "inventory": {"noel": ["standard"]}, "lounge": {}, "gear": {"noel": {"outfit": "classic"}}}
	var fail := false
	var writes := 0
	func commit() -> bool:
		writes += 1
		return not fail

class FixedSession extends Session:
	var cards: Array = []
	var wheel := 0
	func _prepare_shoe(_decks: int) -> void:
		_shoe = cards.duplicate()
		_shoe.reverse()
	func _random_below(_upper: int) -> int:
		return wheel

class Bus extends RefCounted:
	var queue: Array = []
	var peers: Array = []
	var sent: Array = []
	var dropped := 0
	func pump() -> void:
		var count := 0
		while not queue.is_empty() and count < 1000:
			var packet: Dictionary = queue.pop_front()
			sent.append(packet.duplicate(true))
			peers[int(packet.target)].lounge_message.emit(int(packet.sender), packet.message.duplicate(true))
			count += 1
		assert(count < 1000, "No echo loop")

class FakeNet extends RefCounted:
	signal lounge_message(sender: int, message: Dictionary)
	signal lobby_changed(lobby: Dictionary)
	signal room_error(kind: String, message: String)
	signal peer_left(reason: String)
	var hub: Bus
	var slot := 0
	var lobby: Dictionary = {}
	func is_host() -> bool:
		return slot == 0
	func local_slot() -> int:
		return slot
	func send_lounge(message: Dictionary, target: int = -1) -> void:
		# The real wire: size limits, JSON and validation. Net drops what does not pass.
		if not Proto.lounge_ok(message):
			hub.dropped += 1
			return
		var wire := Proto.parse_ctl(Proto.encode_ctl({"t": "lounge", "message": message}))
		hub.queue.append({"sender": slot, "target": target if slot == 0 else 0, "message": wire.message})

var t := Harness.new()
var serial := 0

func _initialize() -> void:
	run.call_deferred()

func cmd(action: String, extra: Dictionary = {}, round_id: int = 1) -> Dictionary:
	serial += 1
	var command := {"action": action, "id": str(serial), "round": round_id}
	command.merge(extra)
	return command

func fresh_session(game: String = "blackjack", count: int = 1) -> FixedSession:
	var s := FixedSession.new()
	s.configure({"game": game, "free_play": false})
	for slot: int in count:
		s.set_player(slot, {"name": "Seat %d" % slot}, 5000)
	return s

func wager(s: Session, slot: int, amount: int = 100, choice: Variant = "red") -> Dictionary:
	return s.apply(slot, cmd("ready", {"amount": amount, "confirm": true, "choice": choice}, s.round_id))

func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires isolated temporary profile")
		t.finish(self)
		return
	_test_rules()
	_test_blackjack()
	_test_other_games()
	_test_wallet()
	_test_service()
	_test_network()
	_test_disk()
	t.finish(self)

func _test_rules() -> void:
	t.check(Rules.blackjack_value([12, 25, 7]) == {"value": 21, "soft": true}, "two aces and nine make soft 21")
	t.check(Rules.blackjack_value([12, 25, 38, 11]) == {"value": 13, "soft": false}, "three aces downgrade safely")
	t.check(Rules.blackjack_award([12, 8], [8, 7], 100).payout == 250, "natural returns stake plus 3:2")
	t.check(Rules.blackjack_award([12, 8], [8, 12], 100).outcome == "push", "two naturals push")
	t.check(Rules.blackjack_award([12, 8], [8, 7], 100, true).payout == 200, "split 21 is ordinary win")
	t.check(Rules.blackjack_award([8, 9, 10], [8, 9, 10], 100).payout == 0, "player bust loses even if dealer busts")
	var choices: Array = ["red", "black", "even", "odd", "low", "high", "dozen1", "dozen2", "dozen3", "column1", "column2", "column3", {"type": "straight", "number": 0}, {"type": "split", "numbers": [0, 2]}, {"type": "street", "numbers": [1, 2, 3]}, {"type": "corner", "numbers": [1, 2, 4, 5]}, {"type": "six_line", "numbers": [1, 2, 3, 4, 5, 6]}, {"type": "trio", "numbers": [0, 2, 3]}, {"type": "basket", "numbers": [0, 1, 2, 3]}]
	for choice: Variant in choices:
		var bet := Rules.roulette_bet(choice)
		var gross := 0
		for number: int in 37:
			if number in bet.numbers:
				gross += int(bet.gross_multiplier)
		t.check(gross == 36 and is_equal_approx(float(bet.probability), float(bet.numbers.size()) / 37.0), "roulette exact 36/37 return and probability: %s" % str(choice))
	for bad: Variant in ["green", {"type": "straight", "number": 37}, {"type": "straight", "number": 1.2}, {"type": "split", "numbers": [3, 4]}, {"type": "corner", "numbers": [3, 4, 6, 7]}, {"type": "street", "numbers": [2, 3, 4]}, {"type": "six_line", "numbers": [34, 35, 36, 37, 38, 39]}, {"type": "split", "numbers": [1, 1]}]:
		t.check(Rules.roulette_bet(bad).is_empty(), "reject illegal roulette choice %s" % str(bad))
	t.check(not Rules.integer(true, 0, 100) and not Rules.integer(NAN, 0, 100) and not Rules.integer(INF, 0, 100), "money rejects booleans and nonfinite values")

func _test_blackjack() -> void:
	var s := fresh_session()
	s.cards = [12, 8, 8, 7]
	wager(s, 0)
	s.apply(0, cmd("deal"))
	t.check(s.phase == "settled" and s.result.players[0].payout == 250 and s.players[0].balance == 5150, "blackjack settles natural before any turn")
	s = fresh_session()
	s.cards = [8, 12, 7, 4]
	wager(s, 0)
	s.apply(0, cmd("deal"))
	t.check(s.snapshot(0).dealer == [12, -1], "dealer hole card hidden before stand")
	s.apply(0, cmd("stand"))
	t.check(s.result.dealer == [12, 4] and s.result.players[0].payout == 200, "dealer stands on soft 17")
	s = fresh_session()
	s.cards = [6, 8, 19, 7, 1, 2, 8, 9]
	wager(s, 0)
	s.apply(0, cmd("deal"))
	t.check(s.apply(0, cmd("split", {"confirm": true})).ok and s.players[0].hands.size() == 2 and s.players[0].stake == 200, "split identical ranks reserves another wager")
	t.check(s.apply(0, cmd("double", {"confirm": true})).ok and s.players[0].hands[0].bet == 200 and s.turn.hand == 1, "double after split advances to next hand")
	s.apply(0, cmd("stand"))
	t.check(s.phase == "settled" and s.result.players[0].stake == 300 and s.result.players[0].payout == 400, "split and doubled hand settle exactly")
	s = fresh_session()
	s.cards = [12, 8, 25, 7, 8, 9]
	wager(s, 0)
	s.apply(0, cmd("deal"))
	s.apply(0, cmd("split", {"confirm": true}))
	t.check(s.phase == "settled" and s.result.players[0].payout == 400 and s.result.players[0].hands[0].split_aces, "split aces receive one card and stand; no natural bonus")
	s = fresh_session("blackjack", 2)
	s.cards = [8, 7, 6, 4, 3, 8, 2, 8]
	wager(s, 0)
	wager(s, 1)
	s.apply(0, cmd("deal"))
	var a := s.snapshot(0)
	var b := s.snapshot(1)
	t.check(a.players[1].hands[0].cards == [-1, -1] and b.players[0].hands[0].cards == [-1, -1] and b.players[1].hands[0].cards == [7, 3], "recipient-specific private hands")
	a.players[0].hands[0].cards[0] = 51
	t.check(s.players[0].hands[0].cards[0] == 8, "snapshot mutation cannot change host cards")
	t.check(not s.apply(1, cmd("hit")).ok, "out-of-turn player cannot act")
	s.leave_seat(0)
	t.check(s.turn.slot == 1, "disconnected hand stands and turn advances")
	s.timeout_turn()
	t.check(s.phase == "settled" and s.snapshot(1).players[0].hands[0].cards[0] == 8, "timeout completes round and reveals final hands")
	s = fresh_session()
	var before := s.snapshot(0)
	for amount: Variant in [-1, 0, 11, 1001, 2.5, true]:
		t.check(not s.apply(0, cmd("ready", {"amount": amount, "confirm": true})).ok, "invalid blackjack wager %s" % str(amount))
	t.check(not s.apply(0, cmd("ready", {"amount": 100})).ok, "wager needs explicit confirmation")
	t.check(not s.apply(0, cmd("ready", {"amount": 100, "confirm": true, "payout": 50000})).ok, "guest cannot inject arbitrary payout fields")
	t.check(s.snapshot(0) == before, "all rejected commands preserve state")
	var ready := cmd("ready", {"amount": 100, "confirm": true})
	s.apply(0, ready)
	s.apply(0, ready)
	t.check(s.players[0].stake == 100 and s.players[0].balance == 4900, "duplicate action id debits once")
	s.apply(0, cmd("cancel"))
	t.check(s.players[0].balance == 5000 and not s.players[0].ready, "before-deal cancel refunds commitment")
	s.session_limit = 100
	wager(s, 0)
	s.cards = [6, 8, 19, 7]
	s.apply(0, cmd("deal"))
	t.check(not s.quote(0, cmd("split", {"confirm": true})).ok, "split cannot bypass session spending cap")

func _test_other_games() -> void:
	var s := fresh_session("roulette", 6)
	for slot: int in 6:
		wager(s, slot, 100, {"type": "straight", "number": slot})
	s.wheel = 0
	s.apply(0, cmd("deal"))
	t.check(s.result.players.size() == 6 and s.result.players[0].payout == 3600 and s.result.players[5].payout == 0, "six-player roulette shares one single-zero outcome")
	s.apply(0, cmd("next"))
	t.check(s.phase == "betting" and s._participants().is_empty() and s.history.size() == 1, "rematch requires fresh explicit ready and keeps history")
	s = fresh_session("high_card", 3)
	s.cards = [12, 11, 10]
	for slot: int in 3:
		wager(s, slot)
	s.apply(0, cmd("deal"))
	t.check(s.result.players[0].payout == 200 and s.result.players[1].payout == 0, "high card highest ace earns fixed house payout, no player pot")
	s = fresh_session("high_card", 3)
	s.cards = [12, 25, 10]
	for slot: int in 3:
		wager(s, slot)
	s.apply(0, cmd("deal"))
	t.check(s.result.players[0].payout == 100 and s.result.players[1].payout == 100 and s.result.players[2].payout == 0, "equal highest cards push; lower cards lose")
	s = fresh_session("high_card")
	s.cards = [12, 11]
	wager(s, 0)
	s.apply(0, cmd("deal"))
	t.check(s.result.players[0].payout == 200 and s.result.dealer == [11], "solo high card draws dealer from same deck")

func _test_wallet() -> void:
	var save := MemorySave.new()
	var w := Wallet.new()
	w.bind(save)
	w.open_session("wallet", false, 500)
	var baseline := save.profile.duplicate(true)
	save.fail = true
	t.check(not w.reserve("wallet:1", "roulette", 0, "a", 100, "red").ok and save.profile == baseline, "failed reservation restores entire profile")
	save.fail = false
	w.reserve("wallet:1", "roulette", 0, "a", 100, "red")
	w.reserve("wallet:1", "roulette", 0, "a", 100, "red")
	t.check(w.balance() == 4900 and w.spent() == 100, "duplicate funding writes/debits once")
	w.lock_round("wallet:1")
	var result := {"round_key": "wallet:1", "game": "roulette", "number": 1, "players": [{"slot": 0, "stake": 100, "choice": "red", "payout": 999999999}]}
	baseline = save.profile.duplicate(true)
	save.fail = true
	t.check(not w.settle("wallet:1", result).ok and save.profile == baseline, "failed settlement restores reservation, coins and receipt")
	save.fail = false
	t.check(w.settle("wallet:1", result).payout == 200 and w.balance() == 5100, "ledger calculates award instead of trusting payout field")
	t.check(w.settle("wallet:1", result).get("duplicate", false) and w.balance() == 5100, "duplicate result cannot pay twice")
	t.check(not w.reserve("wallet:1", "roulette", 0, "b", 100, "red").ok, "settled round cannot be reopened")
	w.reserve("wallet:2", "roulette", 0, "c", 100, "black")
	w.lock_round("wallet:2")
	result.round_key = "wallet:2"
	t.check(not w.settle("wallet:2", result).ok and w.balance() == 5000, "host cannot switch committed roulette choice")
	w.recover()
	t.check(w.balance() == 5000 and w.active().is_empty(), "locked interrupted round forfeits once")
	w.recover()
	t.check(w.balance() == 5000, "repeat recovery cannot alter balance")
	w.reserve("wallet:3", "high_card", 0, "d", 100)
	w.recover()
	t.check(w.balance() == 5000 and w.spent() == 200, "unstarted wager refunds after interruption")
	t.check(not w.reserve("wallet:4", "high_card", 0, "e", 400).ok, "cumulative spend cannot exceed chosen limit")
	t.check(not w.lower_limit(1000).ok, "session limit cannot be raised mid-session")
	w.open_session("practice", true, 500)
	w.reserve("practice:1", "roulette", 0, "f", 100, "red")
	w.lock_round("practice:1")
	result.round_key = "practice:1"
	w.settle("practice:1", result)
	t.check(save.profile.coins == 5000 and w.balance() == 10100, "practice outcomes never change golden coins")
	t.check(save.profile.inventory == baseline.inventory and save.profile.gear == baseline.gear, "lounge transactions preserve unrelated progression")

func _test_service() -> void:
	var save := MemorySave.new()
	var service := Service.new()
	service.configure(save)
	t.check(service.open({"game": "roulette", "free_play": false}).ok and "settings" in service.view().legal_actions, "offline service exposes host settings")
	t.check(service.submit({"action": "ready", "amount": 100, "choice": "red", "confirm": true}).ok and save.profile.coins == 4900, "service commits local stake before ready")
	t.check(service.submit({"action": "deal"}).ok and service.view().phase == "settled" and service.wallet.active().is_empty(), "service completes lock/deal/settle transaction")
	var balance := int(save.profile.coins)
	service.poll(3.0)
	t.check(save.profile.coins == balance, "service retry does not repeat award")
	service.submit({"action": "next"})
	t.check(service.view().phase == "betting" and not service.view().players[0].ready, "offline service rematch never auto-bets")
	service.close()
	service.free()

func _test_network() -> void:
	var hub := Bus.new()
	var services: Array = []
	var saves: Array = []
	var lobby := {"lounge": true, "players": []}
	for slot: int in 6:
		lobby.players.append({"slot": slot, "name": "Player %d" % slot, "char": "noel", "kind": "human", "connected": true})
	for slot: int in 6:
		var net := FakeNet.new()
		net.slot = slot
		net.hub = hub
		net.lobby = lobby.duplicate(true)
		hub.peers.append(net)
		var save := MemorySave.new()
		saves.append(save)
		var service := Service.new()
		service.configure(save, net)
		services.append(service)
		service.open({"game": "blackjack", "free_play": false})
	hub.pump()
	t.check(services[5].view().players.size() == 6 and services[5].view().local_slot == 5, "all six network seats synchronize welcome and wallet mode")
	for slot: int in 6:
		services[slot].submit({"action": "ready", "amount": 100, "confirm": true})
		hub.pump()
	var reserved := true
	for save: MemorySave in saves:
		reserved = reserved and int(save.profile.coins) == 4900
	t.check(reserved, "six local wallets reserve their own coins before deal")
	services[0].submit({"action": "deal"})
	hub.pump()
	var private_ok := true
	if services[0].view().phase == "playing":
		for slot: int in 6:
			var state: Dictionary = services[slot].view()
			private_ok = private_ok and state.dealer[1] == -1
			for row: Dictionary in state.players:
				if int(row.slot) != slot:
					private_ok = private_ok and row.hands[0].cards == [-1, -1]
	t.check(private_ok, "network views reveal only recipient's cards and dealer up-card")
	var turns := 0
	while services[0].view().phase == "playing" and turns < 30:
		var turn: Dictionary = services[0].view().turn
		services[int(turn.slot)].submit({"action": "stand"})
		hub.pump()
		turns += 1
	var settled: bool = services[0].view().phase == "settled"
	for service: Service in services:
		settled = settled and service.view().phase == "settled" and service.wallet.active().is_empty()
	t.check(settled, "six network clients settle identical round exactly once")
	var before: Array = []
	for save: MemorySave in saves:
		before.append(save.profile.coins)
	for service: Service in services:
		service.poll(3.0)
	hub.pump()
	var same := true
	for slot: int in 6:
		same = same and saves[slot].profile.coins == before[slot]
	t.check(same, "network retries and duplicate result acknowledgments preserve balances")
	# A long evening at a full table must never outgrow the network message.
	for round_index: int in 24:
		services[0].submit({"action": "next"})
		hub.pump()
		for slot: int in 6:
			services[slot].submit({"action": "ready", "amount": 10, "confirm": true})
			hub.pump()
		services[0].submit({"action": "deal"})
		hub.pump()
		for step: int in 30:
			if services[0].view().phase != "playing":
				break
			services[int(services[0].view().turn.slot)].submit({"action": "stand"})
			hub.pump()
	var synced := true
	for service: Service in services:
		synced = synced and service.view().phase == "settled" and service.view().round_id == 25 and service.wallet.active().is_empty()
	t.check(synced and hub.dropped == 0, "25 rounds with six seats stay in step and no message is too big (%d dropped)" % hub.dropped)
	before.clear()
	for save: MemorySave in saves:
		before.append(save.profile.coins)
	var host_result: Dictionary = services[0].view().result
	hub.peers[2].lounge_message.emit(1, {"channel": "velvet1", "kind": "result", "session": services[2].wallet.session_id(), "result": host_result})
	t.check(saves[2].profile.coins == before[2], "guest cannot impersonate host settlement")
	services[0].submit({"action": "next"})
	hub.pump()
	t.check(services[5].view().phase == "betting", "six-client rematch synchronizes without wagers")
	services[5].submit({"action": "ready", "amount": 100, "confirm": true, "payout": 10000})
	hub.pump()
	t.check(saves[5].profile.coins == before[5] and services[5].wallet.active().is_empty(), "invalid network command rejected before charging")
	for service: Service in services:
		service.close()
		service.free()
	hub.queue.clear()
	for peer: FakeNet in hub.peers:
		peer.hub = null
	hub.peers.clear()

func _test_disk() -> void:
	var save := SaveScript.new()
	save.dir = Files.base() + "tables/"
	DirAccess.make_dir_recursive_absolute(save.dir)
	save.load_profile()
	save.profile.coins = 1000
	save.commit()
	var wallet := Wallet.new()
	wallet.bind(save)
	wallet.open_session("disk", false, 500)
	wallet.reserve("disk:1", "roulette", 0, "disk-op", 100, "red")
	wallet.lock_round("disk:1")
	var result := {"round_key": "disk:1", "game": "roulette", "number": 1, "players": [{"slot": 0, "stake": 100, "choice": "red"}]}
	wallet.settle("disk:1", result)
	var reread := SaveScript.new()
	reread.dir = save.dir
	reread.load_profile()
	var second := Wallet.new()
	second.bind(reread)
	t.check(second.settle("disk:1", result).get("duplicate", false) and second.balance() == 1100, "receipt and coins survive real save/reload without duplicate payout")
	second.reserve("disk:2", "high_card", 0, "restart-op", 100)
	reread.load_profile()
	second.recover()
	t.check(second.balance() == 1100 and second.active().is_empty(), "interrupted unstarted reservation survives disk and refunds once")
	save.free()
	reread.free()
