extends VBoxContainer
## The end of a run: how far, how long, and with what. `show_run(run, seat, coins, records)`.

const T := preload("res://UI/theme/ui_theme.gd")
const Build := preload("res://UI/widgets/endless_build.gd")
const Coins := preload("res://UI/widgets/coin_counter.gd")
const C := preload("res://Scripts/sim/sim_const.gd")


func _init() -> void:
	add_theme_constant_override(&"separation", 14)


static func clock(ticks: int) -> String:
	@warning_ignore("integer_division")
	var seconds := ticks / C.TICK_RATE
	@warning_ignore("integer_division")
	return "%d:%02d:%02d" % [seconds / 3600, seconds / 60 % 60, seconds % 60] if seconds >= 3600 else "%d:%02d" % [seconds / 60, seconds % 60]


func show_run(run: Dictionary, seat: int, coins: int, records: Array) -> void:
	for old in get_children():
		remove_child(old)
		old.queue_free()
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override(&"h_separation", 46)
	grid.add_theme_constant_override(&"v_separation", 10)
	add_child(grid)
	for cell: Array in [["Waves cleared", str(run.cleared), "wave"], ["Survival time", clock(run.stats.ticks), "ticks"], ["Opponents defeated", Coins.grouped(run.stats.kos), "kos"],
			["Total damage", "%s%%" % Coins.grouped(roundi(run.stats.damage / 10.0)), "damage"], ["Bosses defeated", str(run.stats.bosses), "bosses"], ["Highest combo", str(run.stats.combo), "combo"]]:
		var fresh: bool = records.has(cell[2])
		var box := T.vbox(0)
		box.custom_minimum_size.x = 250
		box.add_child(T.label(cell[0], &"small", T.PAPER_DIM))
		box.add_child(T.label(cell[1], &"num_l", T.GOLD if fresh else T.PAPER))
		box.add_child(T.label("New record" if fresh else " ", &"small", T.GOLD))
		grid.add_child(box)
	if coins > 0:
		add_child(T.label("+%s coins in this run" % Coins.grouped(coins), &"h3", T.GOLD))
	var build := Build.new()
	build.empty_text = "No upgrades were chosen in this run."
	add_child(build)
	build.show_build(run.heroes[seat].ups, 14 if T.text_scale() < 1.2 else 4)
