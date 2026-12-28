extends Node2D
## A short portrait cut-in. Each slot has a fixed corner and row so overlapping casts
## cannot displace one another. Timing comes exclusively from the match snapshot.

const T = preload("res://UI/theme/ui_theme.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const LENGTH := 36.0
const COLORS := {
	"kyle": Color("ffd961"), "kaden": Color("69ddff"), "isaiah": Color("ff784d"),
	"logan": Color("daa6ff"), "gavin": Color("51ffad"), "noel": Color("e1e3ea"),
	"nolan": Color("ff8eae"), "mason": Color("ffe4a0"), "owen": Color("ffae66"), "jonathan": Color("a4d9ff"),
	"jovanni": Color("73caff"), "natalie": Color("c58eff"), "annemarie": Color("78e4ff"),
	"younggeorge": Color("ff895f"), "mastergeorge": Color("ff4355"),
}

var _icons: Array[Texture2D] = []
var _fighters: Array[Fighter] = []
var ages := PackedFloat32Array()
var reduced := false
var detail := 1.0


func setup(fighters: Array[Fighter]) -> void:
	_fighters = fighters
	ages.resize(fighters.size())
	ages.fill(-1.0)
	_icons.clear()
	for f in fighters:
		_icons.append(Bank.icon(f.char_id))
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


## Fixed rows cannot reorder when a second/fifth player casts. Leave a clear
## center lane and stable labels even with six simultaneous portrait cut-ins.
static func layout(screen: Vector2, slot: int, count: int) -> Dictionary:
	# Keep the third row in the upper third of the arena, clear of the outside fighters.
	var compact := 0.575 if count > 4 else (0.84 if count > 2 else 1.0)
	var scale_by := minf(screen.x / 1920.0, screen.y / 1080.0) * compact
	var side := 1.0 if slot % 2 == 0 else -1.0
	var edge := Vector2(0 if side > 0 else screen.x, (162.0 + 187.0 * (slot >> 1)) * scale_by)
	var size := Vector2(758, 178) * scale_by
	return {"side": side, "scale": scale_by, "edge": edge,
		"rect": Rect2(Vector2(0 if side > 0 else screen.x - size.x, edge.y - size.y * 0.5), size)}


func _draw() -> void:
	var screen := get_viewport_rect().size
	for i in ages.size():
		var t := ages[i]
		if t < 0.0 or t >= LENGTH:
			continue
		var f := _fighters[i]
		var col: Color = COLORS.get(f.ultimate_id, T.PAPER)
		var a := smoothstep(0.0, 5.0, t + 1.0) * (1.0 - smoothstep(LENGTH - 9.0, LENGTH, t))
		var place := layout(screen, i, _fighters.size())
		var side: float = place.side
		var scale_by: float = place.scale
		var edge: Vector2 = place.edge
		if not reduced:
			edge.x -= side * scale_by * (1.0 - a) * 275.0
		# Mirror the slash and face, keeping lettering upright.
		draw_set_transform(edge, -side * 0.036, Vector2(side, 1.0) * scale_by)
		var panel := PackedVector2Array([Vector2(-20, -75), Vector2(751, -75), Vector2(693, -42),
			Vector2(729, -46), Vector2(645, 42), Vector2(695, 35), Vector2(625, 76), Vector2(-20, 76)])
		draw_colored_polygon(panel, Color(T.INK, 0.91 * a))
		draw_colored_polygon(PackedVector2Array([Vector2(-12, -72), Vector2(263, -72), Vector2(184, 72), Vector2(-12, 72)]), Color(col, 0.82 * a))
		for j in int(12 * detail):
			var y := -68.0 + j * 11.5
			var x := fposmod(161.0 * j - (0.0 if reduced else t * 11.0), 457.0)
			Atlas.draw(self, "streak_1", Vector2(x, y), Vector2(110 + 17 * (j % 7), 1.8 + j % 4), Color(col, 0.33 * a))
		var icon := _icons[i]
		if icon:
			var k := 1.0 if reduced else 0.94 + t * 0.0045
			var size_px := icon.get_size()
			var crop := Rect2(0, size_px.y * (0.54 - 0.27 / k), size_px.x, size_px.y * 0.54 / k)
			var dest := Rect2(113.0 - 135.0 * k, -72, 270.0 * k, 144)
			draw_texture_rect_region(icon, dest, crop, Color(1, 1, 1, a))
		draw_line(Vector2(-5, -75), Vector2(756, -75), Color(col, a), 4.0, true)
		draw_line(Vector2(-5, 75), Vector2(627, 75), Color(col, a), 3.0, true)
		draw_line(Vector2(236, -64), Vector2(630, -64), Color(col, 0.52 * a), 1.0, true)
		draw_line(Vector2(190, 65), Vector2(529, 65), Color(col, 0.52 * a), 1.0, true)
		draw_set_transform(edge, -side * 0.036, Vector2.ONE * scale_by)
		var who := "P%d   /   %s" % [i + 1, f.display_name.to_upper()]
		_letter(who, T.font(&"display"), 29, 267, -22, side, Color(col, a))
		var source := f.def
		var content := get_node_or_null(^"/root/Content")
		if f.ultimate_id != f.char_id and content:
			source = content.call(&"character", f.ultimate_id)
		var title := str(source.get("ultimate", "")).to_upper()
		if f.ultimate_id == "nolan":
			title = "@#$%!"
		_letter(title, T.font(&"poster"), 48, 247, 40, side, Color(T.PAPER, a))
	draw_set_transform(Vector2.ZERO)


func _letter(title: String, font: Font, px: int, x: float, y: float, side: float, col: Color) -> void:
	var w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if w > 397.0:
		px = floori(px * 397.0 / w)
		w = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var pos := Vector2(x if side > 0.0 else -x - w, y)
	draw_string_outline(font, pos, title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 6, Color(T.INK, col.a))
	draw_string(font, pos, title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
