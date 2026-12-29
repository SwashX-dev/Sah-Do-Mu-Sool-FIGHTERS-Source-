extends "res://UI/widgets/modal.gd"
## Read-only views opened directly from the menu. Only cleared missions can be replayed here.

const Story := preload("res://Scripts/story/story_progress.gd")
const Boss := preload("res://Scripts/story/boss_progress.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Coins := preload("res://UI/widgets/coin_counter.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const FEATURED := [["outfit", "dragon"], ["weapon", "fans"], ["skin", "blossom"], ["accessory", "headband"]]
const WIDTH := 1060

var _missions := {}
var _mission: Cycler
var _line: Cycler
var _caption: Label
var _speaker: Label
var _speech: Label
var _dialogue: Array


static func _dialog(title: String) -> Control:
	var d := (load("res://UI/widgets/menu_dialogs.gd") as GDScript).new() as Control
	d.setup(title, "", [["Back", false, &"secondary"]], WIDTH)
	d.answered.connect(func(_answer: Variant) -> void: App.close_modal(d))
	return d


static func chapters() -> void:
	# Select the first unfinished mission in each chapter, or its opening mission for a replay.
	# The story browser owns all unlocking and launch checks.
	var d := _dialog("Chapter Selection")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 16)
	grid.add_theme_constant_override(&"v_separation", 8)
	d.content.add_child(grid)
	var missions := Story.missions()
	var next := Story.next_id()
	for book: Dictionary in Story.chapters():
		var target := ""
		for m: Dictionary in missions:
			if m.chapter != book.order:
				continue
			if target.is_empty():
				target = m.id
			if Story.stars(m.id) == 0:
				target = m.id
				break
		if target.is_empty():
			continue
		var title := "%02d    %s" % [book.order, book.title]
		var b := Btn.make(title, &"secondary", d._chapter.bind(target))
		b.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"display"), title, T.fs(&"button"), 432))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		grid.add_child(b)
		if target == next or grid.get_child_count() == 1:
			d._first = b
	App.push_modal(d)


func _chapter(id: String) -> void:
	App.close_modal(self)
	App.goto(&"story", {"id":id})


static func recap() -> void:
	var d := _dialog("Story Recap")
	d._build_recap()
	App.push_modal(d)


func _build_recap() -> void:
	var chapters := []
	for m: Dictionary in Story.missions():
		if Story.stars(m.id) == 0:
			continue
		if not _missions.has(m.chapter):
			chapters.append([m.chapter, "Chapter %d" % m.chapter])
			_missions[m.chapter] = []
		_missions[m.chapter].append([m.id, "Mission %02d" % int(str(m.id).get_slice("m", 1))])
	if chapters.is_empty():
		content.add_child(T.paragraph("Clear your first story mission to revisit its conversations here.", WIDTH))
		return
	var latest: int = chapters[-1][0]
	_first = Cycler.make("Chapter", chapters, latest, _chapter_changed)
	content.add_child(_first)
	_mission = Cycler.make("Mission", [], null, _mission_changed)
	content.add_child(_mission)
	_caption = T.label("", &"h2")
	content.add_child(_caption)
	_speaker = T.label("", &"label", T.GOLD)
	content.add_child(_speaker)
	_speech = T.paragraph("", WIDTH, &"body", T.PAPER)
	_speech.custom_minimum_size.y = 175
	_speech.add_theme_font_size_override(&"font_size", mini(T.fs(&"body"), 31))
	content.add_child(_speech)
	_line = Cycler.make("Conversation", [], null, _line_changed)
	content.add_child(_line)
	_chapter_changed(latest)


func _chapter_changed(chapter: int) -> void:
	_mission.options = _missions[chapter]
	_mission.select(_mission.options[-1][0])
	_mission_changed(_mission.value())


func _mission_changed(id: String) -> void:
	var m := Story.resolved(Story.mission(id))
	_caption.text = m.title
	_caption.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"display"), m.title, T.fs(&"h2"), WIDTH))
	_dialogue = m.dialogue + m.after
	if Story.beat_the_master(id):
		_dialogue.append_array(m.secret_after)
	if _dialogue.is_empty():
		_dialogue.append({"speaker":"Objective", "text":m.objective})
	_line.options = []
	for i in _dialogue.size():
		_line.options.append([i, "%d / %d" % [i + 1, _dialogue.size()]])
	_line.select(0)
	_line_changed(0)


func _line_changed(index: int) -> void:
	_speaker.text = _dialogue[index].speaker
	_speech.text = _dialogue[index].text


static func records() -> void:
	var d := _dialog("Challenge Records")
	for mode: Dictionary in Boss.modes():
		var best := Boss.record(mode.id)
		var value := int(best[mode.best])
		var timing := "%d:%02d.%d" % [floori(value / 3600.0), floori(value / 60.0) % 60, floori(value % 60 / 6.0)]
		var metric := "%d%%" % value if mode.best == "best_damage" else timing
		d._record(mode.title, "%d / %d wins     ·     %s" % [best.wins, best.attempts, metric if value else "—"])
	var path := "res://Scripts/endless/endless_records.gd"
	if ResourceLoader.exists(path):
		var endless := load(path) as GDScript
		for key: String in ["solo", "coop"]:
			var best: Dictionary = endless.best(key)
			d._record("Endless Dojo   /   " + ("Solo" if key == "solo" else "Co-op"),
				"Wave %d     ·     %d KOs" % [best.wave, best.kos])
	App.push_modal(d)


func _record(title: String, value: String) -> void:
	var row := T.hbox(24)
	var label := T.label(title, &"h3")
	label.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"display"), title, T.fs(&"h3"), 550))
	row.add_child(label)
	row.add_child(T.grow())
	var score := T.label(value, &"num", T.GOLD)
	score.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"num"), value, T.fs(&"num"), 460))
	row.add_child(score)
	content.add_child(row)


static func featured() -> void:
	var d := _dialog("Featured Items")
	var shop := Shop.new()
	for pair: Array in FEATURED:
		var item := shop.item(pair[0], pair[1])
		if item.is_empty():
			continue
		var status := "Owned" if shop.owns(pair[0], pair[1]) else "%s coins" % Coins.grouped(item.price)
		var title := "%s     /     %s" % [item.name, status]
		var b := Btn.make(title, &"secondary", d._inspect.bind(pair[0], pair[1]))
		b.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"display"), title, T.fs(&"button"), WIDTH - 100))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if d.content.get_child_count() == 0:
			d._first = b
		d.content.add_child(b)
	App.push_modal(d)


func _inspect(category: String, id: String) -> void:
	App.close_modal(self)
	App.goto(&"shop", {"category":category, "item":id})
