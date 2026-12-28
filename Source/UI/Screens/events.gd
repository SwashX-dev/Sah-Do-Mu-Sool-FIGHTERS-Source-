extends "res://UI/widgets/screen.gd"
## Release week. Confirmation precedes every animation, signal and change of focus.

const Founders := preload("res://Scripts/meta/founders.gd")
const Medal := preload("res://UI/Screens/events_medal.gd")
const COSMETICS := [
	"OG uniform badge", "Founder uniform", "OG player title",
	"Animated OG frame", "OG weapon skins", "Founder’s victory",
	"Original Player banner", "Golden OG knockout", "OG nameplate",
]

var _medal: Medal
var _clock: Label
var _local: Label
var _week: Control
var _hint: Label
var _action: Button
var _preview: Button
var _back: Button
var _amount: Label
var _rewards: Array[Label] = []
var _busy := false
var _error := ""
var _poll := 0.0
var _celebrate := -1.0
var _shown: Dictionary = {}


func _ready() -> void:
	bg = &"dim"
	var heading := header("OG Founders", true)
	var tag := T.label("RELEASE WEEK   /   2.1", &"h3", T.GOLD)
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.add_child(tag)
	heading.move_child(tag, 1)
	footer([[&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])


func enter(_args: Dictionary) -> void:
	AudioDirector.play_music(&"menu")
	Founders.refresh()
	var row := T.hbox(64)
	body(0, 166).add_child(row)
	_medal = Medal.new()
	_medal.custom_minimum_size.x = 678
	_medal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_medal)
	var info := T.vbox(12)
	info.custom_minimum_size.x = 954
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(info)
	_clock = T.label("", &"num_l", T.GOLD)
	info.add_child(_clock)
	_local = _label("", &"body", T.PAPER_DIM, 31)
	info.add_child(_local)
	_week = Control.new()
	_week.custom_minimum_size.y = 24
	_week.draw.connect(_draw_week)
	info.add_child(_week)
	var loot := T.hbox(20)
	loot.alignment = BoxContainer.ALIGNMENT_CENTER
	var icon := TextureRect.new()
	icon.texture = T.ui_art("coin.webp")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(84, 84)
	loot.add_child(icon)
	_amount = T.label("50,000", &"num_l", T.GOLD)
	_amount.custom_minimum_size.x = 206
	loot.add_child(_amount)
	var tokens := T.vbox(0)
	tokens.add_child(_label("5 × Gold Character Tokens", &"label", T.PAPER, 34))
	tokens.add_child(_label("5 × Gold Rarity Tokens", &"label", T.PAPER, 34))
	loot.add_child(tokens)
	info.add_child(loot)
	info.add_child(Belt.make(954))
	info.add_child(_label("NINE PERMANENT EXCLUSIVES", &"h3", T.GOLD, 38))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 10)
	for name_text: String in COSMETICS:
		var label := _label(name_text, &"label", T.PAPER, 29)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(label)
		_rewards.append(label)
	info.add_child(grid)
	info.add_child(Belt.make(954))
	_hint = _label("", &"body", T.PAPER_DIM, 30)
	info.add_child(_hint)
	var controls := T.hbox(16)
	_action = Btn.make("Claim all", &"primary", _on_action)
	_action.set(&"press_sound", &"")
	_action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview = Btn.make("Preview badge", &"secondary", _open_badge)
	_back = Btn.make("Back", &"secondary", App.back)
	_back.set(&"press_sound", &"")
	for button: Button in [_action, _preview, _back]:
		button.add_theme_font_size_override(&"font_size", mini(T.fs(&"button"), 38))
		controls.add_child(button)
	info.add_child(controls)
	_refresh()


func _label(value: String, style: StringName, color: Color, limit: int) -> Label:
	var l := T.label(value, style, color)
	l.add_theme_font_size_override(&"font_size", mini(T.fs(style), limit))
	return l


func first_focus() -> Control:
	return _preview if _action.disabled else _action


func handle_back() -> bool:
	return _busy


func leave() -> void:
	set_process(false)


func _open_badge() -> void:
	App.goto(&"shop", {"category": "badge", "item": "og"})


func _on_action() -> void:
	if _busy or _action.disabled:
		return
	var state: String = Founders.status().state
	_busy = true
	_error = ""
	_refresh()
	var outcome := ""
	if state == "active":
		outcome = await Founders.claim()
	else:
		await Founders.refresh(true)
	_busy = false
	match outcome:
		"claimed":
			AudioDirector.play_ui(&"reveal_legendary")
			if not T.reduced_motion():
				_celebrate = 0.0
				_medal.celebrate()
				_animate_loot()
		"save": _error = "Couldn’t save. Your rewards are still unclaimed."
		"full": _error = "Make room for all 50,000 coins and 10 tokens first."
		"catalog": _error = "Inventory busy. Try again in a moment."
	if _error != "" or outcome == "offline":
		AudioDirector.play_ui(&"error")
	_refresh()
	first_focus().grab_focus()


func _animate_loot() -> void:
	var sequence := create_tween().set_parallel()
	sequence.tween_method(func(amount: int) -> void:
		_amount.text = Coins.grouped(amount), 0, Founders.GOLD, 0.92).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for i in _rewards.size():
		var label := _rewards[i]
		label.modulate.a = 0.38
		label.add_theme_color_override(&"font_color", T.GOLD)
		sequence.tween_property(label, "modulate:a", 1.0, 0.18).set_delay(0.28 + i * 0.09)
		sequence.tween_property(label, "theme_override_colors/font_color", T.PAPER, 0.45).set_delay(0.6 + i * 0.09)


func _process(delta: float) -> void:
	if _clock == null:
		return
	_poll -= delta
	if _celebrate >= 0.0:
		_celebrate += delta
		if _celebrate > 1.8:
			_celebrate = -1.0
			_refresh()
	if _poll <= 0.0:
		_poll = 0.15
		Founders.refresh()
		if Founders.status() != _shown:
			_refresh()


func _refresh() -> void:
	_shown = Founders.status()
	var state: String = _shown.state
	var claimed: bool = _shown.claimed
	_medal.set_claimed(claimed)
	_week.queue_redraw()
	_clock.text = "Checking release…"
	_local.text = "Seven days from the public release of 2.1."
	_hint.text = "One claim per profile. Connect to verify the time."
	_action.text = "Check again"
	match state:
		"active":
			_clock.text = "Ends in   " + Founders.countdown(_shown.remaining)
			_local.text = "Local end   " + Founders.local_end(_shown.ends)
			_hint.text = "One claim per profile. Keep every reward." if _error == "" else _error
			_action.text = "Claim all"
		"ended":
			_clock.text = "Event ended"
			_local.text = "Ended   " + Founders.local_end(_shown.ends)
			_hint.text = "The seven-day claim window has closed."
			_action.text = "Closed"
		"pending":
			_clock.text = "Awaiting release"
			_hint.text = "Check again when the update goes live."
		"offline":
			_clock.text = "Time unavailable"
			_hint.text = "Connect to GitHub to check the claim window."
	if claimed:
		_action.text = "Claimed"
		_hint.text = "All rewards saved. Equip your badge in the shop."
		_preview.text = "View badge"
		if _celebrate >= 0.0:
			_clock.text = "Welcome, Founder!"
	if _busy or (_shown.checking and not claimed):
		_action.text = "Checking…"
	var focused := _action.has_focus()
	_action.disabled = _busy or claimed or _shown.checking or state == "ended"
	_action.focus_mode = Control.FOCUS_NONE if _action.disabled else Control.FOCUS_ALL
	_back.disabled = _busy
	_preview.disabled = _busy
	if focused and _action.disabled and not _busy:
		_preview.grab_focus()


func _draw_week() -> void:
	var width := (_week.size.x - 6 * 8.0) / 7.0
	var days := float(_shown.get("remaining", 0)) / 86400.0 if _shown.get("state") == "active" else 0.0
	for i in 7:
		var bar := Rect2(i * (width + 8), 8, width, 6)
		_week.draw_rect(bar, T.LINE)
		bar.size.x *= clampf(days - i, 0.0, 1.0)
		_week.draw_rect(bar, T.GOLD)
