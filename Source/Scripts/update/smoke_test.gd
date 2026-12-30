extends Node
## Self-check of a built game, started with `-- --smoke-test`. Prints a summary and exits with 0 or 1.
## Release builds are launched with it on Windows, macOS and Linux before anything is published.

const C = preload("res://Scripts/sim/sim_const.gd")
const Outfit = preload("res://Scripts/match/outfit.gd")
const LegacyGear = preload("res://Scripts/match/legacy_gear.gd")
const Theme2D = preload("res://UI/theme/ui_theme.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Look = preload("res://Scripts/story/custom_look.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const Exclusive = preload("res://Scripts/meta/exclusive.gd")
## Loaded when needed, so that a missing script is one failed check and not a self-check that cannot start.
const COOP_RULES := "res://Scripts/coop/coop_rules.gd"
const ENDLESS_RUN := "res://Scripts/endless/endless_run.gd"
const MATCH_SIM := "res://Scripts/sim/match_sim.gd"
const MAIN_SCENE_FRAMES := 30
const SIM_TICKS := 600
const TIME_LIMIT_MS := 400000 # 40 maps and 180 missions. Tools/build/package.py waits a little longer.
const RELEASE_VERSION := "2.2.1"
const FIGHTERS: PackedStringArray = ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan",
	"jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
## The ordinary rarities. Grandmaster is separate and belongs to Master George alone.
const RARITIES: PackedStringArray = ["shattered", "cursed", "weakened", "worn", "standard", "refined", "uncommon", "enhanced", "rare",
	"elite", "epic", "exalted", "legendary", "ascendant", "mythical", "divine", "celestial", "ethereal", "transcendent"]
const ARENA_COUNT := 40
const NEW_ARENAS: PackedStringArray = ["crimson", "bamboo", "monastery", "suspended", "lotus", "thunder", "seoul", "garage", "subway",
	"gym", "construction", "backstreet", "championship", "forgotten", "train", "celestial", "hall", "original"]
const CHAPTER_COUNT := 12
const MISSION_COUNT := 180
const STORY_ART: PackedStringArray = ["rivals", "road", "legacy", "reedbank"]
const SCREENS: PackedStringArray = ["shop", "battle", "lounge", "tutorial", "story", "story_match", "dojo_hub", "boss", "creator", "mastery",
	"social", "voice", "daily", "patch_notes", "events", "achievements", "redeem", "minigames", "profile", "gifts",
	"friends", "coop", "endless", "endless_run", "map_vote"]
## Open screens on a disposable profile without joining a room, claiming rewards or sending gifts.
const VISITED: Array[StringName] = [&"story", &"boss", &"creator", &"mastery", &"social", &"voice", &"daily",
	&"events", &"achievements", &"redeem", &"minigames", &"profile", &"gifts",
	&"friends", &"coop", &"endless"]
## The combination from the design brief: one star at six, and a body, moveset and ultimate of three different fighters.
const CUSTOM := {"name": "Smoke Test", "base": "gavin", "moveset": "kaden", "ultimate": "owen", "look": {},
	"gear": {"weapon": "spear", "outfit": "dragon"}}

var _failures := PackedStringArray()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_watchdog()
	_run()


func _watchdog() -> void:
	# --fixed-fps advances the engine clock while the resource loader is
	# waiting on real disk I/O. Apply the timeout in elapsed wall time.
	# Apple's hosted software renderer took 29 minutes to reach the last match.
	# Leave time for its last shader compile and the return to the menu.
	var budget := 2940000 if OS.get_cmdline_user_args().has("--software-window") else TIME_LIMIT_MS
	var deadline := Time.get_ticks_msec() + budget
	while Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(1.0, true, false, true).timeout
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
	_check_coop()
	_check_microphone_stays_off()
	for id in SCREENS:
		_check(ResourceLoader.exists("res://UI/Screens/%s.tscn" % id), id + " screen is packaged")
	for file: String in ["shop.json", "weapons.json", "crates.json", "mastery.json", "custom_sockets.json", "patch_notes.json"]:
		var path := "res://Data/" + file
		_check(FileAccess.file_exists(path) and JSON.parse_string(FileAccess.get_file_as_string(path)) is Dictionary,
			file + " configuration is packaged")
	_check_missions()
	_check_patch_notes()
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
	var software_window := OS.get_cmdline_user_args().has("--software-window")
	var characters: PackedStringArray = content.call("character_ids")
	var arenas: PackedStringArray = content.call("arena_ids")
	var rarities: PackedStringArray = content.call("rarity_ids")
	for id: String in FIGHTERS:
		_check(characters.has(id), id + " in release roster")
	for id: String in ["courtyard", "falls", "summit", "market", "observatory", "skyline"]:
		_check(arenas.has(id), id + " in arena list")
	for id: String in NEW_ARENAS:
		_check(arenas.has(id), id + " in arena list")
	_check(characters.size() == FIGHTERS.size(), "expected %d fighters, found %d: %s" % [FIGHTERS.size(), characters.size(), ", ".join(characters)])
	_check(arenas.size() == ARENA_COUNT, "expected %d maps, found %d: %s" % [ARENA_COUNT, arenas.size(), ", ".join(arenas)])
	_check(rarities.size() == RARITIES.size(), "expected %d ordinary rarities, found %d: %s" % [RARITIES.size(), rarities.size(), ", ".join(rarities)])
	for id: String in RARITIES:
		_check(rarities.has(id), id + " in rarity list")
	_check(not rarities.has("grandmaster") and content.call("rarity", "grandmaster").get("id") == "grandmaster",
		"Grandmaster exists outside the ordinary rarities")
	_check(Array(content.call("rarities_for", "mastergeorge")) == ["grandmaster"], "Master George has no other rarity")
	_check(content.get("errors").is_empty(), "content validation succeeds: %s" % str(content.get("errors")).left(400))
	var rewards := {}
	for item: Dictionary in content.shop.get("items", []):
		if item.has("exclusive"):
			rewards[item.category + ":" + item.id] = item.exclusive
	for group: String in Exclusive.GROUPS:
		for key: String in Exclusive.items_for(group):
			_check(rewards.get(key) == Exclusive.source(key), "%s has its exclusive unlock source" % key)
	for id in characters:
		var data: Dictionary = content.call("character", id)
		_check(not data.is_empty() and data.has("moves"), "character %s loads" % id)
		for rarity: String in content.call("rarities_for", id):
			var loadout: Dictionary = content.call("loadout", id, rarity, false)
			if loadout.is_empty():
				_check(false, "loadout %s/%s compiles" % [id, rarity])
		_check_art(id, content.call("character_dir", id))
		# Packed files are case-sensitive, project files on Windows and macOS are not.
		for kind: String in ["select", "bust", "icon"]:
			_check(Theme2D.portrait(id, kind) != null, "%s portrait of %s loads" % [kind, id])
		if not software_window:
			await get_tree().process_frame
	for id in arenas:
		var data: Dictionary = content.call("arena", id)
		_check(not data.is_empty() and data.has("solids"), "arena %s loads" % id)
		_check_arena_art(content.call("arena_dir", id), data)
		if not software_window:
			await get_tree().process_frame
	if characters.is_empty() or arenas.is_empty() or rarities.is_empty():
		return
	if not ResourceLoader.exists(MATCH_SIM):
		_check(false, "the match simulation is packaged")
		return
	for i in maxi(characters.size(), arenas.size()):
		var pair := [characters[i % characters.size()], characters[(i + 1) % characters.size()]]
		_check_match(content, pair, arenas[i % arenas.size()], rarities[0])
		if not software_window or i % 10 == 9:
			await get_tree().process_frame
	if characters.size() >= 6:
		var six := Array(characters.slice(characters.size() - 6))
		_check_match(content, six, arenas[0], "standard")
		_check_match(content, six, arenas[-1], "standard", false, true)
	_check_custom(content, arenas[0])
	_check_endless(content)
	await _check_scene(characters, "courtyard" if arenas.has("courtyard") else arenas[0])


func _stage(text: String) -> void:
	if OS.get_cmdline_user_args().has("--software-window"):
		printerr("Window test at %d ms — %s" % [Time.get_ticks_msec(), text])


## Exercise the same resource paths and scene transitions the player uses in the exported PCK.
func _check_scene(characters: PackedStringArray, arena_id: String) -> void:
	_stage("waiting for title")
	var app := get_node("/root/App")
	var until := Time.get_ticks_msec() + 15000
	while (app.current != &"title" or app.is_blocked()) and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	if not _check(app.current == &"title", "boot reaches the title screen"):
		return
	_stage("opening main menu")
	await app.goto(&"menu")
	_check(app.current == &"menu", "main menu opens")
	for id in VISITED:
		if not ResourceLoader.exists("res://UI/Screens/%s.tscn" % id):
			continue # reported above
		_stage("opening " + str(id))
		await app.goto(id)
		# Hosted software rendering requires fewer idle frames between routes.
		var dwell := 3 if OS.get_cmdline_user_args().has("--software-window") else 20
		for _i in dwell:
			await get_tree().process_frame
		_check(app.current == id, "%s opens from the menu" % id)
		await app.goto(&"menu")
	_check_microphone_stays_off()
	for count in [2, 6]:
		_stage("opening %d-fighter match" % count)
		var players: Array[Dictionary] = []
		for i in count:
			var fighter: String = ["kyle", "kaden"][i] if count == 2 else characters[(i + characters.size() - count) % characters.size()]
			var outfit := "classic" if fighter == "kyle" else ("tank" if i % 2 else "sleeveless")
			players.append({"name": "CPU %d" % i, "char": fighter,
				"rarity": "grandmaster" if fighter == "mastergeorge" else "standard", "kind": "cpu", "local_slot": -1, "difficulty": "normal", "team": 0, "gear": {"outfit": outfit}})
		await app.start_match({"seed": 7, "arena": arena_id, "stocks": 3, "time": 420, "balanced": false,
			"mode": "local", "difficulty": "normal", "players": players, "weapons": true, "ultimates": true, "no_george": 0})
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
	var manifest: Dictionary = Outfit.manifest(id)
	var variants: Dictionary = manifest.get("outfits", {})
	_check(variants.has_all(["tank", "sleeveless"]), "%s has both tailored sleeveless cuts" % id)
	var sheets := PackedStringArray(["weapon.webp"])
	for i in last + 1:
		sheets.append("atlas_%d.webp" % i)
	for sheet_name in sheets:
		var mask := str(manifest.get("arms", {}).get(sheet_name, ""))
		var mask_path := "res://Assets/Outfits/%s/%s" % [id, mask]
		_check(not mask.is_empty() and ResourceLoader.exists(mask_path) and load(mask_path) is Texture2D,
			"%s arm mask loads for %s" % [id, sheet_name])
	for outfit: String in Outfit.IDS + Outfit.FABRICS.keys() + LegacyGear.FABRICS.keys():
		if outfit == "classic" and id != "kyle":
			continue
		var cuts := [outfit]
		if not variants.has(outfit):
			# Dyed by the shader. With tailored sheets it borrows the cut and the cloth mask of two of them.
			var fabric: Array = Outfit._fabric(id, outfit)
			_check(fabric.size() == 5, "outfit %s/%s is tailored or dyed" % [id, outfit])
			# The five 2.0 fighters use shader dyes on the original body for other cuts.
			cuts = [] if not variants.has("white") or fabric.is_empty() else [str(fabric[0]), "white"]
		for cut: String in cuts:
			var mapping: Dictionary = variants.get(cut, {})
			for sheet_name in sheets:
				var relative := str(mapping.get(sheet_name, ""))
				if relative.is_empty() or not ResourceLoader.exists("res://Assets/Outfits/%s/%s" % [id, relative]):
					_check(false, "missing outfit sheet %s/%s/%s" % [id, cut, sheet_name])


func _check_missions() -> void:
	for name in STORY_ART:
		var art := "res://Assets/Story/%s.png" % name
		_check(ResourceLoader.exists(art) and load(art) is Texture2D, "story artwork %s loads" % name)
	_check(Story.chapters().size() == CHAPTER_COUNT and Story.missions().size() == MISSION_COUNT,
		"%d chapters and %d story missions load" % [CHAPTER_COUNT, MISSION_COUNT])
	for chapter in range(1, CHAPTER_COUNT + 1):
		var complete := true
		for number in range(1, 16):
			var id := "c%dm%02d" % [chapter, number]
			complete = complete and Story.mission(id).get("chapter") == chapter
		_check(complete, "all 15 missions load in chapter %d" % chapter)


func _check_patch_notes() -> void:
	var notes: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://Data/patch_notes.json"))
	if notes is Dictionary:
		for entry: Dictionary in notes.get("releases", []):
			if entry.get("version") != RELEASE_VERSION:
				continue
			var artwork := str(entry.get("artwork", ""))
			_check(entry.get("display_version") == "2.2.1" and str(entry.get("name")).to_upper() == "COMMUNITY POLISH (1/3)",
				"patch notes identify Community Polish 2.2.1")
			_check(ResourceLoader.exists(artwork) and load(artwork) is Texture2D, "featured patch artwork loads")
			return
	_check(false, "patch notes include " + RELEASE_VERSION)


## A new profile must never listen before the player asks for it. Nothing here opens a real microphone.
func _check_microphone_stays_off() -> void:
	_check(ProjectSettings.get_setting("audio/driver/enable_input", false) == true, "the game may offer voice input")
	var voice := get_node_or_null("/root/Voice")
	if _check(voice != null, "voice chat is packaged"):
		_check(not voice.enabled and not voice.testing and not voice.open_mic and not voice._capturing, "voice chat is off by default")


func _check_custom(content: Node, arena_id: String) -> void:
	var build := CUSTOM.duplicate(true)
	build["stats"] = Custom.preset("Aerial Specialist") # six stars for jumping
	var custom: Dictionary = Custom.validated(build)
	if not _check(not custom.is_empty() and custom.stats.get("jump") == 6 and Custom.remaining(custom.stats) == 0,
			"a custom fighter with six stars for jumping is valid"):
		return
	var overspent := build.duplicate(true)
	overspent.stats["power"] = 6
	_check(Custom.validated(overspent).is_empty(), "a custom fighter over the star budget is refused")
	_check_match(content, ["gavin", "natalie"], arena_id, "standard", true, false, custom)
	# The fighter without the face, gear or voice of anyone in the roster.
	var own: Dictionary = Custom.validated({"name": "Smoke Base", "base": Look.RIG, "moveset": "natalie", "ultimate": "kyle",
		"look": Look.original(), "stats": Custom.preset("Balanced Fighter"), "gear": {}})
	if _check(not own.is_empty() and Look.is_original(own.look), "a Custom Base fighter is valid"):
		_check(Custom.from_wire(Custom.to_wire(own)) == own, "a Custom Base fighter survives the way to another player")
		_check_match(content, [Look.RIG, "natalie"], arena_id, "standard", true, false, own)


func _check_coop() -> void:
	if not _check(ResourceLoader.exists(COOP_RULES), "co-op rules are packaged"):
		return
	var rules: GDScript = load(COOP_RULES)
	for mode: String in ["trials", "story", "endless"]:
		_check((rules.call("clean", {"mode": mode}) as Dictionary).get("mode") == mode, "co-op offers " + mode)
	_check((rules.call("clean", {"mode": "smoke"}) as Dictionary).is_empty(), "co-op refuses an unknown mode")


func _check_endless(content: Node) -> void:
	if not _check(ResourceLoader.exists(ENDLESS_RUN), "Endless Dojo is packaged"):
		return
	var effects: GDScript = load("res://Scripts/endless/endless_fx.gd")
	if not _check(effects != null and effects.can_instantiate() and effects.has_method("attach"), "Endless Dojo effects are ready"):
		return
	var run: GDScript = load(ENDLESS_RUN)
	var hero := {"name": "Smoke Test", "char": "kaden", "rarity": "standard", "gear": {}, "kind": "cpu", "difficulty": "normal"}
	var sums: Array[int] = []
	for _i in 2:
		var state: Dictionary = run.call("create", "solo", [hero.duplicate(true)], 7)
		var cfg: Dictionary = run.call("config", state)
		if not _check(int(run.call("wave", state).get("number", 0)) == 1 and cfg.get("players", []).size() >= 2, "Endless Dojo prepares its first wave"):
			return
		sums.append(_simulate(content, cfg))
	_check(sums[0] == sums[1], "Endless Dojo wave 1: %d ticks, checksum %d" % [SIM_TICKS, sums[0]])


## Plays the same scripted match twice. Both runs must end in the same state.
func _check_match(content: Node, fighters: Array, arena_id: String, rarity: String, weapons: bool = true, teams: bool = false, custom: Dictionary = {}) -> void:
	var sums: Array[int] = []
	for _run_index in 2:
		var players: Array[Dictionary] = []
		for slot in fighters.size():
			var id: String = fighters[slot]
			players.append({"name": id, "char": id, "rarity": rarity, "kind": "cpu", "local_slot": -1,
				"team": slot % 3 + 1 if teams else 0, "difficulty": "normal", "gear": {}})
		if not custom.is_empty():
			players[0].merge({"custom": custom.duplicate(true), "gear": custom.gear.duplicate()}, true)
		var cfg := {"seed": 7, "arena": arena_id, "stocks": 3, "time": 420, "balanced": false,
			"mode": "local", "difficulty": "normal", "players": players, "weapons": weapons,
			"ultimates": true, "bonuses": true, "friendly_fire": false, "no_george": 0, "custom_fighters": true}
		sums.append(_simulate(content, cfg))
	_check(sums[0] == sums[1], "%s in %s (weapons %s, teams %s): %d ticks, checksum %d" %
		[", ".join(fighters), arena_id, weapons, teams, SIM_TICKS, sums[0]])


func _simulate(content: Node, cfg: Dictionary) -> int:
	var loadouts: Array[Dictionary] = content.call("loadouts_for", cfg)
	var sim: RefCounted = (load(MATCH_SIM) as GDScript).new()
	sim.call("setup", cfg, loadouts, content.call("arena", cfg.arena))
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var inputs := PackedInt32Array()
	inputs.resize(cfg.players.size())
	for tick in SIM_TICKS:
		if tick % 6 == 0:
			for slot in inputs.size():
				inputs[slot] = random.randi() & C.IN_MASK
		sim.call("step", inputs)
	return int(sim.call("checksum"))


func _check_webrtc() -> void:
	# Without the native library this class still exists but cannot open a connection.
	if not _check(ClassDB.class_exists("WebRTCLibPeerConnection"), "the WebRTC library is loaded"):
		return
	var peer := WebRTCPeerConnection.new()
	_check(peer.initialize({}) == OK, "a WebRTC connection can be created")
	_check(peer.create_data_channel("smoke", {"negotiated": true, "id": 1}) != null, "a WebRTC data channel can be created")
	peer.close()
