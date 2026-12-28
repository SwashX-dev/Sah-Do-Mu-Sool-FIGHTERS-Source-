extends SceneTree
## Does a higher level beat the one below it? Play both sides of each matchup.
## This costs characters * arenas games per level pair.
## Args: nothing for all pairs, or <lower> <higher> to run one pair (so pairs can run side by side), then [first seed].
const Runner = preload("res://Tests/ai/arena_runner.gd")
const ORDER: Array[String] = ["easy", "normal", "hard", "expert", "nightmare"]
## The higher level has to win at least this share of the decided games.
const NEEDED := 0.62
## Falls that nobody caused, as a share of all falls, for each level.
const SD_LIMIT := {"easy": 0.15, "normal": 0.12, "hard": 0.08, "expert": 0.08, "nightmare": 0.08}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var pairs: Array[Array] = []
	var first_seed := 1
	if args.size() >= 2:
		pairs.append([args[0], args[1]])
		if args.size() > 2:
			first_seed = int(args[2])
	else:
		for i: int in ORDER.size() - 1:
			pairs.append([ORDER[i], ORDER[i + 1]])
	var failed := 0
	for pair: Array in pairs:
		failed += _ladder(pair[0], pair[1], first_seed)
	quit(1 if failed > 0 else 0)


func _ladder(low: String, high: String, first_seed: int) -> int:
	var runner := Runner.new()
	runner.content = root.get_node("/root/Content")
	var wins := 0
	var losses := 0
	var draws := 0
	var unfinished := 0
	var falls := {low: 0, high: 0}
	var sds := {low: 0, high: 0}
	var by_char := {}
	var notes: Array = []
	var ticks := 0
	var think := 0.0
	var blocked := 0
	var games := 0
	var game_seed := first_seed * 1000
	var schedule := runner.schedule(first_seed)
	var calls: Array[Array] = []
	for game: Array in schedule:
		game_seed += 1
		calls.append([[game[1], game[0]] if game[3] else [game[0], game[1]], [low, high] if game[3] else [high, low], game[2], game_seed, 2, 120])
	var results := runner.play_all(calls)
	for g: int in schedule.size():
		var a: String = schedule[g][0]
		var swap: bool = schedule[g][3]
		var r := results[g]
		var high_slot := 1 if swap else 0
		games += 1
		if r["winner"] == high_slot:
			wins += 1
			by_char[a] = int(by_char.get(a, 0)) + 1
		elif r["winner"] >= 0:
			losses += 1
		else:
			draws += 1
		unfinished += 0 if r["done"] else 1
		falls[high] += r["falls"][high_slot]
		falls[low] += r["falls"][1 - high_slot]
		sds[high] += r["sd"][high_slot]
		sds[low] += r["sd"][1 - high_slot]
		notes.append_array(r["sd_notes"])
		ticks += r["ticks"]
		think += r["think_us"]
		blocked += r["blocked"]
	var share := float(wins) / maxf(1.0, wins + losses)
	print("%s beats %s: %d-%d (%d draws), %.1f%%. Wins by character %s. Average game %d s, %.1f blocks. Unforced falls: %s %d/%d, %s %d/%d. think %.0f us" % [
		high, low, wins, losses, draws, share * 100.0, by_char, ticks / games / 60, float(blocked) / games, high, sds[high], falls[high], low, sds[low], falls[low], think / games])
	if args_verbose():
		print("  ", notes)
	var bad := 0
	bad += _check(unfinished == 0, "every %s-%s game finishes" % [high, low])
	bad += _check(share >= NEEDED, "%s wins at least %.0f%% against %s" % [high, NEEDED * 100.0, low])
	for level: String in [high, low]:
		bad += _check(float(sds[level]) <= maxf(2.0, SD_LIMIT[level] * falls[level]), "%s rarely falls on its own" % level)
	return bad


func args_verbose() -> bool:
	return OS.get_cmdline_user_args().has("verbose")


func _check(ok: bool, what: String) -> int:
	print("PASS " if ok else "FAIL ", what)
	return 0 if ok else 1
