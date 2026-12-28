extends "res://UI/widgets/screen.gd"
## Daily login bonus: the reward, the claim button and the time until the next one. Rules belong to Daily.

const Daily := preload("res://Scripts/story/daily.gd")
const COINS := 9
const BURST := 26
const BURST_SECONDS := 1.3

var _stage: Control
var _amount: Label
var _status: Label
var _countdown: Label
var _claim: Button
var _back: Button
var _coin: Texture2D
var _time := 0.0
var _burst := -1.0
var _ready_now := false
var _shown_second := -1
var _error := ""


func _ready() -> void:
	bg = &"dim"
	_coin = T.ui_art("coin.webp")
	header("Daily Bonus", true)
	footer([[&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])


func enter(_args: Dictionary) -> void:
	AudioDirector.play_music(&"menu")
	var row := T.hbox(72)
	body().add_child(row)
	_stage = Control.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.custom_minimum_size = Vector2(680, 0)
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.draw.connect(_draw_stage)
	row.add_child(_stage)

	var side := T.vbox(12)
	side.custom_minimum_size.x = 720
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(side)
	side.add_child(T.label("Today's reward", &"h3", T.PAPER_DIM))
	_amount = T.label(Coins.grouped(Daily.REWARD), &"num_xl", T.GOLD)
	side.add_child(_amount)
	side.add_child(T.label("Golden coins", &"h2"))
	side.add_child(Belt.make(720))
	_status = T.paragraph("", 720, &"body", T.PAPER)
	side.add_child(_status)
	_countdown = T.label("", &"num", T.PAPER_DIM)
	side.add_child(_countdown)
	_claim = Btn.make("Claim", &"primary", _on_claim)
	_claim.set(&"press_sound", &"")
	_claim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var buttons := T.hbox(16)
	buttons.add_child(_claim)
	_back = Btn.make("Back", &"secondary", App.back)
	_back.set(&"press_sound", &"")
	buttons.add_child(_back)
	side.add_child(buttons)
	side.add_child(T.paragraph("One bonus each day. Missed days do not matter. A new day starts at 00:00 UTC, read from this computer's clock.", 720, &"small", T.PAPER_MUTE))
	_refresh()


func leave() -> void:
	set_process(false)


func first_focus() -> Control:
	return _claim if _ready_now else _back


func _on_claim() -> void:
	var result := Daily.claim()
	_error = ""
	match String(result["reason"]):
		"claimed":
			AudioDirector.play_ui(&"confirm")
			_burst = -1.0 if T.reduced_motion() else 0.0
		"save":
			_error = "The bonus could not be saved, so it was not claimed. Try again."
		"full":
			_error = "Your balance has no room for the whole bonus. Spend some coins first."
	if _error != "":
		AudioDirector.play_ui(&"error")
	_refresh()
	if not _ready_now:
		_back.grab_focus()


func _refresh() -> void:
	var was_ready := _ready_now
	_ready_now = Daily.available()
	if _ready_now != was_ready and _ready_now:
		_burst = -1.0
	_claim.disabled = not _ready_now
	_claim.focus_mode = Control.FOCUS_ALL if _ready_now else Control.FOCUS_NONE
	_claim.text = "Claim" if _ready_now else "Claimed"
	_amount.add_theme_color_override(&"font_color", T.GOLD if _ready_now else T.PAPER_MUTE)
	if not _ready_now:
		_error = ""
	_status.text = _error if _error != "" else ("Your bonus is ready." if _ready_now else "Claimed. Come back for the next one.")
	var left := Daily.seconds_left()
	_countdown.text = "Ready now" if _ready_now else "Next in %02d:%02d:%02d" % [left / 3600, (left / 60) % 60, left % 60]
	_stage.queue_redraw()


func _process(delta: float) -> void:
	if _stage == null:
		return
	var second := Daily.now()
	if second != _shown_second:
		_shown_second = second
		_refresh()
	if T.reduced_motion():
		return
	_time += delta
	if _burst >= 0.0:
		_burst += delta
		if _burst > BURST_SECONDS:
			_burst = -1.0
	_stage.queue_redraw()


func _draw_stage() -> void:
	var center := _stage.size * 0.5
	var dim := 1.0 if _ready_now or _burst >= 0.0 else 0.45
	for i in 5:
		_stage.draw_circle(center, 300.0 - i * 40.0, Color(T.GOLD, (0.022 + 0.008 * sin(_time * 1.6)) * dim), true, -1.0, true)
	_stage.draw_arc(center, 306.0, 0, TAU, 96, Color(T.GOLD_DEEP, 0.6 * dim), 2.0, true)
	for i in COINS:
		var angle := TAU * i / COINS + _time * 0.25
		var bob := sin(_time * 1.8 + i * 1.3) * 10.0
		_draw_coin(center + Vector2.from_angle(angle) * 232.0 + Vector2(0, bob), 34.0, cos(_time * 1.5 + i), dim)
	_draw_coin(center + Vector2(0, sin(_time * 1.4) * 8.0), 120.0, cos(_time * 0.9), dim)
	if _burst < 0.0:
		return
	var t := _burst / BURST_SECONDS
	for i in BURST:
		# The golden angle spreads the coins evenly without random numbers.
		var way := Vector2.from_angle(i * 2.39996)
		var at := center + way * (140.0 + 90.0 * (i % 4)) * ease(t, 0.35) + Vector2(0, 260.0 * t * t)
		_draw_coin(at, 20.0, cos(_burst * 9.0 + i), 1.0 - t)


## `turn` from -1 to 1 squeezes the width, so the coin looks like it spins.
func _draw_coin(at: Vector2, radius: float, turn: float, alpha: float) -> void:
	_stage.draw_set_transform(at, 0.0, Vector2(maxf(0.16, absf(turn)), 1.0))
	if _coin != null:
		_stage.draw_texture_rect(_coin, Rect2(-radius, -radius, radius * 2.0, radius * 2.0), false, Color(1, 1, 1, alpha))
	else:
		_stage.draw_circle(Vector2.ZERO, radius, Color(T.GOLD_DEEP, alpha), true, -1.0, true)
		_stage.draw_circle(Vector2.ZERO, radius * 0.9, Color(T.GOLD, alpha), true, -1.0, true)
		_stage.draw_rect(Rect2(-radius * 0.26, -radius * 0.26, radius * 0.52, radius * 0.52), Color(T.GOLD_DEEP, alpha))
	_stage.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
