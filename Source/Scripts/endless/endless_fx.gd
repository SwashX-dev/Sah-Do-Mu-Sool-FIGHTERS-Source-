extends Node2D
## What temporary upgrades do, drawn inside the match world: short words at a fighter, a barrier line, momentum pips
## and the real reach of a widened ultimate. Purely visual, reads the simulation and never changes it.
## Works for any MatchView whose fighters carry run modifiers: preload(this).attach(view).

const T := preload("res://UI/theme/ui_theme.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const RunMods := preload("res://Scripts/sim/run_mods.gd")
const Boon := RunMods.Boon

## kind: [word, colour, size]
const WORDS := {
	Boon.CRIT: ["CRITICAL", Color("ffd35c"), 34], Boon.BARRIER: ["BARRIER", Color("8fd0ff"), 24], Boon.SHIELD: ["SHIELD", Color("8fd0ff"), 24],
	Boon.DIVINE: ["DIVINE INTERVENTION", Color("fff3c4"), 40], Boon.EMERGENCY: ["EMERGENCY BREATH", Color("8ff0b0"), 32],
	Boon.RESERVE: ["SECOND SEAL", Color("d9b3ff"), 34], Boon.SURGE: ["SECOND WIND", Color("8ff0b0"), 34], Boon.ARMOR: ["UNBREAKABLE", Color("ffffff"), 32],
	Boon.BURN: ["BURN", Color("ff9a4d"), 20], Boon.FROST: ["CHILLED", Color("a8ecff"), 26], Boon.STORM: ["STORM", Color("cfd2ff"), 26],
	Boon.ECHO: ["AFTERIMAGE", Color("d9b3ff"), 26], Boon.SHIFT: ["REALITY SHIFT", Color("b8a6ff"), 34], Boon.PERFECT: ["PERFECT COUNTER", Color("ffffff"), 34],
	Boon.MEND: ["MEND", Color("8ff0b0"), 22]}
const LIFE := 0.75
const LIMIT := 12
## The same word on the same fighter waits this long, so a burn or a barrier never becomes a wall of text.
const REPEAT := {Boon.BURN: 1.4, Boon.BARRIER: 1.6, Boon.SHIELD: 3.0, Boon.STORM: 0.5, Boon.ECHO: 0.5, Boon.CRIT: 0.18}

var view: Node2D
var _tags: Array[Dictionary] = []
var _last := {}
var _clock := 0.0
var _count := 0


static func attach(match_view: Node2D) -> Node2D:
	if match_view == null or match_view.get("sim") == null or match_view.sim._run <= 0:
		return null
	var node: Node2D = (load("res://Scripts/endless/endless_fx.gd") as GDScript).new()
	node.view = match_view
	match_view.add_child(node)
	match_view.match_event.connect(node._on_event)
	return node


func _ready() -> void:
	z_index = 58


func _on_event(e: Array) -> void:
	if e[0] != C.Ev.BOON or not WORDS.has(int(e[4])):
		return
	var kind := int(e[4])
	var slot := int(e[1])
	if slot < 0 or slot >= view.fighters.size():
		return
	var key := slot * 64 + kind
	if _clock - float(_last.get(key, -99.0)) < float(REPEAT.get(kind, 0.0)):
		return
	_last[key] = _clock
	_count += 1
	var f: Node2D = view.fighters[slot]
	_tags.append({"kind": kind, "at": f.position + Vector2((_count % 3 - 1) * 34.0, -float(f.height) - 34.0 - (_count % 2) * 26.0), "age": 0.0})
	if _tags.size() > LIMIT:
		_tags.pop_front()


func _process(delta: float) -> void:
	if view.paused and not view.online:
		return
	_clock += delta
	for tag in _tags:
		tag.age += delta
	_tags = _tags.filter(func(tag: Dictionary) -> bool: return tag.age < LIFE)
	queue_redraw()


func _draw() -> void:
	if view == null or view.sim == null:
		return
	var S: PackedInt64Array = view.sim.S
	for i in view.fighters.size():
		var b: int = C.H.SIZE + i * C.F.SIZE
		if S[b + C.F.STOCKS] <= 0 or S[b + C.F.STATE] >= C.St.RESPAWN:
			continue
		var f: Node2D = view.fighters[i]
		var state := RunMods.status(view.sim, i)
		var middle: Vector2 = f.position + Vector2(0, -float(f.height) * 0.5)
		if int(state.get("barrier", 0)) > 0:
			_barrier(middle, float(f.height) * 0.62, clampf(int(state.barrier) / 600.0, 0.12, 1.0))
		if int(state.get("stacks", 0)) > 0:
			for k in int(state.stacks):
				var at: Vector2 = f.position + Vector2((k - (int(state.stacks) - 1) * 0.5) * 11.0, 16.0)
				draw_rect(Rect2(at - Vector2(4, 3), Vector2(8, 6)), Color(T.INK, 0.8))
				draw_rect(Rect2(at - Vector2(3, 2), Vector2(6, 4)), T.GOLD)
		if int(state.get("burning", 0)) > 0:
			_flames(f.position, float(f.height))
		if S[b + C.F.ULT_STAGE] > 0:
			_reach(i, S[b + C.F.ULT_AGE], f.position)
	var font := T.font(&"display")
	for tag in _tags:
		var word: Array = WORDS[tag.kind]
		var k: float = tag.age / LIFE
		var px: int = word[2]
		var width := font.get_string_size(word[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var rise := 0.0 if T.reduced_motion() else 46.0 * (1.0 - pow(1.0 - k, 2.0))
		var alpha := clampf((1.0 - k) * 3.0, 0.0, 1.0)
		var at: Vector2 = tag.at + Vector2(-width * 0.5, -rise)
		draw_string_outline(font, at, word[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px, 8, Color(T.INK, alpha * 0.9))
		draw_string(font, at, word[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(word[1], alpha))


## An open arc on both sides that shortens as the barrier is used up.
func _barrier(at: Vector2, radius: float, amount: float) -> void:
	var reach := PI * 0.42 * amount
	var color := Color(0.56, 0.82, 1.0, 0.55)
	draw_arc(at, radius, -reach, reach, 20, color, 3.0, true)
	draw_arc(at, radius, PI - reach, PI + reach, 20, color, 3.0, true)


func _flames(feet: Vector2, height: float) -> void:
	for k in 4:
		var t := fmod((0.0 if T.reduced_motion() else _clock * 1.4) + k * 0.25, 1.0)
		var at := feet + Vector2(sin(k * 2.4 + t * 3.0) * 20.0, -height * (0.12 + 0.7 * t))
		draw_circle(at, 6.0 * (1.0 - t) + 1.5, Color(1.0, 0.55 + 0.3 * (1.0 - t), 0.25, 0.7 * (1.0 - t)))


## Effects are painted at their ordinary size. A widened circle shows its real edge, any other ultimate says how much
## farther it reaches.
func _reach(slot: int, age: int, feet: Vector2) -> void:
	var extra: int = view.sim.boons[slot][RunMods.K.ULT_AREA]
	if extra <= 0:
		return
	var radius := 0
	match str(view.sim.loadouts[slot].get("ultimate_id", view.sim.loadouts[slot].id)):
		"kaden":
			radius = view.sim.heavenfall_radius(age)
		"nolan":
			radius = view.sim.SLUR_RADIUS
		"jonathan":
			radius = view.sim.JUDGMENT_RADIUS if age >= view.sim.JUDGMENT_LAND else 0
	var color := Color(0.85, 0.7, 1.0, 0.6)
	if radius > 0:
		draw_arc(feet, float(view.sim.ult_length(slot, radius)) / C.SUB, 0, TAU, 96, color, 3.0, true)
	var text := "REACH +%d%%" % extra
	draw_string_outline(T.font(&"display"), feet + Vector2(-52, 48), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 6, Color(T.INK, 0.85))
	draw_string(T.font(&"display"), feet + Vector2(-52, 48), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, color.lightened(0.2))
