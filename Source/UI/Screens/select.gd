extends Control
## Character select for online, solo, local and training. enter({"mode", "slots", "difficulty"?, "settings"?}).
## Two steps: fighters, then arena and rules. The result is one match config for App.start_match().
## Online, the room (Net.lobby) is the source of truth and Net starts the match when both are ready.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Half = preload("res://UI/Screens/select_side.gd")
const Roster = preload("res://UI/Screens/select_roster.gd")
const Setup = preload("res://UI/Screens/select_setup.gd")
const Reader = preload("res://UI/Screens/select_input.gd")
const PromptBar = preload("res://UI/widgets/prompt_bar.gd")

enum Pick { JOIN, BROWSE, VARIANT, READY }
enum Step { FIGHTERS, ARENA, LEAVING }

const HEAD_H := 92.0
const BAND_H := 244.0
const SETUP_H := 524.0
const RULE_W := 430.0
var _foot_h := 100.0 if T.mobile else 66.0
const TITLES := {"online": "Online match", "solo": "Single player", "local": "Local versus", "training": "Training"}
const FALLBACK := "noel"

var bg: StringName = &"none"
## The creator slot used last in this session. The profile only remembers ordinary fighters.
static var _last_custom := ""

var mode := "solo"
var step: Step = Step.FIGHTERS
## Per slot: {state, index, char, rarity, device, kind}. `char` is a roster key, see select_kit.gd.
## A remote player's own fighter has the base character as `char` and the build as `custom`.
var players: Array[Dictionary] = []

var _reader := Reader.new()
var _ids: PackedStringArray = []
var _refused := false
var _sides: Array[Half] = []
var _stage: Control
var _front: Control
var _roster: Roster
var _setup: Setup
var _head: Control
var _title: Label
var _summary: Label
var _rule: Button
var _prompts: PromptBar
var _k := 0.0 ## 0 fighters, 1 arena step
var _tween: Tween
var _clock := 0.0
var _online_setup := false


func enter(args: Dictionary) -> void:
	Kit.node("AudioDirector").call("play_music", &"select")
	mode = str(args.get("mode", "solo"))
	_reader.split = mode == "local"
	_ids = Kit.roster_ids()
	if _ids.is_empty():
		push_warning("Select: no characters installed")
	var list := PackedStringArray(_ids)
	if _ids.size() > 1:
		list.append(Roster.RANDOM)
	for i in Kit.Custom.SLOT_COUNT:
		list.append(Kit.custom_key(i))
	_build()
	_roster.set_ids(list)
	if mode == "solo" and not args.has("difficulty"):
		args = args.duplicate()
		args["difficulty"] = "easy" if _is_starter() else str((Kit.node("Save").get("profile") as Dictionary).get("last_difficulty", "normal"))
	_setup.setup(mode, args)
	var eq: Dictionary = Kit.node("Save").call("equipped")
	for i in 2:
		var p := {"state": Pick.BROWSE, "index": 0, "char": "", "rarity": "standard", "device": "", "kind": "human"}
		if mode == "solo" or mode == "training":
			p["kind"] = "human" if i == 0 else "cpu"
			if i == 1:
				p["state"] = Pick.JOIN
		elif mode == "local":
			p["state"] = Pick.JOIN
		else:
			p["kind"] = "human" if i == int(Kit.node("Net").call("local_slot")) else "remote"
		if p["kind"] == "human":
			p["index"] = _start_index(str(eq.get("char", FALLBACK)), i)
		if i == 1 and mode != "online" and mode != "local":
			p["index"] = _opponent_index(int(players[0]["index"]))
		players.append(p)
		_point(i, p["index"])
		if args.has("cursors") and p.kind != "remote":
			var prior: Dictionary = args.cursors[i]
			var at := _roster.ids.find(str(prior.char))
			if at >= 0:
				_point(i, at)
				p.device = prior.device
				p.rarity = prior.rarity
				if mode != "online":
					p.state = prior.state
				if Kit.custom_slot(p.char) >= 0:
					p.state = Pick.BROWSE
	if mode == "online":
		var net := Kit.node("Net")
		net.connect("lobby_changed", _on_lobby)
		if net.has_signal("loadout_rejected"):
			net.connect("loadout_rejected", _on_rejected)
		_on_lobby(net.get("lobby"))
		_send_loadout()
	_layout()
	_refresh()


## Keep joined controllers and both cursors when visiting the editor. A
## network peer's data always comes from the current room, never this copy.
func creator_return_args(args: Dictionary) -> Dictionary:
	args["cursors"] = players.duplicate(true)
	if mode != "online":
		args["settings"] = _setup.values().duplicate()
	return args


func leave() -> void:
	# Everybody stays ready while the room votes on the arena.
	if mode == "online" and step != Step.LEAVING and Kit.node("Net").get("state") == 4 and Kit.node("Net").call("arena_vote").is_empty():
		Kit.node("Net").call("set_ready", false)


func handle_back() -> bool:
	return _cancel(_active_slot("any"))


# ---- Build ----

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage = Control.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.clip_contents = true
	_stage.draw.connect(_draw_stage)
	add_child(_stage)
	for i in 2:
		var s := Half.new()
		s.mirrored = i == 1
		s.color = Kit.player_color(i)
		_stage.add_child(s)
		s.picker.picked.connect(_on_variant_clicked.bind(i))
		_sides.append(s)
	_front = Control.new()
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.draw.connect(_draw_front)
	_stage.add_child(_front)
	for side in _sides:
		side.preview.move_shown.connect(_front.queue_redraw.unbind(1))
	_roster = Roster.new()
	_roster.hovered.connect(_on_hover)
	_roster.clicked.connect(_on_click)
	add_child(_roster)
	_setup = Setup.new()
	_setup.changed.connect(_on_settings_changed)
	_setup.start_pressed.connect(_start)
	add_child(_setup)
	_head = Control.new()
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.draw.connect(func() -> void:
		_head.draw_rect(Rect2(Vector2.ZERO, _head.size), T.INK)
		T.draw_double(_head, Vector2(0, _head.size.y - 2), Vector2(_head.size.x, _head.size.y - 2), T.LINE, 7.0))
	add_child(_head)
	_title = T.label("", &"h2")
	_title.clip_text = true
	_head.add_child(_title)
	_summary = T.label("", &"label", T.PAPER_DIM)
	_summary.clip_text = true
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_head.add_child(_summary)
	_rule = _rule_button()
	_head.add_child(_rule)
	_prompts = PromptBar.new()
	add_child(_prompts)
	resized.connect(_layout)


func _layout() -> void:
	if _stage == null or size.x < 100.0:
		return
	var w := size.x
	var h := size.y
	var band := lerpf(BAND_H, SETUP_H, _k)
	_head.position = Vector2.ZERO
	_head.size = Vector2(w, HEAD_H)
	_title.position = Vector2(48, 14)
	_title.size = Vector2(w * 0.42 - 48.0, 60)
	_rule.position = Vector2(w - RULE_W - 48.0, 9 if T.mobile else 20)
	_rule.size = Vector2(RULE_W, 74 if T.mobile else 50)
	_summary.position = Vector2(w * 0.42 + 16.0, 22)
	_summary.size = Vector2(_rule.position.x - _summary.position.x - 24.0, 46)
	_fit_header()
	_stage.position = Vector2(0, HEAD_H)
	_stage.size = Vector2(w, h - HEAD_H - band - _foot_h)
	_front.size = _stage.size
	for i in 2:
		_sides[i].position = Vector2(w * 0.5 * float(i), 0)
		_sides[i].size = Vector2(w * 0.5, _stage.size.y)
		_sides[i].compact = _k
	_roster.position = Vector2(0, h - _foot_h - BAND_H)
	_roster.size = Vector2(w, BAND_H)
	_roster.modulate.a = 1.0 - _k
	_roster.visible = _k < 0.99
	_setup.position = Vector2(0, h - _foot_h - band)
	_setup.size = Vector2(w, SETUP_H)
	_setup.modulate.a = _k
	_setup.visible = _k > 0.01
	_prompts.position = Vector2(48, h - _foot_h + 12.0)
	_prompts.size = Vector2(w - 96.0, 42)
	_stage.queue_redraw()
	_front.queue_redraw()


# ---- State ----

func _owned(id: String) -> PackedStringArray:
	return Kit.node("Save").call("owned_rarities", id)


func _can_use(slot: int, id: String) -> bool:
	if Kit.custom_slot(id) >= 0:
		return not Kit.custom_data(id).is_empty()
	# Only a local human draws from this device's inventory.
	return players[slot]["kind"] != "human" or bool(Kit.node("Save").call("owns", id))


## "" or the reason why the match rules exclude a roster key.
func _barred(key: String) -> String:
	if key == Roster.RANDOM or key == "":
		return ""
	var v := _setup.values()
	return Kit.blocked(key, int(v["no_george"]), bool(v["custom_fighters"]))


## The sheet of a player's choice, or {} while there is none.
func _sheet_of(p: Dictionary) -> Dictionary:
	if p.has("custom"):
		return Kit.custom_sheet(p["custom"])
	return Kit.character(str(p["char"])) if p["char"] != Roster.RANDOM else {}


## Where a cursor starts: the own fighter used last, then the equipped one, then any that the rules allow.
func _start_index(equipped: String, slot: int) -> int:
	var all := _roster.ids
	var wanted: Array[String] = [equipped]
	if slot == 0 or mode == "online":
		wanted.push_front(_last_custom)
	if mode == "online":
		for row: Dictionary in (Kit.node("Net").get("lobby") as Dictionary).get("players", []):
			if int(row.get("slot", -1)) == slot and row.get("custom") is Dictionary:
				wanted.push_front(Kit.key_for_custom(row["custom"]))
	var save := Kit.node("Save")
	for id in save.call("owned_characters"):
		wanted.append(str(id))
	wanted.append_array(Array(_ids))
	for key in wanted:
		var usable := not Kit.custom_data(key).is_empty() or all.has(key) and Kit.custom_slot(key) < 0
		if key != "" and usable and _barred(key) == "":
			return all.find(key)
	return 0


func _say(text: String) -> void:
	Kit.ui_sound(&"error")
	Kit.node("App").call("toast", text)


## True until a crate has added a second fighter. The starter is weak by design, so the first matches suggest an even opponent.
func _is_starter() -> bool:
	return (Kit.node("Save").call("owned_characters") as PackedStringArray).size() <= 1


## Suggested opponent: the starter against itself at first, later any other fighter.
## Master George only fights when somebody asks for him.
func _opponent_index(own: int) -> int:
	if _is_starter() and own < _ids.size():
		return own
	var pool: Array[int] = []
	for i in _ids.size():
		if i != own and _ids[i] != Kit.MASTER and _barred(_ids[i]) == "":
			pool.append(i)
	return pool.pick_random() if not pool.is_empty() else clampi(own, 0, maxi(0, _ids.size() - 1))


## Moves a cursor and shows what it points at.
func _point(slot: int, index: int) -> void:
	var p := players[slot]
	p["index"] = index
	var id := _roster.ids[index] if index < _roster.ids.size() else ""
	p["char"] = id
	p.erase("custom")
	if id != Roster.RANDOM and id != "":
		p["rarity"] = Kit.default_rarity(id) if p["kind"] == "cpu" else Kit.preferred_rarity(id)


## The slot a device controls now, or -1.
func _active_slot(device: String) -> int:
	if mode == "local":
		for i in players.size():
			if players[i]["device"] == device:
				return i
		return -1
	if mode == "online":
		return int(Kit.node("Net").call("local_slot"))
	return 0 if players[0]["state"] != Pick.READY else 1


func _refresh() -> void:
	var cursors: Array = []
	for i in players.size():
		var p := players[i]
		var id := str(p["char"])
		var st: Pick = p["state"]
		var tag := "CPU" if p["kind"] == "cpu" else "P%d" % (i + 1)
		if mode == "training" and i == 1:
			tag = "Dummy"
		var who := tag
		if p.has("name"):
			who = str(p["name"])
		elif p["kind"] == "human" and i == 0:
			who = "%s  %s" % [tag, Kit.node("Save").call("username")]
		if mode == "local" and st != Pick.JOIN:
			who = "%s  %s" % [tag, Reader.device_label(p["device"], i)]
		var random := id == Roster.RANDOM
		var own := Kit.custom_slot(id)
		var empty := own >= 0 and Kit.custom_data(id).is_empty()
		var barred := _barred(id) if not p.has("custom") else ""
		var hint := ""
		if st == Pick.JOIN:
			hint = "Press Space, Enter or a gamepad button to join" if mode == "local" else "Waiting for the other player"
			if T.mobile and mode == "local":
				hint = "Tap a fighter to join" if i == 0 else "Join with a controller or keyboard"
		elif random:
			hint = "Random fighter"
		elif empty:
			hint = barred if barred != "" else "Empty slot %d\nChoose it to create your own fighter" % (own + 1)
		# The opponent already stands there while player 1 chooses, so heights compare from the first moment.
		var hide: bool = (st == Pick.JOIN and p["kind"] != "cpu") or random or empty or id == ""
		_sides[i].show_state({
			"ghost": id if st == Pick.JOIN and mode == "local" else "", "char": "" if hide else id, "rarity": p["rarity"], "tag": who, "hint": hint,
			"locked": not hide and not _can_use(i, id), "custom": p.get("custom", {}), "barred": barred,
			"gear": Kit.gear_for(id) if p["kind"] == "human" or own >= 0 else p.get("gear", {}),
			"owned": PackedStringArray([p["rarity"]]) if p["kind"] != "human" else _owned(id),
		})
		_sides[i].picker.focused = st == Pick.VARIANT
		_sides[i].set_ready_mark(st == Pick.READY)
		cursors.append({"index": -1 if st == Pick.JOIN else p["index"], "color": Kit.player_color(i), "tag": tag})
	var locked := {}
	var bars := {}
	for id in _roster.ids:
		if Kit.custom_slot(id) < 0 and id != Roster.RANDOM:
			locked[id] = not _can_use(maxi(0, _active_slot("any")) if mode != "local" else 0, id)
		bars[id] = _barred(id) != ""
	_roster.locked = locked
	_roster.barred = bars
	_roster.cursors = cursors
	_roster.queue_redraw()
	_title.text = "%s: %s" % [TITLES.get(mode, "Match"), "choose your fighter" if step == Step.FIGHTERS and not _online_setup else "arena and rules"]
	_fit_header()
	_refresh_rule()
	_front.queue_redraw()
	_refresh_prompts()


func _refresh_prompts() -> void:
	var a := _active_slot("any") if mode != "local" else 0
	var list: Array = []
	if step == Step.ARENA or _online_setup:
		list = [[&"nav", "Change"], [&"ui_accept", "Done" if _online_setup else "Choose / Start", _start if not _online_setup else _toggle_online_setup], [&"menu_tab_next", "Arena page", func() -> void: _setup.command("page_next")], [&"ui_cancel", "Back", _go_back]]
	else:
		if T.mobile and mode == "local":
			a = _mouse_slot()
			if a < 0:
				if players[0].state == Pick.JOIN:
					list.append([&"ui_accept", "Join with touch", _join.bind("kb1")])
				list.append([&"ui_cancel", "Back", _go_back])
				_prompts.set_prompts(list)
				return
		var st: Pick = players[maxi(0, a)]["state"]
		var picking := st == Pick.VARIANT
		list.append([&"nav_h", "Variant" if picking else "Fighter"])
		if T.mobile and mode == "online" and st == Pick.READY:
			list.append([&"ui_accept", "Unready", _cancel.bind(a)])
		else:
			var choose := "Ready" if picking else "Choose"
			if T.mobile and players[a].kind == "cpu":
				choose = "Choose dummy" if mode == "training" else "Choose CPU"
			list.append([&"ui_accept", choose, func() -> void: _command(_mouse_slot(), "accept")])
		if picking and T.mobile:
			list.append([&"ui_left", "< Rarity", func() -> void: _command(_mouse_slot(), "left")])
			list.append([&"ui_right", "Rarity >", func() -> void: _command(_mouse_slot(), "right")])
		list.append([&"menu_alt", "Preview moves", func() -> void: _command(_mouse_slot(), "preview")])
		if mode == "online" and Kit.custom_slot(str(players[maxi(0, a)]["char"])) >= 0:
			list.append([&"menu_extra", "Edit fighter", func() -> void: _toggle_favorite(_mouse_slot())])
		elif mode == "online" and bool(Kit.node("Net").call("is_host")):
			list.append([&"menu_extra", "Arena and rules", _toggle_online_setup])
		elif mode != "online" and (not T.mobile or players[a].kind == "human"):
			var own := Kit.custom_slot(str(players[maxi(0, a)]["char"])) >= 0
			list.append([&"menu_extra", "Edit fighter" if own else "Favorite", func() -> void: _toggle_favorite(_mouse_slot())])
		if _can_edit_rules() and not T.mobile:
			list.append([&"menu_tab_next", "No George Mode", _step_george.bind(1)])
		list.append([&"ui_cancel", "Back", _go_back])
	_prompts.set_prompts(list)


# ---- Input ----

func _input(e: InputEvent) -> void:
	if step == Step.LEAVING or not is_visible_in_tree() or bool(Kit.node("App").call("is_blocked")):
		return
	var cmd: Array = _reader.read(e)
	if cmd.is_empty():
		return
	get_viewport().set_input_as_handled()
	var device := str(cmd[0])
	var action := str(cmd[1])
	if step == Step.ARENA or _online_setup:
		if action == "cancel":
			_go_back()
		elif action == "setup" and _online_setup:
			_toggle_online_setup()
		elif action == "accept" and _online_setup:
			_toggle_online_setup()
		else:
			_setup.command(action)
		return
	if action in ["page_prev", "page_next"]:
		if device == "any" or _active_slot(device) >= 0:
			_step_george(1 if action == "page_next" else -1)
		return
	if mode == "local" and device == "any":
		if action == "cancel":
			_go_back()
		return
	var slot := _active_slot(device)
	if slot < 0:
		if action == "accept":
			_join(device)
		elif action == "cancel":
			_go_back()
		return
	_command(slot, action)


func _go_back() -> void:
	Kit.node("App").call("back")


func _join(device: String) -> void:
	for i in players.size():
		if players[i]["state"] == Pick.JOIN:
			players[i]["state"] = Pick.BROWSE
			players[i]["device"] = device
			Kit.ui_sound(&"confirm")
			_refresh()
			return
	Kit.ui_sound(&"error")


func _command(slot: int, action: String) -> void:
	if slot < 0 or step != Step.FIGHTERS:
		return
	var p := players[slot]
	match action:
		"left", "right", "up", "down":
			var dir: Vector2i = {"left": Vector2i.LEFT, "right": Vector2i.RIGHT, "up": Vector2i.UP, "down": Vector2i.DOWN}[action]
			if p["state"] == Pick.BROWSE:
				var next := _roster.step(p["index"], dir)
				if next != p["index"]:
					Kit.ui_sound(&"move")
					_point(slot, next)
					_loadout_changed(slot)
					_refresh()
			elif p["state"] == Pick.VARIANT and dir.x != 0:
				_set_variant(slot, _sides[slot].picker.step(dir.x))
		"accept":
			_accept(slot)
		"cancel":
			if not _cancel(slot):
				_go_back()
		"preview":
			_sides[slot].preview.next_demo()
		"setup":
			if Kit.custom_slot(str(p["char"])) >= 0:
				_open_creator(p["char"])
			elif mode == "online" and bool(Kit.node("Net").call("is_host")):
				_toggle_online_setup()
			elif mode != "online":
				_toggle_favorite(slot)


func _toggle_favorite(slot: int) -> void:
	if slot < 0 or slot >= players.size():
		return
	var p := players[slot]
	var save := Kit.node("Save")
	if Kit.custom_slot(str(p["char"])) >= 0:
		_open_creator(str(p["char"]))
		return
	if p.get("kind", "") != "human" or not save.has_method("toggle_favorite"):
		return
	if not bool(save.call("toggle_favorite", str(p.get("char", "")), str(p.get("rarity", "standard")))):
		Kit.ui_sound(&"error")
		return
	Kit.ui_sound(&"confirm")
	_refresh()


func _set_variant(slot: int, rarity: String) -> void:
	if rarity == players[slot]["rarity"]:
		return
	players[slot]["rarity"] = rarity
	Kit.ui_sound(&"move")
	_loadout_changed(slot)
	_refresh()


func _accept(slot: int) -> void:
	var p := players[slot]
	match p["state"]:
		Pick.BROWSE:
			if p["char"] == Roster.RANDOM:
				var pool: Array[int] = []
				for i in _ids.size():
					if _can_use(slot, _ids[i]) and _barred(_ids[i]) == "":
						pool.append(i)
				if pool.is_empty():
					return
				_point(slot, pool.pick_random())
			elif p["char"] == "":
				return
			var barred := _barred(p["char"])
			if barred != "":
				_say(barred)
				return
			if not _can_use(slot, p["char"]):
				if Kit.custom_slot(p["char"]) >= 0:
					_open_creator(p["char"])
				else:
					Kit.ui_sound(&"error")
				return
			var more: bool = p["kind"] == "human" and Kit.custom_slot(p["char"]) < 0 and _owned(p["char"]).size() > 1
			# The room answers a loadout with the current ready flags, so it goes out before the state changes.
			_refused = false
			_loadout_changed(slot)
			if _refused:
				return
			p["state"] = Pick.VARIANT if more else Pick.READY
			Kit.ui_sound(&"confirm" if more else &"ready")
		Pick.VARIANT:
			p["state"] = Pick.READY
			Kit.ui_sound(&"ready")
		Pick.READY:
			return
	if p["state"] == Pick.READY:
		_sides[slot].preview.play_combo()
		if p["kind"] == "human" and slot == 0 and mode != "online":
			var own := Kit.custom_slot(p["char"]) >= 0
			_last_custom = p["char"] if own else ""
			if not own:
				Kit.node("Save").call("equip", p["char"], p["rarity"])
		if mode == "online":
			Kit.node("Net").call("set_ready", true)
		elif slot == 0 and players[1]["kind"] == "cpu":
			players[1]["state"] = Pick.BROWSE
			if players[1]["char"] == p["char"] and not _is_starter() or _barred(players[1]["char"]) != "":
				_point(1, _opponent_index(int(p["index"])))
	_refresh()
	if mode != "online" and players.all(func(q: Dictionary) -> bool: return q["state"] == Pick.READY):
		await get_tree().create_timer(0.45).timeout
		if is_inside_tree() and step == Step.FIGHTERS and players.all(func(q: Dictionary) -> bool: return q["state"] == Pick.READY):
			_go_step(Step.ARENA)


## Undoes one choice. False when there is nothing left to undo.
func _cancel(slot: int) -> bool:
	if _online_setup:
		_toggle_online_setup()
		return true
	if step == Step.LEAVING:
		return true
	if step == Step.ARENA:
		Kit.ui_sound(&"back")
		for p in players:
			if mode == "local" or p["kind"] == "cpu":
				p["state"] = Pick.BROWSE
		_go_step(Step.FIGHTERS)
		return true
	if slot < 0:
		return false
	var q := players[slot]
	match q["state"]:
		Pick.READY:
			q["state"] = Pick.BROWSE
			if mode == "online":
				Kit.node("Net").call("set_ready", false)
		Pick.VARIANT:
			q["state"] = Pick.BROWSE
		Pick.BROWSE:
			if q["kind"] == "cpu":
				q["state"] = Pick.JOIN
				players[0]["state"] = Pick.BROWSE
			elif mode == "local":
				q["state"] = Pick.JOIN
				q["device"] = ""
			else:
				return false
		_:
			return false
	Kit.ui_sound(&"back")
	_refresh()
	return true


## The slot the mouse works for: the first player who is not ready.
func _mouse_slot() -> int:
	if mode != "local":
		return _active_slot("any")
	for i in players.size():
		if players[i]["state"] in [Pick.BROWSE, Pick.VARIANT]:
			return i
	return -1


func _on_hover(i: int) -> void:
	var slot := _mouse_slot()
	if slot < 0 or step != Step.FIGHTERS or players[slot]["state"] != Pick.BROWSE or players[slot]["index"] == i:
		return
	Kit.ui_sound(&"move")
	_point(slot, i)
	_loadout_changed(slot)
	_refresh()


func _on_click(i: int) -> void:
	var slot := _mouse_slot()
	if slot < 0 and mode == "local":
		if T.mobile and players[0]["state"] != Pick.JOIN:
			_say("Player 2 needs a controller or keyboard. For one player, choose Single Player.")
			return
		_join("kb1" if players[0]["state"] == Pick.JOIN else "kb2")
		return
	if slot < 0 or step != Step.FIGHTERS:
		return
	if players[slot]["state"] == Pick.READY:
		_cancel(slot)
	if players[slot]["state"] == Pick.VARIANT and players[slot]["index"] == i:
		_accept(slot)
		return
	if players[slot]["index"] != i:
		_point(slot, i)
	players[slot]["state"] = Pick.BROWSE
	_accept(slot)


func _on_variant_clicked(rarity: String, slot: int) -> void:
	if players[slot]["kind"] == "human" and step == Step.FIGHTERS and players[slot]["state"] != Pick.READY:
		_set_variant(slot, rarity)


# ---- Steps ----

func _go_step(to: Step) -> void:
	step = to
	_slide(1.0 if to == Step.ARENA else 0.0)
	if to == Step.ARENA:
		Kit.ui_sound(&"confirm")
	_refresh()


func _slide(to: float) -> void:
	if _tween != null:
		_tween.kill()
	if Kit.reduced_motion():
		_k = to
		_layout()
		return
	_tween = create_tween()
	_tween.tween_method(func(v: float) -> void:
		_k = v
		_layout(), _k, to, 0.34).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func build_config() -> Dictionary:
	var s := _setup.values()
	var list: Array = []
	for i in players.size():
		var p := players[i]
		var player_name := "Player %d" % (i + 1)
		if p["kind"] == "cpu":
			player_name = "Dummy" if mode == "training" else "CPU"
		elif i == 0:
			player_name = str(Kit.node("Save").call("username"))
		var row := {"name": player_name, "kind": p["kind"], "local_slot": i if p["kind"] == "human" else -1,
			"team": int(p.get("team", 0)), "difficulty": s.get("difficulty", "normal")}
		row.merge(Kit.player_fields(str(p["char"]), str(p["rarity"]), p["kind"] == "human"))
		list.append(row)
	var arena := str(s["arena"])
	if arena == "random":
		var arenas: PackedStringArray = Kit.content().call("arena_ids")
		arena = arenas[randi_range(0, arenas.size() - 1)] if not arenas.is_empty() else "dojo"
	return {
		"seed": randi() & 0x7fffffff, "arena": arena, "stocks": s["stocks"], "time": s["time"], "balanced": s["balanced"],
		"weapons": s["weapons"], "weapon_interval": s["weapon_interval"],
		"ultimates": s.get("ultimates", true), "bonuses": s.get("bonuses", true), "friendly_fire": s.get("friendly_fire", false),
		"no_george": s["no_george"], "custom_fighters": s["custom_fighters"],
		"mode": mode, "difficulty": s["difficulty"], "players": list,
	}


func _start() -> void:
	if step != Step.ARENA or not _enforce_rules():
		return
	step = Step.LEAVING
	_remember_rules()
	Kit.ui_sound(&"ready")
	if mode == "solo" and not _is_starter():
		Kit.node("Save").get("profile")["last_difficulty"] = _setup.values()["difficulty"]
		Kit.node("Save").call("mark_dirty")
	if mode == "local":
		var controls := Kit.node("Controls")
		for i in players.size():
			var d := str(players[i]["device"])
			controls.call("assign", i, {"type": "pad", "id": int(d.substr(3))} if d.begins_with("pad") else {"type": "keyboard", "profile": d})
	for s in _sides:
		s.preview.play_combo()
	_front.queue_redraw()
	if not Kit.reduced_motion():
		await get_tree().create_timer(0.35).timeout
	Kit.node("App").call("start_match", build_config())


# ---- Online ----

func _loadout_changed(slot: int) -> void:
	if mode == "online" and players[slot]["kind"] == "human":
		_send_loadout()


func _send_loadout() -> void:
	var p := players[int(Kit.node("Net").call("local_slot"))]
	var key := str(p["char"])
	# An excluded or missing fighter can be looked at, but the room never hears of it.
	if key == Roster.RANDOM or key == "" or _barred(key) != "":
		return
	var custom := Kit.custom_data(key)
	if not custom.is_empty():
		Kit.node("Net").call("set_loadout", custom["base"], "standard", custom)
	elif Kit.custom_slot(key) < 0 and bool(Kit.node("Save").call("owns", key, p["rarity"])):
		Kit.node("Net").call("set_loadout", key, p["rarity"])


func _on_lobby(lobby: Dictionary) -> void:
	if mode != "online":
		return
	var me := int(Kit.node("Net").call("local_slot"))
	# Rules first: they decide which fighters the rows below may show.
	_setup.arena_note = str({"vote": "Arena vote", "random": "Random arena"}.get(lobby.get("settings", {}).get("arena_mode"), ""))
	_setup.apply(lobby.get("settings", {}))
	for i in players.size():
		players[i]["kind"] = "human" if i == me else "remote"
		var row := {}
		for r: Dictionary in lobby.get("players", []):
			if int(r.get("slot", -1)) == i:
				row = r
		var p := players[i]
		p["name"] = str(row.get("name", ""))
		if i == me:
			if p["state"] == Pick.JOIN:
				p["state"] = Pick.BROWSE
			if _barred(p["char"]) != "" and p["state"] != Pick.BROWSE:
				# A new rule took the fighter away. The host has already put an allowed one in the room.
				# App says why, from Net.loadout_rejected.
				p["state"] = Pick.BROWSE
				var at := _roster.ids.find(str(row.get("char", "")))
				_point(i, at if at >= 0 and _barred(_roster.ids[at]) == "" else _start_index("", i))
				continue
			# The room decides. A late answer can undo a choice for a moment, and the next one restores it.
			if row.has("ready") and p["state"] in [Pick.READY, Pick.BROWSE]:
				p["state"] = Pick.READY if bool(row["ready"]) else Pick.BROWSE
			continue
		if row.is_empty() or not bool(row.get("connected", true)):
			p["state"] = Pick.JOIN
			p["char"] = ""
			continue
		p["char"] = str(row.get("char", ""))
		p["rarity"] = str(row.get("rarity", "standard"))
		p["gear"] = row.get("gear", {}).duplicate(true)
		p.erase("custom")
		if row.get("custom") is Dictionary and not (row["custom"] as Dictionary).is_empty():
			p["custom"] = (row["custom"] as Dictionary).duplicate(true)
		p["index"] = maxi(0, _ids.find(p["char"]))
		p["state"] = Pick.READY if bool(row.get("ready", false)) else Pick.BROWSE
	_refresh()


## The host refused a choice, or a new rule replaced it.
## App tells the player why. Here it only keeps them from being ready with a fighter the room does not have.
func _on_rejected(_kind: String, _message: String) -> void:
	_refused = true


func _toggle_online_setup() -> void:
	_online_setup = not _online_setup
	Kit.ui_sound(&"confirm" if _online_setup else &"back")
	_slide(1.0 if _online_setup else 0.0)
	_refresh()


func _fit_header() -> void:
	if size.x > 100.0 and _setup != null:
		Kit.fit(_title, _title.text, &"h2", _title.size.x - 8.0)
		Kit.fit(_summary, _setup.summary(), &"label", _summary.size.x, 16)


# ---- Match rules in the fighter step ----

## No George Mode is always in view, because it decides who can be chosen at all.
func _rule_button() -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "Master George is far stronger than everybody else. This rule keeps him, or both Georges, out of the match."
	for s: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		b.add_theme_stylebox_override(s, StyleBoxEmpty.new())
	b.pressed.connect(_step_george.bind(1))
	b.mouse_entered.connect(b.queue_redraw)
	b.mouse_exited.connect(b.queue_redraw)
	b.draw.connect(_draw_rule)
	return b


func _can_edit_rules() -> bool:
	return mode != "online" or bool(Kit.node("Net").call("is_host"))


func _refresh_rule() -> void:
	_rule.disabled = not _can_edit_rules() or step == Step.LEAVING
	_rule.queue_redraw()


func _draw_rule() -> void:
	var r := Rect2(Vector2.ZERO, _rule.size)
	var rule := int(_setup.values()["no_george"])
	var on := rule > 0
	_rule.draw_rect(r, T.INK_4 if _rule.is_hovered() and not _rule.disabled else T.INK_2)
	_rule.draw_rect(Rect2(0, 0, 6, r.size.y), T.RED if on else T.PAPER_MUTE)
	_rule.draw_rect(r, T.RED if on else T.LINE, false, 2.0)
	var f := T.font(&"display")
	var title := "NO GEORGE MODE"
	var px := mini(T.scaled(22), 24)
	var y := r.size.y * 0.5 + (f.get_ascent(px) - f.get_descent(px)) * 0.5
	_rule.draw_string(f, Vector2(18, y), title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, T.PAPER)
	var x := 32.0 + f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var text := Kit.no_george_text(rule)
	var small := Kit.fit_px(f, text, px, r.size.x - x - 12.0)
	_rule.draw_string(f, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, small, T.GOLD if on else T.PAPER_DIM)


func _step_george(dir: int) -> void:
	if step == Step.LEAVING:
		return
	if not _can_edit_rules():
		_say("Only the host can change No George Mode.")
		return
	_setup.step_rule("no_george", dir)


## Takes back every choice that the rules no longer allow. True when all choices may stay.
func _enforce_rules() -> bool:
	var fine := true
	for i in players.size():
		var p := players[i]
		if p["kind"] == "remote" or not p["state"] in [Pick.VARIANT, Pick.READY]:
			continue
		var why := _barred(p["char"])
		if why == "":
			continue
		if fine:
			_say(why)
		fine = false
		p["state"] = Pick.BROWSE
		if mode == "online":
			Kit.node("Net").call("set_ready", false)
	if not fine and step == Step.ARENA:
		_go_step(Step.FIGHTERS)
	return fine


## The rule is a preference, so the next match and the custom match screen start with it.
func _remember_rules() -> void:
	var rules := Setup.Model.saved()
	rules["no_george"] = _setup.values()["no_george"]
	Setup.Model.remember(rules)


func _open_creator(key: String) -> void:
	var slot := Kit.custom_slot(key)
	if slot < 0 or step != Step.FIGHTERS:
		return
	Kit.ui_sound(&"confirm")
	_last_custom = key
	Kit.node("App").call("goto", &"creator", {"slot": slot, "from": "select"})


func _on_settings_changed() -> void:
	_fit_header()
	_enforce_rules()
	_refresh()
	if mode == "online" and bool(Kit.node("Net").call("is_host")):
		# Room settings own online weapon spawns. Send only the settings editable here.
		var v := _setup.values()
		if v["arena"] != Kit.node("Net").get("lobby").get("settings", {}).get("arena", v["arena"]):
			# Picking an arena here replaces the vote or the random choice.
			Kit.node("Net").call("set_match_settings", {"arena_mode": "host"})
		Kit.node("Net").call("set_match_settings", {"stocks": v["stocks"], "time": v["time"], "arena": v["arena"], "balanced": v["balanced"],
			"no_george": v["no_george"], "custom_fighters": v["custom_fighters"]})


# ---- Drawing ----

func _process(delta: float) -> void:
	_clock += delta
	if step == Step.FIGHTERS and int(_clock * 30.0) != int((_clock - delta) * 30.0):
		_stage.queue_redraw()


func floor_y() -> float:
	return _stage.size.y - 64.0


## The dojo at night: a lit paper screen behind the fighters and boards that run to the viewer.
func _draw_stage() -> void:
	var s := _stage.size
	var c := s.x * 0.5
	var fy := floor_y()
	_stage.draw_rect(Rect2(Vector2.ZERO, s), T.INK)
	var ww := minf(620.0, s.x * 0.34)
	var top := 0.0
	var lit := Color("3a1512")
	var glow := 0.94 + 0.06 * sin(_clock * 1.3)
	_stage.draw_polygon(PackedVector2Array([Vector2(c - ww * 0.5, top), Vector2(c + ww * 0.5, top), Vector2(c + ww * 0.5, fy - 6), Vector2(c - ww * 0.5, fy - 6)]),
		PackedColorArray([Color(lit.darkened(0.55)), Color(lit.darkened(0.55)), Color(lit * glow, 1.0), Color(lit * glow, 1.0)]))
	var bar := Color("120b0c")
	for i in 9:
		var x := c - ww * 0.5 + ww * float(i) / 8.0
		_stage.draw_line(Vector2(x, top), Vector2(x, fy - 6), bar, 9.0 if i % 4 == 0 else 4.0)
	var rows := maxi(3, roundi(fy / 92.0))
	for i in rows + 1:
		var y := (fy - 6.0) * float(i) / float(rows)
		_stage.draw_line(Vector2(c - ww * 0.5, y), Vector2(c + ww * 0.5, y), bar, 4.0)
	_stage.draw_rect(Rect2(0, fy - 6, s.x, s.y - fy + 6), Color("17100f"))
	for i in 25:
		var t := (float(i) - 12.0) / 12.0
		_stage.draw_line(Vector2(c + t * s.x * 0.36, fy - 6), Vector2(c + t * s.x * 0.78, s.y), Color(0, 0, 0, 0.55), 2.0, true)
	_stage.draw_line(Vector2(0, fy - 6), Vector2(s.x, fy - 6), Color("4a2a22"), 2.0)


## Height lines between the fighters. They read against each other because both share one floor and one scale.
func _draw_front() -> void:
	if players.size() < 2:
		return
	var ids: Array[String] = []
	var sheets: Array[Dictionary] = []
	for p in players:
		var sheet := _sheet_of(p)
		sheets.append(sheet)
		ids.append("" if (p["state"] == Pick.JOIN and p["kind"] != "cpu") or sheet.is_empty() else str(p["char"]))
	var c := _front.size.x * 0.5
	var fy := floor_y()
	var f := T.font(&"num")
	var zoom := _sides[0].preview_zoom()
	var tops: Array[float] = [-1.0, -1.0]
	for i in 2:
		if ids[i] != "":
			tops[i] = fy - float(sheets[i].get("height_cm", 170)) * zoom
	var both := ids[0] != "" and ids[1] != ""
	var a := 1.0 - _k
	# Weapons and ultimates use a wider framing. Restore the ruler when both previews
	# are on the same scale again.
	if a > 0.02 and not _sides[0].preview.is_wide() and not _sides[1].preview.is_wide():
		for i in 2:
			if ids[i] == "":
				continue
			var x0: float = _sides[i].fighter_x()
			var dir := 1.0 if i == 0 else -1.0
			var y := tops[i]
			var end := c + (56.0 * dir if both else 40.0 * dir)
			T.draw_stitch(_front, Vector2(x0 - 70.0 * dir, y), Vector2(end, y), Color(Kit.player_color(i).lightened(0.25), 0.9 * a), 2.0)
			var text := "%d cm" % int(sheets[i].get("height_cm", 170))
			var ly := y - 18.0
			if both and absf(tops[0] - tops[1]) < 34.0 and tops[i] >= tops[1 - i] and (tops[0] != tops[1] or i == 1):
				ly = y + 18.0
			if both and i == 1 and tops[0] == tops[1]:
				continue
			Kit.text_c(_front, f, Vector2(c, ly), text, T.scaled(26), Color(T.PAPER, a))
		if both and absf(tops[0] - tops[1]) >= 60.0:
			var y0 := minf(tops[0], tops[1]) + 6.0
			var y1 := maxf(tops[0], tops[1]) - 38.0
			_front.draw_line(Vector2(c, y0), Vector2(c, y1), Color(T.PAPER, 0.5 * a), 2.0)
	if _k > 0.05:
		Kit.text_c(_front, T.font(&"poster"), Vector2(c, _front.size.y * 0.4), "VS", 128, Color(T.PAPER, _k))
