extends SceneTree
## Settings > Controls and Buttons with a simulated controller. Never polls or vibrates hardware.
const Harness = preload("res://Tests/meta/harness.gd")

var t := Harness.new()
var app: Node
var controls: Node
# Loaded once the autoloads exist, because both scripts use Controls by name.
var binding_row: GDScript
var controller_test: GDScript


func _initialize() -> void:
	run.call_deferred()


func key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code as Key
	e.keycode = code as Key
	e.pressed = true
	return e


func settle() -> void:
	for frame: int in 400:
		await process_frame
		if not bool(app.get("_busy")):
			break
	await process_frame


func row(action: String) -> Control:
	for child: Node in app.get("screen")._box.get_children():
		if child.get_script() == binding_row and child.action == action:
			return child
	return null


func has_row(text: String) -> bool:
	for child: Node in app.get("screen")._box.get_children():
		if str(child.get("label_text")) == text:
			return true
	return false


## Starts a capture, moves its clock past the held-button guard and delivers one key.
func capture(r: Control, e: InputEvent) -> void:
	r._activate()
	r._since -= 1000
	r._input(e)


func run() -> void:
	await process_frame
	app = root.get_node("/root/App")
	controls = root.get_node("/root/Controls")
	binding_row = load("res://UI/widgets/binding_row.gd")
	controller_test = load("res://UI/widgets/controller_test.gd")
	root.get_node("/root/Settings").call("set_value", "master_volume", 0.0)
	controls.add_pad(80, "Xbox Controller", "settings-guid")
	app.goto(&"menu")
	await settle()
	app.goto(&"settings", {"tab": "controls"})
	await settle()
	var screen: Control = app.get("screen")
	t.check(app.get("current") == &"settings" and screen._section == 2, "settings open on the Controls tab")

	screen._testing = true
	screen._show(2)
	var found := false
	for child: Node in screen._box.get_children():
		found = found or child.get_script() == controller_test
	t.check(found and has_row("Active profile"), "controller test shows the simulated controller and its profile")
	t.check(not has_row("Delete this profile"), "the default profile has no delete row")
	app.back()
	await settle()
	t.check(app.get("current") == &"settings" and not screen._testing and has_row("Controller test & profiles"), "Back leaves the controller test, not the settings")

	var id: String = controls.create_pad_profile("Mine")
	controls.set_pad_profile(80, id)
	screen = app.get("screen")
	if screen.get("_testing") != null:
		screen._testing = true
		screen._show(2)
		t.check(has_row("Delete this profile"), "a saved profile can be deleted from the controller test")
		screen._testing = false

		for profile: String in controls.profiles():
			screen._profile = profile
			screen._show(3)
			var rows := 0
			for child: Node in screen._box.get_children():
				rows += int(child.get_script() == binding_row)
			t.check(rows == controls.ACTIONS.size(), "%s lists all %d actions" % [profile, controls.ACTIONS.size()])

		screen._profile = "kb_solo"
		screen._show(3)
		capture(row("menu_cancel"), key(KEY_BACKSPACE))
		t.check(controls.glyph("kb_solo", "menu_cancel") == "Backspace", "menu cancellation can move to another key")
		capture(row("menu_cancel"), key(KEY_ESCAPE))
		t.check(controls.glyph("kb_solo", "menu_cancel") == "Esc", "and back to Esc without resetting the layout (%s, %s)" % [controls.glyph("kb_solo", "menu_cancel"), screen._hint.text])
		capture(row("jump"), key(KEY_ESCAPE))
		t.check(not row("jump").listening() and controls.glyph("kb_solo", "jump") == "Space", "Esc cancels other captures")
		screen._profile = "pad"
		screen._show(3)
		capture(row("pause"), key(KEY_ESCAPE))
		t.check(not row("pause").listening(), "Esc cancels capturing the controller's pause button")
		row("pause")._stop()
		screen._profile = "kb1"
		screen._show(3)
		capture(row("light"), key(KEY_COMMA))
		t.check(screen._hint.text.contains("Keyboard right"), "a key shared by both keyboard players is reported")
	controls.reset_bindings("")
	controls.remove_pad(80)
	app.goto(&"menu")
	await settle()
	t.finish(self)
