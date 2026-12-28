extends Control
## Compact mastery line for results, story results, select and collection: patch, level, XP bar and what was earned.
## const Strip := preload("res://UI/widgets/mastery_strip.gd")
## var s := Strip.make(); s.show_fighter("kyle")  or  s.show_gain(Mastery.award_match(result, award))

const T := preload("res://UI/theme/ui_theme.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Emblem := preload("res://UI/widgets/mastery_emblem.gd")
const Mastery := preload("res://Scripts/mastery/mastery.gd")
const Catalog := preload("res://Scripts/mastery/mastery_catalog.gd")

const DELAY := 0.7
const COUNT_TIME := 1.2

var char_id := ""
var gain: Dictionary = {}
var _from := 0
var _to := 0
var _shown := 0.0
var _clock := 0.0
var _flash := 0.0
var _tween: Tween


static func make() -> Control:
	return (load("res://UI/widgets/mastery_strip.gd") as GDScript).new()


func _init() -> void:
	custom_minimum_size = Vector2(420, 84)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	resized.connect(queue_redraw)


func show_fighter(id: String) -> void:
	_stop()
	gain = {}
	char_id = id
	_from = int(Mastery.status(id).xp)
	_to = _from
	_set_shown(float(_to))


## Counts from the old XP to the new XP. The saved result is final before this starts.
func show_gain(receipt: Dictionary) -> void:
	_stop()
	gain = receipt.duplicate(true)
	char_id = str(gain.get("char", ""))
	_from = int((gain.get("before", {}) as Dictionary).get("xp", 0))
	_to = int((gain.get("after", {}) as Dictionary).get("xp", _from))
	if T.reduced_motion() or _from == _to:
		_set_shown(float(_to))
		return
	_set_shown(float(_from))
	if is_inside_tree():
		_count()
	else:
		tree_entered.connect(_count, CONNECT_ONE_SHOT)


## The line under the bar.
func summary() -> String:
	if gain.is_empty():
		var p := Catalog.progress(_to)
		return "Highest level reached" if int(p.needed) == 0 else "%s XP to level %d" % [Kit.comma(int(p.needed) - int(p.into)), int(p.level) + 1]
	var rewards: Array = gain.get("rewards", [])
	if not rewards.is_empty():
		return "Unlocked: " + ", ".join(rewards.map(func(r: Dictionary) -> String: return str(r.name)))
	var challenges: Array = gain.get("challenges", [])
	if not challenges.is_empty():
		return "Challenge complete: " + ", ".join(challenges.map(func(c: Dictionary) -> String: return str(c.name)))
	return "  ·  ".join((gain.get("parts", []) as Array).map(func(p: Dictionary) -> String: return "%s %d" % [p.label, p.xp]))


func _count() -> void:
	_tween = create_tween()
	_tween.tween_interval(DELAY)
	_tween.tween_method(_set_shown, float(_from), float(_to), COUNT_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _stop() -> void:
	if _tween != null:
		_tween.kill()
	if tree_entered.is_connected(_count):
		tree_entered.disconnect(_count)


func _set_shown(xp: float) -> void:
	if Catalog.level_of(int(xp)) > Catalog.level_of(int(_shown)) and xp > float(_from):
		_flash = 1.0
		if is_inside_tree():
			Kit.ui_sound(&"ready")
	_shown = xp
	queue_redraw()


func _process(delta: float) -> void:
	if char_id == "" or not is_visible_in_tree():
		return
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 1.2)
		queue_redraw()
	if Catalog.level_of(int(_shown)) >= Catalog.max_level() and not T.reduced_motion():
		_clock += delta
		queue_redraw()


func _draw() -> void:
	if char_id == "":
		return
	var p := Catalog.progress(int(_shown))
	var col := Emblem.colors(char_id)
	var h := minf(size.y, 96.0)
	Emblem.draw(self, Rect2(0, 0, h, h), char_id, int(p.level), float(p.ratio), -1.0 if T.reduced_motion() else _clock)
	var x := h + 16.0
	var w := size.x - x
	var f := T.font(&"display")
	var title := "%s  ·  Mastery %d" % [Kit.char_name(char_id), int(p.level)]
	var xp := int(gain.get("xp", 0))
	var right := "+%s XP" % Kit.comma(xp) if xp > 0 else ""
	var nf := T.font(&"num")
	var right_px := mini(T.scaled(26), 34)
	var right_w := nf.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, right_px).x + 14.0 if right != "" else 0.0
	var title_px := Kit.fit_px(f, title, mini(T.scaled(28), 36), w - right_w)
	var row := h * 0.33
	draw_string(f, Vector2(x, row), title, HORIZONTAL_ALIGNMENT_LEFT, w - right_w, title_px, T.PAPER.lerp(col.glow, _flash))
	if right != "":
		draw_string(nf, Vector2(x + w - right_w + 14.0, row), right, HORIZONTAL_ALIGNMENT_LEFT, -1, right_px, T.GOLD)
	var bar := Rect2(x, h * 0.45, w, maxf(8.0, h * 0.13))
	draw_rect(bar, T.LINE_SOFT)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(p.ratio), bar.size.y)), (col.a as Color).lerp(col.glow, _flash))
	T.draw_stitch(self, bar.position + Vector2(4, bar.size.y * 0.5), bar.position + Vector2(bar.size.x - 4, bar.size.y * 0.5), Color(T.PAPER, 0.3), 1.5)
	var line := summary()
	var bf := T.font(&"body")
	var px := Kit.fit_px(bf, line, mini(T.scaled(20), 26), w)
	draw_string(bf, Vector2(x, h * 0.9), line, HORIZONTAL_ALIGNMENT_LEFT, w, px, T.GOLD if not (gain.get("rewards", []) as Array).is_empty() else T.PAPER_DIM)
