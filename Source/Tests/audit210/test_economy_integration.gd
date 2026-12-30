extends SceneTree
## Independent audit of the 2.1 rewards: matches, trials, event, vouchers, gifts and migration on ONE profile,
## through the real Save and Economy autoloads. A refused write is a real one: another process holds the lock.
## Synthetic keys, vouchers and dates only. No network.
##
##   python qa111.py KEY res://Tests/audit210/test_economy_integration.gd [matches|view|trials|ledger|gifts|migration|limits]
##   "cost" only runs by name. It times gift commits against ordinary ones on this computer.

const C := preload("res://Scripts/sim/sim_const.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const SaveScript := preload("res://Scripts/meta/save.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Founders := preload("res://Scripts/meta/founders.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Redemption := preload("res://Scripts/promo/redemption.gd")
const Trusted := preload("res://Scripts/promo/trusted_service.gd")
const Book := preload("res://Scripts/gifts/gift_book.gd")
const Proof := preload("res://Scripts/gifts/gift_proof.gd")
const Boss := preload("res://Scripts/story/boss_progress.gd")
const Story := preload("res://Scripts/story/story_progress.gd")
const Daily := preload("res://Scripts/story/daily.gd")
const View := preload("res://Scripts/match/match_view.tscn")
const Harness := preload("res://Tests/meta/harness.gd")
const LEGACY := "res://Tests/meta/fixtures/profile-2.0.0.sav"
const PARTS := ["matches", "view", "trials", "ledger", "gifts", "migration", "limits"]

var t := Harness.new()
var save: Node
var economy: Node
var paid: Array[int] = []
var dirs: Array[String] = []


class SlowAuthority extends Trusted:
	var owner := "audit fixture".sha256_text()
	var requests := 0

	func _post(body: Dictionary, _token: String) -> Dictionary:
		requests += 1
		for i in 6:
			await (Engine.get_main_loop() as SceneTree).process_frame
		return {"ok": true, "commitment": body.proof.sha256_text(), "account": body.account, "request_id": body.request_id}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary() or DisplayServer.get_name() != "headless":
		quit(2)
		return
	save = root.get_node("Save")
	economy = root.get_node("Economy")
	economy.today_override = "2026-12-28"
	economy.coins_changed.connect(func(_balance: int, delta: int) -> void: paid.append(delta))
	var wanted := OS.get_cmdline_user_args()
	for part: String in PARTS + ["cost"]:
		if part in wanted or (wanted.is_empty() and part in PARTS):
			var began := Time.get_ticks_msec()
			await call("_" + part)
			print("INFO %s took %.1f s" % [part, (Time.get_ticks_msec() - began) / 1000.0])
	for path: String in dirs:
		Files.remove_dir(path)
	Files.cleanup()
	t.finish(self)


# ---------------------------------------------------------------- tools
func _fresh(id: String) -> void:
	save.dir = Files.base() + id + "/"
	dirs.append(save.dir)
	save.load_profile()
	t.check(save.load_status == "new" and Achievements.sync().saved, id + ": new isolated profile")


func _path() -> String:
	return save.dir + SaveScript.FILE


## The next commits fail the way they do while another copy of the game is saving.
func _refuse(on: bool) -> void:
	var lock := _path() + ".lock"
	if on:
		DirAccess.make_dir_recursive_absolute(lock)
		Files.write_checked(lock + "/other-writer", "held")
	else:
		Files.remove_dir(lock)


func _seed(changes: Dictionary) -> void:
	save.profile.merge(changes, true)
	t.check(save.commit(), "seed profile")


func _sum(values: Array) -> int:
	return values.reduce(func(a: int, b: int) -> int: return a + b, 0)


## One reward or payment has to pass the same questions whatever service it belongs to.
## The shop has never sent coins_changed, its screen reads the balance itself.
func _transact(label: String, delta: Variant, accepted: Callable, action: Callable, announced := true) -> Variant:
	var before: Dictionary = save.profile.duplicate(true)
	var disk := Files.read_text(_path())
	paid.clear()
	_refuse(true)
	var refused: Variant = await action.call()
	_refuse(false)
	t.check(not accepted.call(refused) and save.profile == before and Files.read_text(_path()) == disk and paid.is_empty(),
		label + ": a refused write leaves memory, disk and the coin counter alone")
	var result: Variant = await action.call()
	var expected: int = delta.call(result) if delta is Callable else delta
	t.check(accepted.call(result), "%s: the same request succeeds afterwards (%s)" % [label, str(result).left(110)])
	t.check(save.profile.coins == before.coins + expected, "%s: %+d coins" % [label, expected])
	t.check(_sum(paid) == (expected if announced else 0), label + ": the coin counter hears of it once")
	t.check(save.profile.revision == before.revision + 1 and SaveScript._read(_path()) == save.profile, label + ": one commit holds everything")
	var settled: Dictionary = save.profile.duplicate(true)
	save.load_profile()
	t.check(save.load_status == "ok" and save.profile == settled, label + ": identical after a restart")
	paid.clear()
	await action.call()
	t.check(save.profile == settled and paid.is_empty(), label + ": a repeat after the restart pays nothing")
	return result


func _bout(id: String, fighter := "mason", changes := {}) -> Dictionary:
	var out := {"mode": "online", "match_id": id, "reason": "stocks", "local_slot": 1, "winner": 1, "winner_team": 0,
		"duration_ticks": 2400, "difficulty": "normal", "players": [
			{"kind": "remote", "char": "noel", "team": 0, "stocks": 0, "kos": 0, "falls": 3},
			{"kind": "human", "char": fighter, "team": 0, "kos": 2, "aerial_kos": 1, "weapon": "staff", "pickups": 1,
				"stocks": 3, "falls": 0, "damage_taken_raw": 0, "final_damage": 0, "custom": {}}]}
	out.merge(changes, true)
	return out


# ---------------------------------------------------------------- achievements inside Economy
func _matches() -> void:
	_fresh("matches")
	var stats: Dictionary = save.profile.stats
	stats.chars = {"mason": {"wins": 49}}
	stats.online.wins = 499
	save.profile.erase("achievements")
	_seed({"stats": stats})
	t.check(Achievements.sync().saved, "import before the first 2.1 match")
	save.profile.achievements.counters.skybreaker = 99
	_seed({})
	var bout := _bout("audit-1")
	var gain: Dictionary = await _transact("threshold match", 350, func(r: Dictionary) -> bool: return r.paid, economy.award_match.bind(bout))
	var ids: Array = gain.get("unlocked", [])
	ids.sort()
	t.check(ids == ["perfect_discipline", "rosary_guardian", "skybreaker", "the_untouchable", "veteran"], "all five thresholds unlock with that match: " + str(ids))
	var disk: Dictionary = SaveScript._read(_path())
	var together: bool = disk.match_awards.has("audit-1") and disk.achievements.receipts.has("audit-1") and disk.stats.chars.mason.wins == 50 \
		and disk.stats.online.wins == 500 and disk.achievements.counters.veteran == 500
	for id: String in ids:
		for item: String in Exclusive.items_for(id):
			together = together and disk.owned_items.get(item) == true and disk.item_acquired.get(item, 0) > 0
	t.check(together, "receipt, statistics, counters, cosmetics and dates are in the same file")
	var shop := Shop.new()
	save.grant("mason", "standard")
	t.check(shop.equip("mason", "outfit", "rosary_guardian").ok and save.gear_for("mason").get("outfit") == "rosary_guardian", "the unlocked outfit can be worn")

	# What App and MatchView report when somebody leaves, and what each side may keep.
	for row: Array in [["disconnect", 1, 150, "win", true], ["disconnect", 0, 0, "left", true], ["forfeit", 1, 150, "win", true],
			["forfeit", 0, 0, "forfeit", true], ["no_contest", -1, 0, "no_contest", false]]:
		var label := "%s, %s" % [row[0], "opponent gone" if row[1] == 1 else "nobody" if row[1] < 0 else "own exit"]
		var before: Dictionary = save.profile.duplicate(true)
		var left := _bout("gone-%s-%d" % [row[0], row[1]], "gavin", {"reason": row[0], "winner": row[1]})
		var award: Dictionary = economy.award_match(left)
		t.check(award.coins == row[2] and award.reason == row[3] and save.profile.coins == before.coins + row[2], label + ": %d coins" % row[2])
		t.check(save.profile.achievements == before.achievements and save.profile.owned_items == before.owned_items, label + ": no achievement progress")
		t.check((save.profile.revision == before.revision + 1) == row[4], label + ": statistics %s" % ("recorded once" if row[4] else "untouched"))
		var settled: Dictionary = save.profile.duplicate(true)
		economy.award_match(left)
		t.check(save.profile == settled, label + ": a second notice changes nothing")
	var short: Dictionary = economy.award_match(_bout("short", "gavin", {"duration_ticks": 1199}))
	t.check(short.reason == "short" and save.profile.achievements.counters.reality_fracture == 0, "a match under 20 seconds has no credit")

	# A team win still counts when the partner finished it.
	var team := _bout("team", "gavin", {"winner": 2, "winner_team": 1})
	team.players[0].team = 2
	team.players[1].merge({"team": 1, "stocks": 0, "falls": 3, "final_damage": 250}, true)
	team.players.append({"kind": "remote", "char": "owen", "team": 1, "stocks": 1, "falls": 2})
	t.check(economy.award_match(team).won and save.profile.achievements.counters.reality_fracture == 1, "team win credited to a fighter who was already out")
	t.check(not Achievements.is_unlocked("last_second"), "but a survivor's achievement needs a surviving stock")
	var cpu := _bout("cpu-room", "gavin")
	cpu.players[0].kind = "cpu"
	var wins: int = save.profile.achievements.counters.veteran
	economy.award_match(cpu)
	t.check(save.profile.achievements.counters.veteran == wins, "a room with only computer opponents is no multiplayer win")


## The fields must come out of a real MatchView in the shape the achievements read.
func _view() -> void:
	_fresh("view")
	for case: Array in [["finish", "stocks", true], ["disconnect", "disconnect", false]]:
		var view: Node2D = View.instantiate()
		var results: Array = []
		view.setup({"seed": 11, "arena": "dojo", "stocks": 1, "time": 120, "balanced": false, "mode": "solo", "difficulty": "hard",
			"match_id": "view-" + case[0], "players": [
				{"name": "A", "char": "gavin", "rarity": "standard", "kind": "human", "local_slot": 0},
				{"name": "B", "char": "noel", "rarity": "standard", "kind": "cpu", "local_slot": 1}]})
		view.connect(&"finished", func(r: Dictionary) -> void: results.append(r))
		root.add_child(view)
		view.set_physics_process(false)
		view.set_process(false)
		view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
			var idle := PackedInt32Array()
			idle.resize(sim.n)
			return idle
		for i in 3000:
			if not results.is_empty():
				break
			if i == 1260:
				if not case[2]:
					view.forfeit(1, "disconnect")
					break
				var me: int = C.H.SIZE
				var foe: int = C.H.SIZE + C.F.SIZE
				view.sim.S[me + C.F.DAMAGE] = 2009
				view.sim.S[foe + C.F.Y] = 4000 * C.SUB
				view.sim.S[foe + C.F.GROUNDED] = 0
			view._physics_process(1.0 / 60.0)
		t.check(results.size() == 1 and results[0].reason == case[1] and results[0].winner == 0, "%s: a real match reports one result" % case[0])
		if results.is_empty():
			view.free()
			continue
		var player: Dictionary = results[0].players[0]
		var typed := true
		for key: String in ["kos", "falls", "stocks", "final_damage", "damage_taken_raw", "aerial_kos", "pickups"]:
			typed = typed and player.get(key) is int
		t.check(typed and player.get("weapon") is String and player.get("custom") is Dictionary, "%s: every field the achievements read is there" % case[0])
		var award: Dictionary = economy.award_match(results[0])
		if case[2]:
			t.check(player.final_damage == 200 and award.paid and Achievements.is_unlocked("last_second") and Achievements.is_unlocked("perfect_discipline"),
				"finish: 200%% on the last stock is recognised (%s)" % str(award.get("unlocked")))
			t.check(save.profile.achievements.counters.reality_fracture == 1, "finish: one win as Gavin")
		else:
			t.check(award.paid and award.won and award.get("unlocked", []).is_empty() and save.profile.achievements.counters.reality_fracture == 1,
				"disconnect: coins for the player who stayed, no achievement credit")
		root.remove_child(view)
		view.free()


# ---------------------------------------------------------------- Grandmaster trials on the real screen
func _trials() -> void:
	_fresh("trials")
	var game: Control = load("res://UI/Screens/story_match.tscn").instantiate()
	root.add_child(game)
	var expected := 0
	for id: String in ["duel", "coop"]:
		var trial: Dictionary = Achievements.TRIALS[id]
		var board: Control = load("res://UI/Screens/boss.tscn").instantiate()
		root.add_child(board)
		board.enter({"mode": id})
		await process_frame
		var args: Dictionary = board.fight()
		board.queue_free()
		game.enter(args)
		var before: Dictionary = save.profile.duplicate(true)
		await _fight(game, "quit")
		t.check(save.profile == before, id + ": leaving a running fight records and pays nothing")
		game.enter(args)
		await _fight(game, "clock")
		t.check(game._outcome.get("won") == false and not game._unsaved and Boss.record(id).attempts == 1 and Boss.record(id).wins == 0
			and save.profile.coins == before.coins and not Achievements.is_unlocked(trial.group), id + ": a lead when time runs out is not a victory")
		game._restart()
		await _fight(game, "robot")
		t.check(Boss.record(id).wins == 0 and save.profile.coins == before.coins and not Achievements.is_unlocked(trial.group), id + ": automated input earns nothing")

		before = save.profile.duplicate(true)
		var disk := Files.read_text(_path())
		paid.clear()
		game._restart()
		_refuse(true)
		await _fight(game, "win")
		_refuse(false)
		t.check(game._outcome.get("won") == true and game._unsaved and game._save_retry.visible and game._retry.disabled, id + ": a refused write is reported with a retry")
		t.check(save.profile == before and Files.read_text(_path()) == disk and paid.is_empty(), id + ": and nothing was kept")
		game._save_result()
		t.check(not game._unsaved and save.profile.coins == before.coins + trial.coins and paid == [trial.coins] and save.profile.revision == before.revision + 1,
			"%s: the retry pays %d coins in one commit" % [id, trial.coins])
		var complete := Achievements.is_unlocked(trial.group) and Boss.has_badge(trial.badge)
		for item: String in Exclusive.items_for(trial.group):
			complete = complete and Exclusive.owns(item)
		t.check(complete and SaveScript._read(_path()) == save.profile, id + ": badge, claim, date and every cosmetic are saved with the coins")
		var settled: Dictionary = save.profile.duplicate(true)
		game._save_result()
		t.check(save.profile == settled, id + ": pressing Retry save again pays nothing")
		save.load_profile()
		game._save_result()
		t.check(save.profile == settled, id + ": nor after a restart")
		game._restart()
		await _fight(game, "win")
		t.check(not game._unsaved and Boss.record(id).wins == 2 and save.profile.coins == settled.coins, id + ": a second victory counts but the first-clear reward is not repeated")
		expected += int(trial.coins)
		t.check(Achievements.is_unlocked("coop") == (id == "coop"), id + ": solo and co-op are separate claims")
		game.leave()
	t.check(save.profile.coins == expected and not save.owns("mastergeorge"), "75,000 coins in all, and nobody owns Master George")
	root.remove_child(game)
	game.free()


## Only positions the fight for its last exchange. The simulation, referee, screen and save decide the rest.
func _fight(game: Control, how: String) -> void:
	var view: Node = game.view
	var session: RefCounted = game.session
	var george: int = session.enemies[0]
	view.set_physics_process(false)
	view.set_process(false)
	game._begin()
	if how == "robot":
		view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
			var idle := PackedInt32Array()
			idle.resize(sim.n)
			return idle
	var placed := false
	for i in 3000:
		if view._done:
			break
		if not placed and view.sim.S[C.H.PHASE] == C.Ph.FIGHT and session.fight_ticks >= 20:
			placed = true
			if how == "quit":
				game.leave()
				return
			session.put(george, C.F.STOCKS, 1)
			session.put(george, C.F.FALLS, 2)
			if how == "clock":
				view.sim.S[C.H.TIME_LEFT] = 1
			else:
				session.put(george, C.F.Y, 4000 * C.SUB)
				session.put(george, C.F.GROUNDED, 0)
		view._physics_process(1.0 / 60.0)
	t.check(view._done, how + ": the fight ended")
	await process_frame
	await process_frame


# ---------------------------------------------------------------- every service on one wallet
func _voucher(service: Redemption, index: int, changes: Dictionary) -> String:
	var code := (Redemption.ALPHABET + Redemption.ALPHABET).substr(index, Redemption.LENGTH)
	var row := {"items": [], "coins": 25, "tokens": {}, "disabled": false, "starts": 0, "expires": 0, "max_per_account": 1, "max_global": 0, "account": ""}
	row.merge(changes, true)
	service._vouchers[Redemption._proof(code).sha256_text()] = Files.parse(JSON.stringify(row))
	return code


static func _release(date: String) -> Array:
	return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(["Date: " + date]), JSON.stringify({"tag_name": "v2.1.0",
		"published_at": "2026-12-28T18:23:47Z", "draft": false, "prerelease": false}).to_utf8_buffer()]


func _ledger() -> void:
	_fresh("ledger")
	_seed({"coins": 20000})
	var start: int = save.profile.coins
	var total := 0
	var ok := func(r: Dictionary) -> bool: return r.get("ok") == true
	await _transact("match", 350, func(r: Dictionary) -> bool: return r.paid, economy.award_match.bind(_bout("ledger-1")))
	var shop := Shop.new()
	await _transact("shop item", -250, ok, shop.purchase.bind("icon", "sun", shop.new_transaction_id()), false)
	await _transact("shop token", -600, ok, shop.purchase.bind("token", "char_bronze", shop.new_transaction_id()), false)
	var order: String = economy.crate_quote().transaction_id
	var crate: Dictionary = await _transact("crate", func(r: Dictionary) -> int: return r.result.refund - r.price, ok, func() -> Dictionary:
		var opened: Dictionary = economy.open_crate("standard", {}, order)
		economy.finish_crate()
		return opened)
	var promo := Redemption.new()
	promo._vouchers = {}
	var code := _voucher(promo, 0, {"items": ["outfit:blackout", "victory:obsidian"], "tokens": {"char_gold": 3}})
	await _transact("voucher", 25, ok, func() -> Dictionary: return await promo.redeem(code))
	Founders.test_response = _release("Tue, 29 Dec 2026 10:00:00 GMT")
	await _transact("OG claim", 50000, func(r: String) -> bool: return r == "claimed", func() -> String: return await Founders.claim())
	await _transact("daily", Daily.REWARD, ok, Daily.claim)
	var mission: Dictionary = Story.missions()[0]
	var reward: Variant = mission.reward
	await _transact("story clear", int(reward.coins if reward is Dictionary else reward), func(r: bool) -> bool: return r, Story.complete.bind(mission, 3))
	total = 350 - 250 - 600 + crate.result.refund - crate.price + 25 + 50000 + Daily.REWARD + int(reward.coins if reward is Dictionary else reward)

	var mine := Crypto.new().generate_rsa(2048)
	var theirs := Crypto.new().generate_rsa(2048)
	var me := mine.save_to_string(true).sha256_text()
	var friend := theirs.save_to_string(true).sha256_text()
	var book := Book.new(save, economy)
	var yes := func(r: bool) -> bool: return r
	await _transact("gift key", 0, yes, book.initialize.bind(mine))
	var give := Proof.payment(mine, "give", Proof.nonce(), me, friend, 300)
	await _transact("gift debit", -300, yes, book.reserve.bind(give, "Pat"))
	var no := Proof.payment(theirs, "decline", give.tx, me, friend, 300)
	await _transact("gift refund", 300, yes, book.settle.bind(no))
	var incoming := Proof.payment(theirs, "give", Proof.nonce(), friend, me, 500)
	# A repeated delivery is acknowledged again, so only the wallet shows that it was not paid again.
	await _transact("gift credit", 500, func(r: String) -> bool: return r == "receipt", book.receive.bind(incoming, "Pat"))
	total += 500
	t.check(save.profile.coins == start + total, "twelve transactions add up to the final balance")
	t.check(save.profile.tokens.get("char_gold") == 8 and save.profile.tokens.get("rarity_gold") == 5 and save.profile.tokens.get("char_bronze") == 1, "tokens from the shop, event and voucher add up")
	var kept := Exclusive.items_for("og") + (["outfit:blackout", "victory:obsidian", "icon:sun", "outfit:perfect_discipline"] as Array[String])
	t.check(kept.all(func(item: String) -> bool: return save.profile.owned_items.get(item) == true and save.profile.item_acquired.get(item, 0) > 0), "no service lost another one's cosmetics")

	# The wallet keeps moving while a trusted server is asked about a limited voucher.
	var server := SlowAuthority.new()
	promo.authority = server
	Trusted.endpoint = "https://example.invalid/"
	Trusted.session = func() -> Dictionary: return {"account": server.owner, "token": "fixture"}
	var limited := _voucher(promo, 1, {"max_global": 1, "coins": 1000, "items": ["frame:developers_choice"]})
	var before: Dictionary = save.profile.duplicate(true)
	var answer := {}
	var ask := func() -> void: answer.merge(await promo.redeem(limited))
	ask.call()
	await process_frame
	t.check(server.requests == 1 and answer.is_empty(), "request is in flight")
	t.check((await promo.redeem(code)).reason == "busy", "a second redemption waits")
	var other := Proof.payment(mine, "give", Proof.nonce(), me, friend, 700)
	t.check(economy.award_match(_bout("ledger-2")).coins == 150 and book.reserve(other, "Pat"), "a match and a gift settle meanwhile")
	for i in 30:
		if not answer.is_empty():
			break
		await process_frame
	t.check(answer.get("ok") == true and save.profile.coins == before.coins + 1000 + 150 - 700 and book.pending().has(friend)
		and save.profile.match_awards.has("ledger-2") and Exclusive.owns("frame:developers_choice"), "the late voucher overwrites neither")
	Trusted.endpoint = ""
	Trusted.session = Callable()


# ---------------------------------------------------------------- gifts between two saves
func _gifts() -> void:
	_fresh("gifts")
	_seed({"coins": 5000})
	var friend: Node = SaveScript.new()
	friend.dir = Files.base() + "friend/"
	dirs.append(friend.dir)
	friend.load_profile()
	friend.profile.coins = 100
	var keys := [Crypto.new().generate_rsa(2048), Crypto.new().generate_rsa(2048)]
	var ids: Array = keys.map(func(k: CryptoKey) -> String: return k.save_to_string(true).sha256_text())
	var mine := Book.new(save, economy)
	var theirs := Book.new(friend)
	t.check(mine.initialize(keys[0]) and theirs.initialize(keys[1]), "two wallets")
	var world: int = save.profile.coins + friend.profile.coins
	var give := Proof.payment(keys[0], "give", Proof.nonce(), ids[0], ids[1], 400)
	t.check(mine.reserve(give, "Pat") and theirs.receive(give, "Robin") == "receipt" and friend.profile.coins == 500, "credit is saved, the receipt is not delivered")
	# The receiver's file is damaged before the sender hears back. The backup is from before the credit.
	Files.write_checked(friend.dir + SaveScript.FILE, "{torn")
	friend.load_profile()
	t.check(friend.load_status == "recovered" and friend.profile.coins == 100, "receiver recovers the previous save")
	save.load_profile()
	t.check(mine.pending().has(ids[1]) and theirs.receive(mine.pending()[ids[1]].packet, "Robin") == "receipt" and friend.profile.coins == 500, "the queued gift is credited again, once")
	t.check(mine.settle(Proof.payment(keys[1], "receipt", give.tx, ids[0], ids[1], 400)) and save.profile.coins + friend.profile.coins == world, "no gold appears or disappears")

	# History shows 100 entries. The replay record must outlive it.
	var first := {"kind": "give", "tx": Proof.nonce(), "from": ids[0], "to": ids[1], "amount": 1}
	t.check(theirs.receive(first, "Robin") == "receipt", "one more gift")
	for i in Book.HISTORY_LIMIT - 2:
		friend.profile.gifts.history.push_front({"tx": Proof.nonce(), "peer": ids[0], "name": "Robin", "amount": 1, "time": 1, "status": "received"})
	for i in 2:
		t.check(theirs.receive({"kind": "give", "tx": Proof.nonce(), "from": ids[0], "to": ids[1], "amount": 1}, "Robin") == "receipt", "a newer one in a full history")
	friend.load_profile()
	var coins: int = friend.profile.coins
	t.check(theirs.history().size() == 100 and not theirs.history().any(func(row: Dictionary) -> bool: return row.tx == first.tx), "the older gift has left the visible history")
	t.check(theirs.receive(first, "Robin") == "receipt" and friend.profile.coins == coins, "and still cannot be credited twice")
	friend.free()


## Net passes on up to 10 gift messages a second, 32 at once. Every new one is a commit on the main thread.
func _cost() -> void:
	_fresh("cost")
	var key := Crypto.new().generate_rsa(2048)
	var me := key.save_to_string(true).sha256_text()
	var book := Book.new(save, economy)
	book.initialize(key)
	for held: int in [0, 1000, 5000]:
		while save.profile.gifts.decisions.size() < held:
			save.profile.gifts.decisions[Proof.nonce().sha256_text()] = 1
		save.commit()
		var plain: Array[int] = []
		var gifts: Array[int] = []
		# Alternate, so other work on this computer weighs on both in the same way.
		for i in 15:
			var at := Time.get_ticks_usec()
			save.commit()
			plain.append(Time.get_ticks_usec() - at)
			at = Time.get_ticks_usec()
			book.receive({"kind": "give", "tx": Proof.nonce(), "from": "a".repeat(64), "to": me, "amount": 1}, "Robin")
			gifts.append(Time.get_ticks_usec() - at)
		plain.sort()
		gifts.sort()
		print("INFO %d saved decisions, %d KB: ordinary commit %.1f ms, incoming gift %.1f ms (medians of 15, fastest %.1f and %.1f)" % [held,
			Files.read_text(_path()).length() / 1024, plain[7] / 1000.0, gifts[7] / 1000.0, plain[0] / 1000.0, gifts[0] / 1000.0])


# ---------------------------------------------------------------- 2.0 profiles
func _old_save(id: String, changes: Dictionary) -> String:
	var data: Dictionary = SaveScript._whole_numbers(SaveScript._read_document(LEGACY))
	for key: String in changes:
		if changes[key] is Dictionary and data.get(key) is Dictionary:
			data[key].merge(changes[key], true)
		else:
			data[key] = changes[key]
	var body := JSON.stringify(data, "", true, true)
	var text := JSON.stringify({"format": SaveScript.FORMAT, "schema": 4, "sha256": SaveScript._digest(body), "data": body})
	save.dir = Files.base() + id + "/"
	dirs.append(save.dir)
	DirAccess.make_dir_recursive_absolute(save.dir)
	Files.write_checked(_path(), text)
	save.load_profile()
	t.check(save.load_status == "ok" and save.profile.schema == SaveScript.SCHEMA and Files.read_text(_path() + SaveScript.MIGRATION_BACKUP) == text, id + ": 2.0 profile migrates and its original is archived")
	return text


func _migration() -> void:
	_old_save("veteran", {
		"boss": {"badges": {"grandmaster_defeated": true, "strength_in_numbers": true}, "records": {
			"duel": {"attempts": 9, "wins": 1, "best_ticks": 15000}, "coop": {"attempts": 4, "wins": 1, "best_ticks": 28800}}},
		"stats": {"chars": {"kyle": {"wins": 50}, "mason": {"wins": 12}}}})
	var before: Dictionary = save.profile.duplicate(true)
	_refuse(true)
	t.check(not Achievements.sync().saved and save.profile == before, "a refused boot import changes nothing")
	_refuse(false)
	paid.clear()
	var synced := Achievements.sync()
	t.check(synced.saved and save.profile.coins == before.coins + 40000 and paid == [40000], "2.0 duel victory is topped up from 10,000 to 50,000")
	t.check(Achievements.is_unlocked("solo") and Achievements.is_unlocked("holy_vanguard") and not Achievements.is_unlocked("coop") and not Achievements.is_unlocked("rosary_guardian"),
		"documented victories only, a co-op timeout is not one")
	var kept := true
	for key: String in ["inventory", "equipped", "gear", "loadouts", "story", "custom_fighters", "mastery", "match_awards", "stats", "tokens", "favorites", "pity"]:
		kept = kept and save.profile.get(key) == before.get(key)
	t.check(kept and before.owned_items.keys().all(func(k: String) -> bool: return save.profile.owned_items.get(k) == true), "earlier progress and purchases stay as they were")
	var settled: Dictionary = save.profile.duplicate(true)
	save.load_profile()
	t.check(save.profile == settled and Achievements.sync().coins == 0 and save.profile == settled, "the next start imports and pays nothing")
	# The 2.0 fixture also beat Master George in chapter 3. That receipt is
	# independent of the duel top-up and the two current optional rounds.
	t.check(Story.beat_the_master("c3m15") and not Story.beat_the_master("c6m15") and not Story.beat_the_master("c12m15"),
		"only the original story victory survived the import")
	paid.clear()
	t.check(Story.complete(Story.mission("c3m15"), 1) and paid.is_empty() and save.profile == settled,
		"replaying the first promotion after import pays neither a mission reward nor a second duel top-up")
	# The last backup is still the 2.0 file or the migrated one without the import.
	Files.write_checked(_path(), "{torn")
	save.load_profile()
	Achievements.sync()
	t.check(save.load_status == "recovered" and save.profile.coins == settled.coins and Achievements.is_unlocked("solo"), "recovery from a backup reaches the same balance, not a second top-up")

	# main.gd offers to retry a refused import later. Matches can be played until then.
	_old_save("late", {"stats": {"chars": {"kyle": {"wins": 49}}, "online": {"wins": 99}}})
	_refuse(true)
	t.check(not Achievements.sync().saved, "late: import refused at start")
	_refuse(false)
	var award: Dictionary = economy.award_match(_bout("late-1", "kyle", {"reason": "disconnect"}))
	t.check(award.won and Achievements.sync().saved, "late: the opponent disconnects, then the import succeeds")
	t.check(not Achievements.is_unlocked("holy_vanguard") and not Achievements.is_unlocked("centurion"), "late: a disconnect win in 2.1 does not become a 2.0 victory")


# ---------------------------------------------------------------- full wallets
func _limits() -> void:
	_fresh("limits")
	var shop := Shop.new()
	_seed({"tokens": {"char_gold": Shop.TOKEN_LIMIT - 2}})
	Founders.test_response = _release("Wed, 30 Dec 2026 10:00:00 GMT")
	var claimed: String = await Founders.claim()
	t.check(claimed == "full" or shop.token_count("char_gold") >= Shop.TOKEN_LIMIT - 2, "OG claim (%s) keeps the token stock usable in the shop: %d" % [claimed, shop.token_count("char_gold")])
	_seed({"coins": SaveScript.COIN_LIMIT - 10})
	var game: Control = load("res://UI/Screens/story_match.tscn").instantiate()
	root.add_child(game)
	var board: Control = load("res://UI/Screens/boss.tscn").instantiate()
	root.add_child(board)
	board.enter({"mode": "duel"})
	await process_frame
	game.enter(board.fight())
	board.queue_free()
	await _fight(game, "win")
	for i in 3:
		if game._unsaved:
			game._save_result()
	t.check(game._outcome.get("won") == true, "the duel is won with 10 coins of room in the wallet")
	t.check(not game._unsaved and Boss.record("duel").wins == 1 and Exclusive.owns("outfit:grandmaster_slayer"),
		"a full wallet does not cost a Grandmaster victory its record and cosmetics")
	t.check(save.profile.coins <= SaveScript.COIN_LIMIT, "the balance stays inside its limit")
	game.leave()
	root.remove_child(game)
	game.free()
