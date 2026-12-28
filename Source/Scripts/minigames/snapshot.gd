extends RefCounted
## Compact, versioned presentation frames. No paths, strings, objects or profile values.
const Game := preload("res://Scripts/minigames/round.gd")
const HEADER := 11
const PERSON := 19
const LEDGE := 5
const BALL := 7


static func pack(r: Game) -> Array:
	var data := [1, r.tick, int(r.finished), r.winner, int(r.overtime), r.zone_owner,
		r.zone_x, r.zone_next, r.lava_y, r.edge, r.players.size()]
	for p: Dictionary in r.players:
		data.append_array([roundi(p.x*4.0),roundi(p.y*4.0),p.face,p.lives,p.score,p.ko,int(p.out),p.respawn,
			p.inv,p.stun,p.roll,p.attack,p.guard,p.charge,p.ball,p.floor,p.note,p.notice,p.anim])
	for q: Dictionary in r.platforms:
		data.append_array([q.x,q.y,q.width,q.warn,q.gone])
	for b: Dictionary in r.balls:
		data.append_array([roundi(b.x*4.0),roundi(b.y*4.0),roundi(b.vx*4.0),roundi(b.vy*4.0),b.owner,int(b.held),int(b.hot)])
	return data


static func apply(r: Game, data: Array) -> bool:
	var count := r.players.size()
	if r.finished or data.size() != HEADER + PERSON*count + BALL*r.balls.size() + LEDGE*r.platforms.size():
		return false
	for v: Variant in data:
		if not (v is int or v is float) or not is_finite(float(v)) or absf(float(v)) > 16000 or v != int(v):
			return false
	if data[0] != 1 or data[10] != count or data[1] < r.tick or data[1] > r.limit + 1680:
		return false
	var max_side := 1 if r.teams else count-1
	if data[2] not in [0,1] or data[3] < -1 or data[3] > max_side or data[4] not in [0,1]:
		return false
	if data[2] and data[1] < 1 or not data[2] and data[3] != -1:
		return false
	if data[5] < -2 or data[5] > max_side or data[9] < 120 or data[9] > 915:
		return false
	if data[6] not in Game.ZONES or data[7] not in Game.ZONES or data[8] < 0 or data[8] > 1000:
		return false
	var i := HEADER
	for p: Dictionary in r.players:
		if data[i+2] not in [-1,1] or data[i+3] < 0 or data[i+3] > 3 or data[i+4] < 0 or data[i+4] > 400:
			return false
		if data[i+5] < 0 or data[i+5] > 32 or data[i+6] not in [0,1] or data[i+14] < -1 or data[i+14] >= r.balls.size():
			return false
		if data[i+16] < 0 or data[i+16] >= Game.HINTS.size() or data[i+18] < 0 or data[i+18] >= Game.ANIMS.size():
			return false
		for k in [7,8,9,10,11,12,13,17]:
			if data[i+k] < 0 or data[i+k] > 100:
				return false
		i += PERSON
	for q: Dictionary in r.platforms:
		if data[i] < 0 or data[i] > 1920 or data[i+1] < 500 or data[i+1] > 880 or data[i+2] != q.width:
			return false
		if data[i+3] < 0 or data[i+3] > 100 or data[i+4] < 0 or data[i+4] > 310:
			return false
		i += LEDGE
	for b: Dictionary in r.balls:
		if data[i+4] < 0 or data[i+4] >= count or data[i+5] not in [0,1] or data[i+6] not in [0,1]:
			return false
		i += BALL
	# All structural checks pass before we touch any live state.
	r.tick = int(data[1])
	r.finished = bool(data[2])
	r.winner = int(data[3])
	r.overtime = bool(data[4])
	r.zone_owner = int(data[5])
	r.zone_x = int(data[6])
	r.zone_next = int(data[7])
	r.lava_y = int(data[8])
	r.edge = int(data[9])
	i = HEADER
	for p: Dictionary in r.players:
		p.x = float(data[i])/4.0
		p.y = float(data[i+1])/4.0
		p.face = int(data[i+2])
		p.lives = int(data[i+3])
		p.score = int(data[i+4])
		p.ko = int(data[i+5])
		p.out = bool(data[i+6])
		p.respawn = int(data[i+7])
		p.inv = int(data[i+8])
		p.stun = int(data[i+9])
		p.roll = int(data[i+10])
		p.attack = int(data[i+11])
		p.guard = int(data[i+12])
		p.charge = int(data[i+13])
		p.ball = int(data[i+14])
		p.floor = int(data[i+15])
		p.note = int(data[i+16])
		p.notice = int(data[i+17])
		p.anim = int(data[i+18])
		i += PERSON
	for q: Dictionary in r.platforms:
		q.x = int(data[i])
		q.y = int(data[i+1])
		q.warn = int(data[i+3])
		q.gone = int(data[i+4])
		i += LEDGE
	for b: Dictionary in r.balls:
		b.x = float(data[i])/4.0
		b.y = float(data[i+1])/4.0
		b.vx = float(data[i+2])/4.0
		b.vy = float(data[i+3])/4.0
		b.owner = int(data[i+4])
		b.held = bool(data[i+5])
		b.hot = bool(data[i+6])
		i += BALL
	return true
