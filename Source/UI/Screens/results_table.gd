extends Control
## Six-column score sheet, with each fighter's match-time banner above their statistics.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Data = preload("res://UI/Screens/results_data.gd")
const Banner = preload("res://UI/hud/player_banner.gd")
const Badge = preload("res://Scripts/meta/shop_badge.gd")
const ROWS_PER_PAGE := 7

var data: Data
var page := 0
var tabs: Array[String] = []
var _pages: Array[Dictionary] = []
var elapsed := 0.0
var _banners: Array[Dictionary] = []
var _names: PackedStringArray = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	resized.connect(queue_redraw)


func setup(model: Data) -> void:
	data = model
	page = 0
	tabs.clear()
	_pages.clear()
	if not data.leaders.is_empty():
		tabs.append("Highlights")
		_pages.append({"rows": Data.HIGHLIGHTS, "highlights": true})
	tabs.append_array(["Match stats", "Techniques"])
	for rows: Array in Data.PAGES:
		_pages.append({"rows": rows})
	_add_pages("Progress", data.progress)
	var unlocks: Array[Dictionary] = []
	var item_names := {}
	if not data.cosmetics.is_empty():
		for item: Dictionary in Content.shop.get("items", []):
			item_names["%s:%s" % [item.category, item.id]] = item.name
	for reward in data.cosmetics:
		var key := "%s:%s" % [reward.category, reward.id]
		unlocks.append({"type": str(reward.category).capitalize(),
			"name": item_names.get(key, reward.get("name", str(reward.id).capitalize())), "value": "New", "new": true})
	_add_pages("Unlocks (%d)" % unlocks.size(), unlocks)
	_names.clear()
	_banners.clear()
	for p in data.players:
		_names.append(str(p.get("custom", {}).get("name", Kit.char_name(str(p.char)))))
		_banners.append(Banner.item_for(p.gear))
	queue_redraw()


func _add_pages(title: String, entries: Array[Dictionary]) -> void:
	for start in range(0, entries.size(), ROWS_PER_PAGE):
		tabs.append(title if start == 0 else "+%d" % mini(ROWS_PER_PAGE, entries.size() - start))
		_pages.append({"details": entries.slice(start, start + ROWS_PER_PAGE)})


func select_page(index: int) -> void:
	page = posmod(index, maxi(1, _pages.size()))
	# Changing pages is immediate; the opening count-up only runs once.
	elapsed = 2.0
	queue_redraw()


func metrics() -> Dictionary:
	var label_w := clampf(size.x * 0.21, 180.0, 280.0)
	var head_h := clampf(size.y * 0.33, 100.0, 156.0)
	var columns := maxi(1, data.players.size() if data != null else 0)
	return {"label": label_w, "column": maxf(1.0, (size.x - label_w) / float(columns)),
		"header": head_h, "row": maxf(1.0, (size.y - head_h) / 6.0)}


func column_rect(slot: int) -> Rect2:
	var m := metrics()
	return Rect2(float(m.label) + float(slot) * float(m.column), 0, float(m.column), size.y)


func _process(delta: float) -> void:
	if elapsed < 1.8:
		elapsed += delta
		queue_redraw()


func _draw() -> void:
	if data == null or size.x < 1.0 or size.y < 1.0:
		return
	if _pages[page].has("details"):
		_draw_details(_pages[page].details)
		return
	if data.players.is_empty():
		_text(T.font(&"body"), "No statistics recorded", Rect2(Vector2.ZERO, size), T.fs(&"body"), T.PAPER_MUTE)
		return
	var m := metrics()
	var head_h := float(m.header)
	var row_h := float(m.row)
	for i in data.players.size():
		var r := column_rect(i)
		draw_rect(r, Color(T.RED_DEEP, 0.28) if data.is_winner(i) else Color(T.INK_2, 0.72))
		_header(i, Rect2(r.position, Vector2(r.size.x, head_h)))
	T.draw_double(self, Vector2(0, head_h - 4.0), Vector2(size.x, head_h - 4.0), T.LINE, -5.0)
	var rows: Array = _pages[page].rows
	var highlights: bool = _pages[page].get("highlights", false)
	for index in rows.size():
		var row: Array = rows[index]
		var key := str(row[0])
		var y := head_h + float(index) * row_h
		var progress := 1.0 if Kit.reduced_motion() else clampf((elapsed - 0.15 - float(index) * 0.07) / 0.35, 0.0, 1.0)
		var text_rect := Rect2(4, y, float(m.label) - 16.0, row_h)
		_text(T.style_font(&"label"), str(row[1]), text_rect, T.fs(&"label"), Color(T.PAPER_DIM, progress), false)
		draw_line(Vector2(0, y + row_h), Vector2(size.x, y + row_h), T.LINE_SOFT)
		var best := float(data.leaders.get(key, 0.0))
		if not highlights:
			for p in data.players:
				best = maxf(best, Data.stat(p, key))
		for slot in data.players.size():
			var p := data.players[slot]
			var lead := Data.stat(p, key) == best and best > 0.0 and key not in ["falls", "damage_taken"]
			var r := column_rect(slot)
			if highlights and lead:
				draw_rect(Rect2(r.position.x + 2, y + 1, r.size.x - 4, row_h - 2), Color(T.GOLD, 0.15 * progress))
			var color := T.PAPER if lead else T.PAPER_DIM
			if highlights:
				color = T.GOLD if lead else T.PAPER_MUTE
			_text(T.font(&"num"), Data.stat_text(p, key, progress), Rect2(r.position.x + 8, y, r.size.x - 16, row_h),
				T.fs(&"num"), Color(color, progress))
	if rows.size() == 5:
		var note := "Gold marks the leaders. Recoveries count returns from offstage. Dodges count attacks evaded." if highlights else "A successful combo lands two or more uninterrupted hits."
		_text(T.font(&"body"), note,
			Rect2(4, head_h + row_h * 5.0, size.x - 8, row_h), T.fs(&"small"), T.PAPER_MUTE, false)


func _draw_details(entries: Array) -> void:
	var h := minf(size.y / entries.size(), 86.0)
	for i in entries.size():
		var entry: Dictionary = entries[i]
		var color := T.GOLD if entry.get("new", false) else T.PAPER
		var y := i * h
		draw_rect(Rect2(0, y, size.x, h - 2), Color(T.INK_3, 0.82))
		draw_rect(Rect2(0, y, 5, h - 2), color if entry.get("new", false) else T.RED)
		_text(T.font(&"body"), entry.type, Rect2(18, y, size.x * 0.25 - 24, h), T.fs(&"small"), T.PAPER_DIM, false)
		_text(T.font(&"display"), entry.name, Rect2(size.x * 0.25, y, size.x * 0.49, h), T.fs(&"h3"), color, false)
		_text(T.font(&"strong"), entry.value, Rect2(size.x * 0.75, y, size.x * 0.24, h), T.fs(&"label"), color)
		if entry.has("ratio"):
			var bar := Rect2(size.x * 0.25, y + h - 6, size.x * 0.48, 3)
			draw_rect(bar, T.LINE)
			bar.size.x *= clampf(float(entry.ratio), 0.0, 1.0)
			draw_rect(bar, T.GOLD)


func _header(slot: int, rect: Rect2) -> void:
	var p := data.players[slot]
	var team := int(p.team)
	var tint := T.player_color(team - 1 if team > 0 else slot)
	# Old settings implementations have four colors. Labels always preserve slot identity.
	if team == 0 and slot >= 4 and tint == T.player_color(slot % 4):
		tint = Color("b382df") if slot == 4 else Color("48c3bd")
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 4)), tint)
	var banner := Rect2(rect.position + Vector2(4, 9), Vector2(rect.size.x - 8, rect.size.y * 0.48))
	var item := banner_item(slot)
	if item.is_empty():
		draw_rect(banner, T.INK_3)
	else:
		Banner.draw(self, banner, item)
	var text := Rect2(banner.position + Vector2(9, 1), Vector2(banner.size.x - 18, banner.size.y * 0.55))
	var line := banner.size.y
	if not str(p.gear.get("title", "")).is_empty():
		line -= clampf(line * 0.20, 14, 25)
	if not str(p.gear.get("icon", "")).is_empty():
		text.position.x += 32
		text.size.x -= 32
	text.size.y = line * 0.55
	_text(T.font(&"display"), str(p.name), text, T.scaled(32), T.PAPER)
	text.position.y += line * 0.52
	text.size.y = line * 0.42
	_text(T.font(&"body"), _names[slot], text, T.fs(&"small"), T.PAPER_DIM)
	Badge.draw(self, banner, p.gear, T.font(&"body"))
	var identity := "P%d" % (slot + 1)
	if team > 0:
		identity += " · TEAM %d" % team
	if p.kind == "cpu":
		identity += " · CPU"
	elif slot == data.local_slot and data.mode != "local":
		identity += " · YOU"
	_text(T.font(&"display"), identity, Rect2(rect.position.x + 7, banner.end.y + 1, rect.size.x - 14, rect.size.y * 0.165), T.scaled(22), tint)
	var badges := PackedStringArray()
	if data.is_winner(slot):
		badges.append("WINNER")
	if slot in data.mvps:
		badges.append("MVP" if data.mvps.size() == 1 else "CO-MVP")
	_text(T.font(&"display"), " · ".join(badges), Rect2(rect.position.x + 7, rect.end.y - rect.size.y * 0.275, rect.size.x - 14, rect.size.y * 0.17),
		T.scaled(23), T.GOLD if slot in data.mvps else T.PAPER)


func banner_item(slot: int) -> Dictionary:
	return _banners[slot] if slot >= 0 and slot < _banners.size() else {}


func _get_tooltip(at: Vector2) -> String:
	if data == null or _pages[page].has("details"):
		return ""
	for i in data.players.size():
		if column_rect(i).has_point(at) and at.y < float(metrics().header):
			var text := "%s · %s" % [data.players[i].name, _names[i]]
			var item := banner_item(i)
			if not item.is_empty():
				text += "\nEquipped banner: " + str(item.get("name", ""))
			if i in data.mvps:
				text += "\n" + Data.MVP_RULE
			return text
	return ""


func _text(font: Font, text: String, rect: Rect2, font_size: int, color: Color, centered := true) -> void:
	if text.is_empty() or rect.size.x < 1.0 or rect.size.y < 1.0:
		return
	var px := mini(font_size, floori(rect.size.y * 0.87 * float(font_size) / font.get_height(font_size)))
	px = maxi(12, mini(px, maxi(18, Kit.fit_px(font, text, px, rect.size.x))))
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > rect.size.x:
		while text.length() > 1 and font.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > rect.size.x:
			text = text.left(-1)
		text += "…"
	var baseline := rect.position.y + (rect.size.y + font.get_ascent(px) - font.get_descent(px)) * 0.5
	var x := rect.position.x
	if centered:
		x += (rect.size.x - font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x) * 0.5
	draw_string(font, Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x, px, color)
