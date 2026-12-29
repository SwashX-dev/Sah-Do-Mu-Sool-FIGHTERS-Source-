extends SceneTree
## Waves, offers and the run dictionary: valid at any depth, identical on two machines, safe against damaged input.
const Harness := preload("res://Tests/meta/harness.gd")
const Kit := preload("res://Tests/endless/endless_kit.gd")
const Run := preload("res://Scripts/endless/endless_run.gd")
const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")
const RunMods := preload("res://Scripts/sim/run_mods.gd")
const C := preload("res://Scripts/sim/sim_const.gd")

var t := Harness.new()
var kit := Kit.new()
var content: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	content = root.get_node("Content")
	kit.content = content
	waves()
	choices()
	flow()
	damaged()
	t.finish(self)


func won(run: Dictionary, more: Dictionary = {}, row: Dictionary = {}) -> Dictionary:
	var out := {"v": 1, "run": run.id, "wave": run.wave, "attempt": run.attempt, "stalled": false, "cleared": true, "ticks": 1500, "foes": Run.wave(run).foes.size(), "bosses": 0, "heroes": []}
	for h: Dictionary in run.heroes:
		var one := {"stocks": h.stocks, "damage": 300, "meter": 800, "weapon": [], "falls": 0, "kos": 1, "dealt": 1200, "taken": 300, "combo": 5}
		one.merge(row, true)
		out.heroes.append(one)
	out.merge(more, true)
	return out


func waves() -> void:
	var ok := true
	var fair := true
	var masters: Array[int] = []
	var by_tier := {}
	var themes := {}
	var rules := {}
	var arenas := {}
	var last := {}
	var levels := {}
	for seed_value: int in [1, 77, 123456, 2147483647]:
		for seats in [1, 2]:
			var heroes: Array = ["kaden", "noel"].slice(0, seats)
			for n in range(1, 321):
				var w := Run.plan(seed_value, n, heroes)
				ok = ok and w == Run.plan(seed_value, n, heroes) and w.title != "" and not content.arena(w.arena).is_empty() and w.foes.size() >= 1 and w.foes.size() + seats <= C.MAX_FIGHTERS
				fair = fair and w.boss == (n % 5 == 0) and (w.foes[0].boss == w.boss)
				if seed_value == 1 and seats == 1:
					if w.grandmaster:
						masters.append(n)
					by_tier[w.tier] = maxi(int(by_tier.get(w.tier, 0)), w.foes.size())
					levels[w.foes[0].difficulty] = true
				if n <= 5:
					fair = fair and w.rules.is_empty() and w.theme == "" and w.foes.all(func(f: Dictionary) -> bool: return f.difficulty in ["easy", "normal"] and int(f.mods.get("damage", 0)) < 0)
				if n % 10 == 0:
					fair = fair and (w.foes[0].char in Run.INSTRUCTORS or w.foes[0].char == "mastergeorge")
				if n == 100 or (n > 80 and n % 5 == 0):
					fair = fair and w.foes.size() >= 2
				for f: Dictionary in w.foes:
					ok = ok and not content.character(f.char).is_empty() and not content.rarity(f.rarity).is_empty() and f.difficulty in Run.LEVELS and f.stocks in range(1, 4)
					ok = ok and (f.char == "mastergeorge") == (f.rarity == "grandmaster") and f.mods == RunMods.clean(f.mods) and int(f.mods.get("damage", 0)) <= 120 and int(f.mods.get("defense", 0)) <= 45
				if w.theme != "":
					themes[w.theme] = true
				for id: String in w.rules:
					rules[id] = true
				if w.rules.has("empty_hands"):
					fair = fair and not w.foes.any(func(f: Dictionary) -> bool: return f.armed)
				fair = fair and not (w.rules.has("light_air") and w.rules.has("heavy_air"))
				arenas[w.arena] = true
	t.check(ok, "2560 waves up to 320 are complete, installed, bounded and repeatable")
	t.check(fair, "bosses every 5, instructors every 10, gentle first waves, two or more opponents on late bosses, no contradicting rules")
	t.check(masters == [25, 50, 75, 100, 150, 200, 250, 300], "Master George waits at %s" % [masters])
	t.check(themes.size() == Run.THEMES.size() and rules.size() == Run.RULES.size(), "all %d opponent themes and %d wave rules occur" % [themes.size(), rules.size()])
	t.check(arenas.size() >= mini(30, content.arena_ids().size() - 2), "%d arenas are visited" % arenas.size())
	t.check(by_tier.size() == Run.TIERS.size(), "all seven stretches occur: %s" % [by_tier])
	var mirror := true
	for n in range(11, 200):
		var w := Run.plan(9, n, ["owen"])
		if w.theme == "mirror":
			mirror = mirror and w.foes[0].char == "owen"
	t.check(mirror, "Your Reflection fights with the player's own style")
	ok = true
	var before := -100
	for n in range(1, 1000):
		var strength := int(Run.power(n).get("damage", 0)) + int(Run.power(n).get("defense", 0))
		ok = ok and strength >= before and strength <= 165
		before = strength
	t.check(ok and Run.power(9999) == Run.power(500), "strength never drops, and stops at +%d%% damage" % Run.power(9999).damage)
	t.check(Run.plan(1, 30, ["noel"]) != Run.plan(2, 30, ["noel"]), "another seed gives other opponents")


func choices() -> void:
	var run := Run.create("solo", [kit.hero()], 42, "choices")
	t.check(Run.offers(run, 0).is_empty() and not Run.pick(run, 0, "heavy_hands"), "no upgrade before the first victory")
	t.check(Run.advance(run, won(run)) and run.phase == "pick", "a cleared wave leads to a choice")
	var cards := Run.offers(run, 0)
	t.check(cards.size() == 3 and cards == Run.offers(run, 0) and {cards[0].id: 1, cards[1].id: 1, cards[2].id: 1}.size() == 3, "three different offers, the same however often they are read")
	t.check(not Run.pick(run, 0, "divine_intervention") or cards.any(func(c: Dictionary) -> bool: return c.id == "divine_intervention"), "only an offered upgrade can be taken")
	t.check(not Run.next(run), "the next wave waits for the choice")
	var left: int = run.heroes[0].rerolls
	t.check(Run.reroll(run, 0) and run.heroes[0].rerolls == left - 1 and Run.offers(run, 0) != cards, "a reroll costs one and changes the offers")
	while Run.reroll(run, 0):
		pass
	t.check(run.heroes[0].rerolls == 0 and not Run.reroll(run, 0) and Run.offers(run, 0).size() == 3, "rerolls run out, offers do not")
	var id: String = Run.offers(run, 0)[1].id
	t.check(Run.pick(run, 0, id) and int(run.heroes[0].ups.get(id, 0)) == 1 and not Run.pick(run, 0, id) and Run.offers(run, 0).is_empty(), "one choice per wave")
	t.check(Run.next(run) and run.wave == 2 and run.phase == "fight" and run.heroes[0].picked == "", "then the next wave begins")
	# Two heroes choose for themselves, in any order.
	var a := Run.create("online", [kit.hero("kyle"), kit.hero("natalie")], 7, "pair")
	Run.advance(a, won(a))
	var b := Run.clean(JSON.parse_string(JSON.stringify(a)))
	t.check(b == a and Run.digest(a) == Run.digest(b), "a run survives JSON and has the same digest")
	var x: String = Run.offers(a, 0)[0].id
	var y: String = Run.offers(a, 1)[2].id
	Run.pick(a, 0, x)
	Run.pick(a, 1, y)
	Run.pick(b, 1, y)
	Run.pick(b, 0, x)
	t.check(a == b and Run.ready(a) and Run.digest(a) == Run.digest(b), "the order in which two players choose does not matter")
	# Rarity odds shift with depth, and boss waves promise something better.
	var early := {}
	var late := {}
	var promised := true
	for k in 400:
		for n: int in [1, 95, 97]:
			var probe := Run.create("solo", [kit.hero()], 1000 + k, "odds")
			probe.wave = n
			probe.cleared = n - 1
			Run.advance(probe, won(probe))
			var list := Run.offers(probe, 0)
			for card in list:
				if n == 1:
					early[card.rarity] = int(early.get(card.rarity, 0)) + 1
				elif n == 97:
					late[card.rarity] = int(late.get(card.rarity, 0)) + 1
			if n == 95:
				promised = promised and list.any(func(c: Dictionary) -> bool: return Upgrades.RARITIES.find(c.rarity) >= 2)
	t.check(early.common > late.common and late.legendary > early.get("legendary", 0) and late.has("transcendent"), "rarities move with depth: %s then %s" % [early, late])
	t.check(promised, "a boss always offers at least one Rare")
	# Taking everything until nothing is left: never fewer than three possible choices.
	var greedy := Run.create("solo", [kit.hero("gavin")], 5, "greedy")
	var fine := true
	var fallback := 0
	for k in 320:
		fine = fine and Run.advance(greedy, won(greedy))
		var list := Run.offers(greedy, 0)
		fine = fine and list.size() == 3
		var pickable: String = list[k % 3].id
		fallback += int(Upgrades.FALLBACKS.has(pickable))
		fine = fine and Run.pick(greedy, 0, pickable) and Run.next(greedy) and Run.clean(greedy) == greedy
	t.check(fine and fallback > 0, "320 choices in a row never run dry, %d of them after every upgrade was owned" % fallback)
	t.check(not greedy.heroes[0].ups.has("wide_circle") and not greedy.heroes[0].ups.has("clean_landing"), "upgrades without effect for an ultimate are never offered")
	t.check(JSON.stringify(greedy).length() < 8192, "a complete run is %d bytes" % JSON.stringify(greedy).length())
	var cfg := Run.config(greedy)
	var sim := kit.sim_of(cfg)
	t.check(kit.sound(sim, sim.S.duplicate()), "wave %d with every upgrade starts valid" % greedy.wave)


func flow() -> void:
	var run := Run.create("solo", [kit.hero("mason")], 3, "flow")
	var hero: Dictionary = run.heroes[0]
	t.check(hero.stocks == 3 and run.wave == 1 and Run.config(run).players[0].start.stocks == 3, "a run begins with three stocks")
	Run.advance(run, won(run, {}, {"stocks": 2, "damage": 900, "meter": 1000, "falls": 1, "weapon": [500, 3000]}))
	t.check(hero.stocks == 2 and hero.damage == 500 and hero.meter == 250 and hero.weapon == [500, 3000] and hero.flawless == 0, "stocks and weapon carry over, 40% damage heals, a quarter of the meter stays")
	run.heroes[0].picked = "quiet_rest"
	Run.next(run)
	var cfg := Run.config(run)
	var sim := kit.sim_of(cfg)
	t.check(kit.at(sim, 0, C.F.STOCKS) == 2 and kit.at(sim, 0, C.F.DAMAGE) == 500 and kit.at(sim, 0, C.F.WEAPON) == 1 and kit.at(sim, 0, C.F.DURABILITY) == 500 and kit.at(sim, 0, C.F.ULT_METER) == 250, "the next wave starts exactly there")
	t.check(Run.report(run, sim).is_empty(), "an unfinished simulation has no report")
	for i in range(1, sim.n):
		kit.put(sim, i, C.F.STOCKS, 0)
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	kit.idle(sim, 1)
	var report := Run.report(run, sim)
	t.check(report.cleared and report.foes == sim.n - 1 and report.heroes[0].weapon.size() == 2, "a won simulation reports a cleared wave")
	var other := run.duplicate(true)
	other.id = "else"
	t.check(Run.report(other, sim).is_empty() and not Run.advance(other, report), "a report belongs to one run")
	Run.advance(run, report)
	t.check(not Run.advance(run, report), "a report counts once")
	# Bosses give a stock back, up to the cap.
	for case: Array in [[1, 0, 2], [3, 0, 3], [3, 1, 4], [5, 2, 5]]:
		var boss := Run.create("solo", [kit.hero()], 3, "boss")
		boss.wave = 5
		boss.cleared = 4
		boss.heroes[0].stocks = case[0]
		if case[1] > 0:
			boss.heroes[0].ups = {"another_chance": case[1]}
		Run.advance(boss, won(boss))
		t.check(boss.heroes[0].stocks == case[2] and boss.heroes[0].bosses == 1 and boss.heroes[0].rerolls == 3, "after a boss %d stocks become %d with %d upgrades" % [case[0], case[2], case[1]])
	# A lost wave ends it. A partner who fell comes back when the wave was cleared.
	var lost := Run.create("solo", [kit.hero()], 3, "lost")
	Run.advance(lost, won(lost, {"cleared": false}, {"stocks": 0}))
	t.check(lost.phase == "over" and lost.cleared == 0 and Run.config(lost).is_empty() and not Run.next(lost), "no stocks left ends the run")
	var pair := Run.create("local", [kit.hero(), kit.hero("owen")], 3, "pair")
	var saved := won(pair)
	saved.heroes[1].stocks = 0
	Run.advance(pair, saved)
	t.check(pair.phase == "pick" and pair.heroes[1].stocks == 1 and pair.heroes[1].damage == 0, "a fallen partner returns on one stock")
	# The safety clock repeats the wave at a price and can not go on for ever.
	var slow := Run.create("solo", [kit.hero()], 3, "slow")
	var seen: Array[int] = []
	var seeds := {}
	while slow.phase == "fight" and seen.size() < 20:
		seeds[Run.config(slow).seed] = true
		Run.advance(slow, won(slow, {"cleared": false, "stalled": true}))
		seen.append(slow.heroes[0].stocks)
	t.check(slow.phase == "over" and slow.cleared == 0 and seen == [2, 1, 0] and seeds.size() == 3, "running from a wave costs a stock each time and then the run")
	# Leaving in the middle of a wave.
	var left := Run.create("solo", [kit.hero()], 3, "left")
	t.check(not Run.interrupted(left), "a wave that never began costs nothing")
	left.live = 1
	t.check(Run.interrupted(left) and left.heroes[0].stocks == 2 and not Run.interrupted(left), "leaving a fight costs one stock, once")
	left.live = 1
	left.heroes[0].stocks = 1
	Run.interrupted(left)
	t.check(left.heroes[0].stocks == 1 and left.heroes[0].damage == 600, "on the last stock it leaves a wound instead")
	# Rules reach both sides, weapons rest while a wave forbids them.
	var bare := Run.create("solo", [kit.hero("kaden")], 1, "bare")
	bare.heroes[0].weapon = [700, 2000]
	for n in range(11, 400):
		bare.wave = n
		bare.cleared = n - 1
		if Run.wave(bare).rules.has("empty_hands"):
			break
	var quiet := kit.sim_of(Run.config(bare))
	quiet.S[C.H.PHASE] = C.Ph.GAME_SET
	quiet.S[C.H.WINNER] = 0
	t.check(not quiet.cfg.weapons and kit.at(quiet, 0, C.F.WEAPON) == 0 and Run.report(bare, quiet).heroes[0].weapon == [700, 2000], "a wave without weapons gives the weapon back afterwards")
	# Every mode, and George's own rarity.
	t.check(Run.create("solo", [kit.hero(), kit.hero()], 1).is_empty() and Run.create("local", [kit.hero()], 1).is_empty() and Run.create("pvp", [kit.hero()], 1).is_empty(), "a mode needs its number of heroes")
	t.check(not Run.create("solo", [kit.hero("mastergeorge")], 1).is_empty() and Run.create("solo", [{"char": "mastergeorge", "rarity": "standard"}], 1).is_empty(), "Master George keeps his own rarity")
	t.check(Run.create("solo", [kit.hero()], 1).id != Run.create("solo", [kit.hero()], 1).id, "every run has its own id")


func damaged() -> void:
	var run := Run.create("local", [kit.hero(), kit.hero("owen")], 3, "broken")
	Run.advance(run, won(run))
	var refused := true
	for bad: Variant in [null, 5, "run", [], {}, {"v": 1}, _with(run, "v", 2), _with(run, "mode", "solo"), _with(run, "mode", 4), _with(run, "phase", "won"), _with(run, "id", ""), _with(run, "id", "../../x"),
			_with(run, "id", "x".repeat(90)), _with(run, "heroes", []), _with(run, "heroes", [1, 2]), _with(run, "heroes", [{}, {}]), _with(run, "cleared", 0), _with(run, "wave", 50), _with(run, "phase", "fight")]:
		refused = refused and Run.clean(bad).is_empty()
	t.check(refused, "damaged, incomplete or contradicting runs are refused")
	var wild := run.duplicate(true)
	wild.seed = -5
	wild["extra"] = "x".repeat(100000)
	wild.stats = {"ticks": 1e300, "kos": -4, "damage": NAN, "combo": "many"}
	wild.heroes[0].merge({"stocks": 900, "damage": -5, "meter": 99999, "rerolls": 1e12, "ups": {"heavy_hands": 500, "root_access": 3, "divine_intervention": -1, "keen_eye": "2"}, "weapon": [1e9, 1e9], "gear": {"outfit": "../secret", "hair": 5}, "name": "n".repeat(500), "flawless": INF}, true)
	var tidy := Run.clean(wild)
	var h: Dictionary = tidy.heroes[0]
	t.check(not tidy.has("extra") and tidy.seed == 0 and h.stocks == Run.STOCKS_MAX and h.damage == 0 and h.meter == 1000 and h.ups == {"heavy_hands": 5} and h.gear.is_empty() and h.name.length() == 24 and h.flawless == 0, "hostile numbers are bounded and unknown fields dropped")
	t.check(h.weapon == [RunMods.DURATION_MAX, RunMods.DURATION_MAX] and Run.clean(tidy) == tidy, "cleaning twice changes nothing")
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var stable := true
	for k in 400:
		var noisy: Dictionary = JSON.parse_string(JSON.stringify(run))
		for q in 3:
			var parts: Array = [noisy]
			if noisy.get("stats") is Dictionary:
				parts.append(noisy.stats)
			if noisy.get("heroes") is Array and noisy.heroes.size() == 2:
				parts.append_array(noisy.heroes.filter(func(v: Variant) -> bool: return v is Dictionary))
			var target: Dictionary = parts[rng.randi() % parts.size()]
			if target.is_empty():
				continue
			target[target.keys()[rng.randi() % target.size()]] = [null, -1, 1e18, "x", [], {}, true, 0.5][rng.randi() % 8]
		var out := Run.clean(noisy)
		if not out.is_empty():
			stable = stable and Run.clean(out) == out and Run.wave(out).foes.size() > 0 and (out.phase != "pick" or Run.offers(out, 0).size() in [0, 3])
	t.check(stable, "400 randomly damaged runs are refused or usable")


func _with(run: Dictionary, key: String, value: Variant) -> Dictionary:
	var out := run.duplicate(true)
	out[key] = value
	return out
