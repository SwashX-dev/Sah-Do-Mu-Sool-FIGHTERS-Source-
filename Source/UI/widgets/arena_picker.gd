extends RefCounted
## Dialog that chooses the arenas of a custom map pool.
## var list: Variant = await Picker.choose(rules.arena_list)    null when it was cancelled

const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const Modal := preload("res://UI/widgets/modal.gd")
const Grid := preload("res://UI/widgets/arena_grid.gd")
const Book := preload("res://Scripts/meta/arena_book.gd")


static func choose(start: Array) -> Variant:
	var all := Array(Content.arena_ids())
	var chosen := {}
	for id: String in all:
		chosen[id] = id in start
	var dialog := Modal.new()
	dialog.setup("Custom map pool", "", [["Use these maps", true, &"primary"], ["Cancel", false]], 1500)
	var count := T.label("", &"body", T.PAPER_DIM)
	var grid := Grid.new()
	grid.custom_minimum_size.y = 560
	grid.setup(all, 5, 172.0)
	var show := func() -> void:
		var n := 0
		for id: String in all:
			grid.tile(id).marked = chosen[id]
			n += int(chosen[id])
		count.text = "%d arena%s chosen" % [n, "" if n == 1 else "s"] if n > 0 else "No arenas chosen. An empty pool uses all of them."
	var set_all := func(rule: Callable) -> void:
		for id: String in all:
			chosen[id] = rule.call(id)
		show.call()
	grid.picked.connect(func(id: String) -> void:
		chosen[id] = not chosen[id]
		AudioDirector.play_ui(&"confirm")
		show.call())
	var row := T.hbox(12)
	row.add_child(Btn.make("All", &"secondary", set_all.bind(func(_id: String) -> bool: return true)))
	row.add_child(Btn.make("None", &"secondary", set_all.bind(func(_id: String) -> bool: return false)))
	row.add_child(Btn.make("Favorites", &"secondary", func() -> void:
		var mine := Book.favorites(Save)
		set_all.call(func(id: String) -> bool: return id in mine)))
	row.add_child(Btn.make("Competitive", &"secondary", set_all.bind(func(id: String) -> bool: return Book.info(Content, id).competitive)))
	row.add_child(T.grow())
	row.add_child(count)
	dialog.content.add_child(row)
	dialog.content.add_child(grid)
	dialog._first = grid.first_focus()
	show.call()
	App.push_modal(dialog)
	var answer: Variant = await dialog.answered
	App.close_modal(dialog)
	return all.filter(func(id: String) -> bool: return chosen[id]) if answer == true else null
