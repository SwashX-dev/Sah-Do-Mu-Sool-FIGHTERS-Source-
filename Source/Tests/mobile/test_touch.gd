extends SceneTree
## Feed the same raw unscaled window events received from mobile. No device
## polling, input injection, wall clock delays or changes to the user's settings.
const Harness := preload("res://Tests/meta/harness.gd")
const Pad := preload("res://UI/mobile/touch_controls.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const Reader := preload("res://Scripts/core/controls.gd")
var t := Harness.new()
var c: Reader
var pad: Pad

class Fight extends Node:
	var paused := false
	var menu_has_input := false
	var _done := false
	var local_slot := 0
	var cfg := {"weapons": true, "ultimates": true}
	var hud := {"_plates": [{"can_pick_up": true}]}
	var sim := {"S": PackedInt64Array()}


func _initialize() -> void:
	_run.call_deferred()


func _touch(index: int, at: Vector2, pressed := true, cancel := false) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = root.get_final_transform() * at
	e.pressed = pressed
	e.canceled = cancel
	c.handle_event(e)


func _drag(index: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = root.get_final_transform() * at
	c.handle_event(e)


func _run() -> void:
	await process_frame
	c = root.get_node("Controls")
	c.use_single_player_devices()
	c.release_all()
	t.check((c.touch != null) == preload("res://UI/theme/ui_theme.gd").mobile, "only mobile starts with touch controls")
	var safe := Rect2(47, 0, 750, 369)
	t.check(Pad.canvas_safe_rect(Vector2(1688, 780), Rect2(0, 0, 844, 390), safe) == Rect2(94, 0, 1500, 738), "Retina CSS pixels convert to backing pixels")
	t.check(Pad.canvas_safe_rect(Vector2(1500, 738), safe, safe) == Rect2(0, 0, 1500, 738), "a pre-inset web canvas has no second margin")
	t.check(Pad.canvas_safe_rect(Vector2(1500, 738), Rect2(), safe) == Rect2(0, 0, 1500, 738), "transient zero-sized canvas has a usable fallback")
	if c.touch == null:
		c.touch = Pad.new()
		c.add_child(c.touch)
	pad = c.touch
	var view := Fight.new()
	root.add_child(view)
	view.sim.S.resize(C.H.SIZE + C.F.SIZE)
	pad.bind_match(view)
	pad._process(0.0)
	for area in [Rect2(0,0,1920,1080), Rect2(95,0,2214,1014), Rect2(0,50,1260,670), Rect2(40,0,800,560), Rect2(0,0,2240,990)]:
		pad.layout(area)
		for bit: int in pad.buttons:
			var pos: Vector2 = pad.buttons[bit]
			var r: float = pad.BUTTONS[bit].z * pad.unit
			t.check(area.encloses(Rect2(pos - Vector2.ONE * r, Vector2.ONE * r * 2)) and pad.hit(pos) == bit, "button %d inside %s" % [bit, area])
			for other: int in pad.buttons:
				if other > bit:
					t.check(pos.distance_to(pad.buttons[other]) > r + pad.BUTTONS[other].z * pad.unit, "non-overlapping %d and %d" % [bit, other])
		pad.reset()
		_touch(11, pad.stick + Vector2(120,0) * pad.unit)
		_touch(12, pad.buttons[C.IN_JUMP])
		_touch(5, pad.buttons[C.IN_HEAVY])
		t.check(c._read_raw(0) == C.IN_RIGHT | C.IN_JUMP | C.IN_HEAVY, "move + jump + attack")
		t.check(c._read_raw(1) == 0, "local player two isolated")
		_drag(11, pad.stick + Vector2(0,125) * pad.unit)
		_touch(12, Vector2.ZERO, false)
		for i in 20:
			t.check(c._read_raw(0) == C.IN_DOWN | C.IN_HEAVY, "charge through directional change")
		_drag(5, pad.buttons[C.IN_BLOCK])
		t.check(c._read_raw(0) == C.IN_DOWN | C.IN_BLOCK, "roll from charge to block")
		_drag(5, area.get_center())
		t.check(c._read_raw(0) == C.IN_DOWN, "slide clear releases")
		_drag(11, pad.stick + Vector2(45,0) * pad.unit)
		t.check(c._read_raw(0) == C.IN_RIGHT | C.IN_WALK, "light tilt walks")
		_drag(11, pad.stick - Vector2(160,0) * pad.unit)
		t.check(c._read_raw(0) == C.IN_LEFT | C.IN_SPRINT, "full tilt sprints")
		_touch(11, Vector2.ZERO, false)
		t.check(c._read_raw(0) == 0, "release outside")
	pad.reset()
	for i in 2:
		_touch(2, pad.buttons[C.IN_JUMP])
		_touch(2, Vector2.ZERO, false)
	for i in 2:
		t.check(c._read_raw(0) == C.IN_JUMP and c._read_raw(0) == 0, "quick taps separated into jump edges")
	_touch(4, pad.stick + Vector2(0, -120) * pad.unit)
	_touch(5, pad.buttons[C.IN_SPECIAL])
	_touch(4, Vector2.ZERO, false)
	_touch(5, Vector2.ZERO, false)
	t.check(c._read_raw(0) == C.IN_UP | C.IN_SPECIAL and c._read_raw(0) == 0, "sub-tick recovery chord keeps direction")
	for side: int in [-1, 1]:
		_touch(4, pad.stick + Vector2(120 * side, 0) * pad.unit)
		_touch(5, pad.buttons[C.IN_SPECIAL])
		_touch(4, Vector2.ZERO, false)
		_touch(5, Vector2.ZERO, false)
	for direction: int in [C.IN_LEFT, C.IN_RIGHT]:
		t.check(c._read_raw(0) == direction | C.IN_SPECIAL and c._read_raw(0) == 0, "queued chords retain their own direction")
	_touch(3, pad.buttons[C.IN_LIGHT])
	_drag(3, pad.buttons[C.IN_ULTIMATE])
	_drag(3, pad.buttons[C.IN_WEAPON])
	_touch(3, Vector2.ZERO, false)
	t.check(c._read_raw(0) == C.IN_LIGHT and c._read_raw(0) == 0, "swiping past ultimate and drop cannot spend them")
	_touch(3, pad.buttons[C.IN_ULTIMATE])
	t.check(c._read_raw(0) == C.IN_ULTIMATE, "intentional ultimate tap still works")
	_touch(3, Vector2.ZERO, false)
	_touch(3, pad.pause_at)
	t.check(pad.pause_held(), "a pressed pause button gives immediate feedback")
	_drag(3, pad.area.get_center())
	t.check(not pad.pause_held(), "sliding off pause disarms it")
	_touch(3, pad.pause_at, false)
	_touch(4, pad.pause_at)
	_touch(4, pad.pause_at, false, true)
	await process_frame
	t.check(pad.visible and c._read_raw(0) == 0, "sliding away or canceling does not pause")
	_touch(5, pad.buttons[C.IN_BLOCK])
	_touch(6, pad.buttons[C.IN_BLOCK])
	_touch(5, Vector2.ZERO, false)
	t.check(c._read_raw(0) == C.IN_BLOCK, "second finger keeps block")
	_touch(6, Vector2.ZERO, false, true)
	t.check(c._read_raw(0) == 0, "cancel clears block")
	_touch(2, pad.buttons[C.IN_GRAB])
	_touch(8, pad.buttons[C.IN_LIGHT])
	c._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	t.check(c._read_raw(0) == 0 and pad.down == 0, "background clears held and buffered buttons")
	_touch(8, pad.buttons[C.IN_LIGHT])
	c.add_pad(201, "Virtual", "test_android")
	var b := InputEventJoypadButton.new()
	b.device = 201
	b.button_index = JOY_BUTTON_A
	b.pressed = true
	c.handle_event(b)
	t.check(pad.pad_active and not pad.visible and c._read_raw(0) == C.IN_JUMP, "gamepad takes control")
	_touch(8, pad.buttons[C.IN_BLOCK], true, true)
	_drag(8, pad.buttons[C.IN_SPECIAL])
	t.check(pad.pad_active and not pad.visible, "stale drag and canceled touches leave gamepad prompts in place")
	b.pressed = false
	c.handle_event(b)
	_touch(8, pad.buttons[C.IN_LIGHT])
	t.check(not pad.pad_active and c._read_raw(0) == C.IN_LIGHT, "first tap returns control")
	_touch(8, Vector2.ZERO, false)
	var motion := InputEventJoypadMotion.new()
	motion.device = 201
	motion.axis = JOY_AXIS_LEFT_X
	motion.axis_value = 0.1
	c.handle_event(motion)
	t.check(not pad.pad_active and c._read_raw(0) == 0, "stick drift cannot hide touch buttons")
	motion.axis_value = 0.8
	c.handle_event(motion)
	t.check(pad.pad_active, "intentional stick movement swaps to pad")
	_touch(3, pad.buttons[C.IN_BLOCK])
	motion.axis_value = 0.79
	c.handle_event(motion)
	t.check(not pad.pad_active and pad.down == C.IN_BLOCK, "held stick noise cannot steal control back")
	motion.axis_value = 0.0
	c.handle_event(motion)
	motion.axis = JOY_AXIS_TRIGGER_RIGHT
	motion.axis_value = 0.4
	c.handle_event(motion)
	t.check(pad.pad_active and c._read_raw(0) == C.IN_DODGE, "trigger crossing its binding threshold takes control")
	c.remove_pad(201)
	pad._process(0.0)
	t.check(not pad.pad_active and pad.visible and c._read_raw(0) == 0, "disconnect restores neutral touch controls immediately")
	c.add_pad(202, "Xbox", "test_second")
	c.assign(1, {"type": "pad", "id": 202})
	b.device = 202
	b.pressed = true
	c.handle_event(b)
	t.check(not pad.pad_active and c._read_raw(0) == 0 and c._read_raw(1) == C.IN_JUMP, "a second player cannot steal the touch seat")
	c.remove_pad(202)
	c.use_single_player_devices()
	_touch(1, pad.buttons[C.IN_HEAVY])
	view.paused = true
	pad._process(0.0)
	t.check(c._read_raw(0) == 0 and not pad.visible, "pause clears held controls")
	view.paused = false
	view.hud._plates[0].can_pick_up = false
	pad._process(0.0)
	t.check(pad.hit(pad.buttons[C.IN_WEAPON]) == 0, "no pickup out of range")
	view.sim.S[C.H.SIZE+C.F.WEAPON] = 1
	pad._process(0.0)
	t.check(pad.armed and pad.hit(pad.buttons[C.IN_WEAPON]) == C.IN_WEAPON, "pickup becomes discard")
	_touch(1, pad.buttons[C.IN_WEAPON])
	view.sim.S[C.H.SIZE+C.F.WEAPON] = 0
	pad._process(0.0)
	t.check(c._read_raw(0) == 0 and not pad.down, "a disappearing weapon action drops its buffered press")
	_touch(1, pad.buttons[C.IN_HEAVY])
	view.menu_has_input = true
	t.check(not pad.in_game() and c._read_raw(0) == 0, "online menu protects the current draft")
	view.menu_has_input = false
	t.check(c._read_raw(0) == 0, "no buffered attack after a modal between redraws")
	view.queue_free()
	pad.queue_free()
	c.touch = null
	await process_frame
	t.finish(self)
