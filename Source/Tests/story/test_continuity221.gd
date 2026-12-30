extends SceneTree
## The story as one road, from the Intro Class to final testing: nothing saved may move, and no old language may return.
##   python qa111.py KEY res://Tests/story/test_continuity221.gd
const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const Journey := preload("res://Scripts/story/story_journey.gd")
const T := preload("res://UI/theme/ui_theme.gd")
## Saved in profiles. A renamed key or value would silently forget what a player chose.
const CHOICES := {
	"style": ["c1m08", "before", ["noel", "kyle", "gavin"]],
	"partner": ["c2m01", "after", ["kyle", "noel", "jonathan"]],
	"side": ["c2m10", "before", ["reach", "fans"]],
	"coach": ["c3m01", "after", ["mason", "owen", "logan"]],
	"rival": ["c4m06", "before", ["kaden", "jonathan", "jovanni"]],
	"invite": ["c5m02", "before", ["kaden", "jonathan", "jovanni"]],
	"honor": ["c5m15", "before", ["kaden", "jonathan", "jovanni"]],
	"lead": ["c6m10", "after", ["kaden", "jonathan", "jovanni"]],
	"relay": ["c6m13", "before", ["mason", "owen", "kyle"]],
	"pace": ["c7m07", "after", ["mason", "owen"]],
	"travel": ["c7m11", "before", ["nolan", "noel", "logan"]],
	"dawn": ["c8m03", "after", ["annemarie", "natalie"]],
	"lesson": ["c9m11", "after", ["kaden", "jovanni", "jonathan"]],
	"exchange_pair": ["c9m12", "before", ["mira", "tae", "sol"]],
	"corner": ["c10m01", "after", ["kaden", "jonathan", "jovanni"]],
	"captain": ["c11m02", "after", ["kaden", "jonathan", "jovanni"]],
	"legacy": ["c12m04", "after", ["mason", "kyle", "owen"]],
}
## Old plot, and Korean terms that still wait for the school's own spelling.
const RETIRED := ["reedbank", "regional", "boh nim", "bo nim", "dahn", "dan bo", "danbo", "slayer", "defeat master george", "beat him", "instructor games", "dojo championship"]

var t := Harness.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	# No argument runs everything. "data", "1.0" and "1.5" are independent parts.
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty() or parts.has("data"):
		_saved_keys()
		_language()
	for scale: String in ["1.0", "1.5"]:
		if parts.is_empty() or parts.has(scale):
			await _screens(float(scale))
	Files.cleanup()
	t.finish(self)


func _saved_keys() -> void:
	var found := {}
	var ids: Array[String] = []
	var titles := {}
	for m: Dictionary in Progress.missions():
		ids.append(m.id)
		if titles.has(m.title):
			t.check(false, "%s and %s share the title %s" % [titles[m.title], m.id, m.title])
		titles[m.title] = m.id
		if m.has("choice"):
			found[m.choice.flag] = [m.id, m.choice.when, m.choice.options.map(func(o: Dictionary) -> String: return o.value)]
	var expected: Array[String] = []
	for i in 180:
		expected.append("c%dm%02d" % [i / 15 + 1, i % 15 + 1])
	t.check(ids == expected, "all 180 mission ids in order")
	for flag: String in CHOICES:
		t.check(found.get(flag) == CHOICES[flag], "choice %s keeps its mission, moment, values and order" % flag)
	t.check(found.size() == CHOICES.size(), "no choice was added or lost")
	# An answer has to matter: at least one later mission must resolve differently.
	for flag: String in CHOICES:
		var versions := {}
		for option: String in CHOICES[flag][2]:
			var text := ""
			for m: Dictionary in Progress.missions():
				if m.id != CHOICES[flag][0]:
					text += str(Progress.resolved(m, {flag: option}))
			versions[text.hash()] = true
		t.check(versions.size() == CHOICES[flag][2].size(), "every answer to %s is remembered later" % flag)
	t.check(Progress.extras().map(func(m: Dictionary) -> String: return m.id) == range(1, 17).map(func(i: int) -> String: return "h%02d" % i), "sixteen side challenges keep their ids")


func _language() -> void:
	t.check(Journey.STAGES.size() == Progress.chapters().size() and Journey.stage(1) == "Intro Class" and Journey.stage(3) == "First Test"
		and Journey.stage(10) == "Dahn Bo Nim" and Journey.stage(13) == "Black Belt", "every chapter has its place in training")
	for path: String in ["hub.json", "boss.json"] + range(1, 13).map(func(i: int) -> String: return "chapter%d.json" % i):
		var hits: Array[String] = []
		_scan(Files.parse(Files.read_text("res://Data/Story/" + path)), hits)
		t.check(hits.is_empty(), "%s has no retired wording (%s)" % [path, " | ".join(hits.slice(0, 4))])


func _scan(value: Variant, hits: Array[String]) -> void:
	if value is Dictionary:
		for key: String in value:
			_scan(value[key], hits)
	elif value is Array:
		for item: Variant in value:
			_scan(item, hits)
	elif value is String and value.contains(" "):
		for word: String in RETIRED:
			if value.replace("Dahn Bo Nim", "").to_lower().contains(word):
				hits.append(value.left(70))


func _screens(scale: float) -> void:
	var save := root.get_node("Save")
	var settings := root.get_node("Settings")
	settings.set_value("ui_text_scale", scale)
	var tight: Array[String] = []
	for cleared: int in [0, 5, 15, 30, 45, 75, 90, 105, 120, 135, 150, 165, 180]:
		var stars := {}
		for i in cleared:
			stars["c%dm%02d" % [i / 15 + 1, i % 15 + 1]] = 1
		save.profile.story = {"stars": stars}
		var hub: Control = load("res://UI/Screens/dojo_hub.tscn").instantiate()
		root.add_child(hub)
		hub.size = Vector2(1920, 1080)
		hub.enter({})
		await process_frame
		t.check(hub._stage == Journey.stage(cleared / 15 + 1) and hub.accessibility_name.contains(hub._stage), "x%.1f, %d cleared: the hall shows %s" % [scale, cleared, hub._stage])
		var font: Font = T.font(&"strong")
		var px := mini(T.scaled(29), 36)
		for visitor: Dictionary in hub._visitors:
			for line: Array in visitor.data.lines:
				if font.get_multiline_string_size(line[1], HORIZONTAL_ALIGNMENT_LEFT, 1030, px).y > 3.05 * font.get_height(px):
					tight.append(line[1])
		hub.leave()
		hub.queue_free()
		await process_frame
	t.check(tight.is_empty(), "x%.1f: every visitor line fits its three rows (%s)" % [scale, " | ".join(tight)])
	var stars := {}
	for m: Dictionary in Progress.missions():
		stars[m.id] = 1
	save.profile.story = {"stars": stars}
	var screen: Control = load("res://UI/Screens/story.tscn").instantiate()
	root.add_child(screen)
	screen.size = Vector2(1920, 1080)
	screen.enter({"id": "c1m01"})
	await process_frame
	var cut: Array[String] = []
	var brief: Array[String] = []
	for m: Dictionary in Progress.missions():
		screen._find_mission(m.id)
		await process_frame
		if screen._play.get_global_rect().end.y > 990 or (screen._title.get_parent() as Control).get_combined_minimum_size().y > screen._art.size.y - 8:
			brief.append("%s %d/%d" % [m.id, (screen._title.get_parent() as Control).get_combined_minimum_size().y, screen._art.size.y])
		for after in [false, true]:
			var lines: Array = screen._mission.after if after else screen._mission.dialogue
			if after:
				screen._begin_epilogue()
			else:
				screen._begin_conversation()
			# The longest line of each scene decides whether it fits.
			var longest := 0
			for i in lines.size():
				if str(lines[i].text).length() > str(lines[longest].text).length():
					longest = i
			for i in [0, longest]:
				if lines.is_empty():
					continue
				screen._line = i
				screen._show_line()
				await process_frame
				var need: float = screen._caption.get_combined_minimum_size().y
				if need > screen._scene.size.y:
					cut.append("%s %d" % [m.id, i])
			screen._close_conversation()
	t.check(cut.is_empty(), "x%.1f: dialogue is never cut off (%s)" % [scale, ", ".join(cut)])
	t.check(brief.is_empty(), "x%.1f: every brief fits (%s)" % [scale, ", ".join(brief)])
	t.check(screen._rows[0].accessibility_name.contains("1 of 3 stars") and screen._tabs[1].accessibility_name.contains("White Belt"), "painted stars and stages have spoken names")
	screen.queue_free()
	await process_frame
	settings.set_value("ui_text_scale", 1.0)
