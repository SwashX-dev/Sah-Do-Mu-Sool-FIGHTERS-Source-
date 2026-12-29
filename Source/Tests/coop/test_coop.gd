extends SceneTree
## Isolated profile only. Two complete simulations sharing production rollback
## datagrams, with delay, dropped datagrams and deliberately late button edges.
const Sim := preload("res://Scripts/sim/match_sim.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const Rules := preload("res://Scripts/coop/coop_rules.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const Proto := preload("res://Networking/protocol.gd")
const Session := preload("res://Scripts/coop/coop_session.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")

var failed := 0
var sims: Array = []
var peers: Array = []
var packets := []
var frame := 0
var content: Node


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed += int(not ok)


func config(opt: Dictionary, seat: int, prev: RefCounted = null) -> Dictionary:
	var cfg := Proto.DEFAULT_SETTINGS.duplicate(true)
	cfg.seed = 987654
	cfg.players = [Setup.fighter(content, "kyle"), Setup.fighter(content, "noel")]
	for i in 2:
		cfg.players[i].kind = "human" if i == seat else "remote"
		cfg.players[i].local_slot = 0
	return Rules.build(cfg, opt, prev)


func pair(opt: Dictionary) -> void:
	peers.clear()
	sims.clear()
	packets.clear()
	frame = 0
	for i in 2:
		var cfg := config(opt, i)
		var sim := Sim.new()
		sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
		var s := Session.new()
		s.configure(49, i, cfg.players.size(), i == 0)
		s.adaptive_delay = false
		s.outgoing.connect(_send)
		s.start(sim, cfg)
		sims.append(sim)
		peers.append(s)


func _send(bytes: PackedByteArray, reliable: bool, target: int) -> void:
	if reliable or frame % 17 != 8:
		packets.append([frame + 4, bytes, target])


func step(a := 0, b := 0) -> void:
	frame += 1
	while not packets.is_empty() and packets[0][0] <= frame:
		var p: Array = packets.pop_front()
		peers[p[2]].receive(p[1], 1 - p[2])
	for i in 2:
		peers[i].advance(PackedInt32Array([a, b]))
		peers[i].poll_events()


func same() -> bool:
	var t := mini(peers[0].confirmed_tick(), peers[1].confirmed_tick()) - 1
	t = mini(t, mini(peers[0].tick, peers[1].tick) - 2)
	return t > 0 and peers[0]._state_at(t) == peers[1]._state_at(t) and not peers[0].desynced and not peers[1].desynced


func _initialize() -> void:
	await process_frame
	content = root.get_node("Content")
	check(Rules.clean({"mode": "trials", "difficulty": "invalid"}).is_empty() and Rules.clean({"mode": "story", "id": "missing"}).is_empty(), "reject unknown catalog entries")
	check(not Rules.clean({"mode": "endless", "wave": 500, "stats": {}}).has("wave"), "wire cannot set progression")
	var base := Proto.DEFAULT_SETTINGS.duplicate(true)
	base.seed = 1625429
	base.custom_fighters = true
	base.players = []
	for i in 2:
		var custom := Custom.validated({"base": "gavin", "name": "Partner%d" % i,
			"moveset": "kaden", "ultimate": "owen" if i == 0 else "kyle",
			"stats": Custom.preset("Balanced Fighter"), "gear": {"weapon": "spear"}})
		base.players.append(Setup.student(custom).merged({"kind": "human" if i == 0 else "remote"}))
	for opt: Dictionary in [{"mode": "trials"}, {"mode": "story", "id": "c1m01"}, {"mode": "endless"}]:
		var team := Rules.build(base, opt)
		var kits: Array = content.loadouts_for(team)
		check(kits[0].ultimate_id == "owen" and kits[1].ultimate_id == "kyle" and team.players[1].custom.gear.weapon == "spear",
			opt.mode + " retains both custom builds and independent ultimate choices")
	var student: Dictionary = Custom.validated({"name": "Borrowed rig", "base": "mastergeorge", "moveset": "noel",
		"ultimate": "kyle", "gear": {}, "stats": Custom.preset("Speed Specialist")})
	base.players[1] = Setup.student(student).merged({"kind": "remote"})
	var wave := Rules.build(base, {"mode": "endless"})
	check(not wave.is_empty() and wave.players[1].rarity == "standard" and content.loadouts_for(wave)[1].custom.stats == student.stats
		and content.loadouts_for(wave)[1].ultimate_id == "kyle", "borrowing the Grandmaster rig does not import his stats or rarity into Endless")
	pair({"mode": "trials"})
	check(peers[0]._brains.has(2) and peers[1]._brains.is_empty() and sims[0].are_allies(0, 1) and sims[0].are_opponents(0, 2), "one George AI, two humans and correct teams")
	for k in 900:
		step(C.IN_RIGHT | (C.IN_LIGHT if k % 17 == 2 else 0), C.IN_LEFT | (C.IN_SPECIAL if k % 27 == 7 else 0))
	check(same() and peers[0].stats.rollbacks > 0 and peers[1].stats.rollbacks > 0, "trial rolls back on late commands and both simulators converge")
	pair({"mode": "trials"})
	for sim: Sim in sims:
		for seat in 2:
			sim.S[C.H.SIZE + seat * C.F.SIZE + C.F.ULT_METER] = C.ULT_MAX
	# A single wall-clock tap may fall during countdown, a landing or hitstun.
	# Tap both bindings until the fighters have a legal opening to cast.
	for k in 450:
		var cast := C.IN_ULTIMATE if k >= Sim.COUNTDOWN_TICKS and k % 6 == 1 else 0
		step(cast, cast)
	for sim: Sim in sims:
		print("Ultimate uses ", sim.S[C.H.SIZE + C.F.ULT_USES], " / ", sim.S[C.H.SIZE + C.F.SIZE + C.F.ULT_USES])
	check(same() and sims[0].S[C.H.SIZE + C.F.ULT_USES] == 1 and sims[1].S[C.H.SIZE + C.F.SIZE + C.F.ULT_USES] == 1,
		"both ultimate activations resolve identically under packet loss")
	pair({"mode": "story", "id": "c1m01", "difficulty": "normal"})
	for k in 300:
		step(C.IN_LEFT if k % 12 < 5 else 0, C.IN_LIGHT if k % 10 == 2 else 0)
	check(same() and peers[0].story.heroes == 2 and peers[0].stats.rollbacks > 0, "story rollback preserves objective state")
	rescue()
	pair({"mode": "story", "id": "c1m02", "difficulty": "normal"})
	for s: Session in peers:
		s.story.put(0, C.F.STOCKS, 0)
		s.story.put(0, C.F.STATE, C.St.KO)
	for k in 470:
		var held := k in range(221, 243) or k >= 270
		step(0, (C.IN_DOWN | C.IN_BLOCK) if held else 0)
	check(same() and peers.all(func(s: Session) -> bool:
		return s.revives == 0 and s.story.value(0, C.F.STOCKS) == 1 and s.story.value(0, C.F.STATE) != C.St.KO),
		"guest rescue commands reach the host and both play the normal respawn under rollback")
	pair({"mode": "story", "id": "c1m01", "difficulty": "nightmare"})
	check(peers[0].required == 0, "no revives on Grandmaster")
	var count := 0
	var valid := true
	for m: Dictionary in Progress.missions():
		var opt := Rules.clean({"mode": "story", "id": m.id})
		for j in Setup.rounds(Rules.mission(opt)):
			var prior := Session.new()
			prior.verified = true
			prior.options = opt
			prior.following = {"round": j}
			var cfg := config(opt, 1, prior)
			valid = valid and cfg.players.size() in [3, 4, 5, 6] and cfg.players[0].team == 1 and cfg.players[1].team == 1 and cfg.players[1].local_slot == 0
			var sim := Sim.new()
			sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
			var referee := Session.new()
			referee.configure(20, 1, cfg.players.size(), false)
			referee.start(sim, cfg)
			valid = valid and not referee.failed and referee.story.heroes == 2 and not referee.story.enemies.is_empty()
			count += 1
	check(valid and count >= 90, "built %d cooperative campaign rounds" % count)
	print("RESULT ", "PASS" if failed == 0 else "FAIL")
	quit(int(failed > 0))


func rescue() -> void:
	var s: Session = peers[0]
	var ref := s.story
	var commands := PackedInt32Array([0, C.IN_BLOCK | C.IN_DOWN, 0])
	ref.put(0, C.F.STOCKS, 0)
	ref.put(0, C.F.STATE, C.St.KO)
	ref.put(1, C.F.STATE, C.St.BLOCK)
	ref.put(1, C.F.HITLAG, 0)
	ref.put(1, C.F.GROUNDED, 1)
	for k in 36:
		s._revive(commands)
	check(s.channel == 36, "channel starts for either seat")
	ref.put(1, C.F.STATE, C.St.BLOCKSTUN)
	s._revive(commands)
	check(s.channel == 0, "incoming hit interrupts rescue")
	ref.put(1, C.F.STATE, C.St.BLOCK)
	for k in s.required:
		s._revive(commands)
	check(ref.value(0, C.F.STOCKS) == 1 and s.revives == 0, "rescue restores one stock and consumes the shared charge")
