extends RefCounted
## Ordered soundtrack. Intensity stems are part of their parent cue.

const TITLES := {
	&"legacy": "Legacy",
	&"first_steps": "First Steps",
	&"friendly_rivalry": "Friendly Rivalry",
	&"the_championship": "The Championship",
	&"evening_practice": "Evening Practice",
	&"instructors_trial": "Instructor's Trial",
	&"crimson_authority": "Crimson Authority",
	&"rising_master": "Rising Master",
	&"high_honor": "High Honor",
	&"final_stock": "Final Stock",
	&"victory_ceremony": "Victory Ceremony",
	&"midnight_training": "Midnight Training",
	&"menu": "Main Menu",
	&"select": "Fighter Select",
	&"dojo": "Dojo",
	&"ember_court": "Ember Court",
	&"rooftop": "Rooftop",
	&"neon_current": "Neon Current",
	&"temple": "Temple",
	&"cloud_temple": "Cloud Temple",
	&"forest": "Forest",
	&"jade_wind": "Jade Wind",
	&"results": "Results",
}
const CHAPTERS: Array[StringName] = [&"first_steps", &"friendly_rivalry", &"the_championship"]
const FIGHTERS := {&"mastergeorge": &"crimson_authority", &"younggeorge": &"rising_master", &"natalie": &"high_honor"}


static func chapter(number: int) -> StringName:
	return CHAPTERS[clampi(number - 1, 0, CHAPTERS.size() - 1)]


static func is_campaign(cfg: Dictionary) -> bool:
	return bool(cfg.get("story", false)) or bool(cfg.get("campaign", false)) or str(cfg.get("mode", "")) == "story"


static func is_boss(cfg: Dictionary) -> bool:
	return bool(cfg.get("boss", false)) or str(cfg.get("mode", "")) == "boss"


## Empty means to use the arena's rotating family. In a campaign, only opponents
## can displace the scripted score. A custom fighter's base is not a guest boss.
static func match_theme(cfg: Dictionary) -> StringName:
	if str(cfg.get("mode", "")) == "training":
		return &"midnight_training"
	var campaign := is_campaign(cfg)
	var boss := is_boss(cfg)
	if campaign:
		var cue := StringName(str(cfg.get("story_music", "")))
		if TITLES.has(cue):
			return cue
	var cast: Array[StringName] = []
	var players: Array = cfg.get("players", [])
	for i in players.size():
		var p: Dictionary = players[i]
		if not (p.get("custom", {}) as Dictionary).is_empty():
			continue
		if campaign or boss:
			if i == 0 or (int(p.get("team", 0)) > 0 and int(p.get("team", 0)) == int(players[0].get("team", 0))):
				continue
		cast.append(StringName(str(p.get("char", ""))))
	for fighter: StringName in FIGHTERS:
		if fighter in cast:
			return FIGHTERS[fighter]
	if boss:
		return &"instructors_trial"
	if campaign:
		return chapter(int(cfg.get("chapter", 1)))
	if int(cfg.get("stocks", 3)) == 1:
		return &"final_stock"
	return &""
