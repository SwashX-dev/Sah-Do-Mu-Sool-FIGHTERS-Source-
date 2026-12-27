extends Control
## Vertical red dobok patch with white Hangul. Marks the start of a section. Default text: 사도무술.

const T := preload("res://UI/theme/ui_theme.gd")

var text := "사도무술"
var glyph_px := 40
## Extra cloth above the text, for a patch that hangs from the top edge of the screen.
var hang := 0.0


static func make(px: int = 40, hangul: String = "사도무술", hang_px: float = 0.0) -> Control:
	var p: Control = (load("res://UI/widgets/hangul_patch.gd") as GDScript).new()
	p.set(&"text", hangul)
	p.set(&"glyph_px", px)
	p.set(&"hang", hang_px)
	p.custom_minimum_size = Vector2(px * 1.55, px * 1.12 * hangul.length() + px * 0.75 + hang_px)
	return p


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, custom_minimum_size)
	draw_rect(r, T.RED)
	T.draw_stitched_rect(self, r, Color(T.PAPER, 0.6), 5.0)
	var f := T.font(&"hangul")
	var y := hang + (r.size.y - hang) * 0.5 - glyph_px * 1.12 * text.length() * 0.5
	for i in text.length():
		var ch := text[i]
		var w := f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, glyph_px).x
		draw_string(f, Vector2((r.size.x - w) * 0.5, y + glyph_px * 0.92), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, glyph_px, T.PAPER)
		y += glyph_px * 1.12
