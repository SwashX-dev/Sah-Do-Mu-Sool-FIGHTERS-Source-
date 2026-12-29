extends RefCounted
## The lobby names catalog entries only. No stats, victory claims or run snapshots
## come from the wire. Continuations come from the previous session on each peer.
const Setup := preload("res://Scripts/story/story_setup.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const Boss := preload("res://Scripts/story/boss_progress.gd")
const MODES := ["trials", "story", "endless"]
const MASTER := "mastergeorge"
const REVIVE_TICKS := {"easy": 48, "normal": 72, "hard": 96, "expert": 120, "nightmare": 0}


static func clean(raw: Variant) -> Dictionary:
	if not raw is Dictionary or raw.get("mode") not in MODES:
		return {}
	var level: Variant = raw.get("difficulty", "nightmare" if raw.mode == "trials" else "normal")
	if level not in Setup.LEVELS:
		return {}
	var out := {"mode": raw.mode, "difficulty": level}
	if raw.mode == "story":
		var id: Variant = raw.get("id", "c1m01")
		if not id is String or id.length() > 24 or Progress.mission(id).is_empty():
			return {}
		var choices: Variant = raw.get("choices", {})
		var page: Variant = raw.get("page", -1)
		if not choices is Dictionary or not raw.get("revive", true) is bool:
			return {}
		if not (page is int or page is float) or page < -1 or page > 256 or page != int(page):
			return {}
		out.merge({"id": id, "choices": Progress.choices(choices), "page": int(page),
			"revive": raw.get("revive", true) and level != "nightmare"})
	return out


static func mission(options: Dictionary) -> Dictionary:
	return Progress.resolved(Progress.mission(options.id), options.choices)


static func build(base: Dictionary, options: Dictionary, previous: RefCounted = null) -> Dictionary:
	var opt := clean(options)
	if opt.is_empty() or base.players.size() != 2 or opt.get("page", -1) >= 0:
		return {}
	var content := (Engine.get_main_loop() as SceneTree).root.get_node("Content")
	var heroes: Array = base.players.duplicate(true)
	for p: Dictionary in heroes:
		if p.kind not in ["human", "remote"]:
			return {}
		p["team"] = 1
	var next := {}
	if previous != null and previous.get("verified") == true and previous.get("options") == opt:
		next = previous.following.duplicate(true)
	var cfg: Dictionary
	match opt.mode:
		"trials":
			cfg = base.duplicate(true)
			var trial := Boss.mode("coop")
			var boss := Setup.fighter(content, MASTER)
			boss.merge({"kind": "cpu", "team": 2, "difficulty": opt.difficulty})
			cfg.merge({"boss": true, "story": true, "story_music": "crimson_authority", "players": heroes + [boss],
				"stocks": int(trial.stocks), "time": int(trial.seconds), "difficulty": opt.difficulty,
				"no_george": 0, "ultimates": true}, true)
		"story":
			var whole := mission(opt)
			var index := int(next.get("round", 0))
			cfg = Setup.config(content, whole, heroes, opt.difficulty, index, base.seed)
			# In six-seat scrambles the second student takes one CPU seat.
			# Everyone else still fights for themselves.
			if Setup.part(whole, index).kind == "ffa":
				cfg.players = cfg.players.slice(0, 6)
				for i in range(2, cfg.players.size()):
					cfg.players[i].team = 0
			for i in range(2, cfg.players.size()):
				var foe: Dictionary = cfg.players[i]
				if foe.kind == "dummy":
					# MultiSession reserves CPU slots for the host. A passive
					# instructor still has a slot, but never generates inputs.
					foe.kind = "cpu"
					foe["passive"] = true
				elif foe.team != 1:
					foe.difficulty = Setup.level(foe.difficulty, 1)
		"endless":
			cfg = load("res://Scripts/coop/coop_endless.gd").build(next, heroes, base.seed)
			if cfg.is_empty():
				return {}
	# Both actual players sample device zero on their own computer. Never
	# reassign the guest to a second local controller during story setup.
	for i in 2:
		cfg.players[i].kind = heroes[i].kind
		cfg.players[i].local_slot = 0
	cfg.merge({"mode": "online", "friendly_fire": false, "coop": opt, "coop_state": next}, true)
	return cfg
