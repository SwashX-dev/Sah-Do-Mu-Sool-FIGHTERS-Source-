extends SceneTree
## Loads every UI-SELECT script once. Fast check for parse errors.

const DIRS: Array = ["res://UI/Screens", "res://UI/hud", "res://UI/widgets"]
const MINE: Array = ["select", "crates", "collection", "results", "stats", "hud", "stars", "rarity"]


func _initialize() -> void:
	await process_frame
	var bad := 0
	var total := 0
	for d: String in DIRS:
		for f in DirAccess.get_files_at(d):
			if not f.ends_with(".gd") or not MINE.any(func(p: String) -> bool: return f.begins_with(p)):
				continue
			total += 1
			var s := load(d + "/" + f) as GDScript
			if s == null or not s.can_instantiate():
				bad += 1
				print("FAIL ", d, "/", f)
	print("%s %d scripts load, %d fail" % ["PASS" if bad == 0 else "FAIL", total - bad, bad])
	quit(1 if bad > 0 else 0)
