extends SceneTree
## Watch one kind of match in numbers: probe.gd <charA> <charB> <levelA> <levelB> <arena> <games> [first seed]
const Runner = preload("res://Tests/ai/arena_runner.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var runner := Runner.new()
	runner.content = root.get_node("/root/Content")
	var wins := [0, 0]
	var kinds: Array[Dictionary] = [{}, {}]
	var start := Time.get_ticks_msec()
	for g: int in int(a[5]):
		var first := int(a[6]) if a.size() > 6 else 1
		var r := runner.play([a[0], a[1]], [a[2], a[3]], a[4], first + g)
		if r["winner"] >= 0:
			wins[r["winner"]] += 1
		print("w%d %ds stocks%s falls%s sd%s dmg%s hits%s combo%s blk%d pickups%d ultimates%d think %.0f/%dus" % [r["winner"], r["ticks"] / 60, r["stocks"], r["falls"], r["sd"], r["damage"], r["hits"], r["combo"], r["blocked"], r["pickups"], r["ultimates"], r["think_us"], r["think_max"]])
		for i: int in 2:
			for id: String in r["moves"][i]:
				var kind := id.get_slice("_", 0).rstrip("123")
				kinds[i][kind] = int(kinds[i].get(kind, 0)) + int(r["moves"][i][id])
		if g == 0:
			print("  ", r["moves"][0], "\n  ", r["moves"][1])
		for n: String in r["sd_notes"]:
			print("  SD ", n)
	print("moves used: ", a[0], " ", kinds[0], "  ", a[1], " ", kinds[1])
	print("wins ", wins, " in ", Time.get_ticks_msec() - start, " ms")
	quit()
