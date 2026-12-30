extends CanvasLayer
## Mobile's first local input. Window.window_input supplies unscaled screen
## coordinates before a screen or nested practice viewport can consume them.
const C := preload("res://Scripts/sim/sim_const.gd")
const Art := preload("res://UI/mobile/touch_art.gd")
const AXES := [C.IN_LEFT, C.IN_RIGHT, C.IN_UP, C.IN_DOWN]
const STICK := -1
const PAUSE := -2
const BUTTONS := { # Centre relative to the safe bottom right, radius
	C.IN_JUMP: Vector3(-120, -159, 89), C.IN_LIGHT: Vector3(-316, -173, 90),
	C.IN_DODGE: Vector3(-493, -139, 71), C.IN_SPECIAL: Vector3(-139, -349, 79),
	C.IN_HEAVY: Vector3(-328, -357, 82), C.IN_BLOCK: Vector3(-510, -309, 73),
	C.IN_GRAB: Vector3(-113, -526, 69), C.IN_ULTIMATE: Vector3(-293, -536, 76),
	C.IN_WEAPON: Vector3(-475, -485, 69),
}
const MINI := C.IN_JUMP | C.IN_LIGHT | C.IN_DODGE | C.IN_BLOCK
const LABELS := {"up": "stick up", "down": "stick down", "left": "stick left", "right": "stick right",
	"jump": "Jump", "light": "Light", "heavy": "Heavy", "special": "Special", "ultimate": "Ult",
	"weapon": "Pick up", "discard": "Drop", "grab": "Grab", "block": "Block", "dodge": "Dodge",
	"pause": "Pause", "sprint": "full tilt", "walk": "light tilt"}
var pad_active := false
var area: Rect2
var unit := 1.0
var stick: Vector2
var tilt := Vector2.ZERO
var pause_at: Vector2
var buttons := {}
var down := 0
var armed := false
var meter := 0
var mini := ""
var _ink := Art.new()
var _view: Node
var _court: Node
var _app: Node
var _edges := {}
var _fingers := {}
var _mask := 0
var _reported := 0
var _axes := PackedInt32Array(AXES)


func _ready() -> void:
	name = "TouchControls"
	layer = 30
	_ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ink)
	_ink.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	get_viewport().size_changed.connect(_resize)
	_resize()


static func safe_rect(viewport: Viewport) -> Rect2:
	var bounds := viewport.get_visible_rect()
	var physical := Rect2()
	if OS.has_feature("web"):
		# CSS pixels can differ from the canvas backing store on Retina screens.
		# Sample on layout changes only. Account for an already inset canvas.
		var raw: Variant = JavaScriptBridge.eval("""
			(() => {
				const canvas = document.getElementById('canvas');
				const arena = document.getElementById('arena');
				if (!canvas || !arena) return '';
				const r = canvas.getBoundingClientRect();
				// #arena is inset by env(safe-area-inset-*) in the iOS shell.
				const safe = arena.getBoundingClientRect();
				const values = [r.left, r.top, r.width, r.height, safe.left, safe.top, safe.right, safe.bottom];
				return values.every(Number.isFinite) ? JSON.stringify(values) : '';
			})()
		""")
		if raw is String and not raw.is_empty():
			var metrics: Variant = JSON.parse_string(raw)
			if metrics is Array and metrics.size() == 8:
				var canvas := Rect2(metrics[0], metrics[1], metrics[2], metrics[3])
				var safe := Rect2(metrics[4], metrics[5], metrics[6] - metrics[4], metrics[7] - metrics[5])
				physical = canvas_safe_rect(Vector2(viewport.get_window().size), canvas, safe)
	elif OS.has_feature("android") or OS.has_feature("ios"):
		physical = Rect2(DisplayServer.get_display_safe_area())
	if not physical.has_area():
		return bounds
	var clipped := bounds.intersection(viewport.get_final_transform().affine_inverse() * physical)
	return clipped if clipped.has_area() else bounds


static func canvas_safe_rect(size: Vector2, canvas: Rect2, safe: Rect2) -> Rect2:
	var clipped := canvas.intersection(safe)
	if not canvas.has_area() or not clipped.has_area():
		return Rect2(Vector2.ZERO, size)
	return Rect2((clipped.position - canvas.position) * size / canvas.size, clipped.size * size / canvas.size)


func _resize() -> void:
	reset()
	layout(safe_rect(get_viewport()))


func layout(safe: Rect2) -> void:
	if not safe.has_area():
		return
	area = safe
	unit = minf(area.size.x / 1920.0, area.size.y / 1080.0)
	stick = Vector2(area.position.x, area.end.y) + Vector2(244, -254) * unit
	pause_at = Vector2(area.end.x, area.position.y) + Vector2(-93, 95 if mini.is_empty() else 208) * unit
	buttons.clear()
	for bit: int in BUTTONS:
		var pos: Vector3 = BUTTONS[bit]
		buttons[bit] = area.end + Vector2(pos.x, pos.y) * unit
	_ink.queue_redraw()


func glyph(action: String) -> String:
	if action == "weapon" and armed:
		return "Drop"
	if mini != "" and action == "light":
		return "Throw" if mini == "dodge" else "Hit"
	if mini == "dodge" and action == "block":
		return "Catch"
	return LABELS.get(action, action.capitalize())


func bind_match(view: Node) -> void:
	_view = view
	_court = null
	mini = ""
	_resize()


func bind_court(court: Node, mode: String) -> void:
	_view = null
	_court = court
	mini = mode
	_resize()


func in_game() -> bool:
	if _app == null:
		_app = get_node_or_null("/root/App")
	if _app == null or _app.is_blocked():
		return false
	if is_instance_valid(_court):
		return _court.is_inside_tree() and _court.is_visible_in_tree() and _app.current == &"minigames" and _app.screen.page == "play"
	return is_instance_valid(_view) and _view.is_inside_tree() and not _view.paused and not _view.menu_has_input and not _view._done


func practice() -> bool:
	return _app != null and _app.current == &"creator"


func pause_held() -> bool:
	return _fingers.values().has(PAUSE)


func pause_game() -> void:
	if not in_game():
		return
	get_parent().release_all()
	if practice():
		_app.screen._practice_end()
	else:
		get_parent().pause_pressed.emit(0)
	hide()


func using_pad(value: bool) -> void:
	if pad_active == value:
		return
	pad_active = value
	reset()
	if value:
		hide()
	get_parent().prompts_changed.emit()


func reset() -> void:
	_fingers.clear()
	_edges.clear()
	_reported = 0
	down = 0
	tilt = Vector2.ZERO
	_ink.queue_redraw()


func _process(_delta: float) -> void:
	var show_pad := not pad_active and in_game()
	if not show_pad:
		if visible:
			reset()
			hide()
		return
	var enabled := MINI
	var holding := false
	var charge := 0
	if mini.is_empty():
		enabled |= C.IN_HEAVY | C.IN_SPECIAL | C.IN_GRAB
		var player: int = _view.local_slot
		var offset := C.H.SIZE + player * C.F.SIZE
		var state: PackedInt64Array = _view.sim.S
		holding = state[offset + C.F.WEAPON] != 0
		if _view.cfg.get("weapons", true) and (holding or _view.hud._plates[player].can_pick_up):
			enabled |= C.IN_WEAPON
		if _view.cfg.get("ultimates", true):
			enabled |= C.IN_ULTIMATE
			charge = clampi(state[offset + C.F.ULT_METER], 0, C.ULT_MAX)
	if not visible or enabled != _mask or armed != holding or meter != charge:
		# A contextual key must be pressed afresh when it changes meaning.
		var removed := _mask & ~enabled
		if armed != holding:
			removed |= C.IN_WEAPON
		if removed:
			for index: int in _fingers.keys():
				if _fingers[index] > 0 and _fingers[index] & removed:
					_fingers.erase(index)
			for bit: int in _edges.keys():
				if removed & bit:
					_edges.erase(bit)
			down &= ~removed
			_reported &= ~removed
		_mask = enabled
		armed = holding
		meter = charge
		show()
		_ink.queue_redraw()


func hit(point: Vector2) -> int:
	if not area.has_point(point):
		return 0
	var nearest := 0
	var best := INF
	for bit: int in buttons:
		if not bit & _mask:
			continue
		var d := point.distance_to(buttons[bit]) / unit
		if d < best and d <= BUTTONS[bit].z + 10:
			nearest = bit
			best = d
	return nearest


func handle_touch(event: InputEvent) -> void:
	if not in_game() or pad_active:
		if not _fingers.is_empty() or not _edges.is_empty():
			reset()
		return
	var index: int = event.index
	var point: Vector2 = get_viewport().get_final_transform().affine_inverse() * event.position
	if event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			if not _fingers.has(index):
				return
			if _fingers[index] == PAUSE and not event.canceled and point.distance_to(pause_at) <= 69.0 * unit:
				# Let the release finish routing before opening a touchable menu.
				pause_game.call_deferred()
			if _fingers.get(index) == STICK:
				tilt = Vector2.ZERO
			_fingers.erase(index)
			_collect(event.canceled)
			return
		if not area.has_point(point) or _fingers.has(index):
			return
		if not visible:
			_process(0.0)
		if not practice() and point.distance_to(pause_at) <= 69.0 * unit:
			if not pause_held():
				_fingers[index] = PAUSE
				_ink.queue_redraw()
			return
		if not _fingers.values().has(STICK) and point.distance_to(stick) <= 206.0 * unit:
			_fingers[index] = STICK
		else:
			var action := hit(point)
			if action == 0:
				return
			_fingers[index] = action
	if not _fingers.has(index):
		return
	if _fingers[index] == PAUSE:
		if point.distance_to(pause_at) > 69.0 * unit:
			_fingers.erase(index)
			_ink.queue_redraw()
		return
	if _fingers[index] == STICK:
		tilt = ((point - stick) / (158.0 * unit)).limit_length()
	else:
		# Sliding clear releases a charge. Landing on another key rolls the
		# thumb to that attack. A second finger on the same key retains it.
		var next := hit(point)
		# Rolling between attacks is useful. Dropping equipment or spending
		# meter requires a direct press, never a swipe past the top row.
		if next in [C.IN_WEAPON, C.IN_ULTIMATE] and _fingers[index] != next:
			next = 0
		_fingers[index] = next
	_collect(false)


func _collect(cancelled: bool) -> void:
	var held := 0
	for bit: int in _fingers.values():
		if bit > 0:
			held |= bit
	var changed := held ^ down
	down = held
	for bit: int in buttons:
		if changed & bit:
			if cancelled:
				_edges.erase(bit)
				_reported &= ~bit
				continue
			# Separate queues prevent a short tap getting lost between ticks
			# or an early release eating the next press of a double jump.
			# Save each chord's direction with its press, even if both fingers lift.
			var edge := (bit | _motion()) if held & bit else 0
			var queue: Array = _edges.get(bit, [])
			if queue.size() < 6:
				queue.append(edge)
			else:
				queue[-1] = edge
			_edges[bit] = queue
	_ink.queue_redraw()


func _motion() -> int:
	var motion: int = get_parent().stick_bits(tilt, _axes, 0.17, 0.52)
	if tilt.length_squared() >= 0.9 * 0.9 and motion & (C.IN_LEFT | C.IN_RIGHT):
		motion |= C.IN_SPRINT
	return motion


func sample() -> int:
	if pad_active or not in_game():
		if down or _reported or not _fingers.is_empty() or not _edges.is_empty():
			reset()
		return 0
	var motion := _motion()
	if not _edges.is_empty():
		for bit: int in _edges.keys():
			var queue: Array = _edges[bit]
			var edge := int(queue.pop_front())
			_reported = (_reported & ~bit) | (edge & bit)
			if motion == 0:
				motion = edge & ~bit
			if queue.is_empty():
				_edges.erase(bit)
	return _reported | motion
