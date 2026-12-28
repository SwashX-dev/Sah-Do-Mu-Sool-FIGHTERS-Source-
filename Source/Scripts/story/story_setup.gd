extends RefCounted
## Turns a mission from the chapter files into the cast, the objective steps and the match config.
## Static and free of nodes, so the campaign screen, the boss challenge and the tests share one builder.

const C := preload("res://Scripts/sim/sim_const.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")

const LEVELS: Array[String] = ["easy", "normal", "hard", "expert", "nightmare"]
const LEVEL_NAMES := {"easy": "Casual", "normal": "Normal", "hard": "Advanced", "expert": "Instructor", "nightmare": "Grandmaster"}
## Decided by the match itself.
const MATCH_KINDS: Array[String] = ["duel", "sudden", "team", "ffa", "weapon", "unarmed", "gauntlet", "tournament", "no_ultimate"]
const SERIES := ["gauntlet", "rotation", "tournament", "exchange"]
const LOANS := ["bamboo_staff", "dual_swords"]
const SECRET_SECONDS := 150
## Decided by one step: kind -> what the hero must do.
const STEP_KINDS := {
	"hits": "hit", "damage": "damage", "combo": "combo", "survive": "survive", "protect": "survive", "recovery": "recover",
	"traverse": "marker", "counter": "counter", "aerial": "air", "precision": "heavy", "armed": "armed", "launch": "launch",
	"bell": "bell", "guard": "survive", "team_survival": "survive", "assist": "hit", "exchange": "armed", "rotation": "hit",
	"landing": "landing", "limited_jump": "hit", "riposte": "counter", "mirror": "special",
	"secret_trial": "knockout",
}
## Decided by the mission's own list of steps.
const LISTED_KINDS: Array[String] = ["technique", "evaluation", "demo"]
const STEP_TEXT := {
	"hit": "Land hits", "damage": "Deal damage", "combo": "Combo hits", "survive": "Hold on", "recover": "Return to the stage",
	"marker": "Reach the marker", "counter": "Counter after a block or dodge", "air": "Land jumping attacks", "heavy": "Land heavy attacks",
	"light": "Land light attacks", "special": "Land special attacks", "armed": "Hit with your weapon", "launch": "Launch your opponent",
	"throw": "Throw your opponent", "block": "Block attacks", "dodge": "Dodge attacks", "ultimate": "Use your ultimate",
	"bell": "Hold the bell", "landing": "Land in the ring", "knockout": "Your KOs",
}
const ALLY_KINDS: Array[String] = ["team", "protect", "guard", "team_survival", "assist"]
const ARMED_KINDS: Array[String] = ["duel", "team", "ffa", "weapon", "gauntlet", "armed"]
## Rules for the optional third star, see StoryMatch._bonus_met.
const BONUSES: Array[String] = ["taken", "dealt", "combo", "hits", "time", "ultimate", "no_ultimate", "weapon", "no_weapon",
	"block", "dodge", "counter", "launch", "air", "throw", "falls"]
## Rules that belong to one part of a mission. A later part never inherits them.
const PART_FIELDS: Array[String] = ["kind", "goal", "steps", "opponents", "ally", "skill", "stocks", "seconds", "weapons", "ultimates",
	"passive", "start_damage", "limit", "to_the_bell", "phases", "secret_falls", "jumps", "first_ultimate"]
const OBJECTIVE_SECONDS := 180
const MATCH_SECONDS := 300


static func known(kind: String) -> bool:
	return MATCH_KINDS.has(kind) or STEP_KINDS.has(kind) or LISTED_KINDS.has(kind)


static func steps(mission: Dictionary) -> Array:
	var kind := str(mission.get("kind", "duel"))
	var list: Array = []
	if STEP_KINDS.has(kind):
		list = [{"do": STEP_KINDS[kind], "count": 1 if kind == "exchange" else int(mission.get("goal", 1))}]
	elif LISTED_KINDS.has(kind):
		list = mission.get("steps", [])
	var out: Array = []
	for s: Dictionary in list:
		out.append({"do": str(s["do"]), "count": maxi(1, int(s.get("count", 1))), "text": str(s.get("text", STEP_TEXT[s["do"]])), "say": s.get("say", [])})
	return out


## A series advances one opponent or loaned weapon at a time.
static func opening_rounds(mission: Dictionary) -> int:
	if mission.get("kind") == "exchange":
		return LOANS.size()
	return (mission.get("opponents", []) as Array).size() if mission.get("kind") in SERIES else 1


static func rounds(mission: Dictionary) -> int:
	return opening_rounds(mission) + (mission.get("stages", []) as Array).size()


## The rules of one round. "stages" continue a mission with new objectives and opponents, each starting fresh.
static func part(mission: Dictionary, round_index: int) -> Dictionary:
	var index := round_index - opening_rounds(mission)
	var stages: Array = mission.get("stages", [])
	if index < 0 or index >= stages.size():
		return mission
	var out := mission.duplicate(true)
	for field in PART_FIELDS + ["stages", "say"]:
		out.erase(field)
	out.merge(stages[index], true)
	return out


## A repeatable exhibition after the fifth test has been passed. Borrow all the
## final round's rules and phase cues, with a longer clock and no survival pass.
static func secret_trial(mission: Dictionary) -> Dictionary:
	if mission.get("id") != "c6m15" or rounds(mission) < 2:
		return {}
	var trial := part(mission, rounds(mission) - 1)
	if int(trial.get("secret_falls", 0)) != 3 or trial.get("opponents") != ["mastergeorge"]:
		return {}
	trial["kind"] = "secret_trial"
	trial["title"] = "Secret Trial"
	trial["goal"] = 3
	trial["seconds"] = SECRET_SECONDS
	trial["objective"] = "Score 3 knockouts yourself before the bell. Surviving alone will not win this trial."
	trial["say"] = ["Master George", "A longer round this time. Three knockouts. Ready?"]
	return trial


## Opponents of one round.
static func foes(mission: Dictionary, round_index: int) -> Array:
	var list: Array = mission.get("opponents", [])
	return [list[round_index % list.size()]] if mission.get("kind") in SERIES else list


static func level(chosen: String, shift: int) -> String:
	return LEVELS[clampi(maxi(0, LEVELS.find(chosen)) + shift, 0, LEVELS.size() - 1)]


## A roster fighter. Master George only exists in his own rarity.
static func fighter(content: Node, id: String) -> Dictionary:
	var data: Dictionary = content.call("character", id)
	return {"char": id, "rarity": "grandmaster" if id == "mastergeorge" else "standard", "name": str(data.get("name", id.capitalize())), "gear": {}}


## The student. `custom` stays the untouched validated build, the match compiles it.
static func student(custom: Dictionary) -> Dictionary:
	return {"char": custom["base"], "rarity": "standard", "name": custom["name"], "gear": (custom["gear"] as Dictionary).duplicate(true), "custom": custom}


## Only the round's deep copy is dressed. Never write a loan to the student's slot or inventory.
static func _lesson(row: Dictionary, mission: Dictionary, round_index: int) -> void:
	match str(mission["kind"]):
		"exchange":
			row["gear"]["weapon"] = LOANS[round_index]
			if row.has("custom"):
				row["custom"]["gear"]["weapon"] = LOANS[round_index]
		"mirror":
			if not row.has("custom"):
				row["custom"] = {"base": row["char"], "ultimate": row["char"], "name": row["name"],
					"gear": row["gear"], "stats": Custom.preset("Balanced Fighter")}
			row["custom"]["moveset"] = mission["opponents"][0]


## heroes: one or two human (or cpu partner) player rows, already dressed.
static func config(content: Node, whole: Dictionary, heroes: Array, chosen: String, round_index: int, seed_value: int) -> Dictionary:
	var mission := part(whole, round_index)
	var kind := str(mission.get("kind", "duel"))
	var sided := kind != "ffa"
	var shift := int(mission.get("skill", 0))
	var players: Array = []
	for i in heroes.size():
		var row: Dictionary = (heroes[i] as Dictionary).duplicate(true)
		if i == 0:
			_lesson(row, mission, round_index)
		row["team"] = 1 if sided else 0
		if not row.has("kind"):
			row["kind"] = "human"
		row["local_slot"] = i if row["kind"] == "human" else -1
		players.append(row)
	if ALLY_KINDS.has(kind) and heroes.size() == 1:
		var ally := fighter(content, str(mission["ally"]))
		# A partner on Casual would only get in the way.
		ally.merge({"kind": "cpu", "team": 1, "difficulty": "normal" if chosen == "easy" else chosen})
		players.append(ally)
	for id: String in foes(mission, round_index):
		var foe := fighter(content, id)
		foe.merge({"kind": "dummy" if mission.get("passive") == true else "cpu", "team": 2 if sided else 0, "difficulty": level(chosen, shift)})
		players.append(foe)
	var list := steps(mission)
	var objective := not list.is_empty()
	var armed := ARMED_KINDS.has(kind) or list.any(func(s: Dictionary) -> bool: return s["do"] == "armed")
	var stocks := 1 if kind == "tournament" else int(mission.get("stocks", 3 if objective or kind == "gauntlet" else (1 if kind == "sudden" else 2)))
	var seconds := int(mission.get("seconds", OBJECTIVE_SECONDS if objective else MATCH_SECONDS))
	if kind in ["survive", "protect", "guard", "team_survival"]:
		seconds = int(mission.get("goal", 60))
	var arena := str(mission.get("arena", "dojo"))
	if (content.call("arena", arena) as Dictionary).is_empty():
		arena = "dojo"
	var cfg := {"mode": "solo", "story": true, "campaign": true, "no_george": 0, "custom_fighters": true,
		"chapter": int(mission.get("chapter", 1)), "boss": mission.get("boss") == true, "arena": arena, "seed": seed_value,
		"stocks": stocks, "time": seconds, "balanced": false, "bonuses": true,
		"weapons": bool(mission.get("weapons", armed)), "weapon_interval": 8 if kind == "weapon" or armed and objective else 20,
		"ultimates": kind != "no_ultimate" and bool(mission.get("ultimates", true)), "friendly_fire": false, "difficulty": level(chosen, shift),
		"local_slot": 0, "players": players}
	if mission.has("music"):
		cfg["story_music"] = str(mission["music"])
	return cfg


## Hands the rules of one part to a session, see part(). Call before the match view starts it.
static func referee(session: RefCounted, mission: Dictionary, cfg: Dictionary) -> void:
	var kind := str(mission.get("kind", "duel"))
	session.kind = kind
	session.steps = steps(mission)
	session.refill = not session.steps.is_empty()
	session.full_stocks = maxi(3, int(cfg["stocks"]))
	session.start_damage = int(mission.get("start_damage", 120 if kind in ["sudden", "tournament"] else 0))
	session.jump_limit = int(mission.get("jumps", 4)) if kind == "limited_jump" else -1
	session.first_ultimate = mission.get("first_ultimate") == true
	session.limit = int(mission.get("limit", 0))
	session.to_the_bell = mission.get("to_the_bell") == true
	session.protect = kind in ["protect", "guard", "team_survival"]
	session.exam = mission.get("id") == "c6m15"
	session.secret_falls = int(mission.get("secret_falls", 0))
	session.phases = mission.get("phases", [])
	session.enemy_stocks = 1 if kind == "gauntlet" else 0
	session.heroes = 0
	for i in (cfg["players"] as Array).size():
		var row: Dictionary = cfg["players"][i]
		if row["kind"] == "human":
			session.heroes += 1
		elif int(row["team"]) == 1:
			session.allies.append(i)
		else:
			session.enemies.append(i)
