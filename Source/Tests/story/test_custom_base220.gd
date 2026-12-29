extends SceneTree
## Run with -s in the isolated QA project. Uses real save/load, shop, loadout
## compiler and MatchSim. Never writes to a non-temporary profile.

const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Look = preload("res://Scripts/story/custom_look.gd")
const Shop = preload("res://Scripts/meta/shop_service.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Harness = preload("res://Tests/meta/harness.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Proto = preload("res://Networking/protocol.gd")
var t := Harness.new()
var content: Node
var save: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	content = root.get_node("Content")
	save = root.get_node("Save")
	_choices()
	_rejections()
	_slots()
	_gameplay()
	_wire()
	_shop_screen()
	Files.cleanup()
	t.finish(self)


func _example() -> Dictionary:
	var look := Look.original("Jet")
	look.hair = "curly"
	look.eye_color = "green"
	look.primary = "#10121b"
	return {"base": Look.RIG, "name": "Jun", "height_cm": 178, "look": look,
		"moveset": "kaden", "ultimate": "owen", "stats": Custom.preset("Aerial Specialist"),
		"gear": {"weapon": "batons", "victory": "bow"}}


func _choices() -> void:
	for title: String in Look.PRESETS:
		var look := Look.original(title)
		t.check(Look.valid(look) and Look.valid_size(Look.PRESETS[title].height_cm)
			and Look.unpack(Look.pack(look)) == look, "preset round trip " + title)
	var count := 0
	var ok := true
	var draft := _example()
	for key: String in Look.ORIGINAL_OPTIONS.keys() + Look.ORIGINAL_PALETTES.keys():
		for value: String in Look.ids(key, true):
			draft.look[key] = value
			ok = ok and Look.valid(draft.look) and Look.unpack(Look.pack(draft.look)) == draft.look
			if Look.ORIGINAL_PALETTES.has(key):
				ok = ok and Look.color(draft.look, key).a == 1.0
			count += 1
	t.check(ok and Look.ids("hair", true).size() >= 25, "%d option and swatch IDs encode and decode" % count)
	var look := Look.original()
	look.hair_color = "#01C3B2"
	look.brow_color = "#102030"
	t.check(Look.color(look, "brow_color") == Color("01c3b2"), "brow sync follows a custom hair dye")
	look.brow_sync = "off"
	t.check(Look.color(look, "brow_color") == Color("102030") and Look.color(look, "belt") == Color(Look.BELTS.white),
		"independent brow swatch survives sync and belt uses rank-safe palette")
	t.check(Look.normalized({"kind": "original"}) == Look.original(), "missing optional parts use defaults")
	t.check(Look.original().hair_color == "ink" and Look.original("Jet").eye_color == "blue",
		"defaults and templates never alias a draft")


func _rejections() -> void:
	var draft := _example()
	var ok := true
	for bad: Variant in [null, false, 1, NAN, INF, {}, [], "", "#abcd", "#ff00ab00", "#ffffff ", "red",
			"#1e2e+5", "abcdef", "res://a", "x".repeat(10000)]:
		var candidate := draft.duplicate(true)
		candidate.look.primary = bad
		ok = ok and Custom.validated(candidate).is_empty()
	for bad: Dictionary in [{"uniform": "quarter_zip"}, {"belt": "instructor"}, {"logo": "developer"},
			{"belt": "#121212"}, {"badge": "og"}, {"kind": "kyle"}, {"hair": "natural"}, {"glasses": []}]:
		var candidate := draft.duplicate(true)
		candidate.look.merge(bad, true)
		ok = ok and Custom.validated(candidate).is_empty()
	t.check(ok, "forged colors, IDs, rank, rewards, legacy/custom mixing and paths rejected")
	t.check(Custom.validated(draft.merged({"base": "kyle"}, true)).is_empty(), "cannot substitute a different body rig")
	t.check(Custom.validated(draft.merged({"gear": {"outfit": "quarter_zip", "title": "mastery_noel",
		"attribute": "../bad", "power": 999}}, true)).gear.is_empty(), "no personal gear or injected modifiers")
	for bad: Variant in [149, 201, 155.5, INF, NAN, "171"]:
		t.check(Custom.validated(draft.merged({"height_cm": bad}, true)).is_empty(), "reject height %s" % str(bad))
	var illegal := draft.duplicate(true)
	illegal.stats.speed += 1
	t.check(Custom.validated(illegal).is_empty(), "44 stars still enforced")
	illegal.stats.speed = 6
	illegal.stats.power -= 2
	t.check(Custom.validated(illegal).is_empty(), "second six rejected within budget")
	var code := Look.pack(draft.look)
	ok = true
	for bad: String in ["", code.left(-1), code + "A", "2" + code.substr(1), "1z" + code.substr(2),
			code.replace("#10121b", "#1Z121b"), "1".repeat(500)]:
		ok = ok and Custom.from_wire({"look": bad}).is_empty()
	t.check(ok, "unknown wire versions, invalid indexes, damaged dyes, truncation and suffixes rejected")


func _slots() -> void:
	var legacy := {"base": "gavin", "name": "Mira", "moveset": "kaden", "ultimate": "owen",
		"stats": Custom.preset("Aerial Specialist"), "gear": {"weapon": "spear"},
		"look": {"build": "lean", "hair": "swept", "eyes": "natural"}}
	save.profile.story = {"stars": {"c1m01": 3}}
	save.profile.custom_fighters = {"colors": ["#426080"]}
	t.check(Custom.save_slot(1, legacy) and Custom.active().width_pct == 90 and not Custom.active().look.has("eyes")
		and Custom.active().gear.weapon == "spear", "legacy IDs, width, natural defaults and gear survive")
	var old := Custom.active()
	var draft := _example()
	var locked := draft.duplicate(true)
	locked.gear = {"badge": "og", "outfit": "royal_blue", "hair": "braid"}
	t.check(Custom.local_build(locked, save.profile).gear.is_empty() and not Custom.save_slot(0, locked)
		and Custom.validated(locked).gear == locked.gear, "local reward and purchase checks independent of remote catalog")
	t.check(not Custom.save_slot(0, draft), "non-signature weapon and victory must be owned")
	var spare := draft.duplicate(true)
	spare.gear = {"outfit": "classic", "weapon": "dual_swords"}
	spare.look = Look.original("Orchid")
	t.check(Custom.local_build(spare, save.profile, true).gear == spare.gear, "signature weapon follows moveset")
	var before: Dictionary = save.profile.duplicate(true)
	t.check(not Custom.save_slots({2: spare, 3: locked}, 2) and not Custom.save_slots({-1: spare}, 1)
		and not Custom.save_slots({3: spare}, 4) and not Custom.save_slots({"0": spare}, 1)
		and save.profile == before, "invalid batch changes no slots or active index")
	save.profile.owned_items.merge({"weapon:batons": true, "victory:bow": true, "hair:braid": true,
		"badge:og": true, "outfit:royal_blue": true}, true)
	var revision := int(save.profile.revision)
	t.check(Custom.save_slots({0: draft, 2: spare, 3: locked, 4: draft}, 0) and save.profile.revision == revision + 1,
		"four edits in one persisted revision")
	var original := Custom.validated(draft)
	draft.look.hair = "bald"
	save.load_profile()
	t.check(Custom.active() == original and Custom.slot(1) == old and Custom.slot(2) == Custom.validated(spare)
		and Custom.slot(3).gear == locked.gear and Custom.slot(4) == original
		and save.profile.custom_fighters.colors == ["#426080"] and save.profile.story.stars.c1m01 == 3,
		"five slots, deep copies, story and saved swatches survive disk reload")
	var shop := Shop.new()
	t.check(shop.equip_custom(4, "hair", "braid").ok and Custom.slot(4).look.hair == "curly"
		and shop.equip_custom(4, "hair", "").ok and Custom.slot(4) == original and Custom.active_slot() == 0,
		"shop applies and removes earned hair without destroying the underlying hairstyle")
	before = save.profile.duplicate(true)
	var directory: String = save.dir
	save.dir = ""
	var result := Custom.save_slots({0: spare, 4: spare}, 4)
	save.dir = directory
	t.check(not result and save.profile == before, "failed disk commit restores all edited slots")


func _gameplay() -> void:
	var draft := _example()
	var kit: Dictionary = content.custom_loadout(draft)
	t.check(kit.stars.jump == 6 and kit.jump_height == 405 and kit.weapon.id == "batons" and kit.gear.victory == "bow"
		and kit.ultimate_id == "owen" and kit.moves[kit.move_index.light1].name == "Long Lead Punch"
		and kit.custom.look.build == "lean" and kit.height_cm == 178, "custom appearance, Kaden moves, Touchdown, batons, victory and six-star jump")
	var fair: Dictionary = content.custom_loadout(draft, false)
	t.check(fair.weapon.id == "dual_swords" and fair.custom == kit.custom and fair.gear.victory == "bow",
		"room bonus suppression preserves cosmetic choices and uses donor signature weapon")
	var altered := draft.duplicate(true)
	altered.look.merge({"body": "feminine", "stance": "high", "hair": "bald", "hand": "left", "pants": "#010203"}, true)
	var other: Dictionary = content.custom_loadout(altered)
	t.check(other.p == kit.p and other.hurt == kit.hurt and other.moves == kit.moves, "cosmetic edits grant no gameplay changes")
	var bounded := true
	for cm: int in [Look.MIN_CM, Look.MAX_CM]:
		draft.height_cm = cm
		var last := 0
		for build: String in ["slim", "lean", "balanced", "athletic", "muscular", "broad", "heavy"]:
			draft.look.build = build
			draft.width_pct = 1
			var loadout: Dictionary = content.custom_loadout(draft)
			bounded = bounded and loadout.custom.width_pct == Look.width_pct(draft.look) and loadout.half_w > last \
				and loadout.half_w == loadout.p[Custom.Loadout.P.HALF_W] and loadout.height_px == cm
			last = loadout.half_w
	t.check(bounded, "seven builds derive bounded collision widths at both height limits")
	var ids: PackedStringArray = content.character_ids()
	var pairs := 0
	for style in ids:
		for caster in ids:
			draft.moveset = style
			draft.ultimate = caster
			var mixed: Dictionary = content.custom_loadout(draft)
			if mixed.ultimate_id == caster and mixed.stars == draft.stats and mixed.rarity == "standard" \
					and mixed.moves[mixed.move_index.light1].name == content.character(style).moves.light1.name \
					and (style != "mastergeorge" or not mixed.weapon.proficient):
				pairs += 1
	t.check(pairs == ids.size() * ids.size() and pairs >= 225, "%d independent legal moveset and ultimate pairs" % pairs)


func _shop_screen() -> void:
	var draft := _example()
	draft.gear = {}
	t.check(Custom.save_slot(0, draft), "saved Custom Base for the shop")
	var screen: Control = load("res://UI/Screens/shop.gd").new()
	root.add_child(screen)
	screen.size = Vector2(1920, 1080)
	screen.enter({"char": "custom:0", "category": "outfit", "item": "classic"})
	t.check(not screen._item_buttons.has("mastery_noel") and not screen._item_buttons.has("quarter_zip"),
		"rig mastery and Kyle's exclusive are hidden for originals")
	t.check(screen._equipped.text.contains("Sleeveless") and not screen._buy.disabled,
		"actual custom uniform identified and Classic available")
	screen._activate()
	t.check(Custom.active().gear.get("outfit") == "classic" and screen._buy.disabled,
		"Classic uniform is available for free")
	screen._restore_default()
	t.check(Custom.active().gear == {} and Custom.active().look == draft.look and screen._equipped.text.contains("Sleeveless"),
		"removing a costume restores the original appearance")
	screen._show_category("weapon", "dual_swords")
	t.check(screen._buy.disabled and screen._buy.text == "Equipped", "signature follows Kaden in the shop")
	screen.free()


func _wire() -> void:
	var net := root.get_node("Net")
	var settings := Proto.DEFAULT_SETTINGS.merged({"custom_fighters": true}, true)
	var seat := {"char": Look.RIG, "rarity": "standard", "custom": _example()}
	var blocked := seat.duplicate(true)
	t.check(net._check_rules(blocked, Proto.DEFAULT_SETTINGS) == "no_custom" and not blocked.has("custom"),
		"host enforces room policy before admitting a custom appearance")
	var damaged := seat.merged({"t": "loadout", "name": "Guest"})
	damaged.custom = damaged.custom.merged({"look": "1invalid"}, true)
	var invalid := Proto.parse_ctl(JSON.stringify(damaged).to_utf8_buffer())
	t.check(invalid.is_empty() or net._check_rules(invalid, settings) == "bad_custom",
		"damaged packed appearance cannot enter the room")
	var hosts := []
	var largest := 0
	# Fill all 20 gear slots with the longest compatible IDs in the live
	# catalog to cover the maximum real six-seat control packet.
	var all_gear := {}
	for item: Dictionary in content.shop.items:
		if item.category in Proto.GEAR_KEYS and item.get("eligible", []).is_empty() \
				and item.id.length() > str(all_gear.get(item.category, "")).length():
			all_gear[item.category] = item.id
	for i in 6:
		var build := _example()
		build.name = "試".repeat(15) + str(i)
		build.look = Look.original(Look.PRESETS.keys()[i])
		build.ultimate = ["owen", "natalie", "kyle", "mason", "isaiah", "noel"][i]
		build.gear = all_gear
		for key: String in Look.ORIGINAL_PALETTES:
			build.look[key] = "#aabbc%d" % i
		var fighter := Custom.validated(build)
		var wire := Custom.to_wire(fighter)
		largest = maxi(largest, wire.look.length())
		var msg := {"t": "loadout", "char": fighter.base, "rarity": "standard", "name": fighter.name,
			"gear": fighter.gear, "custom": fighter}
		var payload := Proto.encode_ctl(msg)
		var parsed := Proto.parse_ctl(payload)
		t.check(not parsed.is_empty() and net._check_rules(parsed, settings) == "" and parsed.custom == fighter \
			and fighter.look is Dictionary and wire.look is String \
			and JSON.parse_string(payload.get_string_from_utf8()).custom.look == wire.look
			and JSON.stringify(wire).to_utf8_buffer().size() <= Proto.CUSTOM_MAX, "wire build %d retains exact appearance" % i)
		msg.erase("t")
		msg.merge({"id": "%016x" % (i + 1), "slot": i, "ready": true, "connected": true})
		hosts.append(msg)
	t.check(largest <= 96, "maximum packed look with ten RGB dyes is %d bytes" % largest)
	var lobby := {"players": hosts, "settings": settings}
	var remote_lobby := {}
	var peers := []
	for msg: Dictionary in [{"t": "welcome", "slot": 1, "token": "a".repeat(32)}, {"t": "lobby"},
			{"t": "start", "mid": 22, "commit": "a".repeat(64)}]:
		msg.lobby = lobby
		var packet := Proto.encode_ctl(msg)
		var received := Proto.parse_ctl(packet)
		remote_lobby = received.get("lobby", {})
		peers = remote_lobby.get("players", [])
		var complete := peers.size() == 6
		for i in peers.size():
			complete = complete and peers[i].custom == hosts[i].custom and peers[i].gear == hosts[i].gear
		t.check(complete, "six fully equipped custom seats survive %s (%d bytes)" % [msg.t, packet.size()])
	if peers.size() != 6:
		return
	var cfg: Dictionary = net._build_cfg(lobby, 220)
	var peer_cfg: Dictionary = net._build_cfg(remote_lobby, 220)
	t.check(net._cfg_check(cfg) == net._cfg_check(peer_cfg), "network match configurations agree after decoding")
	var a := Sim.new()
	var b := Sim.new()
	a.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	b.setup(peer_cfg, content.loadouts_for(peer_cfg), content.arena(cfg.arena))
	for i in hosts.size():
		a.S[C.H.SIZE + i * C.F.SIZE + C.F.ULT_METER] = C.ULT_MAX
		b.S[C.H.SIZE + i * C.F.SIZE + C.F.ULT_METER] = C.ULT_MAX
	var same := a.loadouts == b.loadouts
	var casts := 0
	var buttons := PackedInt32Array([0, 0, 0, 0, 0, 0])
	for tick in 480:
		buttons.fill(C.IN_ULTIMATE if tick == Sim.COUNTDOWN_TICKS else 0)
		a.step(buttons)
		b.step(buttons)
		for event: Array in a.events:
			casts += int(event[0] == C.Ev.ULTIMATE)
		same = same and a.S == b.S and a.events == b.events
	t.check(same and casts == 6 and a.checksum() == b.checksum(), "six custom seats, %d casts, identical state and events for 480 ticks" % casts)
