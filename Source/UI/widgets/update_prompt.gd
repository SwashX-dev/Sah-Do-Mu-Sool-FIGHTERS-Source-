extends "res://UI/widgets/modal.gd"
## Update dialog: version, size, download progress, then install and restart.
## `await UpdatePrompt.open()` returns when the player chose Later or the update cannot continue.

const Bar := preload("res://UI/widgets/progress_bar.gd")

var _bar: Bar
var _info: Label
var _go: Button
var _later: Button


static func open() -> void:
	var d: Control = (load("res://UI/widgets/update_prompt.gd") as GDScript).new()
	d.call(&"build")
	App.push_modal(d)
	AudioDirector.play_ui(&"update_ready")
	await Signal(d, &"answered")
	App.close_modal(d)


## True when online play needs this update first.
static func required_for_online() -> bool:
	return not Updater.latest.is_empty() and Updater.get(&"mandatory") == true


static func size_text(bytes: int) -> String:
	return "%.1f MB" % (bytes / 1048576.0) if bytes > 0 else ""


func build() -> void:
	var l: Dictionary = Updater.latest
	var version := String(l.get("version", "")).trim_prefix("v")
	var text := "You have version %s." % Content.game_version()
	var heading := String(l.get("notes", "")).get_slice("\n", 0).strip_edges()
	if heading.length() > 0 and heading.length() <= 64:
		text = heading + "\n" + text
	if required_for_online():
		text += " Online play needs this update. You can still play offline without it."
	if OS.has_feature("android"):
		setup("Version %s" % version, "Android build %d" % int(l.get("version_code", 0)), [], 1020)
		var notes := ScrollContainer.new()
		notes.custom_minimum_size.y = 210
		notes.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		notes.add_child(T.paragraph(String(l.get("notes", "")), 980))
		content.add_child(notes)
	else:
		setup("Version %s is available" % version if version != "" else "An update is available", text, [], 800)
	_info = T.label("", &"small", T.PAPER_DIM)
	var size := size_text(int(l.get("size", 0)))
	_info.text = "Download size: " + size if size != "" else ""
	content.add_child(_info)
	_bar = Bar.new()
	_bar.visible = false
	content.add_child(_bar)
	_go = Btn.make("Update now", &"primary", _advance)
	_later = Btn.make("Later", &"secondary", _on_later)
	buttons.add_child(_go)
	buttons.add_child(_later)
	_first = _go
	Updater.state_changed.connect(_on_state)
	Updater.progress.connect(_on_progress)
	_on_state(Updater.state)


func _on_later() -> void:
	if Updater.state == Updater.S.AVAILABLE:
		Updater.skip()
	_answer(false)


func cancel() -> void:
	if Updater.state != Updater.S.INSTALLING:
		_on_later()


func _advance() -> void:
	match Updater.state:
		Updater.S.READY: Updater.install_and_restart()
		_: Updater.download()


func _on_progress(done: int, total: int) -> void:
	_bar.visible = true
	_bar.value = float(done) / total if total > 0 else -1.0
	_info.text = "%s of %s" % [size_text(done) if done > 0 else "0.0 MB", size_text(total)] if total > 0 else size_text(done)


func _on_state(s: int) -> void:
	if _go == null:
		return
	match s:
		Updater.S.DOWNLOADING:
			_go.text = "Downloading"
			_go.disabled = true
			_later.text = "Continue in background"
			_bar.visible = true
			_first = _later
			if is_inside_tree():
				_later.grab_focus()
		Updater.S.READY:
			_bar.visible = true
			_bar.value = 1.0
			_info.text = "Ready to install. The game restarts when it is done."
			_go.text = "Install and restart"
			if OS.has_feature("android"):
				_go.text = "Install"
				_info.text = Updater.error if not Updater.error.is_empty() else "APK verified. Android will ask you to confirm."
			_go.disabled = false
			_later.disabled = false
			_later.text = "Later"
			AudioDirector.play_ui(&"update_ready")
			if is_inside_tree():
				_go.grab_focus()
		Updater.S.INSTALLING:
			_info.text = "Installing"
			_go.disabled = true
			_later.disabled = true
			_bar.value = -1.0
		Updater.S.FAILED:
			_bar.visible = false
			_info.text = "The update failed. %s" % Updater.error
			_go.text = "Try again"
			_go.disabled = false
			_later.disabled = false
			_later.text = "Later"
	if is_inside_tree():
		_info.reset_size()
