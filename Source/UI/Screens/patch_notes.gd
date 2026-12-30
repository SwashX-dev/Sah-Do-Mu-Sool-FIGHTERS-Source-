extends "res://UI/widgets/screen.gd"
## Releases are bundled newest first. The updater supplies the publisher's full
## announcement separately, so a network error never replaces the local notes.

const CATALOG := "res://Data/patch_notes.json"
const Files := preload("res://Scripts/meta/user_files.gd")
const Feed := preload("res://Scripts/update/release_feed.gd")
const EventsLink := preload("res://UI/Screens/events_link.gd")
const CommunityLink := preload("res://UI/widgets/community_link.gd")
const SECTIONS := {
	"welcome": "For the Sah Do Mu Sul community",
	"training": "Your first class to black belt",
	"accessibility": "Controls and accessibility",
	"beyond": "Story Mode   /   Chapters 7–12",
	"partners": "Online co-op and invitations",
	"creator": "Custom Base",
	"endless": "Endless Dojo",
	"arenas": "Arenas and voting",
	"platforms": "Installation and updates",
	"story": "Story Mode   /   Chapters 4–6",
	"event": "OG Founders Event",
	"minigames": "Four new minigames",
	"new_characters": "New characters",
	"new_features": "New features",
	"balance_changes": "Balance changes",
	"rewards": "Grandmaster Trial & achievements",
	"community": "Gifts, codes & community",
	"bug_fixes": "Bug fixes",
	"performance": "Performance",
	"known_issues": "Known issues",
}

static var _shown_this_session := ""
var _cache := ConfigFile.new()
var _releases: Array[Dictionary] = []
var _versions: VBoxContainer
var _art: TextureRect
var _heading: Label
var _date: Label
var _notes: VBoxContainer
var _scroll: ScrollContainer
var _sections: Array[Control] = []
var _selected := -1
var _full := false
var _online_version := ""


static func _cache_path() -> String:
	return Files.base().path_join("patch_notes.cfg") if Files.is_temporary() else "user://patch_notes.cfg"


static func _catalog() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if not FileAccess.file_exists(CATALOG):
		return entries
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not data is Dictionary or data.get("schema") != 1 or not data.get("releases") is Array:
		return entries
	for entry: Variant in data.releases:
		if entry is Dictionary and not Feed.parse_version(str(entry.get("version", ""))).is_empty():
			entries.append(entry)
	return entries


## The menu can call this on entry. Only an installed, published release can
## trigger the first-launch screen, and opening it manually counts as reading it.
static func should_show() -> bool:
	var version := Content.game_version().trim_prefix("v")
	if version == _shown_this_session:
		return false
	var cache := ConfigFile.new()
	cache.load(_cache_path())
	if cache.has_section_key("seen", version):
		return false
	for entry in _catalog():
		if entry.version == version and entry.get("published", false):
			return true
	return false


static func show_if_needed() -> void:
	if App.current == &"menu" and not App.get_meta(&"hold_boot", false) and should_show():
		App.goto(&"patch_notes")


func _ready() -> void:
	bg = &"dim"
	var bar := header("Patch Notes")
	var event := EventsLink.make()
	var community := CommunityLink.make()
	for link: Button in [event, community]:
		link.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_child(link)
	var row := T.hbox(40)
	body().add_child(row)
	var left := T.vbox(12)
	left.custom_minimum_size.x = 672
	row.add_child(left)
	_art = TextureRect.new()
	_art.custom_minimum_size = Vector2(672, 378)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_art)
	var archive := T.hbox()
	archive.add_child(T.label("Release archive", &"h3"))
	var belt := Belt.make(0, 0.88)
	belt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	belt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	archive.add_child(belt)
	left.add_child(archive)
	_versions = T.vbox(10)
	left.add_child(T.scroll(_versions))
	var right := T.vbox(12)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK_2, 0.88), 32, 24))
	row.add_child(panel)
	panel.add_child(right)
	var imprint := T.hbox()
	imprint.add_child(T.label("SAH DO MU SOOL: FIGHTERS", &"small", T.PAPER_DIM))
	imprint.add_child(T.grow())
	_date = T.label("", &"small", T.PAPER_DIM)
	imprint.add_child(_date)
	right.add_child(imprint)
	_heading = T.paragraph("", 0, &"h1", T.PAPER)
	right.add_child(_heading)
	var rule := ColorRect.new()
	rule.color = T.RED
	rule.custom_minimum_size.y = 4
	right.add_child(rule)
	_notes = T.vbox(12)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override(&"margin_right", 28)
	pad.add_child(_notes)
	_scroll = T.scroll(pad)
	_scroll.focus_mode = Control.FOCUS_ALL
	_scroll.accessibility_name = "Release notes"
	right.add_child(_scroll)
	# Keep vertical navigation in the article. Either direction reaches the links.
	_scroll.focus_neighbor_top = NodePath(".")
	_scroll.focus_neighbor_bottom = NodePath(".")
	_scroll.focus_neighbor_left = _scroll.get_path_to(event)
	_scroll.focus_neighbor_right = _scroll.get_path_to(community)
	for link: Button in [event, community]:
		link.focus_neighbor_bottom = link.get_path_to(_scroll)


func enter(args: Dictionary) -> void:
	_selected = -1
	_online_version = ""
	for child in _versions.get_children():
		_versions.remove_child(child)
		child.queue_free()
	_cache.load(_cache_path())
	_releases = _catalog()
	var installed := Content.game_version().trim_prefix("v")
	var requested := str(args.get("version", installed)).trim_prefix("v")
	var start := -1
	for i in _releases.size():
		var entry := _releases[i]
		var version := str(entry.version)
		var caption := str(entry.get("display_version", version))
		caption += "    /    " + str(entry.get("name", "Update"))
		if not entry.get("published", false):
			caption += "   /   In development"
		else:
			if start < 0:
				start = i
			if version == installed:
				caption += "   /   Installed"
		if requested in [version, entry.get("display_version", version)]:
			start = i
		_add_button(caption, i)
	if _cache.has_section("announcements"):
		for version in _cache.get_section_keys("announcements"):
			_include_announcement(version)
	if not Updater.state_changed.is_connected(_on_update):
		Updater.state_changed.connect(_on_update)
	_on_update(Updater.state)
	if _releases.is_empty():
		_heading.text = "Patch notes unavailable"
		footer([[&"ui_cancel", "Back", App.back]])
		return
	_select(maxi(0, start))


func _add_button(caption: String, index: int) -> void:
	var button := Btn.make(caption, &"secondary", _select.bind(index))
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_size_override(&"font_size", mini(36, T.fs(&"button")))
	button.tooltip_text = caption
	_versions.add_child(button)


## A newer release may have arrived since this copy was packaged.
func _include_announcement(version: String) -> void:
	if Feed.parse_version(version).is_empty():
		return
	for entry in _releases:
		if entry.version == version:
			return
	_add_button(version, _releases.size())
	_releases.append({
		"version": version, "name": "Release announcement", "published": true,
		"artwork": "res://Assets/UI/title_bg.webp", "announcement_only": true,
	})


func leave() -> void:
	if Updater.state_changed.is_connected(_on_update):
		Updater.state_changed.disconnect(_on_update)


func first_focus() -> Control:
	return _scroll


func _on_update(state: int) -> void:
	if state not in [Updater.S.UP_TO_DATE, Updater.S.AVAILABLE, Updater.S.READY]:
		return
	var version := str(Updater.latest.get("version", ""))
	var announcement := str(Updater.latest.get("notes", "")).strip_edges()
	if Feed.parse_version(version).is_empty() or announcement.is_empty():
		return
	_online_version = version
	if _cache.get_value("announcements", version, "") != announcement:
		_cache.set_value("announcements", version, announcement)
		_cache.save(_cache_path())
	var was_empty := _releases.is_empty()
	_include_announcement(version)
	if was_empty:
		_select(0)
	elif _selected >= 0 and _releases[_selected].version == version:
		if _full:
			_render()
		else:
			_prompts()


func _select(index: int) -> void:
	if index == _selected:
		return
	if _selected >= 0:
		_versions.get_child(_selected).call(&"set_kind", &"secondary")
	_selected = index
	var entry := _releases[index]
	_full = entry.get("announcement_only", false)
	_versions.get_child(index).call(&"set_kind", &"primary")
	var list_scroll := _versions.get_parent() as ScrollContainer
	list_scroll.ensure_control_visible.call_deferred(_versions.get_child(index))
	var version := str(entry.version)
	var title := str(entry.get("name", "Update"))
	_heading.text = "%s — %s" % [entry.get("display_version", version), title]
	var status := str(entry.get("release_date", "")) if entry.get("published", false) else "In development"
	if _full:
		status = "Online notes" if version == _online_version else "Saved notes"
	_date.text = status
	_art.texture = T.art(str(entry.get("artwork", "")))
	if _art.texture == null:
		_art.texture = T.ui_art("title_bg.webp")
	_render()
	if entry.get("published", false) and version == Content.game_version().trim_prefix("v"):
		_shown_this_session = version
		if _cache.has_section_key("seen", version):
			return
		_cache.set_value("seen", version, true)
		_cache.save(_cache_path())


func _render() -> void:
	_sections.clear()
	for child in _notes.get_children():
		_notes.remove_child(child)
		child.queue_free()
	var entry := _releases[_selected]
	if _full:
		var announcement := str(_cache.get_value("announcements", entry.version, ""))
		_notes.add_child(T.paragraph(announcement.replace("**", ""), 0))
	else:
		for key: String in SECTIONS:
			var lines: Variant = entry.get(key, [])
			if not lines is Array or lines.is_empty():
				continue
			if not _sections.is_empty():
				_notes.add_child(T.spacer(0, 8))
			var row := T.hbox()
			var number := T.label("%02d" % [_sections.size() + 1], &"label")
			number.add_theme_stylebox_override(&"normal", T.flat(T.RED_DEEP, 12, 3))
			number.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(number)
			var title := T.paragraph(SECTIONS[key], 0, &"h3", T.PAPER)
			title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(title)
			_notes.add_child(row)
			_sections.append(row)
			for line: Variant in lines:
				_notes.add_child(T.paragraph(str(line), 0))
	_scroll.scroll_vertical = 0
	_prompts()


func _has_announcement() -> bool:
	if _selected < 0 or _releases[_selected].get("announcement_only", false):
		return false
	return _cache.has_section_key("announcements", _releases[_selected].version)


func _prompts() -> void:
	var items := [[&"nav", "Scroll / links"]]
	if _sections.size() > 1:
		items.append([&"menu_extra", "Next section", _next_section])
	items.append([&"menu_tab_prev", "Previous", _step.bind(-1)])
	items.append([&"menu_tab_next", "Next", _step.bind(1)])
	if _has_announcement():
		var source := "Online notes" if _online_version == _releases[_selected].version else "Saved notes"
		items.append([&"menu_alt", "Summary" if _full else source, _toggle])
	items.append([&"ui_cancel", "Back", App.back])
	footer(items)


func _toggle() -> void:
	if _has_announcement():
		_full = not _full
		_render()


func _step(direction: int) -> void:
	if _releases.size() > 1:
		_select(posmod(_selected + direction, _releases.size()))
		_scroll.grab_focus()
		AudioDirector.play_ui(&"move")


func _next_section() -> void:
	_scroll.grab_focus()
	var bar := _scroll.get_v_scroll_bar()
	# At the bottom, the last section may be too short to align to the top.
	if bar.value + bar.page < bar.max_value - 1:
		for section in _sections:
			if section.position.y > bar.value + 1:
				_scroll.scroll_vertical = roundi(section.position.y)
				return
	_scroll.scroll_vertical = 0


func _unhandled_input(event: InputEvent) -> void:
	if App.is_blocked() or event.is_echo():
		return
	if event.is_action_pressed(&"menu_tab_prev"):
		_step(-1)
	elif event.is_action_pressed(&"menu_tab_next"):
		_step(1)
	elif event.is_action_pressed(&"menu_extra") and _sections.size() > 1:
		_next_section()
	elif event.is_action_pressed(&"menu_alt") and _has_announcement():
		_toggle()
	else:
		return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not App.is_blocked() and _scroll.has_focus():
		var axis := Input.get_axis(&"ui_up", &"ui_down")
		if absf(axis) > 0.1:
			_scroll.scroll_vertical += roundi(axis * 900.0 * delta)
