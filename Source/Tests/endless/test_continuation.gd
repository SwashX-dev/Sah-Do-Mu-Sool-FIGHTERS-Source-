extends SceneTree
## Reaching the display limit must never end the session or lock the upgrade screen.
const Harness := preload("res://Tests/meta/harness.gd")
const Kit := preload("res://Tests/endless/endless_kit.gd")
const Run := preload("res://Scripts/endless/endless_run.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var t := Harness.new()
	var kit := Kit.new()
	kit.content = root.get_node("Content")
	for mode: String in ["solo", "online"]:
		var roster := [kit.hero()] if mode == "solo" else [kit.hero(), kit.hero("noel")]
		for at: int in [9999, Run.MAX_WAVE]:
			var run := Run.create(mode, roster, 43, "continuation")
			run.merge({"wave": at, "cleared": at, "phase": "pick"}, true)
			for seat in roster.size():
				t.check(Run.auto_pick(run, seat) != "", "can pick at %d" % at)
			var peer := Run.clean(JSON.parse_string(JSON.stringify(run)))
			t.check(Run.next(run) and Run.next(peer) and run == peer, "identical continuation on both sides")
			t.check(Run.clean(run) == run and run.phase == "fight" and Run.wave(run).grandmaster, "valid next instructor encounter")
			if at == 9999:
				t.check(run.wave == 10000, "four digits are not a limit")
			else:
				t.check(run.seed != 43, "the next cycle has a fresh seed")
	t.finish(self)
