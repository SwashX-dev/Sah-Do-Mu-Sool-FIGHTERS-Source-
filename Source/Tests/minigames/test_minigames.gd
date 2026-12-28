extends SceneTree
const Game := preload("res://Scripts/minigames/round.gd")
const Wire := preload("res://Scripts/minigames/snapshot.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
var failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		if failed < 8:
			push_error(what)


func _run() -> void:
	if not str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("SDMS_QA_"):
		push_error("Minigame persistence tests need the isolated test profile.")
		quit(2)
		return
	var script: Script = Game.Brain
	if not script.can_instantiate():
		quit(1)
		return
	for path in ["res://Scripts/minigames/room.gd","res://Scripts/minigames/record.gd","res://UI/Screens/minigames_court.gd","res://UI/Screens/minigames.gd","res://Tests/minigames/capture.gd"]:
		var check: Script = load(path)
		_check(check != null and check.can_instantiate(),path)
	for mode: String in Game.MODES:
		for count in range(2,7):
			var roster := []
			for i in count:
				roster.append({"kind":"cpu"})
			var report := []
			for n in 3:
				var game := Game.new(mode, roster, n == 1, 801+n)
				var guest := Game.new(mode, roster, n == 1, 801+n)
				var max_size := 0
				while not game.finished and game.tick < 5500:
					game.step([])
					if game.tick % 15 == 0 or game.finished:
						var data := Wire.pack(game)
						max_size = maxi(max_size, data.size())
						_check(Wire.apply(guest,data), "frame rejected at %s %s %s" % [mode,count,game.tick])
						_check(Wire.pack(guest) == data, "frame did not round-trip")
				_check(game.finished and guest.finished, "timeout")
				_check(max_size <= 210, "frame budget")
				var scores := []
				for p: Dictionary in game.players:
					scores.append(p.score)
				report.append([game.tick/60,game.winner,scores])
			print(mode," ",count," [seconds, winner, scores] ",report)
	_examples()
	if failed == 0:
		await _screen()
	print("MINI simulation failures ",failed)
	quit(int(failed != 0))


func _screen() -> void:
	var app := root.get_node("App")
	var save := root.get_node("Save")
	var controls := root.get_node("Controls")
	var economy := root.get_node("Economy")
	var record := load("res://Scripts/minigames/record.gd")
	await app.goto(&"minigames")
	var s: Control = app.screen
	await process_frame
	_check(s.page=="home","home")
	for card in s._cards:
		_check(not card._scenery.is_empty() and card._hero != null,"mode art")
	s._join()
	s._stats()
	s._home()
	controls.add_pad(21,"Test controller","minigame-qa")
	s.count = 6
	s.humans = 3
	s._local(0)
	_check(controls.assigned(2).id == 21,"assign controller")
	var joy := InputEventJoypadButton.new()
	joy.device = 21
	joy.button_index = JOY_BUTTON_A
	joy.pressed = true
	controls.handle_event(joy)
	_check(bool(controls.sample(2) & C.IN_JUMP),"controller jump")
	joy.pressed = false
	controls.handle_event(joy)
	controls.remove_pad(21)
	for i in 6:
		controls.add_pad(40+i,"Test gamepad","mini-pad-%d" % i)
	s.humans = 6
	s._setup()
	for i in 6:
		_check(controls.assigned(i).id == 40+i,"six individual controllers")
	var press := InputEventJoypadButton.new()
	press.device = 45
	press.button_index = JOY_BUTTON_X
	press.pressed = true
	controls.handle_event(press)
	_check(bool(controls.sample(5) & C.IN_LIGHT) and not controls.sample(0) & C.IN_LIGHT,"independent controller action")
	for i in 6:
		controls.remove_pad(40+i)
	s.humans = 1
	for i in 4:
		s._local(i)
		s._start()
		s.set_physics_process(false)
		var r: Game = s.game
		for t in 380:
			r.step([C.IN_RIGHT|C.IN_LIGHT if t%60 < 33 else C.IN_JUMP])
			if t%12 == 0:
				s.court.sync(0.1)
		await process_frame
		await process_frame
		_check(s.court.views.size()==6,"fighter count")
		if i==3:
			for v in s.court.views:
				_check(v.weapon.loadout_id()=="training_staff","standard staff")
		s._stop()
	var round_: Game = Game.new("dojo",[{},{}],false,4)
	round_.tick = 3599
	round_.players[0].score = 4
	round_.step([])
	var prior: Dictionary = record.summary(save.profile)
	var prior_coins: int = economy.coins()
	var regular: Dictionary = save.profile.get("stats",{}).duplicate(true)
	_check(record.finish(save,economy,round_,0,43)==30,"record win")
	_check(record.finish(save,economy,round_,0,43)==0,"idempotent settlement")
	save.load_profile()
	_check(economy.coins()==prior_coins+30,"coins persist")
	_check(save.profile.minigames.wins==prior.wins+1,"stats persist")
	_check(save.profile.get("stats",{})==regular,"regular stats unchanged")
	var stalled := Game.new("staff",[{},{}],false,54)
	stalled.tick = 800
	_check(record.finish(save,economy,stalled,0,500)==0 and not stalled.settled,"unfinished round has no payout")
	s.count = 2
	s._local(0)
	s._start()
	s.game = round_
	s.court.game = round_
	s._results()
	s._start()
	_check(s.page=="play" and s.game != round_ and s.game.tick==-180,"local rematch")
	s._stop()
	s._home()
	await process_frame


func _examples() -> void:
	var game := Game.new("dojo",[{},{}],false,1)
	game.tick = 14
	game.players[0].x = 920.0
	game.players[1].x = 1000.0
	game.step([])
	_check(game.zone_owner == -2 and game.players[0].score == 0,"contested")
	game.players[1].x = 1600.0
	game.tick = 29
	game.step([])
	_check(game.players[0].score == 1,"capture")
	game.players[1].score = 1
	game.tick = 3599
	game.players[0].x = 140.0
	game.players[1].x = 1750.0
	game.step([])
	_check(game.overtime and not game.finished,"overtime")
	game.players[0].x = float(game.zone_x)
	for i in 15:
		game.step([])
	_check(game.finished and game.winner == 0,"overtime point")
	var copy := Game.new("dojo",[{},{}],false,1)
	var data := Wire.pack(game)
	data[Wire.HEADER+18] = 999
	_check(not Wire.apply(copy,data) and copy.tick == -180,"reject corrupt frame atomically")
	for action in [C.IN_BLOCK, C.IN_LIGHT, C.IN_DODGE, 0]:
		game = Game.new("dodge",[{},{}],false,1)
		game.tick = 0
		game.balls[1].held = false
		game.players[1].ball = -1
		game.balls[0].held = false
		game.players[0].ball = -1
		game.balls[0].hot = true
		game.balls[0].x = game.players[1].x - 24.0
		game.balls[0].vx = 19.0
		game.balls[0].y = 728.0
		game.step([0,action])
		match action:
			C.IN_BLOCK: _check(game.players[1].ball == 0,"catch")
			C.IN_LIGHT: _check(game.balls[0].vx < 0,"deflect")
			C.IN_DODGE: _check(game.players[1].lives == 3,"avoid")
			_: _check(game.players[1].lives == 2,"damage")
	game = Game.new("dodge",[{},{}],false,13)
	game.tick = 0
	for i in 54:
		game.step([C.IN_LIGHT,0])
	game.step([])
	_check(game.balls[0].hot and game.balls[0].vx>20 and game.players[0].ball == -1,"charged throw on release")
	game.tick = game.limit-1
	game.step([])
	_check(game.overtime and game.players[1].lives==1,"dodge sudden death")
	game = Game.new("staff",[{}, {}, {}],false,2)
	game.tick = game.limit-1
	game.players[2].lives = 2
	game.step([])
	_check(game.overtime and game.players[2].out and game.players[0].lives==1,"tied staff finalists")
	game.players[0].y = 1015.0
	game.step([])
	_check(game.finished and game.winner==1,"sudden death ring-out")
	game = Game.new("lava",[{}, {}, {}],false,2)
	game.tick = 224
	game.step([])
	_check(game.platforms.any(func(p: Dictionary) -> bool: return p.warn>0),"advance warning")
	for i in 100:
		game.step([])
	_check(game.platforms.any(func(p: Dictionary) -> bool: return p.gone>0),"crumble")
	game.players[1].y = float(game.lava_y)
	game.step([])
	_check(game.players[1].out and not game.finished,"eliminated spectator")
