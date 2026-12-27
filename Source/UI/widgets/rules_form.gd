extends VBoxContainer
## Match rules as option rows: stocks, time limit, arena, character stats.
## form.load_rules(settings, editable); form.rules_changed.connect(func(settings): ...)

const T := preload("res://UI/theme/ui_theme.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")

signal rules_changed(settings: Dictionary)

const DEFAULTS: Dictionary = {"stocks": 3, "time": 420, "arena": "dojo", "balanced": false}
var rules: Dictionary = DEFAULTS.duplicate()
var _rows: Dictionary = {}


static func arena_options() -> Array:
	var out: Array = []
	for id in Content.arena_ids():
		out.append([id, String(Content.arena(id).get("name", id.capitalize()))])
	if out.is_empty():
		out.append(["dojo", "Mountain Dojo"])
	return out


static func time_text(seconds: int) -> String:
	return "No limit" if seconds <= 0 else "%d:%02d" % [seconds / 60, seconds % 60]


static func summary(r: Dictionary) -> String:
	var arena := String(r.get("arena", "dojo"))
	for o: Array in arena_options():
		if o[0] == arena:
			arena = o[1]
	var stocks := int(r.get("stocks", 3))
	return "%d %s,  %s,  %s,  %s" % [stocks, "stock" if stocks == 1 else "stocks", time_text(int(r.get("time", 420))).to_lower(), arena,
		"equal stats" if bool(r.get("balanced", false)) else "rarity bonuses"]


func _init() -> void:
	add_theme_constant_override(&"separation", 0)


func load_rules(settings: Dictionary, editable: bool = true) -> void:
	rules = DEFAULTS.duplicate()
	rules.merge(settings, true)
	if _rows.is_empty():
		var stocks: Array = []
		for i in range(1, 6):
			stocks.append([i, str(i)])
		_row("stocks", "Stocks", stocks)
		_row("time", "Time limit", [[180, "3:00"], [300, "5:00"], [420, "7:00"], [600, "10:00"], [0, "No limit"]])
		_row("arena", "Arena", arena_options())
		_row("balanced", "Character stats", [[false, "Include rarity bonuses"], [true, "Equal for both players"]])
	for key: String in _rows:
		var c: Cycler = _rows[key]
		c.select(rules[key])
		c.disabled = not editable


func _row(key: String, text: String, options: Array) -> void:
	var c := Cycler.make(text, options, rules[key], func(v: Variant) -> void:
		rules[key] = v
		rules_changed.emit(rules.duplicate())) as Cycler
	_rows[key] = c
	add_child(c)
