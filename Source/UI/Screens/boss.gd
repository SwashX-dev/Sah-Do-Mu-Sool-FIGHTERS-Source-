extends "res://UI/widgets/screen.gd"
@warning_ignore_start("integer_division")
## Challenge the Grandmaster. Four ways to face Master George without owning him. Nothing here unlocks him.

const Boss := preload("res://Scripts/story/boss_progress.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const MASTER := "mastergeorge"
const BEST := {"longest_ticks": "Longest stand", "best_damage": "Highest damage", "best_ticks": "Best time"}

static var _fighter := ""
static var _partner := "noel"
static var _second := "cpu"

var _modes: Array = []
var _buttons: Array[Button] = []
var _selected := 0
var _art: Control
var _name: Label
var _about: Label
var _objective: Label
var _record: Label
var _rewards: Button
var _coop: VBoxContainer
var _start: Button
var _badge_row: Control
var _scenery: Texture2D
var _clock := 0.0


func _ready() -> void:
	bg = &"dim"


func enter(args: Dictionary = {}) -> void:
	AudioDirector.play_music(&"instructors_trial" if ResourceLoader.exists("res://Audio/Music/instructors_trial.ogg") else &"temple")
	_modes = Boss.modes()
	Achievements.sync()
	var total := Boss.totals()
	var top := header("Challenge the Grandmaster")
	var heading := top.get_child(0) as Label
	heading.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"poster"), heading.text, T.fs(&"title"), 1000))
	var stats := T.label("%d fights   %d won" % [total["attempts"], total["wins"]], &"small", T.PAPER_DIM)
	stats.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"body"), stats.text, T.fs(&"small"), 230))
	top.add_child(stats)
	_rewards = Btn.make("Trial Rewards", &"secondary", _show_rewards)
	_rewards.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rewards.add_theme_font_size_override(&"font_size", mini(T.fs(&"button"), 36))
	top.add_child(_rewards)
	var columns := T.hbox(26)
	body(0, 166).add_child(columns)
	var left := T.vbox(10)
	left.custom_minimum_size.x = 560
	columns.add_child(left)
	for i in _modes.size():
		var b := Btn.make(str(_modes[i]["title"]), &"secondary", _pick.bind(i))
		b.name = "Mode_" + str(_modes[i]["id"])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 84
		b.focus_entered.connect(_select.bind(i))
		left.add_child(b)
		_buttons.append(b)
	var online := Btn.make("Online Cooperative Trial", &"secondary", func() -> void:
		App.goto(&"coop", {"mode": "trials"}))
	online.name = "OnlineTrial"
	online.alignment = HORIZONTAL_ALIGNMENT_LEFT
	left.add_child(online)
	left.add_child(T.spacer(0, 6))
	left.add_child(T.label("BADGES", &"button", T.PAPER_MUTE))
	_badge_row = Control.new()
	_badge_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_badge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_row.draw.connect(_draw_badges)
	_badge_row.resized.connect(_badge_row.queue_redraw)
	left.add_child(_badge_row)
	var right := T.vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(right)
	_art = Control.new()
	_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art.clip_contents = true
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.draw.connect(_draw_art)
	right.add_child(_art)
	var caption := T.vbox(8)
	T.full(caption)
	caption.anchor_right = 0.6
	caption.offset_left = 34
	caption.alignment = BoxContainer.ALIGNMENT_CENTER
	_art.add_child(caption)
	_name = _wrapped(&"h2", T.PAPER)
	caption.add_child(_name)
	_about = _wrapped(&"body", T.PAPER_DIM)
	caption.add_child(_about)
	_objective = _wrapped(&"body", T.PAPER)
	caption.add_child(_objective)
	_record = _wrapped(&"label", T.GOLD)
	caption.add_child(_record)
	var picks := _fighters()
	right.add_child(Cycler.make("Your fighter", picks, _fighter, func(v: Variant) -> void: _fighter = str(v)))
	_coop = T.vbox(0)
	right.add_child(_coop)
	_coop.add_child(Cycler.make("Second player", _seconds(), _second, func(v: Variant) -> void:
		_second = str(v)
		_trial_name()))
	_coop.add_child(Cycler.make("Their fighter", _partners(), _partner, func(v: Variant) -> void: _partner = str(v)))
	_start = Btn.make("Begin Challenge", &"primary", _begin)
	right.add_child(_start)
	footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])
	var wanted := 0
	for i in _modes.size():
		if _modes[i]["id"] == args.get("mode", ""):
			wanted = i
	_selected = -1
	_select(wanted)
	_buttons[0].focus_neighbor_top = _buttons[0].get_path_to(_rewards)


func _show_rewards() -> void:
	var id := "coop" if _modes[_selected]["id"] == "coop" else "solo"
	App.goto(&"achievements", {"id": id})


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


## A friend may borrow any fighter except the one standing across the mat.
func _partners() -> Array:
	var out: Array = []
	for c: Dictionary in Kit.choices(0, true, false):
		if c["char"] != MASTER:
			out.append([c["key"], c["name"]])
	return out


func _seconds() -> Array:
	var out: Array = [["cpu", "CPU Partner Trial"], ["kb2", "Local Cooperative Trial · Keyboard"]]
	if T.mobile:
		out[1][1] = "Local Trial · Touch + keyboard"
	for d: Dictionary in Controls.devices():
		if d["type"] == "pad":
			out.append(["pad%d" % int(d["id"]), str(d["name"])])
	var known := out.any(func(row: Array) -> bool: return row[0] == _second)
	if not known:
		_second = "cpu"
	return out


func first_focus() -> Control:
	return _buttons[maxi(0, _selected)]


func _pick(index: int) -> void:
	_select(index)
	_start.grab_focus()


func _trial_name() -> void:
	if _start != null:
		_start.text = "Solo Trial" if not _coop.visible else ("CPU Partner Trial" if _second == "cpu" else "Local Cooperative Trial")


func _select(index: int) -> void:
	if index == _selected:
		return
	_selected = index
	for i in _buttons.size():
		(_buttons[i] as Btn).set_kind(&"primary" if i == index else &"secondary")
		_buttons[i].focus_neighbor_right = _buttons[i].get_path_to(_start)
	_start.focus_neighbor_left = _start.get_path_to(_buttons[index])
	_rewards.focus_neighbor_bottom = _rewards.get_path_to(_buttons[index])
	var m: Dictionary = _modes[index]
	_name.text = str(m["title"]).to_upper()
	_about.text = str(m["about"])
	_objective.text = str(m["objective"])
	_record.text = _record_text(m)
	if m.id in ["duel", "coop"]:
		var solo: bool = m.id == "duel"
		var earned := Achievements.is_unlocked("solo" if solo else "coop")
		_about.text = "Three stocks. Full strength. Eight minutes." if solo else "Bring a local friend or a dojo partner. Take all three stocks."
		if not solo:
			_objective.text = "One reward per profile, shared on this device."
		var uniform := "Grandmaster Slayer" if solo else "Twin Crimson"
		var amount := "50,000" if solo else "25,000"
		var reward := "%s set earned" % uniform if earned else "First win   +%s coins and the %s set" % [amount, uniform]
		_record.text = reward + "\n" + _record.text
	_coop.visible = m.get("partner") == true
	_trial_name()
	_scenery = null
	var stage := Content.arena(str(m["arena"]))
	_scenery = T.art("%s/%s" % [Content.arena_dir(str(m["arena"])), str(stage.get("thumbnail", "thumbnail.webp"))])
	_art.queue_redraw()


func _record_text(m: Dictionary) -> String:
	var r := Boss.record(m["id"])
	if r["attempts"] == 0:
		return "No attempts yet"
	var best := int(r[m["best"]])
	var shown := "none yet" if best == 0 else ("%d%%" % best if m["best"] == "best_damage" else _time(best))
	return "%s: %s      Won %d of %d" % [BEST[m["best"]], shown, r["wins"], r["attempts"]]


static func _time(ticks: int) -> String:
	return "%d:%02d.%d" % [ticks / 3600, ticks / 60 % 60, ticks % 60 / 6]


func _process(delta: float) -> void:
	_clock += delta
	if _art != null and not T.reduced_motion():
		_art.queue_redraw()


func _draw_art() -> void:
	var area := Rect2(Vector2.ZERO, _art.size)
	_art.draw_rect(area, T.INK_3)
	if _scenery != null:
		var ratio := maxf(area.size.x / _scenery.get_width(), area.size.y / _scenery.get_height())
		var crop := area.size / ratio
		_art.draw_texture_rect_region(_scenery, area, Rect2((_scenery.get_size() - crop) * 0.5, crop))
	var dark := Color(T.INK, 0.96)
	var light := Color(T.INK, 0.15)
	_art.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(area.size.x, 0), area.size, Vector2(0, area.size.y)]),
		PackedColorArray([dark, light, light, dark]))
	var side := minf(area.size.y * 1.02, area.size.x * 0.44)
	var at := Rect2(area.size.x - side, area.size.y - side, side, side)
	var pulse := 0.5 + 0.5 * sin(_clock * 1.8)
	for i in 5:
		_art.draw_circle(at.get_center() + Vector2(0, side * 0.12), side * (0.34 + 0.07 * i), Color(0.74, 0.06, 0.18, 0.075 + 0.02 * pulse), true, -1.0, true)
	var bust := Kit.portrait(MASTER)
	if bust != null:
		_art.draw_texture_rect(bust, at, false)
	_art.draw_rect(Rect2(0, 0, 7, area.size.y), T.RED)


func _draw_badges() -> void:
	var list := Boss.badges()
	var step := minf(62.0, _badge_row.size.y / maxf(1.0, list.size()))
	for i in list.size():
		var owned := Boss.has_badge(list[i]["id"])
		var y := step * (i + 0.5)
		_badge_row.draw_circle(Vector2(22, y), minf(20.0, step * 0.4), T.GOLD if owned else T.INK_4)
		_badge_row.draw_arc(Vector2(22, y), minf(20.0, step * 0.4), 0, TAU, 32, T.GOLD_DEEP if owned else T.LINE, 2.0, true)
		var px := Kit.fit_px(T.font(&"strong"), str(list[i]["name"]), 24, 480)
		_badge_row.draw_string(T.font(&"strong"), Vector2(58, y - 2), str(list[i]["name"]), HORIZONTAL_ALIGNMENT_LEFT, 480, px, T.PAPER if owned else T.PAPER_MUTE)
		var note := str(list[i]["text"]) + ("" if owned else "  (%d coins)" % int(list[i]["reward"]))
		_badge_row.draw_string(T.font(&"strong"), Vector2(58, y + 20), note, HORIZONTAL_ALIGNMENT_LEFT, 480, Kit.fit_px(T.font(&"strong"), note, 19, 480), T.PAPER_MUTE)


## The arguments story_match needs. Separate from the button, so tests start exactly the same fight.
func fight() -> Dictionary:
	var m: Dictionary = _modes[_selected]
	var mission := m.duplicate(true)
	mission.merge({"opponents": [MASTER], "boss": true, "chapter": 3, "music": "crimson_authority", "weapons": true}, true)
	var rows: Array = [_row(_fighter, true)]
	var devices: Array = []
	if m.get("partner") == true:
		var human := _second != "cpu"
		rows.append(_row(_partner, human))
		if not human:
			rows[1]["difficulty"] = "expert"
		else:
			var shared := _second == "kb2"
			devices = [{"type": "keyboard", "profile": "kb1" if shared else "kb_solo"},
				{"type": "keyboard", "profile": "kb2"} if shared else {"type": "pad", "id": int(_second.substr(3))}]
	return {"mission": mission, "boss": m["id"], "difficulty": m["difficulty"], "fighters": rows, "devices": devices}


func _row(key: String, human: bool) -> Dictionary:
	var row := Kit.player_fields(key, Kit.preferred_rarity(key), human)
	row["name"] = Kit.char_name(key)
	row["kind"] = "human" if human else "cpu"
	return row


func _begin() -> void:
	if not App.is_blocked():
		App.goto(&"story_match", fight())
