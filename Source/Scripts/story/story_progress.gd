extends RefCounted
## Story missions and the player's progress, kept in Save.profile["story"]["stars"] as {mission id: 1..3}.
##
## A saved star count is also the receipt for the first-victory reward: both are written in one commit.
## Save is looked up at run time, so this script compiles without the autoloads.

const Files = preload("res://Scripts/meta/user_files.gd")

const CHAPTERS: Array[String] = [
	"res://Data/Story/chapter1.json", "res://Data/Story/chapter2.json", "res://Data/Story/chapter3.json",
]
const MAX_STARS := 3
## The same limit as Save.COIN_LIMIT.
const COIN_LIMIT := 999_999_999

static var _cache: Array = []


## Every mission in campaign order. A copy, so callers may change it.
static func missions() -> Array:
	return _load().duplicate(true)


## The best rating for a mission, 1 to 3. 0 means it has not been cleared.
static func stars(id: String) -> int:
	return _rating(_story(), id)


## The first mission is always open. Clearing a mission opens the next one, across chapters.
## A cleared mission stays open even when an update inserts a new mission before it.
static func unlocked(id: String) -> bool:
	var story := _story()
	var previous := ""
	for mission: Dictionary in _load():
		if mission["id"] == id:
			return previous == "" or _rating(story, id) > 0 or _rating(story, previous) > 0
		previous = mission["id"]
	return false


## Records a victory of 1 to 3 stars, keeps the best rating and pays the reward the first time only.
## True when the result is saved, including a replay that changes nothing.
## False for a loss (0 stars), an unknown or locked mission, or a failed save; the profile is then unchanged.
static func complete(mission: Dictionary, earned: int) -> bool:
	var id := str(mission.get("id", ""))
	if earned < 1 or not unlocked(id):
		return false
	var best := stars(id)
	var rating := mini(earned, MAX_STARS)
	if rating <= best:
		return true
	var save := _autoload("Save")
	if save == null:
		return false
	var before: Dictionary = save.profile.duplicate(true)
	var story := _story()
	var ratings: Dictionary = story["stars"] if story.get("stars") is Dictionary else {}
	ratings[id] = rating
	story["stars"] = ratings
	save.profile["story"] = story
	var held := _whole(before.get("coins"))
	var balance := held
	if best == 0:
		balance = maxi(held, mini(COIN_LIMIT, held + _coins(mission.get("reward"))))
		save.profile["coins"] = balance
	if not save.commit():
		save.profile = before
		return false
	if balance != held:
		var economy := _autoload("Economy")
		if economy != null:
			economy.emit_signal("coins_changed", balance, balance - held)
	return true


## The mission for Continue Story: the first open one without a star. "" when everything is cleared.
static func next_id() -> String:
	var story := _story()
	for mission: Dictionary in _load():
		if _rating(story, mission["id"]) == 0:
			return mission["id"]
	return ""


static func _load() -> Array:
	if not _cache.is_empty():
		return _cache
	var out: Array = []
	var seen := {}
	for path: String in CHAPTERS:
		var chapter: Variant = Files.parse(Files.read_text(path))
		var rows: Variant = (chapter as Dictionary).get("missions") if chapter is Dictionary else null
		if not rows is Array:
			push_error("Story chapter is missing or damaged: " + path)
			continue
		for row: Variant in rows:
			var id: Variant = (row as Dictionary).get("id") if row is Dictionary else null
			if not id is String or id == "" or seen.has(id):
				push_error("Story mission has a missing or repeated id: " + path)
				continue
			seen[id] = true
			out.append(row)
	_cache = out
	return _cache


## A copy of the saved story section, with any keys other story features keep there.
static func _story() -> Dictionary:
	var save := _autoload("Save")
	var story: Variant = save.profile.get("story") if save != null else null
	return (story as Dictionary).duplicate(true) if story is Dictionary else {}


static func _rating(story: Dictionary, id: String) -> int:
	var ratings: Variant = story.get("stars")
	return clampi(_whole((ratings as Dictionary).get(id)), 0, MAX_STARS) if ratings is Dictionary else 0


## A reward is a number of coins, or {"coins": n}.
static func _coins(reward: Variant) -> int:
	return clampi(_whole((reward as Dictionary).get("coins") if reward is Dictionary else reward), 0, COIN_LIMIT)


static func _whole(value: Variant) -> int:
	return int(value) if (value is int or value is float) and is_finite(float(value)) else 0


static func _autoload(node: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(node) if tree != null else null
