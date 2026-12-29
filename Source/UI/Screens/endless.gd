extends "res://UI/widgets/screen.gd"
## Endless Dojo hub: start or continue a run, personal bests, and every upgrade a run can offer.
## args: {mode: "solo"|"partner"|"local"} preselects, {tab: "records"|"upgrades"} opens that page.
@warning_ignore_start("integer_division")

const Run := preload("res://Scripts/endless/endless_run.gd")
const Records := preload("res://Scripts/endless/endless_records.gd")
const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const Tabs := preload("res://UI/widgets/tabs.gd")
const Build := preload("res://UI/widgets/endless_build.gd")
const Cards := preload("res://UI/widgets/endless_cards.gd")
const Summary := preload("res://UI/widgets/endless_summary.gd")
const MASTER := "mastergeorge"
const PAGES := ["play", "records", "upgrades"]
const MODES := [
	["solo", "Solo Run", "One fighter, three stocks, no final wave. Take one upgrade after every victory and see how far the build carries you.", "bridge"],
	["partner", "CPU Partner", "A dojo partner fights beside you and picks upgrades of their own. A partner who falls returns after the wave.", "summit"],
	["local", "Local Co-op", "Two players on this device. Each keeps their own upgrades, stocks and weapon. Waves answer with more opponents.", "courtyard"]]
const MILESTONES := [10, 25, 50, 75, 100, 150, 200, 250, 300]

static var _fighter := ""
static var _partner := "noel"
static var _second := "kb2"
static var _skill := "hard"

var _selected := 0
var _saved := {}
var _tabs: Tabs
var _pages: Array[Control] = []
var _buttons: Array[Button] = []
var _continue: Button
var _discard: Button
var _online: Button
var _start: Button
var _art: Control
var _name: Label
var _about: Label
var _record: Label
var _mate: VBoxContainer
var _skill_row: Control
var _device_row: Control
var _scenery: Texture2D
var _record_scroll: ScrollContainer
var _upgrade_scroll: ScrollContainer


func _ready() -> void:
	bg = &"dim"


func enter(args: Dictionary = {}) -> void:
	AudioDirector.play_music(&"temple")
	_saved = Records.suspended()
	var top := header("Endless Dojo", true)
	top.add_theme_constant_override(&"separation", 40)
	_tabs = Tabs.new()
	_tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_tabs)
	top.move_child(_tabs, 1)
	_tabs.setup(["Play", "Records", "Upgrades"], maxi(0, PAGES.find(args.get("tab", "play"))))
	_tabs.tab_changed.connect(_open_page)
	for build: Callable in [_build_play, _build_records, _build_upgrades]:
		var page := body(0, 166)
		build.call(page)
		_pages.append(page)
	footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"menu_tab_next", "Page"], [&"ui_cancel", "Back", App.back]])
	var wanted := 0
	for i in MODES.size():
		if MODES[i][0] == args.get("mode", ""):
			wanted = i
	_selected = -1
	_select(wanted)
	_open_page(_tabs.current)


func first_focus() -> Control:
	match _tabs.current:
		1:
			return _record_scroll
		2:
			return _upgrade_scroll
	return _continue if _continue != null else _buttons[maxi(0, _selected)]


func handle_back() -> bool:
	if _tabs != null and _tabs.current != 0:
		_tabs.select(0)
		return true
	return false


func _open_page(index: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == index
	if not App.is_blocked():
		var focus := first_focus()
		if focus != null and focus.is_visible_in_tree():
			focus.grab_focus()


# ---------------------------------------------------------------- playing
func _build_play(page: Control) -> void:
	var columns := T.hbox(30)
	page.add_child(columns)
	var left := T.vbox(10)
	left.custom_minimum_size.x = 540
	columns.add_child(left)
	if not _saved.is_empty():
		left.add_child(_saved_panel())
	for i in MODES.size():
		var b := Btn.make(MODES[i][1], &"secondary", _pick.bind(i))
		b.name = "Mode_" + str(MODES[i][0])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 78
		b.focus_entered.connect(_select.bind(i))
		left.add_child(b)
		_buttons.append(b)
	_online = Btn.make("Online Co-op", &"secondary", func() -> void: App.goto(&"coop", {"mode": "endless"}))
	_online.name = "Online"
	_online.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_online.custom_minimum_size.y = 78
	left.add_child(_online)
	if T.text_scale() < 1.2:
		left.add_child(T.spacer(0, 2))
		left.add_child(T.paragraph("Online co-op creates a private room for two. Invite a friend or share the room code.", 540, &"small"))
	var right := T.vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(right)
	_art = Control.new()
	_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art.custom_minimum_size.y = 220
	_art.clip_contents = true
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.draw.connect(_draw_art)
	right.add_child(_art)
	var caption := T.vbox(12)
	T.full(caption)
	caption.anchor_right = 0.62
	caption.offset_left = 34
	caption.alignment = BoxContainer.ALIGNMENT_CENTER
	_art.add_child(caption)
	_name = _wrapped(&"h2", T.PAPER)
	_about = _wrapped(&"body", T.PAPER_DIM)
	_record = _wrapped(&"label", T.GOLD)
	for l: Label in [_name, _about, _record]:
		caption.add_child(l)
	right.add_child(Cycler.make("Your fighter", _fighters(), _fighter, func(v: Variant) -> void:
		_fighter = str(v)
		_art.queue_redraw()))
	_mate = T.vbox(0)
	right.add_child(_mate)
	_mate.add_child(Cycler.make("Partner's fighter", _partners(), _partner, func(v: Variant) -> void:
		_partner = str(v)
		_art.queue_redraw()))
	_skill_row = Cycler.make("Partner's skill", [["normal", "Normal"], ["hard", "Hard"], ["expert", "Expert"]], _skill, func(v: Variant) -> void: _skill = str(v))
	_mate.add_child(_skill_row)
	_device_row = Cycler.make("Second player", _seconds(), _second, func(v: Variant) -> void: _second = str(v))
	_mate.add_child(_device_row)
	_start = Btn.make("Begin Run", &"primary", _begin)
	_start.name = "Begin"
	right.add_child(_start)


func _saved_panel() -> Control:
	var w := Run.wave(_saved)
	var hero: Dictionary = _saved.heroes[0]
	var rows := T.vbox(8)
	rows.add_child(T.label("Run in progress", &"h3", T.GOLD))
	var where: String = "Wave %d cleared, an upgrade is waiting" % _saved.cleared if _saved.phase == "pick" else "Wave %d   ·   %s" % [w.number, w.title]
	var names := PackedStringArray(_saved.heroes.map(func(h: Dictionary) -> String: return h.name))
	rows.add_child(T.paragraph("%s\n%s   ·   %d stocks   ·   %d%%   ·   %d upgrades" % [where, " and ".join(names), hero.stocks, hero.damage / 10, hero.ups.size()], 480, &"small", T.PAPER))
	if _saved.live == 1:
		rows.add_child(T.paragraph("This wave was left unfinished. It starts over and costs %s." % ("one stock" if hero.stocks > 1 else "60% damage"), 480, &"small", T.GOLD))
	var line := T.hbox(12)
	rows.add_child(line)
	_continue = Btn.make("Continue Run", &"primary", _resume)
	_continue.name = "Continue"
	_continue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_continue)
	_discard = Btn.make("End", &"secondary", _give_up)
	_discard.name = "Discard"
	line.add_child(_discard)
	return Panel2.make(rows, &"top", Vector2(24, 18))


func _wrapped(style: StringName, color: Color) -> Label:
	var l := T.label("", style, color)
	l.add_theme_font_size_override(&"font_size", mini(T.fs(style), 50 if style == &"h2" else 32))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## The student first, then every fighter the player owns.
func _fighters() -> Array:
	var out: Array = []
	for c: Dictionary in Kit.choices(0, true, true):
		var row := [c["key"], c["name"] if not c["custom"] else "%s (your fighter)" % c["name"]]
		if c["custom"]:
			out.push_front(row)
		else:
			out.append(row)
	var keys := out.map(func(row: Array) -> String: return str(row[0]))
	if not keys.has(_fighter):
		var own := Kit.custom_key(Custom.active_slot())
		var equipped := str(Save.equipped().get("char", ""))
		_fighter = own if keys.has(own) else (equipped if keys.has(equipped) else str(keys[0]))
	return out


## A partner may borrow any fighter except Master George, who waits at the milestones.
func _partners() -> Array:
	var out: Array = []
	for c: Dictionary in Kit.choices(0, true, false):
		if c["char"] != MASTER:
			out.append([c["key"], c["name"]])
	if not out.any(func(row: Array) -> bool: return row[0] == _partner):
		_partner = str(out[0][0])
	return out


func _seconds() -> Array:
	var out: Array = [["kb2", "Touch + keyboard" if T.mobile else "Shared keyboard"]]
	for d: Dictionary in Controls.devices():
		if d["type"] == "pad":
			out.append(["pad%d" % int(d["id"]), str(d["name"])])
	if not out.any(func(row: Array) -> bool: return row[0] == _second):
		_second = "kb2"
	return out


func _pick(index: int) -> void:
	_select(index)
	_start.grab_focus()


func _select(index: int) -> void:
	if index == _selected:
		return
	_selected = index
	for i in _buttons.size():
		(_buttons[i] as Btn).set_kind(&"primary" if i == index else &"secondary")
		_buttons[i].focus_neighbor_right = _buttons[i].get_path_to(_start)
	_start.focus_neighbor_left = _start.get_path_to(_buttons[index])
	var row: Array = MODES[index]
	_name.text = str(row[1]).to_upper()
	_about.text = row[2]
	var best := Records.best("solo" if row[0] == "solo" else "coop")
	_record.text = "No personal best yet" if best.wave == 0 else "%s:  wave %d with %s" % ["Solo best" if row[0] == "solo" else "Co-op best", best.wave, Kit.char_name(best.char)]
	_mate.visible = row[0] != "solo"
	_skill_row.visible = row[0] == "partner"
	_device_row.visible = row[0] == "local"
	var arena: String = row[3] if not Content.arena(row[3]).is_empty() else "dojo"
	_scenery = T.art("%s/%s" % [Content.arena_dir(arena), str(Content.arena(arena).get("thumbnail", "thumbnail.webp"))])
	_art.queue_redraw()


func _draw_art() -> void:
	var area := Rect2(Vector2.ZERO, _art.size)
	_art.draw_rect(area, T.INK_3)
	if _scenery != null:
		var ratio := maxf(area.size.x / _scenery.get_width(), area.size.y / _scenery.get_height())
		var crop := area.size / ratio
		_art.draw_texture_rect_region(_scenery, area, Rect2((_scenery.get_size() - crop) * 0.5, crop))
	var dark := Color(T.INK, 0.96)
	var light := Color(T.INK, 0.12)
	_art.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(area.size.x, 0), area.size, Vector2(0, area.size.y)]),
		PackedColorArray([dark, light, light, dark]))
	var side := minf(area.size.y, area.size.x * 0.4)
	var pair: bool = MODES[maxi(0, _selected)][0] != "solo"
	if pair:
		var mate := Kit.portrait(_partner)
		if mate != null:
			_art.draw_texture_rect(mate, Rect2(area.size.x - side * 1.42, area.size.y - side * 0.86, side * 0.86, side * 0.86), false, Color(0.72, 0.72, 0.76))
	var bust := Kit.portrait(_fighter)
	if bust != null:
		_art.draw_texture_rect(bust, Rect2(area.size.x - side, area.size.y - side, side, side), false)
	_art.draw_rect(Rect2(0, 0, 7, area.size.y), T.RED)


## The arguments endless_run needs. Separate from the button, so tests start exactly the same run.
func fight() -> Dictionary:
	var mode: String = MODES[_selected][0]
	var heroes: Array = [_row(_fighter, true)]
	var devices: Array = []
	if mode != "solo":
		var mate := _row(_partner, mode == "local")
		mate["difficulty"] = _skill
		heroes.append(mate)
	if mode == "local":
		var shared := _second == "kb2"
		devices = [{"type": "keyboard", "profile": "kb1" if shared else "kb_solo"},
			{"type": "keyboard", "profile": "kb2"} if shared else {"type": "pad", "id": int(_second.substr(3))}]
	return {"run": Run.create(mode, heroes, randi() & 0x7fffffff), "devices": devices}


func _row(key: String, human: bool) -> Dictionary:
	var row := Kit.player_fields(key, Kit.preferred_rarity(key), human)
	row["name"] = Kit.char_name(key)
	row["kind"] = "human" if human else "cpu"
	return row


func _begin() -> void:
	if App.is_blocked():
		return
	var args := fight()
	if args.run.is_empty():
		App.toast("This fighter cannot start a run.", &"error")
		return
	if not _saved.is_empty() and args.run.mode != "local":
		if not await App.confirm("Start a new run?", "Your run at wave %d ends. Its records and coins stay." % _saved.wave, "New Run", "Keep It"):
			return
		if not Records.discard():
			App.toast("The old run could not be ended.", &"error")
			return
	App.goto(&"endless_run", args)


func _resume() -> void:
	if not App.is_blocked():
		App.goto(&"endless_run", {"run": Records.suspended(), "devices": []})


func _give_up() -> void:
	if App.is_blocked() or not await App.confirm("End this run?", "Your run at wave %d ends. Its records and coins stay." % _saved.wave, "End Run", "Keep It"):
		return
	if Records.discard():
		App.goto(&"endless", {"mode": _saved.mode})
	else:
		App.toast("The run could not be ended.", &"error")


# ---------------------------------------------------------------- records
func _build_records(page: Control) -> void:
	var rows := T.vbox(18)
	_record_scroll = T.scroll(_padded(rows))
	_record_scroll.focus_mode = Control.FOCUS_ALL
	page.add_child(_record_scroll)
	var pair := T.hbox(30)
	rows.add_child(pair)
	for kind: String in ["solo", "coop"]:
		var best := Records.best(kind)
		var box := T.vbox(10)
		box.add_child(T.label("Solo" if kind == "solo" else "Co-op", &"h2"))
		if best.wave == 0:
			box.add_child(T.paragraph("Clear a wave to set your first record.", 0))
		else:
			var who := Kit.char_name(best.char)
			if best.partner != "":
				who += " with " + Kit.char_name(best.partner)
			box.add_child(T.label("Wave %d" % best.wave, &"num_l", T.GOLD))
			box.add_child(T.paragraph("%s   ·   %s" % [who, best.date], 0, &"small", T.PAPER))
			for line: Array in [["Longest survival", Summary.clock(best.ticks)], ["Most opponents in a run", Coins.grouped(best.kos)], ["Most damage in a run", Coins.grouped(best.damage) + "%"],
					["Most bosses in a run", str(best.bosses)], ["Highest combo", str(best.combo)], ["Runs", str(best.runs)], ["Opponents defeated in total", Coins.grouped(best.foes)]]:
				box.add_child(_line(line[0], line[1]))
			var build := Build.new()
			box.add_child(build)
			build.show_build(best.ups)
		var panel: Control = Panel2.make(box, &"top", Vector2(30, 24))
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_stretch_ratio = 1.0
		pair.add_child(panel)
	var goals := T.vbox(8)
	goals.add_child(T.label("Milestones", &"h2"))
	var reached := Records.best_wave()
	for n: int in MILESTONES:
		var known: Array = Achievements._catalog.get("wave_%d" % n, ["Wave %d" % n])
		goals.add_child(_line("Wave %d   ·   %s" % [n, known[0]], "Reached" if reached >= n else "%d to go" % (n - reached), T.GOLD if reached >= n else T.PAPER_MUTE))
	rows.add_child(Panel2.make(goals, &"top", Vector2(30, 24)))
	var past := Records.history()
	if not past.is_empty():
		var list := T.vbox(8)
		list.add_child(T.label("Latest runs", &"h2"))
		for row: Dictionary in past:
			list.add_child(_line("%s   ·   %s   ·   %s" % [row.date, "Solo" if row.kind == "solo" else "Co-op", Kit.char_name(row.char)], "Wave %d   ·   %s" % [row.wave, Summary.clock(row.ticks)]))
		rows.add_child(Panel2.make(list, &"top", Vector2(30, 24)))


func _padded(child: Control) -> Control:
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override(&"margin_right", 28)
	pad.add_child(child)
	return pad


func _line(text: String, value: String, color: Color = T.PAPER) -> Control:
	var h := T.hbox(20)
	var l := T.label(text, &"body", T.PAPER_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(l)
	h.add_child(T.label(value, &"label", color))
	return h


# ---------------------------------------------------------------- upgrades
func _build_upgrades(page: Control) -> void:
	var rows := T.vbox(18)
	_upgrade_scroll = T.scroll(_padded(rows))
	_upgrade_scroll.focus_mode = Control.FOCUS_ALL
	page.add_child(_upgrade_scroll)
	rows.add_child(T.paragraph("After every wave you choose one of three. Upgrades last until the run ends and never change your fighter anywhere else.", 0, &"body", T.PAPER))
	for category: String in Upgrades.CATEGORIES:
		var box := T.vbox(8)
		box.add_child(T.label(Upgrades.CATEGORIES[category], &"h2"))
		var ids: Array = Upgrades.CATALOG.keys().filter(func(id: String) -> bool: return Upgrades.CATALOG[id][1] == category)
		ids.sort_custom(func(a: String, b: String) -> bool:
			return Upgrades.RARITIES.find(Upgrades.CATALOG[a][2]) < Upgrades.RARITIES.find(Upgrades.CATALOG[b][2]))
		for id: String in ids:
			var row: Array = Upgrades.CATALOG[id]
			box.add_child(_entry(row[0], Upgrades.RARITY_NAMES[row[2]], Cards.COLORS[row[2]], row[5] + ("" if row[3] == 1 else "  Up to %d times." % row[3])))
		rows.add_child(Panel2.make(box, &"top", Vector2(30, 24)))
	var found := T.vbox(8)
	found.add_child(T.label("Synergies", &"h2"))
	for id: String in Upgrades.SYNERGIES:
		var row: Array = Upgrades.SYNERGIES[id]
		var parts := PackedStringArray()
		for key: String in row[1]:
			parts.append(str(Upgrades.CATALOG[key][0]) + ("" if row[1][key] == 1 else " %d" % row[1][key]))
		found.add_child(_entry(row[0], " + ".join(parts), T.GOLD, row[3]))
	rows.add_child(Panel2.make(found, &"top", Vector2(30, 24)))


func _entry(title: String, tag: String, tint: Color, text: String) -> Control:
	var h := T.hbox(20)
	var l := T.label(title, &"label", T.PAPER)
	l.custom_minimum_size.x = 330
	h.add_child(l)
	var kind := T.label(tag, &"small", tint)
	kind.custom_minimum_size.x = 420 if tag.contains("+") else 190
	kind.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	kind.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(kind)
	var body_text := T.label(text, &"small", T.PAPER_DIM)
	body_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(body_text)
	return h
