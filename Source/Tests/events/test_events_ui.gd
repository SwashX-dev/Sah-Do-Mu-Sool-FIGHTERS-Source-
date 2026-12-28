extends SceneTree

const Founders := preload("res://Scripts/meta/founders.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Harness := preload("res://Tests/meta/harness.gd")
var t := Harness.new()


func _initialize() -> void:
	run.call_deferred()


func _fits(node: Node, bounds: Rect2) -> bool:
	var fits := true
	for child in node.get_children():
		if child is Control and child.visible:
			if (child is Label or child is Button) and not bounds.encloses(child.get_global_rect()):
				print("Overflow ", child.text, " ", child.get_global_rect())
				fits = false
			if not _fits(child, bounds):
				fits = false
	return fits


func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "Temporary profile required")
		t.finish(self)
		return
	var scene := load("res://UI/Screens/events.tscn") as PackedScene
	var link := load("res://UI/Screens/events_link.gd") as GDScript
	var settings := root.get_node("Settings")
	var save := root.get_node("Save")
	var dir := Files.base() + "events_ui/"
	var host := Control.new()
	host.size = Vector2(1920, 1080)
	root.add_child(host)
	for reduced in [false, true]:
		settings.set_value("ui_text_scale", 1.5 if reduced else 1.0)
		settings.set_value("reduce_motion", reduced)
		save.dir = dir
		save.load_profile()
		Founders.test_response = []
		await Founders.refresh(true)
		var screen := scene.instantiate()
		host.add_child(screen)
		screen.enter({})
		await process_frame
		await process_frame
		t.check(screen._action.text == "Check again" and not screen._action.disabled, "Offline retry")
		Founders.test_response = [0, 200, PackedStringArray(["Date: Tue, 29 Dec 2026 12:34:56 GMT"]),
			'{"tag_name":"v2.1.0","published_at":"2026-12-28T18:23:47Z","draft":false,"prerelease":false}'.to_utf8_buffer()]
		screen._action.pressed.emit()
		await process_frame
		await process_frame
		t.check(screen._action.text == "Claim all" and screen.first_focus() == screen._action, "Retry never auto-claims")
		t.check(_fits(screen, host.get_global_rect()), "Visible event labels and controls")
		for compact in [true, false]:
			var button: Button = link.make(compact)
			host.add_child(button)
			await process_frame
			t.check(button.text.contains("OG") and button.text.contains("d ") and button.get_combined_minimum_size().x <= (212 if compact else 320),
				"Countdown fits " + str(button.get_combined_minimum_size()))
			button.queue_free()
		screen._action.pressed.emit()
		t.check(screen._action.disabled and screen.first_focus() == screen._preview and Founders.status().claimed, "Claim confirmed and focus moves")
		t.check((screen._medal._burst < 0) == reduced, "Motion preference respected")
		if not reduced:
			await create_timer(2.3).timeout
		await process_frame
		t.check(screen._amount.text == "50,000" and screen._action.text == "Claimed", "Final reward state")
		t.check(_fits(screen, host.get_global_rect()), "Claimed state fits")
		screen.leave()
		screen.queue_free()
		await process_frame
		Files.remove_dir(dir)
	host.queue_free()
	# Release the menu stream and finish the last reward cue before teardown.
	root.get_node("AudioDirector").stop_music(0.0)
	await create_timer(2.4).timeout
	Files.cleanup()
	t.finish(self)
