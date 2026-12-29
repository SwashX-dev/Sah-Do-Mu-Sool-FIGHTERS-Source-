extends "res://UI/widgets/screen.gd"
## Golden coin shop: preview freely, confirm once, persist before granting, equip separately.

const Shop := preload("res://Scripts/meta/shop_service.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Loadout := preload("res://Scripts/sim/loadout.gd")
const Preview := preload("res://UI/Screens/shop_preview.gd")
const ItemRow := preload("res://UI/Screens/shop_item.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Modal := preload("res://UI/widgets/modal.gd")
const EventsLink := preload("res://UI/Screens/events_link.gd")
const FILTERS := {
	"all": "All items", "favorites": "Favorites", "owned": "Owned", "unowned": "Unowned",
	"event": "Event exclusive", "achievement": "Achievement exclusive", "developer": "Developer granted",
	"recent": "Recent · Last 7 days", "compatible": "Fits this fighter",
}
const RECENT_SECONDS := 7 * 24 * 60 * 60
const MODES := {"idle":"Stance", "run":"Running", "jump":"Jumping", "attack":"Attack", "weapon":"Weapon", "weapon_attack":"Weapon attack", "intro":"Introduction", "victory":"Victory", "ultimate":"Ultimate cast", "walk":"Walking", "fall":"Falling", "land":"Landing", "spotdodge":"Dodge", "block":"Block", "launch":"Knockback", "defeat":"Defeat", "knockout":"Knockout"}
const STAT_NAMES := {"stamina":"Stamina", "defense":"Defense", "attack_speed":"Attack speed", "power":"Power", "agility":"Agility", "move_speed":"Movement speed", "recovery":"Recovery", "knockback":"Knockback"}

var shop: Shop
var character_id := "noel"
var _custom_slot := -1
var _custom := {}
var category := "outfit"
var selected: Dictionary = {}
var _rarity := "standard"
var _busy := false
var _built := false
var _shell: VBoxContainer
var _split: BoxContainer
var _rail: VBoxContainer
var _rail_scroll: ScrollContainer
var _catalog: VBoxContainer
var _list: VBoxContainer
var _list_scroll: ScrollContainer
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer
var _preview: Preview
var _character: OptionButton
var _variants: OptionButton
var _category: OptionButton
var _filter: OptionButton
var _favorite: Button
var _empty: VBoxContainer
var _right: VBoxContainer
var _animation: OptionButton
var _compare: Button
var _name: Label
var _description: Label
var _effect: Label
var _comparison: Label
var _equipped: Label
var _availability: Label
var _count: Label
var _buy: Button
var _default: Button
var _loadouts: Button
var _category_buttons: Dictionary = {}
var _item_buttons: Dictionary = {}


func _init() -> void:
	bg = &"dim"


func enter(args: Dictionary) -> void:
	shop = Shop.new()
	character_id = str(args.get("char", Save.equipped().get("char", "noel")))
	_custom_slot = int(character_id.get_slice(":", 1)) if character_id.begins_with("custom:") else -1
	_custom = Custom.slot(_custom_slot)
	if not _custom.is_empty():
		character_id = _custom.base
	else:
		_custom_slot = -1
	if Content.character(character_id).is_empty():
		character_id = "noel"
	category = str(args.get("category", "outfit"))
	if shop.items(category).is_empty():
		category = "outfit"
	if not _built:
		_build()
		_built = true
		resized.connect(_layout)
		Save.profile_changed.connect(_profile_changed)
	_refresh_characters()
	_preview.process_mode = Node.PROCESS_MODE_INHERIT
	_refresh_variants(str(args.get("rarity", "")))
	_filter.select(maxi(0, FILTERS.keys().find(args.get("filter", "all"))))
	_show_category(category, str(args.get("item", "")))
	_layout()
	if args.get("loadouts", false):
		_show_loadouts()


func _build() -> void:
	theme = T.theme()
	var heading := header("Shop", true)
	var event := EventsLink.make(true)
	var redeem := _button("REDEEM CODE", func() -> void: App.goto(&"redeem"))
	for link: Button in [event, redeem]:
		link.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		heading.add_child(link)
		heading.move_child(link, heading.get_child_count() - 2)
	_shell = T.vbox(18)
	body(0.0, 176.0).add_child(_shell)
	var toolbar := T.hbox(12)
	_character = _option("Choose preview fighter")
	_character.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_character.item_selected.connect(_change_character)
	toolbar.add_child(_character)
	_variants = _option("Preview rarity; your owned variants are preserved")
	_variants.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_variants.item_selected.connect(func(index: int) -> void:
		_rarity = str(_variants.get_item_metadata(index))
		_refresh_detail())
	toolbar.add_child(_variants)
	_category = _option("Shop category")
	_category.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for row: Dictionary in shop.categories():
		_category.add_item(str(row.name))
		_category.set_item_metadata(_category.item_count - 1, row.id)
	_category.item_selected.connect(func(index: int) -> void: _show_category(str(_category.get_item_metadata(index))))
	toolbar.add_child(_category)
	_loadouts = _button("Saved loadouts", _show_loadouts)
	toolbar.add_child(_loadouts)
	_shell.add_child(toolbar)
	var columns := T.hbox(22)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell.add_child(columns)
	_rail = T.vbox(4)
	_rail.add_child(T.label("THE COLLECTION", &"small", T.PAPER_MUTE))
	_rail.add_child(T.spacer(0, 8))
	for row: Dictionary in shop.categories():
		var id := str(row.id)
		var b := _button(str(row.name), _show_category.bind(id), &"ghost")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_rail.add_child(b)
		_category_buttons[id] = b
	_rail.add_child(T.grow())
	var note := _paragraph("Purchased once. Available to every eligible fighter.", &"small", T.PAPER_MUTE)
	_rail.add_child(note)
	_rail_scroll = T.scroll(_rail)
	_rail_scroll.size_flags_horizontal = Control.SIZE_FILL
	columns.add_child(_rail_scroll)
	_catalog = T.vbox(12)
	_count = T.label("", &"small", T.PAPER_MUTE)
	_count.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_count.add_theme_font_size_override(&"font_size", mini(T.scaled(20), 24))
	_catalog.add_child(_count)
	_filter = _option("Filter this category for the selected fighter")
	_filter.add_theme_font_size_override(&"font_size", mini(T.scaled(21), 24))
	for key: String in FILTERS:
		_filter.add_item(FILTERS[key])
		_filter.set_item_metadata(_filter.item_count - 1, key)
	_filter.item_selected.connect(_change_filter)
	_catalog.add_child(_filter)
	_list = T.vbox(8)
	_list_scroll = T.scroll(_list)
	_catalog.add_child(_list_scroll)
	columns.add_child(_catalog)
	_empty = T.vbox(12)
	_empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_empty.add_child(_paragraph("No matching items in this category.", &"h2", T.PAPER))
	var clear := _button("Show all items", _change_filter.bind(0))
	clear.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_empty.add_child(clear)
	columns.add_child(_empty)
	_right = T.vbox(12)
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(_right)
	_detail = T.vbox(12)
	var preview_tools := T.hbox(12)
	_compare = _button("Show current", _toggle_compare, &"ghost")
	_compare.toggle_mode = true
	preview_tools.add_child(_compare)
	_animation = _option("Preview animation")
	_animation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for mode: String in MODES:
		_animation.add_item(MODES[mode])
		_animation.set_item_metadata(_animation.item_count - 1, mode)
	_animation.item_selected.connect(func(index: int) -> void: _preview.play_mode(str(_animation.get_item_metadata(index))))
	preview_tools.add_child(_animation)
	_favorite = _button("Favorite", _toggle_favorite)
	preview_tools.add_child(_favorite)
	_detail.add_child(preview_tools)
	_split = BoxContainer.new()
	_split.add_theme_constant_override(&"separation", 24)
	_detail.add_child(_split)
	_preview = Preview.new()
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.size_flags_vertical = Control.SIZE_SHRINK_BEGIN # long text must not push the fighter out of view
	_preview.size_flags_stretch_ratio = 1.25
	_split.add_child(_preview)
	var facts := T.vbox(12)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK, 0.6), 16, 14))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(facts)
	_split.add_child(card)
	_name = _paragraph("", &"h2", T.PAPER)
	facts.add_child(_name)
	_equipped = _paragraph("", &"small", T.PAPER_MUTE)
	facts.add_child(_equipped)
	_description = _paragraph("", &"body", T.PAPER_DIM)
	facts.add_child(_description)
	_effect = _paragraph("", &"label", T.PAPER)
	facts.add_child(_effect)
	_comparison = _paragraph("", &"small", T.PAPER_DIM)
	facts.add_child(_comparison)
	_detail_scroll = T.scroll(_detail)
	_detail_scroll.resized.connect(_layout)
	_right.add_child(_detail_scroll)
	_availability = _paragraph("", &"small", T.PAPER_MUTE)
	_right.add_child(_availability)
	var actions := T.hbox(12)
	_buy = _button("Buy", _activate, &"primary")
	_buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_default = _button("Restore default", _restore_default)
	actions.add_child(_buy)
	actions.add_child(_default)
	_right.add_child(actions)
	footer([[&"nav", "Move"], [&"ui_accept", "Choose"], [&"menu_tab_prev", "Scroll up", _scroll_details.bind(-1)], [&"menu_tab_next", "Scroll down", _scroll_details.bind(1)], [&"ui_cancel", "Back", App.back]])


func _scroll_details(direction: int) -> void:
	_detail_scroll.scroll_vertical += roundi(_detail_scroll.size.y * 0.75) * direction


func _unhandled_input(event: InputEvent) -> void:
	if not _built or not is_visible_in_tree() or App.is_blocked():
		return
	for action: StringName in [&"menu_tab_prev", &"menu_tab_next"]:
		if event.is_action_pressed(action, true):
			_scroll_details(-1 if action == &"menu_tab_prev" else 1)
			get_viewport().set_input_as_handled()
			return


func _option(hint: String) -> OptionButton:
	var option := OptionButton.new()
	option.tooltip_text = hint
	option.fit_to_longest_item = false
	option.clip_text = true
	option.add_theme_constant_override(&"arrow_margin", 18)
	option.custom_minimum_size = Vector2(140, 82 if T.mobile else 56)
	option.add_theme_font_size_override(&"font_size", 30 if T.mobile else mini(T.scaled(24), 29))
	option.add_theme_stylebox_override(&"focus", T.outlined(Color.TRANSPARENT, T.PAPER, 2))
	return option


func _button(text: String, action: Callable, kind: StringName = &"secondary") -> Button:
	var b := Btn.make(text, kind, action)
	b.add_theme_font_size_override(&"font_size", mini(T.scaled(28), 33))
	b.custom_minimum_size.y = 82 if T.mobile else 56
	return b


func _paragraph(text: String, style: StringName, color: Color) -> Label:
	var label := T.label(text, style, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _layout() -> void:
	if not _built:
		return
	_rail_scroll.visible = size.x >= 1600 and not T.mobile
	_rail_scroll.custom_minimum_size.x = 258
	_category.visible = not _rail_scroll.visible
	_catalog.custom_minimum_size.x = 480 if T.mobile else (360 if size.x >= 1600 else 290)
	# Preview beside the text on a wide screen, above it on a narrow one.
	_split.vertical = size.x < 1600
	_preview.custom_minimum_size.y = 260.0 if _split.vertical else clampf(_detail_scroll.size.y - 76.0, 260.0, 520.0)


func _gear() -> Dictionary:
	return shop.gear_for(character_id) if _custom.is_empty() else _custom.gear.duplicate(true)


func _owner() -> String:
	return str(_custom.moveset) if category == "weapon" and not _custom.is_empty() else character_id


func _current_id(gear: Dictionary) -> String:
	# An original uniform is its own default. Classic is an optional overlay.
	if category == "outfit" and Custom.Look.is_original(_custom.get("look")):
		return str(gear.get(category, ""))
	return shop.effective_id(_owner(), category, gear)


func _can_equip() -> bool:
	return not _custom.is_empty() or Save.owns(character_id)


func _refresh_characters() -> void:
	_character.clear()
	_custom = Custom.slot(_custom_slot)
	if _custom.is_empty():
		_custom_slot = -1
	for id: String in Content.character_ids():
		var label := Kit.char_name(id) + ("" if Save.owns(id) else " · Preview")
		_character.add_item(label)
		var index := _character.item_count - 1
		_character.set_item_metadata(index, id)
		if id == character_id:
			_character.select(index)
	for slot in Custom.SLOT_COUNT:
		var fighter := Custom.slot(slot)
		if not fighter.is_empty():
			_character.add_item("%s · Custom %d" % [fighter.name, slot + 1])
			var index := _character.item_count - 1
			_character.set_item_metadata(index, "custom:%d" % slot)
			if _custom_slot == slot:
				_character.select(index)


func _refresh_variants(preferred := "") -> void:
	_variants.clear()
	var variants := Save.owned_rarities(character_id)
	var available: Array[String] = []
	for id: String in Content.rarities_for(character_id):
		if _custom.is_empty() and (id in variants or character_id == "mastergeorge"):
			available.append(id)
	if available.is_empty():
		available.append("standard")
	if preferred not in available:
		preferred = Kit.preferred_rarity(character_id) if _custom.is_empty() else "standard"
	_rarity = preferred if preferred in available else available[0]
	for id: String in available:
		_variants.add_item(str(Content.rarity(id).get("name", id.capitalize())))
		_variants.set_item_metadata(_variants.item_count - 1, id)
		if id == _rarity:
			_variants.select(_variants.item_count - 1)


func _change_character(index: int) -> void:
	var follow_equipped := _preview.current
	_character.select(index)
	character_id = str(_character.get_item_metadata(index))
	_custom_slot = int(character_id.get_slice(":", 1)) if character_id.begins_with("custom:") else -1
	_custom = Custom.slot(_custom_slot)
	if not _custom.is_empty():
		character_id = _custom.base
	_refresh_variants()
	var previous := str(selected.get("id", ""))
	_show_category(category, previous if not follow_equipped and shop.eligible(category, previous, _owner()) else "")


func _change_filter(index: int) -> void:
	_filter.select(index)
	_show_category(category, str(selected.get("id", "")))
	_filter.grab_focus()


func _filter_key() -> String:
	return "all" if category == "token" else str(_filter.get_item_metadata(_filter.selected))


func _is_favorite(id: String) -> bool:
	return Save.profile.get("favorites", {}).get("cosmetic:" + category + ":" + id) == true


func _toggle_favorite() -> void:
	if _busy or selected.is_empty() or category == "token":
		return
	var before := Save.profile.duplicate(true)
	var key := "cosmetic:" + category + ":" + str(selected.id)
	if _is_favorite(selected.id):
		Save.profile.favorites.erase(key)
	else:
		Save.profile.favorites[key] = true
	if not Save.commit():
		Save.profile = before
		_show_error({"error": "save"})


func _filtered_rows() -> Array[Dictionary]:
	var key := _filter_key()
	var rows := shop.items(category, _owner())
	if Custom.Look.is_original(_custom.get("look")):
		rows = rows.filter(func(row: Dictionary) -> bool: return row.get("eligible", []).is_empty())
	if key == "all":
		return rows
	var acquired: Dictionary = Save.profile.get("item_acquired", {})
	var now := int(Time.get_unix_time_from_system())
	var matches: Array[Dictionary] = []
	for row: Dictionary in rows:
		var include := false
		match key:
			"favorites":
				include = _is_favorite(row.id)
			"owned", "unowned":
				include = shop.owns(category, row.id, _owner()) == (key == "owned")
			"compatible":
				include = shop.eligible(category, row.id, _owner())
			"recent":
				var stamp := int(acquired.get(category + ":" + row.id, 0))
				include = stamp > now - RECENT_SECONDS and stamp <= now and shop.owns(category, row.id, _owner())
			_:
				include = row.get("exclusive") == key
		if include:
			matches.append(row)
	if key == "recent":
		matches.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return acquired[category + ":" + a.id] > acquired[category + ":" + b.id])
	return matches


func _show_category(id: String, preferred := "") -> void:
	category = id
	_filter.visible = category != "token"
	for i in _category.item_count:
		if _category.get_item_metadata(i) == id:
			_category.select(i)
	for key: String in _category_buttons:
		_category_buttons[key].call("set_kind", &"primary" if key == id else &"ghost")
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_item_buttons.clear()
	var rows := _filtered_rows()
	var caption := _category.get_item_text(_category.selected) if _category.selected >= 0 else id
	_count.text = "%s  /  %02d" % [caption.to_upper(), rows.size()]
	var equipped_id := _current_id(_gear())
	selected = {}
	var equipped := shop.item(category, equipped_id)
	if _filter_key() != "recent" and equipped in rows:
		# Put the equipped row in view before layout, including with large text.
		# Keep every other item in catalog order and never move a focused row.
		rows.erase(equipped)
		rows.push_front(equipped)
	if not rows.is_empty():
		selected = rows[0]
		if not preferred.is_empty():
			var requested := shop.item(category, preferred)
			if requested in rows:
				selected = requested
	for row: Dictionary in rows:
		var b := ItemRow.new()
		b.configure(row, _status(row, equipped_id), row == selected, _is_favorite(row.id))
		b.pressed.connect(_select_item.bind(str(row.id)))
		b.focus_entered.connect(_select_item.bind(str(row.id)))
		_list.add_child(b)
		_item_buttons[row.id] = b
	if not shop.errors.is_empty():
		_list.add_child(_paragraph("The shop catalog could not be loaded. Purchases are unavailable.", &"body", T.PAPER_DIM))
	_compare.button_pressed = false
	_set_default_animation()
	_refresh_detail()
	_detail_scroll.scroll_vertical = 0
	_list_scroll.scroll_vertical = 0
	if _item_buttons.has(preferred):
		_reveal_selection.call_deferred()


func _reveal_selection() -> void:
	# A filter or profile update can replace the rows before layout finishes.
	if is_inside_tree() and _item_buttons.has(selected.get("id")):
		_list_scroll.ensure_control_visible(_item_buttons[selected.id])


func _select_item(id: String) -> void:
	if str(selected.get("id", "")) == id or not _item_buttons.has(id):
		return
	if not selected.is_empty():
		_item_buttons[selected.id].set_selected(false)
	selected = shop.item(category, id)
	_item_buttons[id].set_selected(true)
	_compare.button_pressed = false
	_set_default_animation()
	_refresh_detail()
	_detail_scroll.scroll_vertical = 0


func _set_default_animation() -> void:
	var mode := "idle"
	if category in ["weapon", "skin"]:
		var active := str(selected.get("id", "")) if category == "weapon" else shop.effective_id(str(_custom.get("moveset", character_id)), "weapon", _gear())
		mode = "weapon_attack" if active in ["short_bow", "longbow", "fans"] else "weapon"
	elif category == "trail":
		mode = "weapon_attack"
	elif category in ["intro", "victory", "defeat", "knockout"]:
		mode = category
	elif category == "effect":
		mode = "ultimate"
	_animation.select(MODES.keys().find(mode))
	_preview.mode = mode


func _status(row: Dictionary, equipped_id: String) -> String:
	var id := str(row.id)
	if not shop.eligible(category, id, _owner()):
		return "KYLE EXCLUSIVE"
	if category == "token":
		return "%s coins  ·  %d owned" % [Kit.comma(int(row.price)), shop.token_count(id)]
	if equipped_id == id:
		return "EQUIPPED" if _can_equip() else "CHARACTER DEFAULT"
	if shop.owns(category, id, _owner()):
		return "OWNED" if not _can_equip() else "OWNED  ·  FREE TO EQUIP"
	if row.has("exclusive"):
		return str(row.exclusive).to_upper() + "  ·  LOCKED"
	if row.has("mastery"):
		return "MASTERY LEVEL %d" % int(row.mastery)
	return "%s coins" % Kit.comma(int(row.price))


func _refresh_rows() -> void:
	var equipped_id := _current_id(_gear())
	for id: String in _item_buttons:
		var row := shop.item(category, id)
		_item_buttons[id].configure(row, _status(row, equipped_id), id == selected.get("id"), _is_favorite(id))


func _refresh_detail() -> void:
	_right.visible = not selected.is_empty()
	_empty.visible = selected.is_empty()
	_loadouts.disabled = _busy or not Save.owns(character_id) or not _custom.is_empty()
	if selected.is_empty():
		_buy.disabled = true
		_default.disabled = true
		_favorite.disabled = true
		_preview.fighter.set_process(false)
		return
	var id := str(selected.id)
	var owned := shop.owns(category, id, _owner())
	var eligible := shop.eligible(category, id, _owner())
	var current_gear := _gear()
	var next := current_gear.duplicate(true)
	if eligible and category in Shop.GEAR_KEYS:
		next[category] = id
	var current_id := _current_id(current_gear)
	var equipped_row := shop.item(category, current_id)
	var equipped := current_id == id
	_name.text = str(selected.name)
	_description.text = str(selected.description)
	_equipped.text = "In inventory: %d  /  Single use" % shop.token_count(id) if category == "token" else "Currently equipped: " + Kit.gear_name(category, current_id, character_id)
	if category == "outfit" and current_id.is_empty() and Custom.Look.is_original(_custom.get("look")):
		_equipped.text = "Currently equipped: " + str(_custom.look.uniform).capitalize()
	var stat := str(selected.get("stat", ""))
	_effect.text = "+%d%% %s" % [int(selected.get("percent", 0)), str(STAT_NAMES.get(stat, stat)).to_lower()] if not stat.is_empty() else ("Pickup loadout" if category == "weapon" else ("Single-use crate item" if category == "token" else "Cosmetic · no stat changes"))
	_comparison.text = _comparison_text(current_gear, next)
	_compare.disabled = category == "token" or not eligible or equipped
	if _compare.disabled:
		_compare.set_pressed_no_signal(false)
	_compare.text = "Show preview" if _compare.button_pressed else "Show current"
	_compare.visible = category != "token"
	_animation.disabled = category == "token"
	var showing_current := _compare.button_pressed or equipped or not eligible
	var preview_row := selected
	if showing_current:
		preview_row = equipped_row if not equipped_row.is_empty() else {"category": category}
	_preview.show_item(character_id, _rarity, current_gear if showing_current else next, preview_row, showing_current, _custom)
	_default.visible = category != "token"
	_default.disabled = _busy or not current_gear.has(category) or not _can_equip()
	var favorite := _is_favorite(id)
	_favorite.visible = category != "token"
	_favorite.disabled = _busy
	_favorite.text = "Favorited" if favorite else "Favorite"
	_favorite.tooltip_text = "Remove from favorites" if favorite else "Add to favorites"
	_favorite.add_theme_color_override(&"font_color", T.GOLD if favorite else T.PAPER)
	_buy.disabled = _busy or not eligible
	if category == "token":
		_buy.text = "Buy one · %s coins" % Kit.comma(int(selected.price))
		_buy.disabled = _buy.disabled or shop.coins() < int(selected.price)
	elif owned:
		_buy.text = ("Equipped" if equipped else "Equip for free") if _can_equip() else "Fighter locked"
		_buy.disabled = _buy.disabled or equipped or not _can_equip()
	elif selected.has("exclusive"):
		_buy.text = "Locked"
		_buy.disabled = true
	elif selected.has("mastery"):
		_buy.text = "Mastery level %d" % int(selected.mastery)
		_buy.disabled = true
	else:
		_buy.text = "Buy · %s coins" % Kit.comma(int(selected.price))
		_buy.disabled = _buy.disabled or shop.coins() < int(selected.price)
	if not eligible:
		_buy.text = "Kyle exclusive"
		_availability.text = "Kyle's quarter-zip is exclusive to Kyle."
	elif selected.has("exclusive"):
		_availability.text = "%s  ·  %s" % [FILTERS[selected.exclusive], selected.unlock]
		if owned and not _can_equip():
			_availability.text += " Unlock this fighter to equip."
	elif selected.has("mastery"):
		_availability.text = "Earned with %s at mastery level %d. Exclusive to this fighter." % [Kit.char_name(character_id), int(selected.mastery)]
	elif not owned and shop.coins() < int(selected.price):
		_availability.text = "Need %s more coins. Earn coins in solo and online matches." % Kit.comma(int(selected.price) - shop.coins())
	elif not _can_equip() and category != "token":
		_availability.text = "Locked fighter. Purchases are shared with all eligible fighters. Unlock this fighter to equip."
	elif category == "token":
		_availability.text = "Choose tokens and review exact final probabilities in Character Crates."
	else:
		_availability.text = "With gear bonuses off, fighters use their signature weapons and retain their cosmetics."


func _comparison_text(before: Dictionary, after: Dictionary) -> String:
	if category == "token":
		return "Use up to one character token and one rarity token per compatible opening. Tokens are consumed only after a saved crate transaction."
	if category == "weapon":
		var old := Loadout.weapon_for(character_id, before, true, Content.weapons, _owner(), not _custom.is_empty())
		var next := Loadout.weapon_for(character_id, after, true, Content.weapons, _owner(), not _custom.is_empty())
		if old.is_empty() or next.is_empty():
			return "Collect a weapon pickup in the match to use this selection."
		var specialty := " · Specialty" if next.get("proficient", false) else ""
		return "CURRENT → PREVIEW%s\nDurability  %s → %s\nHandling  %d%% → %d%%\nKit damage  %d%% → %d%%   /   Knockback  %d%% → %d%%\nAttack rate  %d%% → %d%%   /   Reach  %d%% → %d%%\nPercentages are relative to each weapon's authored kit." % [specialty, _seconds(old), _seconds(next), int(old.handling_pct), int(next.handling_pct), int(old.damage_pct), int(next.damage_pct), int(old.launch_pct), int(next.launch_pct), int(old.rate_pct), int(next.rate_pct), int(old.reach_pct), int(next.reach_pct)]
	var old := shop.bonus_summary(before)
	var next := shop.bonus_summary(after)
	var lines := PackedStringArray()
	for stat: String in STAT_NAMES:
		if old.get(stat, 0) != next.get(stat, 0):
			lines.append("%s   +%d%% → +%d%%" % [STAT_NAMES[stat], int(old.get(stat, 0)), int(next.get(stat, 0))])
	if lines.is_empty():
		return "Your fighter's rarity, signature abilities and existing equipment stay with this look."
	return "TOTAL EQUIPMENT BONUSES\n" + "\n".join(lines) + "\nOne outfit, one style and one attribute active at a time."


func _seconds(weapon: Dictionary) -> String:
	return String.num(float(weapon.duration) / 60.0, 2) + "s"


func _toggle_compare() -> void:
	_refresh_detail()


func _activate() -> void:
	if _busy or selected.is_empty() or _buy.disabled:
		return
	_busy = true
	var row := selected.duplicate(true)
	var char_id := _owner()
	var cat := category
	var id := str(row.id)
	_refresh_detail()
	var result: Dictionary
	if cat != "token" and shop.owns(cat, id, char_id):
		result = shop.equip_custom(_custom_slot, cat, id) if not _custom.is_empty() else shop.equip(char_id, cat, id)
		_custom = Custom.slot(_custom_slot)
	elif row.has("exclusive") or row.has("mastery"):
		result = {"ok": false, "error": "owned"}
	else:
		var tx := shop.new_transaction_id()
		var details := "%s\n\n%s golden coins\nBalance after purchase: %s\n\n%s" % [row.name, Kit.comma(int(row.price)), Kit.comma(shop.coins() - int(row.price)), "One single-use token will be added to your inventory." if cat == "token" else "Purchased once for all eligible fighters. Equipping is free."]
		if not await App.confirm("Confirm purchase", details, "Buy", "Cancel"):
			_busy = false
			_refresh_detail()
			return
		result = shop.purchase(cat, id, tx, char_id)
	_busy = false
	if bool(result.get("ok", false)):
		App.toast("Token added to inventory." if cat == "token" else ("Equipped." if result.has("gear") else "Purchased. Ready to equip."))
	else:
		_show_error(result)
	_refresh_rows()
	_refresh_detail()
	if not _buy.disabled:
		_buy.grab_focus()


func _restore_default() -> void:
	var result := shop.equip_custom(_custom_slot, category, "") if not _custom.is_empty() else shop.equip(character_id, category, "")
	_custom = Custom.slot(_custom_slot)
	if not result.get("ok", false):
		_show_error(result)
	else:
		_compare.set_pressed_no_signal(true)
	_refresh_rows()
	_refresh_detail()


func _profile_changed() -> void:
	# commit() signals while its transaction guard is held; refresh after it returns.
	if is_inside_tree():
		_refresh_from_profile.call_deferred()


func _refresh_from_profile() -> void:
	if not _built or not is_inside_tree():
		return
	_refresh_characters()
	_refresh_variants(_rarity)
	if _filter_key() in ["favorites", "owned", "unowned", "recent"]:
		var focus := get_viewport().gui_get_focus_owner()
		var was_row := focus in _item_buttons.values()
		_show_category(category, str(selected.get("id", "")))
		if was_row and not selected.is_empty():
			_item_buttons[selected.id].grab_focus()
		elif _empty.visible or (focus is Button and focus.disabled):
			_filter.grab_focus()
		return
	_refresh_rows()
	_refresh_detail()


func _show_error(result: Dictionary) -> void:
	var messages := {"coins":"Not enough coins.", "balance":"The balance could not be validated. Nothing was spent.", "save":"Could not save. Nothing was changed.", "transaction":"This confirmation has expired. Please confirm the purchase again.", "owned":"This loadout contains an item you do not own.", "character":"Unlock this fighter before equipping a loadout.", "limit":"Your token inventory is full.", "busy":"Another transaction is finishing. Please try again."}
	App.toast(str(messages.get(str(result.get("error", "")), "This selection is unavailable. Nothing was changed.")), &"error")


func _show_loadouts() -> void:
	if _busy or not Save.owns(character_id):
		return
	var dialog := Modal.new()
	var char_id := character_id
	var labels: Array[Label] = []
	var slot_list := T.vbox(12)
	var slot_scroll := T.scroll(slot_list)
	slot_scroll.custom_minimum_size.y = clampf(size.y - 430, 200, 430)
	dialog.content.add_child(slot_scroll)
	for slot in 3:
		var row := T.hbox(14)
		var description := _paragraph("", &"small", T.PAPER_DIM)
		description.custom_minimum_size.x = 250
		description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		labels.append(description)
		row.add_child(description)
		row.add_child(_button("Save current", func() -> void:
			if await App.confirm("Save loadout %d?" % (slot + 1), "Store %s's equipped items in this slot? This replaces the saved combination." % Kit.char_name(char_id), "Save"):
				var result := shop.save_loadout(char_id, slot)
				if result.get("ok", false):
					_update_loadout_labels(char_id, labels)
					App.toast("Loadout saved.")
				else:
					_show_error(result)))
		row.add_child(_button("Apply", func() -> void:
			var result := shop.apply_loadout(char_id, slot)
			if result.get("ok", false):
				App.toast("Loadout %d equipped." % (slot + 1))
				_compare.set_pressed_no_signal(true)
				_refresh_rows()
				_refresh_detail()
			else:
				_show_error(result)))
		slot_list.add_child(row)
	dialog.setup("%s's loadouts" % Kit.char_name(char_id), "Three free presets per fighter. Empty slots apply the fighter's defaults. Only owned equipment can be applied.", [["Done", true, &"primary"]], minf(850, size.x - 220))
	_update_loadout_labels(char_id, labels)
	App.push_modal(dialog)
	await dialog.answered
	App.close_modal(dialog)


func _update_loadout_labels(char_id: String, labels: Array[Label]) -> void:
	var slots := shop.loadouts_for(char_id)
	for i in 3:
		var names := PackedStringArray()
		for key: String in Shop.GEAR_KEYS:
			var row := shop.item(key, str(slots[i].get(key, "")))
			if not row.is_empty():
				names.append(str(row.name))
		labels[i].text = "LOADOUT %d\n%s" % [i + 1, "Default equipment" if names.is_empty() else " · ".join(names)]
		labels[i].max_lines_visible = 4
		labels[i].text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


func first_focus() -> Control:
	return _character


func leave() -> void:
	if _preview != null:
		_preview.process_mode = Node.PROCESS_MODE_DISABLED
		_preview.fighter.set_process(false)
