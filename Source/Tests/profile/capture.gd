extends SceneTree
## Integration runner only. All screenshots use synthetic, throwaway data.
const Files := preload("res://Scripts/meta/user_files.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
var folder := ""
var failed := false


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if not Files.is_temporary() or args.is_empty() or DisplayServer.get_name() == "headless":
		quit(1)
		return
	folder = args[0]
	DirAccess.make_dir_recursive_absolute(folder)
	var save := root.get_node("Save")
	var app := root.get_node("App")
	save.profile.username = "Morning Crane"
	await app.goto(&"profile")
	await _snap("starter")
	for group: String in ["og", "solo", "legend_of_the_dojo", "the_original_rival", "last_second"]:
		if not Exclusive.grant(Exclusive.items_for(group)):
			quit(1)
			return
	save.profile["minigames"] = {"wins": 12}
	save.profile.stats.total.merge({"matches": 156, "wins": 93}, true)
	save.profile.stats.chars = {"noel":{"matches": 156}}
	save.profile["mastery"] = {"xp":{"noel": 2800}}
	save.profile["achievements"] = {"unlocked":{"solo":1, "coop":2, "last_second":3, "the_original_rival":4}}
	save.profile["showcase"] = {"pins":["solo", "last_second", "the_original_rival"]}
	save.profile["founders_claimed_at"] = 123
	save.profile.gear = {"noel":{"outfit":"og", "frame":"og", "title":"og", "badge":"og", "banner":"original_player", "nameplate":"og", "skin":"og"}}
	await app.goto(&"profile")
	await _snap("founder")
	app.screen._open_picker()
	await _snap("pins")
	app.screen.handle_back()
	app.screen._toggle_view()
	await _snap("private_stats")
	save.profile.gear.noel = {"outfit":"grandmaster_slayer", "frame":"heartbeat", "title":"legend", "icon":"broken_cane", "banner":"rivalry", "badge":"grandmaster"}
	await app.goto(&"profile")
	await _snap("trial")
	quit(1 if failed else 0)


func _snap(id: String) -> void:
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := folder.path_join("profile_" + id + ".png")
	if root.get_texture().get_image().save_png(path) != OK:
		failed = true
