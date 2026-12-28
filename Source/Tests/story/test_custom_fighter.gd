extends SceneTree
## Untrusted payloads, symmetric roster choices, actual rendering hooks and five
## independently persisted builds. Run only with the temporary QA profile.
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Harness = preload("res://Tests/meta/harness.gd")
var t := Harness.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	var content := root.get_node("Content")
	var save := root.get_node("Save")
	var draft := {"base":"gavin", "name":"Mira", "moveset":"kaden", "ultimate":"owen",
		"stats":Custom.preset("Aerial Specialist"), "gear":{"weapon":"spear", "victory":"bow"},
		"height_cm":182, "look":{"build":"broad", "hair":"swept", "hair_color":"wine",
			"skin_tone":"sand", "belt":"purple", "secondary":"jade", "eyes":"bright"}}
	for title: String in Custom.PRESETS:
		t.check(Custom.valid_stats(Custom.preset(title)), title + " spends 44 stars")
	for key: String in ["base", "moveset", "ultimate", "name", "stats", "gear", "look", "height_cm"]:
		var bad := draft.duplicate(true)
		bad[key] = [42]
		t.check(Custom.validated(bad).is_empty(), "reject wrong " + key + " type")
	var attacks := [null, "a", [], {}, true, 2.2, -1, 0, 7, INF, -INF, NAN, 9.9e30]
	var rejects := true
	for value: Variant in attacks:
		var bad := draft.duplicate(true)
		bad.stats.speed = value
		rejects = rejects and Custom.validated(bad).is_empty() and Custom.validated(value).is_empty()
		bad = draft.duplicate(true)
		bad.height_cm = value
		rejects = rejects and Custom.validated(bad).is_empty()
		bad = draft.duplicate(true)
		bad.look.hair = value
		rejects = rejects and Custom.validated(bad).is_empty()
	t.check(rejects, "reject non-finite, wrong type and out-of-range values")
	var payload := draft.duplicate(true)
	payload.gear = {"weapon":"../path", "style":7, "outfit":"quarter_zip", "power":999, "token":"swat"}
	payload.width_pct = 1
	payload.bonuses = {"speed":500}
	var safe := Custom.validated(payload)
	t.check(safe.gear == {} and safe.width_pct == 112 and not safe.has("bonuses"), "discard forged modifiers and gear")
	payload = draft.duplicate(true)
	payload.stats.speed = 6
	payload.stats.stamina -= 2
	t.check(not Custom.valid_stats(payload.stats), "reject two sixes within the budget")
	payload.stats = Custom.preset("Balanced Fighter")
	payload.stats.speed -= 1
	t.check(Custom.validated(payload).is_empty() and Custom.valid_stats(payload.stats, false), "reject incomplete network build")
	var normalized := Custom.validated(draft)
	t.check(normalized == Custom.validated(JSON.parse_string(JSON.stringify(normalized))), "wire round trip is canonical")
	var compiled: Dictionary = content.custom_loadout(normalized)
	t.check(compiled.id == "gavin" and compiled.ultimate_id == "owen" and compiled.stars.jump == 6 and compiled.height_cm == 182 and compiled.weapon.id == "spear" and compiled.gear.victory == "bow", "mixed body, moveset, stars, ultimate, weapon, victory")
	var narrow := normalized.duplicate(true)
	narrow.look.build = "lean"
	var slim: Dictionary = content.custom_loadout(narrow)
	t.check(slim.half_w < compiled.half_w and slim.hurt.stand[0][2] < compiled.hurt.stand[0][2], "physical width affects collision")
	var cloned := normalized.duplicate(true)
	cloned.moveset = "mastergeorge"
	cloned.ultimate = "mastergeorge"
	cloned.base = "mastergeorge"
	var student: Dictionary = content.custom_loadout(cloned)
	t.check(student.rarity == "standard" and student.stars == normalized.stats and not student.weapon.proficient, "master techniques grant no special rarity, stars or proficiency")
	var cosmetics := draft.duplicate(true)
	cosmetics.gear = {"hair":"braid", "accessory":"glasses", "skin":"gold", "frame":"jade", "intro":"salute", "weapon":"spear"}
	cosmetics.look.accessory = "cheek_tape"
	var clean := Custom.validated(cosmetics)
	t.check(clean.get("gear") == cosmetics.gear and not clean.look.has("hair") and not clean.look.has("accessory"), "shop cosmetics take precedence over starter choices")
	var all_valid := true
	for id: String in content.character_ids():
		var candidate := draft.duplicate(true)
		candidate.moveset = id
		candidate.ultimate = id
		var kit: Dictionary = content.custom_loadout(candidate)
		all_valid = all_valid and kit.ultimate_id == id and kit.stars == draft.stats and kit.combo == content.character(id).combo
	t.check(all_valid, "every technique donor preserves the custom stars")
	_check_sockets(content)
	var progress := {"stars":{"1":3}, "flags":{"award":"yes"}}
	save.profile.story = progress.duplicate(true)
	var saved := true
	for i in Custom.SLOT_COUNT:
		draft.name = "Hero %d" % i
		draft.height_cm = 169 + i
		saved = Custom.save_slot(i, draft) and saved
	save.load_profile()
	t.check(saved and Custom.active_slot() == 4, "all five slots persist")
	var restored := Custom.active()
	restored.look.hair = "waves"
	restored.name = "Changed"
	t.check(Custom.slot(4).look.hair == "swept" and Custom.save_slot(4, restored), "edited draft is a private copy")
	save.load_profile()
	t.check(Custom.slot(0).name == "Hero 0" and Custom.slot(3).height_cm == 172 and Custom.active().name == "Changed" and save.profile.story == progress, "edit retains other slots and campaign progress")
	var view = load("res://Scripts/match/fighter_view.gd").new()
	root.add_child(view)
	view.setup("gavin")
	view.set_gear(normalized.gear)
	view.set_custom(normalized)
	view.preview_weapon()
	view._process(0.05)
	var mat: ShaderMaterial = view._mat
	t.check(view.height == 182.0 and view.ultimate_id == "owen" and view.char_id == "gavin" and view.belt.base == Color("613775"), "preview applies the physical and belt options")
	t.check(mat.get_shader_parameter("custom_enabled") and mat.get_shader_parameter("custom_head").z > 0 and mat.get_shader_parameter("custom_hair_color") == Color("872541"), "weapon pose uses painted sockets and palette")
	view.preview_ultimate("owen")
	view._process(0.4)
	t.check(view.char_id == "gavin" and view.ultimate_id == "owen" and view._solo_ultimate, "cast stays on the custom body")
	view.setup("gavin")
	t.check(view._custom_look.rig_scale == Vector2.ONE and not mat.get_shader_parameter("custom_enabled"), "reused view resets")
	view.set_gear(clean.get("gear", {}))
	view.play("run")
	view._process(0.18)
	t.check(mat.get_shader_parameter("custom_cut") == Vector4(6,0,5,0) and mat.get_shader_parameter("custom_head").z > 0, "purchased hair and glasses follow a regular fighter on the run")
	view.free()
	Files.cleanup()
	t.finish(self)


func _check_sockets(content: Node) -> void:
	var sockets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://Data/custom_sockets.json"))
	var count := 0
	var missing := PackedStringArray()
	for id: String in content.character_ids():
		var fitted: Dictionary = sockets.get(id, {})
		for sheet: String in ["sprites", "weapon"]:
			var path := "%s/sprites/%s.json" % [content.character_dir(id), sheet]
			if not FileAccess.file_exists(path):
				missing.append(path)
				continue
			var metadata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
			for anim: String in metadata.anims:
				var frames: Array = metadata.anims[anim]
				var measured: Array = fitted.get(anim, [])
				if frames.size() != measured.size():
					missing.append(id + "/" + anim)
					continue
				for i in frames.size():
					var point: Array = measured[i]
					var r: Array = frames[i].rect
					if point.size() != 7 or point[0] < 0 or point[1] < 0 or point[0] > r[2] or point[1] > r[3] or point[3] == 0:
						missing.append("%s/%s/%d" % [id, anim, i])
					count += 1
	t.check(missing.is_empty() and count > 0, "%d measured sockets across the playable cast, missing %s" % [count, str(missing)])
