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
const BAND_H := 204.0
const SETUP_H := 480.0
const FOOT_H := 66.0
const TITLES := {"online": "Online match", "solo": "Single player", "local": "Local versus", "training": "Training"}
const FALLBACK := "noel"

var bg: StringName = &"none"
var mode := "solo"
var step: Step = Step.FIGHTERS
## Per slot: {state, index, char, rarity, device, kind}
var players: Array[Dictionary] = []

var _reader := Reader.new()
var _ids: PackedStringArray = []
var _sides: Array[Half] = []
var _stage: Control
var _front: Control
var _roster: Roster
var _setup: Setup
var _head: Control
var _title: Label
var _summary: Label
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
		var id := str(eq.get("char", FALLBACK)) if i == 0 or mode == "local" else ""
		if mode == "online" and p["kind"] == "human":
			id = str(eq.get("char", FALLBACK))
		p["index"] = maxi(0, _ids.find(id))
		if i == 1 and mode != "online" and mode != "local":
			p["index"] = _opponent_index(int(players[0]["index"]))
		players.append(p)
		_point(i, p["index"])
	if mode == "online":
		var net := Kit.node("Net")
		net.connect("lobby_changed", _on_lobby)
		_on_lobby(net.get("lobby"))
		_send_loadout()
	_layout()
	_refresh()


func leave() -> void:
	if mode == "online" and step != Step.LEAVING and Kit.node("Net").get("state") == 4:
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
	_title.size = Vector2(w * 0.45, 60)
	_summary.position = Vector2(w * 0.45, 22)
	_summary.size = Vector2(w * 0.55 - 48.0, 46)
	_fit_header()
	_stage.position = Vector2(0, HEAD_H)
	_stage.size = Vector2(w, h - HEAD_H - band - FOOT_H)
	_front.size = _stage.size
	for i in 2:
		_sides[i].position = Vector2(w * 0.5 * float(i), 0)
		_sides[i].size = Vector2(w * 0.5, _stage.size.y)
		_sides[i].compact = _k
	_roster.position = Vector2(0, h - FOOT_H - BAND_H)
	_roster.size = Vector2(w, BAND_H)
	_roster.modulate.a = 1.0 - _k
	_roster.visible = _k < 0.99
	_setup.position = Vector2(0, h - FOOT_H - band)
	_setup.size = Vector2(w, SETUP_H)
	_setup.modulate.a = _k
	_setup.visible = _k > 0.01
	_prompts.position = Vector2(48, h - FOOT_H + 12.0)
	_prompts.size = Vector2(w - 96.0, 42)
	_stage.queue_redraw()
	_front.queue_redraw()


# ---- State ----

func _owned(id: String) -> PackedStringArray:
	return Kit.node("Save").call("owned_rarities", id)


func _can_use(slot: int, id: String) -> bool:
	# Only a local human draws from this device's inventory.
	return players[slot]["kind"] != "human" or bool(Kit.node("Save").call("owns", id))


## True until a crate has added a second fighter. The starter is weak by design, so the first matches suggest an even opponent.
func _is_starter() -> bool:
	return (Kit.node("Save").call("owned_characters") as PackedStringArray).size() <= 1


## Suggested opponent: the starter against itself at first, later any other fighter.
func _opponent_index(own: int) -> int:
	if _is_starter() or _ids.size() < 2:
		return own
	return (own + randi_range(1, _ids.size() - 1)) % _ids.size()


## Moves a cursor and shows what it points at.
func _point(slot: int, index: int) -> void:
	var p := players[slot]
	p["index"] = index
	var id := _roster.ids[index] if index < _roster.ids.size() else ""
	p["char"] = id
	if id != Roster.RANDOM and id != "":
		p["rarity"] = "standard" if p["kind"] == "cpu" else Kit.preferred_rarity(id)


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
			who = "%s  %s" % [tag, Reader.device_label(p["device"])]
		var random := id == Roster.RANDOM
		var hint := ""
		if st == Pick.JOIN:
			hint = "Press Space, Enter or a gamepad button to join" if mode == "local" else "Waiting for the other player"
		elif random:
			hint = "Random fighter"
		# The opponent already stands there while player 1 chooses, so heights compare from the first moment.
		var hide: bool = (st == Pick.JOIN and p["kind"] != "cpu") or random or id == ""
		_sides[i].show_state({
			"ghost": id if st == Pick.JOIN and mode == "local" else "", "char": "" if hide else id, "rarity": p["rarity"], "tag": who, "hint": hint,
			"locked": not hide and not _can_use(i, id),
			"gear": Kit.gear_for(id) if p["kind"] == "human" else p.get("gear", {}),
			"owned": PackedStringArray([p["rarity"]]) if p["kind"] != "human" else _owned(id),
		})
		_sides[i].picker.focused = st == Pick.VARIANT
		_sides[i].set_ready_mark(st == Pick.READY)
		cursors.append({"index": -1 if st == Pick.JOIN else p["index"], "color": Kit.player_color(i), "tag": tag})
	var locked := {}
	for id in _ids:
		locked[id] = not _can_use(maxi(0, _active_slot("any")) if mode != "local" else 0, id)
	_roster.locked = locked
	_roster.cursors = cursors
	_roster.queue_redraw()
	_title.text = "%s: %s" % [TITLES.get(mode, "Match"), "choose your fighter" if step == Step.FIGHTERS and not _online_setup else "arena and rules"]
	_fit_header()
	_front.queue_redraw()
	_refresh_prompts()


func _refresh_prompts() -> void:
	var a := _active_slot("any") if mode != "local" else 0
	var list: Array = []
	if step == Step.ARENA or _online_setup:
		list = [[&"nav", "Change"], [&"ui_accept", "Done" if _online_setup else "Choose / Start", _start if not _online_setup else _toggle_online_setup], [&"menu_tab_next", "Arena page", func() -> void: _setup.command("page_next")], [&"ui_cancel", "Back", func() -> void: handle_back()]]
	else:
		var st: Pick = players[maxi(0, a)]["state"]
		var picking := st == Pick.VARIANT
		list.append([&"nav_h", "Variant" if picking else "Fighter"])
		list.append([&"ui_accept", "Ready" if picking else "Choose", func() -> void: _command(_mouse_slot(), "accept")])
		list.append([&"menu_alt", "Preview moves", func() -> void: _command(_mouse_slot(), "preview")])
		if mode == "online" and bool(Kit.node("Net").call("is_host")):
			list.append([&"menu_extra", "Arena and rules", _toggle_online_setup])
		elif mode != "online":
			list.append([&"menu_extra", "Favorite", func() -> void: _toggle_favorite(_mouse_slot())])
		list.append([&"ui_cancel", "Back", func() -> void: handle_back()])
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
			if mode == "online" and bool(Kit.node("Net").call("is_host")):
				_toggle_online_setup()
			elif mode != "online":
				_toggle_favorite(slot)


func _toggle_favorite(slot: int) -> void:
	if slot < 0 or slot >= players.size():
		return
	var p := players[slot]
	var save := Kit.node("Save")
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
					if _can_use(slot, _ids[i]):
						pool.append(i)
				if pool.is_empty():
					return
				_point(slot, pool.pick_random())
			elif p["char"] == "":
				return
			if not _can_use(slot, p["char"]):
				Kit.ui_sound(&"error")
				return
			var more: bool = p["kind"] == "human" and _owned(p["char"]).size() > 1
			# The room answers a loadout with the current ready flags, so it goes out before the state changes.
			_loadout_changed(slot)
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
			Kit.node("Save").call("equip", p["char"], p["rarity"])
		if mode == "online":
			Kit.node("Net").call("set_ready", true)
		elif slot == 0 and players[1]["kind"] == "cpu":
			players[1]["state"] = Pick.BROWSE
			if players[1]["char"] == p["char"] and not _is_starter():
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
		list.append({"name": player_name, "char": p["char"], "rarity": p["rarity"], "kind": p["kind"], "local_slot": i if p["kind"] == "human" else -1,
			"gear": Kit.gear_for(str(p["char"])) if p["kind"] == "human" else {}, "team": int(p.get("team", 0)), "difficulty": s.get("difficulty", "normal")})
	var arena := str(s["arena"])
	if arena == "random":
		var arenas: PackedStringArray = Kit.content().call("arena_ids")
		arena = arenas[randi_range(0, arenas.size() - 1)] if not arenas.is_empty() else "dojo"
	return {
		"seed": randi() & 0x7fffffff, "arena": arena, "stocks": s["stocks"], "time": s["time"], "balanced": s["balanced"],
		"weapons": s["weapons"], "weapon_interval": s["weapon_interval"],
		"ultimates": s.get("ultimates", true), "bonuses": s.get("bonuses", true), "friendly_fire": s.get("friendly_fire", false),
		"mode": mode, "difficulty": s["difficulty"], "players": list,
	}


func _start() -> void:
	if step != Step.ARENA:
		return
	step = Step.LEAVING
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
	if p["char"] != Roster.RANDOM and p["char"] != "" and bool(Kit.node("Save").call("owns", p["char"], p["rarity"])):
		Kit.node("Net").call("set_loadout", p["char"], p["rarity"])


func _on_lobby(lobby: Dictionary) -> void:
	if mode != "online":
		return
	var me := int(Kit.node("Net").call("local_slot"))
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
		p["index"] = maxi(0, _ids.find(p["char"]))
		p["state"] = Pick.READY if bool(row.get("ready", false)) else Pick.BROWSE
	_setup.apply(lobby.get("settings", {}))
	_refresh()


func _toggle_online_setup() -> void:
	_online_setup = not _online_setup
	Kit.ui_sound(&"confirm" if _online_setup else &"back")
	_slide(1.0 if _online_setup else 0.0)
	_refresh()


func _fit_header() -> void:
	if size.x > 100.0 and _setup != null:
		Kit.fit(_title, _title.text, &"h2", size.x * 0.45 - 68.0)
		Kit.fit(_summary, _setup.summary(), &"label", size.x * 0.55 - 48.0, 16)


func _on_settings_changed() -> void:
	_fit_header()
	if mode == "online" and bool(Kit.node("Net").call("is_host")):
		# Room settings own online weapon spawns. Send only the settings editable here.
		var v := _setup.values()
		Kit.node("Net").call("set_match_settings", {"stocks": v["stocks"], "time": v["time"], "arena": v["arena"], "balanced": v["balanced"]})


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
	for p in players:
		var id := str(p["char"])
		ids.append("" if (p["state"] == Pick.JOIN and p["kind"] != "cpu") or id == Roster.RANDOM else id)
	var c := _front.size.x * 0.5
	var fy := floor_y()
	var f := T.font(&"num")
	var zoom := _sides[0].preview_zoom()
	var tops: Array[float] = [-1.0, -1.0]
	for i in 2:
		if ids[i] != "":
			tops[i] = fy - float(Kit.character(ids[i]).get("height_cm", 170)) * zoom
	var both := ids[0] != "" and ids[1] != ""
	var a := 1.0 - _k
	# Long weapons use a wider framing. Restore the ruler when both previews
	# are on the same scale again.
	if a > 0.02 and _sides[0].preview.equipment_mode != "weapon" and _sides[1].preview.equipment_mode != "weapon":
		for i in 2:
			if ids[i] == "":
				continue
			var x0: float = _sides[i].fighter_x()
			var dir := 1.0 if i == 0 else -1.0
			var y := tops[i]
			var end := c + (56.0 * dir if both else 40.0 * dir)
			T.draw_stitch(_front, Vector2(x0 - 70.0 * dir, y), Vector2(end, y), Color(Kit.player_color(i).lightened(0.25), 0.9 * a), 2.0)
			var text := "%d cm" % int(Kit.character(ids[i]).get("height_cm", 170))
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
