extends RefCounted
## Host-only state machine. Call snapshot(viewer) for transport; never serialize this object.
const Rules = preload("res://Scripts/lounge/table_rules.gd")

var session_id := ""
var round_id := 1
var revision := 0
var game := "blackjack"
var free_play := true
var session_limit := Rules.DEFAULT_LIMIT
var max_bet := Rules.MAX_BET
var phase := "betting"
var players: Dictionary = {}
var turn: Dictionary = {}
var result: Dictionary = {}
var history: Array = []
var _dealer: Array = []
var _shoe: Array = []
var _processed: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func configure(options: Dictionary = {}) -> Dictionary:
	var chosen := str(options.get("game", "blackjack"))
	if chosen not in Rules.GAMES or not options.get("free_play", true) is bool or not Rules.integer(options.get("session_limit", Rules.DEFAULT_LIMIT), Rules.MIN_BET, Rules.MAX_SESSION) or not Rules.integer(options.get("max_bet", Rules.MAX_BET), Rules.MIN_BET, Rules.MAX_BET):
		return _error("settings")
	game = chosen
	free_play = options.get("free_play", true)
	session_limit = int(options.get("session_limit", Rules.DEFAULT_LIMIT))
	max_bet = int(options.get("max_bet", Rules.MAX_BET))
	session_id = Crypto.new().generate_random_bytes(16).hex_encode()
	_rng.randomize()
	return {"ok": true}


func round_key() -> String:
	return session_id + ":" + str(round_id)


func set_player(slot: int, identity: Dictionary, balance: int) -> bool:
	if slot < 0 or slot >= Rules.MAX_SEATS or balance < 0 or balance > Rules.COIN_LIMIT:
		return false
	if players.has(slot):
		players[slot]["connected"] = identity.get("connected", true) == true
		players[slot]["name"] = str(identity.get("name", "Player")).substr(0, 16)
		players[slot]["char"] = str(identity.get("char", "noel")).substr(0, 32)
		return true
	players[slot] = {"slot": slot, "name": str(identity.get("name", "Player")).substr(0, 16), "char": str(identity.get("char", "noel")).substr(0, 32), "connected": identity.get("connected", true) == true, "ready": false, "balance": balance, "spent": 0, "stake": 0, "hands": [], "choice": "", "card": -1}
	revision += 1
	return true


func quote(slot: int, command: Dictionary) -> Dictionary:
	if not players.has(slot) or not players[slot].connected or phase == "closed":
		return _error("seat")
	var action := str(command.get("action", ""))
	var allowed := ["action", "id", "round", "amount", "confirm", "choice"]
	for key: Variant in command:
		if key not in allowed:
			return _error("command")
	if not command.get("id") is String or str(command.id).is_empty() or str(command.id).length() > 80:
		return _error("id")
	if not Rules.integer(command.get("round"), 1, Rules.MAX_ROUNDS) or int(command.round) != round_id:
		return _error("round")
	var key := str(slot) + ":" + str(command.id)
	if _processed.has(key):
		return {"ok": true, "duplicate": true, "cost": 0}
	var player: Dictionary = players[slot]
	var cost := 0
	match action:
		"ready":
			if phase != "betting" or player.ready:
				return _error("phase")
			if not Rules.integer(command.get("amount"), Rules.MIN_BET, max_bet):
				return _error("wager")
			cost = int(command.amount)
			if game == "blackjack" and cost % 2 != 0:
				return _error("even_wager")
			if game == "roulette" and Rules.roulette_bet(command.get("choice")).is_empty():
				return _error("choice")
		"cancel":
			if phase != "betting" or not player.ready:
				return _error("phase")
		"deal":
			if slot != 0 or phase != "betting" or _participants().is_empty():
				return _error("phase")
		"next":
			if slot != 0 or phase != "settled" or round_id >= Rules.MAX_ROUNDS:
				return _error("round_limit" if round_id >= Rules.MAX_ROUNDS else "phase")
		"hit", "stand", "double", "split":
			if game != "blackjack" or phase != "playing" or int(turn.get("slot", -1)) != slot:
				return _error("turn")
			var hand: Dictionary = player.hands[int(turn.hand)]
			if hand.status != "playing":
				return _error("hand")
			if action in ["double", "split"]:
				if hand.cards.size() != 2 or hand.get("split_aces", false):
					return _error("hand")
				cost = int(hand.bet)
				if action == "split" and (player.hands.size() >= Rules.MAX_HANDS or Rules.rank(int(hand.cards[0])) != Rules.rank(int(hand.cards[1]))):
					return _error("split")
		_:
			return _error("action")
	if cost > 0:
		if command.get("confirm", false) != true:
			return _error("confirmation")
		if cost > int(player.balance):
			return _error("coins")
		if int(player.spent) + cost > session_limit:
			return _error("limit")
	return {"ok": true, "cost": cost}


## The service calls this only after the corresponding wallet funding/lock acknowledgment.
func apply(slot: int, command: Dictionary) -> Dictionary:
	var validation := quote(slot, command)
	if not validation.ok or validation.get("duplicate", false):
		return validation
	var cost := int(validation.cost)
	var action := str(command.action)
	var player: Dictionary = players[slot]
	if cost > 0:
		player.balance = int(player.balance) - cost
		player.spent = int(player.spent) + cost
		player.stake = int(player.stake) + cost
	match action:
		"ready":
			player.ready = true
			player.choice = Rules.canonical_choice(command.get("choice")) if game == "roulette" else ""
		"cancel":
			player.balance = int(player.balance) + int(player.stake)
			player.spent = int(player.spent) - int(player.stake)
			player.stake = 0
			player.ready = false
		"deal":
			_deal()
		"next":
			round_id += 1
			phase = "betting"
			result = {}
			turn = {}
			_dealer = []
			_shoe = []
			for row: Dictionary in players.values():
				row.ready = false
				row.stake = 0
				row.hands = []
				row.card = -1
				row.choice = ""
		"hit", "stand", "double", "split":
			_play_hand(player, action)
	_processed[str(slot) + ":" + str(command.id)] = true
	while _processed.size() > 512:
		_processed.erase(_processed.keys()[0])
	revision += 1
	return {"ok": true, "cost": cost}


func _participants() -> Array:
	var slots: Array = []
	for slot: int in players:
		if players[slot].ready and int(players[slot].stake) > 0:
			slots.append(slot)
	slots.sort()
	return slots


func _random_below(upper: int) -> int:
	return _rng.randi_range(0, upper - 1)


func _prepare_shoe(decks: int) -> void:
	_shoe = []
	for _d: int in decks:
		for card: int in 52:
			_shoe.append(card)
	for index: int in range(_shoe.size() - 1, 0, -1):
		var other := _random_below(index + 1)
		var card: int = _shoe[index]
		_shoe[index] = _shoe[other]
		_shoe[other] = card


func _draw() -> int:
	return int(_shoe.pop_back())


func _new_hand(cards: Array, bet: int, split: bool = false) -> Dictionary:
	return {"cards": cards, "bet": bet, "split": split, "split_aces": false, "status": "playing"}


func _deal() -> void:
	phase = "playing"
	var slots := _participants()
	_dealer = []
	if game == "roulette":
		_finish(_random_below(37))
		return
	_prepare_shoe(6 if game == "blackjack" else 1)
	if game == "high_card":
		for slot: int in slots:
			players[slot].card = _draw()
		if slots.size() == 1:
			_dealer = [_draw()]
		_finish()
		return
	for slot: int in slots:
		players[slot].hands = [_new_hand([_draw()], int(players[slot].stake))]
	_dealer.append(_draw())
	for slot: int in slots:
		players[slot].hands[0].cards.append(_draw())
	_dealer.append(_draw())
	for slot: int in slots:
		var hand: Dictionary = players[slot].hands[0]
		if Rules.natural(hand.cards):
			hand.status = "blackjack"
		elif not players[slot].connected:
			hand.status = "stand"
	if Rules.natural(_dealer):
		_finish()
	else:
		_advance()


func _play_hand(player: Dictionary, action: String) -> void:
	var hand: Dictionary = player.hands[int(turn.hand)]
	match action:
		"hit":
			hand.cards.append(_draw())
			var value := int(Rules.blackjack_value(hand.cards).value)
			if value >= 21:
				hand.status = "bust" if value > 21 else "stand"
		"stand":
			hand.status = "stand"
		"double":
			hand.bet = int(hand.bet) * 2
			hand.cards.append(_draw())
			hand.status = "bust" if int(Rules.blackjack_value(hand.cards).value) > 21 else "stand"
		"split":
			var second_card: int = hand.cards.pop_back()
			var ace := Rules.rank(second_card) == 14
			hand.split = true
			hand.split_aces = ace
			hand.cards.append(_draw())
			var next_hand := _new_hand([second_card, _draw()], int(hand.bet), true)
			next_hand.split_aces = ace
			if ace or int(Rules.blackjack_value(hand.cards).value) == 21:
				hand.status = "stand"
			if ace or int(Rules.blackjack_value(next_hand.cards).value) == 21:
				next_hand.status = "stand"
			player.hands.insert(int(turn.hand) + 1, next_hand)
	_advance()


func _advance() -> void:
	turn = {}
	for slot: int in _participants():
		for index: int in players[slot].hands.size():
			var hand: Dictionary = players[slot].hands[index]
			if hand.status == "playing" and not players[slot].connected:
				hand.status = "stand"
			if hand.status == "playing":
				turn = {"slot": slot, "hand": index}
				return
	# Busts and naturals are already decided, so the dealer only draws against a standing hand.
	while _hand_standing() and int(Rules.blackjack_value(_dealer).value) < 17:
		_dealer.append(_draw())
	_finish()


func _hand_standing() -> bool:
	for slot: int in _participants():
		for hand: Dictionary in players[slot].hands:
			if hand.status == "stand":
				return true
	return false


func _finish(number: int = -1) -> void:
	phase = "settled"
	turn = {}
	result = {"round_key": round_key(), "game": game, "players": [], "dealer": _dealer.duplicate(), "number": number}
	for slot: int in _participants():
		var row: Dictionary = players[slot]
		result.players.append({"slot": slot, "name": row.name, "stake": int(row.stake), "hands": row.hands.duplicate(true), "choice": row.choice, "card": int(row.card)})
	for row: Dictionary in result.players:
		var award := Rules.award_for(result, int(row.slot), int(row.stake))
		if not award.ok:
			push_error("Invalid host-generated lounge result: " + str(award))
			continue
		players[int(row.slot)].balance = mini(Rules.COIN_LIMIT, int(players[int(row.slot)].balance) + int(award.payout))
		row["payout"] = int(award.payout)
		row["net"] = int(award.net)
		row["outcomes"] = award.outcomes
	history.append(result.duplicate(true))
	while history.size() > 20:
		history.pop_front()


func leave_seat(slot: int) -> void:
	if not players.has(slot):
		return
	var player: Dictionary = players[slot]
	player.connected = false
	if phase == "betting" and player.ready:
		player.balance = int(player.balance) + int(player.stake)
		player.spent = int(player.spent) - int(player.stake)
		player.stake = 0
		player.ready = false
	elif phase == "playing" and game == "blackjack":
		for hand: Dictionary in player.hands:
			if hand.status == "playing":
				hand.status = "stand"
		_advance()
	revision += 1


func timeout_turn() -> void:
	if phase != "playing" or turn.is_empty():
		return
	var hand: Dictionary = players[int(turn.slot)].hands[int(turn.hand)]
	hand.status = "stand"
	_advance()
	revision += 1


func legal_actions(slot: int) -> Array:
	var actions: Array = []
	if not players.has(slot) or not players[slot].connected:
		return actions
	if slot == 0 and ((phase == "betting" and _participants().is_empty()) or (phase == "settled" and round_id < Rules.MAX_ROUNDS)):
		actions.append("settings")
	if phase == "betting":
		actions.append("cancel" if players[slot].ready else "ready")
		if slot == 0 and not _participants().is_empty():
			actions.append("deal")
	elif phase == "settled" and slot == 0 and round_id < Rules.MAX_ROUNDS:
		actions.append("next")
	elif phase == "playing" and int(turn.get("slot", -1)) == slot:
		actions.append_array(["hit", "stand"])
		for action: String in ["double", "split"]:
			if quote(slot, {"action": action, "id": "preview", "round": round_id, "confirm": true}).ok:
				actions.append(action)
	return actions


func snapshot(viewer: int) -> Dictionary:
	var seats: Array = []
	var slots := players.keys()
	slots.sort()
	for slot: int in slots:
		var row: Dictionary = players[slot].duplicate(true)
		if slot != viewer:
			row.balance = -1
			row.spent = -1
		for hand: Dictionary in row.hands:
			if slot != viewer and phase != "settled":
				hand.cards.fill(-1)
				hand["value"] = -1
				hand["soft"] = false
				# These two would name the hidden cards.
				hand["split_aces"] = false
				if hand.status == "blackjack":
					hand["status"] = "stand"
			else:
				hand.merge(Rules.blackjack_value(hand.cards), true)
		seats.append(row)
	var dealer := _dealer.duplicate()
	if phase != "settled" and dealer.size() > 1:
		for i: int in range(1, dealer.size()):
			dealer[i] = -1
	return {"session_id": session_id, "round_id": round_id, "round_key": round_key(), "revision": revision, "game": game, "free_play": free_play, "phase": phase, "players": seats, "dealer": dealer, "turn": turn.duplicate(), "result": result.duplicate(true), "history": history.duplicate(true), "rules": Rules.describe(game), "local_slot": viewer, "legal_actions": legal_actions(viewer), "balance": int(players.get(viewer, {}).get("balance", 0)), "session_limit": session_limit, "max_bet": max_bet}


func _error(code: String) -> Dictionary:
	return {"ok": false, "error": code}
