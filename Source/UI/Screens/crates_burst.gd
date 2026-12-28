extends Control
## Reveal behind a new character: layered brush strokes sweep in, a slow light passes over the ink and embers rise.
## Strength follows the rarity. Mythical and Grandmaster bloom from red to gold and open with one short flash.
## Do not use rays, spokes or a round glow here. In red and gold they read as the Rising Sun flag.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")

const SHADER := "shader_type canvas_item;
uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 tint_b : source_color = vec4(1.0);
uniform float bloom = 0.0;
uniform float progress = 0.0;
uniform float clock = 0.0;
uniform float sheen = 0.2;
uniform vec2 fade = vec2(0.36, 0.47);
void fragment() {
	float ink = texture(TEXTURE, UV).a;
	float n = texture(noise_tex, UV * vec2(0.6, 1.7)).r;
	float edge = progress * 1.5 - 0.25;
	float wet = smoothstep(edge + 0.03, edge - 0.05, UV.x + (n - 0.5) * 0.4);
	// Mythical: gold spreads through the red like a second ink.
	float spread = texture(noise_tex, UV * 0.55 + vec2(clock * 0.035, -clock * 0.022)).r;
	float gold = bloom * smoothstep(0.56, 0.72, spread + 0.10 * sin(clock * 1.1));
	vec3 rgb = mix(tint.rgb, tint_b.rgb, gold);
	float grain = texture(noise_tex, UV * vec2(1.4, 6.0)).r;
	rgb *= 0.55 + 0.45 * grain;
	float pass = fract(clock * 0.13) * 2.6 - 0.8;
	rgb += rgb * sheen * smoothstep(0.22, 0.0, abs(UV.x + UV.y * 0.45 - pass)) * 2.2;
	// The ink thins out before the text column.
	float clear = 1.0 - smoothstep(fade.x, fade.y, SCREEN_UV.x + (n - 0.5) * 0.06);
	COLOR = vec4(rgb, ink * wet * tint.a * clear);
}"

static var _shader: Shader = null

var centre := Vector2.ZERO
var rarity := ""
var _t := 99.0
var _strokes: Array = []
var _embers: Array = []
var _front: Control
var _text_x := 1e9


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front = Control.new()
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(_front)
	_front.draw.connect(_draw_front)
	add_child(_front)


func fire(id: String, at: Vector2, text_x := 0.0) -> void:
	clear()
	rarity = id
	centre = at
	_t = 0.0
	var tier := Rarity.tier(id)
	var col := Rarity.color(id)
	var deep := col.darkened(0.62)
	if id == "standard":
		col = Color("8c847b")
		deep = Color("2b2629")
	elif id in ["shattered", "weakened"]:
		deep = Color("262427")
	var u := size.y / 1080.0
	# [art, offset, size, degrees, colour, delay, bloom]
	_stroke("brush_wipe.webp", Vector2(-40, 60) * u, Vector2(1500, 560 if tier >= Rarity.tier("uncommon") else 400) * u, -13.0, deep, 0.0, 0.0)
	if tier >= Rarity.tier("uncommon") or id == "cursed":
		_stroke("ink_splash_02.webp", Vector2(-20, 20) * u, Vector2(1240, 1000) * u, 4.0, col.darkened(0.18), 0.12, 0.0)
	if tier >= Rarity.tier("epic"):
		_stroke("ink_splash_03.webp", Vector2(20, 0) * u, Vector2(1160, 1160) * u, -24.0, col, 0.22, 0.0)
	if tier >= Rarity.tier("legendary"):
		_stroke("ink_splash_02.webp", Vector2(120, 210) * u, Vector2(1300, 720) * u, 176.0, col.lightened(0.12), 0.32, 0.0)
	# A second colour spreads through the strokes of the highest tiers. Exalted and Ascendant only get a gold edge.
	var blooms := {"exalted": 0.45, "ascendant": 0.7, "mythical": 1.0, "divine": 1.0, "celestial": 1.0, "ethereal": 1.0, "transcendent": 1.0, "grandmaster": 1.0}
	if blooms.has(id):
		# The wide band stays deep red so the fighter reads against it. Gold only moves through the strokes.
		for i in range(1, _strokes.size()):
			(_strokes[i]["mat"] as ShaderMaterial).set_shader_parameter("bloom", float(blooms[id]))
			(_strokes[i]["mat"] as ShaderMaterial).set_shader_parameter("tint_b", Color("eaa733") if id == "mythical" else Rarity.accent(id))
	var particles := {"shattered": 3, "cursed": 8, "weakened": 0, "worn": 3, "standard": 0, "refined": 5, "uncommon": 10, "enhanced": 14, "rare": 18, "elite": 26, "epic": 34, "exalted": 48,
		"legendary": 64, "ascendant": 84, "mythical": 110, "divine": 100, "celestial": 96, "ethereal": 108, "transcendent": 120, "grandmaster": 140}
	var n := int(particles.get(id, 0))
	for i in roundi(float(n) * Kit.particles()) if not Kit.reduced_motion() else 0:
		_embers.append({"x": randf_range(-0.42, 0.62), "l": randf_range(2.4, 5.2), "o": randf(), "s": randf_range(1.6, 4.2), "w": randf_range(12.0, 46.0), "g": randf()})
	_text_x = text_x if text_x > 0.0 else 1e9
	if text_x > 0.0 and size.x > 0.0:
		for s: Dictionary in _strokes:
			(s["mat"] as ShaderMaterial).set_shader_parameter("fade", Vector2(text_x - 190.0, text_x - 10.0) / size.x)
	_step()


func clear() -> void:
	rarity = ""
	for s: Dictionary in _strokes:
		(s["node"] as Node).queue_free()
	_strokes.clear()
	_embers.clear()
	if _front != null:
		_front.queue_redraw()


func _stroke(file: String, off: Vector2, box: Vector2, deg: float, col: Color, delay: float, bloom: float) -> void:
	var tex := T.ui_art(file)
	if tex == null:
		return
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("noise_tex", T.noise())
	m.set_shader_parameter("tint", col)
	m.set_shader_parameter("bloom", bloom)
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size = box
	r.position = centre + off - box * 0.5
	r.pivot_offset = box * 0.5
	r.rotation_degrees = deg
	r.material = m
	add_child(r)
	move_child(r, _strokes.size())
	_strokes.append({"node": r, "mat": m, "delay": delay})


func _process(delta: float) -> void:
	if rarity != "" and is_visible_in_tree():
		_t += delta
		_step()


func _step() -> void:
	var still := Kit.reduced_motion()
	for s: Dictionary in _strokes:
		var k := 1.0 if still else 1.0 - pow(1.0 - clampf((_t - float(s["delay"])) / 0.55, 0.0, 1.0), 3.0)
		(s["mat"] as ShaderMaterial).set_shader_parameter("progress", k)
		(s["mat"] as ShaderMaterial).set_shader_parameter("clock", 3.0 if still else _t)
	_front.queue_redraw()


func _draw_front() -> void:
	if rarity == "":
		return
	var col := Rarity.color(rarity)
	for e: Dictionary in _embers:
		var life := fmod(_t / float(e["l"]) + float(e["o"]), 1.0)
		var fade := sin(life * PI) * clampf(_t / 0.6, 0.0, 1.0)
		var p := Vector2(centre.x + float(e["x"]) * size.y + sin(_t * 1.3 + float(e["o"]) * 20.0) * float(e["w"]), size.y * (1.02 - life * 1.0))
		fade *= clampf((_text_x - 24.0 - p.x) / 90.0, 0.0, 1.0)
		var c := Rarity.RED.lerp(Rarity.GOLD, float(e["g"])) if rarity in ["mythical", "grandmaster"] else col.lightened(0.25 * float(e["g"]))
		_front.draw_circle(p, float(e["s"]) * 2.4, Color(c, 0.13 * fade), true, -1.0, true)
		_front.draw_circle(p, float(e["s"]), Color(c.lightened(0.3), 0.9 * fade), true, -1.0, true)
	if rarity in ["mythical", "grandmaster"] and _t < 0.22 and not Kit.reduced_motion() and not bool(T.setting("reduce_flashing", false)):
		_front.draw_rect(Rect2(Vector2.ZERO, _front.size), Color(1.0, 0.9, 0.74, 0.5 * (1.0 - _t / 0.22)))
