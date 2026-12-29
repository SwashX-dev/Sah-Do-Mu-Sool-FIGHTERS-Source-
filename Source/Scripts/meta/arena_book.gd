extends RefCounted
## Favorite and recently played arenas of this profile, and the pool a room votes on or draws from.
## The pool only looks at its arguments and at shipped arenas, so every PC in a room gets the same one.

const Proto := preload("res://Networking/protocol.gd")

const FAVORITES_MAX := 64
const RECENT_MAX := 12


## For Save: {"favorites": [ids], "recent": [ids, newest first]}, whatever was in the file.
static func clean(raw: Variant) -> Dictionary:
	var from: Dictionary = raw if raw is Dictionary else {}
	var out := {"favorites": _ids(from.get("favorites"), FAVORITES_MAX), "recent": _ids(from.get("recent"), RECENT_MAX)}
	var room: Variant = from.get("room")
	if room is Dictionary and not room.is_empty():
		out["room"] = _room(room)
	return out


static func _room(settings: Dictionary) -> Dictionary:
	var full: Dictionary = Proto.clean_settings(settings, Proto.DEFAULT_SETTINGS, PackedStringArray(_ids(settings.get("arena_list"), Proto.MAX_ARENAS)))
	var out := {}
	for key: String in Proto.ARENA_KEYS:
		out[key] = full[key]
	return out


## How this player's rooms find their arena: as in the last one they hosted, at first by voting.
static func room_rules(save: Node) -> Dictionary:
	var book := clean(save.profile.get("arenas")) if save != null else {}
	var out: Dictionary = book.get("room", {"arena_mode": "vote"})
	if out.get("arena_pool") == "favorites":
		out.arena_list = book.favorites
	return out


## Changes the profile only, the caller saves it.
static func keep_room_rules(save: Node, settings: Dictionary) -> void:
	var book := clean(save.profile.get("arenas"))
	book["room"] = _room(settings)
	save.profile["arenas"] = book


static func _ids(raw: Variant, limit: int) -> Array:
	var out := []
	if raw is Array:
		for id: Variant in raw:
			if id is String and id != "" and id.length() <= 32 and id not in out and out.size() < limit:
				out.append(id)
	return out


static func favorites(save: Node) -> Array:
	return clean(save.profile.get("arenas")).favorites if save != null else []


static func recent(save: Node) -> Array:
	return clean(save.profile.get("arenas")).recent if save != null else []


## False when the change could not be saved. The profile is then as it was.
static func toggle_favorite(save: Node, id: String) -> bool:
	if save == null or id == "":
		return false
	var before: Variant = save.profile.get("arenas")
	var book := clean(before)
	if id in book.favorites:
		book.favorites.erase(id)
	elif book.favorites.size() < FAVORITES_MAX:
		book.favorites.append(id)
	else:
		return false
	save.profile["arenas"] = book
	if save.commit():
		return true
	if before == null:
		save.profile.erase("arenas")
	else:
		save.profile["arenas"] = before
	return false


## Written to disk together with the result of the match, never while one is loading.
static func note_played(save: Node, id: String) -> void:
	if save == null or id == "":
		return
	var book := clean(save.profile.get("arenas"))
	book.recent.erase(id)
	book.recent.push_front(id)
	book.recent = book.recent.slice(0, RECENT_MAX)
	save.profile["arenas"] = book


## Size, environment, players, complexity, competitive and new, see arena_catalog.gd.
static func info(content: Node, id: String) -> Dictionary:
	return load("res://Scripts/match/arena_catalog.gd").info(content.arena(id))


## Ids in menu order. An empty favorites or custom list means every arena. With arena_fresh, the arenas in `played`
## (newest first) are left out as long as `keep` others remain.
static func pool(settings: Dictionary, played: Array, content: Node, keep: int = 3) -> Array:
	if content == null:
		return []
	var all := Array(content.arena_ids())
	var out := all.duplicate()
	match settings.get("arena_pool", "all"):
		"favorites", "custom":
			var list: Array = settings.get("arena_list", [])
			out = all.filter(func(id: String) -> bool: return id in list)
		"competitive":
			out = all.filter(func(id: String) -> bool: return info(content, id).competitive)
	if out.is_empty():
		out = all.duplicate()
	if settings.get("arena_fresh") == true:
		for id: String in played:
			if out.size() <= keep:
				break
			out.erase(id)
	return out
