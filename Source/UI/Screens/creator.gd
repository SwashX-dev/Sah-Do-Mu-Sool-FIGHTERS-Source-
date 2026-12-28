extends "res://UI/widgets/screen.gd"
## Each slot keeps its own draft until the player explicitly saves it.

const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Cycler = preload("res://UI/widgets/cycler.gd")
const Field = preload("res://UI/widgets/text_field.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const Look = preload("res://Scripts/story/custom_look.gd")
const Shop = preload("res://Scripts/meta/shop_service.gd")
const Badge = preload("res://Scripts/meta/shop_badge.gd")
const PAGES := [
	["Body", ["base", "height_cm", "build", "proportions", "skin_tone"]],
	["Face & hair", ["face", "eyes", "eye_color", "brows", "hair", "hair_length", "hair_color", "accessory"]],
	["Uniform", ["outfit", "uniform", "primary", "secondary", "belt"]],
	["Techniques", ["moveset", "ultimate", "animation", "style", "attribute", "weapon", "skin"]],
	["Showcase", ["intro", "victory", "defeat", "effect", "trail", "knockout"]],
	["Profile", ["banner", "frame", "title", "icon"]],
]
const LABELS := {
	"base":"Base fighter", "height_cm":"Height", "build":"Build", "proportions":"Proportions",
	"skin_tone":"Skin tone", "face":"Face shape", "eyes":"Eyes", "eye_color":"Eye color",
	"brows":"Eyebrows", "hair":"Hairstyle", "hair_length":"Length", "hair_color":"Hair color",
	"accessory":"Accessory", "uniform":"Pattern", "primary":"Primary", "secondary":"Secondary",
	"belt":"Belt", "moveset":"Moveset", "ultimate":"Ultimate",
}
const GEAR := {
	"outfit": "Outfit", "weapon": "Weapon", "skin": "Weapon finish", "attribute":"Attribute",
	"animation": "Stance", "style": "Fighting style", "effect": "Cast effect", "victory": "Victory",
	"intro":"Intro", "defeat":"Defeat", "trail":"Trail", "knockout":"Knockout",
	"banner":"Banner", "frame":"Frame", "title":"Title", "icon":"Icon", "hair":"Hairstyle", "accessory":"Accessory",
}
const APPEARANCE := ["outfit", "skin", "hair", "accessory"]
const NOTES := [
	"Height and build change your size in battle. Moves and stars stay independent.",
	"Choose Close-up to inspect your face. Hair and accessories follow each pose.",
	"Layer a pattern and two dyes over your outfit. Natural keeps the original colors.",
	"Mix any moveset and ultimate. Your weapon appears when you collect a pickup.",
	"Preview entrances, finishes and cast effects. Trails appear when you swing a weapon.",
	"Equip a banner, frame, title and icon for your player card.",
]
const MODES := [
	["idle", "Stance"], ["detail", "Close-up"], ["run", "Run"], ["attack", "Attack"], ["weapon", "Weapon"],
	["ultimate", "Ultimate"], ["victory", "Victory"], ["intro", "Intro"], ["defeat", "Defeat"],
]
# Each readout uses the same base curve as Loadout.compile, before gear.
const EFFECTS := {
	"speed": ["run", "Run %d px/s"], "power": ["damage_pct", "Damage %d%%"],
	"jump": ["height", "Height %d px"], "agility": ["land_lag", "Land %d ticks"],
	"weight": ["mass", "Mass %d"], "defense": ["taken_pct", "Take %d%%"],
	"attack_speed": ["rate_pct", "Rate %d%%"], "recovery": ["ledge_reach", "Ledge %d px"],
	"knockback": ["launch_pct", "Launch %d%%"], "stamina": ["cost_pct", "Cost %d%%"],
	"reach": ["pct", "Range %d%%"],
}


class Choice:
	extends "res://UI/widgets/cycler.gd"
	var palette := {}

	func _ready() -> void:
		super()
		custom_minimum_size.y = 63

	func value_rect() -> Rect2:
		return Rect2(size.x * 0.34, 0, size.x * 0.66 - 4, size.y)

	func _draw_value(r: Rect2, col: Color) -> void:
		if options.is_empty():
			return
		var mid := r.size.y * 0.5
		var arrow := T.PAPER if has_focus() else T.PAPER_MUTE
		if options.size() > 1:
			draw_arrow(Vector2(r.position.x + 14, mid), -1, arrow if wrap or index > 0 else T.LINE)
			draw_arrow(Vector2(r.end.x - 14, mid), 1, arrow if wrap or index < options.size()-1 else T.LINE)
		var start := r.position.x + 32
		if palette.has(value()):
			draw_circle(Vector2(start + 13, mid), 13, T.PAPER_DIM, true, -1, true)
			draw_circle(Vector2(start + 13, mid), 11, Color(palette[value()]), true, -1, true)
			start += 32
		draw_text(options[index][1], Vector2(start, 0), r.end.x - start - 31, HORIZONTAL_ALIGNMENT_CENTER, col)


class StarRow:
	extends "res://UI/widgets/row.gd"
	const Stars = preload("res://UI/widgets/stars.gd")
	var rating := 4
	var effect := ""

	func _ready() -> void:
		super()
		custom_minimum_size.y = 49.0

	func _step(direction: int) -> void:
		value_changed.emit(rating + direction)

	func value_rect() -> Rect2:
		return Rect2(size.x * 0.31, 0, size.x * 0.39, size.y)

	func _draw() -> void:
		var r := value_rect()
		if has_focus():
			draw_rect(Rect2(Vector2.ZERO, size), T.INK_4)
			draw_rect(Rect2(0, 0, 5, size.y), T.RED)
		draw_line(Vector2(0, size.y - 1), Vector2(size.x, size.y - 1), T.LINE_SOFT)
		var col := T.PAPER if has_focus() else T.PAPER_DIM
		draw_text(label_text, Vector2(14, 0), r.position.x - 18, HORIZONTAL_ALIGNMENT_LEFT, col, &"small")
		draw_arrow(Vector2(r.position.x + 12, size.y * 0.5), -1, col if rating > 1 else T.LINE)
		draw_arrow(Vector2(r.end.x - 12, size.y * 0.5), 1, col if rating < 6 else T.LINE)
		var step := (r.size.x - 52.0) / 6.0
		for i in 6:
			var at := Vector2(r.position.x + 26 + (i + 0.5) * step, size.y * 0.5)
			Stars.star(self, at, minf(11.0, step * 0.43), (T.GOLD if rating == 6 else T.PAPER) if i < rating else Stars.EMPTY)
		draw_text(effect, Vector2(r.end.x + 4, 0), size.x - r.end.x - 12, HORIZONTAL_ALIGNMENT_RIGHT, T.GOLD, &"small")


var _index := 0
var _drafts := {}
var _originals := {}
var _saved := {}
var _shop := Shop.new()
var _section: Choice
var _groups: Array[Control] = []
var _buy: Button
var _note: Label
var _card: Control
var _locked := {}
var _from_select := false
var _returning := false
var _scroll: ScrollContainer
var _draft: Dictionary
var _slot_picker: Cycler
var _field: LineEdit
var _rows := {}
var _ratings := {}
var _preset: Cycler
var _remaining: Label
var _save: Button
var _store: Button
var _duplicate: Button
var _stage: Control
var _fighter: Fighter
var _attack_index := 0
var _mode: Cycler
var _caption: Label


func enter(args: Dictionary) -> void:
	_from_select = args.get("from", "") == "select"
	_returning = false
	_index = clampi(int(args.get("slot", Custom.active_slot())), 0, Custom.SLOT_COUNT - 1)
	_drafts.clear()
	_originals.clear()
	_saved.clear()
	for index in Custom.SLOT_COUNT:
		_saved[index] = Custom.slot(index)
	if _slot_picker == null:
		_build()
	_stage.process_mode = Node.PROCESS_MODE_INHERIT
	_open(_index)


func first_focus() -> Control:
	return _slot_picker


func handle_back() -> bool:
	if _returning:
		return false
	exit()
	return true


func exit() -> void:
	if _has_changes():
		if not await App.confirm("Discard changes?", "Your unsaved fighter edits will be lost.", "Discard", "Keep editing"):
			return
	_return()


func _return() -> void:
	if _from_select:
		_returning = true
		App.back()
	else:
		App.goto(&"story")


func _has_changes(except_slot := -1) -> bool:
	for i: int in _drafts:
		if i != except_slot and _drafts[i] != _originals.get(i, {}):
			return true
	return false


func leave() -> void:
	if _stage == null:
		return
	_stage.process_mode = Node.PROCESS_MODE_DISABLED
	_drafts.clear()


func _build() -> void:
	var top := header("My fighter")
	_slot_picker = Choice.new()
	_slot_picker.label_text = "Slot"
	_slot_picker.value_changed.connect(_open)
	_slot_picker.custom_minimum_size.x = 455
	top.add_child(_slot_picker)
	_duplicate = Btn.make("Duplicate", &"secondary", _copy_slot)
	top.add_child(_duplicate)
	_save = Btn.make("Save & return", &"primary", _save_and_return)
	top.add_child(_save)

	var columns := T.hbox(20)
	body(0, 162).add_child(columns)
	var portrait := T.vbox(12)
	var frame := Panel2.make(portrait, &"full", Vector2(24, 22))
	frame.custom_minimum_size.x = 438
	columns.add_child(frame)
	portrait.add_child(T.label("FIGHTER NAME", &"label", T.GOLD))
	_field = Field.make("Enter a name", Save.NAME_MAX)
	_field.text_changed.connect(_rename)
	_field.text_submitted.connect(func(_text: String) -> void: _section.grab_focus())
	portrait.add_child(_field)
	_stage = Control.new()
	_fighter = Fighter.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.clip_contents = true
	_stage.resized.connect(_place)
	_stage.draw.connect(_draw_stage)
	portrait.add_child(_stage)
	_fighter.preview_effects = false
	_fighter.animation_finished.connect(_next_attack)
	_stage.add_child(_fighter)
	_caption = T.label("", &"small", T.PAPER_DIM)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.clip_text = true
	portrait.add_child(_caption)
	_mode = Choice.new()
	_mode.label_text = "Preview"
	_mode.options = MODES
	_mode.value_changed.connect(_show_mode)
	portrait.add_child(_mode)
	var tools := T.hbox(8)
	tools.alignment = BoxContainer.ALIGNMENT_CENTER
	tools.add_child(Btn.make("Randomize", &"ghost", _randomize))
	tools.add_child(Btn.make("Reset look", &"ghost", _reset_look))
	portrait.add_child(tools)
	_store = Btn.make("Save slot", &"secondary", _store_current)
	portrait.add_child(_store)

	var kit := T.vbox(6)
	var panel := Panel2.make(kit, &"top", Vector2(16, 16))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(panel)
	_section = Choice.new()
	_section.label_text = "Edit"
	_section.value_changed.connect(_page)
	kit.add_child(_section)
	var options := T.vbox(0)
	_scroll = T.scroll(options)
	kit.add_child(_scroll)
	_note = T.paragraph(NOTES[0], 0, &"small")
	kit.add_child(_note)
	_buy = Btn.make("", &"secondary", _purchase)
	_buy.clip_text = true
	_buy.add_theme_font_size_override(&"font_size", 24)
	kit.add_child(_buy)
	var roster := []
	var ultimates := []
	for id: String in Content.character_ids():
		roster.append([id, Kit.char_name(id)])
		ultimates.append([id, str(Content.character(id).get("ultimate", Kit.char_name(id)))])
	for i in PAGES.size():
		_section.options.append([i, "%d / %d    %s" % [i + 1, PAGES.size(), PAGES[i][0]]])
		var group := T.vbox(0)
		group.visible = i == 0
		options.add_child(group)
		_groups.append(group)
		for key: String in PAGES[i][1]:
			var values := []
			match key:
				"base", "moveset": values = roster
				"ultimate": values = ultimates
				"height_cm":
					for cm in range(Look.MIN_CM, Look.MAX_CM + 1):
						values.append([cm, "%d cm" % cm])
				_:
					if key not in GEAR:
						values = _look_options(key)
			_add_option(group, key, LABELS.get(key, GEAR.get(key)), values)
	_card = Control.new()
	_card.custom_minimum_size.y = 134
	_card.draw.connect(_draw_card)
	_groups.back().add_child(_card)

	var stats := T.vbox(6)
	var sheet := Panel2.make(stats, &"top", Vector2(16, 16))
	sheet.custom_minimum_size.x = 630
	columns.add_child(sheet)
	var bar := T.hbox(10)
	bar.add_child(T.label("STARS", &"h3"))
	bar.add_child(T.grow())
	_remaining = T.label("", &"label", T.GOLD)
	bar.add_child(_remaining)
	stats.add_child(bar)
	var builds := [["", "Custom"]]
	for title: String in Custom.PRESETS:
		builds.append([title, title])
	_preset = Choice.new()
	_preset.label_text = "Preset"
	_preset.options = builds
	_preset.value_changed.connect(_apply_preset)
	stats.add_child(_preset)
	var list := T.vbox(0)
	stats.add_child(T.scroll(list))
	for stat: Array in Kit.STATS:
		var row := StarRow.new()
		row.label_text = stat[1]
		row.value_changed.connect(_adjust.bind(stat[0]))
		list.add_child(row)
		_ratings[stat[0]] = row
	stats.add_child(T.paragraph("Spend 44 stars. One stat can reach six.", 0, &"small"))
	footer([[&"nav", "Move"], [&"nav_h", "Change"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", exit]])


func _add_option(parent: Control, key: String, title: String, options: Array) -> void:
	var row := Choice.new()
	row.label_text = title
	row.options = options
	row.wrap = key != "height_cm"
	row.palette = Look.PALETTES.get(key, {})
	row.value_changed.connect(_choose.bind(key))
	_rows[key] = row
	parent.add_child(row)


func _open(index: int) -> void:
	_index = index
	if not _drafts.has(index):
		var data: Dictionary = _saved[index].duplicate(true)
		if data.is_empty():
			var base := str(Save.equipped().get("char", "noel"))
			if Content.character(base).is_empty():
				base = Content.character_ids()[0]
			var player := Save.username()
			data = Custom.validated({"name": "Student" if player.is_empty() else player, "base": base, "moveset": base, "ultimate": base,
				"stats": Custom.preset("Balanced Fighter"), "gear": Kit.gear_for(base)})
		_drafts[index] = data
		_originals[index] = data.duplicate(true)
	_draft = _drafts[index]
	_field.text = _draft.name
	_sync_slots()
	_refresh_look()
	_refresh_stats()


func _sync_slots() -> void:
	var options := []
	for i in Custom.SLOT_COUNT:
		var saved: Dictionary = _saved[i]
		var title := str(saved.get("name", "New fighter"))
		if _drafts.has(i) and _drafts[i] != _originals.get(i, {}):
			title = str(_drafts[i].name) + "  *"
		options.append([i, "%d / %d   %s" % [i + 1, Custom.SLOT_COUNT, title]])
	_slot_picker.options = options
	_slot_picker.select(_index)
	_duplicate.disabled = _free_slot() == -1


func _free_slot() -> int:
	for i in Custom.SLOT_COUNT:
		if i != _index and _saved[i].is_empty() and _drafts.get(i, {}) == _originals.get(i, {}):
			return i
	return -1


func _copy_slot() -> void:
	var target := _free_slot()
	if target < 0:
		return
	var copy := _draft.duplicate(true)
	copy.name = str(copy.name).left(Save.NAME_MAX - 2) + " " + str(target + 1)
	_drafts[target] = copy
	_originals[target] = {}
	_open(target)
	App.toast("Copied to slot %d. Save to keep this fighter." % (target + 1))


func _rename(value: String) -> void:
	_draft.name = value
	_card.queue_redraw()
	_sync_slots()
	_update_save()


func _page(index: int) -> void:
	for i in _groups.size():
		_groups[i].visible = i == index
	_scroll.scroll_vertical = 0
	_update_save()
	_show_mode("detail" if index == 1 else "idle")


func _look_options(key: String) -> Array:
	var options := []
	for id: String in Look.ids(key):
		options.append([id, "None" if id == "natural" and key == "accessory" else id.capitalize()])
	return options


func _gear_options(category: String) -> Array:
	var options := [["", "Signature" if category in ["outfit", "weapon"] else "Default"]]
	if category in ["hair", "accessory"]:
		options = _look_options(category)
	for item: Dictionary in _shop.items(category, _draft.base):
		if not _shop.eligible(category, item.id, _draft.base):
			continue
		var owns := _shop.owns(category, item.id, _draft.base)
		if not owns and int(item.price) == 0:
			continue
		options.append([item.id, str(item.name) + ("" if owns else "  •")])
	return options


func _refresh_look() -> void:
	for key: String in _rows:
		var row: Choice = _rows[key]
		if key in GEAR:
			row.options = _gear_options(key)
			row.index = 0
			row.select(_draft.gear.get(key, _draft.look.get(key, "")))
			if row.index == 0:
				_draft.gear.erase(key)
		elif key in _draft:
			row.select(_draft[key])
		else:
			row.select(_draft.look.get(key, "natural"))
	_draft.width_pct = Look.width_pct(_draft.look)
	_show_mode("detail" if _section.index == 1 else "idle")
	_update_save()


func _choose(value: Variant, key: String) -> void:
	if key in ["base", "height_cm", "moveset", "ultimate"]:
		_draft[key] = value
	elif key in GEAR and (key not in ["hair", "accessory"] or value not in Look.OPTIONS[key]):
		_draft.look.erase(key)
		if value == "":
			_draft.gear.erase(key)
		else:
			_draft.gear[key] = value
	else:
		_draft.gear.erase(key)
		if value == "natural":
			_draft.look.erase(key)
		else:
			_draft.look[key] = value
	_draft.width_pct = Look.width_pct(_draft.look)
	match key:
		"base": _refresh_look()
		"moveset": _show_mode("attack")
		"ultimate", "effect": _show_mode("ultimate")
		"skin", "weapon", "trail": _show_mode("weapon")
		"victory", "intro", "defeat": _show_mode(key)
		_: _show_mode("detail" if key in PAGES[1][1] else "idle")
	_sync_slots()
	_update_save()


func _randomize() -> void:
	# Preserve the technique, stats and weapon. A random look never costs coins.
	_draft.height_cm = randi_range(Look.MIN_CM, Look.MAX_CM)
	_draft.look = {}
	for key: String in Look.OPTIONS.keys() + Look.PALETTES.keys():
		var selected: String = Look.ids(key).pick_random()
		if selected != "natural":
			_draft.look[key] = selected
	for key: String in APPEARANCE:
		_draft.gear.erase(key)
		var owned := [""]
		for item: Dictionary in _shop.items(key, _draft.base):
			if _shop.owns(key, item.id, _draft.base):
				owned.append(item.id)
		var id: String = owned.pick_random()
		if not id.is_empty():
			_draft.gear[key] = id
			_draft.look.erase(key)
	_refresh_look()
	_sync_slots()


func _reset_look() -> void:
	var saved: Dictionary = _originals[_index]
	_draft.base = saved.get("base", _draft.base)
	_draft.height_cm = saved.get("height_cm", int(Content.character(_draft.base).height_cm))
	_draft.look = saved.get("look", {}).duplicate()
	var gear: Dictionary = saved.get("gear", {})
	for key: String in APPEARANCE:
		_draft.gear.erase(key)
		if gear.has(key):
			_draft.gear[key] = gear[key]
	_refresh_look()
	_sync_slots()


func _show_mode(mode: String) -> void:
	_mode.select(mode)
	_card.queue_redraw()
	var id: String = _draft.base
	if _fighter.char_id != id:
		_fighter.setup(id, "standard")
	_fighter.play("idle")
	_fighter.set_gear(_draft.gear)
	_fighter.set_custom(_draft)
	_caption.text = "%s   /   %d cm" % [Kit.char_name(id), int(_fighter.height)]
	match mode:
		"ultimate":
			_caption.text = "%s   /   %s" % [Kit.char_name(_draft.ultimate), Content.character(_draft.ultimate).ultimate]
			_fighter.preview_ultimate(_draft.ultimate)
		"weapon":
			var item := Custom.Loadout.weapon_for(id, _draft.gear, true, Content.weapons, _draft.moveset, true)
			_fighter.weapon.set_loadout(item.id)
			_caption.text = Kit.gear_name("weapon", item.id, _draft.moveset)
			_fighter.preview_weapon()
		"attack":
			_caption.text = Kit.char_name(_draft.moveset) + "   /   Moveset preview"
			_fighter.def = Content.character(id).duplicate()
			_fighter.def["moves"] = Content.character(_draft.moveset).moves
			_attack_index = 0
			_next_attack("")
		"detail": _fighter.play("idle")
		_: _fighter.play(mode)
	var still := Kit.reduced_motion()
	_fighter.set_process(not still)
	_fighter.call("_process", (0.48 if mode == "ultimate" else 0.11) if still else 0.0)
	_place()


func _next_attack(_finished: String) -> void:
	if _mode.value() != "attack":
		return
	var sequence: Array = Content.character(_draft.moveset).combo
	if sequence.is_empty():
		return
	_fighter.play_move(str(sequence[_attack_index]))
	_attack_index = (_attack_index + 1) % sequence.size()


func _place() -> void:
	if _mode == null or _draft.is_empty():
		return
	var mode: String = _mode.value()
	var wide := mode in ["weapon", "attack", "ultimate", "run"]
	var factor := minf(_stage.size.x / (326.0 if wide else 198.0), _stage.size.y / 223.0)
	var anchor := Vector2(_stage.size.x * (0.42 if wide else 0.5), _stage.size.y - 25)
	if mode == "detail":
		factor = minf(_stage.size.x / 83.0, _stage.size.y / 85.0) * 175.0 / _fighter.height
		var eye := _fighter._custom_look.eye_position(_fighter)
		anchor = _stage.size * Vector2(0.54, 0.42) - eye * factor
	_fighter.scale = Vector2.ONE * maxf(0.1, factor)
	_fighter.position = anchor
	_fighter.floor_y = anchor.y
	_stage.queue_redraw()


func _draw_card() -> void:
	if _draft.is_empty():
		return
	var panel := Rect2(Vector2(12, 18), _card.size - Vector2(24, 24))
	_card.draw_rect(panel, T.INK_4)
	var color := Badge.banner(_draft.gear.get("banner", ""))
	if color.a > 0:
		_card.draw_rect(panel, Color(color, 0.28))
		_card.draw_rect(Rect2(panel.position, Vector2(6, panel.size.y)), color)
	var f := T.font(&"display")
	var px := Kit.fit_px(f, _draft.name, 34, panel.size.x * 0.7)
	_card.draw_string(f, panel.position + Vector2(0, 56), _draft.name, HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, px, T.PAPER)
	Badge.draw(_card, panel, _draft.gear, T.font(&"strong"))


func _draw_stage() -> void:
	if _mode == null:
		return
	var s := _stage.size
	var mid := s * Vector2(0.5, 0.46)
	_stage.draw_rect(Rect2(Vector2.ZERO, s), Color(T.INK, 0.60))
	for i in range(18, 0, -1):
		_stage.draw_circle(mid, minf(s.x, s.y) * i * 0.032, Color(T.GOLD, 0.012), true, -1, true)
	if _mode.value() == "detail":
		return
	var floor_at := s.y - 25.0
	_stage.draw_line(Vector2(8, floor_at), Vector2(s.x - 8, floor_at), T.LINE, 2)
	if _mode.value() == "idle":
		for cm in range(10, 201, 10):
			var y := floor_at - cm * _fighter.scale.y
			var major := cm % 50 == 0
			_stage.draw_line(Vector2(9, y), Vector2(26 if major else 18, y), T.PAPER_MUTE if major else T.LINE, 1)
			if major:
				_stage.draw_string(T.font(&"num"), Vector2(30, y + 6), str(cm), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, T.PAPER_MUTE)
		var marker := floor_at - _fighter.height * _fighter.scale.y
		_stage.draw_line(Vector2(9, marker), Vector2(23, marker), T.GOLD, 3)


func _apply_preset(title: String) -> void:
	if title.is_empty():
		return
	_draft.stats = Custom.preset(title)
	_refresh_stats()
	_sync_slots()


func _adjust(value: int, key: String) -> void:
	if value < 1 or value > 6:
		return
	var stats: Dictionary = _draft.stats.duplicate()
	stats[key] = value
	if not Custom.valid_stats(stats, false):
		App.toast("Free a star first." if Custom.remaining(stats) < 0 else "Only one stat can have six stars.")
		return
	_draft.stats = stats
	AudioDirector.play_ui(&"move")
	_refresh_stats()
	_sync_slots()


func _refresh_stats() -> void:
	_preset.select("")
	for title: String in Custom.PRESETS:
		if Custom.preset(title) == _draft.stats:
			_preset.select(title)
			break
	for key: String in _ratings:
		var row: StarRow = _ratings[key]
		row.rating = _draft.stats[key]
		var effect: Array = EFFECTS[key]
		row.effect = str(effect[1]) % int(Content.curves[key][effect[0]][row.rating - 1])
		row.queue_redraw()
	_remaining.text = "%d / %d remaining" % [Custom.remaining(_draft.stats), Custom.BUDGET]
	_update_save()


func _update_save() -> void:
	_locked = {}
	for key: String in _draft.gear:
		var id: String = _draft.gear[key]
		if not _shop.owns(key, id, _draft.base):
			_locked = _shop.item(key, id)
			break
	_buy.visible = not _locked.is_empty()
	if _buy.visible:
		_note.text = "Preview only. You have %s coins. Buy this item or change your selection to save." % Kit.comma(_shop.coins())
		_buy.text = "Buy %s   /   %s coins" % [_locked.name, Kit.comma(_locked.price)]
	else:
		_note.text = NOTES[_section.index]
	_save.disabled = _buy.visible or Save.clean_username(_draft.name).is_empty() or not Custom.valid_stats(_draft.stats)
	_store.disabled = _save.disabled


func _purchase() -> void:
	if _locked.is_empty():
		return
	var item := _locked
	var prompt := "Spend %s coins on %s? You have %s coins. Purchases stay in your collection even if you discard this draft." % [
		Kit.comma(item.price), item.name, Kit.comma(_shop.coins())]
	if not await App.confirm("Buy this item?", prompt, "Buy", "Cancel"):
		return
	var result := _shop.purchase(item.category, item.id, _shop.new_transaction_id(), _draft.base)
	if result.ok:
		App.toast("Unlocked " + str(item.name))
		_refresh_look()
		_section.grab_focus()
	else:
		App.toast("Not enough coins." if result.get("error") == "coins" else "Could not complete purchase.", &"error")


func _store_current() -> bool:
	if _save.disabled or not Custom.save_slot(_index, _draft):
		App.toast("Could not save this fighter. Your draft is still here.", &"error")
		return false
	_saved[_index] = Custom.slot(_index)
	_originals[_index] = _saved[_index].duplicate(true)
	_draft = _saved[_index].duplicate(true)
	_drafts[_index] = _draft
	_field.text = _draft.name
	_sync_slots()
	App.toast("Saved %s in slot %d." % [_draft.name, _index + 1])
	return true


func _save_and_return() -> void:
	if _has_changes(_index):
		if not await App.confirm("Save this slot only?", "Other slots have unsaved edits. Leaving will discard them.", "Save & return", "Keep editing"):
			return
	if _store_current():
		_return()
