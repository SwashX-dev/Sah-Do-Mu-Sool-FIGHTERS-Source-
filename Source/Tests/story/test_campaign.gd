extends SceneTree
## Story campaign: 45 intact missions, locks, first-clear rewards, replays, Continue Story and persistence.
##   python qa111.py story res://Tests/story/test_campaign.gd
## Uses the real Save autoload, moved to its own folder inside the throwaway test directory.
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const PER_CHAPTER := 15
const TOTAL := 45
const TEXT_FIELDS := ["id", "title", "kind", "arena", "bonus", "objective"]

var t := Harness.new()
var save: Node
var dir := ""
var coin_events: Array = []


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires throwaway test data")
		t.finish(self)
		return
	save = root.get_node_or_null("Save")
	var content := root.get_node_or_null("Content")
	var economy := root.get_node_or_null("Economy")
	if save == null or content == null or economy == null:
		t.check(false, "requires the Save, Content and Economy autoloads")
		t.finish(self)
		return
	dir = Files.base() + "campaign/"
	economy.connect("coins_changed", func(balance: int, delta: int) -> void: coin_events.append([balance, delta]))
	check_chapters(content)
	var missions := Story.missions()
	t.check(missions.size() == TOTAL, "campaign lists 45 missions (found %d)" % missions.size())
	if missions.size() >= 3:
		check_locks(missions)
		check_reward_and_replay(missions)
		check_failed_save(missions)
		check_campaign(missions)
	else:
		t.check(false, "progress checks need at least three missions")
	Files.remove_dir(dir)
	Files.cleanup()
	t.finish(self)


## An empty profile on disk, loaded by the real Save.
func fresh() -> void:
	Files.remove_dir(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	save.dir = dir
	save.load_profile()
	coin_events.clear()


func coins() -> int:
	return int(save.profile["coins"])


## What a new process would read back from disk.
func on_disk() -> Dictionary:
	var other: Node = SaveScript.new()
	other.dir = dir
	other.load_profile()
	var out: Dictionary = other.profile.duplicate(true)
	other.free()
	return out


func disk_stars(id: String) -> int:
	var story: Variant = on_disk().get("story")
	var ratings: Variant = (story as Dictionary).get("stars") if story is Dictionary else null
	return int((ratings as Dictionary).get(id, 0)) if ratings is Dictionary else 0


func filled(value: Variant) -> bool:
	return value is String and (value as String).strip_edges() != ""


func positive_whole(value: Variant) -> bool:
	return (value is int or value is float) and float(value) > 0.0 and float(value) == floorf(float(value))


func check_chapters(content: Node) -> void:
	t.check(Story.CHAPTERS.size() == 3, "three chapters")
	var seen := {}
	for i: int in Story.CHAPTERS.size():
		var path: String = Story.CHAPTERS[i]
		var label := "chapter %d" % (i + 1)
		var chapter: Variant = Files.parse(Files.read_text(path))
		if not chapter is Dictionary or not (chapter as Dictionary).get("missions") is Array:
			t.check(false, label + " exists and is valid JSON with a missions list")
			continue
		var rows: Array = chapter["missions"]
		t.check(filled(chapter.get("title")), label + " has a title")
		t.check(rows.size() == PER_CHAPTER, "%s has 15 missions (found %d)" % [label, rows.size()])
		var problems: Array[String] = []
		for n: int in rows.size():
			var expected := "c%dm%02d" % [i + 1, n + 1]
			if not rows[n] is Dictionary:
				problems.append(expected + ": not an object")
				continue
			var id := str(rows[n].get("id", ""))
			if id != expected:
				problems.append("%s: id is '%s'" % [expected, id])
			if seen.has(id):
				problems.append(expected + ": repeated id")
			seen[id] = true
			for problem: String in mission_problems(rows[n], content):
				problems.append(expected + ": " + problem)
		for problem: String in problems:
			print("  ", problem)
		t.check(problems.is_empty(), "%s missions are complete and resolve to available sparring bodies and arenas (%d problems)" % [label, problems.size()])


func mission_problems(mission: Dictionary, content: Node) -> Array[String]:
	var out: Array[String] = []
	for field: String in TEXT_FIELDS:
		if not filled(mission.get(field)):
			out.append("no " + field)
	for field: String in ["goal", "reward"]:
		if not positive_whole(mission.get(field)):
			out.append(field + " is not a positive whole number")
	if (content.call("arena", str(mission.get("arena", ""))) as Dictionary).is_empty():
		out.append("unknown arena " + str(mission.get("arena")))
	var opponents: Variant = mission.get("opponents")
	if not opponents is Array or (opponents as Array).is_empty():
		out.append("no opponents")
	else:
		for id: Variant in opponents:
			var body: String = load("res://Scripts/story/story_build.gd").resolve(str(id))
			if (content.call("character", body) as Dictionary).is_empty():
				out.append("unknown opponent " + str(id))
	var lines: Variant = mission.get("dialogue")
	if not lines is Array or (lines as Array).is_empty():
		out.append("no dialogue")
	else:
		for line: Variant in lines:
			if not line is Dictionary or not filled(line.get("speaker")) or not filled(line.get("text")):
				out.append("a dialogue line has no speaker or text")
	return out


func check_locks(missions: Array) -> void:
	fresh()
	var open: Array[String] = []
	for mission: Dictionary in missions:
		if Story.unlocked(mission["id"]):
			open.append(mission["id"])
	t.check(open == [missions[0]["id"]], "a new profile opens only the first mission")
	t.check(Story.next_id() == missions[0]["id"], "Continue Story starts at the first mission")
	var before: Dictionary = save.profile.duplicate(true)
	t.check(not Story.complete(missions[1], 3), "a locked mission cannot be completed")
	t.check(not Story.complete(missions[-1], 3), "the finale cannot be completed early")
	t.check(not Story.complete({"id": "missing", "reward": 5000}, 3) and not Story.complete({}, 3) and not Story.unlocked("missing"), "an unknown mission is refused")
	t.check(not Story.complete(missions[0], 0) and not Story.complete(missions[0], -1), "a loss is not recorded")
	t.check(save.profile == before and coin_events.is_empty(), "refused results change no progress or coins")


func check_reward_and_replay(missions: Array) -> void:
	fresh()
	var first: Dictionary = missions[0]
	var id: String = first["id"]
	var reward := int(first["reward"])
	var start := coins()
	t.check(Story.complete(first, 1) and Story.stars(id) == 1, "first victory is recorded with its stars")
	t.check(coins() == start + reward, "first victory pays the mission reward")
	t.check(coin_events == [[start + reward, reward]], "the reward is announced once with its balance")
	t.check(disk_stars(id) == 1 and int(on_disk()["coins"]) == start + reward, "stars and reward reach the disk together")
	t.check(Story.unlocked(missions[1]["id"]) and not Story.unlocked(missions[2]["id"]), "a victory opens only the next mission")
	t.check(Story.next_id() == missions[1]["id"], "Continue Story moves to the next mission")
	t.check(Story.complete(first, 1) and Story.stars(id) == 1 and coins() == start + reward, "an equal replay pays nothing")
	t.check(Story.complete(first, 3) and Story.stars(id) == 3 and coins() == start + reward, "a better replay raises stars without paying again")
	t.check(Story.complete(first, 2) and Story.stars(id) == 3, "a worse replay keeps the best stars")
	t.check(coin_events.size() == 1, "replays announce no coins")
	save.load_profile()
	t.check(Story.stars(id) == 3 and coins() == start + reward and Story.next_id() == missions[1]["id"], "progress survives a reload")
	t.check(Story.complete(first, 3) and coins() == start + reward, "a replay after a reload pays nothing")
	t.check(Story.complete(missions[1], 99) and Story.stars(missions[1]["id"]) == Story.MAX_STARS, "stars never exceed three")


## A read-only Save refuses to commit, as it does for a profile from a newer version.
func check_failed_save(missions: Array) -> void:
	fresh()
	var before: Dictionary = save.profile.duplicate(true)
	save.set("_read_only", true)
	t.check(not Story.complete(missions[0], 3), "a failed save reports failure")
	t.check(save.profile == before and Story.stars(missions[0]["id"]) == 0 and coin_events.is_empty(), "a failed save rolls back stars and coins")
	save.set("_read_only", false)
	t.check(Story.complete(missions[0], 3) and coins() == int(before["coins"]) + int(missions[0]["reward"]), "the reward is still available after a failed save")


func check_campaign(missions: Array) -> void:
	fresh()
	var expected := coins()
	var problems: Array[String] = []
	for i: int in missions.size():
		var mission: Dictionary = missions[i]
		var id: String = mission["id"]
		if Story.next_id() != id or not Story.unlocked(id):
			problems.append(id + ": was not the next open mission")
		if i + 1 < missions.size() and Story.unlocked(missions[i + 1]["id"]):
			problems.append(str(missions[i + 1]["id"]) + ": opened early")
		if not Story.complete(mission, 1 + i % 3):
			problems.append(id + ": was not saved")
		expected += int(mission["reward"])
		if coins() != expected:
			problems.append("%s: balance %d, expected %d" % [id, coins(), expected])
	for problem: String in problems:
		print("  ", problem)
	t.check(problems.is_empty(), "all %d listed missions clear in order, across chapters, each paying once" % missions.size())
	t.check(Story.next_id() == "", "a finished campaign has no next mission")
	save.load_profile()
	var kept := coins() == expected and Story.next_id() == ""
	for i: int in missions.size():
		kept = kept and Story.stars(missions[i]["id"]) == 1 + i % 3
	t.check(kept, "the finished campaign survives a reload")
	for mission: Dictionary in missions:
		Story.complete(mission, 3)
	t.check(coins() == expected, "replaying the whole campaign pays nothing")
	var copy := Story.missions()
	copy[0]["reward"] = 999999
	t.check(int(Story.missions()[0]["reward"]) == int(missions[0]["reward"]), "callers cannot change the mission list")
