extends RefCounted
## One piece per hand. Local origin is the palm. +X is the cutting / firing
## direction. Floor, preview and combat use these same silhouettes and materials.
const Skins = preload("res://Scripts/match/weapon_skin.gd")
const INK := Color("1d1721")
const BRASS := Color("edb556")
const LIGHT := Color("fff2bd")
const EDGE := Color("effbff")


static func _face(ci: CanvasItem, vertices: PackedVector2Array, color: Color, outline := true) -> void:
	ci.draw_colored_polygon(vertices, color)
	if outline:
		vertices.append(vertices[0])
		ci.draw_polyline(vertices, INK, 1.25, true)


static func _wrap(ci: CanvasItem, a: float, b: float, colors: Dictionary, thread: Color) -> void:
	ci.draw_line(Vector2(a,0), Vector2(b,0), INK, 7.0, true)
	ci.draw_line(Vector2(a+0.5,0), Vector2(b-0.5,0), colors.get("grip", Color("40242a")), 5.0, true)
	for j in range(ceili(a + 2), floori(b - 1), 3):
		ci.draw_line(Vector2(j - 1, 2), Vector2(j + 1, -2), thread, 0.9, true)
	for j: float in [a + 1, b - 1]:
		ci.draw_line(Vector2(j, -2.7), Vector2(j, 2.7), colors.get("accent", BRASS), 1.8, true)


static func steel_sword(ci: CanvasItem, colors: Dictionary) -> void:
	# A single curved bevel, dark spine, brass collar and small oval guard.
	var steel: Color = colors.get("base", Color("6c91af"))
	var light: Color = colors.get("light", EDGE)
	var gold: Color = colors.get("accent", BRASS)
	_face(ci, [Vector2(9,-3.6), Vector2(38,-3.8), Vector2(61,-5.6), Vector2(76,-8),
		Vector2(70,-3.6), Vector2(63,0), Vector2(40,2.6), Vector2(9,3.5)], steel)
	_face(ci, [Vector2(11,1), Vector2(41,0.4), Vector2(62,-2), Vector2(75,-7.6),
		Vector2(63,-0.1), Vector2(40,2.2), Vector2(11,3)], light, false)
	ci.draw_polyline([Vector2(12,-2), Vector2(38,-2.2), Vector2(62,-4.3)], steel.darkened(0.48), 1.0, true)
	ci.draw_line(Vector2(35,1.9), Vector2(39,-3.2), Color(light,0.9), 2.1, true)
	ci.draw_line(Vector2(39,1.7), Vector2(43,-3.6), Color(light,0.8), 0.9, true)
	_wrap(ci, -15, 10, colors, colors.get("accent", Color("ac4848")))
	ci.draw_circle(Vector2(-14,0), 3.7, INK, true, -1.0, true)
	ci.draw_circle(Vector2(-14,0), 2.5, gold, true, -1.0, true)
	ci.draw_line(Vector2(9,-7.4), Vector2(9,7.4), INK, 5.4, true)
	ci.draw_line(Vector2(9,-6.7), Vector2(9,6.7), gold, 3.0, true)
	ci.draw_line(Vector2(9,-6), Vector2(9,-2), LIGHT, 1.5, true)
	ci.draw_line(Vector2(12,-2.7), Vector2(12,3), gold, 2.6, true)


static func spear(ci: CanvasItem, tip: float, length: float, colors: Dictionary, flutter: float) -> void:
	var butt := tip - length
	var wood: Color = colors.get("base", Color("9c5138"))
	var light: Color = colors.get("light", Color("ffd89c"))
	var bronze: Color = colors.get("accent", BRASS)
	var head := tip - 29.0
	ci.draw_line(Vector2(butt,0), Vector2(head+4,0), INK, 6.5, true)
	ci.draw_line(Vector2(butt+1,0), Vector2(head+3,0), wood, 4.5, true)
	ci.draw_line(Vector2(butt+1,-1.2), Vector2(head+3,-1.2), light, 1.0, true)
	_wrap(ci, butt+2, butt+14, colors, bronze)
	_wrap(ci, butt+47, butt+80, colors, wood.lightened(0.26))
	_wrap(ci, head-11, head+2, colors, bronze)
	# A crimson horsehair knot follows shaft acceleration independently.
	for j in 4:
		var y := (j-1.5)*2.2
		var tail := Vector2(head-24+j*2, 6.0+y*1.7+flutter)
		# The bend stays between the knot and tip in X. A tapered triangle
		# cannot turn inside out when the tassel curls back over the shaft.
		var bend := Vector2(head-13,y+1)
		var tint := Color("a72039").lightened(0.08*j)
		ci.draw_line(Vector2(head-3,y),bend,tint,3.0,true)
		_face(ci,[bend+Vector2.UP*1.5,tail,bend+Vector2.DOWN*1.5],tint,false)
	ci.draw_line(Vector2(head-4,-3.8), Vector2(head-4,3.8), bronze, 3, true)
	_face(ci, [Vector2(head,0), Vector2(head+6,-5.5), Vector2(head+15,-3.6), Vector2(tip,0),
		Vector2(head+15,3.6), Vector2(head+6,5.5)], colors.get("shadow", Color("446783")))
	_face(ci, [Vector2(head+1,0), Vector2(head+6,-4.8), Vector2(head+15,-3), Vector2(tip,0)],
		colors.get("light", EDGE), false)
	ci.draw_line(Vector2(head+4,0), Vector2(tip-4,0), colors.get("base", Color("99c1dd")), 1.4, true)


static func cane(ci: CanvasItem, tip: float, length: float, training: bool, colors: Dictionary) -> void:
	var wood: Color = colors.get("base", Color("a66637") if training else Color("49222a"))
	var sheen: Color = colors.get("light", Color("f9c581") if training else Color("b57050"))
	var trim: Color = colors.get("accent", BRASS)
	var crook := tip - length + 10.0
	var path := PackedVector2Array([Vector2(tip,0)])
	for j in 18:
		path.append(Vector2(crook, -10) + Vector2.from_angle(PI * (0.5 + 1.12 * j / 17.0)) * 10)
	ci.draw_polyline(path, INK, 7.3, true)
	ci.draw_polyline(path, wood, 5.1, true)
	ci.draw_circle(path[-1], 3.7, INK, true, -1, true)
	ci.draw_circle(path[-1], 2.6, trim, true, -1, true)
	for j in path.size():
		path[j] += Vector2(-0.7,-1.3)
	ci.draw_polyline(path, sheen, 1.1, true)
	_wrap(ci, crook+4, crook+25, colors, Color("cc9560") if training else Color("bd3742"))
	for x: float in [crook+29, tip-10, tip-7]:
		ci.draw_line(Vector2(x,-2.9), Vector2(x,2.9), trim, 1.4, true)
	ci.draw_line(Vector2(tip-4,0), Vector2(tip,0), INK, 7.0, true)


static func fan(ci: CanvasItem, open: float, hand: int, wave: float, colors: Dictionary) -> void:
	# Folded ribs share a pin. The silk alternates between shaded and lit
	# pleats, so it draws down to a narrow stack instead of scaling the fan.
	# Continue Anne Marie's painted cobalt silk and scalloped silver border
	# across the continuously folding frames, including guest equipment.
	var silk: Color = colors.get("base", Color("2456b1") if hand == 0 else Color("1a3985"))
	var trim: Color = colors.get("accent", Color("9dbbe4"))
	var light: Color = colors.get("light", EDGE)
	var half := lerpf(0.07, 1.12, open)
	var last := Vector2.ZERO
	var pin := Vector2(-5,0)
	for j in 13:
		var ray := Vector2.from_angle(lerpf(-half,half,j/12.0))
		var rim := pin + ray * (45.0 + sin(j * 0.72 + wave) * open * 1.35)
		if j > 0:
			_face(ci, [pin.lerp(last,0.33),last,rim,pin.lerp(rim,0.33)],
				silk.lightened(0.24) if j % 2 else silk.darkened(0.17), false)
			ci.draw_line(last, rim, INK, 2.1, true)
			var border := 0.85 if j%2 else 0.92
			ci.draw_line(pin.lerp(last,1.77-border), pin.lerp(rim,border), trim, 3.7, true)
			ci.draw_line(pin.lerp(last,1.77-border), pin.lerp(rim,border), light, 1.2, true)
			ci.draw_line(pin.lerp(last,0.57), pin.lerp(rim,0.57), light, 0.85, true)
		if j in [0,12]:
			ci.draw_line(pin, rim, INK, 3.5, true)
			ci.draw_line(pin, rim, trim, 1.7, true)
		else:
			ci.draw_line(pin, pin.lerp(rim,0.6), INK, 1.35, true)
			ci.draw_line(pin.lerp(rim,0.39), rim, Color(light,0.5), 0.65, true)
			if j%2 == 0 and open > 0.35:
				ci.draw_circle(pin.lerp(rim,0.76), open*1.45, light, true, -1, true)
		last = rim
	ci.draw_circle(pin, 3.4, INK, true, -1, true)
	ci.draw_circle(pin, 2.2, trim, true, -1, true)


static func bow(ci: CanvasItem, length: float, pull: float, nock: Vector2, loaded: bool, colors: Dictionary) -> void:
	var longbow := length > 120
	var core: Color = colors.get("base", Color("744130") if longbow else Color("29655d"))
	var trim: Color = colors.get("accent", BRASS)
	var glint: Color = colors.get("light", LIGHT)
	var half := length * 0.5
	var brace := half * (0.32 if longbow else 0.38)
	var string := PackedVector2Array()
	for side: float in [-1.0,1.0]:
		var limb := PackedVector2Array()
		for j in 17:
			var u := j/16.0
			var recurve := (2.0 if longbow else 9.0) * smoothstep(0.74,1.0,u)
			var x := -(brace + recurve + pull*half*0.16) * u*u + recurve
			limb.append(Vector2(x, side*half*u*(1.0-0.067*pull)))
		string.append(limb[-1])
		ci.draw_polyline(limb, INK, 6.1, true)
		ci.draw_polyline(limb, core, 4.2, true)
		ci.draw_polyline(limb.slice(12), trim, 2.4, true)
		for j in limb.size():
			limb[j].x += 1.2
		ci.draw_polyline(limb, glint, 1.0, true)
		ci.draw_line(Vector2(-3,side*11), Vector2(3,side*11), trim, 2.6, true)
	ci.draw_line(Vector2(0,-9), Vector2(0,9), INK, 7.0, true)
	for j in range(-8,9,3):
		ci.draw_line(Vector2(-2.4,j-1), Vector2(2.4,j+1), trim, 1.2, true)
	if not loaded:
		nock = Vector2(string[0].x - pull*half*0.42,0)
	string.insert(1,nock)
	ci.draw_polyline(string, Color("24202abf"), 2.25, true)
	ci.draw_polyline(string, EDGE, 1.05, true)
	if loaded:
		var head := nock + Vector2(88 if longbow else 74,0)
		ci.draw_line(nock,head,INK,3.5,true)
		ci.draw_line(nock,head,glint,1.8,true)
		for side: float in [-1.0,1.0]:
			_face(ci, [head, head+Vector2(-10,4*side), head+Vector2(-7,0)], EDGE)
			_face(ci, [nock+Vector2(3,0), nock+Vector2(1,4*side), nock+Vector2(10,3*side), nock+Vector2(15,0)], trim, false)
