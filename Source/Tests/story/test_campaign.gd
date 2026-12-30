extends SceneTree
## Story campaign: 180 intact missions, locks, first-clear rewards, replays, Continue Story and persistence.
##   python qa111.py story res://Tests/story/test_campaign.gd
## Uses the real Save autoload, moved to its own folder inside the throwaway test directory.
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const Setup = preload("res://Scripts/story/story_setup.gd")
const Session = preload("res://Scripts/story/story_session.gd")
const Achievements = preload("res://Scripts/meta/achievements.gd")
const PER_CHAPTER := 15
const TOTAL := 180
const TEXT_FIELDS := ["id", "title", "kind", "arena", "bonus", "bonus_rule", "objective"]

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
	check_variety(content)
	var missions := Story.missions()
	t.check(missions.size() == TOTAL, "campaign lists 180 missions (found %d)" % missions.size())
	if missions.size() == TOTAL:
		check_locks(missions)
		check_reward_and_replay(missions)
		check_failed_save(missions)
		check_choices()
		check_rivals()
		check_extras()
		check_campaign(missions)
	else:
		t.check(false, "progress checks require all twelve chapters")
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
	var chapters := Story.chapters()
	t.check(chapters.size() == 12, "twelve chapters, found by scanning the story folder")
	var missions := Story.missions()
	var used := {}
	for i: int in chapters.size():
		var label := "chapter %d" % (i + 1)
		for field: String in ["id", "title", "tagline", "summary"]:
			t.check(filled(chapters[i].get(field)), "%s has a %s" % [label, field])
		t.check(filled(chapters[i].get("badge", {}).get("name")) and not (content.call("arena", chapters[i]["arena"]) as Dictionary).is_empty(), label + " has a completion badge and artwork")
		var rows := missions.filter(func(m: Dictionary) -> bool: return int(m["chapter"]) == i + 1)
		t.check(rows.size() == PER_CHAPTER and int(chapters[i]["count"]) == PER_CHAPTER, "%s has 15 missions (found %d)" % [label, rows.size()])
		var problems: Array[String] = []
		for n: int in rows.size():
			var expected := "c%dm%02d" % [i + 1, n + 1]
			if rows[n]["id"] != expected:
				problems.append("%s: id is '%s'" % [expected, rows[n]["id"]])
			for problem: String in mission_problems(rows[n], content, used):
				problems.append(expected + ": " + problem)
		for problem: String in problems:
			print("  ", problem)
		t.check(problems.is_empty(), "%s missions are complete and use real fighters and arenas (%d problems)" % [label, problems.size()])
	var absent: Array[String] = []
	for id: String in content.call("character_ids"):
		if not used.has(id):
			absent.append(id)
	t.check((content.call("character_ids") as PackedStringArray).size() == 15 and absent.is_empty(), "the campaign involves all 15 fighters (absent: %s)" % ", ".join(absent))


func mission_problems(mission: Dictionary, content: Node, used: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for field: String in TEXT_FIELDS:
		if not filled(mission.get(field)):
			out.append("no " + field)
	for field: String in ["goal", "reward", "bonus_goal"]:
		if not positive_whole(mission.get(field)):
			out.append(field + " is not a positive whole number")
	# Cover the Cartesian product of the answers this particular mission
	# uses, including co-dependent ally/opponent variants. Never write a
	# temporary answer to the test profile.
	var cases: Array[Dictionary] = [{}]
	var raw := str(mission)
	var variants: Dictionary = mission.get("variants", {})
	for source: Dictionary in Story.missions():
		if not source.has("choice"):
			continue
		var key := str(source.choice.flag)
		if not variants.has(key) and not raw.contains("$" + key) and not raw.contains("{" + key + "}"):
			continue
		var expanded: Array[Dictionary] = []
		for opt: Dictionary in source.choice.options:
			for flags in cases:
				var answers := flags.duplicate()
				answers[key] = opt.value
				expanded.append(answers)
		cases = expanded
	for answers in cases:
		var version := Story.resolved(mission, answers)
		if not Setup.BONUSES.has(version["bonus_rule"]):
			out.append("unknown bonus rule " + str(version["bonus_rule"]))
		for i in 1 + (version.get("stages", []) as Array).size():
			out.append_array(part_problems(Setup.part(version, 0 if i == 0 else Setup.opening_rounds(version) + i - 1), i > 0, content, used))
		for field: String in Story.LINE_FIELDS:
			if field == "dialogue" and version[field].is_empty():
				out.append("no dialogue")
			for line: Dictionary in version[field]:
				if not filled(line.get("speaker")) or not filled(line.get("text")) or str(line).contains("$") or str(line["text"]).contains("{"):
					out.append("a line is incomplete or keeps a placeholder: " + str(line))
	for option: Dictionary in mission.get("choice", {}).get("options", []):
		if not filled(option.get("value")) or not filled(option.get("label")) or (option.get("reply", []) as Array).is_empty():
			out.append("a choice is incomplete")
	return out


## One part of a mission: it needs a kind, steps that fit it, real fighters and, after the first, an opening line.
func part_problems(part: Dictionary, later: bool, content: Node, used: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var kind := str(part.get("kind"))
	if not Setup.known(kind) or later and kind in Setup.SERIES:
		out.append("unknown kind " + kind)
	var steps := Setup.steps(part)
	if steps.is_empty() != Setup.MATCH_KINDS.has(kind):
		out.append("objective steps do not fit the kind")
	for step: Dictionary in steps:
		if not Session.DOES.has(step["do"]) or not filled(step["text"]) or not (step["say"] as Array).size() in [0, 2]:
			out.append("unknown step " + str(step))
	if not filled(part.get("objective")) or later and ((part.get("say", []) as Array).size() != 2 or str(part["say"]).contains("$") or str(part["say"]).contains("{")):
		out.append("a part has no objective or opening line")
	var cast: Array = part["opponents"].duplicate()
	if cast.is_empty():
		out.append("no opponents")
	if Setup.ALLY_KINDS.has(kind):
		cast.append(part["ally"])
	if kind == "squad":
		cast.append(part["ally2"])
	if part.has("restriction") and not Setup.RESTRICTIONS.has(part.restriction):
		out.append("unknown restriction " + str(part.restriction))
	if part.has("arena") and content.arena(part.arena).is_empty():
		out.append("unknown round arena " + str(part.arena))
	if part.has("hero"):
		cast.append(part["hero"])
	for id: Variant in cast:
		used[str(id)] = true
		if Setup.REEDBANK.has(id):
			var rival := Setup.fighter(content, str(id))
			if content.custom_loadout(rival.custom).is_empty():
				out.append("invalid rival " + str(id))
		elif (content.call("character", str(id)) as Dictionary).is_empty():
			out.append("unknown fighter " + str(id))
		if cast.count(id) > 1:
			out.append("%s is on both sides" % id)
	return out


func check_variety(_content: Node) -> void:
	var kinds := {}
	var objectives := {}
	var bosses := 0
	var parts := 0
	var phased := 0
	for mission: Dictionary in Story.missions():
		var played := Story.resolved(mission)
		for later: Dictionary in played.get("stages", []):
			kinds[later.kind] = int(kinds.get(later.kind, 0)) + 1
		parts += (played.get("stages", []) as Array).size()
		phased += int(str(played).contains("\"phases\""))
		kinds[mission["kind"]] = int(kinds.get(mission["kind"], 0)) + 1
		objectives[mission["objective"]] = true
		bosses += int(mission.get("boss") == true)
	t.check(kinds.size() >= 18, "at least 18 kinds of mission (found %d)" % kinds.size())
	var duels := Story.missions().filter(func(m: Dictionary) -> bool: return m.kind == "duel")
	t.check(duels.size() <= 24, "ordinary duels are the exception (%d of 180)" % duels.size())
	for kind: String in ["bell", "guard", "exchange", "rotation", "limited_jump", "landing", "demo", "riposte", "team_survival", "tournament", "no_ultimate", "mirror", "squad", "championship"]:
		t.check(kinds.has(kind), "new mission type " + kind)
	t.check(objectives.size() == TOTAL, "every mission has its own objective")
	t.check(bosses >= 4, "trials and bosses are marked (%d)" % bosses)
	t.check(parts >= 25, "missions continue into later parts (%d)" % parts)
	t.check(phased >= 9, "fights with phases (%d)" % phased)


func check_choices() -> void:
	fresh()
	var team := Story.mission("c2m03")
	t.check(Story.flag("partner") == "kyle" and not Story.answered("partner") and Story.resolved(team)["opponents"] == ["kyle"], "an unanswered choice uses its first option")
	t.check(Story.set_flag("partner", "jonathan") and Story.answered("partner"), "a choice is saved")
	save.load_profile()
	t.check(Story.flag("partner") == "jonathan" and Story.resolved(team)["opponents"] == ["jonathan"], "the chosen partner practices with you after a reload")
	var spoken := str(Story.resolved(team)["dialogue"])
	t.check(spoken.contains("Jonathan") and not spoken.contains("$partner"), "the chosen partner speaks")
	t.check(str(Story.resolved(Story.mission("c2m07"))["objective"]).contains("Jonathan"), "objectives name the chosen partner")
	var reach := Story.mission("c2m10")
	t.check(Story.set_flag("side", "reach") and Story.resolved(reach)["opponents"] == ["jonathan"], "asking about reach means practicing with Jonathan")
	t.check(Story.set_flag("side", "fans") and Story.resolved(reach)["opponents"] == ["annemarie"], "asking about balance means practicing with Anne Marie")
	var lessons := {"noel": ["punch", "kick"], "kyle": ["punch", "duck", "punch"], "gavin": ["duck", "kick"]}
	for style: String in lessons:
		var lesson := Story.resolved(Story.mission("c1m08")) if Story.set_flag("style", style) else {}
		t.check(lesson.get("steps", []).map(func(s: Dictionary) -> String: return s["do"]) == lessons[style] and lesson.get("opponents") == ["kyle"], "Kyle teaches the lesson you asked for (%s)" % style)
	var reviews := {}
	for coach: String in ["mason", "owen", "logan"]:
		var review: Dictionary = Story.resolved(Story.mission("c3m12"))["stages"][0] if Story.set_flag("coach", coach) else {}
		t.check(review.get("opponents") == [coach] and str(review.get("objective")).contains(coach.capitalize()), "%s gives the last review before the test" % coach.capitalize())
		reviews[str(review.get("steps"))] = true
	t.check(reviews.size() == 3, "each coach reviews something different")
	t.check(not Story.set_flag("partner", "mastergeorge") and not Story.set_flag("unknown", "kyle") and Story.flag("partner") == "jonathan", "an impossible answer is refused")


func check_rivals() -> void:
	fresh()
	for rival: String in Story.RIVALS:
		t.check(Story.set_flag("rival", rival), "trained with " + rival)
		var final := Story.resolved(Story.mission("c4m15"))
		var others := Story.RIVALS.duplicate()
		others.erase(rival)
		t.check(final.ally == rival and final.opponents.size() == 2 and final.opponents.has(others[0]) and final.opponents.has(others[1])
			and final.stages[0].ally == rival and final.stages[0].opponents == final.opponents, "the chosen rival stays through both rounds")
		for invited: String in Story.RIVALS:
			Story.set_flag("invite", invited)
			var offered := Story.honor_partners()
			t.check(offered.size() == 2 and offered[0] != offered[1] and offered.has(rival) and offered.has(invited), "honor partners follow both earlier choices")
			for answer: String in Story.RIVALS:
				var accepted := Story.set_flag("honor", answer)
				t.check(accepted == offered.has(answer), "only eligible partners can accept")
				if accepted:
					var exhibition := Story.resolved(Story.mission("c5m15"))
					t.check(exhibition.ally == answer and exhibition.stages[0].ally == answer and not exhibition.aside.is_empty(), "the exhibition partner joins both rounds and a side talk")
	for instructor: String in ["mason", "owen", "kyle"]:
		t.check(Story.set_flag("relay", instructor), "relay partner " + instructor)
		save.load_profile()
		t.check(Story.resolved(Story.mission("c6m15")).stages.any(func(s: Dictionary) -> bool: return s.ally == instructor), "chosen instructor joins the exam after reload")


func check_extras() -> void:
	fresh()
	var extras := Story.extras()
	t.check(extras.size() >= 5, "the dojo offers extra challenges (%d)" % extras.size())
	var late: Dictionary = extras[-1]
	var before: Dictionary = save.profile.duplicate(true)
	t.check(not Story.unlocked(late["id"]) and not Story.complete(late, 3) and save.profile == before, "a dojo challenge stays locked until enough missions are cleared")
	for mission: Dictionary in Story.missions():
		Story.complete(mission, 1)
	var held := coins()
	t.check(Story.complete(late, 2) and coins() == held + int(late["reward"]) and Story.stars(late["id"]) == 2, "a dojo challenge pays once")
	t.check(Story.complete(late, 3) and coins() == held + int(late["reward"]), "a repeated dojo challenge pays nothing")
	t.check(Story.next_id() == "" and Story.missions().size() == TOTAL and Story.cleared() == TOTAL, "dojo challenges do not count toward the campaign")
	t.check(not Story.beat_the_master() and Story.complete(Story.mission("c3m15"), 1, true) and Story.beat_the_master(), "beating the master is remembered on a replay")
	t.check(not Story.beat_the_master("c6m15") and Story.complete(Story.mission("c6m15"), 1, true) and Story.beat_the_master("c6m15"), "the new secret is earned independently")
	save.load_profile()
	t.check(Story.beat_the_master() and Story.beat_the_master("c6m15") and coins() == held + int(late["reward"]), "both secret victories survive a reload and pay no coins twice")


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
		if i == 90:
			Story.set_flag("rival", "jovanni")
			Story.complete(Story.mission("c6m15"), 1, true, "hard")
			save.load_profile()
			t.check(Story.next_id() == "c7m01" and Story.flag("partner") == "jonathan" and Story.flag("rival") == "jovanni"
				and Story.beat_the_master("c6m15") and Story.advanced("c6m15") and not Story.beat_the_master("c12m15")
				and Story.stars("c6m15") == 3 and coins() == expected, "2.1 clear keeps stars, flags, secret and difficulty at chapter 7")
		if i == 45:
			Story.set_flag("partner", "jonathan")
			Story.complete(Story.mission("c3m15"), 1, true)
			save.load_profile()
			t.check(Story.next_id() == "c4m01" and Story.flag("partner") == "jonathan" and Story.beat_the_master()
				and not Story.beat_the_master("c6m15") and Story.stars("c3m15") == 3 and coins() == expected, "a completed 2.0 story resumes after the spring invitation")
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
	for number in range(7, 13):
		t.check(Achievements.is_unlocked("chapter_%d" % number), "chapter %d rewards persist" % number)
	t.check(not Achievements.is_unlocked("perfect_campaign"), "an ordinary clear does not give the prestige uniform")
	t.check(Achievements.is_unlocked("the_original_rival") and not Achievements.is_unlocked("high_honor"), "rivalry unlock does not infer Advanced from 2.0 stars")
	for mission: Dictionary in missions:
		Story.complete(mission, 3, false, "hard")
	save.load_profile()
	t.check(Achievements.is_unlocked("the_completionist") and Achievements.is_unlocked("high_honor"), "all three-star and Advanced receipts unlock both achievements")
	t.check(Achievements.is_unlocked("perfect_campaign"), "all 180 three-star clears earn Campaign Prestige")
	t.check(Story.complete(missions[0], 1, false, "easy") and Story.advanced("c1m01"), "an easier replay preserves the best difficulty")
	t.check(coins() == expected, "replaying the whole campaign pays nothing")
	var copy := Story.missions()
	copy[0]["reward"] = 999999
	t.check(int(Story.missions()[0]["reward"]) == int(missions[0]["reward"]), "callers cannot change the mission list")
	fresh()
	var start := coins()
	t.check(Story.complete(copy[0], 1) and coins() == start + int(missions[0]["reward"]), "an edited reward is not paid")
