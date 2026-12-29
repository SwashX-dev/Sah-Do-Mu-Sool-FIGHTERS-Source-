extends SceneTree
## Feed the same raw unscaled window events received from Android. No device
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
	t.check(c.touch == null or OS.has_feature("android"), "desktop starts without touch controls")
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
	b.pressed = false
	c.handle_event(b)
	_touch(8, pad.buttons[C.IN_LIGHT])
	t.check(not pad.pad_active and c._read_raw(0) == C.IN_LIGHT, "first tap returns control")
	c.remove_pad(201)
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
	view.menu_has_input = true
	t.check(not pad.in_game(), "online menu protects the current draft")
	view.queue_free()
	pad.queue_free()
	c.touch = null
	await process_frame
	t.finish(self)
