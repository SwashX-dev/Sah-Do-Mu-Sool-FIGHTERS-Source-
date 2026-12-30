extends "res://UI/widgets/screen.gd"
## Software and fonts with their full licence texts.

const LICENSE_DIR := "res://Licenses/"
## [title, note, files]
const ITEMS: Array = [
	["Sah Do Mu Sool: FIGHTERS", "The game", ["res://Licenses/game.txt"]],
	["Godot Engine", "Game engine", ["res://Licenses/godot.txt"]],
	["webrtc-native", "Peer-to-peer connections", ["res://Licenses/webrtc_webrtc-native.txt"]],
	["libdatachannel", "WebRTC data channels", ["res://Licenses/webrtc_libdatachannel.txt"]],
	["libjuice", "Connection setup", ["res://Licenses/webrtc_libjuice.txt"]],
	["usrsctp", "Data transport", ["res://Licenses/webrtc_usrsctp.txt"]],
	["libsrtp", "Secure transport", ["res://Licenses/webrtc_libsrtp.txt"]],
	["Mbed TLS", "Encryption", ["res://Licenses/webrtc_mbedtls.txt"]],
	["plog", "Logging", ["res://Licenses/webrtc_plog.txt"]],
	["Anton", "Font", ["res://Assets/Fonts/OFL-Anton.txt"]],
	["Barlow, Barlow Condensed", "Fonts", ["res://Assets/Fonts/OFL-Barlow.txt"]],
	["Black Han Sans", "Font", ["res://Assets/Fonts/OFL-BlackHanSans.txt"]],
	["Gothic A1", "Font", ["res://Assets/Fonts/OFL-GothicA1.txt"]],
]

var _list: VBoxContainer
var _title: Label
var _text: Label
var _scroll: ScrollContainer


func _ready() -> void:
	bg = &"dim"
	header("Credits").add_child(preload("res://UI/widgets/community_link.gd").make())
	var row := T.hbox(80)
	body().add_child(row)
	_list = T.vbox(0)
	_list.custom_minimum_size.x = 620
	var sc := T.scroll(_list)
	sc.size_flags_horizontal = Control.SIZE_FILL
	sc.custom_minimum_size.x = 640
	row.add_child(sc)
	var tribute := Btn.make("Community dedication", &"primary", func() -> void:
		App.goto(&"dedication", {"replay": true}))
	_list.add_child(tribute)
	for i in ITEMS.size():
		var r: Control = (load("res://UI/widgets/action_row.gd") as GDScript).new()
		r.set(&"label_text", ITEMS[i][0])
		r.set(&"value_text", ITEMS[i][1])
		r.set(&"value_width", 280.0)
		r.focus_entered.connect(_show.bind(i))
		r.connect(&"pressed", func() -> void: _scroll.grab_focus())
		_list.add_child(r)
	var right := T.vbox(20)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	_title = T.label("", &"h2")
	right.add_child(_title)
	_text = T.label("", &"small", T.PAPER_DIM)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scroll = T.scroll(_text)
	_scroll.focus_mode = Control.FOCUS_ALL
	right.add_child(_scroll)
	footer([[&"nav", "Move"], [&"ui_accept", "Read license"], [&"ui_cancel", "Back", App.back]])
	_show(0)


func first_focus() -> Control:
	return _list.get_child(0) as Control


func handle_back() -> bool:
	if _scroll.has_focus():
		first_focus().grab_focus()
		AudioDirector.play_ui(&"back")
		return true
	return false


func _show(i: int) -> void:
	_title.text = String(ITEMS[i][0])
	var out := ""
	for f: String in ITEMS[i][2]:
		if FileAccess.file_exists(f):
			out += FileAccess.get_file_as_string(f).strip_edges() + "\n\n"
	if out == "":
		out = "The license text is included in the Licenses folder of the game."
	# Licence files use hard line breaks. Join the lines of a paragraph so the text wraps cleanly.
	var paragraphs := PackedStringArray()
	for p in out.replace("\r", "").split("\n\n", false):
		paragraphs.append(" ".join(p.split("\n", false)) if not p.contains("\n  ") else p)
	_text.text = "\n\n".join(paragraphs)
	_scroll.scroll_vertical = 0


func _process(delta: float) -> void:
	if _scroll.has_focus():
		var v := Input.get_axis(&"ui_up", &"ui_down")
		if absf(v) > 0.1:
			_scroll.scroll_vertical += int(v * 900.0 * delta)
