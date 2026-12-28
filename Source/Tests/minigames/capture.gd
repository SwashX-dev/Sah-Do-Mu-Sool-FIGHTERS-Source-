extends SceneTree
## Parent's private render harness supplies the output directory after --.
## Seek real CPU rounds without committing any results or changing the profile.
const Game := preload("res://Scripts/minigames/round.gd")
const Wire := preload("res://Scripts/minigames/snapshot.gd")
var folder := ""
var failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if OS.get_cmdline_user_args().is_empty() or DisplayServer.get_name()=="headless":
		quit(2)
		return
	folder = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(folder)
	var app := root.get_node("App")
	await app.goto(&"minigames")
	var s: Control = app.screen
	s.set_physics_process(false)
	await _capture("menu")
	s.count = 6
	s._local(0)
	await _capture("setup")
	var cast := ["kyle","natalie","noel","mason","gavin","jovanni"]
	var seats := []
	for id: String in cast:
		seats.append({"char":id,"name":id.capitalize(),"rarity":"standard","kind":"cpu","gear":{}})
	for mode: String in Game.MODES:
		var n := 6 if mode in ["lava","dodge"] else 4
		s.roster = seats.slice(0,n)
		s.mode = mode
		var r := Game.new(mode,s.roster,false,498)
		var best := -INF
		var state := []
		for i in 1560:
			r.step([])
			if r.finished:
				break
			if r.tick < 52 or r.tick%2:
				continue
			var score := _score(r)
			if score > best:
				best = score
				state = Wire.pack(r)
		var show := Game.new(mode,s.roster,false,498)
		if state.is_empty() or not Wire.apply(show,state):
			push_error("No preview for "+mode)
			failed = true
			continue
		s._play(show)
		await _capture(mode)
		s._stop()
	s._home()
	await process_frame
	quit(int(failed))


func _score(r: Game) -> float:
	var points := minf(r.tick*0.002, 1.0)
	for p: Dictionary in r.players:
		if p.out or p.respawn:
			points -= 15
		if p.attack > 6:
			points += 1.2
		if p.floor < 0:
			points += 0.7
		for v: Dictionary in r.players:
			if p.slot < v.slot and absf(p.x-v.x)<133 and absf(p.y-v.y)<177:
				points -= 2.0
	for q: Dictionary in r.platforms:
		if q.warn:
			points += 4
	for b: Dictionary in r.balls:
		if b.hot:
			points += 2.0
	if r.mode=="dojo" and r.zone_owner == -2:
		points += 3
	return points


func _capture(key: String) -> void:
	await create_timer(0.14).timeout
	await RenderingServer.frame_post_draw
	var path := folder.path_join("minigames_"+key+".png")
	var status := root.get_texture().get_image().save_png(path)
	failed = failed or status != OK
	print("MINI render ",key," ",status)
