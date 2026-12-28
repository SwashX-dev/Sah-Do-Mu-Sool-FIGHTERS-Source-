extends "res://UI/widgets/action_row.gd"
## The pause row owns the director connection. Freeing a settings tab also
## disconnects its listener, including when settings are embedded in a match.

const Cycler := preload("res://UI/widgets/cycler.gd")
const Action := preload("res://UI/widgets/action_row.gd")
const Catalog := preload("res://Audio/music_catalog.gd")
const MODES := [[&"auto", "Automatic"], [&"repeat", "Repeat track"], [&"playlist", "Play in order"], [&"shuffle", "Shuffle"]]

var _mode: Control
var _track: Control


static func populate(box: VBoxContainer) -> void:
	var rows := (load("res://Audio/music_controls.gd") as GDScript).new() as Control
	rows.call("_build", box)


static func _add_row(box: VBoxContainer, row: Control, title: String, help: String) -> void:
	row.set_meta(&"title", title)
	row.set_meta(&"hint", help)
	box.add_child(row)


func _build(box: VBoxContainer) -> void:
	var entries: Array = []
	for id: StringName in AudioDirector.music_tracks():
		entries.append([id, Catalog.TITLES[id]])
	_mode = Cycler.make("Soundtrack", MODES, AudioDirector.music_mode, AudioDirector.set_music_mode)
	_add_row(box, _mode, "Soundtrack", "Automatic follows the action. Repeat holds one track. Play in order and Shuffle change tracks after each loop. Your choice lasts for this session.")
	_track = Cycler.make("Now playing", entries, AudioDirector.current_music(), AudioDirector.select_music)
	_add_row(box, _track, "Now playing", "Choose a track to hear it. Picking one in Automatic switches to Repeat track. Choose Automatic again to follow the game.")
	label_text = "Playback"
	pressed.connect(AudioDirector.toggle_music_pause)
	_add_row(box, self, "Playback", "Pause or resume just the music. Sound effects and voices keep playing.")
	for step: int in [-1, 1]:
		var button := Action.new()
		var title := "Previous track" if step < 0 else "Next track"
		button.label_text = title
		button.pressed.connect(AudioDirector.skip_music.bind(step))
		_add_row(box, button, title, "Step through the soundtrack. Shuffle remembers what you played. Stepping from Automatic starts the playlist.")
	AudioDirector.music_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	_mode.call("select", AudioDirector.music_mode)
	_track.call("select", AudioDirector.current_music())
	value_text = "Resume" if AudioDirector.music_paused else "Pause"
	queue_redraw()
