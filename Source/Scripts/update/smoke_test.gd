extends Node
## Self-check of a built game, started with `-- --smoke-test`. Prints a summary and exits with 0 or 1.
## Release builds are launched with it on Windows and macOS before anything is published.

const C = preload("res://Scripts/sim/sim_const.gd")
const Outfit = preload("res://Scripts/match/outfit.gd")
const MATCH_SIM := "res://Scripts/sim/match_sim.gd"
const MAIN_SCENE_FRAMES := 30
const SIM_TICKS := 600
const TIME_LIMIT_MS := 240000
const RELEASE_VERSION := "1.1.2"
const FIGHTERS: PackedStringArray = ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan"]
const RARITIES: PackedStringArray = ["shattered", "cursed", "weakened", "worn", "standard", "uncommon", "rare", "epic", "legendary", "mythical", "celestial", "transcendent"]
const ARENA_COUNT := 22

var _failures := PackedStringArray()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_watchdog()
	_run()


func _watchdog() -> void:
	await get_tree().create_timer(TIME_LIMIT_MS / 1000.0, true, false, true).timeout
	print("SMOKE FAIL: time limit reached")
	get_tree().quit(1)


func _run() -> void:
	print("SMOKE start: version %s, %s %s, %s" % [
		ProjectSettings.get_setting("application/config/version"), OS.get_name(),
		Engine.get_architecture_name(), "release" if not OS.is_debug_build() else "debug"])
	_check(ProjectSettings.get_setting("application/config/version") == RELEASE_VERSION, "release version is " + RELEASE_VERSION)
	_check(ProjectSettings.get_setting("application/config/name") == "Sah Do Mu Sool: FIGHTERS", "game title is correct")
	for _i in MAIN_SCENE_FRAMES:
		await get_tree().process_frame
	_check(get_tree().current_scene != null, "the main scene is running")
	var content := get_node_or_null("/root/Content")
	_check(content != null, "the Content autoload exists")
	if content != null:
		await _check_content(content)
	_check_webrtc()
	for id: String in ["shop", "battle", "lounge", "tutorial"]:
		_check(ResourceLoader.exists("res://UI/Screens/%s.tscn" % id), id + " screen is packaged")
	for file: String in ["shop.json", "weapons.json", "crates.json"]:
		var path := "res://Data/" + file
		_check(FileAccess.file_exists(path) and JSON.parse_string(FileAccess.get_file_as_string(path)) is Dictionary,
			file + " configuration is packaged")
	for name: String in ["game.txt", "godot.txt", "webrtc_libdatachannel.txt"]:
		_check(FileAccess.file_exists("res://Licenses/" + name), "licence %s is packaged" % name)
	if _failures.is_empty():
		print("SMOKE PASS")
	else:
		print("SMOKE FAIL: %d problem(s)" % _failures.size())
		for failure in _failures:
			print("  - " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> bool:
	print("%s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		_failures.append(what)
	return ok


func _check_content(content: Node) -> void:
	var characters: PackedStringArray = content.call("character_ids")
	var arenas: PackedStringArray = content.call("arena_ids")
	var rarities: PackedStringArray = content.call("rarity_ids")
	for id: String in FIGHTERS:
		_check(characters.has(id), id + " in release roster")
	for id: String in ["courtyard", "falls", "summit", "market", "observatory", "skyline"]:
		_check(arenas.has(id), id + " in arena list")
	_check(characters.size() == FIGHTERS.size(), "10 fighters found: %s" % ", ".join(characters))
	_check(arenas.size() == ARENA_COUNT, "expected %d maps, found %d: %s" % [ARENA_COUNT, arenas.size(), ", ".join(arenas)])
	_check(rarities.size() == RARITIES.size(), "12 rarities found: %s" % ", ".join(rarities))
	for id: String in RARITIES:
		_check(rarities.has(id), id + " in rarity list")
	_check(content.get("errors").is_empty(), "content validation succeeds")
	for id in characters:
		var data: Dictionary = content.call("character", id)
		_check(not data.is_empty() and data.has("moves"), "character %s loads" % id)
		for rarity in rarities:
			var loadout: Dictionary = content.call("loadout", id, rarity, false)
			if loadout.is_empty():
				_check(false, "loadout %s/%s compiles" % [id, rarity])
		_check_art(id, content.call("character_dir", id))
		await get_tree().process_frame
	for id in arenas:
		var data: Dictionary = content.call("arena", id)
		_check(not data.is_empty() and data.has("solids"), "arena %s loads" % id)
		_check_arena_art(content.call("arena_dir", id), data)
		await get_tree().process_frame
	if characters.is_empty() or arenas.is_empty() or rarities.is_empty():
		return
	if not ResourceLoader.exists(MATCH_SIM):
		_check(false, "the match simulation is packaged")
		return
	for i in maxi(characters.size(), arenas.size()):
		var pair := [characters[i % characters.size()], characters[(i + 1) % characters.size()]]
		_check_match(content, pair, arenas[i % arenas.size()], rarities[0])
		await get_tree().process_frame
	if characters.size() >= 6:
		var six := Array(characters.slice(characters.size() - 6))
		_check_match(content, six, arenas[0], "standard")
		_check_match(content, six, arenas[-1], "standard", false, true)
	await _check_scene(characters, "courtyard" if arenas.has("courtyard") else arenas[0])


## Exercise the same resource paths and scene transitions the player uses in the exported PCK.
func _check_scene(characters: PackedStringArray, arena_id: String) -> void:
	var app := get_node("/root/App")
	var until := Time.get_ticks_msec() + 15000
	while (app.current != &"title" or app.is_blocked()) and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	if not _check(app.current == &"title", "boot reaches the title screen"):
		return
	await app.goto(&"menu")
	_check(app.current == &"menu", "main menu opens")
	for count in [2, 6]:
		var players: Array[Dictionary] = []
		for i in count:
			var fighter: String = ["kyle", "kaden"][i] if count == 2 else characters[(i + characters.size() - count) % characters.size()]
			var outfit := "classic" if fighter == "kyle" else "tank"
			players.append({"name": "CPU %d" % i, "char": fighter,
				"rarity": "standard", "kind": "cpu", "local_slot": -1, "difficulty": "normal", "team": 0, "gear": {"outfit": outfit}})
		await app.start_match({"seed": 7, "arena": arena_id, "stocks": 3, "time": 420, "balanced": false,
			"mode": "local", "difficulty": "normal", "players": players, "weapons": true, "ultimates": true})
		var view: Node = app.match_view
		if not _check(is_instance_valid(view) and view.hud != null and view.fighters.size() == count,
				"%d fighters and the HUD appear" % count):
			await app.quit_match()
			return
		for _i in 200:
			await get_tree().physics_frame
		for i in count:
			var expected: String = players[i].gear.outfit
			_check(view.fighters[i].gear.get("outfit") == expected and view.fighters[i]._cur.get("outfit_id") == expected,
					"%s wears %s during a match" % [players[i].char, expected])
		_check(view.sim.S[0] >= 180, "%d-player match advances through the countdown" % count)
		await app.quit_match()
		_check(app.current == &"menu" and app.match_view == null, "leaving the match restores the menu")


func _check_arena_art(folder: String, data: Dictionary) -> void:
	var files := PackedStringArray()
	if data.has("thumbnail"):
		files.append(str(data.thumbnail))
	for list: String in ["layers", "stage_art"]:
		for layer: Dictionary in data.get(list, []):
			if layer.has("file") and (not layer.get("optional", false) or ResourceLoader.exists(folder.path_join(str(layer.file)))):
				files.append(str(layer.file))
	for file: String in files:
		var path := folder.path_join(file)
		_check(ResourceLoader.exists(path) and load(path) is Texture2D, "%s loads" % path)


func _check_art(id: String, folder: String) -> void:
	var poses := folder + "/sprites/weapon.json"
	if _check(FileAccess.file_exists(poses), "%s weapon poses are packaged" % id):
		var clips: Variant = JSON.parse_string(FileAccess.get_file_as_string(poses))
		_check(clips is Dictionary and clips.get("anims", {}).has_all(["draw", "armed", "armed_run"]) and
				load(folder + "/sprites/weapon.webp") is Texture2D, "%s weapon poses load" % folder)
	var path := folder + "/sprites/sprites.json"
	if not _check(FileAccess.file_exists(path), "%s is packaged" % path):
		return
	var sheet: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not _check(sheet is Dictionary and (sheet as Dictionary).get("anims") is Dictionary, "%s is readable" % path):
		return
	var last := 0
	for frames: Array in ((sheet as Dictionary)["anims"] as Dictionary).values():
		for frame: Dictionary in frames:
			last = maxi(last, int(frame.get("atlas", 0)))
	for i in last + 1:
		var atlas := "%s/sprites/atlas_%d.webp" % [folder, i]
		_check(ResourceLoader.exists(atlas) and load(atlas) is Texture2D, "%s loads" % atlas)
	# A missing outfit silently falls back to the base sprite in the game.
	# Check every packaged sheet without decoding hundreds of textures at boot.
	var variants: Dictionary = Outfit.manifest(id).get("outfits", {})
	var sheets := PackedStringArray(["weapon.webp"])
	for i in last + 1:
		sheets.append("atlas_%d.webp" % i)
	for outfit: String in Outfit.IDS:
		if outfit == "classic" and id != "kyle":
			continue
		var mapping: Dictionary = variants.get(outfit, {})
		for sheet_name in sheets:
			var relative := str(mapping.get(sheet_name, ""))
			if relative.is_empty() or not ResourceLoader.exists("res://Assets/Outfits/%s/%s" % [id, relative]):
				_check(false, "missing outfit sheet %s/%s/%s" % [id, outfit, sheet_name])


## Plays the same scripted match twice. Both runs must end in the same state.
func _check_match(content: Node, fighters: Array, arena_id: String, rarity: String, weapons: bool = true, teams: bool = false) -> void:
	var sums: Array[int] = []
	for _run_index in 2:
		var players: Array[Dictionary] = []
		for slot in fighters.size():
			var id: String = fighters[slot]
			players.append({"name": id, "char": id, "rarity": rarity, "kind": "cpu", "local_slot": -1,
				"team": slot % 3 + 1 if teams else 0, "difficulty": "normal", "gear": {}})
		var cfg := {"seed": 7, "arena": arena_id, "stocks": 3, "time": 420, "balanced": false,
			"mode": "local", "difficulty": "normal", "players": players, "weapons": weapons,
			"ultimates": true, "bonuses": true, "friendly_fire": false}
		var loadouts: Array[Dictionary] = content.call("loadouts_for", cfg)
		var sim: RefCounted = (load(MATCH_SIM) as GDScript).new()
		sim.call("setup", cfg, loadouts, content.call("arena", arena_id))
		var random := RandomNumberGenerator.new()
		random.seed = 7
		var inputs := PackedInt32Array()
		inputs.resize(fighters.size())
		for tick in SIM_TICKS:
			if tick % 6 == 0:
				for slot in fighters.size():
					inputs[slot] = random.randi() & C.IN_MASK
			sim.call("step", inputs)
		sums.append(int(sim.call("checksum")))
	_check(sums[0] == sums[1], "%s in %s (weapons %s, teams %s): %d ticks, checksum %d" %
		[", ".join(fighters), arena_id, weapons, teams, SIM_TICKS, sums[0]])


func _check_webrtc() -> void:
	# Without the native library this class still exists but cannot open a connection.
	if not _check(ClassDB.class_exists("WebRTCLibPeerConnection"), "the WebRTC library is loaded"):
		return
	var peer := WebRTCPeerConnection.new()
	_check(peer.initialize({}) == OK, "a WebRTC connection can be created")
	_check(peer.create_data_channel("smoke", {"negotiated": true, "id": 1}) != null, "a WebRTC data channel can be created")
	peer.close()
