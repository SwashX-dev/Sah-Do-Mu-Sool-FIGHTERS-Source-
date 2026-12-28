extends RefCounted
## One authoritative 60 Hz round. Positions are feet in the 1920 x 1080 court.
## Only the host advances physics. Clients receive bounded presentation data.
const C := preload("res://Scripts/sim/sim_const.gd")
const Brain := preload("res://Scripts/minigames/brain.gd")
const MODES := ["dojo", "dodge", "lava", "staff"]
const TITLES := ["King of the Dojo", "Dodgeball", "The Floor Is Lava", "Staff Frenzy"]
const ARENAS := ["dojo", "skyline", "caldera", "blossoms"]
const RULES := [
	"Keep rivals out of the zone to earn 4 points per second. The zone moves every 10 seconds. Lead after a minute to win. Ties go to overtime.",
	"Hold Light to charge, release to throw. With empty hands, tap Block to catch or Light to deflect. Three hits and you’re out. After 45 seconds, one hit ends your run.",
	"Jump twice to reach higher ledges. Red ledges crumble soon. Knock rivals into the rising lava and be the last survivor.",
	"Three lives. Strike at the tip of your training staff for a stronger launch. Knockback builds over time. Most lives wins, then ring-outs. Tied leaders face sudden death."
]
const FLOOR_Y := 826
const ZONES := [960, 405, 1290, 650, 1515, 960, 405, 1290, 650]
const LIMIT := {"dojo":3600, "dodge":2700, "lava":3600, "staff":3600}
const READY_TICKS := 180
const LIGHT := C.IN_LIGHT | C.IN_HEAVY
const INPUT_MASK := C.IN_LEFT | C.IN_RIGHT | C.IN_JUMP | C.IN_DOWN | LIGHT | C.IN_DODGE | C.IN_BLOCK
const HINTS := ["", "CATCH", "RETURN", "TIP HIT", "DODGE", "HIT", "OUT", "GUARD"]
const ANIMS := ["idle","run","jump","fall","light1","hurt","roll","block","grab","throw_f","victory","defeat","light2"]
const ZONE_RADIUS := 190

var mode: String
var teams: bool
var arena: String
var limit: int
var tick := -READY_TICKS
var players := []
var platforms := []
var balls := []
var overtime := false
var finished := false
var winner := -1 # side, -1 means draw
var zone_owner := -1 # -2 contested
var zone_x := 960
var zone_next := 405
var lava_y := 965
var edge := 120
var round_seed: int
var settled := false
var _rng := RandomNumberGenerator.new()
var _zone_offset := 0


func _init(game: String, roster: Array, paired: bool, seed_value: int) -> void:
	assert(game in MODES and roster.size() >= 2 and roster.size() <= 6)
	mode = game
	teams = mode == "dodge" or (paired and mode != "lava")
	round_seed = seed_value
	_rng.seed = seed_value
	arena = ARENAS[MODES.find(mode)]
	limit = LIMIT[mode]
	edge = 350 if mode == "staff" else 120
	_zone_offset = _rng.randi_range(0, 4)
	_update_zone()
	for i in roster.size():
		var p := {"slot":i, "side":i % 2 if teams else i, "cpu":roster[i].get("kind") == "cpu",
			"x":0.0, "y":0.0, "vx":0.0, "vy":0.0, "face":1, "lives":3 if mode in ["staff","dodge"] else 1,
			"score":0, "ko":0, "out":false, "respawn":0, "inv":0, "stun":0, "roll":0, "cool":0, "attack":0, "guard":0,
			"charge":0, "ball":-1, "jumps":2, "floor":0, "prev":0, "note":0, "notice":0, "anim":0, "last":-1,
			"thought":0, "think":0, "turn":0, "buffer":0,"goal":0}
		players.append(p)
	if mode == "lava":
		_build_platforms()
	for p: Dictionary in players:
		_spawn(p)
	if mode == "dodge":
		for i in players.size():
			var b := {"x":0.0, "y":0.0, "vx":0.0, "vy":0.0, "owner":i, "held":true, "hot":false, "age":0}
			balls.append(b)
			players[i].ball = i


func _spawn(p: Dictionary) -> void:
	var s := int(p.slot)
	var pair := s >> 1
	var sign_x := 1 if s % 2 == 0 else -1
	var spacing := 215 if mode == "dodge" else 155 if mode == "staff" else 228
	p.x = 960.0 - sign_x * ((325 if mode == "dodge" else 145) + pair * spacing)
	p.y = float(FLOOR_Y)
	p.floor = 0
	if mode == "lava":
		p.floor = [1, 4, 0, 2, 3, 5][s]
		p.x = float(platforms[p.floor].x)
		p.y = float(platforms[p.floor].y)
	p.face = sign_x
	p.vx = 0.0
	p.vy = 0.0
	p.jumps = 2
	p.stun = 0
	p.roll = 0
	p.attack = 0
	p.guard = 0
	p.last = -1
	p.buffer = 0
	p.note = 0
	p.notice = 0


func _build_platforms() -> void:
	for i in 6:
		var upper := i >= 3
		var x := (395 if upper else 310) + 565 * (i % 3) + _rng.randi_range(-38, 38)
		platforms.append({"x":x, "home":x, "y":(592 if upper else 821) + _rng.randi_range(-26, 26),
			"period":_rng.randi_range(160, 285), "phase":_rng.randi_range(0, 150),
			"width":362 if upper else 435, "warn":0, "gone":0})
	_move_platforms()


func _move_platforms() -> void:
	var age := maxi(0, tick)
	lava_y = 975 - int(age / 9.0) - maxi(0, age - 2840) / 2
	for i in platforms.size():
		var q: Dictionary = platforms[i]
		var t := (age + int(q.phase)) % int(q.period)
		var dx := roundi(98.0 * (absf(4.0 * t / float(q.period) - 2.0) - 1.0))
		var next := int(q.home) + dx
		for p: Dictionary in players:
			if p.floor == i:
				p.x += next - int(q.x)
		q.x = next
		if q.gone > 0:
			q.gone -= 1
		if q.warn > 0:
			q.warn -= 1
			if q.warn == 0:
				q.gone = 158 + int(age / 25.0)
				for p: Dictionary in players:
					if p.floor == i:
						p.floor = -1
	if age > 0 and age % (225 if age < 1350 else 145) == 0:
		var choices := []
		for i in platforms.size():
			var q: Dictionary = platforms[i]
			if q.y < lava_y - 30 and q.gone == 0 and q.warn == 0:
				choices.append(i)
		if choices.size() >= 2:
			platforms[choices[_rng.randi_range(0, choices.size()-1)]].warn = 100 if age < 1350 else 74


func _update_zone() -> void:
	var n := maxi(0, tick) / 600
	zone_x = 960 if n == 0 else ZONES[1 + (_zone_offset + n - 1) % 5]
	zone_next = ZONES[1 + (_zone_offset + n) % 5]
	if zone_next == zone_x and n == 0:
		_zone_offset = 0
		zone_next = ZONES[1]


func step(inputs: Array) -> void:
	if finished:
		return
	tick += 1
	if tick <= 0:
		return
	if mode == "lava":
		_move_platforms()
	elif mode == "dojo":
		_update_zone()
	elif overtime:
		edge = mini(915, (350 if mode == "staff" else 120) + (tick - limit) / 2)
	for p: Dictionary in players:
		if p.out:
			continue
		if p.respawn > 0:
			p.respawn -= 1
			if p.respawn == 0:
				_spawn(p)
				p.inv = 78
			continue
		var bits := int(inputs[p.slot]) if p.slot < inputs.size() else 0
		if p.cpu:
			bits = Brain.choose(self, p, _rng)
		_move(p, bits & INPUT_MASK)
	_separate()
	if mode == "dodge":
		_projectiles()
	else:
		_strikes()
	if mode == "dojo":
		_control()
	else:
		_survival()
	for p: Dictionary in players:
		p.anim = _pose(p)


func _move(p: Dictionary, bits: int) -> void:
	for key: String in ["inv","stun","roll","cool","attack","guard","notice","buffer"]:
		if p[key] > 0:
			p[key] -= 1
	var pressed := bits & ~int(p.prev)
	p.prev = bits
	var direction := int(bool(bits & C.IN_RIGHT)) - int(bool(bits & C.IN_LEFT))
	if pressed & C.IN_JUMP:
		p.buffer = 6
	if p.stun == 0 and p.roll == 0:
		if p.attack == 0 and direction != 0 and mode != "dodge":
			p.face = direction
		if p.buffer > 0 and p.jumps > 0:
			p.vy = -20.2 if p.jumps == 2 else -17.0
			p.floor = -1
			p.jumps -= 1
			p.buffer = 0
		if p.cool <= 0:
			if pressed & C.IN_DODGE:
				p.roll = 15
				p.cool = 43
				p.charge = 0
				p.vx = float(direction if direction != 0 else p.face) * 13.5
			elif pressed & C.IN_BLOCK:
				p.guard = 15 if mode == "dodge" else 12
				p.cool = 29
				p.charge = 0
			elif mode == "dodge" and p.ball >= 0:
				if bits & LIGHT:
					p.charge = mini(54, int(p.charge) + 1)
				elif p.charge > 0:
					_throw(p)
			elif pressed & LIGHT:
				p.attack = 20
				p.turn = 1 if p.turn == 0 else 0
				p.cool = 29 if mode == "staff" else 26
		if p.roll == 0:
			var speed := 4.2 if p.charge > 0 or p.guard > 0 or p.attack > 10 else 8.4
			p.vx = move_toward(float(p.vx), direction * speed, 2.4 if p.floor >= 0 else 1.25)
	elif p.stun > 0:
		p.vx = move_toward(float(p.vx), 0.0, 0.22)
	var old_y := float(p.y)
	p.x += p.vx
	p.vy = minf(24.0, float(p.vy) + (1.55 if bits & C.IN_DOWN and p.vy > 0 else 0.80))
	p.y += p.vy
	var old_floor := int(p.floor)
	p.floor = -1
	if mode == "lava":
		for i in platforms.size():
			var q: Dictionary = platforms[i]
			if q.gone == 0 and absf(p.x - q.x) <= q.width * 0.5 + 9 and old_y <= q.y and p.y >= q.y:
				p.floor = i
				p.y = float(q.y)
				break
	elif old_y <= FLOOR_Y and p.y >= FLOOR_Y and (mode != "staff" or absf(p.x - 960) <= 968 - edge):
		p.floor = 0
		p.y = float(FLOOR_Y)
	if p.floor >= 0:
		p.vy = 0.0
		p.jumps = 2
	elif old_floor >= 0:
		p.jumps = mini(1, int(p.jumps))
	if p.y < 278:
		p.y = 278.0
		p.vy = maxf(0.0, float(p.vy))
	if mode == "dodge":
		p.x = clampf(float(p.x), edge, 922.0) if p.side == 0 else clampf(float(p.x), 998.0, 1920 - edge)
	elif mode == "dojo":
		p.x = clampf(float(p.x), edge, 1920 - edge)
	if mode == "lava" and p.y >= lava_y:
		_lose(p, p.last)
	elif mode == "staff" and (p.y >= 1010 or p.x < -45 or p.x > 1965):
		_lose(p, p.last)


func _separate() -> void:
	for a: Dictionary in players:
		if a.out or a.respawn or a.roll or a.stun:
			continue
		for j in range(int(a.slot)+1, players.size()):
			var b: Dictionary = players[j]
			if b.out or b.respawn or b.roll or b.stun or absf(a.y-b.y) > 97 or absf(a.x-b.x) >= 64:
				continue
			if mode == "dodge" and (a.side != b.side or overtime):
				continue
			var shift := (64.0 - absf(a.x-b.x)) * (0.5 if b.x >= a.x else -0.5)
			a.x -= shift
			b.x += shift
			if mode == "dodge" or mode == "dojo":
				for p: Dictionary in [a,b]:
					var lo := 998 if mode == "dodge" and p.side == 1 else edge
					var hi := 922 if mode == "dodge" and p.side == 0 else 1920-edge
					p.x = clampf(p.x, lo, hi)


func _strikes() -> void:
	var hits := []
	for p: Dictionary in players:
		if p.out or p.respawn or p.attack != 14:
			continue
		for v: Dictionary in players:
			if v.out or v.respawn or v.side == p.side or v.inv or v.roll or absf(v.y - p.y) > 130:
				continue
			var d := float((v.x - p.x) * p.face)
			if d < -18 or d > (206 if mode == "staff" else 151):
				continue
			if v.guard > 0:
				_note(v, 7)
				continue
			hits.append([p,v,d])
	for hit: Array in hits:
		var p: Dictionary = hit[0]
		var v: Dictionary = hit[1]
		var strength := 17.8 if mode == "dojo" else 11.3
		if mode == "staff":
			strength = 12.7 + 11.0 * tick / limit
			if hit[2] >= 150:
				strength *= 1.42
				_note(p, 3)
		v.stun = 21 if mode == "staff" else 16
		v.inv = v.stun + 6
		v.vx = float(p.face) * strength
		v.vy = -8.6
		v.jumps = 1
		v.floor = -1
		v.attack = 0
		v.last = p.slot
		_note(v, 5)


func _throw(p: Dictionary) -> void:
	var b: Dictionary = balls[p.ball]
	b.held = false
	b.hot = true
	b.owner = p.slot
	b.x = p.x + p.face * 36.0
	b.y = p.y - 87.0
	b.age = 0
	b.vx = p.face * (11.0 + p.charge * 0.19 + (9.0 if overtime else 0.0))
	b.vy = 0.0
	var best := INF
	for t: Dictionary in players:
		if t.side == p.side or t.out:
			continue
		var travel := absf((t.x - b.x) / b.vx)
		if travel < best:
			best = travel
			b.vy = clampf((t.y - 87.0 - b.y) / maxf(1.0, travel), -14.0, 14.0)
	p.ball = -1
	p.charge = 0
	p.attack = 17
	p.cool = 16
	p.turn = 2


func _projectiles() -> void:
	for i in balls.size():
		var b: Dictionary = balls[i]
		if b.held:
			continue
		b.age += 1
		if not b.hot:
			b.vy = minf(16.0, b.vy + 0.65)
			b.vx *= 0.92
		b.x += b.vx
		b.y += b.vy
		if b.x <= edge or b.x >= 1920 - edge or b.y > FLOOR_Y - 24 or b.y < 145:
			b.hot = false
			b.x = clampf(b.x, edge + 1, 1919 - edge)
			b.y = clampf(b.y, 145, FLOOR_Y - 24)
			b.vx *= -0.13
			b.vy = 0.0
		if not b.hot and b.age > 300:
			# Keep loose balls reachable even if they came to rest on the line.
			b.x = move_toward(b.x, 645.0 if b.x < 960 else 1275.0, 2.4)
		for p: Dictionary in players:
			if p.out or p.roll or absf(p.x - b.x) > 60 or b.y < p.y - 165 or b.y > p.y + 10:
				continue
			if not b.hot:
				if p.ball < 0 and p.stun == 0 and p.attack == 0:
					_take(i, p)
					break
				continue
			if p.side == players[b.owner].side or p.inv:
				continue
			if p.guard > 0 and p.ball < 0:
				_take(i, p)
				_note(p, 1)
			elif p.attack >= 9 and p.turn != 2:
				b.vx = p.face * minf(36, absf(b.vx) * 1.16)
				b.vy = clampf(-b.vy, -8.0, 8.0)
				b.owner = p.slot
				b.age = 0
				_note(p, 2)
			else:
				players[b.owner].score += 1
				_lose(p, b.owner)
				b.hot = false
				b.vx *= -0.3
				b.vy = -5.0
			break


func _take(i: int, p: Dictionary) -> void:
	var b: Dictionary = balls[i]
	b.owner = p.slot
	b.held = true
	b.hot = false
	p.ball = i


func _note(p: Dictionary, index: int) -> void:
	p.note = index
	p.notice = 31


func _lose(p: Dictionary, attacker: int) -> void:
	p.lives -= 1
	p.charge = 0
	p.attack = 0
	if p.ball >= 0:
		var b: Dictionary = balls[p.ball]
		b.held = false
		b.x = p.x
		b.y = p.y - 95.0
		b.vx = 0.0
		b.vy = -4.0
		b.age = 0
		p.ball = -1
	if mode == "dodge" and p.lives > 0:
		p.stun = 12
		p.inv = 92
		_note(p, 5)
		return
	if attacker >= 0:
		players[attacker].ko += 1
		if mode == "staff":
			players[attacker].score += 1
	p.out = p.lives == 0
	p.respawn = 0 if p.out else 75
	p.last = -1
	_note(p, 6)


func _control() -> void:
	var inside := []
	zone_owner = -1
	for p: Dictionary in players:
		if absf(p.x - zone_x) <= ZONE_RADIUS and p.y >= FLOOR_Y - 90 and p.stun == 0:
			inside.append(p)
			if zone_owner == -1:
				zone_owner = p.side
			elif zone_owner != p.side:
				zone_owner = -2
	if zone_owner >= 0 and tick % 15 == 0:
		for p: Dictionary in inside:
			p.score += 1
	if tick >= limit:
		var leaders := _leaders()
		if leaders.size() == 1:
			_finish(leaders[0])
		elif tick >= limit + 1200:
			_finish(-1)
		else:
			overtime = true


func _leaders() -> Array:
	var points := {}
	for p: Dictionary in players:
		var score := int(p.score) if mode == "dojo" else int(p.lives) * 100 + int(p.ko)
		points[p.side] = int(points.get(p.side,0)) + score
	var best: int = points.values().max()
	var out := []
	for side: int in points:
		if points[side] == best:
			out.append(side)
	return out


func _survival() -> void:
	var alive := {}
	for p: Dictionary in players:
		if not p.out:
			alive[p.side] = true
			if mode == "lava":
				p.score = tick / 60
	if alive.size() <= 1:
		_finish(-1 if alive.is_empty() else alive.keys()[0])
	elif tick == limit:
		if mode == "lava":
			_finish(-1)
			return
		var finalists := _leaders() if mode == "staff" else alive.keys()
		if finalists.size() == 1:
			_finish(finalists[0])
			return
		overtime = true
		for p: Dictionary in players:
			if p.out or p.side not in finalists:
				p.out = true
				continue
			p.lives = 1
			p.respawn = 0
			p.inv = 32
			p.charge = 0
			_spawn(p)
	elif tick >= limit + 1680:
		_finish(-1)


func _pose(p: Dictionary) -> int:
	if finished:
		return 10 if p.side == winner else 11
	if p.stun:
		return 5
	if p.roll:
		return 6
	if p.guard:
		return 8 if mode == "dodge" else 7
	if p.attack:
		return 9 if p.turn == 2 else 4 if p.turn == 0 else 12
	if p.charge:
		return 7
	if p.floor < 0:
		return 2 if p.vy < 0 else 3
	return 1 if absf(p.vx) > 0.5 else 0


func _finish(side: int) -> void:
	winner = side
	finished = true
