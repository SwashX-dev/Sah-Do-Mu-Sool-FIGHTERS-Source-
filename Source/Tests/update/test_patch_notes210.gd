extends SceneTree
## Exercise the shipped screen with a temporary profile and synthetic release data.
## Do not activate the external invitation.

const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const T := preload("res://UI/theme/ui_theme.gd")
var t := Harness.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary() or DisplayServer.get_name() != "headless":
		t.check(false, "use an isolated headless run")
		t.finish(self)
		return
	var found: GDScript = load("res://Scripts/meta/founders.gd")
	var release := {"tag_name": "v2.1.0", "draft": false, "prerelease": false, "published_at": "2026-01-01T00:00:00Z"}
	found.test_response = [HTTPRequest.RESULT_SUCCESS, 200,
		PackedStringArray(["Date: Fri, 02 Jan 2026 12:00:00 GMT"]), JSON.stringify(release).to_utf8_buffer()]
	var notes: GDScript = load("res://UI/Screens/patch_notes.gd")
	var catalog: Array = notes._catalog()
	t.check(catalog.size() >= 8 and catalog[0].version == "2.2.1" and catalog[0].published, "2.2.1 leads the published archive")
	t.check(notes.should_show(), "unread installed version appears on first launch")
	var settings := root.get_node("Settings")
	var updater := root.get_node("Updater")
	# A headless window can be smaller than the 1920 x 1080 design canvas.
	var canvas := Control.new()
	canvas.size = Vector2(1920, 1080)
	root.add_child(canvas)
	for scale: float in [1.0, 1.5, 0.8]:
		settings.call("set_value", "ui_text_scale", scale)
		var screen: Variant = load("res://UI/Screens/patch_notes.tscn").instantiate()
		screen.theme = T.theme()
		canvas.add_child(screen)
		screen.enter({"version": "v2.1"})
		screen.first_focus().grab_focus()
		await process_frame
		await process_frame
		t.check(screen._heading.text == "2.1 — RIVALS & LEGACY", "display version opens the official update")
		t.check(screen._art.texture != null and screen._art.texture.resource_path == catalog[2].artwork, "featured painting loaded")
		var event: Button = screen._scroll.get_node(screen._scroll.focus_neighbor_left)
		var discord: Button = screen._scroll.get_node(screen._scroll.focus_neighbor_right)
		t.check(event.text.contains("5d ") and event.pressed.has_connections(), "shared event countdown and route")
		t.check(discord.text.to_lower().contains("discord") and discord.icon != null and discord.pressed.has_connections(), "optional Discord action with icon")
		t.check(discord.get_global_rect().end.x <= 1920 and event.get_global_rect().end.x <= discord.global_position.x, "header actions fit at scale " + str(scale))
		var article: ScrollContainer = screen._scroll
		var bounds := article.get_global_rect()
		t.check(article.size.y > 250 and bounds.end.y <= 960 and bounds.end.x <= 1810, "reading area stays within margins " + str(bounds))
		t.check(article.get_global_rect().position.x > screen._art.get_global_rect().end.x, "painting and copy remain separate")
		_arrow(KEY_LEFT)
		t.check(event.has_focus(), "left reaches the event")
		_arrow(KEY_RIGHT)
		t.check(discord.has_focus(), "right reaches the invitation without opening it")
		_arrow(KEY_DOWN)
		t.check(article.has_focus(), "down returns to the notes")
		var copy := ""
		for child in screen._notes.get_children():
			if child is Label:
				copy += child.text + " "
		for term in ["45 missions", "seven days", "Holy Spin Kick", "Heavenfall", "Mason", "Nolan", "Owen", "Anne Marie", "Natalie", "Grandmaster", "achievement", "Staff Frenzy", "gold", "promotional codes", "sleeveless", "Discord"]:
			t.check(copy.contains(term), "article includes " + term)
		screen._next_section()
		t.check(article.scroll_vertical > 0 and article.scroll_vertical == roundi(screen._sections[1].position.y), "section jump aligns to heading")
		article.scroll_vertical = 100000
		screen._next_section()
		t.check(article.scroll_vertical == 0, "jump at end returns to top")
		screen._step(1)
		t.check(screen._selected == 3 and screen._heading.text.contains("The Legacy Update"), "archive navigation retains 2.0")
		screen._step(-1)
		updater.latest = {"version": "2.1.0", "notes": "**Synthetic announcement**"}
		screen._on_update(updater.S.UP_TO_DATE)
		await process_frame
		t.check(screen.prompts.get_global_rect().end.x <= 1920, "all prompts fit with announcement at scale " + str(scale))
		screen._toggle()
		t.check(screen._full and screen._notes.get_child(0).text == "Synthetic announcement", "shows separate announcement")
		screen._toggle()
		t.check(not screen._full and screen._sections.size() >= 8, "returns to local summary")
		screen._step(-1)
		await process_frame
		t.check(screen._heading.text == "2.2 — BEYOND THE DOJO" and screen._art.texture.resource_path == catalog[1].artwork,
			"new campaign artwork and title")
		t.check(screen._sections.size() >= 7, "2.2 includes campaign, co-op, creator, endless, maps, platform and menu notes")
		screen._step(-1)
		await process_frame
		t.check(screen._heading.text == "2.2.1 — COMMUNITY POLISH (1/3)" and screen._sections.size() >= 3,
			"current community release can be read from the archive")
		screen.leave()
		screen.queue_free()
		await process_frame
		updater.latest = {}
	settings.call("set_value", "ui_text_scale", 1.0)
	notes._shown_this_session = ""
	t.check(not notes.should_show(), "reading the installed release persists across sessions")
	canvas.queue_free()
	# Let the archive navigation sound finish on the dummy audio driver.
	await create_timer(0.6).timeout
	t.finish(self)


func _arrow(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		root.push_input(event)
