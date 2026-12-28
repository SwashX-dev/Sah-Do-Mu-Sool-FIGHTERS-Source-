extends "res://Tests/sim/sim_test.gd"
## A player who reconnects gets the whole match state from the host. Every state a real match
## can reach must pass the check, with any mix of weapons, teams and rules. Damaged ones must not.

const Proto = preload("res://Networking/protocol.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const TICKS := 5400


func run() -> void:
	var cases := [
		[["kyle", "kaden", "nolan", "mason", "owen", "jonathan"], [0, 0, 0, 0, 0, 0], {}, {2: "batons", 3: "practice_sword"}],
		[["isaiah", "logan", "gavin", "noel", "mason", "owen"], [1, 1, 2, 2, 3, 3], {"friendly_fire": true}, {0: "batons", 1: "practice_sword", 2: "batons"}],
		[["mason", "jonathan", "kyle", "nolan"], [1, 1, 2, 2], {"weapons": false}],
		[["owen", "nolan", "kaden"], [0, 0, 0], {"ultimates": false}],
		[["jonathan", "mason"], [0, 0], {}],
		# 2.0: six weapon classes at once, both bows, and custom fighters who fight with somebody else's ultimate.
		[["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge", "kaden"], [0, 0, 0, 0, 0, 0], {"no_george": 0}],
		[["natalie", "mastergeorge", "jovanni", "annemarie"], [1, 1, 2, 2], {"no_george": 0, "friendly_fire": true}, {0: "longbow", 3: "short_bow"}],
		[["noel", "logan", "isaiah"], [0, 0, 0], {}, {0: "short_bow", 1: "longbow", 2: "longbow"}],
		[["noel", "kyle", "owen"], [0, 0, 0], {"custom_fighters": true}, {}, {0: ["kaden", "kyle"], 1: ["mastergeorge", "natalie"]}],
	]
	# only=<i,j> runs some of the matches and skips the rest, for shorter runs one after the other.
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("only="):
			only = arg.substr(5).split(",")
	for i in cases.size():
		var row: Array = cases[i]
		if only.is_empty() or only.has(str(i)):
			_play(row[0], row[1], row[2], row[3] if row.size() > 3 else {}, row[4] if row.size() > 4 else {})
	# Kyle's own staff lasts 45 s. One that Nolan dropped still has its 55 s.
	var sim := make(["nolan", "kyle"], {"mode": "online"})
	var reference := make(["nolan", "kyle"], {"mode": "online", "skip": false}).S
	go(sim, 0, 0, sim.S[C.H.PICKUP_T])
	place(sim, 0, 0, 1)
	place(sim, 1, 80, -1)
	go(sim, C.IN_WEAPON)
	go(sim, 0, 0, C.DRAW_TICKS)
	go(sim, C.IN_WEAPON)
	go(sim, 0, C.IN_WEAPON)
	check(g(sim, 1, C.F.WEAPON) == 1 and g(sim, 1, C.F.DURABILITY_MAX) == sim.loadouts[0].duration, "Kyle holds the weapon Nolan dropped")
	check(Proto.state_ok(sim.S, reference, sim.loadouts, sim.arena, sim.cfg), "a borrowed weapon is accepted for a resync")


func _play(chars: Array, teams: Array, rules: Dictionary, weapons: Dictionary, builds: Dictionary = {}) -> void:
	var players: Array = []
	for i in chars.size():
		players.append({"name": "P%d" % i, "char": chars[i], "rarity": "standard", "team": teams[i],
			"gear": {"weapon": weapons[i]} if weapons.has(i) else {}})
		if builds.has(i):
			players[i]["custom"] = Custom.validated({"name": "Build", "base": chars[i], "moveset": builds[i][0], "ultimate": builds[i][1],
				"stats": Custom.preset("Balanced Fighter"), "gear": {}})
			check(not players[i].custom.is_empty(), "custom build %d is valid" % i)
	var cfg := {"seed": 11, "arena": "dojo", "stocks": 3, "time": 60, "balanced": false, "mode": "online", "weapon_interval": 10, "players": players}
	cfg.merge(rules, true)
	var arena: Dictionary = content.arena("dojo")
	var loadouts: Array[Dictionary] = content.loadouts_for(cfg)
	var sim := MatchSim.new()
	sim.setup(cfg, loadouts, arena)
	var reference := sim.S.duplicate()
	_opening(sim, reference, chars, weapons, builds)
	# Replay from the initial snapshot so the seeded stress match keeps all 5400 ticks.
	sim.S = reference.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = chars.size() * 100 + teams[0]
	var inputs := PackedInt32Array()
	inputs.resize(chars.size())
	var refused := -1
	for t in TICKS:
		for i in chars.size():
			if t % 6 == i % 6:
				inputs[i] = rng.randi() & C.IN_MASK if rng.randi() % 4 else 0
			# Keep encouraging more pickups and casts during the stress match.
			if t % 240 == 0 and sim.S[C.H.PHASE] == C.Ph.FIGHT:
				if rules.get("ultimates", true):
					put(sim, i, C.F.ULT_METER, C.ULT_MAX)
				var item := sim.nearest_pickup(i)
				if not item.is_empty() and g(sim, i, C.F.STATE) <= C.St.CROUCH:
					_stand_at_pickup(sim, i, item)
					inputs[i] = C.IN_WEAPON
		sim.step(inputs)
		if t % 3 == 0 and refused < 0 and not _round_trips(sim, reference):
			refused = t
	check(refused < 0, "%s: every state of the match is accepted for a resync (first refusal %d)" % [" ".join(PackedStringArray(chars)), refused])
	# Values that index an array or reach the profile.
	var o := C.H.SIZE
	for v: Array in [[C.H.WINNER_TEAM, 4], [C.H.WINNER_TEAM, -2], [C.H.COUNT, 7], [C.H.THIRD_X, 1 << 40], [C.H.FOURTH_INDEX, -1],
			[o + C.F.COMBO_TARGET, chars.size()], [o + C.F.COMBO_TARGET, -2], [o + C.F.WEAPON_DROP_X, 1 << 40], [o + C.F.WEAPON_DROP_DUR, 1 << 20],
			[o + C.F.WEAPON_DROP_MAX, -1], [o + C.F.DURABILITY_MAX, 1 << 20], [o + C.F.ULT_TARGET, chars.size()], [o + C.F.PICKUP_SLOT, 24], [o + C.F.WIND_T, 61], [o + C.F.AIM, 61], [o + C.F.AIM, -61],
			[o + C.F.ULT_STAGE, 6], [C.H.SIXTH_X, 1 << 40]] + _bad_arrows(sim.S, chars.size()):
		var bad := sim.S.duplicate()
		bad[v[0]] = v[1]
		if Proto.state_ok(bad, reference, loadouts, arena, cfg):
			check(false, "damaged value %d at %d is refused" % [v[1], v[0]])
			return
	check(true, "damaged weapon, team and target values are refused")


func _round_trips(sim: MatchSim, reference: PackedInt64Array) -> bool:
	var packet := Proto.encode_state(1, 1, sim.S[C.H.TICK], sim.S)
	var found := Proto.decode_state(packet, reference.size())
	return not found.is_empty() and found.state == sim.S and Proto.state_ok(found.state, reference, sim.loadouts, sim.arena, sim.cfg)


func _stand_at_pickup(sim: MatchSim, i: int, item: Dictionary) -> void:
	put(sim, i, C.F.X, item.x)
	put(sim, i, C.F.Y, item.y)
	put(sim, i, C.F.PLATFORM, sim._platform_at(item.x, item.y))


## Only arrange positions and meters. Check the actual results of the inputs before random play.
func _opening(sim: MatchSim, reference: PackedInt64Array, chars: Array, weapons: Dictionary, builds: Dictionary) -> void:
	var inputs := PackedInt32Array()
	inputs.resize(sim.n)
	for t in MatchSim.COUNTDOWN_TICKS + maxi(0, sim.S[C.H.PICKUP_T]):
		sim.step(inputs)
	var collectors := {}
	var armed := {}
	var arrows := {}
	var ultimates := {}
	var marked := false
	var refused := -1
	var bows := weapons.values().has("longbow")
	var shoot := C.DRAW_TICKS + 1
	var cast := shoot + (C.TICK_RATE if bows else 0)
	var waiting := builds.has(0)
	# Bound the wait even if a regression prevents the target from getting up.
	for t in cast + (6 * C.TICK_RATE if waiting else 30):
		inputs.fill(0)
		if waiting and t > cast and marked and g(sim, 1, C.F.STATE) == C.St.IDLE and g(sim, 1, C.F.GROUNDED):
			waiting = false
			cast = t
		for i in sim.n:
			if t == 0 and sim.cfg.get("weapons", true):
				# Only one fighter can collect each spawned class.
				var item := sim.nearest_pickup(i)
				if not item.is_empty() and not collectors.has(item.slot):
					collectors[item.slot] = i
					_stand_at_pickup(sim, i, item)
					inputs[i] = C.IN_WEAPON
			if t == shoot and bows:
				# Fire outward so neither shot is interrupted or hits at release.
				if g(sim, i, C.F.WEAPON) and weapons.get(i, "") in C.BOW_KINDS:
					var side := -1 if weapons[i] == "short_bow" else 1
					place(sim, i, 240 * side, side)
					inputs[i] = C.IN_LIGHT | (C.IN_LEFT if side < 0 else C.IN_RIGHT)
				else:
					place(sim, i, -120 + i * 80, 1)
			# Let custom Noel land Holy Spin on an idle opponent before the others cast.
			if t == cast and waiting:
				place(sim, i, -450 + i * 140, 1)
				if i != 0:
					continue
			if t == cast and not ultimates.has(i) and sim.cfg.get("ultimates", true):
				put(sim, i, C.F.ULT_METER, C.ULT_MAX)
				inputs[i] = C.IN_ULTIMATE
		sim.step(inputs)
		if refused < 0 and not _round_trips(sim, reference):
			refused = t
		for i in sim.n:
			if g(sim, i, C.F.WEAPON) and has_event(sim, C.Ev.PICKUP, i):
				armed[g(sim, i, C.F.PICKUP_SLOT)] = true
			if g(sim, i, C.F.ULT_T) > 0 and has_event(sim, C.Ev.ULTIMATE, i):
				ultimates[i] = true
			if i == 1 and g(sim, i, C.F.MARK) == 1:
				marked = true
		for arrow in sim.projectiles():
			arrows[arrow.kind] = true
		if not waiting and t >= cast + 29:
			break
	check(refused < 0, "%s: scripted opening resyncs (first refusal %d)" % [" ".join(PackedStringArray(chars)), refused])
	if chars[0] in ["kyle", "jovanni"]:
		var classes := 4 if chars[0] == "kyle" else 6
		check(armed.size() == classes, "all %d weapon classes were held during that match (%d)" % [classes, armed.size()])
	if bows:
		check(arrows.has("short_bow") and arrows.has("longbow"), "arrows were in the air from both bows %s" % [arrows.keys()])
	if sim.cfg.get("ultimates", true):
		check(ultimates.size() == sim.n, "everybody's ultimate was part of it (%d of %d)" % [ultimates.size(), sim.n])
	if builds.has(0):
		check(marked and sim.loadouts[0].id == "noel" and sim.ultimate_id(0) == "kyle", "a custom fighter with Kyle's ultimate left marks")


## Only for a match with a bow in it.
func _bad_arrows(state: PackedInt64Array, count: int) -> Array:
	var at := Proto.Arrows.offset(count)
	return [] if state.size() == at else [[at, 2], [at, -1], [state.size() - 1, 9]]
