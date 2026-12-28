extends RefCounted
## Public drawing hooks shared by the fitting room, match and collection.
## The shader uses the same IDs for both the original cloth pairs and the
## single-painting cast. Entries are [cut, jacket, trousers, facing, weave].
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const FABRICS := {
	"grandmaster_slayer": ["dragon", "181823", "12141d", "cd9f54", 11],
	"twin_crimson": ["midnight", "b8173d", "271325", "ffbc74", 12],
	"og": ["elite", "24223b", "171829", "ffc859", 13],
	"skybreaker": ["midnight", "effaff", "305ad4", "00bcff", 14],
	"holy_vanguard": ["dragon", "fff9df", "f3e6cc", "da861a", 15],
	"rosary_guardian": ["elite", "253479", "141e46", "ffcf74", 16],
	"reality_fracture": ["midnight", "0e1c24", "091321", "06ffae", 17],
	"unstoppable_force": ["midnight", "871930", "361528", "ff6747", 18],
	"perfect_discipline": ["midnight", "1f2231", "12131e", "cfdfeb", 19],
	"untouchable": ["elite", "fafcff", "becad8", "7a87b2", 20],
	"rivalry": ["midnight", "c7243c", "182856", "fff1bf", 21],
	"high_honor": ["dragon", "7035ac", "371d5d", "ffcf69", 22],
	"completionist": ["dragon", "29618e", "1f1b55", "fff3b6", 23],
	"centurion": ["elite", "923822", "2d1c30", "ffdb6c", 24],
	"veteran": ["dragon", "221f21", "14141b", "fbb342", 25],
	"legend": ["elite", "763253", "2f1635", "fff2b6", 26],
	"blackout": ["hoodie", "151821", "0c1017", "767f99", 27],
	"imperial_crimson": ["dragon", "d61a39", "7a1630", "ffc564", 28],
	"white_phantom": ["hoodie", "e7f1ff", "94abc9", "ffffff", 29],
	"golden_dragon": ["dragon", "efad32", "532936", "93232b", 30],
	"midnight_sovereign": ["elite", "262052", "150f34", "b2acff", 31],
	"emerald_specter": ["midnight", "116256", "092b35", "68ffcc", 32],
}
const BADGES := ["og", "grandmaster", "brothers_in_arms", "founder_approved"]
const VICTORIES := ["grandmaster_slayer", "brothers_in_arms", "og", "legend", "obsidian"]
const GOLD := Color("ffc04e")
const LIGHT := Color("fff5bb")
static var _chest := {}


## Each [x, y, degrees, width] is fitted to the visible upper jacket in the
## original painting, accounting for crossed arms, the collar and foreshortening.
## Use the resolved pose, including weapon replacements and ultimate variants.
static func badge_box(character: String, frame: Dictionary) -> Vector4:
	if _chest.is_empty():
		_chest = JSON.parse_string(FileAccess.get_file_as_string("res://Assets/Gear/chest_sockets.json"))
	var clip: Array = _chest.get(character, {}).get(frame.get("pose_id", ""), [])
	var index := int(frame.get("pose_index", -1))
	if index < 0 or index >= clip.size():
		return Vector4.ZERO
	var socket: Array = clip[index]
	var center := (frame.rect as Rect2).position + Vector2(socket[0], socket[1])
	var axis := Vector2.from_angle(deg_to_rad(socket[2])) / float(socket[3])
	return Vector4(center.x, center.y, axis.x, axis.y)


static func bind_badge(mat: ShaderMaterial, character: String, frame: Dictionary, id: String, mirrored: bool) -> void:
	if id not in BADGES:
		id = ""
	if mat.get_meta(&"badge_id", "") != id:
		mat.set_meta(&"badge_id", id)
		mat.set_shader_parameter(&"badge_enamel", badge_texture(id))
		if id.is_empty():
			mat.set_shader_parameter(&"badge_box", Vector4.ZERO)
	if not id.is_empty():
		mat.set_shader_parameter(&"badge_box", badge_box(character, frame))
		mat.set_shader_parameter(&"badge_mirror", mirrored)


static func draw_badge(ci: CanvasItem, center: Vector2, width: float, id: String) -> void:
	if id in BADGES:
		var size := Vector2(width, width * 0.75)
		ci.draw_texture_rect(badge_texture(id), Rect2(center - size * 0.5, size), false)


# Shared silhouette with a bronze lip, bevel, gold thread and a dark
# enamel face. Outlined letters need no fonts, including on other locales.
const ENAMEL := """<svg xmlns="http://www.w3.org/2000/svg" width="256" height="192" viewBox="0 0 128 96">
<defs>
<linearGradient id="gold" x1="0" x2="0.28" y1="0" y2="1">
<stop stop-color="#ffc157"/><stop offset="0.28" stop-color="#fff9c4"/>
<stop offset="0.65" stop-color="#ffcc53"/><stop offset="1" stop-color="#c57724"/></linearGradient>
<linearGradient id="black" x1="0" x2="0.3" y1="0" y2="1">
<stop stop-color="#38364a"/><stop offset="0.57" stop-color="#0c0a14"/>
<stop offset="1" stop-color="#27222a"/></linearGradient></defs>
<path fill="#090813" d="M0 22L14 6 64 0 114 6 128 22V65L111 82 64 96 17 82 0 65Z"/>
<path stroke="url(#gold)" fill="url(#black)" stroke-width="5" d="M6 24L17 11 64 6 111 11 122 24V63L108 77 64 90 20 77 6 63Z"/>
<path stroke="#c4964e" fill="none" stroke-width="1.7" stroke-dasharray="4 2.5" d="M11 25L19 16 64 11 109 16 117 25V62L106 72 64 85 22 72 11 62Z"/>
<path fill="#ffca5c" d="M34 70L56 73 50 76Z M94 70L72 73 78 76Z M64 67L68 74 64 81 60 74Z"/>
"""
const MOTIF := {
	"og": """<path fill="url(#gold)" fill-rule="evenodd" d="M16 34L28 21H48L60 32V55L49 67H28L16 55Z M30 36V51L35 56H42L46 51V36L42 32H35Z M111 36H97L93 32H85L80 36V52L85 56H95L98 53V49H89V40H112V57L102 67H78L66 55V32L78 21H101L111 31Z"/>
<path stroke="#fffbd1" stroke-width="2" fill="none" d="M18 36L29 23H47M68 36L79 23H99"/>""",
	"grandmaster": """<path fill="#c51939" d="M20 28L51 45 37 47 54 68 27 52 34 51Z M108 28L77 45 91 47 74 68 101 52 94 51Z"/>
<path fill="url(#gold)" d="M54 42L67 26Q77 14 88 23Q99 32 91 41L84 36Q88 29 81 28L76 29 63 45 62 37Z M34 62L49 45 51 53 60 46 44 67Z M39 26L52 32 50 37Z M63 51L76 54 67 58Z"/>""",
	"brothers_in_arms": """<path fill="#e62b49" d="M16 32L41 20 77 51 64 64 41 42 26 50Z"/>
<path fill="url(#gold)" d="M112 32L87 20 51 51 64 64 87 42 102 50Z M24 53L40 47 55 61 43 66Z M104 53L88 47 73 61 85 66Z"/>
<path fill="#fff4bb" d="M57 25L64 17 71 25 64 34Z"/>""",
	"founder_approved": """<path fill="#1bb3a1" d="M64 15L80 22 95 36 91 55 64 69 37 55 33 36 48 22Z"/>
<path fill="url(#gold)" d="M26 39L40 34 56 47 90 17 101 25 56 63Z M19 50L32 49 40 63 26 59Z M109 50L96 49 88 63 102 59Z"/>""",
}


static func badge_texture(id: String) -> Texture2D:
	if not MOTIF.has(id):
		return null
	var root := (Engine.get_main_loop() as SceneTree).root
	var key := StringName("legacy_badge_" + id)
	if not root.has_meta(key):
		var image := Image.new()
		if image.load_svg_from_string(ENAMEL + str(MOTIF[id]) + "</svg>") != OK:
			return null
		image.fix_alpha_edges()
		image.generate_mipmaps()
		root.set_meta(key, ImageTexture.create_from_image(image))
	return root.get_meta(key)


class GoldenBurst:
	extends Node2D
	var paint: Callable
	var age := 0.0
	var reduced := false
	var density := 1.0
	var intensity := 1.0

	func _process(delta: float) -> void:
		age += delta
		if age >= 1.1:
			queue_free()
		else:
			queue_redraw()

	func _draw() -> void:
		paint.call(self, Vector2.ZERO, age, 1.0, reduced, density, intensity)


## Spawn only from the confirmed KO route. Lifetime is bounded by both the
## parent match and the effect's own clock, even if the victim was eliminated.
static func knockout(fx: Node2D, at: Vector2, reduced: bool) -> void:
	var burst := GoldenBurst.new()
	burst.paint = draw_ko
	burst.position = at
	burst.z_index = 42
	burst.reduced = reduced
	burst.density = fx.density
	burst.intensity = fx.flash_scale
	fx.add_child(burst)


static func draw_ko(ci: CanvasItem, center: Vector2, seconds: float, size: float, reduced: bool,
		density := 1.0, intensity := 1.0) -> void:
	var alpha := 1.0 - smoothstep(0.6, 1.1, seconds)
	if alpha <= 0.0:
		return
	var t := 0.26 if reduced else seconds
	var expand := 1.0 - pow(1.0 - clampf(t * 1.7, 0.0, 1.0), 3.0)
	var radius := lerpf(18.0, 79.0, expand) * size
	Atlas.draw(ci, "glow", center, Vector2.ONE * radius * 3.4, Color(GOLD, 0.68 * alpha * intensity))
	for i in 8:
		var a := 0.12 + i * TAU / 8 + expand * 0.55
		ci.draw_arc(center, radius, a, a + 0.54, 12, Color(GOLD, alpha * 0.85), 2.4 * size, true)
		ci.draw_arc(center, radius * 0.92, a + 0.1, a + 0.72, 12, Color(LIGHT, alpha * 0.75), size, true)
	for i in int(26 * density):
		var ray := Vector2.from_angle(i * 2.39996)
		var reach := radius * (0.78 + 0.2 * (i % 4) + t * 0.9)
		var p := center + ray * reach + Vector2.DOWN * size * 83.0 * t * (t - 0.7)
		var glint := LIGHT if i % 2 == 0 else GOLD
		ci.draw_line(p - ray * (1.0 - expand) * reach * 0.56, p, Color(glint, alpha * 0.76), 1.8 * size, true)
		Atlas.draw(ci, "glint", p, Vector2.ONE * size * (12 + i % 5 * 5), Color(glint, alpha * intensity))
	var width := size * (76.0 + 17.0 * sin(expand * PI))
	var span := Vector2(width, 0.75 * width)
	ci.draw_texture_rect(badge_texture("og"), Rect2(center - span * 0.5, span), false, Color(Color.WHITE, alpha))
