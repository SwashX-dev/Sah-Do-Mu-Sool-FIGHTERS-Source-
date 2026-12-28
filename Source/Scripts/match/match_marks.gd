extends RefCounted
## Readable even with effects disabled. The world layers supply all animation clocks.

const Weapon = preload("res://Scripts/match/equipped_weapon.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const T = preload("res://UI/theme/ui_theme.gd")
const JADE := Color("60fdd1")
const GOLD := Color("ffd467")
const PAPER := Color("fffae6")
const LEATHER := Color("642322")


static func weapon(ci: Node2D, at: Vector2, left: int, t: float, density: float, kind: String = "staff",
		owner_id: String = "", gear: Dictionary = {}) -> void:
	var pulse := 0.5 + 0.5 * sin(t * 0.105)
	var swords := kind == "dual_swords"
	var width: float = {"dual_swords": 86.0, "batons": 96.0, "sword": 112.0,
		"steel_sword": 118.0, "spear": 233.0, "fans": 101.0, "cane": 120.0,
		"training_cane": 116.0, "short_bow": 125.0, "longbow": 179.0}.get(kind, 204.0)
	var piece_id := "practice_sword" if kind == "sword" else kind
	var pieces: Array = Weapon.FLOOR.get(piece_id, [])
	var finish := {"weapon": piece_id, "skin": gear.get("skin","")}
	# Shared spawns are neutral. A discarded item keeps the owner's finish and length.
	var staff_length := Weapon.BAMBOO_LENGTH
	if kind == "staff":
		staff_length = float(Weapon.WEAPON_LENGTHS.get(gear.get("weapon", ""), Weapon.LENGTH.get(owner_id, Weapon.BAMBOO_LENGTH)))
		width = staff_length + 19.0
	var tint := Color("a4eaff") if kind in ["dual_swords","steel_sword","spear"] else GOLD
	if kind == "fans":
		tint = Color("ff98bc")
	elif kind in ["short_bow","longbow"]:
		tint = JADE
	if left > 0:
		# A narrowing patch of light anticipates the landing. Nothing
		# resembling an interactable item is drawn until it can be picked up.
		var progress := 1.0 - float(left) / C.PICKUP_WARNING
		Atlas.draw(ci, "ring", at, Vector2(width * (1.35 - progress * 0.55), 14), Color(tint, progress * 0.8))
		Atlas.draw(ci, "shaft", at - Vector2(0, 27), Vector2(44, 67), Color(tint, progress * 0.54))
		for side: float in [-1.0, 1.0]:
			var x := width * 0.41 * (1.0 - progress)
			ci.draw_line(at + Vector2(side * (x + 7), -21), at + Vector2(side * x, -14), Color(tint, progress), 2.5, true)
		return
	Atlas.draw(ci, "shadow", at + Vector2(0, 1), Vector2(width * 1.12, 14), Color(T.INK, 0.94))
	Atlas.draw(ci, "glow", at - Vector2(0, 14), Vector2(width * 1.45, 75), Color(tint, 0.32 + pulse * 0.14))
	if swords:
		for side: float in [-1.0, 1.0]:
			var grip := at + Vector2(19 * side, -48)
			ci.draw_set_transform(grip, PI * 0.5 + side * 0.17)
			Weapon.draw_piece(ci, owner_id, -1.0, true, finish)
			ci.draw_set_transform(Vector2.ZERO)
			var base := at + Vector2(side * 11, 0)
			# Cover the buried tips with a narrow lip of the contact shadow.
			Atlas.draw(ci, "shadow", base + Vector2(0, 4), Vector2(31, 15), Color(T.INK, 0.98))
			ci.draw_line(base + Vector2(-8, 0), base + Vector2(8, 0), T.INK, 2.5, true)
			Atlas.draw(ci, "glint", grip + Vector2(-2, 14), Vector2.ONE * (13 + 19 * pulse), PAPER)
	elif not pieces.is_empty():
		# Every piece has exactly the same transform at pickup tick zero.
		for i in range(pieces.size()-1,-1,-1):
			var piece: Vector3 = pieces[i]
			ci.draw_set_transform(at + Vector2(piece.x,piece.y),piece.z)
			Weapon.draw_piece(ci, owner_id, -1.0, false, finish, i)
		ci.draw_set_transform(Vector2.ZERO)
		var shine := Vector2(width*0.39,-8)
		if kind in ["cane","training_cane"]:
			shine = Vector2(-45,-21)
		Atlas.draw(ci, "glint", at + shine, Vector2.ONE * (13 + 16 * pulse), PAPER)
	else:
		ci.draw_set_transform(at - Vector2(0, 4))
		Weapon.draw_piece(ci, "gavin" if owner_id.is_empty() else owner_id, -1.0, false, gear)
		ci.draw_set_transform(Vector2.ZERO)
		Atlas.draw(ci, "glint", at + Vector2(staff_length * 0.5 - 8.5, -6), Vector2.ONE * (15 + 18 * pulse), PAPER)
		Atlas.draw(ci, "glint", at + Vector2(8.5 - staff_length * 0.5, -6), Vector2.ONE * (29 - 16 * pulse), PAPER)
	for j in int(4 * density):
		var p := fposmod(j * 0.41 + t * 0.012, 1.0)
		var pos := at + Vector2(sin(j * 5.1) * width * 0.46, -6 - p * (68 if swords else 35))
		Atlas.draw(ci, "spark_dot", pos, Vector2.ONE * 7, Color(tint, sin(p * PI)))


static func bible(ci: Node2D, at: Vector2, t: float) -> void:
	ci.draw_set_transform(at + Vector2(0, -48.0 + sin(t * 0.075) * 2.0), -0.13, Vector2.ONE * 0.8)
	Atlas.draw(ci, "glow", Vector2.ZERO, Vector2.ONE * 98, Color(GOLD, 0.87))
	ci.draw_rect(Rect2(-16, -18, 32, 39), T.INK)
	ci.draw_rect(Rect2(-14, -16, 28, 35), GOLD)
	ci.draw_rect(Rect2(-12, -10, 24, 28), PAPER)
	ci.draw_rect(Rect2(-13, -16, 27, 31), LEATHER)
	ci.draw_rect(Rect2(-10, -14, 22, 27), GOLD, false, 1.3, true)
	ci.draw_rect(Rect2(-13, -14, 2, 27), Color("a75432"))
	ci.draw_rect(Rect2(-1, -10, 3.5, 19), PAPER)
	ci.draw_rect(Rect2(-6, -5, 14, 3.5), PAPER)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(3, 16), Vector2(9, 16), Vector2(9, 25), Vector2(6, 22), Vector2(3, 25)]), T.RED_HOT)
	Atlas.draw(ci, "glint", Vector2(14, -16), Vector2.ONE * (23 + sin(t * 0.09) * 10), PAPER)
	ci.draw_set_transform(Vector2.ZERO)


static func mumble(ci: Node2D, at: Vector2, age: float, facing: float, reduced: bool) -> void:
	var line := "mumble..." if age < 16 else ("mumble, mumble..." if age < 35 else "mumble mumble mumble...")
	var font := T.font(&"strong")
	var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var k := smoothstep(0.0, 5.0, age + 1.0) * (1.0 - smoothstep(57, 66, age))
	if k <= 0.01:
		return
	var rise := 0.0 if reduced else sin(age * 0.12) * 3.0
	ci.draw_set_transform(at + Vector2(42.0 * facing, -67.0 + rise), -0.032 * facing, Vector2.ONE * k * 0.8)
	for j in 2:
		var pt := Vector2((-20.0 - j * 10) * facing, 29 + j * 10)
		ci.draw_circle(pt, 8.0 - 2.3 * j, T.INK, true, -1, true)
		ci.draw_circle(pt, 6.0 - 2.3 * j, PAPER, true, -1, true)
	var half := w * 0.5
	ci.draw_line(Vector2(-half, 3), Vector2(half, 3), T.INK, 45, true)
	ci.draw_line(Vector2(-half, 0), Vector2(half, 0), PAPER, 41, true)
	for side: float in [-1.0, 1.0]:
		var p := Vector2(half * side, 0)
		ci.draw_circle(p + Vector2(0, 2), 23, T.INK, true, -1, true)
		ci.draw_circle(p, 20.5, PAPER, true, -1, true)
	ci.draw_line(Vector2(-half, 0), Vector2(half, 0), PAPER, 41, true)
	ci.draw_line(Vector2(-half, -21.5), Vector2(half, -21.5), T.INK, 2.2, true)
	ci.draw_string(font, Vector2(-half, 6), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, T.INK)
	ci.draw_set_transform(Vector2.ZERO)
