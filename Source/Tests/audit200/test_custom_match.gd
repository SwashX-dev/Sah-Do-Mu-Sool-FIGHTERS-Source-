extends "res://Tests/sim/sim_test.gd"
## Independent custom-fighter integration. Only touches a throwaway test profile.
## Use the real creator controls and game services. In combat only arrange
## spacing, the pickup timer and a full meter. Actions use normal input bits.
const Files = preload("res://Scripts/meta/user_files.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const Setup = preload("res://Scripts/story/story_setup.gd")
const Proto = preload("res://Networking/protocol.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const STARS := {"speed":4, "power":4, "jump":6, "agility":3, "weight":4, "defense":3,
	"attack_speed":4, "recovery":4, "knockback":4, "stamina":4, "reach":4}
const LOOK := {"build":"athletic", "hair":"swept", "skin_tone":"honey", "belt":"purple",
	"eye_color":"green", "uniform":"two_tone", "primary":"cobalt", "secondary":"gold"}
const GEAR := {"weapon":"spear", "outfit":"royal_blue", "victory":"bow", "icon":"sun"}
const SLOTS := [
	["gavin", "kaden", "owen"], ["younggeorge", "natalie", "kyle"],
	["mastergeorge", "jonathan", "jovanni"], ["noel", "mastergeorge", "annemarie"],
	["kyle", "logan", "mastergeorge"]]
var save: Node
var net: Node
var creator: Control
var rules: GDScript
var hero := {}


func _initialize() -> void:
	_audit.call_deferred()


func _audit() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	content = root.get_node("Content")
	save = root.get_node("Save")
	net = root.get_node("Net")
	rules = load("res://Scripts/meta/match_rules.gd")
	check(content.errors.is_empty() and content.character_ids().size() == 15, "all fifteen fighters loaded")
	creator = load("res://UI/Screens/creator.tscn").instantiate()
	root.add_child(creator)
	check(_create_slots(), "creator and persistence checks completed")
	creator.free()
	hero = Custom.slot(0)
	check(not hero.is_empty(), "first slot available after editing")
	if not hero.is_empty():
		check(_restrictions(), "rules and malformed build checks completed")
		check(_mixes(), "cross-roster checks completed")
		check(_combat(), "match checks completed")
		check(_wire(), "multiplayer checks completed")
	Files.cleanup()
	print("test_custom_match.gd: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _pick(key: String, value: Variant) -> void:
	var row: Control = creator._rows[key]
	row.select(value)
	check(row.value() == value, "creator offers %s %s" % [key, value])
	row.value_changed.emit(row.value())


func _create_slots() -> bool:
	save.profile.coins = 5000
	save.set_username("Ari")
	check(save.commit(), "temporary profile initialized")
	creator.enter({"slot": 0})
	creator._cards[1].pressed.emit()
	_pick("base", "gavin")
	_pick("moveset", "kaden")
	_pick("ultimate", "owen")
	check(creator._fighter.char_id == "gavin" and creator._fighter.ultimate_id == "owen"
		and creator._caption.text.contains("Touchdown"), "Touchdown preview on the custom body")
	_pick("height_cm", 180)
	for key: String in LOOK:
		_pick(key, LOOK[key])
	_pick("weapon", "spear")
	check(creator._store.disabled and creator._buy.visible and Custom.slot(0).is_empty(),
		"unowned spear can be previewed but cannot be saved")
	var shop: RefCounted = creator._shop
	for key: String in GEAR:
		var receipt: Dictionary = shop.purchase(key, GEAR[key], shop.new_transaction_id(), "gavin")
		check(receipt.ok, "buy " + GEAR[key])
		_pick(key, GEAR[key])
	for title: String in Custom.PRESETS:
		creator._preset.value_changed.emit(title)
		var spent := 0
		for value: int in creator._draft.stats.values():
			spent += value
		check(spent == 44 and not creator._store.disabled, "%s spends the shared budget" % title)
	creator._preset.value_changed.emit("Balanced Fighter")
	creator._ratings.jump._step(1)
	check(creator._draft.stats.jump == 4, "creator refuses overspend")
	creator._ratings.agility._step(-1)
	creator._ratings.defense._step(-1)
	check(creator._store.disabled and creator._remaining.text.begins_with("2 / 44"), "incomplete build cannot be saved")
	creator._ratings.jump._step(1)
	creator._ratings.jump._step(1)
	check(creator._draft.stats == STARS and not creator._store.disabled, "manual 44-star build unlocks Save")
	creator._store.pressed.emit()
	var first := Custom.slot(0)
	if first.is_empty():
		return false
	check(first.stats == STARS and first.look == LOOK and first.gear == GEAR and first.height_cm == 180,
		"saved definition includes purchased gear, appearance and custom stars")
	var mission: Dictionary = Story.missions()[0]
	check(Story.complete(mission, 2) and Story.stars(mission.id) == 2, "record first mission and its reward")
	var before: Dictionary = save.profile.story.duplicate(true)
	var coins: int = save.profile.coins
	var expected := [first]
	# Prime the select screen's cache before modifying an existing slot.
	check(Kit.custom_data("custom:0") == first, "selection reads the initial slot")
	for i in range(1, 5):
		creator._duplicate.pressed.emit()
		check(creator._index == i and creator._draft.stats == STARS, "duplicate opens free slot %d" % (i + 1))
		_pick("base", SLOTS[i][0])
		_pick("moveset", SLOTS[i][1])
		_pick("ultimate", SLOTS[i][2])
		if "mastergeorge" in SLOTS[i]:
			check(not creator._fighter.is_grandmaster() and creator._fighter.rarity_id == "standard",
				"slot %d preview has no permanent Grandmaster effect" % (i + 1))
		creator._store.pressed.emit()
		var copy := Custom.slot(i)
		if copy.is_empty():
			return false
		check([copy.base, copy.moveset, copy.ultimate] == SLOTS[i], "independent build in slot %d" % (i + 1))
		expected.append(copy)
	check(creator._duplicate.disabled and not Custom.save_slot(5, first) and not Custom.save_slot(-1, first),
		"full creator prevents overwriting a sixth slot")
	save.load_profile()
	check(Custom.active_slot() == 4 and Custom.slot(0) == first, "five saved copies without aliasing")
	creator.enter({"slot": 0})
	creator._field.text = "Aria"
	creator._field.text_changed.emit("Aria")
	_pick("height_cm", 181)
	_pick("hair_color", "wine")
	creator._store.pressed.emit()
	save.load_profile()
	var active := Custom.active()
	check(Custom.active_slot() == 0 and active.name == "Aria" and active.height_cm == 181
		and active.look == LOOK.merged({"hair_color":"wine"}) and active.stats == STARS,
		"edited name, body and palette persisted after reload")
	check(Kit.custom_data("custom:0") == active and Kit.character("custom:0").ultimate == "Touchdown",
		"selection refreshes an edited build and shows its real ultimate")
	for i in range(1, 5):
		check(expected[i] == Custom.slot(i), "slot %d survives editing slot one" % (i + 1))
	check(save.profile.story == before and Story.complete(mission, 2) and save.profile.coins == coins,
		"editing retains mission stars and replay cannot duplicate the reward")
	var cfg := Setup.config(content, mission, [Setup.student(active)], "normal", 0, 42)
	var student: Dictionary = content.loadouts_for(cfg)[0]
	check(student.custom == active and student.ultimate_id == "owen" and student.weapon.id == "spear",
		"story protagonist uses the active slot, equipped spear and Touchdown")
	return true


func _seat(i: int) -> Dictionary:
	return Kit.player_fields(Kit.custom_key(i)).merged({"slot":i, "name":"P%d" % i,
		"team":0, "ready":true, "connected":true, "kind":"human", "local_slot":i})


func _restrictions() -> bool:
	var offline: Dictionary = rules.normalize({})
	var online: Dictionary = rules.normalize({}, true)
	var strict: Dictionary = rules.normalize({"no_george":2, "custom_fighters":true}, true)
	check(offline.custom_fighters and not online.custom_fighters and online.no_george == 1, "offline and room defaults")
	check(rules.fighter_error(_seat(0), online) != "" and net._check_rules(_seat(0), online) == "no_custom",
		"host and selection reject a custom when disabled")
	check(rules.fighter_error(_seat(2), offline) != "" and rules.fighter_error(_seat(1), offline) == ""
		and net._check_rules(_seat(1), strict) == "no_george" and net._check_rules(_seat(2), strict) == "no_george",
		"No George restricts bodies in both modes")
	check(net._check_rules(_seat(3), strict) == "" and net._check_rules(_seat(4), strict) == "",
		"George techniques stay available without the body")
	var changes := [{"speed":5}, {"speed":3}, {"speed":6, "weight":2}, {"jump":7, "weight":3},
		{"agility":0, "speed":5, "power":5, "weight":5}, {"speed":4.5, "weight":3.5}, {"stamina":true}]
	for patch: Dictionary in changes:
		var bad := _seat(0)
		bad.custom.stats.merge(patch, true)
		check(not Custom.save_slot(0, bad.custom) and rules.fighter_error(bad, strict) != ""
			and net._check_rules(bad, strict) == "bad_custom" and not bad.has("custom"),
			"save, rule and host reject invalid allocation %s" % [patch])
	for donor: String in ["moveset", "ultimate", "base"]:
		var bad := _seat(0)
		bad.custom[donor] = "absent"
		check(net._check_rules(bad, strict) == "bad_custom", "unknown " + donor + " denied")
	var forged := _seat(0)
	forged.custom.gear.merge({"outfit":"quarter_zip", "damage_pct":999}, true)
	forged.custom.width_pct = 400
	forged.rarity = "grandmaster"
	check(net._check_rules(forged, strict) == "" and not forged.gear.has("outfit")
		and not forged.gear.has("damage_pct") and forged.custom.width_pct == 106
		and forged.rarity == "standard", "host derives build width, eligibility, gear and rarity")
	save.load_profile()
	check(Custom.active() == hero, "bad drafts and host validation did not alter the last save")
	return true


func _battle(cfg: Dictionary) -> MatchSim:
	var sim := MatchSim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	for tick in 180:
		sim.step(PackedInt32Array())
	return sim


func _duel() -> Dictionary:
	var rival := {"char":"noel", "name":"Dummy", "rarity":"standard", "kind":"dummy", "team":0}
	return {"players":[_seat(0), rival], "mode":"local", "custom_fighters":true,
		"arena":"dojo", "stocks":3, "time":0, "seed":200, "weapons":true, "ultimates":true, "bonuses":true}


func _mixes() -> bool:
	var ids: PackedStringArray = content.character_ids()
	var count := 0
	var cfg := _duel()
	# Rotate body independently so each moveset and each ultimate is tried
	# with all 15 bodies, including the special case of a Master George base.
	for i in ids.size():
		for j in ids.size():
			var data := hero.duplicate(true)
			data.base = ids[(i + j + 1) % ids.size()]
			data.moveset = ids[i]
			data.ultimate = ids[j]
			var kit: Dictionary = content.custom_loadout(data)
			var src: Dictionary = content.character(data.moveset)
			if kit.is_empty() or kit.id != data.base or kit.ultimate_id != data.ultimate or kit.stars != STARS \
					or kit.rarity != "standard" or kit.weapon.id != "spear" \
					or kit.moves[kit.move_index.light1].name != src.moves.light1.name \
					or kit.moves[kit.move_index.special_n].name != src.moves.special_n.name:
				print("Mismatch ", [data.base, data.moveset, data.ultimate])
				continue
			count += 1
			if j == (i + 1) % ids.size():
				cfg.players[0].char = data.base
				cfg.players[0].custom = data
				var sim := _battle(cfg)
				put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
				go(sim, C.IN_ULTIMATE)
				check(sim.ultimate_id(0) == data.ultimate and has_event(sim, C.Ev.ULTIMATE, 0),
					"%s using %s moves activates %s ultimate" % [data.base, data.moveset, data.ultimate])
	check(count == 225, "%d / 225 independent moveset and ultimate pairs retain 44 stars" % count)
	var master: Dictionary = content.custom_loadout(Custom.slot(3))
	var original: Dictionary = content.loadout("mastergeorge", "grandmaster", false, {"weapon":"spear"})
	check(original.weapon.proficient and not master.weapon.proficient and not master.specialty.proficient
		and master.duration < original.duration and master.weapon.handling_pct == 100,
		"Master George technique grants no all-weapon proficiency or durability bonus")
	var short_body: Dictionary = content.custom_loadout(hero.merged({"base":"mason"}, true))
	var tall_body: Dictionary = content.custom_loadout(hero.merged({"base":"mastergeorge"}, true))
	var a: Array = short_body.moves[short_body.move_index.light1].hits[0].box
	var b: Array = tall_body.moves[tall_body.move_index.light1].hits[0].box
	check(a == b, "same 181 cm build and donor preserve punch geometry across base sprites %s vs %s" % [a, b])
	var lean: Dictionary = content.custom_loadout(hero.merged({"look":{"build":"lean"}}, true))
	var broad: Dictionary = content.custom_loadout(hero.merged({"look":{"build":"broad"}}, true))
	check(lean.half_w == lean.p[Loadout.P.HALF_W] and broad.half_w == broad.p[Loadout.P.HALF_W],
		"public and packed collision widths agree on lean and broad builds")
	check(lean.p[Loadout.P.HALF_W] < broad.p[Loadout.P.HALF_W] and lean.hurt.stand[0][2] < broad.hurt.stand[0][2],
		"build changes packed width and hurtboxes")
	var narrow_gap := _spacing("lean")
	var wide_gap := _spacing("broad")
	check(narrow_gap < wide_gap, "grounded collision spacing %.2f px lean vs %.2f px broad" % [narrow_gap, wide_gap])
	return true


func _spacing(build: String) -> float:
	var cfg := _duel()
	cfg.players[0].custom.look.build = build
	var sim := _battle(cfg)
	place(sim, 0, 0, 1)
	place(sim, 1, 1, -1)
	go(sim, 0, 0, 20)
	return float(g(sim, 1, C.F.X) - g(sim, 0, C.F.X)) / C.SUB


func _jump(cfg: Dictionary) -> float:
	var sim := _battle(cfg)
	place(sim, 0, 0, 1)
	var top := 0
	for tick in 90:
		go(sim, C.IN_JUMP)
		top = mini(top, g(sim, 0, C.F.Y))
	return -float(top) / C.SUB


func _combat() -> bool:
	var cfg := _duel()
	var sim := _battle(cfg)
	var kit: Dictionary = sim.loadouts[0]
	check(kit.id == "gavin" and kit.name == "Aria" and kit.stars == STARS and kit.gear == GEAR
		and kit.weapon.id == content.loadout("natalie", "standard", false).weapon.id and kit.weapon.kind == "spear",
		"local match carries the personalized build and Natalie's actual spear")
	place(sim, 0, 0, 1)
	place(sim, 1, 74, -1)
	go(sim, C.IN_LIGHT)
	check(sim.move_def(0).get("name") == "Long Lead Punch", "light input starts Kaden's lead punch")
	go(sim, 0, 0, 18)
	check(g(sim, 1, C.F.DAMAGE) > 0, "Kaden's strike connects on the custom body")
	var lower := cfg.duplicate(true)
	lower.players[0].custom.stats = Custom.preset("Balanced Fighter")
	var high := _jump(cfg)
	var low := _jump(lower)
	check(absf(high - 405.0) < 1.0 and absf(low - 265.0) < 1.0,
		"jump input reaches %.2f px with six stars and %.2f px with four" % [high, low])
	var training := cfg.merged({"mode":"training"}, true)
	var practice := _battle(training)
	check(practice.loadouts[0].custom == hero and g(practice, 0, C.F.ULT_METER) == C.ULT_MAX,
		"training loads custom gear and fills ultimate meter")
	var fair := _battle(cfg.merged({"bonuses":false}, true))
	check(fair.loadouts[0].weapon.id == "dual_swords" and fair.loadouts[0].gear.outfit == "royal_blue"
		and fair.loadouts[0].stars == STARS, "bonuses off preserves cosmetics and uses Kaden's signature")
	var view: Node = load("res://Scripts/match/match_view.tscn").instantiate()
	view.process_mode = Node.PROCESS_MODE_DISABLED
	view.setup(cfg)
	root.add_child(view)
	sim = view.sim
	var fighter: Node = view.fighters[0]
	check(fighter.char_id == "gavin" and fighter.height == 181 and fighter.display_name == "Aria"
		and fighter.ultimate_id == "owen" and fighter.gear.outfit == "royal_blue"
		and fighter._mat.get_shader_parameter("custom_enabled") and fighter.belt.base == Color("613775"),
		"match view applies outfit, custom height, palette and independent ultimate")
	go(sim, 0, 0, 180)
	var site := g(sim, 0, C.F.PICKUP_SLOT)
	put(sim, 0, C.F.X, sim.S[C.H.PICKUP_X + site])
	put(sim, 0, C.F.Y, sim.S[C.H.PICKUP_Y + site])
	sim.S[C.H.PICKUP_T + site] = 1
	go(sim, C.IN_WEAPON)
	check(sim.pickup_kind(site) == "spear" and has_event(sim, C.Ev.PICKUP, 0) and g(sim, 0, C.F.WEAPON) == 1,
		"real pickup equips the selected spear")
	place(sim, 0, 0, 1)
	place(sim, 1, 150, -1)
	go(sim, 0, 0, 30)
	go(sim, C.IN_LIGHT)
	view._cur = sim.save_state()
	view._tick_fighters()
	check(sim.move_def(0).get("extra", {}).get("weapon_kind") == "spear" and fighter.weapon.visible
		and fighter.weapon._weapon_id == "spear", "spear attack is active in combat and visible on the custom rig")
	go(sim, 0, 0, 72)
	check(g(sim, 1, C.F.DAMAGE) > 0, "spear connects beyond punching range")
	view.free()
	sim = _battle(cfg)
	place(sim, 0, 0, 1)
	place(sim, 1, 100, -1)
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	go(sim, C.IN_ULTIMATE)
	check(sim.ultimate_id(0) == "owen" and has_event(sim, C.Ev.ULTIMATE, 0), "ultimate input activates Touchdown")
	var throws := []
	var impacts := []
	for age in range(1, 181):
		go(sim, 0)
		for e: Array in sim.events:
			if e[0] == C.Ev.THROW and e[1] == 0:
				throws.append(age)
			if e[0] == C.Ev.ULT_IMPACT and e[1] == 0 and e[4] == -1:
				impacts.append(age)
	check(throws == [66] and impacts == [112] and g(sim, 1, C.F.STOCKS) == 2 and g(sim, 0, C.F.KOS) == 1,
		"Touchdown credited exactly one KO with throw %s and football impact %s" % [throws, impacts])
	return true


func _wire() -> bool:
	# No sockets. Serialize the actual reliable commands, run host validation,
	# compile on both sides, then recover a divergent peer from a live snapshot.
	var settings := Proto.DEFAULT_SETTINGS.merged({"custom_fighters":true, "no_george":0}, true)
	var lobby := {"settings":settings, "players":[]}
	for i in 6:
		var p := _seat(i % 5)
		p.slot = i
		p.id = "%016x" % (i + 1)
		p.name = "P%d" % i
		var request := Proto.parse_ctl(Proto.encode_ctl(p.merged({"t":"loadout"})))
		if request.get("custom") != p.custom or net._check_rules(request, settings) != "":
			return false
		p.merge(request, true)
		p.erase("t")
		lobby.players.append(p)
	var packet := Proto.encode_ctl({"t":"lobby", "lobby":lobby})
	var received := Proto.parse_ctl(packet)
	if not received.has("lobby"):
		return false
	check(received.lobby.players.size() == 6 and received.lobby.players[0].custom == hero
		and received.lobby.players[0].gear == GEAR, "six custom seats including gear survive %d-byte lobby" % packet.size())
	var host_cfg: Dictionary = net._build_cfg(lobby, 200)
	var peer_cfg: Dictionary = net._build_cfg(received.lobby, 200)
	check(host_cfg.players[2].rarity == "standard" and peer_cfg.players[2].rarity == "standard",
		"even a Master George custom body enters online play at standard rarity")
	check(net._cfg_check(host_cfg) == net._cfg_check(peer_cfg), "both sides agree on custom configuration")
	var host := _battle(host_cfg)
	var peer := _battle(peer_cfg)
	check(host.loadouts == peer.loadouts and host.loadouts[0].custom == hero, "custom loadouts agree after decoding")
	var ref := peer.save_state()
	var synchronized := true
	var activations := 0
	var valid := true
	for i in 6:
		put(host, i, C.F.ULT_METER, C.ULT_MAX)
		put(peer, i, C.F.ULT_METER, C.ULT_MAX)
	var buttons := PackedInt32Array()
	buttons.resize(6)
	buttons.fill(C.IN_ULTIMATE)
	for tick in 180:
		host.step(buttons)
		peer.step(buttons)
		for e: Array in host.events:
			if e[0] == C.Ev.ULTIMATE:
				activations += 1
		buttons.fill(0)
		synchronized = synchronized and host.S == peer.S and host.events == peer.events
		if not Proto.state_ok(host.S, ref, peer.loadouts, peer.arena, peer.cfg):
			if valid:
				print("Snapshot rejected at age ", tick)
			valid = false
		if tick == 40:
			peer.step(PackedInt32Array([C.IN_LEFT, C.IN_RIGHT, C.IN_LIGHT, 0, 0, 0]))
			var encoded := Proto.encode_state(1, 1, host.S[C.H.TICK], host.S)
			var decoded := Proto.decode_state(encoded, peer.S.size())
			if not decoded.has("state") or decoded.state != host.S:
				return false
			peer.load_state(decoded.state)
	check(activations == 6 and synchronized and host.checksum() == peer.checksum(),
		"six simultaneous inputs, deterministic events and snapshot recovery over 180 ticks (%d casts)" % activations)
	check(valid, "guest accepts live snapshots throughout mixed ultimates")
	return true
