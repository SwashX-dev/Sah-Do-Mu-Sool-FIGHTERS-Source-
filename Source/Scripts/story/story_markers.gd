extends Node2D
## The target of an agility mission, drawn inside the match world. Purely visual: the session decides.

const T := preload("res://UI/theme/ui_theme.gd")
const SUMMIT := "res://Assets/Story/summit.png"

var session: RefCounted
var _clock := 0.0


## Decorate the match instance, never the global arena used by other modes.
## Hang the event colors behind the fighters, with lanterns at the final exam.
static func dress_arena(view: Node2D, chapter: int, part: int) -> void:
	if chapter < 4 or chapter > 6:
		return
	var stage: Node2D = view.get("arena_view")
	var tint: Color = [Color("ffead6"), Color("f8f1ff"), Color("d8defa")][chapter - 4]
	stage.modulate = tint.lerp(Color.WHITE, 0.4 if part % 2 == 0 else 0.12)
	if T.reduced_motion():
		return
	var colors: Array = [["#932723", "#264463"], ["#553187", "#264590"], ["#851824", "#851824"]][chapter - 4]
	for i in 2:
		var x := -560 if i == 0 else 560
		var flag := {"kind": "banner", "pos": [x, -780], "len": 392, "width": 76, "color": colors[i]}
		stage.call(&"_part", Callable(stage, "_draw_prop").bind(flag), -9, 0.78, false)
		if chapter == 6:
			var lamp := {"kind": "lantern", "pos": [x * 0.8, -760], "len": 226, "scale": 1.3, "color": "#df5d37"}
			stage.call(&"_part", Callable(stage, "_draw_prop").bind(lamp), -8, 0.8, false)


## Only the scenery grades from moonlight through first light. The students,
## combat effects and objective markers keep their normal contrast.
static func sunrise(view: Node2D, part: int, total: int) -> void:
	var stage: Node2D = view.get("arena_view")
	if not stage:
		return
	var night := Color("606197")
	var dawn := Color(1.06, 1.0, 0.94)
	var start := float(part) / maxi(1, total)
	var finish := float(part + 1) / maxi(1, total)
	var still := T.reduced_motion()
	var light := finish if still else start
	stage.modulate = night.lerp(dawn, light)
	var fade := stage.create_tween().set_parallel().set_trans(Tween.TRANS_SINE) if not still else null
	if fade:
		fade.tween_property(stage, "modulate", night.lerp(dawn, finish), 14.0)
	# The dawn painting is a child of the sky, so overscan and camera
	# parallax match even in the last exchange on the highest platform.
	if stage.data.get("id") != "thunder":
		return
	for layer: Dictionary in stage._layers:
		var sky: Sprite2D = layer.node
		if sky.z_index != -100 or not ResourceLoader.exists(SUMMIT):
			continue
		var day := Sprite2D.new()
		day.texture = load(SUMMIT)
		day.scale = sky.texture.get_size() / day.texture.get_size()
		day.modulate.a = light
		sky.add_child(day)
		if fade:
			fade.tween_property(day, "modulate:a", finish, 14.0)
		break
	for weather: RefCounted in stage._swarms:
		if weather.kind == "rain":
			weather.part.modulate.a = 1.0 - light
			if fade:
				fade.tween_property(weather.part, "modulate:a", 1.0 - finish, 14.0)
	if stage.environment:
		var intensity := float(stage.environment.flash)
		stage.environment.flash = intensity * (1.0 - light)
		if fade:
			fade.tween_property(stage.environment, "flash", intensity * (1.0 - finish), 14.0)


func _ready() -> void:
	z_index = 60


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


func _draw() -> void:
	if session == null or session.get("sim") == null:
		return
	var at: Vector2 = session.call(&"marker")
	if at == Vector2.INF:
		return
	var still := T.reduced_motion()
	var beat := 0.5 if still else 0.5 + 0.5 * sin(_clock * 4.0)
	var bell: bool = session.kind == "bell"
	var ring: float = session.BELL_REACH if bell else session.MARKER_REACH
	var center := at - Vector2(0, (235 if bell else 78) + (0.0 if still else sin(_clock * 2.6) * 6.0))
	draw_line(at, center, Color(T.GOLD, 0.35), 3.0, true)
	draw_set_transform(at, 0.0, Vector2(1.0, 0.24))
	draw_arc(Vector2.ZERO, ring, 0.0, TAU, 40, T.PAPER if session.in_ring else Color(T.GOLD, 0.65 + 0.3 * beat), 7.0, true)
	draw_set_transform(Vector2.ZERO)
	draw_circle(center, 45.0 + 5.0 * beat, Color(T.GOLD, 0.16))
	draw_circle(center, 31.0, Color(T.INK, 0.88))
	draw_arc(center, 31.0, 0.0, TAU, 40, T.GOLD, 5.0, true)
	if bell:
		var captured := float(session.bell_ticks) / (60.0 * float(session.goal()))
		draw_arc(center, 43.0, -PI / 2, TAU * captured - PI / 2, 64, T.PAPER, 6.0, true)
		draw_circle(center + Vector2(0, 14), 4.0, T.GOLD)
		draw_arc(center + Vector2(0, -11), 5, PI, TAU, 10, T.GOLD, 3, true)
		draw_set_transform(center)
		draw_colored_polygon(PackedVector2Array([Vector2(-18, 10), Vector2(-12, 2), Vector2(-10, -9),
			Vector2(-5, -13), Vector2(5, -13), Vector2(10, -9), Vector2(12, 2), Vector2(18, 10)]), T.GOLD)
		return
	var number := str(int(session.call(&"amount")) + 1)
	draw_string(T.font(&"num"), center + Vector2(-30, 13), number, HORIZONTAL_ALIGNMENT_CENTER, 60, 36, T.PAPER)
