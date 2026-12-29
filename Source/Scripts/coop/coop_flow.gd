extends Node
## The match view remains alive until the peer reports the same outcome.
## Never turn a timeout, disconnection or a solo CPU finish into progression.
const C := preload("res://Scripts/sim/sim_const.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")
const Boss := preload("res://Scripts/story/boss_progress.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const Session := preload("res://Scripts/coop/coop_session.gd")
const ENDLESS := "res://Scripts/coop/coop_endless.gd"
var view: Node
var session: Session
var result := {}
var settled := false
var remaining := 50.0


static func finish(match_view: Node, active: RefCounted, cfg: Dictionary, report: Dictionary) -> void:
	var flow: Node = load("res://Scripts/coop/coop_flow.gd").new()
	flow.view = match_view
	flow.session = active
	flow.result = report
	match_view.add_child(flow)
	flow.begin(cfg)


func begin(cfg: Dictionary) -> void:
	if session == null or Net.state != Net.S.IN_MATCH or Net.create_session() != session:
		return
	var valid: bool = terminal(view, session, result) and Net.coop_partner_present() and cfg.coop == session.options
	Net.result_checked.connect(_checked, CONNECT_ONE_SHOT)
	Net.report_result(result)
	if not valid and not settled:
		_done(false)
	elif not settled:
		App.toast("Checking the final score with your partner…")


func _process(delta: float) -> void:
	if settled:
		return
	remaining -= delta
	if remaining < 0 or session == null or not Net.has_peer():
		_done(false)


func _checked(agreed: bool, detail: Dictionary) -> void:
	_done(agreed and detail.get("slot") == 1 - session.local_slot)


func _done(agreed: bool) -> void:
	if settled:
		return
	settled = true
	if Net.state != Net.S.RESULTS or Net.create_session() != session:
		return
	session.verified = agreed and Net.coop_partner_present() and terminal(view, session, result)
	var summary := {"won": false, "note": "Unconfirmed finish. No rewards or campaign progress."}
	if session.verified:
		summary = settle(view, session, result)
	App.clear_history()
	App.goto(&"coop", {"mode": session.options.mode, "result": summary})


static func terminal(v: Node, s: RefCounted, report: Dictionary) -> bool:
	if not s is Session or not is_instance_valid(v) or not v.online or not v._done or v.session != s or s._sim != v.sim:
		return false
	if s.failed or s.desynced or s.cpu_input.is_valid() or v.input_override.is_valid() or not s.has_begun():
		return false
	if report.get("reason") not in ["time", "stocks"] or v._result != report or report.get("match_id", "") == "":
		return false
	if report.match_id != "net-%d-%d" % [v.cfg.seed, s.match_id] or v.cfg.get("coop") != s.options:
		return false
	for flag: String in ["training", "testing", "debug", "developer", "replay"]:
		if v.cfg.get(flag) == true:
			return false
	if v.sim.S[C.H.PHASE] != C.Ph.DONE or v.sim.S[C.H.WINNER] != report.winner:
		return false
	if s.confirmed_tick() < s.tick - Sim.GAME_SET_TICKS or s._humans != PackedInt32Array([0, 1]):
		return false
	for i in 2:
		if v.cfg.players[i].kind != ("human" if i == s.local_slot else "remote") or v.cfg.players[i].team != 1:
			return false
	return true


static func _value(sim: RefCounted, i: int, field: int) -> int:
	return sim.S[C.H.SIZE + i * C.F.SIZE + field]


static func _trial_record(v: Node, s: Session) -> Dictionary:
	var sim: RefCounted = v.sim
	var won: bool = sim.is_winner(0) and v._result.reason == "stocks" and sim.S[C.H.R1] == 0 and _value(sim, 2, C.F.STOCKS) == 0 and _value(sim, 2, C.F.FALLS) == 3
	return {"won": won, "run_id": v._result.match_id, "damage": floori(_value(sim, s.local_slot, C.F.DMG_DEALT) / 10.0),
		"ticks": int(sim.S[C.H.TICK]) - Sim.COUNTDOWN_TICKS - Sim.GAME_SET_TICKS}


static func trial_ok(v: Node, s: RefCounted, claim: Dictionary) -> bool:
	if not s is Session or not s.verified or not terminal(v, s, v._result) or s.options.mode != "trials":
		return false
	var cfg: Dictionary = v.cfg
	if cfg.players.size() != 3 or v.sim.n != 3 or cfg.stocks != 3 or cfg.time != 480 or cfg.friendly_fire or not cfg.ultimates:
		return false
	var george: Dictionary = cfg.players[2]
	if george.kind != "cpu" or george.team != 2 or george.char != "mastergeorge" or george.has("custom") or not george.gear.is_empty():
		return false
	if george.difficulty != s.options.difficulty or george.rarity != "grandmaster" or v.sim.loadouts[2].id != "mastergeorge":
		return false
	if s._cpus != PackedInt32Array([2]) or s.is_host != s._brains.has(2):
		return false
	for i in 3:
		if _value(v.sim, i, C.F.TEAM) != (2 if i == 2 else 1):
			return false
	return claim == _trial_record(v, s) and claim.ticks > 0


static func settle(v: Node, s: Session, report: Dictionary) -> Dictionary:
	if not s.verified or not terminal(v, s, report):
		return {"won": false, "note": "No shared result."}
	match s.options.mode:
		"trials":
			var record := _trial_record(v, s)
			var award := Boss.finish("coop", record, v, s)
			var note := "Trial recorded." if award.saved else "Trial could not be saved."
			if award.coins > 0:
				note = "Twin Crimson unlocked   +%d coins" % award.coins
			if not record.won and report.reason == "time":
				note += " Take all three stocks before time runs out."
			return {"won": record.won, "note": note}
		"endless":
			return load(ENDLESS).settle(s, v.sim)
	return _story(v, s, report)


static func _story(v: Node, s: Session, report: Dictionary) -> Dictionary:
	var ref := s.story
	var m := s.mission
	var win: bool = ref.outcome == 1 or (ref.steps.is_empty() and ref.outcome == 0 and v.sim.is_winner(0))
	var state: Dictionary = v.cfg.coop_state
	var totals: Dictionary = state.get("totals", {}).duplicate()
	for key: String in ["hits", "dealt", "taken", "falls", "ticks", "combo"]:
		totals[key] = int(totals.get(key, 0))
	for i in 2:
		totals.hits += ref.value(i, C.F.HITS)
		totals.dealt += ref.value(i, C.F.DMG_DEALT)
		totals.taken += ref.value(i, C.F.DMG_TAKEN)
		totals.falls += ref.value(i, C.F.FALLS)
		totals.combo = maxi(totals.combo, ref.value(i, C.F.MAX_COMBO))
	totals.ticks += ref.fight_ticks
	for key: String in ref.counts:
		if key not in ["combo", "hits", "falls", "ticks", "taken", "dealt"]:
			totals[key] = int(totals.get(key, 0)) + int(ref.counts[key])
	var index := int(state.get("round", 0)) + 1
	var secret: bool = state.get("secret", false) or ref.secret
	var wins := int(state.get("wins", 0)) + int(win)
	var series: bool = m.kind == "championship"
	var more := (wins < 2 and index - wins < 2) if series else (win and index < Setup.rounds(m))
	if more:
		s.following = {"round": index, "totals": totals, "wins": wins, "secret": secret}
		if index < Setup.opening_rounds(m) and ref.kind in ["gauntlet", "rotation"]:
			var heal := 300 if ref.kind == "gauntlet" else 0
			s.following["carry"] = []
			for i in 2:
				s.following.carry.append([maxi(1, ref.value(i, C.F.STOCKS)), maxi(0, ref.value(i, C.F.DAMAGE) - heal)])
		var next := Setup.part(m, index)
		var caption := "Match %d – %d" % [wins, index - wins] if series else "Part %d of %d" % [index + 1, Setup.rounds(m)]
		return {"won": win, "more": true, "title": caption, "note": next.get("objective", m.title)}
	if series:
		win = wins >= 2
	if not win:
		return {"won": false, "note": str(s.part.get("objective", m.title))}
	var stars := 1 + int(totals.falls == 0) + int(_bonus(m, totals))
	var note := "Helped your partner. Unlock this mission in your campaign to earn its rewards."
	var save := (Engine.get_main_loop() as SceneTree).root.get_node("Save")
	if Progress.unlocked(m.id):
		var before := int(save.profile.get("coins", 0))
		if Progress.complete(m, stars, secret, s.options.difficulty):
			var earned := int(save.profile.get("coins", 0)) - before
			note = "Campaign saved." + ("   +%d coins" % earned if earned > 0 else "")
			load("res://Scripts/mastery/mastery.gd").award_story(m.id, stars, report.players[s.local_slot], report.match_id)
		else:
			note = "Campaign could not be saved."
	var lines: Array = m.secret_after if secret and not m.secret_after.is_empty() else m.after
	return {"won": true, "title": "%d / 3 stars" % stars, "note": note, "lines": lines}


static func _bonus(m: Dictionary, t: Dictionary) -> bool:
	var n := int(m.get("bonus_goal", 1))
	match m.get("bonus_rule", "falls"):
		"taken": return t.taken < n * 10 and t.falls == 0
		"dealt": return t.dealt >= n * 10
		"combo": return t.combo >= n
		"hits": return t.hits >= n
		"time": return t.ticks <= n * C.TICK_RATE
		"ultimate": return t.ultimate >= n
		"no_ultimate": return t.ultimate == 0
		"weapon": return t.pickups >= n
		"no_weapon": return t.pickups == 0
		"block", "dodge", "counter", "launch", "air", "throw": return int(t[m.bonus_rule]) >= n
	return t.falls == 0
