extends SceneTree
## For the coordinator's private-desktop render111.py runner only. Never run on the source project.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if not str(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("SDMS_QA_111_"):
		quit(2)
		return
	create_timer(35).timeout.connect(func() -> void: quit(2))
	await process_frame
	root.content_scale_size = Vector2i(1920, 1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var scene := load("res://UI/Screens/lounge.tscn") as PackedScene
	var screen: Control = scene.instantiate()
	if not screen.has_method("enter"):
		quit(1)
		return
	root.add_child(screen)
	screen.enter({})
	await capture("lounge_setup")
	var players: Array = []
	for i in 6:
		players.append({"slot": i, "name": ["Noel", "Jun", "Mira", "Eli", "Rowan", "Kai"][i], "char": ["noel", "kyle", "kaden", "noel", "kyle", "kaden"][i], "connected": true, "ready": true, "stake": 100, "balance": 9900, "spent": 100, "hands": [{"cards": [12, 9] if i == 0 else [-1, -1], "value": 21 if i == 0 else -1, "soft": false, "bet": 100, "status": "playing"}]})
	var view := {"session_id": "capture", "game": "blackjack", "free_play": true, "phase": "playing", "round_key": "capture:1", "round_id": 1, "revision": 1, "players": players, "dealer": [3, -1], "turn": {"slot": 0, "hand": 0}, "local_slot": 0, "legal_actions": ["hit", "stand", "double", "split"], "balance": 9900, "max_bet": 1000, "session_limit": 5000, "history": [], "result": {}}
	screen._setup.visible = false
	screen._play.visible = true
	screen._on_view(view)
	await capture("lounge_blackjack")
	view.players[0].hands = [{"cards": [0, 5, 12], "value": 20, "soft": true, "bet": 100, "status": "playing"}, {"cards": [13, 24], "value": 12, "soft": false, "bet": 100, "status": "playing"}, {"cards": [26, 38], "value": 13, "soft": true, "bet": 100, "status": "playing"}, {"cards": [39, 45], "value": 10, "soft": false, "bet": 100, "status": "playing"}]
	screen._on_view(view)
	await capture("lounge_split")
	view.game = "roulette"
	view.phase = "betting"
	view.round_key = "capture:2"
	view.turn = {}
	view.legal_actions = ["ready", "settings"]
	screen._on_view(view)
	screen._choose({"type": "straight", "number": 0})
	await capture("lounge_roulette")
	view.game = "high_card"
	view.phase = "settled"
	view.round_key = "capture:3"
	view.legal_actions = ["next", "settings"]
	view.dealer = []
	view.result = {"players": [{"slot": 0, "net": 100, "payout": 200, "outcomes": ["win"]}]}
	for player: Dictionary in view.players:
		player.hands = []
		player.card = 12 - int(player.slot)
	screen._on_view(view)
	await capture("lounge_high_card")
	screen._show_rules()
	await capture("lounge_rules")
	screen.leave()
	screen.queue_free()
	await process_frame
	quit(0)


func capture(label: String) -> void:
	await create_timer(0.7).timeout
	await RenderingServer.frame_post_draw
	var folder := "user://lounge_captures/"
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder + label + ".png"
	var result := root.get_texture().get_image().save_png(path)
	print("CAPTURE ", ProjectSettings.globalize_path(path), " ", result)
