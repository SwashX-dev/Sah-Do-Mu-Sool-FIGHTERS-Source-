extends Node2D
## The host and guests render the same board. Animation and effects are cosmetic only.
const T := preload("res://UI/theme/ui_theme.gd")
const Fighter := preload("res://Scripts/match/fighter_view.gd")
const Game := preload("res://Scripts/minigames/round.gd")
const NIGHT := Color("0c0a11")
const HOT := Color("ff6844")
const MINT := Color("8affdb")
const WHITE := Color("fff8ec")
const EDGE := Color("e6b755")
const WIDTH := 1920
const HEIGHT := 1080

var game: Game
var local := 0
var remote := false
var stalled := false
var controls := ""
var seats := []
var views: Array[Fighter] = []
var _poses := []
var _layers: Array[Texture2D] = []
var _stage: Texture2D
var _beam: Texture2D
var _top := Node2D.new()
var _last := -181
var _prev := []
var _trails := []
var _bursts := []
var _time := 0.0
var _quiet := false
var _reduced := false
var _blink := false


func configure(r: Game, roster: Array, mine: int, guest: bool, silent: bool = false) -> void:
	game = r
	seats = roster.duplicate(true)
	local = mine
	remote = guest
	_quiet = silent
	_reduced = T.reduced_motion()
	_blink = not T.setting("reduce_flashing", false)
	var root := Content.arena_dir(game.arena)
	for file in ["sky","far","mid","near"]:
		var layer := T.art(root + "/" + file + ".webp")
		if layer:
			_layers.append(layer)
	_stage = T.art(root + "/stage.webp")
	_beam = T.art(root + "/platform.webp")
	for i in roster.size():
		var actor := Fighter.new()
		actor.preview_effects = false
		actor.slot = i
		add_child(actor)
		actor.setup(roster[i].char, roster[i].get("rarity","standard"))
		if not roster[i].get("custom",{}).is_empty():
			actor.set_custom(roster[i].custom)
		var gear: Dictionary = roster[i].get("gear",{}).duplicate(true)
		if game.mode == "staff":
			gear.weapon = "training_staff"
			gear.erase("skin")
		actor.set_gear(gear)
		actor.set_player_color(_color(i))
		actor.set_light(Color.WHITE,Color(1,0.78,0.64,0.25),Vector2(-0.65,-0.75),0.68)
		actor.scale = Vector2.ONE * (153.0 / maxf(100.0,actor.height))
		actor.z_index = i * 10
		views.append(actor)
		_poses.append(-1)
		_prev.append({})
	for b in game.balls:
		_trails.append(Vector2.ZERO)
	_top.z_index = 100
	add_child(_top)
	_top.draw.connect(_foreground)
	sync(1.0)


func _color(slot: int) -> Color:
	return T.player_color(slot % 2 if game.teams else slot).lightened(0.13)


func _sound(cue: StringName, x: float = 960.0) -> void:
	if not _quiet:
		AudioDirector.play_sfx(cue, {"pan":clampf((x-960.0)/1150.0,-0.65,0.65)})


func _process(delta: float) -> void:
	sync(delta)


func sync(delta: float) -> void:
	if game == null:
		return
	_time += delta
	var advanced := _last != game.tick
	if advanced:
		if game.tick <= 0 and ceili(-game.tick / 60.0) != ceili(-_last / 60.0):
			_sound(&"count_fight" if game.tick == 0 else &"count_tick")
		if game.overtime and _last < game.limit:
			_sound(&"burst")
		if game.finished:
			_sound(&"game_set")
		_last = game.tick
	for i in game.players.size():
		var p: Dictionary = game.players[i]
		var v := views[i]
		var dst := Vector2(p.x,p.y)
		if advanced:
			_cues(i,p)
		v.visible = not p.out and not p.respawn
		if not v.visible:
			continue
		v.position = v.position.lerp(dst,minf(delta*29,1.0)) if remote and v.position.distance_to(dst) < 220 else dst
		v.facing = float(p.face)
		v.floor_y = v.position.y
		v.show_shadow = p.floor >= 0
		v.modulate.a = 0.59 if p.roll or (p.inv and not p.stun and _blink and game.tick % 10 < 4) else 1.0
		if _poses[i] != p.anim:
			_poses[i] = p.anim
			if game.mode == "staff":
				v.preview_weapon(Game.ANIMS[p.anim])
			else:
				v.play(Game.ANIMS[p.anim],p.anim in [0,1,2,3,7,8])
	for i in game.balls.size():
		var b: Dictionary = game.balls[i]
		var pos := Vector2(b.x,b.y)
		if _trails[i].distance_to(pos) >= 165 or not remote or b.held:
			_trails[i] = pos
		else:
			_trails[i] = _trails[i].lerp(pos,minf(delta*29,1.0))
	while not _bursts.is_empty() and _time - _bursts.front()[0] > 0.45:
		_bursts.pop_front()
	queue_redraw()
	_top.queue_redraw()


func _cues(i: int, p: Dictionary) -> void:
	var old: Dictionary = _prev[i]
	if not old.is_empty():
		if old.lives > p.lives and (p.out or p.respawn):
			_sound(&"ko",p.x)
			_bursts.append([_time,Vector2(clampf(p.x,55,1865),minf(940,p.y-50)),_color(i),true])
		elif old.stun == 0 and p.stun > 0:
			_sound(&"hit_heavy" if game.mode == "staff" else &"hit_medium",p.x)
			_bursts.append([_time,Vector2(p.x,p.y-91),EDGE,false])
			if i == local and not _quiet:
				Controls.rumble(0,0.35,0.50,0.12)
		elif p.notice > old.notice and p.note in [1,2,7]:
			_sound(&"block",p.x)
			_bursts.append([_time,Vector2(p.x+p.face*40,p.y-95),MINT,false])
		elif old.roll == 0 and p.roll:
			_sound(&"dodge",p.x)
		elif old.attack == 0 and p.attack:
			_sound(&"throw" if p.anim == 9 else &"bamboo" if game.mode == "staff" else &"whoosh_light",p.x)
		elif old.floor >= 0 and p.anim == 2:
			_sound(&"jump",p.x)
	_prev[i] = {"lives":p.lives,"stun":p.stun,"roll":p.roll,"attack":p.attack,"floor":p.floor,"notice":p.notice}


func _draw() -> void:
	if game == null:
		return
	var t := 0.0 if _reduced else _time
	draw_rect(Rect2(0,0,WIDTH,HEIGHT),NIGHT)
	for i in _layers.size():
		var layer := _layers[i]
		var w := maxf(1950,1110.0*layer.get_width()/layer.get_height())
		draw_texture_rect(layer,Rect2((WIDTH-w)*0.5 + sin(t*0.17)*i*3,-15,w,1110),false)
	draw_rect(Rect2(0,0,WIDTH,HEIGHT),Color(NIGHT,0.21))
	if game.mode == "lava":
		for q: Dictionary in game.platforms:
			if q.gone:
				if q.gone < 35:
					_dash(Vector2(q.x-q.width*0.5,q.y),Vector2(q.x+q.width*0.5,q.y),Color(WHITE,0.68),4)
				continue
			var rect := Rect2(q.x-q.width*0.5,q.y-3,q.width,62)
			draw_texture_rect(_beam,rect,false,WHITE if not q.warn else Color(1,0.42,0.27))
			if q.warn:
				var size_x := float(q.width)*int(q.warn)/100.0
				draw_rect(Rect2(q.x-q.width*0.5,q.y,q.width,8),HOT)
				draw_rect(Rect2(q.x-size_x*0.5,q.y,size_x,8),WHITE)
				for dx in [-1,1]:
					_text(self,"!",q.x+dx*(q.width*0.5-15),q.y-13,41,HOT)
	else:
		var w := WIDTH-game.edge*2
		var h := minf(500,maxf(95,float(w)*_stage.get_height()/_stage.get_width()))
		var pad := w * (0.003 if game.mode=="dojo" else 0.014)
		draw_texture_rect(_stage,Rect2(game.edge-pad,Game.FLOOR_Y-6,w+pad*2,h),false)
		if game.mode == "dojo":
			_zone(t)
		if game.mode == "dodge":
			_dash(Vector2(960,248),Vector2(960,824),Color(WHITE,0.82),5)
			for i in 2:
				draw_rect(Rect2(960-w*0.5+i*w*0.5,825,w*0.5,9),_color(i))
		if game.mode == "staff" or game.overtime:
			for x in [game.edge,WIDTH-game.edge]:
				draw_rect(Rect2(x-4,Game.FLOOR_Y-49,8,52),HOT)
				draw_rect(Rect2(x-13,Game.FLOOR_Y-7,26,8),WHITE)


func _zone(t: float) -> void:
	var col := EDGE if game.zone_owner == -1 else HOT if game.zone_owner == -2 else _color(game.zone_owner)
	var x := game.zone_x
	var y := Game.FLOOR_Y
	var width := Game.ZONE_RADIUS
	var pulse := sin(t*4)*0.06
	for k in 18:
		draw_rect(Rect2(x-width,y-17*(k+1),width*2,17),Color(col,(0.42+pulse)*(18-k)/18.0))
	for side: int in [-1,1]:
		var xx := x+width*side
		draw_line(Vector2(xx,y-215),Vector2(xx,y),col,6)
		draw_line(Vector2(xx,y-218),Vector2(xx-side*26,y-218),WHITE,5)
	draw_rect(Rect2(x-width,y-6,width*2,12),col)
	draw_rect(Rect2(x-width,y-2,width*2,4),WHITE)
	var label := "CONTESTED" if game.zone_owner == -2 else "CLAIM" if game.zone_owner == -1 else "HOLD"
	_text(self,label,x,y-252,31,col)
	if game.tick > 0 and game.tick % 600 > 450:
		_dash(Vector2(game.zone_next-width,y-10),Vector2(game.zone_next+width,y-10),WHITE,5)
		_text(self,"NEXT",game.zone_next,y+45,29,WHITE)


func _dash(a: Vector2,b: Vector2,col: Color,w: float) -> void:
	var d := a.direction_to(b)
	for i in range(0,int(a.distance_to(b)),28):
		draw_line(a+d*i,a+d*(i+15),col,w,true)


func _foreground() -> void:
	if game.mode == "lava":
		_lava()
	for i in game.balls.size():
		var b: Dictionary = game.balls[i]
		var v := views[int(b.owner)]
		var p: Dictionary = game.players[b.owner]
		var pos: Vector2 = _trails[i]
		if b.held:
			pos = v.position + Vector2(v.facing * (36 if p.charge else 47),-95 if p.floor >= 0 else -85)
		_ball(pos,Vector2(b.vx,b.vy) if b.hot else Vector2.ZERO,_color(b.owner) if b.hot or b.held else WHITE)
	for p: Dictionary in game.players:
		if p.out or p.respawn:
			continue
		var v := views[int(p.slot)]
		var col := _color(p.slot)
		var x := clampf(v.position.x,44,1876)
		var y := maxf(v.position.y-190,153)
		var pos := Vector2(x,v.position.y-82)
		if p.guard or p.roll:
			_top.draw_arc(pos,86,-PI,PI,45,Color(MINT if p.guard else WHITE,0.80),5,true)
		if p.attack >= 11 and game.mode != "dodge" and not _reduced:
			var facing_left: bool = p.face < 0
			var arc := PI if facing_left else 0.0
			_top.draw_arc(pos,160 if game.mode=="staff" else 105,arc-0.65,arc+0.65,24,Color(WHITE,0.65),5,true)
		if p.notice:
			_text(_top,Game.HINTS[p.note],x,y-32,25,WHITE)
		_top.draw_rect(Rect2(x-27,y-20,54,28),Color(NIGHT,0.95))
		_top.draw_colored_polygon(PackedVector2Array([Vector2(x-9,y+8),Vector2(x+9,y+8),Vector2(x,y+17)]),col)
		_text(_top,"P%d" % (p.slot+1),x,y+2,23,col,48)
		if p.charge > 0:
			_top.draw_rect(Rect2(x-48,y+23,96,9),NIGHT)
			_top.draw_rect(Rect2(x-47,y+24,94.0*p.charge/54,7),EDGE if p.charge < 54 else HOT)
	for burst: Array in _bursts:
		var u := float(_time-burst[0])/0.45
		var radius := (145 if burst[3] else 82) * (0.5 if _reduced else 0.3+u)
		var tint := Color(burst[2],1.0-u)
		_top.draw_arc(burst[1],radius,0,TAU,32,tint,5,true)
		if not _reduced:
			for i in 12:
				var ray := Vector2.from_angle(i*TAU/12)
				_top.draw_line(burst[1]+ray*radius*0.7,burst[1]+ray*radius*(1.1+0.3*(i%3)),tint,4,true)
	_hud()


func _lava() -> void:
	var t := 0.0 if _reduced else _time
	var y := game.lava_y
	_top.draw_rect(Rect2(0,y,WIDTH,HEIGHT-y),Color("b32216"))
	for i in 13:
		_top.draw_rect(Rect2(0,y+i*12,WIDTH,12),Color(Color("ff6319"),(13-i)/13.0))
		_top.draw_rect(Rect2(0,y-(i+1)*6,WIDTH,6),Color(HOT,(13-i)*0.027))
	var line := PackedVector2Array()
	for i in 97:
		line.append(Vector2(i*20,y+sin(i*0.71+t*3.0)*5.5+sin(i*0.24-t*2.0)*5))
	_top.draw_polyline(line,Color("ff821b"),22,true)
	_top.draw_polyline(line,Color("ffe987"),6,true)
	for i in 48:
		var age := fposmod(t*0.55+i*0.371,1.0)
		var x := (i*337)%1920 + sin(t+i)*22
		_top.draw_line(Vector2(x,y-155*age),Vector2(x+3,y-155*age-8),Color(EDGE,1-age),3,true)


func _ball(pos: Vector2, speed: Vector2, col: Color) -> void:
	if speed != Vector2.ZERO and not _reduced:
		for i in 5:
			_top.draw_circle(pos-speed*(i+1)*0.83,22.0-i*3.0,Color(col,0.53-i*0.095))
	_top.draw_circle(pos,26,NIGHT)
	_top.draw_circle(pos,23,WHITE)
	_top.draw_circle(pos,20,col)
	_top.draw_circle(pos+Vector2(-2,-2),15,Color("f87737"))
	var angle := _time*8 if speed != Vector2.ZERO else -0.5
	_top.draw_arc(pos+Vector2.from_angle(angle)*22,23,angle+2.26,angle+4.02,15,NIGHT,3,true)
	_top.draw_circle(pos+Vector2(-7,-9),5,Color(WHITE,0.80))


func _hud() -> void:
	var tick := maxi(0,game.tick)
	var clock := ceili((game.limit-tick)/60.0) if not game.overtime else (tick-game.limit)/60
	_top.draw_rect(Rect2(0,0,WIDTH,124),Color(NIGHT,0.93))
	_top.draw_rect(Rect2(0,123,WIDTH,3),Color(WHITE,0.33))
	_top.draw_rect(Rect2(0,122,WIDTH*clampf(1.0-float(tick)/game.limit,0,1),4),T.RED_HOT)
	_text(_top,Game.TITLES[Game.MODES.find(game.mode)].to_upper(),960,43,30,WHITE,289)
	_text(_top,"%d:%02d" % [clock/60,clock%60],960,101,61,HOT if clock <= 10 else WHITE,260)
	for p: Dictionary in game.players:
		var i := int(p.slot)
		var x := 28 + (i/2)*257 if i%2==0 else 1643-(i/2)*257
		var col := T.PAPER_MUTE if p.out else _color(i)
		_top.draw_rect(Rect2(x,21,249,79),Color(col,0.105))
		_top.draw_rect(Rect2(x,21,5,79),col)
		var icon := views[i].fighter_icon() if i < views.size() else T.portrait(seats[i].char,"icon")
		if icon:
			_top.draw_texture_rect(icon,Rect2(x+8,24,72,72),false,Color(WHITE,0.45 if p.out else 1.0))
		var title := "P%d   %s" % [i+1,seats[i].name]
		_text(_top,title,x+163,51,24,col,155)
		var stat := "%d PTS" % p.score
		if game.mode == "lava":
			stat = "%d SEC" % p.score
		elif game.mode != "dojo":
			stat = "%d HP" % p.lives if game.mode=="dodge" else "%d LEFT" % p.lives
		if p.out:
			stat = "OUT"
		elif p.respawn:
			stat = "RETURNING"
		_text(_top,stat,x+163,87,33,WHITE if not p.out else col,154)
	var prompt := controls
	if game.players[local].out:
		prompt = "SPECTATING     /     Watch the remaining fighters"
	if stalled:
		prompt = "Reconnecting to the room…"
	var label := ""
	match game.mode:
		"dojo":
			label = "Zone shifts in %ds" % ceili((600 - tick % 600)/60.0)
			if game.teams:
				var pts := [0,0]
				for p in game.players:
					pts[p.side] += p.score
				label = "Red %d    /    %s    /    Blue %d" % [pts[0],label,pts[1]]
		"dodge":
			label = "Touch to pick up   /   Last side standing wins"
		"staff":
			label = "Knockback  ×%.2f    /    Aim for the tip" % (1.0+11.0*tick/(12.7*game.limit))
		"lava":
			label = "Red ledges collapse   /   Climb higher"
	if game.overtime:
		label = "OVERTIME    /    Take the lead" if game.mode=="dojo" else "SUDDEN DEATH    /    One life"
	_top.draw_rect(Rect2(526,144,868,47),Color(NIGHT,0.82))
	_text(_top,label.to_upper(),960,177,28,HOT if game.overtime else WHITE,840)
	_top.draw_rect(Rect2(0,1008,1920,72),Color(NIGHT,0.92))
	_text(_top,prompt,960,1053,28,WHITE,1840)
	if game.tick < 42:
		var banner := str(ceili(-game.tick/60.0)) if game.tick < 0 else "GO!"
		_text(_top,banner,960,478,150,WHITE,700)


static func _text(node: CanvasItem, s: String, x: float, y: float, px: int, col: Color, w: int = 500) -> void:
	var font := T.font(&"display")
	var size_x := font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	if size_x > w:
		px = maxi(17,floori(px*w/size_x))
	var at := Vector2(x-w*0.5,y)
	node.draw_string_outline(font,at,s,HORIZONTAL_ALIGNMENT_CENTER,w,px,6,NIGHT)
	node.draw_string(font,at,s,HORIZONTAL_ALIGNMENT_CENTER,w,px,col)
