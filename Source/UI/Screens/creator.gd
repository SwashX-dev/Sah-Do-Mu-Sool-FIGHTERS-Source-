extends "res://UI/widgets/screen.gd"
## Each slot keeps its own draft until the player explicitly saves it.

const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Cycler = preload("res://UI/widgets/cycler.gd")
# The router loads this script on a worker. Let the main thread resolve the
# fighter's shader tree once, when the first preview is actually mounted.
const FIGHTER_VIEW := "res://Scripts/match/fighter_view.gd"
const Portrait = preload("res://Scripts/match/custom_portrait.gd")
const Look = preload("res://Scripts/story/custom_look.gd")
const Shop = preload("res://Scripts/meta/shop_service.gd")
const Badge = preload("res://Scripts/meta/shop_badge.gd")
const Tools = preload("res://UI/Screens/creator_tools.gd")
const Drawer = preload("res://UI/Screens/creator_drawer.gd")
const Practice = preload("res://UI/Screens/creator_practice.gd")
const Modal = preload("res://UI/widgets/modal.gd")
const PAGES := [
	["Body", ["base", "height_cm", "build", "proportions", "skin_tone"]],
	["Face & hair", ["face", "eyes", "eye_color", "brows", "hair", "hair_length", "hair_color", "accessory"]],
	["Uniform", ["outfit", "uniform", "primary", "secondary", "belt", "badge"]],
	["Techniques", ["moveset", "ultimate", "animation", "style", "attribute", "weapon", "skin"]],
	["Showcase", ["intro", "victory", "defeat", "effect", "trail", "knockout"]],
	["Profile", ["banner", "frame", "title", "icon", "nameplate"]],
]
const ORIGINAL_PAGES := [
	["General", ["body", "height_cm", "build", "stance", "hand"]],
	["Skin & face", ["skin_tone", "face", "jaw", "eyes", "eye_color", "nose", "mouth", "freckles", "detail", "beard"]],
	["Hair & brows", ["hair", "hair_color", "highlights", "hair_secondary", "brows", "brow_sync", "brow_color", "shop_hair"]],
	["Clothing", ["uniform", "primary", "secondary", "trim", "pants", "shoes", "belt", "logo", "outfit"]],
	["Accessories", ["glasses", "headband", "wraps", "sleeves", "necklace", "gloves", "accessory", "badge"]],
	PAGES[3], PAGES[4], PAGES[5],
]
const LABELS := {
	"base":"Base fighter", "height_cm":"Height", "build":"Build", "body":"Body type", "hand":"Dominant hand",
	"stance":"Stance", "proportions":"Proportions", "skin_tone":"Skin tone", "face":"Face shape", "eyes":"Eye shape",
	"eye_color":"Eye color", "brows":"Brows", "hair":"Hairstyle", "hair_length":"Length", "hair_color":"Hair color",
	"jaw":"Jaw", "mouth":"Mouth", "nose":"Nose", "freckles":"Freckles", "detail":"Face detail", "beard":"Facial hair",
	"highlights":"Highlights", "hair_secondary":"Second color", "brow_sync":"Match hair", "brow_color":"Brow color",
	"shop_hair":"Shop hair", "uniform":"Uniform", "primary":"Primary", "secondary":"Secondary", "trim":"Trim",
	"pants":"Pants", "shoes":"Shoes", "belt":"Belt", "logo":"Studio logo", "glasses":"Glasses", "headband":"Headband",
	"wraps":"Wrist wraps", "sleeves":"Arm sleeves", "necklace":"Necklace", "gloves":"Gloves",
	"moveset":"Moveset", "ultimate":"Ultimate",
}
const GEAR := {
	"outfit":"Outfit", "weapon":"Weapon", "skin":"Weapon finish", "attribute":"Attribute",
	"animation":"Animation", "style":"Fighting style", "effect":"Cast effect", "victory":"Victory",
	"intro":"Intro", "defeat":"Defeat", "trail":"Trail", "knockout":"Knockout",
	"banner":"Banner", "frame":"Frame", "title":"Title", "icon":"Icon", "hair":"Hairstyle", "accessory":"Accessory",
	"badge":"Badge", "nameplate":"Nameplate",
}
const APPEARANCE := ["outfit", "skin", "hair", "accessory", "badge"]
const HISTORY_LIMIT := 60
const SCENES := [["Dojo", "Mountain dojo"], ["Blossoms", "Blossoms"], ["Aurora", "Aurora"], ["", "Studio"]]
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


var keep_history := true
var _index := 0
var _drafts := {}
var _originals := {}
var _saved := {}
var _undo := {}
var _redo := {}
var _editing_name := false
var _shop := Shop.new()
var _gear_cache := {}
var _gear_source := []
var _section: Tools.Choice
var _pages: Array
var _groups: Array[Control] = []
var _options: VBoxContainer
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
var _new_slot: Button
var _stage: Control
var _fighter: Node2D
var _attack_index := 0
var _mode: Cycler
var _caption: Label
var _chooser: HBoxContainer
var _cards: Array[Button] = []
var _editor: HBoxContainer
var _appearance: Control
var _attributes: Control
var _touch_save: Button
var _summary: Label
var _kit: Label
var _look_preset: Cycler
var _portraits := {}
var _undo_btn: Button
var _redo_btn: Button
var _background: Cycler
var _zoom: Cycler
var _practice_btn: Button
var _practice: Practice
var _facing := 1.0
var _prior_focus: Control
var _return_btn: Button
var _selecting := false
var _chosen := {}


func enter(args: Dictionary) -> void:
	_from_select = args.get("from", "") == "select"
	_returning = false
	_index = clampi(int(args.get("slot", Custom.active_slot())), 0, Custom.SLOT_COUNT - 1)
	_drafts.clear()
	_originals.clear()
	_chosen.clear()
	_undo.clear()
	_redo.clear()
	for index in Custom.SLOT_COUNT:
		_saved[index] = Custom.slot(index)
	if _slot_picker == null:
		_build()
	_stage.process_mode = Node.PROCESS_MODE_INHERIT
	var create := bool(args.get("create", false))
	if create and not args.has("slot"):
		for i in Custom.SLOT_COUNT:
			if _saved[i].is_empty():
				_index = i
				break
	_open(_index)
	if create and not _saved[_index].is_empty():
		App.toast("All slots are full. Choose a slot to edit or replace its base.")


func first_focus() -> Control:
	return _cards[0] if _selecting else _section


func _input(event: InputEvent) -> void:
	if App.screen != self or _returning or _practice != null or App.is_blocked() or event.is_echo():
		return
	if event.is_action_pressed(&"ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		exit()
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit and event is InputEventKey:
		return
	if _selecting:
		return
	if event.is_action_pressed(&"menu_tab_prev") or event.is_action_pressed(&"menu_tab_next"):
		var panels := [_section, _mode, _preset, _slot_picker]
		var current := 3
		for i in 3:
			if focus != null and _editor.get_child(i).is_ancestor_of(focus):
				current = i
		var target := posmod(current + (1 if event.is_action_pressed(&"menu_tab_next") else -1), panels.size())
		if T.mobile and target in [0, 2]:
			_switch_sheet(target == 2)
		else:
			panels[target].grab_focus()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.is_command_or_control_pressed() and event.keycode in [KEY_Z, KEY_Y]:
		get_viewport().set_input_as_handled()
		_history_step(event.keycode == KEY_Y or event.shift_pressed)


func handle_back() -> bool:
	if _returning:
		return false
	exit()
	return true


func exit(main_menu := false) -> void:
	if _practice != null:
		_practice_end(main_menu)
		return
	if _returning or App.is_blocked():
		return
	if _selecting and _chosen.has(_index) and not main_menu:
		_set_chooser(false)
		_section.grab_focus()
		return
	if _has_changes():
		var edits := _changes()
		var reason := _problem(edits)
		var prompt := Modal.new()
		var message := "Save all edited slots before leaving?" if reason.is_empty() else reason
		prompt.setup("Unsaved changes", message, [
			["Save and Exit", "save", &"primary"], ["Discard Changes", "discard", &"secondary"],
			["Continue Editing", false, &"secondary"]], 1080)
		prompt.buttons.get_child(0).disabled = not reason.is_empty()
		prompt._first = prompt.buttons.get_child(2)
		App.push_modal(prompt)
		var choice: Variant = await prompt.answered
		App.close_modal(prompt)
		if choice is bool or (choice == "save" and not _save_changes(edits)):
			return
	_return(main_menu)


func _return(main_menu := false) -> void:
	if _returning:
		return
	_returning = true
	if main_menu:
		if _from_select and Net.state != Net.S.OFFLINE:
			Net.leave_room()
		App.clear_history()
		App.goto(&"menu")
	else:
		App.back()


func _has_changes(except_slot := -1) -> bool:
	for i: int in _drafts:
		if i != except_slot and _drafts[i] != _originals.get(i, {}):
			return true
	return false


func _changes() -> Dictionary:
	var edits := {}
	for index: int in _drafts:
		if _drafts[index] != _originals.get(index, {}):
			edits[index] = _drafts[index]
	return edits


func leave() -> void:
	if _practice != null:
		_practice.stop()
	if _stage != null:
		_stage.process_mode = Node.PROCESS_MODE_DISABLED
	_drafts.clear()


func _build() -> void:
	var top := header("Fighter studio")
	# Preserve room for the two persistent exits at every text size.
	top.get_child(0).add_theme_font_size_override(&"font_size", mini(T.fs(&"title"), 72))
	_slot_picker = Tools.choice("Slot", [], _open)
	_slot_picker.ratio = 0.16
	_slot_picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slot_picker.custom_minimum_size.x = 424
	top.add_child(_slot_picker)
	_return_btn = Tools.button("Back", exit)
	_return_btn.size_flags_horizontal = Control.SIZE_FILL
	_return_btn.custom_minimum_size.x = 124
	top.add_child(_return_btn)
	var home := Tools.button("Return to Main Menu", exit.bind(true))
	home.size_flags_horizontal = Control.SIZE_FILL
	top.add_child(home)
	for action: Button in [_return_btn, home]:
		action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		action.custom_minimum_size.y = 80 if T.mobile else 64
	var area := body(0, 156)
	_editor = T.hbox(16)
	area.add_child(_editor)
	_build_options()
	_build_stage()
	_build_sheet()
	if T.mobile:
		_appearance = _editor.get_child(0)
		_attributes = _editor.get_child(2)
		for sheet: Control in [_appearance, _attributes]:
			sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sheet.size_flags_stretch_ratio = 1.06
	_chooser = T.hbox(28)
	area.add_child(_chooser)


func _base_card(original: bool) -> void:
	var col := T.vbox(10)
	var panel := Panel2.make(col, &"full", Vector2(32, 28))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chooser.add_child(panel)
	var tag := T.label("ORIGINAL" if original else "ROSTER", &"h3", T.GOLD)
	col.add_child(tag)
	var stage := Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.mouse_filter = Control.MOUSE_FILTER_STOP
	stage.clip_contents = true
	col.add_child(stage)
	var sample: Node2D = load(FIGHTER_VIEW).new()
	sample.preview_effects = false
	stage.add_child(sample)
	var data := _starter(original)
	sample.setup(data.base, "standard")
	sample.set_gear(data.gear)
	sample.set_custom(data)
	sample.play("idle")
	sample.facing = 1 if original else -1
	sample.set_process(not Kit.reduced_motion())
	sample._process(0.0)
	stage.resized.connect(func() -> void:
		sample.scale = Vector2.ONE * maxf(0.1, minf(stage.size.y / 225.0, stage.size.x / 200.0))
		sample.position = Vector2(stage.size.x * 0.5, stage.size.y - 30)
		sample.floor_y = sample.position.y
		stage.queue_redraw())
	stage.draw.connect(_scene.bind(stage, "Blossoms" if original else "Dojo"))
	var text := "Start with a new face and body. Mix hairstyles, clothing, colors and accessories." if original else "Start with a roster fighter. Customize their proportions, face, hair and outfit."
	col.add_child(T.paragraph(text, 0, &"body"))
	var b := Tools.button("CREATE CUSTOM BASE" if original else "USE EXISTING FIGHTER BASE", _start_base.bind(original), original)
	b.custom_minimum_size.y = 84
	col.add_child(b)
	stage.mouse_entered.connect(b.grab_focus)
	stage.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_start_base(original))
	_cards.append(b)


func _build_options() -> void:
	var col := T.vbox(7)
	var panel := Panel2.make(col, &"top", Vector2(16, 14))
	panel.custom_minimum_size.x = 556
	_editor.add_child(panel)
	var head := T.hbox(8)
	col.add_child(head)
	head.add_child(Tools.button("Change base", _change_base))
	head.add_child(Tools.button("Find cosmetics", _catalog))
	_section = Tools.choice("Category", [], _page)
	_section.ratio = 0.28
	col.add_child(_section)
	_options = T.vbox(0)
	_scroll = T.scroll(_options)
	col.add_child(_scroll)
	_note = T.paragraph("", 0, &"small")
	_note.add_theme_font_size_override(&"font_size", mini(T.fs(&"small"), 23))
	col.add_child(_note)
	_buy = Tools.button("", _purchase)
	_buy.clip_text = true
	col.add_child(_buy)
	var shuffle := T.hbox(8)
	shuffle.add_child(Tools.button("Random category", _randomize.bind(true)))
	shuffle.add_child(Tools.button("Random appearance", _randomize))
	col.add_child(shuffle)
	var reset := T.hbox(8)
	reset.add_child(Tools.button("Reset category", _reset_look.bind(true)))
	reset.add_child(Tools.button("Reset appearance", _reset_look))
	col.add_child(reset)


func _build_stage() -> void:
	var col := T.vbox(7)
	var panel := Panel2.make(col, &"full", Vector2(16, 15))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor.add_child(panel)
	var tools := T.hbox(8)
	_undo_btn = Tools.button("Undo", _history_step.bind(false))
	_redo_btn = Tools.button("Redo", _history_step.bind(true))
	tools.add_child(_undo_btn)
	tools.add_child(_redo_btn)
	tools.add_child(Tools.button("Flip", _flip))
	col.add_child(tools)
	_stage = Control.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.clip_contents = true
	_stage.resized.connect(_place)
	_stage.draw.connect(_draw_stage)
	col.add_child(_stage)
	_fighter = load(FIGHTER_VIEW).new()
	_fighter.preview_effects = false
	_fighter.animation_finished.connect(_next_attack)
	_stage.add_child(_fighter)
	_caption = Tools.line("")
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_caption)
	_mode = Tools.choice("Preview", MODES, _show_mode)
	col.add_child(_mode)
	_zoom = Tools.choice("Zoom", [[1.0, "Fit"], [1.25, "125%"], [1.6, "160%"], [2.0, "200%"], [0.8, "80%"]], func(_v: float) -> void: _place())
	col.add_child(_zoom)
	_background = Tools.choice("Scene", SCENES, func(_id: String) -> void: _stage.queue_redraw())
	col.add_child(_background)
	_practice_btn = Tools.button("Practice with dummy", _practice_start)
	col.add_child(_practice_btn)


func _build_sheet() -> void:
	var stats := T.vbox(5)
	var panel := Panel2.make(stats, &"top", Vector2(14, 14))
	panel.custom_minimum_size.x = 576
	_editor.add_child(panel)
	_field = Tools.field("Fighter name", Save.NAME_MAX)
	_field.text_changed.connect(_rename)
	_field.focus_exited.connect(func() -> void: _editing_name = false)
	_field.text_submitted.connect(func(_text: String) -> void: _preset.grab_focus())
	stats.add_child(_field)
	_summary = Tools.line("")
	stats.add_child(_summary)
	_kit = Tools.line("")
	stats.add_child(_kit)
	var bar := T.hbox(8)
	bar.add_child(Tools.line("STARS", T.PAPER, &"label"))
	bar.get_child(0).custom_minimum_size.x = 100
	bar.add_child(T.grow())
	_remaining = Tools.line("", T.GOLD, &"label")
	_remaining.custom_minimum_size.x = 290
	_remaining.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(_remaining)
	stats.add_child(bar)
	_preset = Tools.choice("Preset", [], _apply_preset)
	stats.add_child(_preset)
	var list := T.vbox(0)
	stats.add_child(T.scroll(list))
	for stat: Array in Kit.STATS:
		var row := Tools.StarRow.new()
		row.label_text = stat[1]
		row.value_changed.connect(_adjust.bind(stat[0]))
		list.add_child(row)
		_ratings[stat[0]] = row
	stats.add_child(Tools.line("Spend 44 stars. One stat can reach six."))
	var copies := T.hbox(8)
	_duplicate = Tools.button("Duplicate", _copy_slot)
	_new_slot = Tools.button("Save as new", _save_as_new)
	copies.add_child(_duplicate)
	copies.add_child(_new_slot)
	stats.add_child(copies)
	var save_bar := T.hbox(8)
	_store = Tools.button("Save slot", _store_current)
	_save = Tools.button("Save & exit", _save_and_return, true)
	save_bar.add_child(_store)
	save_bar.add_child(_save)
	stats.add_child(save_bar)

func _starter(original: bool) -> Dictionary:
	var source := str(Save.equipped().get("char", Look.RIG))
	if Content.character(source).is_empty():
		source = Look.RIG
	var player := Save.username()
	var data := {"name": "Student" if player.is_empty() else player,
		"base": Look.RIG if original else source, "moveset": source, "ultimate": source,
		"stats": Custom.preset("Balanced Fighter"), "gear": {} if original else Kit.gear_for(source)}
	if original:
		data.look = Look.original()
		data.height_cm = Look.PRESETS.Harbor.height_cm
	return Custom.validated(data)


func _open(index: int) -> void:
	_index = index
	_editing_name = false
	if not _drafts.has(index):
		var data: Dictionary = _saved[index].duplicate(true)
		if data.is_empty():
			data = _starter(false)
		else:
			_chosen[index] = true
		_drafts[index] = data
		_originals[index] = data.duplicate(true)
		_undo[index] = []
		_redo[index] = []
	_draft = _drafts[index]
	_set_chooser(not _chosen.has(index))
	if _selecting:
		_sync_slots()
	else:
		_refresh_look("idle", true)


func _change_base() -> void:
	_set_chooser(true)
	_cards[0 if _original() else 1].grab_focus()


## On a phone, give the live preview and the active sheet half a screen each.
## Switching sheets never rebuilds the fighter or discards the draft.
func _switch_sheet(attributes: bool, focus := true) -> void:
	_attributes.visible = attributes
	_appearance.visible = not attributes
	if focus:
		(_preset if attributes else _section).grab_focus()
	footer([[&"menu_tab_prev", "Appearance", _switch_sheet.bind(false)],
		[&"menu_tab_next", "Name & stats", _switch_sheet.bind(true)],
		[&"ui_accept", _save.text, _save_and_return]])
	_touch_save = prompts.get_child(2) as Button
	_touch_save.visible = not attributes
	_touch_save.disabled = _save.disabled
	var active := prompts.get_child(1 if attributes else 0) as Button
	active.add_theme_stylebox_override(&"normal", T.outlined(T.RED_DEEP, T.RED, 2, 27, 6))


func _set_chooser(on: bool) -> void:
	_selecting = on
	if on and _cards.is_empty():
		_base_card(true)
		_base_card(false)
	_editor.visible = not on
	_chooser.visible = on
	_chooser.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	_stage.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
	if on:
		footer([[&"nav", "Choose base"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", exit]])
	else:
		if T.mobile:
			_switch_sheet(false, false)
			return
		footer([[&"nav", "Move"], [&"nav_h", "Change"], [&"ui_accept", "Select / mix color"],
			[&"menu_tab_prev", "Prev panel"], [&"menu_tab_next", "Next panel"], [&"ui_cancel", "Back", exit]])


func _start_base(original: bool) -> void:
	if not _chosen.has(_index):
		_draft = _starter(original)
		_drafts[_index] = _draft
		_originals[_index] = _draft.duplicate(true)
		_chosen[_index] = true
	elif original != _original():
		_record()
		var fresh := _starter(original)
		for key in ["base", "look", "height_cm"]:
			_draft[key] = fresh[key]
		for key in APPEARANCE:
			_draft.gear.erase(key)
		_prune_gear()
	_set_chooser(false)
	_refresh_look("idle", true)
	_section.grab_focus()


func _original() -> bool:
	return Look.is_original(_draft.look)


func _sync_slots() -> void:
	var options := []
	for i in Custom.SLOT_COUNT:
		var title := str(_saved[i].get("name", "New fighter"))
		if _drafts.has(i) and _drafts[i] != _originals.get(i, {}):
			title = str(_drafts[i].name) + "  *"
		options.append([i, "%d / %d   %s" % [i + 1, Custom.SLOT_COUNT, title]])
	_slot_picker.options = options
	_slot_picker.select(_index)
	_duplicate.disabled = _free_slot() == -1
	_undo_btn.disabled = _undo[_index].is_empty()
	_redo_btn.disabled = _redo[_index].is_empty()


func _free_slot() -> int:
	for i in Custom.SLOT_COUNT:
		if i != _index and _saved[i].is_empty() and (not _drafts.has(i) or _drafts[i] == _originals[i]):
			return i
	return -1


func _copy_slot() -> void:
	var target := _free_slot()
	if target < 0:
		return
	var copy := _draft.duplicate(true)
	copy.name = str(copy.name).left(Save.NAME_MAX - 2) + " " + str(target + 1)
	_drafts[target] = copy
	_chosen[target] = true
	_originals[target] = {}
	_undo[target] = []
	_redo[target] = []
	_open(target)
	App.toast("Copied to slot %d. Save to keep this fighter." % (target + 1))


func _record() -> void:
	var past: Array = _undo[_index]
	past.append(_draft.duplicate(true))
	if past.size() > HISTORY_LIMIT:
		past.pop_front()
	_redo[_index].clear()
	_editing_name = false


func _history_step(forward: bool) -> void:
	var source: Array = _redo[_index] if forward else _undo[_index]
	if source.is_empty():
		return
	var target: Array = _undo[_index] if forward else _redo[_index]
	target.append(_draft)
	_draft = source.pop_back()
	_drafts[_index] = _draft
	_editing_name = false
	_refresh_look(_default_mode())


func _rename(value: String) -> void:
	if value == _draft.name:
		return
	if not _editing_name:
		_record()
		_editing_name = true
	_draft.name = value
	_card.queue_redraw()
	_sync_slots()
	_update_save()


static func _height(cm: int) -> String:
	var inches := roundi(cm / 2.54)
	return "%d' %d\"   /   %d cm" % [floori(inches / 12.0), inches % 12, cm]


func _build_groups() -> void:
	for group in _groups:
		_options.remove_child(group)
		group.queue_free()
	_groups.clear()
	_portraits.clear()
	_rows.clear()
	_pages = ORIGINAL_PAGES if _original() else PAGES
	_section.options = []
	_section.index = 0
	var roster := []
	var ultimates := []
	for id: String in Content.character_ids():
		roster.append([id, Kit.char_name(id)])
		ultimates.append([id, str(Content.character(id).get("ultimate", Kit.char_name(id)))])
	for i in _pages.size():
		_section.options.append([i, "%02d   /   %s" % [i + 1, _pages[i][0]]])
		var group := T.vbox(0)
		group.visible = i == 0
		_options.add_child(group)
		_groups.append(group)
		if i == 0 and _original():
			_look_preset = Tools.choice("Start from", [], _apply_look)
			group.add_child(_look_preset)
			_build_portraits(group)
		for key: String in _pages[i][1]:
			var values := []
			match key:
				"base", "moveset": values = roster
				"ultimate": values = ultimates
				"height_cm":
					for cm in range(Look.MIN_CM, Look.MAX_CM + 1):
						values.append([cm, _height(cm)])
			var label := str(LABELS.get(key, GEAR.get(key, key)))
			if key == "uniform" and not _original():
				label = "Pattern"
			var row := Tools.choice(label, values, _choose.bind(key))
			if _original() and i == 1:
				row.height = 48
			row.wrap = key != "height_cm"
			if _original() and Look.ORIGINAL_PALETTES.has(key):
				row.edit_color = _edit_color.bind(key)
			group.add_child(row)
			_rows[key] = row
	_card = Control.new()
	_card.custom_minimum_size.y = 126
	_card.draw.connect(_draw_card)
	_groups.back().add_child(_card)


func _build_portraits(group: VBoxContainer) -> void:
	var strip := T.hbox(6)
	group.add_child(strip)
	for title: String in Look.PRESETS:
		var face := Button.new()
		face.icon = Portrait.texture({"look": Look.original(title), "gear": {}})
		face.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		face.expand_icon = true
		face.toggle_mode = true
		face.custom_minimum_size = Vector2(68, 88)
		face.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		face.tooltip_text = title
		face.add_theme_stylebox_override(&"normal", T.outlined(T.INK_4, T.LINE, 2, 3, 3))
		face.add_theme_stylebox_override(&"hover", T.outlined(T.INK_4, T.PAPER_MUTE, 2, 3, 3))
		face.add_theme_stylebox_override(&"pressed", T.outlined(T.RED_DEEP, T.RED_HOT, 3, 3, 3))
		face.add_theme_stylebox_override(&"hover_pressed", T.outlined(T.RED_DEEP, T.PAPER_MUTE, 3, 3, 3))
		face.add_theme_stylebox_override(&"focus", T.outlined(Color.TRANSPARENT, T.PAPER, 3))
		face.pressed.connect(_apply_look.bind(title))
		strip.add_child(face)
		_portraits[title] = face


func _sync_preset(row: Cycler, presets: Dictionary, selected: String) -> void:
	# The custom label is a readout, not a stop between the first and last preset.
	row.options = [["", "Custom"]] if selected.is_empty() else []
	for title: String in presets:
		row.options.append([title, title])
	row.select(selected)


func _page(index: int) -> void:
	_section.select(index)
	for i in _groups.size():
		_groups[i].visible = i == index
	_scroll.scroll_vertical = 0
	_update_save()
	_show_mode(_default_mode())


func _default_mode() -> String:
	return "detail" if _section.index == 1 or (_original() and _section.index == 2) else "idle"


func _gear_key(key: String) -> String:
	if key == "shop_hair":
		return "hair"
	if key == "hair" and _original():
		return ""
	return key if key in GEAR else ""


func _gear_owner(key: String, draft: Dictionary) -> String:
	return draft.moveset if key == "weapon" else draft.base


func _eligible(key: String, item: Dictionary) -> bool:
	if _original() and not item.get("eligible", []).is_empty():
		return false
	return _shop.eligible(key, item.id, _gear_owner(key, _draft))


func _prune_gear() -> void:
	for key: String in _draft.gear.keys():
		var item := _shop.item(key, _draft.gear[key])
		if item.is_empty() or not _eligible(key, item) or (int(item.price) == 0 and not _shop.owns(key, item.id, _gear_owner(key, _draft))):
			_draft.gear.erase(key)


func _gear_options(category: String, owned_only := false) -> Array:
	# Palette and stat edits should not rebuild the entire catalogue.
	if not owned_only and _gear_cache.has(category):
		return _gear_cache[category]
	var label := "Default"
	if category == "weapon" or (category == "outfit" and not _original()):
		label = "Signature"
	elif category in ["outfit", "hair", "accessory", "badge"]:
		label = "None"
	var options := [["", label]]
	if category in ["hair", "accessory"] and not _original():
		options = _look_options(category)
	var owner := _gear_owner(category, _draft)
	for item: Dictionary in _shop.items(category, owner):
		if not _eligible(category, item):
			continue
		var owns := _shop.owns(category, item.id, owner)
		if not owns and (owned_only or int(item.price) == 0):
			continue
		options.append([item.id, str(item.name) + ("" if owns else "  •")])
	if not owned_only:
		_gear_cache[category] = options
	return options


func _look_options(key: String) -> Array:
	var options := []
	for id: String in Look.ids(key, _original()):
		options.append([id, "None" if id == "natural" and key == "accessory" else id.capitalize()])
	return options


func _sync_rows() -> void:
	var source := [_original(), _draft.base, _draft.moveset, Save.profile.get("revision", 0)]
	if source != _gear_source:
		_gear_source = source
		_gear_cache.clear()
	if _original():
		var selected := ""
		for id: String in Look.PRESETS:
			if _draft.look == Look.original(id) and _draft.height_cm == Look.PRESETS[id].height_cm:
				selected = id
			_portraits[id].set_pressed_no_signal(id == selected)
		_sync_preset(_look_preset, Look.PRESETS, selected)
	for key: String in _rows:
		var row: Tools.Choice = _rows[key]
		var gear := _gear_key(key)
		row.index = 0
		if not gear.is_empty():
			row.options = _gear_options(gear)
			row.select(_draft.gear.get(gear, "" if _original() else _draft.look.get(key, "natural")))
		elif key in _draft:
			row.select(_draft[key])
		else:
			var value: String = _draft.look.get(key, "natural")
			row.options = _look_options(key)
			var palettes := Look.ORIGINAL_PALETTES if _original() else Look.PALETTES
			row.palette = palettes.get(key, {}).duplicate()
			if key == "belt":
				row.palette = Look.BELTS
			if value.begins_with("#"):
				row.options.append([value, value.to_upper()])
				row.palette[value] = value
			row.select(value)
	if _original():
		_rows.brow_color.visible = _draft.look.brow_sync == "off"
		_rows.hair_secondary.visible = _draft.look.highlights != "off"


func _refresh_look(mode := "idle", first_page := false) -> void:
	var rebuild := _pages.is_empty() or _original() != _rows.has("body")
	if rebuild:
		_build_groups()
	if first_page or rebuild:
		_section.select(0)
		for i in _groups.size():
			_groups[i].visible = i == 0
		_scroll.scroll_vertical = 0
	if _field.text != _draft.name:
		_field.text = _draft.name
	_draft.width_pct = Look.width_pct(_draft.look)
	_sync_rows()
	_sync_slots()
	_refresh_stats()
	_show_mode(mode)


func _assign(key: String, value: Variant) -> void:
	var gear := _gear_key(key)
	if key in ["base", "height_cm", "moveset", "ultimate"]:
		_draft[key] = value
		if key == "base" or key == "moveset":
			_prune_gear()
	elif not gear.is_empty() and (_original() or key not in ["hair", "accessory"] or value not in Look.OPTIONS[key]):
		if not _original():
			_draft.look.erase(key)
		if value == "":
			_draft.gear.erase(gear)
		else:
			_draft.gear[gear] = value
	else:
		_draft.gear.erase(key)
		if value == "natural":
			_draft.look.erase(key)
		else:
			_draft.look[key] = value


func _choose(value: Variant, key: String) -> void:
	_record()
	_assign(key, value)
	var mode := _default_mode()
	match key:
		"moveset": mode = "attack"
		"ultimate", "effect": mode = "ultimate"
		"skin", "weapon", "trail": mode = "weapon"
		"victory", "intro", "defeat": mode = key
	_refresh_look(mode)


func _apply_look(title: String) -> void:
	if title.is_empty():
		_sync_rows()
		return
	_record()
	_draft.look = Look.original(title)
	_draft.height_cm = Look.PRESETS[title].height_cm
	for key in APPEARANCE:
		_draft.gear.erase(key)
	_refresh_look()


func _catalog() -> void:
	var items := []
	for key: String in GEAR:
		var owner := _gear_owner(key, _draft)
		for item in _shop.items(key, owner):
			var owns := _shop.owns(key, item.id, owner)
			if not _eligible(key, item) or (not owns and int(item.price) == 0):
				continue
			var title := "%s   /   %s" % [GEAR[key], item.name]
			if not owns:
				title += "   •   %s" % Kit.comma(item.price)
			items.append({"key": "shop_hair" if key == "hair" and _original() else key, "id": item.id, "title": title, "owned": owns})
	var drawer := Drawer.new()
	drawer.catalog(items)
	drawer.picked.connect(func(key: String, value: String) -> void:
		for i in _pages.size():
			if key in _pages[i][1]:
				_page(i)
				break
		_choose(value, key))
	App.push_modal(drawer)


func _edit_color(key: String) -> void:
	var drawer := Drawer.new()
	drawer.color_editor(key, LABELS[key], Look.color(_draft.look, key))
	drawer.preview.connect(func(code: String) -> void:
		var sample := _draft.duplicate(true)
		sample.look[key] = code
		_fighter.set_custom(sample)
		_place())
	drawer.dismissed.connect(func() -> void: _show_mode(_mode.value()))
	drawer.picked.connect(func(id: String, code: String) -> void: _choose(code, id))
	App.push_modal(drawer)


func _randomize(category_only := false) -> void:
	_record()
	var keys: Array = _pages[_section.index][1]
	if not category_only:
		var choices := Look.ORIGINAL_OPTIONS if _original() else Look.OPTIONS
		var colors := Look.ORIGINAL_PALETTES if _original() else Look.PALETTES
		keys = choices.keys() + colors.keys() + ["height_cm", "outfit", "skin", "badge"]
		if _original():
			keys += ["accessory"]
	for key: String in keys:
		var gear := _gear_key(key)
		if key == "height_cm":
			_assign(key, randi_range(Look.MIN_CM, Look.MAX_CM))
		elif key in ["moveset", "ultimate", "base"]:
			_assign(key, Array(Content.character_ids()).pick_random())
		elif not gear.is_empty():
			var options := _gear_options(gear, true)
			_assign(key, options.pick_random()[0])
		else:
			_assign(key, Look.ids(key, _original()).pick_random())
	_refresh_look(_default_mode())


func _reset_look(category_only := false) -> void:
	_record()
	var saved: Dictionary = _originals[_index]
	if saved.is_empty() or Look.is_original(saved.look) != _original():
		saved = _starter(_original())
	if category_only:
		for key: String in _pages[_section.index][1]:
			var gear := _gear_key(key)
			if not gear.is_empty():
				_assign(key, saved.gear.get(gear, "" if _original() else saved.look.get(key, "")))
			else:
				_assign(key, saved.get(key, saved.look.get(key, "natural")))
	else:
		_draft.base = saved.base
		_draft.height_cm = saved.height_cm
		_draft.look = saved.look.duplicate()
		for key in APPEARANCE:
			_draft.gear.erase(key)
			if saved.gear.has(key):
				_draft.gear[key] = saved.gear[key]
	_prune_gear()
	_refresh_look(_default_mode())

func _practice_start() -> void:
	if _practice != null:
		return
	var build := _draft.duplicate(true)
	if Save.clean_username(build.name).is_empty():
		build.name = "Student"
	build = Custom.validated(build)
	if build.is_empty():
		App.toast("Spend all 44 stars to practice this build.", &"error")
		return
	_prior_focus = get_viewport().gui_get_focus_owner()
	if _prior_focus != null:
		_prior_focus.release_focus()
	_practice = Practice.new()
	_practice.finished.connect(_practice_end)
	_stage.process_mode = Node.PROCESS_MODE_DISABLED
	for child in get_children():
		if child is Control:
			child.hide()
	add_child(T.full(_practice))
	_practice.start(build)


func _practice_end(main_menu := false) -> void:
	if _practice == null:
		return
	_practice.stop()
	remove_child(_practice)
	_practice.queue_free()
	_practice = null
	for child in get_children():
		if child is Control:
			child.show()
	_stage.process_mode = Node.PROCESS_MODE_INHERIT
	if is_instance_valid(_prior_focus) and _prior_focus.is_visible_in_tree():
		_prior_focus.grab_focus()
	else:
		_practice_btn.grab_focus()
	if main_menu:
		exit(true)


func _flip() -> void:
	_facing *= -1.0
	_show_mode(_mode.value())


func _show_mode(mode: String) -> void:
	_mode.select(mode)
	_card.queue_redraw()
	var id: String = _draft.base
	if _fighter.char_id != id:
		_fighter.setup(id, "standard")
	_fighter.facing = _facing
	_fighter.play("idle")
	_fighter.set_gear(_draft.gear)
	_fighter.set_custom(_draft)
	_caption.text = "%s   /   %s" % ["Custom Base" if _original() else Kit.char_name(id), _height(_draft.height_cm)]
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
	var zoom: float = _zoom.value()
	factor *= zoom
	var anchor := Vector2(_stage.size.x * (0.5 - 0.09 * _facing if wide else 0.5), _stage.size.y - 30)
	anchor.y += maxf(0.0, zoom - 1.0) * _stage.size.y * 0.80
	if mode == "detail":
		factor = minf(_stage.size.x / 83.0, _stage.size.y / 85.0) * 175.0 * zoom / _fighter.height
		var eye: Vector2 = _fighter._custom_look.eye_position(_fighter)
		anchor = _stage.size * Vector2(0.5, 0.43) - eye * factor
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


func _scene(stage: Control, id: String) -> void:
	var s := stage.size
	if s.x <= 0 or s.y <= 0:
		return
	var area := Rect2(Vector2.ZERO, s)
	stage.draw_rect(area, T.INK_4)
	if stage.get_meta(&"scene_id", "<unloaded>") != id:
		var layers: Array[Texture2D] = []
		if id != "":
			for part in ["sky", "far", "mid"]:
				var path := "res://Arenas/%s/%s.webp" % [id, part]
				if ResourceLoader.exists(path):
					var texture := load(path) as Texture2D
					if texture != null:
						layers.append(texture)
		stage.set_meta(&"scene_id", id)
		stage.set_meta(&"scene_layers", layers)
	if id != "":
		for art: Texture2D in stage.get_meta(&"scene_layers"):
			var ratio := minf(art.get_width() / s.x, art.get_height() / s.y)
			var crop := Rect2((art.get_size() - s * ratio) * 0.5, s * ratio)
			stage.draw_texture_rect_region(art, area, crop)
		stage.draw_rect(area, Color(T.INK, 0.48))
	else:
		for i in range(22, 0, -1):
			stage.draw_circle(s * 0.5, minf(s.x, s.y) * i * 0.032, Color(T.PAPER, 0.012), true, -1, true)
	stage.draw_rect(Rect2(0, s.y - 48, s.x, 48), Color(T.INK, 0.62))
	stage.draw_set_transform(Vector2(s.x * 0.5, s.y - 28), 0, Vector2(1, 0.11))
	stage.draw_circle(Vector2.ZERO, minf(125, s.x * 0.26), Color(T.INK, 0.52), true, -1, true)
	stage.draw_set_transform(Vector2.ZERO)


func _draw_stage() -> void:
	if _mode == null or _draft.is_empty():
		return
	_scene(_stage, _background.value())
	if _mode.value() != "idle" or _zoom.value() != 1.0:
		return
	var floor_at := _stage.size.y - 30.0
	var marker: float = floor_at - _fighter.height * _fighter.scale.y
	for cm in range(10, 201, 10):
		var y := floor_at - cm * _fighter.scale.y
		var major := cm % 50 == 0
		_stage.draw_line(Vector2(9, y), Vector2(26 if major else 18, y), T.PAPER if major else T.PAPER_MUTE, 1)
		if major:
			_stage.draw_string(T.font(&"num"), Vector2(30, y + 6), str(cm), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, T.PAPER)
	_stage.draw_line(Vector2(9, marker), Vector2(26, marker), T.GOLD, 4)


func _apply_preset(title: String) -> void:
	if title.is_empty():
		_refresh_stats()
		return
	_record()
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
	_record()
	_draft.stats = stats
	AudioDirector.play_ui(&"move")
	_refresh_stats()
	_sync_slots()


func _refresh_stats() -> void:
	var selected := ""
	for title: String in Custom.PRESETS:
		if Custom.preset(title) == _draft.stats:
			selected = title
			break
	_sync_preset(_preset, Custom.PRESETS, selected)
	for key: String in _ratings:
		var row: Tools.StarRow = _ratings[key]
		row.rating = _draft.stats[key]
		var effect: Array = EFFECTS[key]
		row.effect = str(effect[1]) % int(Content.curves[key][effect[0]][row.rating - 1])
		row.queue_redraw()
	_remaining.text = "%d / %d remaining" % [Custom.remaining(_draft.stats), Custom.BUDGET]
	_update_save()


func _find_locked(draft: Dictionary) -> Dictionary:
	for key: String in draft.gear:
		var id: String = draft.gear[key]
		if not _shop.owns(key, id, _gear_owner(key, draft)):
			return _shop.item(key, id)
	return {}


func _problem(edits: Dictionary) -> String:
	for i: int in edits:
		var data: Dictionary = edits[i]
		if Save.clean_username(data.name).is_empty():
			return "Give the fighter in slot %d a name." % (i + 1)
		if not Custom.valid_stats(data.stats):
			return "Spend all 44 stars in slot %d." % (i + 1)
		var locked := _find_locked(data)
		if not locked.is_empty():
			return "Buy or remove %s in slot %d." % [locked.name, i + 1]
	return ""


func _update_save() -> void:
	_locked = _find_locked(_draft)
	_buy.visible = not _locked.is_empty()
	_save.text = "Save all & exit" if _has_changes(_index) else "Save & exit"
	_save.disabled = _buy.visible or Save.clean_username(_draft.name).is_empty() or not Custom.valid_stats(_draft.stats)
	if is_instance_valid(_touch_save):
		_touch_save.text = _save.text
		_touch_save.disabled = _save.disabled
	_store.disabled = _save.disabled
	_new_slot.disabled = _save.disabled or _free_slot() < 0
	if _buy.visible:
		_note.text = "Preview only. Change %s or unlock it to save." % GEAR.get(_locked.category, _locked.category)
		_buy.text = "Buy %s   /   %s coins" % [_locked.name, Kit.comma(_locked.price)]
	elif _save.disabled:
		_note.text = _problem({_index: _draft})
	elif _original() and _section.index in [1, 2, 3]:
		_note.text = "Select a color to mix it. Use the arrows for presets."
		if _section.index == 3 and _draft.gear.has("outfit"):
			_note.text = "Set Outfit to None to show your custom uniform."
	elif _section.index == 0:
		_note.text = "Choose techniques and a weapon under Techniques. Stars stay independent of appearance."
	else:
		_note.text = "A dot marks shop previews. Random choices only use items you own."
	var look: Dictionary = _draft.look
	var kind := str(look.get("build", "natural")).capitalize()
	var outfit := Kit.gear_name("outfit", _draft.gear.get("outfit", ""), _draft.base)
	if _original() and not _draft.gear.has("outfit"):
		outfit = str(look.uniform).capitalize()
	_summary.text = "%s    •    %s    •    %s" % [_height(_draft.height_cm), kind, outfit]
	_summary.tooltip_text = _summary.text
	var weapon := Custom.Loadout.weapon_for(_draft.base, _draft.gear, true, Content.weapons, _draft.moveset, true)
	_kit.text = "%s moves    /    %s    /    %s" % [Kit.char_name(_draft.moveset),
		Content.character(_draft.ultimate).ultimate, Kit.gear_name("weapon", weapon.id, _draft.moveset)]
	_kit.tooltip_text = _kit.text


func _purchase() -> void:
	if _locked.is_empty():
		return
	var item := _locked
	var prompt := "Spend %s coins on %s? You have %s coins. Purchases stay in your collection even if you discard this draft." % [
		Kit.comma(item.price), item.name, Kit.comma(_shop.coins())]
	if not await App.confirm("Buy this item?", prompt, "Buy", "Cancel"):
		return
	var result := _shop.purchase(item.category, item.id, _shop.new_transaction_id(), _gear_owner(item.category, _draft))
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
	_refresh_look(_mode.value())
	App.toast("Saved %s in slot %d." % [_draft.name, _index + 1])
	return true


func _save_as_new() -> void:
	var target := _free_slot()
	if target < 0 or _save.disabled:
		return
	if not Custom.save_slot(target, _draft):
		App.toast("Could not save a new fighter. Your draft is still here.", &"error")
		return
	# The source remains as it was on disk. Only the new slot receives these edits.
	_drafts.erase(_index)
	_chosen.erase(_index)
	_drafts.erase(target)
	_saved[target] = Custom.slot(target)
	_open(target)
	App.toast("Saved in slot %d. The original slot is unchanged." % (target + 1))


func _save_changes(edits: Dictionary) -> bool:
	var reason := _problem(edits)
	if not reason.is_empty():
		App.toast(reason, &"error")
		return false
	var active := _index if edits.has(_index) or not _saved[_index].is_empty() else int(edits.keys().back())
	if not Custom.save_slots(edits, active):
		App.toast("Could not save. All your drafts are still here.", &"error")
		return false
	return true


func _save_and_return() -> void:
	var edits := _changes()
	edits[_index] = _draft
	if _save_changes(edits):
		_return()
