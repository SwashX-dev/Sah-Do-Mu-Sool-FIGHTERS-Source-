extends SceneTree
## Coins, records, milestones and the suspended run on a throwaway profile. Nothing is paid twice.
const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Kit := preload("res://Tests/endless/endless_kit.gd")
const Run := preload("res://Scripts/endless/endless_run.gd")
const Records := preload("res://Scripts/endless/endless_records.gd")

var t := Harness.new()
var kit := Kit.new()
var save: Node
var economy: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires throwaway test data")
		t.finish(self)
		return
	save = root.get_node("Save")
	economy = root.get_node("Economy")
	kit.content = root.get_node("Content")
	economy.today_override = "2026-12-29"
	coins()
	records()
	failure()
	suspended()
	cleaning()
	Files.cleanup()
	t.finish(self)


func result(run: Dictionary, cleared: bool = true) -> Dictionary:
	var out := {"v": 1, "run": run.id, "wave": run.wave, "attempt": run.attempt, "stalled": false, "cleared": cleared, "ticks": 1200, "foes": 2, "bosses": int(run.wave % 5 == 0), "heroes": []}
	for h: Dictionary in run.heroes:
		out.heroes.append({"stocks": h.stocks if cleared else 0, "damage": 100, "meter": 0, "weapon": [], "falls": 0, "kos": 1, "dealt": 900, "taken": 200, "combo": 4})
	return out


## Plays until `last` is cleared and returns the coins of all commits.
func climb(run: Dictionary, last: int, seat: int = 0) -> int:
	var earned := 0
	while run.cleared < last:
		var r := result(run)
		Run.advance(run, r)
		earned += Records.commit(run, seat, r).coins
		if run.cleared < last:
			for i: int in run.heroes.size():
				Run.auto_pick(run, i)
			Run.next(run)
	return earned


func coins() -> void:
	var start: int = save.profile.coins
	var run := Run.create("solo", [kit.hero()], 1, "first")
	var first := climb(run, 1)
	t.check(first == 8 and save.profile.coins == start + 8, "wave 1 pays 8 coins")
	var again := result(run)
	again.wave = 1
	var twice := Records.commit(run, 0, again)
	t.check(twice.saved and twice.coins == 0 and twice.replayed and save.profile.coins == start + 8, "the same wave of the same run pays once")
	Run.auto_pick(run, 0)
	Run.next(run)
	var to_ten := first + climb(run, 10)
	t.check(to_ten == 4 * 8 + 24 + 4 * 14 + 42 + 100 + 200, "waves 1 to 10 pay %d, 300 of them for the first visit to 5 and 10" % to_ten)
	var second := climb(Run.create("solo", [kit.hero()], 2, "second"), 10)
	var third := climb(Run.create("solo", [kit.hero()], 3, "third"), 10)
	var fourth := climb(Run.create("solo", [kit.hero()], 4, "fourth"), 5)
	t.check(second < 90 and third < second and fourth == 0, "repeating the first waves on one day pays %d, %d and then %d" % [second, third, fourth])
	economy.today_override = "2026-12-30"
	t.check(climb(Run.create("solo", [kit.hero()], 5, "tomorrow"), 5) == 56, "a new day pays the waves again, but never the marks")
	var ok := true
	for n in range(1, 400):
		ok = ok and Records.wave_coins(n) >= Records.wave_coins(n - 1 if n % 5 != 1 or n == 1 else n - 2) * int(n % 5 == 0) and Records.wave_coins(n) in range(8, 271)
	t.check(ok and Records.wave_coins(97) == 70 and Records.wave_coins(100) == 210 and Records.wave_coins(101) == 90, "deeper waves pay more, up to a limit")


func records() -> void:
	var solo := Records.best("solo")
	t.check(solo.wave == 10 and solo.char == "kaden" and solo.ups.size() > 0 and solo.kos == 20 and solo.bosses == 2 and solo.combo == 4 and solo.ticks == 12000 and solo.damage == 900, "the best run keeps wave, fighter, upgrades and totals: %s" % [solo])
	t.check(solo.runs == 5 and Records.best("coop").wave == 0, "five runs, none of them cooperative")
	var pair := Run.create("online", [kit.hero("kyle"), kit.hero("natalie")], 9, "net")
	climb(pair, 12, 1)
	var coop := Records.best("coop")
	t.check(coop.wave == 12 and coop.char == "natalie" and coop.partner == "kyle" and Records.best("solo").wave == 10 and Records.best_wave() == 12, "a cooperative run has its own records, for the player's own seat")
	t.check(save.profile.endless.solo.wave == 10 and save.profile.endless.coop.wave == 12, "milestones can read endless.solo.wave and endless.coop.wave")
	var state: Dictionary = save.profile.get("achievements", {})
	t.check(JSON.stringify(state).contains("wave_10"), "wave 10 reached the achievements in the same save")
	Run.auto_pick(pair, 0)
	Run.auto_pick(pair, 1)
	Run.next(pair)
	var lost := result(pair, false)
	Run.advance(pair, lost)
	var before: int = save.profile.coins
	var over := Records.commit(pair, 1, lost)
	t.check(over.saved and over.coins == 0 and save.profile.coins == before and Records.history()[0].wave == 12, "a lost wave pays nothing and closes the run")
	Records.commit(pair, 1, lost)
	t.check(Records.history().filter(func(r: Dictionary) -> bool: return r.kind == "coop").size() == 1, "and is remembered once")
	var fake := lost.duplicate(true)
	fake.cleared = true
	t.check(not Records.commit(pair, 1, fake).saved, "a result that contradicts the run is refused")


func failure() -> void:
	var run := Run.create("solo", [kit.hero("owen")], 12, "fails")
	var r := result(run)
	Run.advance(run, r)
	var before: Dictionary = save.profile.duplicate(true)
	save.set("_read_only", true)
	var out := Records.commit(run, 0, r)
	t.check(not out.saved and out.coins == 0 and save.profile == before, "a failed save changes nothing")
	t.check(not Records.suspend(run) and save.profile == before, "nor does a failed suspend")
	save.set("_read_only", false)
	t.check(Records.commit(run, 0, r).saved and Records.suspended().id == "fails", "the same result can be saved afterwards")
	save.profile["coins"] = Records.COIN_LIMIT - 3
	var rich := Run.create("solo", [kit.hero()], 13, "rich")
	economy.today_override = "2026-12-31"
	t.check(climb(rich, 1) == 3 and save.profile.coins == Records.COIN_LIMIT, "coins stop at the limit")
	save.profile["coins"] = 500


func suspended() -> void:
	economy.today_override = "2027-01-01"
	var run := Run.create("partner", [kit.hero("jovanni"), kit.hero("mason", "cpu")], 21, "sleep")
	climb(run, 13)
	Run.reroll(run, 0)
	Records.suspend(run)
	var paid: int = save.profile.coins
	# A new start of the game reads the file again.
	t.check(save.commit(), "saved")
	save.call("load_profile") if save.has_method("load_profile") else save.call("_load")
	var back := Records.suspended()
	t.check(back == Run.clean(run) and Run.digest(back) == Run.digest(run), "the stored run is the same after a restart: wave %d, stocks, weapon, upgrades, rerolls" % back.wave)
	t.check(Run.offers(back, 0) == Run.offers(run, 0) and Run.offers(back, 1) == Run.offers(run, 1), "with the same three offers")
	var card: String = Run.offers(back, 0)[0].id
	for r: Dictionary in [back, run]:
		Run.pick(r, 0, card)
		Run.auto_pick(r, 1)
		Run.next(r)
	t.check(Run.config(back) == Run.config(run) and Run.wave(back).foes == Run.wave(run).foes, "and the same next wave")
	var old := result(back)
	old.wave = 13
	t.check(Records.commit(back, 0, old).coins == 0 and save.profile.coins == paid, "resuming never pays an old wave again")
	var r2 := result(back)
	Run.advance(back, r2)
	t.check(Records.commit(back, 0, r2).coins == 24, "the next wave pays as usual")
	Records.suspend(Run.create("online", [kit.hero(), kit.hero()], 1, "never"))
	t.check(Records.suspended().id == "sleep", "an online run is never stored for solo play")
	t.check(Records.discard() and Records.suspended().is_empty() and Records.history()[0].wave == 14, "giving up clears it and keeps the result")


func cleaning() -> void:
	var tidy := Records.clean({"solo": {"wave": 1e9, "kos": -3, "char": "../x", "ups": {"x": 1}, "date": "soon"}, "coop": 5, "paid": {"a": 3, "": 1, 7: 2}, "day": {"date": "2026-12-29", "waves": {"1": 2, "x": 4, "-3": 1}}, "history": [1, {"kind": "solo"}, {"kind": "solo", "char": "noel", "wave": 4}], "saved": {"v": 1}, "mark": "ten", "junk": 1})
	t.check(tidy.solo.wave == Run.MAX_WAVE and tidy.solo.kos == 0 and tidy.solo.char == "" and tidy.solo.ups.is_empty() and tidy.solo.date == "" and tidy.coop.wave == 0, "damaged records are bounded")
	t.check(tidy.paid == {"a": 3} and tidy.day.waves == {"1": 2} and tidy.history.size() == 1 and not tidy.has("saved") and not tidy.has("junk") and tidy.mark == 0, "damaged receipts, days, history and runs are dropped")
	t.check(Records.clean(tidy) == tidy and Records.clean(JSON.parse_string(JSON.stringify(tidy))) == tidy and Records.clean(null).solo.wave == 0, "cleaning is stable, also through JSON")
	var many := {}
	for k in 90:
		many["r%d" % k] = k
	t.check(Records.clean({"paid": many}).paid.size() == Records.RECEIPTS and Records.clean({"paid": many}).paid.has("r89"), "the newest receipts are kept")
