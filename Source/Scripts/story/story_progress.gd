extends RefCounted
## Story chapters, side challenges, choices and the player's progress.
##
## A chapter is one file, Data/Story/chapter*.json. Adding a file adds a chapter, no code change is needed.
## Mission ids never change, because Save.profile["story"] is keyed by them:
##   stars {mission id: 1..3}, advanced {mission id: true}, flags {choice: value},
##   secret, standard_secret and legacy_secret (independent wins in chapters 3, 6 and 12)
## A saved star count is also the receipt for the first-victory reward: both are written in one commit.
## Save is looked up at run time, so this script compiles without the autoloads.

const Files = preload("res://Scripts/meta/user_files.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")

const DIR := "res://Data/Story"
const EXTRAS := "res://Data/Story/hub.json"
const MAX_STARS := 3
## The same limit as Save.COIN_LIMIT.
const COIN_LIMIT := 999_999_999
## Mission fields with text in which $choice and {choice} are replaced.
const LINE_FIELDS: Array[String] = ["dialogue", "after", "aside", "secret_after"]
const ENDINGS := {"c3m15": "secret", "c6m15": "standard_secret", "c12m15": "legacy_secret"}
const RIVALS := ["kaden", "jonathan", "jovanni"]

static var _chapters: Array = []
static var _cache: Array = []
static var _extras: Array = []
static var _choices: Dictionary = {} ## flag -> its allowed values, the first is the default


# ---------------------------------------------------------------- content
## Chapters in order, without their missions: {id, order, title, tagline, summary, arena, badge, count}.
static func chapters() -> Array:
	_load()
	return _chapters.duplicate(true)


## Every campaign mission in order. A copy, so callers may change it. Each one knows its chapter number.
static func missions() -> Array:
	return _load().duplicate(true)


## Optional challenges offered in the dojo. They never count toward the campaign.
static func extras() -> Array:
	_load()
	return _extras.duplicate(true)


static func mission(id: String) -> Dictionary:
	return _find(id).duplicate(true)


## The mission as it plays for this student: earlier choices swap partners, opponents and lines.
static func resolved(source: Dictionary, host_choices: Variant = null) -> Dictionary:
	var answers := choices(host_choices)
	var out := source.duplicate(true)
	var variants: Dictionary = out.get("variants", {})
	for key: String in variants:
		out.merge((variants[key] as Dictionary).get(answers.get(key, ""), {}), true)
	out.erase("variants")
	_dress(out, answers)
	for stage: Dictionary in out.get("stages", []):
		_dress(stage, answers)
	for field in LINE_FIELDS:
		out[field] = _lines(out.get(field, []), answers)
	if out.has("choice"):
		var choice: Dictionary = out["choice"]
		choice["ask"] = _names(str(choice["ask"]), answers)
		for option: Dictionary in choice["options"]:
			option["label"] = _names(str(option["label"]), answers)
			option["reply"] = _lines(option["reply"], answers)
	out["bonus"] = _names(str(out.get("bonus", "")), answers)
	return out


static func _lines(lines: Array, answers: Dictionary) -> Array:
	for line: Dictionary in lines:
		line["speaker"] = _speaker(str(line["speaker"]), answers)
		line["text"] = _names(str(line["text"]), answers)
	return lines


static func _dress(part: Dictionary, answers: Dictionary) -> void:
	part["ally"] = _token(str(part.get("ally", "")), answers)
	for field in ["ally2", "hero"]:
		if part.has(field):
			part[field] = _token(str(part[field]), answers)
	var opponents: Array = []
	for id: Variant in part.get("opponents", []):
		opponents.append(_token(str(id), answers))
	part["opponents"] = opponents
	part["objective"] = _names(str(part.get("objective", "")), answers)
	for entry: Dictionary in [part] + part.get("steps", []):
		if entry.has("text"):
			entry["text"] = _names(str(entry["text"]), answers)
		if entry.has("say") and entry["say"].size() == 2:
			entry["say"] = [_speaker(str(entry["say"][0]), answers), _names(str(entry["say"][1]), answers)]


static func _token(id: String, answers: Dictionary) -> String:
	return str(answers.get(id.substr(1), "")) if id.begins_with("$") else id


static func _speaker(speaker: String, answers: Dictionary) -> String:
	return _name_of(_token(speaker, answers)) if speaker.begins_with("$") else speaker


static func _names(text: String, answers: Dictionary) -> String:
	for key: String in _choices:
		if text.contains("{%s}" % key):
			text = text.replace("{%s}" % key, _name_of(answers[key]))
	return text


static func _name_of(id: String) -> String:
	var content := _autoload("Content")
	var data: Dictionary = content.call("character", id) if content != null else {}
	return str(data.get("name", id.capitalize()))


# ---------------------------------------------------------------- progress
## The best rating for a mission, 1 to 3. 0 means it has not been cleared.
static func stars(id: String) -> int:
	return _rating(_story(), id)


## No inference from old stars. Version 2.0 did not save the difficulty of a clear.
static func advanced(id: String) -> bool:
	var clears: Variant = _story().get("advanced")
	return clears is Dictionary and clears.get(id) == true


## The first mission is always open. Clearing a mission opens the next one, across chapters.
## A cleared mission stays open even when an update inserts a new mission before it.
## A dojo challenge opens when enough of the campaign is cleared.
static func unlocked(id: String) -> bool:
	var story := _story()
	var previous := ""
	for m: Dictionary in _load():
		if m["id"] == id:
			return previous == "" or _rating(story, id) > 0 or _rating(story, previous) > 0
		previous = m["id"]
	for m: Dictionary in _extras:
		if m["id"] == id:
			return cleared() >= int(m.get("from", 0))
	return false


## Campaign missions with at least one star.
static func cleared() -> int:
	var story := _story()
	var out := 0
	for m: Dictionary in _load():
		out += int(_rating(story, m["id"]) > 0)
	return out


static func chapter_cleared(number: int) -> bool:
	var story := _story()
	var any := false
	for m: Dictionary in _load():
		if int(m["chapter"]) == number:
			any = true
			if _rating(story, m["id"]) == 0:
				return false
	return any


## Records a victory of 1 to 3 stars, keeps the best rating and pays the reward the first time only.
## True when the result is saved, including a replay that changes nothing.
## False for a loss (0 stars), an unknown or locked mission, or a failed save; the profile is then unchanged.
static func complete(source: Dictionary, earned: int, secret := false, difficulty := "normal") -> bool:
	var id := str(source.get("id", ""))
	if earned < 1 or not unlocked(id):
		return false
	var best := stars(id)
	var rating := mini(earned, MAX_STARS)
	var first_secret := secret and ENDINGS.has(id) and (id != "c12m15" or best > 0) and not beat_the_master(id)
	var first_advanced := difficulty in ["hard", "expert", "nightmare"] and not advanced(id) and not _find(id).has("from")
	if rating <= best and not first_secret and not first_advanced:
		return true
	var save := _autoload("Save")
	if save == null:
		return false
	var before: Dictionary = save.profile.duplicate(true)
	var story := _story()
	var ratings: Dictionary = story["stars"] if story.get("stars") is Dictionary else {}
	ratings[id] = maxi(best, rating)
	story["stars"] = ratings
	if first_secret:
		story[ENDINGS[id]] = true
	if first_advanced:
		var clears: Dictionary = story["advanced"] if story.get("advanced") is Dictionary else {}
		clears[id] = true
		story["advanced"] = clears
	save.profile["story"] = story
	var held := _whole(before.get("coins"))
	var balance := held
	if best == 0:
		# The catalog decides the amount, never the caller's copy.
		balance = maxi(held, mini(COIN_LIMIT, held + _coins(_find(id).get("reward"))))
		save.profile["coins"] = balance
	if not Achievements.stage_sync()["saved"] or not save.commit():
		save.profile = before
		return false
	if balance != held:
		var economy := _autoload("Economy")
		if economy != null:
			economy.emit_signal("coins_changed", balance, balance - held)
	return true


## True while a mission can still award its extra scene. An older receipt stays valid either way.
static func has_extra_round(id: String) -> bool:
	if id in ["c6m15", "c12m15"]:
		return true
	var source := _find(id)
	return ENDINGS.has(id) and ([source] + source.get("stages", [])).any(func(p: Dictionary) -> bool: return int(p.get("secret_falls", 0)) > 0)


static func beat_the_master(id := "c3m15") -> bool:
	return ENDINGS.has(id) and _story().get(ENDINGS[id]) == true


## Repeating only the final round never counts as clearing the whole test.
static func finish_secret_trial(victory: bool, id := "c6m15") -> bool:
	var prior := stars(id)
	return victory and id in ["c6m15", "c12m15"] and prior > 0 and complete(mission(id), prior, true)


## The mission for Continue Story: the first open one without a star. "" when everything is cleared.
static func next_id() -> String:
	var story := _story()
	for m: Dictionary in _load():
		if _rating(story, m["id"]) == 0:
			return m["id"]
	return ""


# ---------------------------------------------------------------- choices
## The student's answer to a story choice, or its first option until they have answered.
static func flag(key: String) -> String:
	return str(choices().get(key, ""))


## Omitted argument reads the local profile. A supplied map is a complete,
## independent campaign snapshot, including defaults for missing answers.
static func choices(raw: Variant = null) -> Dictionary:
	_load()
	if raw == null:
		raw = _story().get("flags", {})
	var flags: Dictionary = raw if raw is Dictionary else {}
	var result := {}
	for key: String in _choices:
		var allowed: Array = _choices[key]
		var picked: Variant = flags.get(key)
		if picked is String and allowed.has(picked):
			result[key] = picked
		elif key == "honor" and result.has("rival"):
			result[key] = result["rival"]
		else:
			result[key] = str(allowed[0]) if not allowed.is_empty() else ""
	return result


static func answered(key: String) -> bool:
	_load()
	var flags: Variant = _story().get("flags")
	return flags is Dictionary and (_choices.get(key, []) as Array).has((flags as Dictionary).get(key))


## The rival you trained with and the one you invited. If they are the same, the
## next instructor in the rotation is also free. Replaying a previous lesson
## changes the next offer, without rewriting whom you beat the exhibition with.
static func honor_partners() -> Array:
	var trained := flag("rival")
	var invited := flag("invite")
	if invited == trained:
		invited = RIVALS[(RIVALS.find(trained) + 1) % RIVALS.size()]
	return [trained, invited]


static func set_flag(key: String, value: String) -> bool:
	_load()
	var save := _autoload("Save")
	if save == null or not (_choices.get(key, []) as Array).has(value):
		return false
	if key == "honor" and not honor_partners().has(value):
		return false
	var before: Dictionary = save.profile.duplicate(true)
	var story := _story()
	var flags: Dictionary = story["flags"] if story.get("flags") is Dictionary else {}
	flags[key] = value
	story["flags"] = flags
	save.profile["story"] = story
	if save.commit():
		return true
	save.profile = before
	return false


# ---------------------------------------------------------------- loading
static func _load() -> Array:
	if not _cache.is_empty():
		return _cache
	var books: Array = []
	for file: String in DirAccess.get_files_at(DIR):
		if not file.begins_with("chapter") or file.get_extension() != "json":
			continue
		var data: Variant = Files.parse(Files.read_text(DIR + "/" + file))
		if data is Dictionary and (data as Dictionary).get("missions") is Array:
			books.append(data)
		else:
			push_error("Story chapter is missing or damaged: " + file)
	books.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("order", 0)) < int(b.get("order", 0)))
	var out: Array = []
	var seen := {}
	_chapters = []
	_choices = {}
	for i in books.size():
		var book: Dictionary = books[i]
		var rows := _missions_of(book["missions"], seen, str(book.get("title", "")))
		for m: Dictionary in rows:
			m["chapter"] = i + 1
		out.append_array(rows)
		var info: Dictionary = book.duplicate(true)
		info.erase("missions")
		info["count"] = rows.size()
		_chapters.append(info)
	var hub: Variant = Files.parse(Files.read_text(EXTRAS))
	_extras = _missions_of((hub as Dictionary).get("challenges", []), seen, "dojo challenges") if hub is Dictionary else []
	_cache = out
	return _cache


static func _missions_of(rows: Array, seen: Dictionary, where: String) -> Array:
	var out: Array = []
	for row: Variant in rows:
		var id: Variant = (row as Dictionary).get("id") if row is Dictionary else null
		if not id is String or id == "" or seen.has(id):
			push_error("Story mission has a missing or repeated id: " + where)
			continue
		seen[id] = true
		out.append(row)
		var choice: Variant = row.get("choice")
		if choice is Dictionary:
			var values: Array = []
			for option: Dictionary in choice["options"]:
				values.append(str(option["value"]))
			_choices[str(choice["flag"])] = values
	return out


static func _find(id: String) -> Dictionary:
	for m: Dictionary in _load():
		if m["id"] == id:
			return m
	for m: Dictionary in _extras:
		if m["id"] == id:
			return m
	return {}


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
