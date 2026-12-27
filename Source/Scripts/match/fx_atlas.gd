extends RefCounted
## Shared access to the painted effect atlas (Assets/VFX/fx.png, made by Tools/vfx/gen_vfx.py).

const TEX = preload("res://Assets/VFX/fx.png")

static var _reg: Dictionary = {}


static func texture() -> Texture2D:
	return TEX


static func region(name: String) -> Rect2:
	if _reg.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://Assets/VFX/fx.json"))
		if data is Dictionary:
			var regions: Dictionary = (data as Dictionary).get("regions", {})
			for k: String in regions:
				var r: Array = regions[k]
				_reg[k] = Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	return _reg.get(name, Rect2())


## Draws a region centred on the current draw transform.
static func draw(ci: CanvasItem, name: String, pos: Vector2, size: Vector2, col: Color) -> void:
	ci.draw_texture_rect_region(texture(), Rect2(pos - size * 0.5, size), region(name), col)
