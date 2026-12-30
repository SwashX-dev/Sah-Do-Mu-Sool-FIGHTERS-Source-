extends RefCounted
## Turns a mission from the chapter files into the cast, the objective steps and the match config.
## Static and free of nodes, so the campaign screen, the boss challenge and the tests share one builder.

const C := preload("res://Scripts/sim/sim_const.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")

const Look := preload("res://Scripts/story/custom_look.gd")
## Authored story opponents. Only their rigs are shared with the roster.
const REEDBANK := {
	"mira": {"height": 166, "style": "natalie", "ultimate": "mason", "stats": "Agile Counterfighter",
		"look": {"body": "feminine", "build": "lean", "hand": "left", "stance": "low", "face": "tapered",
			"brows": "angled", "eyes": "focused", "mouth": "smirk", "hair": "short_straight", "wraps": "short"}},
	"tae": {"height": 190, "style": "jonathan", "ultimate": "owen", "stats": "Heavy Hitter", "weapon": "bamboo_staff",
		"look": {"body": "masculine", "build": "athletic", "stance": "high", "jaw": "angular",
			"face": "long", "brows": "bold", "hair": "short_messy", "hair_color": "walnut", "skin_tone": "peach"}},
	"sol": {"height": 160, "style": "kaden", "ultimate": "jovanni", "stats": "Speed Specialist", "weapon": "dual_swords",
		"look": {"body": "feminine", "build": "slim", "stance": "relaxed", "eyes": "bright",
			"hair": "braided", "mouth": "smile", "skin_tone": "honey", "wraps": "long", "brows": "arched"}},
}
const RESTRICTIONS := ["grounded", "close", "patient", "heavy", "control", "reality", "precise"]
const LEVELS: Array[String] = ["easy", "normal", "hard", "expert", "nightmare"]
const LEVEL_NAMES := {"easy": "Casual", "normal": "Normal", "hard": "Advanced", "expert": "Instructor", "nightmare": "Grandmaster"}
## Decided by the match itself.
const MATCH_KINDS: Array[String] = ["duel", "sudden", "team", "ffa", "weapon", "unarmed", "gauntlet", "tournament", "no_ultimate", "championship", "squad", "legacy_duel"]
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
const DRILL_ACTIONS := {"duck": "down", "punch": "light", "kick": "heavy", "block": "block"}
const STEP_TEXT := {
	"hit": "Land hits", "damage": "Deal damage", "combo": "Combo hits", "survive": "Hold on", "recover": "Return to the stage",
	"marker": "Reach the marker", "counter": "Counter after a block or dodge", "air": "Land jumping attacks", "heavy": "Land heavy attacks",
	"light": "Land light attacks", "special": "Land special attacks", "armed": "Hit with your weapon", "launch": "Launch your opponent",
	"throw": "Throw your opponent", "block": "Block attacks", "dodge": "Dodge attacks", "ultimate": "Use your ultimate",
	"bell": "Hold the bell", "landing": "Land in the ring", "knockout": "Your KOs",
	"duck": "Duck", "punch": "Practice your punch", "kick": "Practice your kick",
}
const ALLY_KINDS: Array[String] = ["team", "protect", "guard", "team_survival", "assist", "squad"]
const ARMED_KINDS: Array[String] = ["duel", "team", "ffa", "weapon", "gauntlet", "armed", "squad", "championship", "legacy_duel"]
## Rules for the optional third star, see bonus_met.
const BONUSES: Array[String] = ["taken", "dealt", "combo", "hits", "time", "ultimate", "no_ultimate", "weapon", "no_weapon",
	"block", "dodge", "counter", "launch", "air", "throw", "duck", "punch", "kick", "falls"]
## Rules that belong to one part of a mission. A later part never inherits them.
const PART_FIELDS: Array[String] = ["kind", "goal", "steps", "opponents", "ally", "skill", "stocks", "seconds", "weapons", "ultimates",
	"passive", "start_damage", "limit", "to_the_bell", "phases", "secret_falls", "jumps", "first_ultimate", "ally2", "restriction"]
const OBJECTIVE_SECONDS := 180
const MATCH_SECONDS := 300


## Each peer uses device zero locally, even when the guest plays the second student.
static func drill_hint(what: String, controls: Node, session: RefCounted, seat := 0) -> String:
	var actions := [DRILL_ACTIONS[what]]
	if what == "kick" and session.kick_button(seat) != C.IN_HEAVY:
		actions = ["down", "light"]
	var labels := PackedStringArray()
	for action: String in actions:
		var glyph := str(controls.glyph_for_slot(0, action))
		var button := action.capitalize()
		if not glyph.is_empty() and glyph.to_lower() != action:
			button += " (%s)" % glyph
		labels.append(button)
	return ("Hold " if what == "block" else "Tap ") + " + ".join(labels)


## Shared by the solo screen and co-op, so the third star means the same thing in both.
static func bonus_met(mission: Dictionary, t: Dictionary) -> bool:
	var n := int(mission.get("bonus_goal", 1))
	var rule := str(mission.get("bonus_rule", "falls"))
	match rule:
		"taken": return int(t["taken"]) < n * 10 and int(t["falls"]) == 0
		"dealt": return int(t["dealt"]) >= n * 10
		"combo": return int(t["combo"]) >= n
		"hits": return int(t["hits"]) >= n
		"time": return int(t["ticks"]) <= n * C.TICK_RATE
		"ultimate": return int(t["ultimate"]) >= n
		"no_ultimate": return int(t["ultimate"]) == 0
		"weapon": return int(t["pickups"]) >= n
		"no_weapon": return int(t["pickups"]) == 0
		"block", "dodge", "counter", "launch", "air", "throw", "duck", "punch", "kick": return int(t[rule]) >= n
	return int(t["falls"]) == 0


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
	if mission.get("kind") == "championship":
		return 3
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
	if mission.get("id") == "c12m15" and rounds(mission) >= 2:
		var duel := part(mission, rounds(mission) - 1)
		if duel.get("opponents") != ["mastergeorge"]:
			return {}
		# A true stock battle. Keep the finale venue but remove exam rules.
		for field in PART_FIELDS:
			duel.erase(field)
		duel.merge({"title": "One Last Round", "kind": "legacy_duel", "opponents": ["mastergeorge"],
			"stocks": 3, "seconds": 0, "weapons": true, "ultimates": true,
			"objective": "Win a full round with Master George. Three stocks each, no time limit.",
			"say": ["Master George", "Your test is finished, and nothing here can change it. This round is only for the two of us."]}, true)
		return duel
	if mission.get("id") != "c6m15" or rounds(mission) < 2:
		return {}
	var trial := part(mission, rounds(mission) - 1)
	if int(trial.get("secret_falls", 0)) != 3 or trial.get("opponents") != ["mastergeorge"]:
		return {}
	trial["kind"] = "secret_trial"
	trial["title"] = "Extra Round"
	trial["goal"] = 3
	trial["seconds"] = SECRET_SECONDS
	trial["objective"] = "Score 3 knockouts yourself before the bell. Lasting the round is not enough this time."
	trial["say"] = ["Master George", "This one is extra. A longer clock, three knockouts. Bow in when you are ready."]
	return trial


## Opponents of one round.
static func foes(mission: Dictionary, round_index: int) -> Array:
	var list: Array = mission.get("opponents", [])
	return [list[round_index % list.size()]] if mission.get("kind") in SERIES else list


static func level(chosen: String, shift: int) -> String:
	return LEVELS[clampi(maxi(0, LEVELS.find(chosen)) + shift, 0, LEVELS.size() - 1)]


## A roster fighter. Master George only exists in his own rarity.
static func fighter(content: Node, id: String) -> Dictionary:
	if REEDBANK.has(id):
		var entry: Dictionary = REEDBANK[id]
		var look := Look.original()
		look.merge({"belt": "black", "pants": "navy", "trim": "ivory"}, true)
		look.merge(entry.look, true)
		var rival := student({"base": Look.RIG, "name": id.capitalize(), "height_cm": entry.height,
			"look": look, "gear": {"weapon": entry.weapon} if entry.has("weapon") else {},
			"stats": Custom.preset(entry.stats), "moveset": entry.style, "ultimate": entry.ultimate})
		rival["reedbank"] = id
		return rival
	var data: Dictionary = content.call("character", id)
	return {"char": id, "rarity": "grandmaster" if id == "mastergeorge" else "standard", "name": str(data.get("name", id.capitalize())), "gear": {}}


## The student. `custom` stays the untouched validated build, the match compiles it.
static func student(custom: Dictionary) -> Dictionary:
	return {"char": custom["base"], "rarity": "standard", "name": custom["name"], "gear": (custom["gear"] as Dictionary).duplicate(true), "custom": custom}


## Only the round's deep copy is dressed. Never write a loan to the student's slot or inventory.
static func _lesson(row: Dictionary, mission: Dictionary, round_index: int) -> void:
	if mission.get("restriction") == "heavy":
		row["gear"]["weapon"] = "bamboo_staff"
		if row.has("custom"):
			row["custom"]["gear"]["weapon"] = "bamboo_staff"
	match str(mission["kind"]):
		"exchange":
			row["gear"]["weapon"] = LOANS[round_index]
			if row.has("custom"):
				row["custom"]["gear"]["weapon"] = LOANS[round_index]
		"mirror":
			if not row.has("custom"):
				row["custom"] = {"base": row["char"], "ultimate": row["char"], "name": row["name"],
					"gear": row["gear"], "stats": Custom.preset("Balanced Fighter")}
			var donor := str(mission["opponents"][0])
			row["custom"]["moveset"] = REEDBANK[donor].style if REEDBANK.has(donor) else donor


## heroes: one or two human (or cpu partner) player rows, already dressed.
static func config(content: Node, whole: Dictionary, heroes: Array, chosen: String, round_index: int, seed_value: int) -> Dictionary:
	var mission := part(whole, round_index)
	var kind := str(mission.get("kind", "duel"))
	var sided := kind != "ffa" or heroes.size() > 1
	var shift := int(mission.get("skill", 0))
	var players: Array = []
	for i in heroes.size():
		var row: Dictionary = (heroes[i] as Dictionary).duplicate(true)
		if not row.has("gear"):
			row["gear"] = {}
		if row.has("custom") and (not row.custom is Dictionary or row.custom.is_empty()):
			row.erase("custom")
		if row.get("kind", "human") in ["human", "remote"]:
			_lesson(row, mission, round_index)
		row["team"] = 1 if sided else 0
		if not row.has("kind"):
			row["kind"] = "human"
		row["local_slot"] = i if row["kind"] == "human" else -1
		players.append(row)
	var seats := 3 if kind == "squad" else (2 if ALLY_KINDS.has(kind) else 1)
	for seat in range(heroes.size(), seats):
		var ally := fighter(content, str(mission["ally" if seat == 1 else "ally2"]))
		# A partner on Casual would only get in the way.
		ally.merge({"kind": "cpu", "team": 1, "difficulty": "normal" if chosen == "easy" else chosen})
		players.append(ally)
	for id: String in foes(mission, round_index):
		if players.size() == C.MAX_FIGHTERS:
			break
		var foe := fighter(content, id)
		foe.merge({"kind": "dummy" if mission.get("passive") == true else "cpu", "team": 2 if sided else 0, "difficulty": level(chosen, shift)})
		players.append(foe)
	var restriction := str(mission.get("restriction", ""))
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
		"weapons": restriction == "heavy" or (restriction != "close" and bool(mission.get("weapons", armed))), "weapon_interval": 8 if kind == "weapon" or armed and objective else 20,
		"ultimates": kind != "no_ultimate" and restriction not in ["close", "reality"] and bool(mission.get("ultimates", true)), "friendly_fire": false, "difficulty": level(chosen, shift),
		"local_slot": 0, "players": players}
	if mission.has("music"):
		cfg["story_music"] = str(mission["music"])
	return cfg


## Hands the rules of one part to a session, see part(). Call before the match view starts it.
static func referee(session: RefCounted, mission: Dictionary, cfg: Dictionary) -> void:
	var kind := str(mission.get("kind", "duel"))
	session.kind = kind
	session.passive = mission.get("passive") == true
	session.restriction = str(mission.get("restriction", ""))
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
		if row.has("reedbank"):
			session.reedbank[i] = row.reedbank
		if row["kind"] in ["human", "remote"]:
			session.heroes += 1
		elif int(row["team"]) == 1:
			session.allies.append(i)
		else:
			session.enemies.append(i)
