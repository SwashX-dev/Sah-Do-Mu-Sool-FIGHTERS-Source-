extends "res://UI/widgets/screen.gd"
## Read-only collection. Each reward can be tried on, including locked ones. Equipping
## goes through the usual Shop screen with the exact item and fighter preselected.

const Achievements := preload("res://Scripts/meta/achievements.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Preview := preload("res://UI/Screens/shop_preview.gd")
const Entry := preload("res://UI/Screens/achievements_entry.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")

var _shop := Shop.new()
var _args: Dictionary = {}
var _rows: Array[Dictionary] = []
var _entries: Array[Entry] = []
var _rewards: Array[Entry] = []
var _selected := -1
var _item := -1
var _character := ""
var _rarity := ""
var _status: Label
var _date: Label
var _name: Label
var _goal: Label
var _missing: Label
var _prizes: Label
var _bar: Control
var _preview: Preview
var _open: Button
var _list: ScrollContainer
var _reward_list: ScrollContainer


func _ready() -> void:
	bg = &"dim"


func enter(args: Dictionary = {}) -> void:
	theme = T.theme()
	_args = args
	if not Achievements.sync().saved:
		App.toast("Could not save rewards. Reopen Achievements to retry.", &"error")
	_rows = Achievements.collection()
	_character = str(Save.equipped().get("char", "noel"))
	_rarity = str(Save.equipped().get("rarity", "standard"))
	var count := 0
	var wanted := 0
	var max_rewards := 1
	var top := header("Achievements")
	var columns := T.hbox(32)
	body(0, 162).add_child(columns)
	var entries := T.vbox(6)
	_list = T.scroll(entries)
	_list.custom_minimum_size.x = 574
	_list.size_flags_horizontal = Control.SIZE_FILL
	_list.accessibility_name = "Achievements"
	columns.add_child(_list)
	for i in _rows.size():
		var row: Dictionary = _rows[i]
		count += int(row.unlocked)
		max_rewards = maxi(max_rewards, row.items.size())
		if row.id == args.get("id", ""):
			wanted = i
		var button := Entry.new()
		button.name = "Goal_" + str(row.id)
		var status := "UNLOCKED" if row.unlocked else "LOCKED"
		if not row.equipped.is_empty():
			status = "EQUIPPED"
		if row.id.begins_with("chapter_"):
			status = "CHAPTER %s   /   %s" % [row.id.get_slice("_", 1), status]
		elif row.id.begins_with("wave_"):
			status = "WAVE %d   /   %s" % [row.goal, status]
		elif row.id == "perfect_campaign":
			status = "CAMPAIGN   /   " + status
		button.configure(row.name, status + "   /   " + str(row.rarity).to_upper(), row.unlocked,
			"%d / %d" % [row.progress, row.goal], float(row.progress) / row.goal)
		button.focus_entered.connect(_select.bind(i))
		button.pressed.connect(_inspect.bind(i))
		entries.add_child(button)
		_entries.append(button)
	top.add_child(T.label("%d / %d  UNLOCKED" % [count, _rows.size()], &"button", T.GOLD))
	var detail := T.vbox(12)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(detail)
	var line := T.hbox(16)
	_status = T.label("", &"label", T.GOLD)
	_date = T.label("", &"small", T.PAPER_DIM)
	line.add_child(_status)
	line.add_child(T.grow())
	line.add_child(_date)
	detail.add_child(line)
	_name = T.label("", &"h1")
	_name.clip_text = true
	detail.add_child(_name)
	_goal = T.paragraph("", 0, &"body", T.PAPER)
	detail.add_child(_goal)
	_bar = T.spacer(0, 8)
	_bar.draw.connect(_draw_progress)
	_bar.resized.connect(_bar.queue_redraw)
	detail.add_child(_bar)
	_missing = T.paragraph("", 0, &"small", T.PAPER_DIM)
	_missing.add_theme_font_size_override(&"font_size", mini(T.scaled(22), 28))
	detail.add_child(_missing)
	var split := T.hbox(20)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.add_child(split)
	_preview = Preview.new()
	_preview.custom_minimum_size.x = 474
	split.add_child(_preview)
	var actions := T.vbox(10)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(actions)
	_prizes = T.label("", &"label", T.GOLD)
	_prizes.add_theme_font_size_override(&"font_size", mini(T.scaled(25), 32))
	actions.add_child(_prizes)
	var choices := T.vbox(5)
	_reward_list = T.scroll(choices)
	_reward_list.accessibility_name = "Reward previews"
	actions.add_child(_reward_list)
	for i in max_rewards:
		var button := Entry.new()
		button.name = "Reward_%d" % i
		button.focus_entered.connect(_show_item.bind(i))
		button.pressed.connect(_show_item.bind(i))
		choices.add_child(button)
		_rewards.append(button)
	_open = Btn.make("View in Shop", &"secondary", _open_shop)
	actions.add_child(_open)
	footer([[&"nav", "Move"], [&"ui_accept", "Preview"], [&"ui_cancel", "Back", App.back]])
	_select(wanted)
	if _args.has("item"):
		var slot: int = _rows[wanted].items.find(_args.item)
		if slot >= 0:
			_show_item(slot)
	_list.ensure_control_visible.call_deferred(_entries[wanted])


func first_focus() -> Control:
	return _entries[_selected]


func _inspect(i: int) -> void:
	_select(i)
	_rewards[_item].grab_focus()


func _select(index: int) -> void:
	if index == _selected:
		return
	if _selected >= 0:
		_entries[_selected].select(false)
	_selected = index
	_entries[index].select(true)
	var row: Dictionary = _rows[index]
	_status.text = "%s    /    %s" % [str(row.rarity).to_upper(), "UNLOCKED" if row.unlocked else "LOCKED"]
	_date.text = "Awarded %s" % row.date if row.unlocked else "%d of %d" % [row.progress, row.goal]
	_name.text = str(row.name).to_upper()
	_name.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"display"), _name.text, T.fs(&"h1"), 1060))
	_goal.text = row.description
	_bar.queue_redraw()
	_missing.visible = not row.missing.is_empty()
	_missing.text = "Still needed   " + "   /   ".join(row.missing)
	var coins := ""
	if row.id in ["solo", "coop"]:
		coins = "    +%s COINS" % ("50,000" if row.id == "solo" else "25,000")
	_prizes.text = ("REWARDS" if row.items.size() > 1 else "REWARD") + coins
	_reward_list.scroll_vertical = 0
	var initial := 0
	for i in _rewards.size():
		var button := _rewards[i]
		button.visible = i < row.items.size()
		if not button.visible:
			continue
		var key: String = row.items[i]
		var category := key.get_slice(":", 0)
		var item := _shop.item(category, key.get_slice(":", 1))
		var equipped: bool = row.equipped.has(key)
		var label := "WEAPON SKIN" if category == "skin" else category.to_upper()
		button.configure(str(item.get("name", key.get_slice(":", 1).capitalize())), label + ("   /   EQUIPPED" if equipped else ""), equipped)
		button.focus_neighbor_left = button.get_path_to(_entries[index])
		button.focus_neighbor_bottom = button.get_path_to(_rewards[i + 1] if i + 1 < row.items.size() else _open)
		if category == "outfit":
			initial = i
	_open.focus_neighbor_left = _open.get_path_to(_entries[index])
	_open.focus_neighbor_top = _open.get_path_to(_rewards[row.items.size() - 1])
	_item = -1
	_show_item(initial)


func _show_item(index: int) -> void:
	if index == _item:
		return
	_item = index
	for i in _rewards.size():
		_rewards[i].select(i == index)
	var key: String = _rows[_selected].items[index]
	var category := key.get_slice(":", 0)
	var id := key.get_slice(":", 1)
	_entries[_selected].focus_neighbor_right = _entries[_selected].get_path_to(_rewards[index])
	var gear := _shop.preview_gear(_character, category, id)
	_preview.show_item(_character, _rarity, gear, _shop.item(category, id), false)
	_preview.play_mode("victory" if category == "victory" else "idle")


func _open_shop() -> void:
	var key: String = _rows[_selected].items[_item]
	_args["id"] = _rows[_selected].id
	_args["item"] = key
	App.goto(&"shop", {"category": key.get_slice(":", 0), "item": key.get_slice(":", 1),
		"char": _character, "rarity": _rarity})


func _draw_progress() -> void:
	if _selected < 0:
		return
	var row: Dictionary = _rows[_selected]
	var box := Rect2(Vector2.ZERO, _bar.size)
	_bar.draw_rect(box, T.LINE)
	box.size.x *= float(row.progress) / row.goal
	if box.size.x > 0:
		_bar.draw_rect(box, T.GOLD)
