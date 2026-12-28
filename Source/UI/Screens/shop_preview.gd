extends Control
## A quiet fitting room around the SAME sprite, outfit, skin and rarity renderer as a match.

const T := preload("res://UI/theme/ui_theme.gd")
const Fighter := preload("res://Scripts/match/fighter_view.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Rarity := preload("res://UI/widgets/rarity.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const Badge := preload("res://Scripts/meta/shop_badge.gd")
const Legacy := preload("res://Scripts/match/ultimate_legacy.gd")
const Atlas := preload("res://Scripts/match/fx_atlas.gd")
const LegacyGear := preload("res://Scripts/match/legacy_gear.gd")
const CARD := ["banner", "icon", "frame", "title", "nameplate"]
const ARMED := ["weapon", "skin", "trail"]

var fighter: Fighter
var character_id := ""
var rarity_id := "standard"
var gear: Dictionary = {}
var category := "outfit"
var mode := "idle"
var current := false
var _time := 0.0
var _accent := T.PAPER_MUTE
var _title := ""
var _token := false
var _multiplier := 0
var _custom := {}
var _kit := {}
var _move := {}
var _sample := PackedInt64Array()
var _attack_age := 0.0
var _arrow := Node2D.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	custom_minimum_size = Vector2(260, 300)
	fighter = Fighter.new()
	fighter.preview_effects = false
	fighter.show_marker = false
	add_child(fighter)
	fighter.add_child(_arrow)
	_arrow.z_index = 6
	_arrow.draw.connect(_draw_arrow)
	_sample.resize(C.H.SIZE + C.F.SIZE)
	_sample[C.H.PHASE] = C.Ph.FIGHT
	_sample[C.H.SIZE + C.F.GROUNDED] = 1
	_sample[C.H.SIZE + C.F.FACING] = 1
	_sample[C.H.SIZE + C.F.STAMINA] = 1000
	_sample[C.H.SIZE + C.F.WEAPON] = 1
	resized.connect(_layout)


func show_item(char_id: String, rarity: String, equipment: Dictionary, row: Dictionary, show_current: bool, custom: Dictionary = {}) -> void:
	var reset := not _custom.is_empty() or not custom.is_empty()
	_custom = custom.duplicate(true)
	if not _custom.is_empty():
		_custom.gear = equipment.duplicate(true)
	character_id = char_id
	rarity_id = rarity
	gear = equipment.duplicate(true)
	category = str(row.get("category", "outfit"))
	current = show_current
	_token = category == "token"
	_title = str(row.get("name", ""))
	_multiplier = int(row.get("token_multiplier", 0))
	_accent = Color(str(row.get("color", "988d82")))
	fighter.visible = not _token and not char_id.is_empty()
	fighter.set_process(false)
	if fighter.visible:
		# Token browsing can change the selection without setting up a fighter.
		if reset or fighter.char_id != char_id or fighter.rarity_id != rarity:
			fighter.setup(char_id, rarity)
		fighter.set_gear(gear)
		if not _custom.is_empty():
			fighter.set_custom(_custom)
			fighter.weapon.set_loadout(str(Kit.weapon_info(_custom.moveset, gear).id))
		play_mode(mode)
	_layout()
	queue_redraw()


func play_mode(next: String) -> void:
	mode = next
	_move = {}
	_kit = {}
	_arrow.hide()
	_time = 0.0
	if character_id.is_empty() or _token:
		return
	_layout()
	fighter.state = C.St.IDLE
	if mode == "weapon_attack" or (category in ARMED and mode == "attack"):
		# Sample a read-only compiled move through the real gameplay draw path.
		# It includes both weapon grip anchors, draw timing and any equipped trail.
		var content := get_node("/root/Content")
		_kit = content.loadout(character_id, rarity_id, false, gear) if _custom.is_empty() else content.custom_loadout(_custom)
		# A bow's opening jab is a melee strike. Use the actual side shot
		# to show the short draw and the longer hold before release.
		var bow := str(_kit.get("weapon", {}).get("kind", "")) in ["short_bow", "longbow"]
		var move_id := "weapon_light_side" if bow else "weapon_light1"
		var idx := int(_kit.get("move_index", {}).get(move_id, -1))
		if idx >= 0:
			_move = _kit.moves[idx]
			fighter.set_process(false)
			fighter.play("idle")
			_attack_age = float(_move.get("extra", {}).get("bow", {}).get("full", int(_move.total) * 0.4)) if T.reduced_motion() else 0.0
			_sample_attack(0.0)
			return
	if mode == "ultimate":
		fighter.preview_ultimate()
	elif mode == "weapon" or (category in ARMED and mode in ["idle", "walk", "run", "jump", "fall"]):
		fighter.preview_weapon("idle" if mode == "weapon" else mode)
	elif mode == "knockout":
		fighter.play("light3")
	else:
		fighter.play("light3" if mode == "attack" else mode)
	fighter.set_process(not T.reduced_motion())
	fighter.call("_process", 0.48 if mode == "ultimate" and T.reduced_motion() else 0.0)


func _sample_attack(delta: float) -> void:
	if _move.is_empty():
		return
	_attack_age = fmod(_attack_age + delta * 44.0, float(_move.total) + 23.0)
	var striking := _attack_age < float(_move.total)
	var move := _move if striking else {}
	_sample[C.H.SIZE + C.F.STATE] = C.St.ATTACK if striking else C.St.IDLE
	_sample[C.H.SIZE + C.F.STATE_T] = int(_attack_age)
	_sample[C.H.SIZE + C.F.MOVE_T] = int(_attack_age)
	fighter.tick(_sample, C.H.SIZE, move, _kit)
	fighter.frame(delta, fighter.position, move, _attack_age)
	var shot: Dictionary = _move.get("extra", {}).get("projectile", {})
	_arrow.visible = not shot.is_empty() and _attack_age >= float(shot.at) and striking
	if _arrow.visible:
		_arrow.queue_redraw()


func _draw_arrow() -> void:
	if not _arrow.visible or _move.is_empty():
		return
	var data: Dictionary = _move.extra.projectile
	var age := _attack_age - float(data.at)
	var seconds := age / float(C.TICK_RATE)
	var gravity := float(data.gravity)
	var shot := {"kind":_kit.weapon.id, "age":age, "vx":float(data.vx) * C.SUB, "vy":(float(data.vy) + gravity * seconds) * C.SUB,
		"x":(float(data.x) + float(data.vx) * seconds) * C.SUB,
		"y":(float(data.y) + float(data.vy) * seconds + 0.5 * gravity * seconds * seconds) * C.SUB}
	Legacy.arrow(_arrow, shot, Color("fee1a1"), 1.0, not T.reduced_motion())


func _layout() -> void:
	if fighter == null:
		return
	var height := maxf(150.0, fighter.height + 28.0)
	var wide := mode in ["weapon", "attack", "weapon_attack", "ultimate"] or category in ARMED
	var attack := mode == "weapon_attack" or (category in ARMED and mode == "attack")
	var width := 392.0 if attack else (332.0 if wide else 215.0)
	var factor := minf(maxf(100.0, size.y - (120.0 if category in CARD else 86.0)) / height, maxf(100.0, size.x - 34.0) / width)
	fighter.scale = Vector2.ONE * factor
	fighter.position = Vector2(size.x * (0.34 if attack else 0.48), size.y - (74.0 if category in CARD else 46.0))
	fighter.floor_y = INF
	queue_redraw()


func _process(delta: float) -> void:
	if not is_visible_in_tree() or T.reduced_motion():
		return
	_time += delta
	if not _token and not _move.is_empty():
		_sample_attack(delta)
	if _token or mode == "knockout" or category in CARD:
		queue_redraw()


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	draw_rect(box, T.INK_2)
	draw_rect(Rect2(0, 0, size.x, 3), T.RED)
	T.draw_stitch(self, Vector2(18, size.y - 20), Vector2(size.x - 18, size.y - 20), T.LINE)
	draw_line(Vector2(24, size.y - 45), Vector2(size.x - 24, size.y - 45), T.LINE_SOFT, 1)
	var px := mini(T.scaled(18), 23)
	draw_string(T.font(&"strong"), Vector2(20, 29), "TOKEN INVENTORY" if _token else ("CURRENT EQUIPMENT" if current else "TRY IT ON"), HORIZONTAL_ALIGNMENT_LEFT, size.x - 40, px, T.PAPER_DIM)
	if _token:
		var c := Vector2(size.x * 0.5, size.y * 0.51)
		var r := minf(size.x * 0.19, size.y * 0.28)
		var bob := 0.0 if T.reduced_motion() else sin(_time * 1.5) * 3.0
		c.y += bob
		draw_circle(c + Vector2(0, 5), r, T.INK)
		draw_circle(c, r, _accent.darkened(0.6), true, -1, true)
		draw_arc(c, r - 5, 0, TAU, 64, _accent, 3, true)
		draw_arc(c, r - 14, 0, TAU, 64, Color(_accent, 0.5), 1, true)
		var stamp := "%dx" % _multiplier if _multiplier > 0 else ("GUARD" if "Protection" in _title else ("SWAT" if "SWAT" in _title else "NEW"))
		Kit.text_c(self, T.font(&"display"), c, stamp, int(r * 0.55), T.PAPER)
		Kit.text_c(self, T.font(&"body"), Vector2(size.x * 0.5, size.y - 67), "ONE USE  /  SELECT IN CRATES", px, T.PAPER_DIM)
	else:
		if category in CARD:
			var banner := Rect2(16, 41, size.x - 32, size.y - 92)
			var accent := Badge.banner(str(gear.get("banner", "")))
			draw_rect(banner, accent.darkened(0.69) if accent.a > 0.0 else T.INK_3)
			T.draw_stitched_rect(self, banner, Color(accent, 0.6) if accent.a > 0 else T.LINE, 4)
			draw_rect(Rect2(banner.position, Vector2(3, banner.size.y)), accent)
			if gear.get("banner") == "dragon":
				draw_line(banner.position + Vector2(7, banner.size.y - 4), banner.end - Vector2(7, 4), Color(accent, 0.7), 2)
			Badge.draw(self, banner, gear, T.font(&"strong"))
		if category == "badge" and gear.has("badge"):
			var width := minf(size.x * 0.19, 80.0)
			LegacyGear.draw_badge(self, Vector2(size.x - width * 0.6 - 12, 45 + width * 0.6), width, gear.badge)
		if mode == "knockout" and gear.has("knockout"):
			_draw_ko()
		var name := str(_custom.get("name", Kit.char_name(character_id))) if not character_id.is_empty() else ""
		var rarity_name := Rarity.label(rarity_id)
		var width := T.font(&"body").get_string_size(rarity_name, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		while width > size.x * 0.46 and px > 13:
			px -= 1
			width = T.font(&"body").get_string_size(rarity_name, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var name_color := T.PAPER
		if gear.get("nameplate") == "og":
			name_color = T.GOLD
			var plate := Rect2(13, size.y - 48, size.x - width - 41, 30)
			draw_rect(plate, T.INK)
			draw_rect(plate, T.GOLD_DEEP, false, 1)
			draw_rect(Rect2(plate.position, Vector2(3, plate.size.y)), T.GOLD)
		draw_string(T.font(&"strong"), Vector2(20, size.y - 27), name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, size.x - width - 49, px, name_color)
		draw_string(T.font(&"body"), Vector2(size.x - width - 20, size.y - 27), rarity_name, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Rarity.text_color(rarity_id))


func _draw_ko() -> void:
	var kind := str(gear.knockout)
	var c := Color({"nova":"ffcb70", "petals":"ffa5c9", "frostburst":"8ce5ff"}.get(kind, "f5ecd7"))
	var origin := Vector2(size.x * 0.64, size.y * 0.5)
	var t := 0.26 if T.reduced_motion() else fmod(_time, 1.35)
	var scale := minf(size.x, size.y) / 392.0
	if kind == "og":
		LegacyGear.draw_ko(self, origin, t, scale, T.reduced_motion())
		return
	for i in ceili(22 * Kit.particles()):
		var life := 0.42 + (i % 6) * 0.064
		if t >= life:
			continue
		var angle := i * 2.39996
		var v := Vector2.from_angle(angle) * (135 + i % 5 * 58)
		v.y -= 67
		var delta := v * t / (1.0 + 0.6 * t)
		delta.y += (155.0 if kind == "petals" else -35.0) * t * t
		var art := "petal_%d" % (i % 3) if kind == "petals" else "glint"
		var span := Vector2(19, 15) if kind == "petals" else Vector2.ONE * (16 + i % 5 * 4)
		draw_set_transform(origin + delta * scale, angle + (1.2 if i % 2 else -1.2) * t)
		Atlas.draw(self, art, Vector2.ZERO, span * scale, Color(c, 1.0 - smoothstep(0.45, 1.0, t / life)))
	draw_set_transform(Vector2.ZERO)
