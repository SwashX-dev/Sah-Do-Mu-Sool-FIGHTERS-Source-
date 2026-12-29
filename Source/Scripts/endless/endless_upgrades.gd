extends RefCounted
## Temporary upgrades of an Endless Dojo run. They exist only inside a run dictionary: nothing here touches a
## fighter's permanent stats, a loadout or another mode. All values are integers.
##
## An upgrade adds its modifiers once per level. Names in RunMods.LIMITS act inside the simulation, names in RUN_LIMITS
## act between waves. Every total is capped after synergies, so no combination leaves its range.
@warning_ignore_start("integer_division")

const RunMods := preload("res://Scripts/sim/run_mods.gd")

const RARITIES := ["common", "uncommon", "rare", "epic", "legendary", "mythical", "transcendent"]
const RARITY_NAMES := {"common": "Common", "uncommon": "Uncommon", "rare": "Rare", "epic": "Epic", "legendary": "Legendary",
	"mythical": "Mythical", "transcendent": "Transcendent"}
const CATEGORIES := {"offensive": "Offensive", "defensive": "Defensive", "movement": "Movement", "weapon": "Weapon", "ultimate": "Ultimate", "special": "Special"}

## Modifiers a run applies between two waves.
const RUN_LIMITS := {
	"stock": [0, 2], ## spare stocks a hero can hold beyond the usual three
	"heal": [0, 700], ## tenths of a percent, on top of the usual recovery
	"retain": [0, 100], ## percent of the ultimate meter kept
	"rearm": [0, 100], ## percent of weapon life at the start of a wave
	"flawless": [0, 4], ## percent damage and defense for each wave without a lost stock
	"blessing": [0, 8], ## percent damage and defense for each boss wave cleared
	"favor": [0, 1]
}
## How often `flawless` and `blessing` can add up.
const FLAWLESS_MAX := 10
const BLESSING_MAX := 6

## id: [name, category, rarity, levels, modifiers per level, text of one level]
const CATALOG := {
	# ---- offensive
	"heavy_hands": ["Heavy Hands", "offensive", "common", 5, {"damage": 6}, "+6% damage."],
	"quick_rhythm": ["Quick Rhythm", "offensive", "common", 4, {"rate": 5}, "+5% attack speed."],
	"crushing_force": ["Crushing Force", "offensive", "uncommon", 4, {"launch": 6}, "+6% knockback."],
	"hawk_descent": ["Hawk's Descent", "offensive", "uncommon", 4, {"aerial": 12}, "+12% aerial damage."],
	"closing_argument": ["Closing Argument", "offensive", "rare", 3, {"finisher": 16}, "From the third hit of a combo on, +16% damage."],
	"blade_discipline": ["Blade Discipline", "offensive", "uncommon", 4, {"weapon": 10}, "+10% weapon damage."],
	"keen_eye": ["Keen Eye", "offensive", "uncommon", 5, {"crit": 6}, "+6% chance of a critical hit. Criticals deal 50% more."],
	"vital_point": ["Vital Point", "offensive", "epic", 3, {"crit_power": 25}, "Critical hits deal a further 25%."],
	"unleashed": ["Unleashed", "offensive", "rare", 3, {"ult_damage": 15}, "+15% ultimate damage."],
	"afterimage": ["Afterimage Strike", "offensive", "epic", 3, {"echo": 30}, "Every third combo hit strikes once more for 30% of its damage."],
	"patient_strike": ["Patient Strike", "offensive", "uncommon", 3, {"charge": 22}, "Fully charged attacks deal +22% damage."],
	"killing_intent": ["Killing Intent", "offensive", "legendary", 2, {"damage": 12, "launch": 8}, "+12% damage and +8% knockback."],
	# ---- defensive
	"iron_skin": ["Iron Skin", "defensive", "common", 5, {"defense": 5}, "Take 5% less damage."],
	"rooted": ["Rooted Stance", "defensive", "common", 4, {"poise": 6}, "Take 6% less knockback."],
	"another_chance": ["Another Chance", "defensive", "epic", 2, {"stock": 1}, "One more stock now, and room to hold one more."],
	"recovery_breathing": ["Recovery Breathing", "defensive", "common", 4, {"heal": 100}, "Recover a further 10% damage after every victory."],
	"chi_shield": ["Chi Shield", "defensive", "rare", 3, {"shield": 60}, "A 6% shield. It returns after six seconds without damage."],
	"riposte": ["Riposte", "defensive", "uncommon", 3, {"counter": 25}, "After a block, your next hit deals +25% damage."],
	"paper_wall": ["Temporary Barrier", "defensive", "uncommon", 3, {"barrier": 150}, "Begin every wave with a barrier that absorbs 15% damage."],
	"emergency_breath": ["Emergency Breath", "defensive", "rare", 2, {"emergency": 1}, "Once per wave, recover 45% when your damage reaches 100%."],
	"composure": ["Composure", "defensive", "uncommon", 3, {"tenacity": 9}, "Hits stun you 9% shorter."],
	"steady_guard": ["Steady Guard", "defensive", "common", 3, {"guard": 12}, "Blocking costs 12% less stamina."],
	"living_fortress": ["Living Fortress", "defensive", "legendary", 2, {"defense": 8, "poise": 8, "barrier": 100}, "Take 8% less damage and knockback, and +10% barrier."],
	# ---- movement
	"cloud_step": ["Cloud Step", "movement", "rare", 2, {"jumps": 1}, "One additional jump in the air."],
	"fleet_foot": ["Fleet Foot", "movement", "common", 4, {"speed": 5}, "+5% movement speed."],
	"explosive_start": ["Explosive Start", "movement", "common", 3, {"accel": 14}, "+14% acceleration."],
	"glide": ["Falling Leaf", "movement", "common", 3, {"air": 14}, "+14% air control."],
	"long_step": ["Long Step", "movement", "common", 3, {"dodge_distance": 10}, "Rolls and air dodges carry you 10% farther."],
	"light_feet": ["Light Feet", "movement", "uncommon", 3, {"dodge_recovery": 2}, "Recover from dodges two frames sooner."],
	"spring_legs": ["Spring Legs", "movement", "common", 3, {"jump_height": 7}, "+7% jump height."],
	"ledge_master": ["Ledge Master", "movement", "uncommon", 3, {"ledge": 18}, "Reach ledges from 18% farther, with longer protection on them."],
	"wind_walker": ["Wind Walker", "movement", "epic", 2, {"speed": 6, "air": 12, "jump_height": 6, "dodge_recovery": 1}, "Speed, air control, jump height and dodge recovery together."],
	# ---- weapon
	"tempered": ["Tempered Weapon", "weapon", "common", 4, {"durability": 22}, "Weapons last 22% longer."],
	"practised_grip": ["Practised Grip", "weapon", "uncommon", 4, {"handling": 5}, "+5% attack speed with a weapon."],
	"long_reach": ["Long Reach", "weapon", "uncommon", 3, {"weapon_reach": 7}, "+7% weapon reach."],
	"ready_hand": ["Ready Hand", "weapon", "common", 2, {"pickup": 45}, "Pick up weapons from 45% farther away."],
	"reinforced": ["Reinforced Weapon", "weapon", "rare", 2, {"reinforce": 50}, "Every weapon hit restores some of the weapon's life."],
	"ember_edge": ["Ember Edge", "weapon", "rare", 3, {"burn": 8}, "Weapon hits burn for about 5% over three seconds."],
	"frost_edge": ["Frost Edge", "weapon", "rare", 3, {"frost": 45}, "Weapon hits chill: the target attacks 25% slower for a moment."],
	"storm_edge": ["Storm Edge", "weapon", "epic", 3, {"storm": 30}, "Weapon hits leap to another opponent for 3%, or for half of it to the same one."],
	"standing_armory": ["Standing Armory", "weapon", "rare", 2, {"rearm": 50}, "Begin every wave armed, with at least 50% weapon life."],
	# ---- ultimate
	"inner_focus": ["Inner Focus", "ultimate", "uncommon", 4, {"ult_rate": 11}, "The ultimate meter fills 11% faster."],
	"long_breath": ["Long Breath", "ultimate", "rare", 3, {"ult_time": 16}, "Lasting ultimates hold 16% longer. All others return 8% of the meter."],
	"wide_circle": ["Wide Circle", "ultimate", "rare", 3, {"ult_area": 10}, "+10% ultimate reach."],
	"second_seal": ["Second Seal", "ultimate", "legendary", 1, {"reserve": 1}, "One additional full ultimate charge in every wave."],
	"clean_landing": ["Clean Landing", "ultimate", "uncommon", 2, {"ult_recovery": 25}, "Recover from your ultimate 25% sooner."],
	"held_breath": ["Held Breath", "ultimate", "uncommon", 3, {"retain": 25}, "Keep a further 25% of the ultimate meter between waves."],
	# ---- special
	"second_wind": ["Second Wind", "special", "epic", 2, {"second_wind": 420}, "After losing a stock, +20% damage and +15% speed for seven seconds."],
	"divine_intervention": ["Divine Intervention", "special", "transcendent", 2, {"divine": 1}, "Once per wave, a lethal fall returns you above the stage instead."],
	"perfect_counter": ["Perfect Counter", "special", "mythical", 1, {"perfect": 1}, "A perfect block or counter staggers the attacker. Your next hit is critical."],
	"reality_shift": ["Reality Shift", "special", "mythical", 1, {"shift": 1}, "Dodging through an attack slows the attacker and fills your meter. Seven second cooldown."],
	"unbreakable": ["Unbreakable", "special", "mythical", 1, {"unbreakable": 1}, "Stand through one hit that would stagger you. Six second cooldown."],
	"last_stand": ["Last Stand", "special", "epic", 2, {"last_stand": 20}, "On your last stock, +20% damage and 5% less damage taken."],
	"momentum": ["Momentum", "special", "legendary", 2, {"momentum": 2}, "Each hit adds 2% damage for four seconds, up to ten times. Being hit halves it."],
	"bloodless_victory": ["Bloodless Victory", "special", "rare", 2, {"flawless": 1}, "Each wave without a lost stock adds 1% damage and defense, up to ten times."],
	"instructors_blessing": ["Instructor's Blessing", "special", "legendary", 2, {"blessing": 3}, "Each boss wave cleared adds 3% damage and defense, up to six times."],
	"grandmasters_favor": ["Grandmaster's Favor", "special", "mythical", 1, {"favor": 1}, "Better upgrades appear more often. One more reroll after every boss."]
}

## Always possible, so a choice can never run dry. They act once and are not upgrades.
const FALLBACKS := {
	"quiet_rest": ["Quiet Rest", "defensive", "common", "Recover 60% damage now."],
	"gathered_spirit": ["Gathered Spirit", "ultimate", "common", "Begin the next wave with a full ultimate meter."],
	"clear_mind": ["Clear Mind", "special", "common", "Two more rerolls."]
}

## id: [name, required upgrades with their level, bonus, text]
const SYNERGIES := {
	"wildfire": ["Wildfire", {"ember_edge": 1, "storm_edge": 1}, {"burn": 4, "storm": 15}, "Burns are hotter and the storm leaps harder."],
	"frozen_moment": ["Frozen Moment", {"frost_edge": 1, "reality_shift": 1}, {"frost": 45, "counter": 20}, "Longer chill, stronger counters."],
	"thunder_rhythm": ["Thunder Rhythm", {"storm_edge": 1, "momentum": 1}, {"storm": 20, "rate": 4}, "The storm follows your rhythm."],
	"thermal_shock": ["Thermal Shock", {"ember_edge": 1, "frost_edge": 1}, {"weapon": 12}, "Fire on frost: +12% weapon damage."],
	"assassin": ["Assassin's Focus", {"keen_eye": 2, "vital_point": 1}, {"crit": 6}, "+6% critical chance."],
	"sky_dancer": ["Sky Dancer", {"hawk_descent": 1, "cloud_step": 1}, {"aerial": 12, "air": 10}, "Aerial attacks and air control improve again."],
	"immovable": ["Immovable", {"iron_skin": 2, "rooted": 2}, {"poise": 6, "defense": 4}, "A further 6% knockback and 4% damage resisted."],
	"master_at_arms": ["Master at Arms", {"blade_discipline": 2, "practised_grip": 1}, {"weapon": 10, "reinforce": 20}, "+10% weapon damage, and hits care for the blade."],
	"endless_blade": ["Endless Blade", {"standing_armory": 1, "tempered": 1}, {"durability": 30}, "Weapons last 30% longer."],
	"counter_flow": ["Counter Flow", {"riposte": 1, "perfect_counter": 1}, {"counter": 30}, "Counters deal a further 30%."],
	"avatar": ["Avatar", {"inner_focus": 2, "unleashed": 1}, {"ult_rate": 10, "ult_damage": 10}, "Ultimates come sooner and hit harder."],
	"phoenix": ["Phoenix", {"second_wind": 1, "last_stand": 1}, {"second_wind": 180, "last_stand": 10}, "Defeat makes you more dangerous."],
	"guardian": ["Guardian Spirit", {"emergency_breath": 1, "paper_wall": 1}, {"barrier": 150}, "+15% barrier."],
	"flurry": ["Flurry", {"quick_rhythm": 2, "afterimage": 1}, {"echo": 20, "rate": 4}, "Afterimages strike harder and faster."],
	"windborne": ["Windborne", {"fleet_foot": 1, "glide": 1, "long_step": 1}, {"speed": 4, "dodge_recovery": 1}, "Every step flows into the next."],
	"heavy_rain": ["Heavy Rain", {"patient_strike": 1, "crushing_force": 1}, {"launch": 6, "charge": 12}, "Charged attacks launch even harder."],
	"discipline": ["Discipline", {"bloodless_victory": 1, "instructors_blessing": 1}, {"heal": 100, "tenacity": 5}, "Calm after victory, composure in the fight."],
	"iron_garden": ["Iron Garden", {"chi_shield": 1, "steady_guard": 1}, {"shield": 50, "guard": 10}, "A stronger shield behind a steadier guard."]
}


static func catalog() -> Dictionary:
	var out := {}
	for id: String in CATALOG:
		out[id] = find(id)
	return out


## {id, name, category, rarity, levels, mods, text}, {} for an unknown id.
static func find(id: String) -> Dictionary:
	if CATALOG.has(id):
		var q: Array = CATALOG[id]
		return {"id": id, "name": q[0], "category": q[1], "rarity": q[2], "levels": q[3], "mods": (q[4] as Dictionary).duplicate(), "text": q[5]}
	if FALLBACKS.has(id):
		var q: Array = FALLBACKS[id]
		return {"id": id, "name": q[0], "category": q[1], "rarity": q[2], "levels": 0, "mods": {}, "text": q[3]}
	return {}


## Only known upgrades with possible levels, in catalogue order.
static func clean(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for id: String in CATALOG:
			var v: Variant = raw.get(id)
			if (v is int or (v is float and is_finite(v))) and int(v) > 0:
				out[id] = mini(int(v), CATALOG[id][3])
	return out


## Active synergies as ids.
static func synergies(owned: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for id: String in SYNERGIES:
		var need: Dictionary = SYNERGIES[id][1]
		if need.keys().all(func(k: String) -> bool: return int(owned.get(k, 0)) >= int(need[k])):
			out.append(id)
	return out


## Synergies that taking `id` would complete.
static func completes(owned: Dictionary, id: String) -> Array[String]:
	var before := synergies(owned)
	var after := owned.duplicate()
	after[id] = int(after.get(id, 0)) + 1
	return Array(synergies(after).filter(func(k: String) -> bool: return not before.has(k)), TYPE_STRING, &"", null)


## Every modifier with its capped total: simulation and between-wave names together.
static func mods(owned: Dictionary, flawless: int = 0, bosses: int = 0) -> Dictionary:
	var sum := {}
	for id: String in owned:
		if CATALOG.has(id):
			var level := clampi(int(owned[id]), 0, CATALOG[id][3])
			for key: String in CATALOG[id][4]:
				sum[key] = int(sum.get(key, 0)) + int(CATALOG[id][4][key]) * level
	for id in synergies(owned):
		for key: String in SYNERGIES[id][2]:
			sum[key] = int(sum.get(key, 0)) + int(SYNERGIES[id][2][key])
	var earned := int(sum.get("flawless", 0)) * clampi(flawless, 0, FLAWLESS_MAX) + int(sum.get("blessing", 0)) * clampi(bosses, 0, BLESSING_MAX)
	if earned > 0:
		sum["damage"] = int(sum.get("damage", 0)) + earned
		sum["defense"] = int(sum.get("defense", 0)) + earned
	var out := RunMods.clean(sum)
	for key: String in RUN_LIMITS:
		if int(sum.get(key, 0)) != 0:
			out[key] = clampi(int(sum[key]), RUN_LIMITS[key][0], RUN_LIMITS[key][1])
	return out
