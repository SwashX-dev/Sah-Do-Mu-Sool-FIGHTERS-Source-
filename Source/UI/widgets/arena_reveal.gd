extends Control
## Shows which arena won the vote. A tie moves a frame over the tied arenas first. About two seconds.

const T := preload("res://UI/theme/ui_theme.gd")
const Tile := preload("res://UI/widgets/arena_tile.gd")
const Catalog := preload("res://Scripts/match/arena_catalog.gd")

const DRAW_TIME := 1.15 ## moving over the tied arenas
const GROW_TIME := 0.32
const CARDS := 5
## Times of the steps. They slow down and never flash faster than four times a second.
const STEPS := [0.0, 0.25, 0.5, 0.8]

var winner := ""
var title := ""
var reason := ""
var _cards: Array = [] ## ids, empty when nothing had to be drawn
var _path: Array = []
var _pictures := {}
var _time := 0.0
var _step := -1
var _landed := false


## `tied` holds more than one arena when chance decided. `votes` is how many players picked the winner.
func setup(arena: String, tied: Array, votes: int) -> void:
	winner = arena
	title = str(Content.arena(arena).get("name", arena.capitalize()))
	if votes == 0:
		reason = "Nobody voted. Drawn at random."
	elif tied.size() > 1:
		reason = "%d arenas tied. Drawn at random." % tied.size()
	else:
		reason = "%d vote%s" % [votes, "" if votes == 1 else "s"]
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	accessibility_name = "%s. %s" % [title, reason]
	T.full(self)
	if tied.size() > 1 and not T.reduced_motion():
		_cards = _sample(tied, winner)
		var at := _cards.find(winner)
		for i in STEPS.size():
			_path.append(posmod(at + (i + 1 - STEPS.size()), _cards.size()))
	for id: String in _cards + [winner]:
		if not _pictures.has(id):
			_pictures[id] = Catalog.thumbnail(Content, id)


## Up to five of them in their order, always with the winner.
static func _sample(tied: Array, arena: String) -> Array:
	if tied.size() <= CARDS:
		return tied.duplicate()
	var out := [arena]
	for i in CARDS - 1:
		var id: String = tied[(tied.find(arena) + (i + 1) * tied.size() / CARDS) % tied.size()]
		if id not in out:
			out.append(id)
	return tied.filter(func(id: String) -> bool: return id in out)


func landed() -> bool:
	return _landed


func _process(delta: float) -> void:
	_time += delta
	if not _landed:
		if _cards.is_empty() or _time >= DRAW_TIME:
			_landed = true
			_time = 0.0
			AudioDirector.play_ui(&"ready")
		else:
			var now := 0
			for i in STEPS.size():
				if _time >= STEPS[i]:
					now = i
			if now != _step:
				_step = now
				AudioDirector.play_ui(&"move")
	queue_redraw()


func _card(i: int) -> Rect2:
	var w := minf(300.0, (size.x - 260.0) / _cards.size() - 20.0)
	var h := w * 0.62
	return Rect2(size.x * 0.5 + (i - (_cards.size() - 1) * 0.5) * (w + 20.0) - w * 0.5, size.y * 0.46 - h * 0.5, w, h)


func _draw() -> void:
	var still := T.reduced_motion()
	draw_rect(Rect2(Vector2.ZERO, size), Color(T.INK, 0.9 if _landed or still else 0.9 * minf(1.0, _time / 0.2)))
	if not _landed:
		for i in _cards.size():
			var r := _card(i)
			var on: bool = _step >= 0 and _path[_step] == i
			if _pictures[_cards[i]] != null:
				Tile.cover(self, _pictures[_cards[i]], r, Color.WHITE if on else Color(0.45, 0.43, 0.43))
			draw_rect(r, T.PAPER if on else T.LINE, false, 5.0 if on else 2.0)
		return
	var grown := 1.0 if still else ease(minf(1.0, _time / GROW_TIME), 0.35)
	var w := minf(1040.0, size.x - 200.0)
	var big := Rect2(size.x * 0.5 - w * 0.5, size.y * 0.44 - w * 0.27, w, w * 0.54)
	var from := _card(_cards.find(winner)) if not _cards.is_empty() else big.grow(-60.0)
	var r := Rect2(from.position.lerp(big.position, grown), from.size.lerp(big.size, grown))
	if _pictures[winner] != null:
		Catalog.draw_preview(self, _pictures[winner], r, 0.0 if still else _time)
	else:
		draw_rect(r, T.INK_4)
	draw_rect(r, T.PAPER, false, 4.0)
	T.draw_stitched_rect(self, r, Color(T.PAPER, 0.5), 14.0)
	if grown < 0.6:
		return
	# A lacquer strip with the name slides in from the left.
	var slide := 1.0 if still else clampf((_time - GROW_TIME * 0.6) / 0.22, 0.0, 1.0)
	var px := T.scaled(96)
	var font := T.font(&"poster")
	while px > 40 and font.get_string_size(title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > r.size.x - 80.0:
		px -= 2
	var strip := Rect2(r.position.x, r.end.y - px * 0.75, r.size.x * slide, px * 1.5)
	draw_rect(strip, T.RED)
	if slide >= 1.0:
		draw_string(font, Vector2(strip.position.x + 40.0, strip.get_center().y + (font.get_ascent(px) - font.get_descent(px)) * 0.5), title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, strip.size.x - 60.0, px, T.PAPER)
		var small := T.fs(&"h3")
		draw_string(T.style_font(&"h3"), Vector2(r.position.x, strip.end.y + small * 1.5), reason, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, small, T.PAPER_DIM)
