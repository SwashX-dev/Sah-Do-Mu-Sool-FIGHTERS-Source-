extends RefCounted
## Shared, deterministic rules. A settlement contains evidence, never a requested award.

const GAMES := ["blackjack", "roulette", "high_card"]
const MAX_SEATS := 6
const MAX_HANDS := 4
const MIN_BET := 10
const MAX_BET := 1000
const MAX_SESSION := 50000
const DEFAULT_LIMIT := 5000
const MAX_ROUNDS := 100
const PRACTICE_CHIPS := 10000
const COIN_LIMIT := 999999999
const RED := [1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36]


static func integer(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floor(float(value)) and float(value) >= low and float(value) <= high


static func rank(card: int) -> int:
	return card % 13 + 2


static func card_name(card: int) -> String:
	if card < 0 or card > 51:
		return "Hidden card"
	var r := rank(card)
	var face := str(r)
	if r >= 11:
		face = ["Jack", "Queen", "King", "Ace"][r - 11]
	return face + " of " + ["clubs", "diamonds", "hearts", "spades"][card / 13]


static func blackjack_value(cards: Array) -> Dictionary:
	var total := 0
	var aces := 0
	for card: Variant in cards:
		var r := rank(int(card))
		if r == 14:
			aces += 1
			total += 11
		else:
			total += mini(r, 10)
	while total > 21 and aces > 0:
		total -= 10
		aces -= 1
	return {"value": total, "soft": aces > 0}


static func natural(cards: Array, split: bool = false) -> bool:
	return not split and cards.size() == 2 and int(blackjack_value(cards).value) == 21


static func blackjack_award(cards: Array, dealer: Array, bet: int, split: bool = false) -> Dictionary:
	var player_value := int(blackjack_value(cards).value)
	var dealer_value := int(blackjack_value(dealer).value)
	if player_value > 21:
		return {"payout": 0, "outcome": "bust"}
	if natural(dealer):
		return {"payout": bet if natural(cards, split) else 0, "outcome": "push" if natural(cards, split) else "dealer_blackjack"}
	if natural(cards, split):
		return {"payout": bet * 5 / 2, "outcome": "blackjack"}
	if dealer_value > 21 or player_value > dealer_value:
		return {"payout": bet * 2, "outcome": "win"}
	if player_value == dealer_value:
		return {"payout": bet, "outcome": "push"}
	return {"payout": 0, "outcome": "loss"}


## European single-zero layout. Return {} for an illegal/unknown choice.
static func roulette_bet(choice: Variant) -> Dictionary:
	var kind := ""
	var numbers: Array = []
	var spec: Dictionary = choice if choice is Dictionary else {}
	if choice is String:
		kind = choice
	elif choice is Dictionary:
		kind = str(spec.get("type", ""))
	else:
		return {}
	if kind in ["red", "black", "even", "odd", "low", "high"]:
		for n: int in range(1, 37):
			if (kind == "red" and n in RED) or (kind == "black" and n not in RED) or (kind == "even" and n % 2 == 0) or (kind == "odd" and n % 2 == 1) or (kind == "low" and n <= 18) or (kind == "high" and n >= 19):
				numbers.append(n)
	elif kind in ["dozen1", "dozen2", "dozen3", "column1", "column2", "column3"]:
		var index := int(kind.right(1))
		for n: int in range(1, 37):
			if (kind.begins_with("dozen") and (n - 1) / 12 == index - 1) or (kind.begins_with("column") and (n - 1) % 3 == index - 1):
				numbers.append(n)
	elif kind == "straight":
		if not integer(spec.get("number"), 0, 36):
			return {}
		numbers = [int(spec.number)]
	elif kind in ["split", "street", "corner", "six_line", "trio", "basket"]:
		if not spec.get("numbers") is Array:
			return {}
		for value: Variant in spec.numbers:
			if not integer(value, 0, 36) or int(value) in numbers:
				return {}
			numbers.append(int(value))
		numbers.sort()
		if not _inside_valid(kind, numbers):
			return {}
	else:
		return {}
	return {"type": kind, "numbers": numbers, "gross_multiplier": 36 / numbers.size(), "probability": float(numbers.size()) / 37.0, "odds": "%d / 37" % numbers.size()}


## The same bet without anything else a client may have added. Every seat receives this value.
static func canonical_choice(choice: Variant) -> Variant:
	var bet := roulette_bet(choice)
	if bet.is_empty():
		return ""
	if bet.type == "straight":
		return {"type": "straight", "number": bet.numbers[0]}
	if bet.type in ["split", "street", "corner", "six_line", "trio", "basket"]:
		return {"type": bet.type, "numbers": bet.numbers}
	return bet.type


static func _inside_valid(kind: String, n: Array) -> bool:
	if kind == "split" and n.size() == 2:
		return (n[0] == 0 and n[1] in [1, 2, 3]) or (n[0] > 0 and (n[1] - n[0] == 3 or (n[1] == n[0] + 1 and (int(n[0]) - 1) / 3 == (int(n[1]) - 1) / 3)))
	if kind == "street" and n.size() == 3:
		return n[0] > 0 and (int(n[0]) - 1) % 3 == 0 and n == [n[0], n[0] + 1, n[0] + 2]
	if kind == "corner" and n.size() == 4:
		return n[0] > 0 and int(n[0]) % 3 != 0 and n == [n[0], n[0] + 1, n[0] + 3, n[0] + 4]
	if kind == "six_line" and n.size() == 6:
		return n[0] > 0 and (int(n[0]) - 1) % 3 == 0 and n == [n[0], n[0] + 1, n[0] + 2, n[0] + 3, n[0] + 4, n[0] + 5]
	if kind == "trio":
		return n == [0, 1, 2] or n == [0, 2, 3]
	return kind == "basket" and n == [0, 1, 2, 3]


static func describe(game: String) -> Dictionary:
	var common := {"min_bet": MIN_BET, "max_bet": MAX_BET, "max_session": MAX_SESSION, "default_session_limit": DEFAULT_LIMIT, "max_rounds": MAX_ROUNDS, "max_seats": MAX_SEATS, "currency": "Fictional golden coins only; practice uses separate chips.", "disconnect": "Before the deal, unstarted wagers are refunded. After the deal, disconnected blackjack hands stand. A locked round without a recoverable result is forfeited.", "confirmation": "Confirm every wager, double and split. No automatic repeat betting."}
	match game:
		"blackjack":
			common["text"] = "Six decks. Dealer stands on soft 17. Blackjack pays 3:2; ordinary wins 1:1; pushes return the wager. Even wagers. Double on any initial two cards, including after splits. Split identical ranks to at most four hands. Split aces get one card and stand; split 21 is not blackjack. No insurance or surrender. Turns expire after 45 seconds and stand."
		"roulette":
			common["text"] = "European single zero: each number has probability 1/37. Zero loses all outside bets. Net payouts: straight 35:1, split 17:1, street/trio 11:1, corner/basket 8:1, six line 5:1, dozen/column 2:1, red/black/even/odd/low/high 1:1."
		"high_card":
			common["text"] = "One shared 52-card deck; ace high, suits equal. Alone, beat the dealer for 1:1; equal rank pushes. With friends, the sole highest card wins 1:1 from the house; tied highest cards push, lower cards lose. There is no pooled pot or player transfer. Every player is equally likely to hold the unique highest card; ties reduce that chance."
	return common


static func valid_cards(cards: Variant, minimum: int = 1, maximum: int = 24) -> bool:
	if not cards is Array or cards.size() < minimum or cards.size() > maximum:
		return false
	for card: Variant in cards:
		if not integer(card, 0, 51):
			return false
	return true


## Verify only bounded, rule-derived results. No payout field is consumed.
static func award_for(result: Dictionary, slot: int, stake: int) -> Dictionary:
	var game := str(result.get("game", ""))
	if game not in GAMES or not result.get("players") is Array or result.players.is_empty() or result.players.size() > MAX_SEATS:
		return {"ok": false, "error": "result"}
	var mine: Dictionary = {}
	var seen: Array = []
	for row: Variant in result.players:
		if not row is Dictionary or not integer(row.get("slot"), 0, MAX_SEATS - 1) or int(row.slot) in seen or not integer(row.get("stake"), MIN_BET, MAX_BET * MAX_HANDS * 2):
			return {"ok": false, "error": "result"}
		seen.append(int(row.slot))
		if int(row.slot) == slot:
			mine = row
	if mine.is_empty() or int(mine.stake) != stake:
		return {"ok": false, "error": "stake"}
	var payout := 0
	var outcomes: Array = []
	match game:
		"blackjack":
			if not valid_cards(result.get("dealer"), 2) or not mine.get("hands") is Array or mine.hands.is_empty() or mine.hands.size() > MAX_HANDS:
				return {"ok": false, "error": "cards"}
			var bets := 0
			var all_cards: Array = result.dealer.duplicate()
			for hand: Variant in mine.hands:
				if not hand is Dictionary or not valid_cards(hand.get("cards"), 2) or not integer(hand.get("bet"), MIN_BET, MAX_BET * 2) or int(hand.bet) % 2 != 0 or not hand.get("split", false) is bool:
					return {"ok": false, "error": "hand"}
				bets += int(hand.bet)
				all_cards.append_array(hand.cards)
				var award := blackjack_award(hand.cards, result.dealer, int(hand.bet), hand.get("split", false))
				payout += int(award.payout)
				outcomes.append(award.outcome)
			if bets != stake:
				return {"ok": false, "error": "stake"}
			for card: Variant in all_cards:
				if all_cards.count(card) > 6:
					return {"ok": false, "error": "cards"}
		"roulette":
			if not integer(result.get("number"), 0, 36):
				return {"ok": false, "error": "number"}
			var bet := roulette_bet(mine.get("choice"))
			if bet.is_empty():
				return {"ok": false, "error": "choice"}
			payout = stake * int(bet.gross_multiplier) if int(result.number) in bet.numbers else 0
			outcomes.append("win" if payout > 0 else "loss")
		"high_card":
			var cards: Array = []
			var best := 0
			var winners := 0
			for row: Dictionary in result.players:
				if not integer(row.get("card"), 0, 51) or int(row.card) in cards:
					return {"ok": false, "error": "cards"}
				cards.append(int(row.card))
				var r := rank(int(row.card))
				if r > best:
					best = r
					winners = 1
				elif r == best:
					winners += 1
			if cards.size() == 1:
				if not valid_cards(result.get("dealer"), 1, 1) or int(result.dealer[0]) in cards:
					return {"ok": false, "error": "cards"}
				var difference := rank(int(mine.card)) - rank(int(result.dealer[0]))
				payout = stake * 2 if difference > 0 else (stake if difference == 0 else 0)
			else:
				payout = (stake * 2 if winners == 1 else stake) if rank(int(mine.card)) == best else 0
			outcomes.append("win" if payout > stake else ("push" if payout == stake else "loss"))
	return {"ok": true, "payout": payout, "net": payout - stake, "outcomes": outcomes}
