extends "res://UI/widgets/screen.gd"
## Character mastery: every fighter's level, the road to level 25, six rewards to try on and three challenges.
## enter({"char": id}). Without an id the equipped fighter is shown. Trying a reward on never saves anything.

const Kit := preload("res://UI/Screens/select_kit.gd")
const Mastery := preload("res://Scripts/mastery/mastery.gd")
const Catalog := preload("res://Scripts/mastery/mastery_catalog.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Emblem := preload("res://UI/widgets/mastery_emblem.gd")
const Preview := preload("res://UI/Screens/select_preview.gd")
const Row := preload("res://UI/Screens/mastery_row.gd")
const Card := preload("res://UI/Screens/mastery_card.gd")
const Portrait := preload("res://UI/Screens/select_portrait.gd")

const TOP := 168.0
const LIST_W := 384.0
const SIDE_W := 672.0
const GAP := 36.0
const PREVIEWS := {"victory": "victory", "skin": "weapon", "outfit": "stance", "icon": "stance", "frame": "stance", "title": "stance"}

var char_id := ""
var status: Dictionary = {}

var _shop: Shop
var _rows: Dictionary = {}
var _cards: Array[Card] = []
var _list: VBoxContainer
var _scroll: ScrollContainer
var _stage: Control
var _portrait: Portrait
var _preview: Preview
var _badge: Control
var _road: Control
var _name: Label
var _title: Label
var _level: Label
var _next: Label
var _note: Label
var _rewards_head: Label
var _challenges_head: Label
var _challenges: Control
var _total: Label
var _shown_card: Card = null
var _clock := 0.0


func _init() -> void:
	bg = &"dim"


func enter(args: Dictionary) -> void:
	_shop = Shop.new()
	var head := header("Mastery")
	_total = T.label("", &"label", T.PAPER_DIM)
	_total.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_total)

	_list = T.vbox(8)
	for id: String in Content.character_ids():
		if Catalog.fighter(id).is_empty():
			continue
		var row := Row.new()
		row.char_id = id
		row.focus_entered.connect(_select.bind(id))
		row.opened.connect(_enter_rewards)
		_list.add_child(row)
		_rows[id] = row
	_scroll = T.scroll(_list)
	add_child(_scroll)

	_stage = Control.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.clip_contents = true
	_stage.draw.connect(_draw_stage)
	add_child(_stage)
	_portrait = Portrait.new()
	_portrait.modulate = Color(1, 1, 1, 0.16)
	_stage.add_child(_portrait)
	_preview = Preview.new()
	_stage.add_child(_preview)
	_badge = Control.new()
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_badge.draw.connect(_draw_badge)
	_stage.add_child(_badge)
	_name = T.label("", &"h1")
	_title = T.label("", &"label", T.PAPER_DIM)
	_level = T.label("", &"num_l")
	_next = T.label("", &"body", T.PAPER_DIM)
	_next.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_next.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	for l: Label in [_name, _title, _level, _next]:
		_stage.add_child(l)
	_road = Control.new()
	_road.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_road.draw.connect(_draw_road)
	_stage.add_child(_road)

	_rewards_head = T.label("Rewards", &"h3")
	add_child(_rewards_head)
	for i in 6:
		var card := Card.new()
		card.focus_entered.connect(_try_on.bind(card))
		card.pressed.connect(_press.bind(card))
		add_child(card)
		_cards.append(card)
	_note = T.label("", &"small", T.PAPER_DIM)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_note)
	_challenges_head = T.label("Challenges", &"h3")
	add_child(_challenges_head)
	_challenges = Control.new()
	_challenges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_challenges.draw.connect(_draw_challenges)
	add_child(_challenges)

	Save.profile_changed.connect(_refresh)
	resized.connect(_layout)
	var start := str(args.get("char", Save.equipped().get("char", "")))
	if not _rows.has(start):
		start = str(_rows.keys()[0]) if not _rows.is_empty() else ""
	_layout()
	_select(start)


func leave() -> void:
	if Save.profile_changed.is_connected(_refresh):
		Save.profile_changed.disconnect(_refresh)


func first_focus() -> Control:
	return _rows.get(char_id)


## Back leaves the rewards first, then the screen.
func handle_back() -> bool:
	for card in _cards:
		if card.has_focus():
			(_rows[char_id] as Row).grab_focus()
			return true
	return false


func _select(id: String) -> void:
	if id == "" or not _rows.has(id):
		return
	var changed := id != char_id
	char_id = id
	_shown_card = null
	_link_focus()
	_refresh()
	if changed:
		_portrait.show_character(id, not Save.owns(id))
	_prompts(false)


func _refresh() -> void:
	var levels := 0
	var mastered := 0
	for id: String in _rows:
		var s := Mastery.status(id)
		levels += int(s.level)
		mastered += int(int(s.level) >= int(s.max))
		var row: Row = _rows[id]
		row.show_status(id, s, Save.owns(id))
		row.selected = id == char_id
		if id == char_id:
			status = s
	_total.text = "Total level %d of %d   ·   %d mastered" % [levels, _rows.size() * Catalog.max_level(), mastered]
	if status.is_empty():
		return
	var worn := _shop.gear_for(char_id)
	for i in _cards.size():
		var reward: Dictionary = status.rewards[i]
		_cards[i].show_reward(char_id, reward, worn.get(reward.category, "") == reward.id)
	var top := int(status.level) >= int(status.max)
	var col := Emblem.colors(char_id)
	Kit.fit(_name, Kit.char_name(char_id).to_upper(), &"h1", _name.size.x)
	_name.add_theme_font_size_override(&"font_size", mini(_name.get_theme_font_size(&"font_size"), 66))
	var honor := Catalog.title(Catalog.item_id(char_id))
	Kit.fit(_title, honor if top else str(Content.character(char_id).get("rank", "")), &"label", _title.size.x)
	_title.add_theme_color_override(&"font_color", col.glow if top else T.PAPER_DIM)
	Kit.fit(_level, "LEVEL %d" % int(status.level), &"num_l", _level.size.x - 36)
	_level.add_theme_font_size_override(&"font_size", mini(_level.get_theme_font_size(&"font_size"), 60))
	Kit.fit(_next, "Highest level reached" if top else "%s of %s XP to level %d" % [Kit.comma(int(status.into)), Kit.comma(int(status.needed)), int(status.level) + 1], &"body", _next.size.x)
	_show_fighter(_shown_card)
	_set_note(_shown_card)
	for c: CanvasItem in [_stage, _badge, _road, _challenges]:
		c.queue_redraw()


# ---- Rewards ----

func _enter_rewards() -> void:
	_cards[0].grab_focus()


func _try_on(card: Card) -> void:
	_shown_card = card
	_show_fighter(card)
	_set_note(card)
	_prompts(true)


## The fighter in their saved equipment, with the focused reward on top.
func _show_fighter(card: Card) -> void:
	var gear := _shop.gear_for(char_id)
	if card != null:
		gear[card.reward.category] = card.reward.id
	var owned := Save.owned_rarities(char_id)
	_preview.show_fighter(char_id, owned[-1] if not owned.is_empty() else Kit.default_rarity(char_id), false, T.PAPER, gear)
	if card != null:
		_preview.preview_equipment(PREVIEWS[card.reward.category], true)
	_badge.queue_redraw()


func _set_note(card: Card) -> void:
	var text := "Select a reward to try it on"
	if card != null:
		if not card.reward.unlocked:
			text = "Reach level %d to unlock. This is a preview." % int(card.reward.level)
		elif not Save.owns(char_id):
			text = "Unlocked. Own %s to equip it." % Kit.char_name(char_id)
		else:
			text = "Equipped. Select again to remove it." if card.equipped else "Unlocked. Select to equip it."
	Kit.fit(_note, text, &"small", _note.size.x, 16)


func _press(card: Card) -> void:
	if not card.reward.unlocked or not Save.owns(char_id):
		Kit.ui_sound(&"error")
		_set_note(card)
		return
	var result := _shop.equip(char_id, str(card.reward.category), "" if card.equipped else str(card.reward.id))
	if result.get("ok") != true:
		App.toast("The change could not be saved. Try again.", &"error")
	_refresh()


func _prompts(in_rewards: bool) -> void:
	footer([[&"nav", "Choose"], [&"ui_accept", "Equip" if in_rewards else "Rewards"], [&"ui_cancel", "Fighters" if in_rewards else "Back", _back]])


func _back() -> void:
	if not handle_back():
		App.back()


# ---- Layout ----

func _layout() -> void:
	if _challenges == null or size.x < 1.0:
		return
	var bottom := size.y - T.MARGIN_BOTTOM - 20.0
	var h := bottom - TOP
	_scroll.position = Vector2(T.MARGIN_X, TOP)
	_scroll.size = Vector2(LIST_W, h)
	var right := size.x - T.MARGIN_X - SIDE_W
	var stage_x := T.MARGIN_X + LIST_W + GAP
	_stage.position = Vector2(stage_x, TOP)
	_stage.size = Vector2(right - GAP - stage_x, h)
	var w := _stage.size.x
	_portrait.position = Vector2(0, 0)
	_portrait.size = Vector2(w, h - 150)
	_name.position = Vector2(24, 14)
	_name.size = Vector2(w - 200, 72)
	_title.position = Vector2(26, 100)
	_title.size = Vector2(w - 200, 38)
	_badge.position = Vector2(w - 164, 16)
	_badge.size = Vector2(148, 148)
	_preview.position = Vector2(0, 150)
	_preview.size = Vector2(w, h - 150 - 178)
	_preview.zoom = minf(2.35, (_preview.size.y - 20.0) / 205.0)
	_level.position = Vector2(24, h - 152)
	_level.size = Vector2(w * 0.46, 70)
	_next.position = Vector2(w * 0.46, h - 142)
	_next.size = Vector2(w * 0.54 - 24, 50)
	_road.position = Vector2(24, h - 74)
	_road.size = Vector2(w - 48, 62)

	_rewards_head.position = Vector2(right, TOP - 6)
	_rewards_head.size = Vector2(180, 44)
	_note.position = Vector2(right + 190, TOP - 6)
	_note.size = Vector2(SIDE_W - 190, 44)
	var card := Vector2((SIDE_W - 24.0) / 3.0, clampf((h - 46.0 - 12.0 - 60.0 - 318.0) * 0.5, 168.0, 250.0))
	for i in _cards.size():
		_cards[i].position = Vector2(right + float(i % 3) * (card.x + 12.0), TOP + 46.0 + float(i / 3) * (card.y + 12.0))
		_cards[i].size = card
	var y := TOP + 46.0 + card.y * 2.0 + 12.0 + 14.0
	_challenges_head.position = Vector2(right, y)
	_challenges_head.size = Vector2(SIDE_W, 42)
	_challenges.position = Vector2(right, y + 46)
	_challenges.size = Vector2(SIDE_W, bottom - y - 46)
	_link_focus()
	if not status.is_empty():
		_refresh()


func _link_focus() -> void:
	for id: String in _rows:
		(_rows[id] as Row).focus_neighbor_right = _cards[0].get_path()
	for i in _cards.size():
		var card := _cards[i]
		if i % 3 == 0:
			card.focus_neighbor_left = (_rows[char_id] as Row).get_path() if _rows.has(char_id) else NodePath()
		card.focus_neighbor_top = _cards[i - 3].get_path() if i >= 3 else card.get_path()
		card.focus_neighbor_bottom = _cards[i + 3].get_path() if i < 3 else card.get_path()


func _process(delta: float) -> void:
	if not status.is_empty() and int(status.level) >= int(status.max) and not T.reduced_motion():
		_clock += delta
		_badge.queue_redraw()


# ---- Drawing ----

func _draw_stage() -> void:
	if status.is_empty():
		return
	var col := Emblem.colors(char_id)
	var r := Rect2(Vector2.ZERO, _stage.size)
	_stage.draw_rect(r, Color(T.INK_2, 0.94))
	var floor_y := _preview.position.y + _preview.size.y
	var center := Vector2(r.size.x * 0.5, floor_y - _preview.size.y * 0.5)
	for i in 7:
		_stage.draw_circle(center, _preview.size.y * (0.62 - float(i) * 0.07), Color(col.b, 0.075), true, -1.0, true)
	_stage.draw_line(Vector2(24, floor_y), Vector2(r.size.x - 24, floor_y), Color(col.a, 0.7), 2.0)
	T.draw_stitch(_stage, Vector2(24, floor_y + 7), Vector2(r.size.x - 24, floor_y + 7), Color(col.a, 0.5))
	_stage.draw_rect(r.grow(-1.0), T.LINE, false, 2.0)
	_stage.draw_rect(Rect2(0, 0, 8, r.size.y), col.a)


func _draw_badge() -> void:
	if not status.is_empty():
		Emblem.draw(_badge, Rect2(Vector2.ZERO, _badge.size), char_id, int(status.level), float(status.ratio), -1.0 if T.reduced_motion() else _clock)


## A belt from level 1 to 25 with a knot at every milestone.
func _draw_road() -> void:
	if status.is_empty():
		return
	var col := Emblem.colors(char_id)
	var top := float(int(status.max) - 1)
	var w := _road.size.x - 32.0
	var x := func(level: float) -> float: return 16.0 + w * (level - 1.0) / top
	var done: float = x.call(minf(float(status.level) + float(status.ratio), float(status.max)))
	_road.draw_line(Vector2(16, 18), Vector2(16 + w, 18), T.LINE_SOFT, 14.0)
	_road.draw_line(Vector2(16, 18), Vector2(done, 18), col.a, 14.0)
	T.draw_stitch(_road, Vector2(20, 18), Vector2(12 + w, 18), Color(T.PAPER, 0.3), 1.5)
	var f := T.font(&"num")
	for level: int in [1, 5, 10, 15, 20, 25]:
		var at := Vector2(x.call(float(level)), 18)
		var reached := int(status.level) >= level
		_road.draw_circle(at, 14, T.INK, true, -1.0, true)
		_road.draw_circle(at, 11, col.glow if reached else T.LINE, true, -1.0, true)
		Kit.text_c(_road, f, at + Vector2(0, 32), str(level), mini(T.scaled(22), 28), T.PAPER if reached else T.PAPER_MUTE)


func _draw_challenges() -> void:
	if status.is_empty():
		return
	var col := Emblem.colors(char_id)
	var list: Array = status.challenges
	var gap := 8.0
	var h := minf(96.0, (_challenges.size.y - gap * 2.0) / 3.0)
	var w := _challenges.size.x
	var f := T.font(&"display")
	var bf := T.font(&"body")
	var nf := T.font(&"num")
	for i in list.size():
		var c: Dictionary = list[i]
		var y := float(i) * (h + gap)
		var r := Rect2(0, y, w, h)
		_challenges.draw_rect(r, Color(T.INK_2, 0.94))
		_challenges.draw_rect(Rect2(0, y, 5, h), T.GOLD if c.done else col.a)
		var right := "Done" if c.done else "+%d XP" % int(c.xp)
		var px := mini(T.scaled(26), 32)
		var rw := nf.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		_challenges.draw_string(nf, Vector2(w - rw - 18, y + h * 0.36), right, HORIZONTAL_ALIGNMENT_LEFT, -1, px, T.GOLD)
		_challenges.draw_string(f, Vector2(22, y + h * 0.36), str(c.name), HORIZONTAL_ALIGNMENT_LEFT, w - rw - 60, Kit.fit_px(f, str(c.name), mini(T.scaled(28), 34), w - rw - 60), T.PAPER)
		var count := "%s / %s" % [Kit.comma(int(c.have)), Kit.comma(int(c.target))]
		var cpx := mini(T.scaled(22), 28)
		var cw := nf.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, cpx).x
		_challenges.draw_string(nf, Vector2(w - cw - 18, y + h * 0.68), count, HORIZONTAL_ALIGNMENT_LEFT, -1, cpx, T.PAPER_DIM)
		_challenges.draw_string(bf, Vector2(22, y + h * 0.68), str(c.text), HORIZONTAL_ALIGNMENT_LEFT, w - cw - 60, Kit.fit_px(bf, str(c.text), mini(T.scaled(21), 27), w - cw - 60), T.PAPER_DIM)
		var bar := Rect2(22, y + h - 15, w - 40, 7)
		_challenges.draw_rect(bar, T.LINE_SOFT)
		_challenges.draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(c.have) / maxf(1.0, float(c.target)), bar.size.y)), T.GOLD if c.done else col.a)
