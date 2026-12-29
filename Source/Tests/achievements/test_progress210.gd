extends SceneTree
## Uses the actual economy, campaign and exclusive shop transaction paths on an isolated save.

const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Story := preload("res://Scripts/story/story_progress.gd")
const C := preload("res://Scripts/sim/sim_const.gd")

var t := Harness.new()
var save: Node
var economy: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "Temporary data required")
		t.finish(self)
		return
	save = root.get_node("Save")
	economy = root.get_node("Economy")
	var blank: Dictionary = save.profile.duplicate(true)
	t.check(Achievements.sync().saved, "Boot sync saves")
	t.check(Achievements.collection().size() == 33, "Seventeen original goals and sixteen new milestones")
	var first: Dictionary = save.profile.duplicate(true)
	t.check(Achievements.sync().unlocked.is_empty() and save.profile == first, "Rereading a clean profile causes no commit")
	_legacy(blank)
	_matches(blank)
	_campaign()
	Files.cleanup()
	t.finish(self)


func _legacy(blank: Dictionary) -> void:
	save.profile = blank.duplicate(true)
	save.profile.stats.chars = {"kyle": {"wins": 50}, "mason": {"wins": 49}, "gavin": {"wins": 50}, "isaiah": {"kos": 100}}
	save.profile.stats.online.wins = 500
	save.profile.story = {"stars": {"c3m15": 3}, "secret": true, "standard_secret": true}
	save.profile.boss = {"records": {"duel": {"attempts": 1, "wins": 1, "best_ticks": 12100},
		"coop": {"attempts": 2, "wins": 1, "best_ticks": 28800}},
		"badges": {"grandmaster_defeated": true, "strength_in_numbers": true}}
	var before: Dictionary = save.profile.duplicate(true)
	save.set("_read_only", true)
	t.check(not Achievements.sync().saved and save.profile == before, "Failed legacy import restores coins, timestamps and items")
	save.set("_read_only", false)
	var result := Achievements.sync()
	t.check(result.saved and result.coins == 40000 and save.profile.coins == before.coins + 40000, "Solo top-up excludes a co-op timeout")
	for id: String in ["holy_vanguard", "reality_fracture", "unstoppable_force", "centurion", "veteran", "solo"]:
		t.check(Achievements.is_unlocked(id), "Reliable prior evidence for " + id)
	for id: String in ["rosary_guardian", "last_second", "skybreaker", "perfect_discipline", "the_untouchable", "coop", "high_honor"]:
		t.check(not Achievements.is_unlocked(id), "No historical inference for " + id)
	save.load_profile()
	var snapshot: Dictionary = save.profile.duplicate(true)
	t.check(Achievements.sync().coins == 0 and save.profile == snapshot, "A reloaded profile cannot claim the difference again")
	save.profile.boss.records.coop.best_ticks = 2400
	t.check(Achievements.sync().coins == 21000 and Exclusive.owns("badge:brothers_in_arms"), "Documented co-op victory has a separate receipt")
	t.check(Achievements.sync().coins == 0 and not save.owns("mastergeorge"), "Neither achievement unlocks George")


func _bout(id: String) -> Dictionary:
	return {"mode": "online", "match_id": id, "reason": "stocks", "local_slot": 1, "winner": 1, "duration_ticks": 2400,
		"players": [{"kind": "remote", "char": "noel", "team": 0, "stocks": 0},
			{"kind": "human", "char": "mason", "team": 0, "kos": 2, "aerial_kos": 1, "weapon": "staff", "pickups": 1,
			"stocks": 3, "falls": 0, "damage_taken_raw": 0, "final_damage": 0}]}


func _matches(blank: Dictionary) -> void:
	save.profile = blank.duplicate(true)
	save.profile.stats.chars = {"mason": {"wins": 49}, "isaiah": {"kos": 98}, "kyle": {"wins": 50}, "gavin": {"wins": 50}}
	save.profile.stats.online.wins = 499
	Achievements.sync()
	save.profile.achievements.counters.skybreaker = 99
	var before: Dictionary = save.profile.duplicate(true)
	var bout := _bout("first")
	for reason: String in ["disconnect", "forfeit", "left", "no_contest"]:
		bout.reason = reason
		Achievements.stage_match(bout, {"paid": true, "won": true})
	bout.reason = "stocks"
	for mode: String in ["training", "local", "campaign", "boss"]:
		bout.mode = mode
		Achievements.stage_match(bout, {"paid": true, "won": true})
	bout.mode = "online"
	Achievements.stage_match(bout, {"paid": false, "won": true})
	t.check(save.profile == before, "Ineligible modes, forfeits, disconnections and unpaid matches cannot advance")
	save.set_meta(&"shop_busy", true)
	t.check(economy.award_match(bout).reason == "save" and save.profile == before, "A failed cosmetic grant rolls the whole match back")
	save.remove_meta(&"shop_busy")
	save.set("_read_only", true)
	t.check(economy.award_match(bout).reason == "save" and save.profile == before, "Write failure preserves the entire pre-match profile")
	save.set("_read_only", false)
	var gain: Dictionary = economy.award_match(bout)
	t.check(gain.paid and gain.get("unlocked", []).size() == 5, "One eligible match unlocks five achievements at their thresholds")
	for id: String in ["skybreaker", "veteran", "rosary_guardian", "perfect_discipline", "the_untouchable"]:
		t.check(Achievements.is_unlocked(id), "Won " + id)
	t.check(not Achievements.is_unlocked("last_second"), "No high-damage win inferred from totals")
	save.load_profile()
	var snapshot: Dictionary = save.profile.duplicate(true)
	t.check(economy.award_match(bout).replayed and save.profile == snapshot, "Economy rejects a replay after reload")
	t.check(Achievements.stage_match(bout, gain).unlocked.is_empty() and save.profile == snapshot, "Achievement receipt also rejects a replay")
	var loss := _bout("loss")
	loss.winner = 0
	loss.players[1].char = "isaiah"
	loss.players[1].final_damage = 250
	economy.award_match(loss)
	t.check(Achievements.is_unlocked("unstoppable_force") and not Achievements.is_unlocked("last_second"), "A loss credits KOs only")
	for kind: String in C.WEAPON_KINDS:
		var next := _bout("win_" + kind)
		next.players[1].weapon = kind
		next.players[1].final_damage = 199
		next.players[1].damage_taken_raw = 1990
		next.players[1].pickups = 0 if kind == "longbow" else 1
		economy.award_match(next)
	t.check(not Achievements.is_unlocked("master_of_arms") and not Achievements.is_unlocked("last_second"), "Equipping alone does not count and 199% is below threshold")
	var last := _bout("last")
	last.players[1].weapon = "longbow"
	last.players[1].final_damage = 200
	last.players[1].damage_taken_raw = 2000
	economy.award_match(last)
	t.check(Achievements.is_unlocked("master_of_arms") and Achievements.is_unlocked("last_second"), "Last weapon and 200% win grant both cosmetics")


func _campaign() -> void:
	var ratings := {}
	for chapter in range(1, 7):
		for number in range(1, 16):
			ratings["c%dm%02d" % [chapter, number]] = 3
	ratings.erase("c6m15")
	ratings["bonus"] = 3
	save.profile.story = {"stars": ratings, "secret": true, "standard_secret": true}
	Achievements.sync()
	t.check(not Achievements.is_unlocked("the_original_rival") and not Achievements.is_unlocked("the_completionist"), "Extra stars and secret endings cannot replace a missing mission")
	t.check(not Achievements.is_unlocked("solo") and not Achievements.is_unlocked("coop"), "Campaign secrets are independent of the trials")
	var advanced := {}
	for key: String in ratings:
		advanced[key] = true
	save.profile.story.advanced = advanced
	var mission := {"id": "c6m15"}
	var before: Dictionary = save.profile.duplicate(true)
	save.set("_read_only", true)
	t.check(not Story.complete(mission, 3, false, "hard") and save.profile == before, "Mission, stars, difficulty and cosmetics roll back together")
	save.set("_read_only", false)
	t.check(Story.complete(mission, 3) and Achievements.is_unlocked("the_original_rival") and Achievements.is_unlocked("the_completionist"), "All 45 rivalry missions and 90 three-star ratings")
	t.check(not Achievements.is_unlocked("high_honor"), "A normal victory has no difficulty credit")
	t.check(Story.complete(mission, 1, false, "expert") and Achievements.is_unlocked("high_honor"), "Advanced replay counts even with fewer stars")
	t.check(not Achievements.is_unlocked("legend_of_the_dojo"), "Final set needs an actual solo trial")
	save.profile.boss = {"records": {"duel": {"attempts": 2, "wins": 1, "best_ticks": 8400},
		"coop": {"attempts": 1, "wins": 1, "best_ticks": 9400}}, "badges": {"grandmaster_defeated": true, "strength_in_numbers": true}}
	Achievements.sync()
	save.load_profile()
	var complete := true
	var keys := {}
	for row: Dictionary in Achievements.collection():
		if row.id.begins_with("chapter_") or row.id.begins_with("wave_") or row.id == "perfect_campaign":
			t.check(not row.unlocked, "Original campaign cannot earn " + row.id)
			continue
		complete = complete and row.unlocked and row.progress == row.goal and row.date.length() == 10 and not row.items.is_empty()
		for item: String in row.items:
			complete = complete and Exclusive.owns(item) and not keys.has(item)
			keys[item] = true
	t.check(complete and keys.size() == 29 and Achievements.is_unlocked("legend_of_the_dojo"), "All seventeen achievements, distinct items and dates survive reload")
	t.check(not Exclusive.owns("badge:og") and not Exclusive.owns("outfit:blackout"), "Event and developer rewards are excluded")
