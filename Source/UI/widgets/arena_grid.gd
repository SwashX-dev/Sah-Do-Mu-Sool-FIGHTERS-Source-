extends VBoxContainer
## Arenas to look through, with filters and favorites. The arena vote and the map pool editor use it.
## var g := Grid.new(); g.setup(ids, 4); g.picked.connect(..)

const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const Tile := preload("res://UI/widgets/arena_tile.gd")
const Book := preload("res://Scripts/meta/arena_book.gd")
const Catalog := preload("res://Scripts/match/arena_catalog.gd")

signal picked(id: String)
signal looked_at(id: String)

const GAP := 14
## Few arenas need no filters.
const FILTERS_FROM := 7
## Key, caption, [[value, text], ..]. The first value shows everything.
const FILTERS := [
	["show", "Show", [["all", "All"], ["favorites", "Favorites"], ["competitive", "Competitive"], ["new", "New"], ["recent", "Played recently"], ["fresh", "Not played recently"]]],
	["size", "Size", [["", "Any"], ["small", "Small"], ["medium", "Medium"], ["large", "Large"]]],
	["environment", "Setting", [["", "Any"], ["nature", "Nature"], ["mountain", "Mountain"], ["indoor", "Indoor"], ["stadium", "Stadium"], ["urban", "City"], ["fantasy", "Fantasy"]]],
	["players", "Players", [[0, "Any"], [2, "Best for 2"], [4, "Best for 4"], [6, "Best for 6"]]],
	["complexity", "Platforms", [["", "Any"], ["flat", "None"], ["simple", "Few"], ["complex", "Many"]]],
]

var ids: Array = []
## Arenas played last, newest first. A room gives its own list, otherwise it is the player's.
var recent: Array = []
var _tiles := {}
var _info := {}
var _choice := {}
var _buttons := {}
var _filters: HFlowContainer
var _grid: GridContainer
var _scroll: ScrollContainer
var _empty: Label


func setup(arenas: Array, columns: int, tile_height: float = 196.0) -> void:
	ids = arenas
	add_theme_constant_override(&"separation", 14)
	recent = Book.recent(Save)
	_filters = HFlowContainer.new()
	_filters.add_theme_constant_override(&"h_separation", 10)
	_filters.add_theme_constant_override(&"v_separation", 8)
	_filters.visible = ids.size() >= FILTERS_FROM
	add_child(_filters)
	for f: Array in FILTERS:
		_choice[f[0]] = 0
		var b := Btn.make("", &"secondary", step_filter.bind(f[0], 1))
		b.set(&"press_sound", &"move")
		b.add_theme_font_size_override(&"font_size", T.scaled(23))
		for box: StringName in [&"normal", &"hover", &"pressed"]:
			b.add_theme_stylebox_override(box, T.outlined(T.INK_4 if box == &"hover" else T.INK_3, T.LINE, 2, 14, 8))
		_buttons[f[0]] = b
		_filters.add_child(b)
	_grid = GridContainer.new()
	_grid.columns = columns
	_grid.add_theme_constant_override(&"h_separation", GAP)
	_grid.add_theme_constant_override(&"v_separation", GAP)
	var favorites := Book.favorites(Save)
	for id: String in ids:
		_info[id] = Book.info(Content, id)
		var tile := Tile.new()
		tile.setup(id, name_of(id), tile_height)
		tile.favorite = id in favorites
		tile.pressed.connect(func() -> void: picked.emit(id))
		tile.focus_entered.connect(func() -> void: looked_at.emit(id))
		tile.star_pressed.connect(toggle_favorite.bind(id))
		_tiles[id] = tile
		_grid.add_child(tile)
	_empty = T.label("No arena matches these filters.", &"body", T.PAPER_DIM)
	var inside := T.vbox(0)
	inside.add_child(_empty)
	inside.add_child(_grid)
	_scroll = T.scroll(inside)
	add_child(_scroll)
	_apply()


func _ready() -> void:
	# The filters are low, whatever the usual height of a button is.
	for b: Button in _buttons.values():
		b.custom_minimum_size.y = 50.0


static func name_of(id: String) -> String:
	return str(Content.arena(id).get("name", id.capitalize()))


## "Large  /  City  /  Best for 6 players  /  Few platforms  /  Competitive"
static func facts(id: String) -> String:
	var i := Book.info(Content, id)
	var parts := PackedStringArray()
	for f: Array in FILTERS.slice(1):
		for o: Array in f[2]:
			if str(o[0]) != str(i[f[0]]):
				continue
			match f[0]:
				"players": parts.append("%s players" % o[1])
				"complexity": parts.append("No platforms" if o[1] == "None" else "%s platforms" % o[1])
				_: parts.append(o[1])
	if i.competitive:
		parts.append("Competitive")
	if i.new:
		parts.append("New")
	return "  /  ".join(parts)


func tile(id: String) -> Tile:
	return _tiles.get(id)


func shown() -> Array:
	return ids.filter(func(id: String) -> bool: return (_tiles[id] as Control).visible)


## The arena under the focus, or "".
func focused() -> String:
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return (f as Tile).id if f is Tile and _tiles.get((f as Tile).id) == f else ""


func first_focus() -> Control:
	var now := shown()
	return _tiles[now[0]] if not now.is_empty() else _buttons.show


func step_filter(key: String, dir: int) -> void:
	for f: Array in FILTERS:
		if f[0] == key:
			set_filter(key, f[2][posmod(_choice[key] + dir, f[2].size())][0])


func set_filter(key: String, value: Variant) -> void:
	for f: Array in FILTERS:
		for i in f[2].size():
			if f[0] == key and str(f[2][i][0]) == str(value):
				_choice[key] = i
	var had := focused()
	_apply()
	_scroll.scroll_vertical = 0
	if had != "" and not (_tiles[had] as Control).visible:
		first_focus().grab_focus()


func _apply() -> void:
	var favorites := Book.favorites(Save)
	var want := {}
	for f: Array in FILTERS:
		var o: Array = f[2][_choice[f[0]]]
		want[f[0]] = o[0]
		_buttons[f[0]].text = "%s: %s" % [f[1], o[1]]
		_buttons[f[0]].add_theme_color_override(&"font_color", T.PAPER if _choice[f[0]] > 0 else T.PAPER_DIM)
	for id: String in ids:
		var i: Dictionary = _info[id]
		var fits := true
		match want.show:
			"favorites": fits = id in favorites
			"competitive": fits = i.competitive
			"new": fits = i.new
			"recent": fits = id in recent
			"fresh": fits = id not in recent
		for key: String in ["size", "environment", "players", "complexity"]:
			fits = fits and (_choice[key] == 0 or i[key] == want[key])
		(_tiles[id] as Control).visible = fits
	_empty.visible = shown().is_empty()


func toggle_favorite(id: String) -> void:
	if not _tiles.has(id):
		return
	if not Book.toggle_favorite(Save, id):
		App.toast("The favorite could not be saved.", &"error")
		return
	AudioDirector.play_ui(&"confirm")
	tile(id).favorite = id in Book.favorites(Save)


func lock() -> void:
	for t: Button in _tiles.values() + _buttons.values():
		t.disabled = true
		t.focus_mode = Control.FOCUS_NONE


## One picture per frame, the ones on the screen first.
func _process(_delta: float) -> void:
	var next: Tile = null
	var view := _scroll.get_global_rect()
	for id: String in ids:
		var t: Tile = _tiles[id]
		if t.picture != null or t.has_meta(&"no_picture"):
			continue
		if t.visible and view.intersects(t.get_global_rect()):
			next = t
			break
		if next == null:
			next = t
	if next == null:
		set_process(false)
		return
	next.picture = Catalog.thumbnail(Content, next.id)
	if next.picture == null:
		next.set_meta(&"no_picture", true)


func _unhandled_input(e: InputEvent) -> void:
	if not is_visible_in_tree() or App._busy:
		return
	var dir := int(e.is_action_pressed(&"menu_tab_next")) - int(e.is_action_pressed(&"menu_tab_prev"))
	if dir != 0 and _filters.visible and not (_buttons.show as Button).disabled:
		get_viewport().set_input_as_handled()
		AudioDirector.play_ui(&"move")
		step_filter("show", dir)
	elif e.is_action_pressed(&"menu_extra") and focused() != "":
		get_viewport().set_input_as_handled()
		toggle_favorite(focused())
