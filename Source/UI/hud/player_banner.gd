extends RefCounted
## The same catalog trim on the live name strip and the final score sheet.

const T = preload("res://UI/theme/ui_theme.gd")


static func item_for(gear: Dictionary) -> Dictionary:
	var id := str(gear.get("banner", ""))
	if id.is_empty():
		return {}
	var content := (Engine.get_main_loop() as SceneTree).root.get_node_or_null(^"Content")
	if content:
		for item: Dictionary in content.shop.get("items", []):
			if item.get("category") == "banner" and item.get("id") == id:
				return item
	return {}


static func draw(ci: CanvasItem, rect: Rect2, item: Dictionary) -> void:
	var id := str(item.get("id", ""))
	var accent := Color.from_string(str(item.get("color", "")), T.PAPER_MUTE)
	var ground := Color("121115")
	match id:
		"crimson": ground = accent.darkened(0.4)
		"midnight": ground = accent.darkened(0.51)
		"dragon": ground = Color("201919")
		"sunrise": ground = Color("61312e")
		"pine": ground = Color("103d34")
	ci.draw_rect(rect, ground)
	ci.draw_rect(Rect2(rect.position, Vector2(3, rect.size.y)), accent)
	var start := rect.position + Vector2(6, 2)
	var end := rect.end - Vector2(3, 2)
	var thread := Color(accent.lightened(0.27), 0.82)
	T.draw_stitch(ci, start, Vector2(end.x, start.y), thread, 1.3, 6, 4)
	T.draw_stitch(ci, Vector2(start.x, end.y), end, thread, 1.3, 6, 4)
	if id == "dragon":
		for corner: Vector2 in [rect.position, rect.end]:
			var sign_ := 1.0 if corner == rect.position else -1.0
			ci.draw_line(corner + Vector2(0, 12) * sign_, corner + Vector2(12, 0) * sign_, accent, 2, true)
		ci.draw_rect(Rect2(rect.end.x - 2, rect.position.y, 2, rect.size.y), accent)
