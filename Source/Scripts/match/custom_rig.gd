extends RefCounted
## One small atlas per visible combination. Reuse the actual fighter clock,
## resolved clip index and weapon grips, but never the backing character art.
const Portrait = preload("res://Scripts/match/custom_portrait.gd")
const Motion = preload("res://Scripts/match/custom_motion.gd")
const Art = preload("res://Scripts/match/custom_wardrobe.gd")
const Hair = preload("res://Scripts/match/custom_hair.gd")
const Gear = preload("res://Scripts/match/legacy_gear.gd")
const ATLAS_SIZE := Vector2i(864,592)
# Source rectangle, then origin of the local drawing within that rectangle.
const BOX := {
	"jacket": [Rect2(0,0,216,312),Vector2(108,254)],
	"back": [Rect2(216,0,216,312),Vector2(108,254)],
	"tail": [Rect2(432,0,232,272),Vector2(130,114)],
	"head": [Rect2(664,0,200,184),Vector2(100,109)],
	"hand": [Rect2(672,192,80,80),Vector2(40,40)],
	"shoe": [Rect2(432,280,120,80),Vector2(39,38)],
	"thigh": [Rect2(0,312,136,248),Vector2(68,56)],
	"shin": [Rect2(136,312,136,224),Vector2(68,53)],
	"upper_r": [Rect2(272,312,124,192),Vector2(62,53)],
	"upper_l": [Rect2(396,368,124,192),Vector2(62,53)],
	"lower_r": [Rect2(528,368,112,160),Vector2(56,40)],
	"lower_l": [Rect2(640,368,112,160),Vector2(56,40)],
}
const ARMS := {"slim":0.85,"lean":0.92,"balanced":1.0,"athletic":1.06,"muscular":1.2,"broad":1.08,"heavy":1.16}
const TORSO := {"slim":0.91,"lean":0.95,"balanced":1.0,"athletic":1.03,"muscular":1.09,"broad":1.13,"heavy":1.18}
const FAR := Color(0.81,0.8,0.88)
const LIT := Color.WHITE

var look := {}
var gear := {}
var art: Art
var atlas: Texture2D
var _portrait: Texture2D
var layers: Array = []
var hands: Array = []
var eye := Vector2.ZERO
var knot := Vector2.ZERO
var spine := 0.0
var space := Transform2D.IDENTITY
var _arms := 1.0
var _torso := 1.0
var _tail := false
var _angle := 0.0
var _hair_speed := 0.0


static func parts(a: Art) -> Dictionary:
	return {"jacket":a.jacket(),"back":a.jacket(true),"tail":Hair.back(a),"head":a.head(),
		"hand":a.hand(),"shoe":a.shoe(),"thigh":a.thigh(),"shin":a.shin(),
		"upper_r":a.upper("right"),"upper_l":a.upper("left"),
		"lower_r":a.lower("right"),"lower_l":a.lower("left")}


static func document(pieces: Dictionary) -> String:
	var s := ""
	for name_: String in BOX:
		var box: Array = BOX[name_]
		var at: Vector2 = box[0].position + box[1]
		s += Art.group(pieces[name_],"translate(%s %s)" % [at.x,at.y])
	return Art.svg(ATLAS_SIZE.x,ATLAS_SIZE.y,s)


func configure(value: Dictionary, worn: Dictionary) -> void:
	if look == value and gear == worn and atlas:
		return
	art = Art.new(value,worn)
	_portrait = null
	look = value.duplicate()
	gear = worn.duplicate()
	_torso = TORSO[look.build] * (0.93 if look.body == "feminine" else 1.06 if look.body == "masculine" else 1.0)
	_arms = ARMS[look.build] * (0.92 if look.body == "feminine" else 1.05 if look.body == "masculine" else 1.0)
	_tail = art.l.hair in Hair.FALL or art.l.hair == "bun" or art.l.headband == "tied"
	# These three fields alter the skeleton, not the ink. In particular a
	# change of stance in the editor should not rasterize another texture.
	var paint := look.duplicate()
	paint.merge({"stance":"orthodox","hand":"right","build":"balanced"},true)
	var id := Portrait.key(paint,worn)
	var root := (Engine.get_main_loop() as SceneTree).root
	if not root.has_meta(&"original_atlases"):
		root.set_meta(&"original_atlases",{})
	var cache: Dictionary = root.get_meta(&"original_atlases")
	if not cache.has(id):
		cache[id] = Art.texture_of(document(parts(art)))
		if cache.size() > 8:
			cache.erase(cache.keys()[0])
	atlas = cache[id]


func portrait() -> Texture2D:
	if _portrait == null:
		_portrait = Portrait.texture({"look":look,"gear":gear})
	return _portrait


func prepare(view: Node2D, frame: Dictionary, ppu: float) -> Array:
	var anim: String = frame.pose_id
	var phase := float(view._stride)
	if anim == "walk" and view._solo:
		phase = view._solo_t * 7.0
	if view._ult_stage > 0:
		phase = float(frame.pose_index)
	var clock := float(view._time) if not view._reduce_motion else 0.0
	var pose := Motion.sample(anim,frame.pose_index,look,clock,phase)
	knot = Vector2(pose[0],pose[1])
	spine = deg_to_rad(pose[2]) + float(view._bow_angle)
	frame.belt = frame.pivot + knot * ppu
	frame.belt_rot = spine
	frame.back = pose.size() > 13 and bool(pose[13])
	frame.original = true
	return pose


func pose_frame(view: Node2D, pose: Array, delta: float) -> void:
	var frame: Dictionary = view._cur
	space = view._xf * Transform2D(0, Vector2.ONE*float(view.bank.ppu),0,frame.pivot)
	var grips := PackedVector2Array()
	var w: Node2D = view.weapon
	if w.visible and not w._stowed and w._pickup_weight >= 0.98 and not w._planted:
		for j in (2 if w._dual or w._two_handed or w._nocked else 1):
			grips.append(space.affine_inverse() * w.grip_transform(j).origin)
	var time := float(view._time) if not view._reduce_motion else 0.0
	var action: String = frame.pose_id
	var flow := 0.025*sin(time*3.3)
	if action == "run":
		flow = 0.66 + 0.13*sin(time*14.0)
	elif action in ["jump","djump","fall","launch","hurt"]:
		flow = 0.37 + clampf(view.velocity.y*0.00055,-0.28,0.68)
	elif action.begins_with("air") or action.begins_with("light") or action.begins_with("heavy") or action.begins_with("special"):
		flow = 0.36*sin(float(frame.pose_index)*1.4)
	var dt := clampf(delta,0.0,0.033)
	_hair_speed += ((flow-_angle)*156.0 - 17.0*_hair_speed)*dt
	_angle = clampf(_angle + _hair_speed*dt,-0.46,1.1)
	if view._reduce_motion:
		_angle = 0.0
	assemble(pose,action,grips,_angle,time)


func _add(part: String, at: Vector2, angle := 0.0, size := Vector2.ONE, col := LIT) -> void:
	layers.append([part,Transform2D(angle,size*0.25,0,at),col])


## Analytic two-link IK. Projected limb length contracts through the guard
## instead of stretching the elbow beyond an anatomically plausible bend.
static func joint(a: Vector2, b: Vector2, length: float, bend: float) -> Vector2:
	var d := b-a
	var n := d.normalized() if d.length_squared() > 0.01 else Vector2.RIGHT
	var depth := sqrt(maxf(0,length*length-0.25*d.length_squared()))
	return (a+b)*0.5 + Vector2(-n.y,n.x)*depth*bend


func _bone(id: String, a: Vector2, b: Vector2, length: float, width: float, col: Color) -> void:
	_add(id,a,(b-a).angle()-PI*0.5,Vector2(width,maxf(0.36,a.distance_to(b)/length)),col)


func _leg(side: float, ankle: Vector2, pitch: float, near: bool, running: bool, kick: bool) -> void:
	var hip := knot+Vector2(side*8.0,7.5).rotated(spine)
	var dir := -1.0
	if side < 0 and not running and not kick:
		dir = 0.42
	if kick and ankle.x < hip.x:
		dir = 0.74
	var knee := joint(hip,ankle,39.0,dir)
	var col := LIT if near else FAR
	var width := 1.0+(_torso-1.0)*0.55
	_bone("thigh",hip,knee,39.0,width,col)
	_add("shoe",ankle,deg_to_rad(pitch),Vector2.ONE,col)
	_bone("shin",knee,ankle,40.0,width,col)


func _arm(id: String, shoulder: Vector2, palm: Vector2, near: bool, grip: bool) -> void:
	var v := palm-shoulder
	var leading: bool = id == ("r" if look.hand == "left" else "l")
	var sign_y := -1.0 if v.x < -1.0 else 1.0
	if absf(v.x) <= 19 and v.y > 0:
		sign_y = -1.0 if leading else 1.0
	var bend := sign_y*(0.86 if v.length() < 44 else 0.93)
	# A close guard keeps the elbow down, even if the hand is at ear height.
	var elbow := joint(shoulder,palm,29.5,bend)
	if v.length() < 34 and v.y < 8:
		elbow = shoulder + Vector2(10.0 if leading else -7.0,23.0+v.y*0.45)
	var fore := palm-elbow
	var wrist := palm - fore.normalized()*3.6
	var col := LIT if near else FAR
	_bone("upper_"+id,shoulder,elbow,28,_arms,col)
	_bone("lower_"+id,elbow,wrist,25,_arms,col)
	_add("hand",palm,fore.angle()+PI*0.5,Vector2.ONE*sqrt(_arms),col)
	if grip:
		# A turn can paint the off-hand first. Keep the weapon-facing list
		# indexed by grip, independent of the body's painter order.
		if leading:
			hands.push_front(layers.back())
		else:
			hands.append(layers.back())


func assemble(pose: Array, anim: String, grips: PackedVector2Array, sway: float, time: float) -> void:
	layers = []
	hands = []
	var turn := pose.size()>13 and bool(pose[13])
	var left: bool = look.hand == "left"
	var active := anim not in ["idle","victory","defeat","block","crouch","walk"]
	var shift := 0.0
	if active and float(pose[3]) > 72:
		shift = 4.0
	var upper := knot + Vector2(0,-39).rotated(spine)
	var lead := upper + Vector2(14.5*_torso+shift,0).rotated(spine)
	var rear := upper + Vector2(-15.5*_torso+shift,0).rotated(spine)
	var lead_palm := Vector2(pose[3],pose[4])
	var rear_palm := Vector2(pose[5],pose[6])
	if left and anim == "idle" and look.stance != "relaxed":
		rear_palm += Vector2(-31*_torso,8)
		lead_palm.x -= 6
	if not grips.is_empty():
		lead_palm = grips[0]
	if grips.size() > 1:
		rear_palm = grips[1]
	var first := "r" if left else "l"
	var last := "l" if left else "r"
	var running := anim in ["run","walk","jump","djump","roll","fall"]
	var kick := anim.begins_with("air") or anim in ["light_side","light_down","heavy_down","special_s","special_d"]
	var forward := Vector2(pose[7],pose[8])
	var aft := Vector2(pose[9],pose[10])
	var a := float(pose[11]) if pose.size()>11 else 0.0
	var b := float(pose[12]) if pose.size()>12 else 0.0
	var flip := turn != left
	var tilt := spine*0.52 if absf(spine)<1.0 else spine
	eye = knot + Vector2(3.0,-62.5).rotated(spine)
	var face := art.face_scale()
	# A cross rotates the back shoulder through, eyes still on the target.
	if turn and anim != "light2":
		face.x *= -1
	var anchor := Vector2(-8,-2)*face
	if _tail:
		var moving := sway if art.l.hair != "bun" else sway*0.04
		_add("tail",eye+anchor.rotated(tilt)-anchor.rotated(tilt+moving),tilt+moving,face)
	if flip:
		_arm(last,rear,rear_palm,false,grips.size()>1)
	else:
		_arm(first,lead,lead_palm,false,grips.size()>0)
	_leg(-1 if flip else 1,aft if flip else forward,b if flip else a,false,running,kick)
	_leg(1 if flip else -1,forward if flip else aft,a if flip else b,true,running,kick)
	_add("back" if turn else "jacket",knot,spine,Vector2(_torso,1))
	if not turn and not art.badge.is_empty():
		_add("badge",knot+Vector2(-5,-24).rotated(spine),spine,Vector2.ONE*0.195)
	if art.motif in [39,43,44]:
		_embroidery(time)
	elif art.motif in [11,13,14,16,17,23,26]:
		var z := sin(time*4.0)
		_add("spark",knot+Vector2(10.0+z,-8.0-fposmod(time*19.0,23.0)).rotated(spine),spine,Vector2.ONE*(0.87+0.4*z),Color(1,1,1,0.76+0.2*z))
	_add("head",eye,tilt,face)
	if flip:
		_arm(first,lead,lead_palm,true,grips.size()>0)
	else:
		_arm(last,rear,rear_palm,true,grips.size()>1)


## Glints follow the actual stitches of the reward jacket. Keep them behind
## the near arm and travel in jacket space through turns, kicks and bows.
func _embroidery(time: float) -> void:
	var dye := Color.html(art.shade.t)
	var jacket := Transform2D(spine,Vector2(_torso,1)*0.25,0,knot)
	match art.motif:
		39:
			var stars := [Vector2(-51,-115),Vector2(-24,-77),Vector2(24,-56),Vector2(47,-102),Vector2(3,-129)]
			for j in stars.size():
				var f := 0.5+0.5*sin(3.3*time+float(j)*2.4)
				_add("spark",jacket*stars[j],spine,Vector2.ONE*(0.4+f),Color(dye,0.28+f*0.6))
		43:
			for j in 3:
				var f := fposmod(0.34*time+float(j)*0.31,1)
				var p := Vector2(-68,-143).bezier_interpolate(Vector2(-16,-142),Vector2(11,-19),Vector2(62,-87),f)
				var q := Vector2(-61,-84).bezier_interpolate(Vector2(-25,-29),Vector2(39,-165),Vector2(71,-141),1-f)
				for at: Vector2 in [p,q]:
					_add("spark",jacket*at,spine+1.38,Vector2(0.43,0.85),Color(dye.lightened(0.32),sin(PI*f)))
		44:
			for j in 3:
				var phase := fposmod(time*0.8+float(j)*0.35,3.0)
				var center := Vector2(floorf(phase)*38-38,j*27-112)
				var p := center+Vector2.from_angle(PI*(1.0+fposmod(phase,1)))*19.0
				_add("spark",jacket*p,spine+phase*PI,Vector2.ONE*0.7,Color(dye.lightened(0.48),0.88))


func draw(ci: CanvasItem, xf: Transform2D, parts_: Array, tint := Color.WHITE) -> void:
	if not atlas:
		return
	for item: Array in parts_:
		var id: String = item[0]
		var matrix: Transform2D = xf*item[1]
		ci.draw_set_transform_matrix(matrix)
		if id == "badge":
			if matrix.determinant()*ci.get_global_transform().determinant() < 0:
				ci.draw_set_transform_matrix(matrix*Transform2D.FLIP_X)
			ci.draw_texture(Gear.badge_texture(art.badge),Vector2(-128,-96),tint)
		elif id == "spark":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(0,-18),Vector2(3,-3),Vector2(12,0),Vector2(3,3),Vector2(0,18),Vector2(-3,3),Vector2(-12,0),Vector2(-3,-3)]),tint*item[2])
		else:
			var box: Array = BOX[id]
			ci.draw_texture_rect_region(atlas,Rect2(-box[1],box[0].size),box[0],tint*item[2])
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
