extends SceneTree
## Start each authored encounter with a saved mixed build and tick the actual combat session.
const Files = preload("res://Scripts/meta/user_files.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const Setup = preload("res://Scripts/story/story_setup.gd")
const C = preload("res://Scripts/sim/sim_const.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	var custom = load("res://Scripts/story/custom_fighter.gd")
	var daily = load("res://Scripts/story/daily.gd")
	var save = root.get_node("Save")
	var before: int = save.profile.coins
	var stats: Dictionary = custom.preset("Aerial Specialist")
	var draft := {"base":"gavin", "name":"Student", "moveset":"kaden", "ultimate":"owen", "stats":stats, "gear":{}}
	var ok: bool = custom.save_slot(3, draft)
	ok = ok and daily.claim().ok and not daily.claim().ok
	save.load_profile()
	ok = ok and save.profile.coins == before + 1000 and not daily.claim().ok and custom.active_slot() == 3
	print("Creator and daily reward reload ", ok)
	var count := 0
	for mission: Dictionary in Story.missions():
		var game = load("res://UI/Screens/story_match.tscn").instantiate()
		root.add_child(game)
		game.enter({"mission":mission})
		var sim = game.session.sim
		var inputs := PackedInt32Array()
		inputs.resize(sim.loadouts.size())
		for tick in 220:
			game.session.advance(inputs)
		var player = sim.loadouts[0]
		var cfg: Dictionary = game.view.cfg
		var verified: bool = game.session.fight_ticks > 0
		if mission.kind in ["bell", "landing"]:
			verified = verified and game.view.objective_points == PackedVector2Array([game.session.marker()])
		if mission.has("hero"):
			verified = verified and player.id == mission.hero and not player.has("custom")
		else:
			# The body and the chosen ultimate are separate parts of the student.
			verified = verified and player.stars.jump == 6 and player.id == "gavin" and player.ultimate_id == "owen" and cfg.players[0].char == "gavin" and player.has("custom")
		# Every opponent is the fighter the mission names, never a stand-in.
		var foes: Array = game.session.enemies
		var named := Setup.foes(game.mission, 0)
		verified = verified and foes.size() == named.size()
		for i in foes.size():
			var foe: Dictionary = cfg.players[foes[i]]
			verified = verified and foe.char == named[i] and sim.loadouts[foes[i]].id == named[i] and foe.rarity == ("grandmaster" if named[i] == "mastergeorge" else "standard")
		print("Mission ",mission.id," seats ",inputs.size()," started ",verified)
		count += int(verified)
		game.leave()
		game.queue_free()
		await process_frame
	print("Started ",count," of 90 with custom fighter")
	Files.cleanup()
	quit(0 if ok and count == 90 else 1)
