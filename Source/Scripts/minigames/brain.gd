extends RefCounted
## CPU decisions run on a reaction timer and become ordinary held buttons.
const C := preload("res://Scripts/sim/sim_const.gd")


static func choose(game: RefCounted, p: Dictionary, rng: RandomNumberGenerator) -> int:
	p.think -= 1
	if p.think > 0:
		return p.thought
	p.think = rng.randi_range(5, 10)
	var nearest := {}
	var gap := INF
	for v: Dictionary in game.players:
		if v.out or v.respawn or v.side == p.side:
			continue
		var reach := absf(v.x - p.x) + absf(v.y - p.y) * 0.65
		if reach < gap:
			gap = reach
			nearest = v
	var action := 0
	var target := 960.0
	var retreat := false
	if not nearest.is_empty():
		target = nearest.x
	match game.mode:
		"dojo":
			if absf(p.x - game.zone_x) > 98 or gap > 148:
				target = game.zone_x + (int(p.slot) % 3 - 1) * 53
		"staff":
			if not nearest.is_empty():
				target -= signf(nearest.x - p.x) * rng.randf_range(88,149)
			target = clampf(target, game.edge + 100.0, 1820.0 - game.edge)
			if p.floor < 0 and absf(p.x - 960) > 935 - game.edge:
				target = 960
				retreat = true
				if p.jumps and p.vy > 1 and p.y > 705:
					action |= C.IN_JUMP
		"lava":
			var safest := INF
			var rise := 0.0
			var unsafe: bool = p.floor < 0
			if not unsafe:
				var below: Dictionary = game.platforms[p.floor]
				unsafe = below.warn > 0 or below.y > game.lava_y - 23
			for i in game.platforms.size():
				var q: Dictionary = game.platforms[i]
				if q.gone or q.y >= game.lava_y - 14:
					continue
				var distance := absf(q.x - p.x)
				var weight := distance + (800 if q.warn else 0)
				if p.floor >= 0 and not unsafe and i == p.floor:
					weight -= 165
				if not nearest.is_empty() and nearest.floor == i:
					weight -= 180
				weight += rng.randf_range(-42,42)
				if weight < safest:
					safest = weight
					target = q.x
					rise = p.y - q.y
			if unsafe and p.jumps and (p.floor >= 0 or (p.vy > 1 and (rise > -30 or p.y > game.lava_y-80))):
				action |= C.IN_JUMP
			if not unsafe and gap < 130:
				target = nearest.x
		"dodge":
			target = 570.0 if p.side == 0 else 1350.0
			if p.ball >= 0:
				target += p.face * 36
				if p.charge == 0:
					p.goal = rng.randi_range(16,50)
				if p.charge < p.goal:
					action |= C.IN_LIGHT
			var near_ball := INF
			for b: Dictionary in game.balls:
				if b.held:
					continue
				if not b.hot and p.ball < 0 and (b.x < 960) == (p.side == 0):
					if absf(p.x-b.x) < near_ball:
						near_ball = absf(p.x-b.x)
						target = b.x
				elif b.hot and b.vx * p.face < 0 and (b.x - p.x) * p.face > 0 and absf(b.x-p.x) < 226:
					if rng.randf() < 0.62 and p.cool == 0:
						if p.ball < 0:
							action = C.IN_BLOCK if rng.randf() < 0.62 else C.IN_LIGHT
						else:
							action = C.IN_DODGE
					elif rng.randf() < 0.3 and p.floor >= 0:
						action |= C.IN_JUMP
	if game.mode != "dodge" and not retreat and not nearest.is_empty():
		if gap < (189 if game.mode == "staff" else 140) and p.cool <= 0:
			target = nearest.x
			if nearest.attack > 13 and rng.randf() < 0.42:
				action |= C.IN_BLOCK
			elif rng.randf() < 0.79:
				action |= C.IN_LIGHT
		elif game.mode != "lava" and gap < 250 and p.floor >= 0 and rng.randf() < 0.055:
			action |= C.IN_JUMP
	if target > p.x + 19:
		action |= C.IN_RIGHT
	elif target < p.x - 19:
		action |= C.IN_LEFT
	p.thought = action
	return action
