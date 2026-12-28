extends "res://UI/widgets/screen.gd"
## Each slot keeps its own draft until the player explicitly saves it.

const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Cycler = preload("res://UI/widgets/cycler.gd")
const Field = preload("res://UI/widgets/text_field.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const Cast = preload("res://UI/Screens/cast_preview.gd")
const GEAR := {
	"outfit": "Uniform", "weapon": "Weapon", "skin": "Weapon finish",
	"animation": "Stance", "style": "Fighting style", "effect": "Cast effect", "victory": "Victory",
}
const MODES := [
	["idle", "Stance"], ["run", "Run"], ["attack", "Attack"], ["weapon", "Weapon"],
	["ultimate", "Ultimate"], ["victory", "Victory"],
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
var _cast: Cast
var _attack_index := 0
var _mode: Cycler
var _caption: Label


func enter(args: Dictionary) -> void:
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
	exit()
	return true


func exit() -> void:
	if _has_changes():
		if not await App.confirm("Discard changes?", "Your unsaved fighter edits will be lost.", "Discard", "Keep editing"):
			return
	App.goto(&"story")


func _has_changes(except_slot := -1) -> bool:
	for i: int in _drafts:
		if i != except_slot and _drafts[i] != _originals.get(i, {}):
			return true
	return false


func leave() -> void:
	if _stage == null:
		return
	_cast.stop()
	_stage.process_mode = Node.PROCESS_MODE_DISABLED
	_drafts.clear()


func _build() -> void:
	var top := header("My fighter")
	_slot_picker = Cycler.make("Slot", [], 0, _open) as Cycler
	_slot_picker.custom_minimum_size.x = 480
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
	_field.text_submitted.connect(func(_text: String) -> void: _rows.base.grab_focus())
	portrait.add_child(_field)
	_stage = Control.new()
	_fighter = Fighter.new()
	_cast = Cast.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.clip_contents = true
	_stage.resized.connect(_place)
	portrait.add_child(_stage)
	_fighter.preview_effects = false
	_fighter.animation_finished.connect(_next_attack)
	_stage.add_child(_fighter)
	_fighter.add_child(_cast)
	_caption = T.label("", &"small", T.PAPER_DIM)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.clip_text = true
	portrait.add_child(_caption)
	_mode = Cycler.make("Preview", MODES, "idle", _show_mode) as Cycler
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
	kit.add_child(T.label("LOOK & TECHNIQUE", &"h3"))
	var options := T.vbox(0)
	kit.add_child(T.scroll(options))
	var roster := []
	var ultimates := []
	for id: String in Content.character_ids():
		roster.append([id, Kit.char_name(id)])
		ultimates.append([id, str(Content.character(id).get("ultimate", Kit.char_name(id)))])
	_add_option(options, "base", "Appearance", roster)
	_add_option(options, "moveset", "Moveset", roster)
	_add_option(options, "ultimate", "Ultimate", ultimates)
	for category: String in GEAR:
		_add_option(options, category, GEAR[category], [])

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
	_preset = Cycler.make("Preset", builds, "", _apply_preset) as Cycler
	stats.add_child(_preset)
	var list := T.vbox(0)
	stats.add_child(T.scroll(list))
	for stat: Array in Kit.STATS:
		var row := StarRow.new()
		row.label_text = stat[1]
		row.value_changed.connect(_adjust.bind(stat[0]))
		list.add_child(row)
		_ratings[stat[0]] = row
	stats.add_child(T.label("Spend all 44 stars. Only one stat can reach six.", &"small", T.PAPER_DIM))
	footer([[&"nav", "Move"], [&"nav_h", "Change"], [&"ui_accept", "Select"], [&"ui_cancel", "Back to story", exit]])


func _add_option(parent: Control, key: String, title: String, options: Array) -> void:
	var row := Cycler.make(title, options, null, _choose.bind(key)) as Cycler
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
			data = {"name": Save.username(), "base": base, "moveset": base, "ultimate": base,
				"stats": Custom.preset("Balanced Fighter"), "gear": Kit.gear_for(base)}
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
	_sync_slots()
	_update_save()


func _gear_options(category: String) -> Array:
	var options := [["", "Signature" if category in ["outfit", "weapon"] else "Default"]]
	for item: Dictionary in Content.shop.get("items", []):
		if item.category != category or (item.has("eligible") and _draft.base not in item.eligible):
			continue
		options.append([item.id, item.name])
	return options


func _refresh_look() -> void:
	for key: String in ["base", "moveset", "ultimate"]:
		_rows[key].select(_draft[key])
	for key: String in GEAR:
		var row: Cycler = _rows[key]
		row.options = _gear_options(key)
		row.index = 0
		row.select(_draft.gear.get(key, ""))
		if row.index == 0:
			_draft.gear.erase(key)
	_show_mode("idle")


func _choose(value: String, key: String) -> void:
	if key in GEAR:
		if value.is_empty():
			_draft.gear.erase(key)
		else:
			_draft.gear[key] = value
	else:
		_draft[key] = value
	match key:
		"base": _refresh_look()
		"moveset": _show_mode("attack")
		"ultimate", "effect": _show_mode("ultimate")
		"skin", "weapon": _show_mode("weapon")
		"victory": _show_mode("victory")
		_: _show_mode("idle")
	_sync_slots()


func _randomize() -> void:
	var roster := Content.character_ids()
	_draft.base = roster[randi_range(0, roster.size() - 1)]
	for key: String in ["outfit", "skin", "animation", "effect", "victory"]:
		_draft.gear[key] = _gear_options(key).pick_random()[0]
	_refresh_look()
	_sync_slots()


func _reset_look() -> void:
	var saved: Dictionary = _originals[_index]
	_draft.base = saved.get("base", Save.equipped().get("char", "noel"))
	var gear: Dictionary = saved.get("gear", {})
	for key: String in ["outfit", "skin", "animation", "effect", "victory"]:
		_draft.gear[key] = gear.get(key, "")
	_refresh_look()
	_sync_slots()


func _show_mode(mode: String) -> void:
	_mode.select(mode)
	_cast.stop()
	var id: String = _draft.base
	if mode == "ultimate":
		id = _draft.ultimate
	if _fighter.char_id != id:
		_fighter.setup(id, "standard")
	_fighter.set_gear(Custom.Loadout.normalize_gear(id, _draft.gear, Content.shop))
	_caption.text = "%s   /   %d cm" % [Kit.char_name(id), int(_fighter.height)]
	_place()
	if mode == "ultimate":
		_caption.text = "%s   /   %s" % [Kit.char_name(id), Content.character(id).get("ultimate", "Ultimate")]
		_cast.start()
		return
	if mode == "weapon":
		_fighter.preview_weapon()
	elif mode == "attack":
		_caption.text = Kit.char_name(_draft.moveset) + "   /   Moveset preview"
		# Use the donor's timing and moves on the player's own sprite bank.
		_fighter.def = Content.character(id).duplicate()
		_fighter.def["moves"] = Content.character(_draft.moveset).moves
		_attack_index = 0
		_fighter.play("idle")
		_next_attack("")
	else:
		_fighter.play(mode)
	_fighter.set_process(not Kit.reduced_motion())
	_fighter.call("_process", 0.0)


func _next_attack(_finished: String) -> void:
	if _mode.value() != "attack":
		return
	var sequence: Array = Content.character(_draft.moveset).combo
	if sequence.is_empty():
		return
	_fighter.play_move(str(sequence[_attack_index]))
	_attack_index = (_attack_index + 1) % sequence.size()


func _place() -> void:
	var wide: bool = _mode != null and _mode.value() in ["weapon", "attack", "ultimate"]
	var factor := minf(_stage.size.x / (306.0 if wide else 204.0), _stage.size.y / (_fighter.height + 38))
	_fighter.scale = Vector2.ONE * maxf(0.1, factor)
	_fighter.position = Vector2(_stage.size.x * (0.41 if wide else 0.5), _stage.size.y - 24)
	_fighter.floor_y = _fighter.position.y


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
	_save.disabled = Save.clean_username(_draft.name).is_empty() or not Custom.valid_stats(_draft.stats)
	_store.disabled = _save.disabled


func _store_current() -> bool:
	if not Custom.save_slot(_index, _draft):
		App.toast("Could not save this fighter. Your draft is still here.", &"error")
		return false
	_saved[_index] = Custom.slot(_index)
	_originals[_index] = _saved[_index].duplicate(true)
	_draft.name = _saved[_index].name
	_field.text = _draft.name
	_sync_slots()
	App.toast("Saved %s in slot %d." % [_draft.name, _index + 1])
	return true


func _save_and_return() -> void:
	if _has_changes(_index):
		if not await App.confirm("Save this slot only?", "Other slots have unsaved edits. Returning to Story Mode will discard them.", "Save & return", "Keep editing"):
			return
	if _store_current():
		App.goto(&"story")
