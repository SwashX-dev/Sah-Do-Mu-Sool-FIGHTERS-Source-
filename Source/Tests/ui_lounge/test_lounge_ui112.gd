extends SceneTree
## 1.1.2 audit: messages, confirmations, focus and drawing of the lounge screen. Run through qa111.py only.
const Wallet = preload("res://Scripts/lounge/table_wallet.gd")

var failures := 0
var passed := 0
var screen: Control
var save: Node


func _initialize() -> void:
	run.call_deferred()


func check(value: bool, message: String) -> void:
	print("PASS " if value else "FAIL ", message)
	if value:
		passed += 1
	else:
		failures += 1


func run() -> void:
	create_timer(45).timeout.connect(func() -> void:
		print("FAIL lounge UI 1.1.2 test timed out")
		quit(2))
	await process_frame
	if not str(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("SDMS_QA_111_"):
		push_error("Lounge UI tests require qa111.py isolation.")
		quit(2)
		return
	save = root.get_node("Save")
	var wallet := Wallet.new()
	wallet.bind(save)
	save.profile.coins = 1000
	wallet.open_session("crashed", false, 500)
	wallet.reserve("crashed:1", "roulette", 0, "op", 100, "red")
	check(int(save.profile.coins) == 900, "a stake is reserved before the crash")
	screen = (load("res://UI/Screens/lounge.tscn") as PackedScene).instantiate()
	root.add_child(screen)
	await process_frame
	screen.enter({})
	await process_frame
	check(int(save.profile.coins) == 1000 and wallet.active().is_empty(), "entering the lounge returns a stake that never started")
	check(screen._notice.text.contains("100"), "the returned stake is announced")
	check(str(screen.RULES.blackjack).contains("45 seconds"), "blackjack rules state the turn limit before play")
	screen._setup.visible = false
	screen._play.visible = true
	await _messages()
	await _confirmation()
	await _cards()
	await _wheel()
	screen._return_to_setup()
	screen.leave()
	screen.queue_free()
	await process_frame
	print("LOUNGE_UI112: %d passed, %d failed" % [passed, failures])
	quit(1 if failures else 0)


func view(extra: Dictionary = {}) -> Dictionary:
	var players: Array = []
	for i in 3:
		players.append({"slot": i, "name": "Player %d" % i, "char": "noel", "connected": true, "ready": false, "stake": 0, "balance": 9900, "spent": 0, "hands": []})
	var out := {"session_id": "ui112", "game": "blackjack", "free_play": true, "phase": "betting", "round_key": "ui112:1", "round_id": 1, "revision": 1, "players": players, "dealer": [], "turn": {}, "local_slot": 0, "legal_actions": ["ready", "settings"], "balance": 9900, "max_bet": 1000, "session_limit": 5000, "history": [], "result": {}}
	out.merge(extra, true)
	return out


func _messages() -> void:
	screen._on_view(view())
	screen._service_failed("coins")
	screen._on_view(view({"revision": 2}))
	check(screen._notice.text.contains("too low"), "a refusal stays readable when the table refreshes")


func _confirmation() -> void:
	var app := root.get_node("App")
	# The confirmation needs the service to exist. The table itself is not used here.
	screen._service = (load(screen.SERVICE) as GDScript).new()
	screen.add_child(screen._service)
	for case: Dictionary in [{"name": "another player pressing Ready does not cancel my confirmation", "expect": true}, {"name": "a new round cancels a confirmation that belongs to the old one", "expect": false}]:
		screen._on_view(view({"revision": 3}))
		var answer := {}
		var ask := func() -> void: answer["value"] = await screen._confirm_commit("Confirm", "Commit 100", 100)
		ask.call()
		await process_frame
		var changed := view({"revision": 4})
		if case.expect:
			changed.players[1].ready = true
			changed.players[1].stake = 100
		else:
			changed.round_id = 2
			changed.round_key = "ui112:2"
		screen._on_view(changed)
		var modal := _modal(app)
		check(modal != null, "the confirmation is open")
		if modal != null:
			modal.emit_signal(&"answered", true)
		for i in 5:
			await process_frame
		check(answer.get("value") == case.expect, case.name)
	screen._service.free()
	screen._service = null


func _modal(from: Node) -> Node:
	for child: Node in from.get_children(true):
		if child.has_signal(&"answered") and not child.is_queued_for_deletion():
			return child
		var found := _modal(child)
		if found != null:
			return found
	return null


func _cards() -> void:
	var dealt := view({"phase": "playing", "round_key": "ui112:5", "dealer": [3, -1], "turn": {"slot": 0, "hand": 0}, "legal_actions": ["hit", "stand"]})
	dealt.players[0].hands = [{"cards": [8, 4], "value": 16, "soft": false, "bet": 100, "status": "playing"}]
	dealt.players[0].stake = 100
	screen._on_view(dealt)
	await process_frame
	screen._table._layout()
	await process_frame
	var opaque := true
	for card: Control in screen._table._cards.values():
		opaque = opaque and is_equal_approx(card.modulate.a, 1.0)
	check(screen._table._cards.size() == 4 and opaque, "resizing the window during the deal leaves every card visible")
	screen._table.state = {"result": {"players": [{"slot": 0, "net": -100, "outcomes": ["win", "loss", "loss"]}]}}
	check(screen._table._outcome({"slot": 0}) != "Win", "a split round does not show only its first hand")


func _wheel() -> void:
	var betting := view({"game": "roulette", "round_key": "ui112:7", "legal_actions": ["ready", "settings"]})
	screen._on_view(betting)
	screen._actions.ready.grab_focus()
	var before: String = screen._balance.text
	var spun := view({"game": "roulette", "round_key": "ui112:7", "phase": "settled", "legal_actions": ["next", "settings"], "balance": 13500})
	spun.result = {"number": 7, "players": [{"slot": 0, "stake": 100, "net": 3500, "payout": 3600, "outcomes": ["win"]}]}
	spun.history = [spun.result.duplicate(true)]
	screen._on_view(spun)
	check(screen._table.motion_active(), "the wheel is turning")
	check(screen._balance.text == before, "the balance does not reveal the result before the ball lands")
	check(screen._history.disabled, "the history does not reveal the result before the ball lands")
	await create_timer(3.2).timeout
	await process_frame
	check(screen._balance.text.contains("13,500") and not screen._history.disabled, "balance and history update when the ball lands")
	check(root.gui_get_focus_owner() == screen._actions.next, "focus moves to Next round after the spin")
