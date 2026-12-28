extends SceneTree
## Isolated presentation smoke and public-snapshot interaction tests. Run through qa111.py only.

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(value: bool, message: String) -> void:
	print("PASS " if value else "FAIL ", message)
	if not value:
		failures += 1


func run() -> void:
	create_timer(30).timeout.connect(func() -> void:
		print("FAIL lounge UI test timed out")
		quit(2))
	await process_frame
	if not str(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("SDMS_QA_111_"):
		push_error("Lounge UI tests require qa111.py isolation.")
		quit(2)
		return
	var scene := load("res://UI/Screens/lounge.tscn") as PackedScene
	check(scene != null, "lounge scene compiles")
	if scene == null:
		quit(1)
		return
	var screen: Control = scene.instantiate()
	if not screen.has_method("enter"):
		check(false, "lounge script loaded")
		screen.free()
		quit(1)
		return
	root.add_child(screen)
	screen.size = Vector2(1920, 1080)
	await process_frame
	screen.enter({})
	await process_frame
	check(screen.first_focus() != null, "setup has controller focus")
	check(screen._setup.visible and not screen._play.visible, "lounge opens with rules and setup")
	screen._select_setup_game("roulette")
	check(screen._setup_rules.text.contains("SINGLE ZERO"), "roulette rules are visible before play")
	screen._show_rules()
	check(screen._overlay.visible and screen._overlay_text.text.contains("35:1"), "full roulette odds and payouts are available")
	screen._close_overlay()
	var players: Array = []
	for i in 6:
		players.append({"slot": i, "name": "LongPlayerName%d" % i, "char": "noel", "connected": true, "ready": true, "stake": 100, "balance": 9900, "spent": 100, "hands": [{"cards": [12, 9] if i == 0 else [-1, -1], "value": 21 if i == 0 else 0, "soft": false, "bet": 100, "status": "playing"}]})
	var view := {"game": "blackjack", "free_play": true, "phase": "playing", "round_key": "ui:1", "round_id": 1, "revision": 1, "players": players, "dealer": [3, -1], "turn": {"slot": 0, "hand": 0}, "local_slot": 0, "legal_actions": ["hit", "stand", "double", "split"], "balance": 9900, "max_bet": 1000, "session_limit": 5000, "history": [], "result": {}}
	screen._setup.visible = false
	screen._play.visible = true
	screen._on_view(view)
	await process_frame
	check(screen._table._cards.size() == 14, "six hands and dealer rendered from public snapshot")
	check(screen._table._cards["dealer:1"].card_id == -1, "dealer hole card remains hidden")
	check(screen._table._cards["1:0:0"].card_id == -1, "remote hand remains hidden")
	check(not screen._actions.hit.disabled and screen._actions.hit.visible, "legal local turn actions enabled")
	view.turn.slot = 3
	view.legal_actions = []
	screen._on_view(view)
	check(screen._actions.hit.disabled and screen._actions.stand.disabled, "other player's turn cannot trigger local actions")
	view.phase = "betting"
	view.game = "roulette"
	view.legal_actions = ["ready", "settings"]
	view.turn = {}
	view.dealer = []
	view.round_key = "ui:2"
	screen._on_view(view)
	screen._choose({"type": "straight", "number": 0})
	check(screen._choice.number == 0 and screen._selection.text.contains("35:1"), "zero is a selectable straight wager with exact payout")
	check(screen._table._cards.is_empty() and screen._table._wheel.visible, "switching games clears cards and displays wheel")
	view.phase = "settled"
	view.legal_actions = ["next"]
	view.result = {"number": 32}
	screen._on_view(view)
	check(screen._table._wheel.result == 32, "wheel uses authoritative outcome")
	var card_script := load("res://UI/Screens/lounge_card.gd")
	check(card_script.RANKS[12] == "A" and card_script.RANKS[0] == "2", "card faces match engine encoding")
	var high_view := view.duplicate(true)
	high_view.game = "high_card"
	high_view.round_key = "ui:3"
	high_view.result = {}
	high_view.dealer = [8]
	for player: Dictionary in high_view.players:
		player.hands = []
		player.card = 12 - int(player.slot)
	screen._on_view(high_view)
	check(screen._table._cards.size() == 7 and screen._table._cards["0:0:0"].card_id == 12, "high-card player.card values render with shared dealer")
	check(screen._return_to_setup(), "presentation can return to setup")
	var coins_before: int = int(root.get_node("Save").profile.get("coins", 0))
	for game: String in ["blackjack", "roulette", "high_card"]:
		screen._select_setup_game(game)
		screen._options.free_play = true
		screen._start_solo()
		check(is_instance_valid(screen._service), "%s opens through the real service" % game)
		if not is_instance_valid(screen._service):
			continue
		screen._send({"action": "ready", "amount": 100, "choice": "red", "confirm": true})
		check((screen._view.get("legal_actions", []) as Array).has("deal"), "%s ready enables host deal" % game)
		screen._send({"action": "deal"})
		for _step in 8:
			if screen._view.get("phase", "") != "playing":
				break
			screen._send({"action": "stand"})
		check(screen._view.get("phase", "") == "settled", "%s round settles through UI service hook" % game)
		screen._show_history()
		check(screen._overlay_text.text.contains("stake 100"), "%s history shows settled stake" % game)
		screen._close_overlay()
		check(screen._return_to_setup(), "%s closes safely after settlement" % game)
		await process_frame
	check(int(root.get_node("Save").profile.get("coins", 0)) == coins_before, "all practice games leave earned golden coins unchanged")
	screen.leave()
	screen.queue_free()
	await process_frame
	print("LOUNGE_UI: ", failures, " failure(s)")
	quit(1 if failures else 0)
