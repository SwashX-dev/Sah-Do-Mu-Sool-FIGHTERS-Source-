extends RefCounted
## The two machines generate the same run from the agreed match seed. During
## intermission each seat may submit only one id from its own offer.
const RUN := "res://Scripts/endless/endless_run.gd"
const RECORDS := "res://Scripts/endless/endless_records.gd"


static func build(state: Dictionary, heroes: Array, seed_value: int) -> Dictionary:
	var api: GDScript = load(RUN)
	var run: Dictionary
	if state.has("run"):
		run = state.run.duplicate(true)
	else:
		var canonical := heroes.duplicate(true)
		for p: Dictionary in canonical:
			p.kind = "human"
			p.local_slot = 0
		run = api.create("online", canonical, seed_value, "coop-%d" % seed_value)
		if run.is_empty():
			# Run files can require a roster body's own rarity. A custom
			# student only borrows that rig and fights at standard rarity.
			for hero: Dictionary in canonical:
				if hero.char == api.MASTER and hero.has("custom"):
					hero.rarity = "grandmaster"
			run = api.create("online", canonical, seed_value, "coop-%d" % seed_value)
	if run.is_empty() or run.phase != "fight" or run.mode != "online":
		return {}
	var cfg: Dictionary = api.config(run, {"mode": "online"})
	for seat in 2:
		if cfg.players[seat].has("custom"):
			cfg.players[seat].rarity = "standard"
	cfg.coop_run = run
	return cfg


static func settle(s: RefCounted, sim: RefCounted) -> Dictionary:
	var api: GDScript = load(RUN)
	var wave: Dictionary = api.wave(s.run)
	var report: Dictionary = api.report(s.run, sim)
	if report.is_empty() or not api.advance(s.run, report):
		s.verified = false
		return {"won": false, "note": "Wave result could not be verified."}
	var receipt: Dictionary = load(RECORDS).commit(s.run, s.local_slot, report)
	var note := "+%d coins" % receipt.coins if receipt.saved else "Wave could not be saved."
	if receipt.saved and not receipt.records.is_empty():
		note += "    •    New personal best"
	if s.run.phase == "fight":
		s.following = {"run": s.run.duplicate(true)}
		return {"won": false, "more": true, "title": "Time expired", "note": "Retry this wave at the cost of one stock each. No reward for this attempt."}
	return {"won": s.run.phase == "pick", "title": "Wave %d    •    %s" % [wave.number, "Clear" if s.run.phase == "pick" else "Run Over"], "note": note}


static func offers(s: RefCounted, seat: int) -> Array:
	return load(RUN).offers(s.run, seat)


static func reroll(s: RefCounted) -> bool:
	return s.verified and s.picks[s.local_slot] == "" and load(RUN).reroll(s.run, s.local_slot)


static func pick(s: RefCounted, seat: int, id: String, rolls: Variant = 0) -> bool:
	if not s.verified or seat not in [0, 1] or s.picks[seat] != "" or s.run.get("phase") != "pick" or id.length() > 96:
		return false
	var api: GDScript = load(RUN)
	# Only the final pick crosses the wire. Replay the partner's rerolls
	# on a copy so a bad count or an unoffered id cannot consume anything.
	var candidate: Dictionary = s.run.duplicate(true)
	var used: int = candidate.heroes[seat].rolls
	if not (rolls is int or rolls is float) or rolls < used or rolls > api.REROLLS_MAX or rolls != int(rolls):
		return false
	for k in range(used, int(rolls)):
		if not api.reroll(candidate, seat):
			return false
	if not api.offers(candidate, seat).any(func(item: Dictionary) -> bool: return item.id == id):
		return false
	s.picks[seat] = id
	if not s.picks.has(""):
		# Apply in canonical order even when each peer clicked first locally.
		var next := candidate.duplicate(true)
		if not api.pick(next, 0, s.picks[0]) or not api.pick(next, 1, s.picks[1]) or not api.next(next):
			s.picks[seat] = ""
			return false
		s.following = {"run": next}
	s.run = candidate
	return true
