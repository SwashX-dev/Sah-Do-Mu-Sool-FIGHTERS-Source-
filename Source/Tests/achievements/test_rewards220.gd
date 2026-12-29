extends SceneTree
## Exercise the same staging path used by Story and Endless with throwaway records.
const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Story := preload("res://Scripts/story/story_progress.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Look := preload("res://Scripts/story/custom_look.gd")
const Effects := preload("res://UI/Screens/profile_effects.gd")
const Wardrobe := preload("res://Scripts/match/custom_wardrobe.gd")
const Gear := preload("res://Scripts/match/legacy_gear.gd")
const Records := preload("res://Scripts/endless/endless_records.gd")
const Run := preload("res://Scripts/endless/endless_run.gd")
const WAVES := {
	10: "title:endurance", 25: "outfit:bronze_survivor", 50: "outfit:silver_survivor",
	75: "outfit:golden_survivor", 100: "outfit:endless_master", 150: "skin:crimson_survivor",
	200: "frame:infinite_dojo", 250: "title:unbroken", 300: "outfit:eternal_tide",
}
var t := Harness.new()
var save: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	save = root.get_node("Save")
	var draft := {"base": Look.RIG, "look": Look.original(), "name": "Ari", "moveset": "kaden",
		"ultimate": "kyle", "stats": Custom.preset("Balanced Fighter"), "gear": {"outfit": "prestige"}}
	t.check(not Custom.save_slot(0, draft), "Locked prestige cannot be saved on Custom Base")
	_story()
	_waves()
	_equipment(draft)
	Files.cleanup()
	t.finish(self)


func _goal(id: String) -> Dictionary:
	for row: Dictionary in Achievements.collection():
		if row.id == id:
			return row
	return {}


func _story() -> void:
	var ratings := {"bonus": 3, "c7m16": 3, "c13m01": 3}
	save.profile.story = {"stars": ratings, "legacy_secret": true}
	for chapter in range(1, 13):
		for i in range(1, 16):
			ratings["c%dm%02d" % [chapter, i]] = 3
		if chapter <= 6:
			continue
		var id := "chapter_%d" % chapter
		var last := "c%dm15" % chapter
		ratings[last] = 4
		var row := _goal(id)
		t.check(row.progress == 14 and not row.unlocked, "Reject out-of-range stars and unrelated missions for " + id)
		ratings.erase(last)
		var before: Dictionary = save.profile.duplicate(true)
		save.set_meta(&"shop_busy", true)
		t.check(not Story.complete({"id": last}, 1) and save.profile == before, "Failed grant rolls back the clear of " + id)
		save.remove_meta(&"shop_busy")
		t.check(Story.complete({"id": last}, 1) and Achievements.is_unlocked(id), "Earn " + id + " with one star")
		var paid: Dictionary = save.profile.duplicate(true)
		t.check(Story.complete({"id": last}, 1) and save.profile == paid, "Replay preserves coins and equipment for " + id)
		ratings = save.profile.story.stars
		if chapter == 12:
			t.check(_goal("perfect_campaign").progress == 179 and not Exclusive.owns("outfit:prestige"),
				"Every chapter cleared but one rating short of prestige")
		t.check(Story.complete({"id": last}, 3) and save.profile.coins == paid.coins, "Improving stars pays no extra coins")
		ratings = save.profile.story.stars
	save.load_profile()
	t.check(Exclusive.owns("outfit:prestige") and Exclusive.owns("outfit:completionist"),
		"Both generations of three-star awards survive reload")
	t.check(not Achievements.is_unlocked("solo") and not Achievements.is_unlocked("coop"),
		"Chapter clears and secret flags cannot grant Trials gear")


func _waves() -> void:
	var coins: int = save.profile.coins
	var records := {"solo": {"wave": "300"}, "coop": {"wave": 9.9}, "saved": {"wave": 500}}
	save.profile.endless = records
	t.check(_goal("wave_10").progress == 0, "Reject invalid records and suspended progress")
	records.solo.wave = 0
	records.coop.wave = 0
	var mode := "solo"
	for wave: int in WAVES:
		var id := "wave_%d" % wave
		records[mode].wave = wave - 1
		t.check(Achievements.stage_sync().unlocked.is_empty() and _goal(id).progress == wave - 1,
			"Require a clear of wave %d" % wave)
		# Start one step before each milestone and feed a controlled terminal report
		# through the real upgrade transition, record transaction and resume path.
		var heroes := [{"char": "noel"}]
		if mode == "coop":
			heroes.append({"char": "kaden"})
		var run := Run.create("online" if mode == "coop" else "solo", heroes, 473, "reward_%d" % wave)
		run.wave = wave
		run.cleared = wave - 1
		var seat := heroes.size() - 1
		var result := {"run": run.id, "wave": wave, "attempt": 0, "cleared": true, "stalled": false,
			"ticks": 1200, "bosses": 1, "foes": 1, "heroes": []}
		for hero: Dictionary in run.heroes:
			result.heroes.append(hero.duplicate(true))
		t.check(Run.advance(run, result) and run.phase == "pick", "Clear wave %d" % wave)
		if wave == 10:
			var before: Dictionary = save.profile.duplicate(true)
			save.set("_read_only", true)
			t.check(not Records.commit(run, seat, result).saved and save.profile == before, "Failed save rolls back the milestone")
			save.set("_read_only", false)
		var grant := Records.commit(run, seat, result)
		t.check(grant.saved and grant.unlocked == [id] and Exclusive.owns(WAVES[wave]) and Records.best_wave() == wave,
			"%s earns wave %d reward and record together" % [mode, wave])
		coins += grant.coins
		var acquired: Dictionary = save.profile.item_acquired.duplicate()
		save.load_profile()
		var resumed := Records.suspended() if mode == "solo" else run
		var replay := Records.commit(resumed, seat, result)
		t.check(replay.saved and replay.replayed and replay.unlocked.is_empty() and grant.coins > 0 and replay.coins == 0
			and save.profile.coins == coins and save.profile.item_acquired == acquired, "No duplicate payout on resume at %d" % wave)
		records = save.profile.endless
		mode = "coop" if mode == "solo" else "solo"
	save.load_profile()
	t.check(save.profile.coins == coins and Achievements.sync().unlocked.is_empty(),
		"Milestones add no separate currency or duplicate rewards after reload")


func _equipment(draft: Dictionary) -> void:
	var shop := Shop.new()
	var content := root.get_node("Content")
	var count := 0
	var jackets := {}
	for row: Dictionary in Achievements.collection():
		if not (row.id.begins_with("chapter_") or row.id.begins_with("wave_") or row.id == "perfect_campaign"):
			continue
		for key: String in row.items:
			var slot := key.get_slice(":", 0)
			var id := key.get_slice(":", 1)
			draft.gear[slot] = id
			var valid: bool = row.unlocked and row.date.length() == 10 and Exclusive.owns(key)
			valid = valid and shop.equip("noel", slot, id).ok and save.gear_for("noel").get(slot) == id
			valid = valid and Custom.save_slot(0, draft) and content.custom_loadout(Custom.active()).gear.get(slot) == id
			valid = valid and Custom.validated(Custom.from_wire(Custom.to_wire(Custom.active()))).gear.get(slot) == id
			if slot == "outfit":
				var art := Wardrobe.new(draft.look, draft.gear)
				var fabric: Array = Gear.FABRICS[id]
				valid = valid and art.motif == fabric[4] and art.shade.p == "#" + fabric[1]
				valid = valid and art.shade.n == "#" + fabric[2] and art.shade.t == "#" + fabric[3]
				var svg := Wardrobe.svg(216, 312, Wardrobe.group(art.jacket(), "translate(108 254)"))
				var pixels := Wardrobe.image_of(svg)
				valid = valid and pixels != null and Rect2i(1, 1, 214, 310).encloses(pixels.get_used_rect())
				if pixels != null:
					jackets[hash(pixels.get_data())] = true
			elif slot == "title":
				valid = valid and Effects.TITLES.get(id) == shop.item(slot, id).name
			elif slot == "banner":
				valid = valid and Effects.BANNERS.has(id)
			elif slot == "frame":
				valid = valid and Effects.FRAMES.has(id)
			t.check(valid, "Earned and equippable on roster and Custom Base " + key)
			count += 1
	save.load_profile()
	t.check(jackets.size() == 12, "All twelve reward uniforms create distinct Custom Base jackets")
	t.check(count == 24 and Custom.active().gear == draft.gear and save.gear_for("noel") == draft.gear,
		"All 24 cosmetics supported and the final combined loadouts survive restart")
