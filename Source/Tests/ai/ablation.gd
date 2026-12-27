extends SceneTree
## What is one level value worth? Plays a level against itself with some values replaced on one side.
## ablation.gd <level> <first seed> <key=value,key=value> ...
const Runner = preload("res://Tests/ai/arena_runner.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	for spec: String in args.slice(2):
		var change := {}
		for part: String in spec.split(","):
			change[part.get_slice("=", 0)] = int(part.get_slice("=", 1))
		var runner := Runner.new()
		runner.content = root.get_node("/root/Content")
		var won := 0
		var games := 0
		var game_seed := int(args[1]) * 1000
		for game: Array in runner.schedule(int(args[1])):
			game_seed += 1
			var side := 1 if game[3] else 0
			runner.overrides = {side: change}
			var chars := [game[0], game[1]] if side == 0 else [game[1], game[0]]
			var r := runner.play(chars, [args[0], args[0]], game[2], game_seed, 2, 120)
			games += 1
			won += 1 if r["winner"] == side else 0
		print("%-40s %d/%d" % [spec, won, games])
	quit()
