extends "res://UI/widgets/screen.gd"
## Minigames have their own results and room clock. Never enter the combat router.
const Game := preload("res://Scripts/minigames/round.gd")
const Room := preload("res://Scripts/minigames/room.gd")
const Record := preload("res://Scripts/minigames/record.gd")
const Court := preload("res://UI/Screens/minigames_court.gd")
const Poster := preload("res://UI/Screens/minigames_poster.gd")
const Code := preload("res://UI/widgets/code_entry.gd")
const UpdatePrompt := preload("res://UI/widgets/update_prompt.gd")
const CAST := ["kyle","natalie","jovanni","noel","gavin","annemarie","logan","mason","jonathan","kaden","nolan","isaiah","owen"]
const UNIT := ["points","hits","seconds","ring-outs"]
const INSET := 94.0
const BOARD := Vector2(1920,1080)
const MUTED := Color("c5b9af")
const TILE := Color("151116")

var keep_history := true
var page := ""
var mode := "dojo"
var paired := false
var count := 4
var humans := 1
var layout := 0
var roster := []
var room: Room
var game: Game
var court: Court
var _root: Control
var _sheet: Control
var _first: Control
var _cards: Array[Poster] = []
var _rule: Label
var _caption: Label
var _code: Code
var _connecting := false
var _closing := false
var _confirm := false
var _mine := 0
var _activity := 0
var _reward := 0
var _picks := {}
var _refresh := false
var _result_mode := ""
var _result_roster := []
var _button_index := 0


func _ready() -> void:
	bg = &"dim"
	theme = T.theme()
	_root = Control.new()
	add_child(_root)
	_root.size = BOARD
	resized.connect(_center)
	_center()
	Net.state_changed.connect(_state_changed)
	Net.lobby_changed.connect(_lobby_changed)
	Net.room_error.connect(_error)
	Controls.pads_changed.connect(_devices_changed)
	Controls.device_lost.connect(_device_lost)
	Controls.pause_pressed.connect(_pause_key)
	Controls.prompts_changed.connect(_refresh_prompts)


func _center() -> void:
	if _root:
		_root.position = (size-BOARD)*0.5


func enter(args: Dictionary) -> void:
	App.clear_history()
	Controls.use_single_player_devices()
	if args.get("mode","") in Game.MODES:
		mode = args.mode
	if Net.lobby.get("minigames",false):
		_attach()
	elif args.has("code"):
		_join()
		_code.set_code(str(args.code))
	else:
		_home()


func leave() -> void:
	_closing = true
	_disconnect()
	Controls.use_single_player_devices()


func first_focus() -> Control:
	return _first if is_instance_valid(_first) else null


func _place(c: Control, x: float, y: float, w: float, h: float) -> Control:
	_sheet.add_child(c)
	c.position = Vector2(x,y)
	c.size = Vector2(w,h)
	return c


func _block(x: float,y: float,w: float,h: float,color: Color = TILE) -> void:
	var c := ColorRect.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.color = color
	_place(c,x,y,w,h)


func _label(s: String,x: float,y: float,w: float,h: float,px: int,col: Color = T.PAPER,font: StringName = &"display",wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = s
	l.clip_text = true
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override(&"font",T.font(font))
	l.add_theme_color_override(&"font_color",col)
	var scaled := mini(roundi(px*T.text_scale()),roundi(px*1.12))
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		var needed := T.font(font).get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,scaled).x
		if needed > w:
			scaled = maxi(18,floori(scaled*w/needed))
	l.add_theme_font_size_override(&"font_size",scaled)
	_place(l,x,y,w,h)
	return l


func _button(s: String,x: float,y: float,w: float,cb: Callable,primary: bool = false,disabled: bool = false) -> Button:
	var b := Btn.make(s,&"primary" if primary else &"secondary",cb)
	b.disabled = disabled
	b.name = "Choice%d" % _button_index
	_button_index += 1
	_sheet.add_child(b)
	b.clip_text = true
	b.add_theme_font_size_override(&"font_size",mini(33,roundi(30*T.text_scale())))
	for state: StringName in [&"normal",&"hover",&"pressed",&"disabled"]:
		var box := b.get_theme_stylebox(state).duplicate() as StyleBox
		box.content_margin_left = 12
		box.content_margin_right = 12
		box.content_margin_top = 6
		box.content_margin_bottom = 6
		b.add_theme_stylebox_override(state,box)
	b.position = Vector2(x,y)
	b.size = Vector2(w,72)
	return b


func _begin(id: String, title: String = "") -> void:
	_button_index = 0
	_first = null
	_cards.clear()
	if is_instance_valid(_sheet):
		_root.remove_child(_sheet)
		_sheet.queue_free()
	_sheet = Control.new()
	_root.add_child(_sheet)
	_sheet.size = BOARD
	page = id
	if id == "play":
		return
	_block(0,0,1920,1080,Color(T.INK,0.72))
	_block(INSET,54,9,70,T.RED_HOT)
	_label(title.to_upper(),128,34,1020,104,73,T.PAPER,&"poster")
	var stats := Record.summary(Save.profile)
	_label("%d WINS    /    %d PLAYED" % [stats.wins,stats.played],1195,55,335,70,27,MUTED,&"num")
	_button("Back" if room == null else "Leave room",1576,52,250,App.back)
	_block(INSET,150,1732,2,T.LINE)
	_block(INSET,977,1732,2,T.LINE)
	_label("MINIGAMES     /     2 – 6 PLAYERS",INSET,987,560,60,23,T.PAPER_DIM,&"strong")
	var footer_line := "Use your fight bindings   ·   Keyboard or controller"
	if T.mobile:
		footer_line = "Touch controls for P1   ·   Add a controller or keyboard for local play"
	if room:
		footer_line = "Private room   /   %s" % str(Net.lobby.get("code",""))
	var tail := _label(footer_line,720,987,1106,60,23,T.PAPER_DIM,&"strong")
	tail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _focus(c: Control) -> void:
	_first = c
	if c and not App.is_blocked() and c.is_inside_tree():
		c.grab_focus()


func _home() -> void:
	_begin("home","Minigames")
	for i in Game.MODES.size():
		var card := Poster.new()
		card.setup(i)
		_place(card,INSET+i*437,188,421,398)
		_cards.append(card)
		card.focus_entered.connect(_select.bind(i))
		card.pressed.connect(_local.bind(i))
	_block(INSET,615,1732,193,Color(TILE,0.95))
	_caption = _label("",128,633,1630,50,33)
	_rule = _label("",128,687,1638,93,26,MUTED,&"body",true)
	_select(Game.MODES.find(mode))
	_button("Play local",INSET,849,421,_local.bind(-1),true)
	_button("Create private room",531,849,421,_connect_room.bind(""))
	_button("Join with code",968,849,421,_join)
	_button("My records",1405,849,421,_stats)
	_focus(_cards[Game.MODES.find(mode)])


func _select(i: int) -> void:
	mode = Game.MODES[i]
	for c: Poster in _cards:
		c.selected = c.index == i
		c.queue_redraw()
	_caption.text = "%s     /     %s" % [Game.TITLES[i].to_upper(),_format()]
	_rule.text = Game.RULES[i]


func _format() -> String:
	return "RED VS BLUE" if _teams() else "FREE FOR ALL"


func _teams() -> bool:
	return mode == "dodge" or (mode != "lava" and paired)


func _local(i: int) -> void:
	if i >= 0:
		mode = Game.MODES[i]
	_setup()


func _join() -> void:
	_begin("join","Join a room")
	_block(352,248,1216,574)
	_label("PRIVATE MINIGAMES",596,312,800,76,48)
	_label("Enter the host’s six-character room code.",596,399,820,57,27,MUTED,&"body")
	_code = Code.new()
	_place(_code,596,484,728,132)
	var b := _button("Join room",596,664,350,func() -> void: _connect_room(_code.code()),true,true)
	_code.code_changed.connect(func(_value: String) -> void: b.disabled = not _code.is_complete())
	_code.completed.connect(_connect_room)
	_button("Paste code",974,664,350,func() -> void:
		_code.set_code(DisplayServer.clipboard_get())
		_code.grab_focus())
	_focus(_code)


func _connect_room(code: String) -> void:
	if _connecting or room != null:
		return
	if UpdatePrompt.required_for_online():
		UpdatePrompt.open()
		return
	_connecting = true
	_begin("connect","Private room")
	_label("Opening your room…" if code.is_empty() else "Joining the room…",544,414,970,90,62)
	_focus(_button("Cancel",544,571,320,App.back))
	if code.is_empty():
		Net.create_room({"minigames":true})
	else:
		Net.join_room(code)


func _state_changed(state: int) -> void:
	if _closing:
		return
	if _connecting and state in [Net.S.WAITING,Net.S.LOBBY]:
		if Net.lobby.get("minigames",false):
			_attach()
		elif state == Net.S.LOBBY:
			_disconnect()
			_home()
			App.toast("This code belongs to another mode. Join from Play Online.",&"error")
	elif state == Net.S.OFFLINE and room:
		_disconnect()
		_home()
		App.toast("Room closed. No unfinished round was counted.",&"error")


func _lobby_changed(_lobby: Dictionary) -> void:
	if _connecting:
		_state_changed(Net.state)


func _error(_kind: String,message: String) -> void:
	if not _connecting and not room:
		return
	if _connecting or Net.state == Net.S.OFFLINE:
		_disconnect()
		_home()
	App.toast(message,&"error")


func _attach() -> void:
	if room != null:
		return
	_connecting = false
	Controls.use_single_player_devices()
	room = Room.new()
	room.changed.connect(_changed)
	room.started.connect(_play)
	room.completed.connect(_completed)
	room.cancelled.connect(_cancelled)
	room.attach(Net,mode,paired)
	_setup()


func _disconnect() -> void:
	var online := room != null or _connecting
	_connecting = false
	if room:
		room.close()
		room = null
	if online:
		Net.leave_room()
	_stop()


func _changed() -> void:
	if room == null:
		return
	mode = room.mode
	paired = room.teams
	_refresh = true


func _cancelled() -> void:
	_stop()
	_setup()
	App.toast("The roster changed. Round cancelled without rewards.")


func _devices_changed() -> void:
	if page == "setup" and not room:
		_refresh = true


func _device_lost(slot: int) -> void:
	if page == "play":
		App.toast("P%d controller disconnected. Reconnect to resume control." % (slot + 1),&"error")


func _pads() -> Array:
	var pads := []
	for d: Dictionary in Controls.devices():
		if d.type == "pad" and d.connected:
			pads.append(d)
	return pads


func _assign() -> void:
	Controls.use_single_player_devices()
	if humans == 1:
		return
	var pads := _pads()
	var keys := maxi(0, humans-pads.size())
	if layout == 1:
		keys = 2
	elif layout == 2 and pads.size() >= humans - 1:
		keys = 1
	for i in humans:
		if i < keys:
			Controls.assign(i, Controls.keyboard_device("kb_solo" if keys==1 else "kb%d" % (i+1)))
		else:
			Controls.assign(i,pads[i-keys])


func _cast(i: int) -> String:
	var fallback := str(Save.equipped().char)
	if i > 0:
		var cast := CAST.duplicate()
		cast.erase(fallback)
		fallback = str(cast[i-1])
	var pick := str(_picks.get(i,fallback))
	if i < humans and not Save.owns(pick):
		pick = Save.equipped().char
	return pick


func _local_roster() -> Array:
	humans = clampi(humans,1,mini(count,_pads().size()+2))
	_assign()
	var out := []
	for i in count:
		var id := _cast(i)
		var human := i < humans
		var name_: String = Save.username() if i == 0 else "Player %d" % (i+1) if human else Content.character(id).get("name",id)
		out.append({"name":name_,"char":id,"kind":"human" if human else "cpu",
			"rarity":Save.equipped().rarity if human and id == Save.equipped().char else "standard",
			"gear":Save.gear_for(id) if human else {}})
	return out


func _cycle_fighter(i: int) -> void:
	var pool: Array = Array(Save.owned_characters()) if i < humans else CAST
	if pool.is_empty():
		return
	_picks[i] = pool[(pool.find(_cast(i))+1)%pool.size()]
	_setup("seat%d" % i)


func _cycle_count() -> void:
	count = 2 if count==6 else count+1
	_setup("size")


func _cycle_humans() -> void:
	humans = 1 if humans >= mini(count,2+_pads().size()) else humans+1
	_setup("human")


func _cycle_layout() -> void:
	layout = (layout+1)%3
	if layout == 2 and _pads().size() < humans-1:
		layout = 0
	_setup("layout")


func _cycle_game() -> void:
	mode = Game.MODES[(Game.MODES.find(mode)+1)%4]
	if room:
		room.configure(mode,paired)
	else:
		_setup("game")


func _cycle_teams() -> void:
	paired = not paired
	if room:
		room.configure(mode,paired)
	else:
		_setup("teams")


func _cpu(add: bool) -> void:
	if not room or not room.host:
		return
	if add:
		Net.add_cpu(CAST[(room.seats.size()-1)%CAST.size()],"normal")
	else:
		for i in range(room.seats.size()-1,0,-1):
			if room.seats[i].kind == "cpu":
				Net.remove_cpu(i)
				break


func _bindings(slot: int = 0) -> String:
	if slot == 0 and Controls.touch != null and not Controls.touch.pad_active:
		return "Stick    Jump    Throw / Deflect    Catch    Dodge" if mode == "dodge" else "Stick    Jump    Hit    Block    Dodge"
	var labels := []
	for key in ["jump","light","block","dodge"]:
		labels.append(Controls.glyph_for_slot(slot,key))
	var terms := ["Jump","Throw / Deflect","Catch","Dodge"] if mode=="dodge" else ["Jump","Hit","Guard","Dodge"]
	return "%s  %s     %s  %s     %s  %s     %s  %s" % [labels[0],terms[0],labels[1],terms[1],labels[2],terms[2],labels[3],terms[3]]


func _setup(focus: String = "") -> void:
	_refresh = false
	_begin("setup","Private room" if room else "Local play")
	var host := room == null or room.host
	var index := Game.MODES.find(mode)
	roster = room.seats.duplicate(true) if room else _local_roster()
	var options := {}
	_block(94,184,826,750)
	_block(954,184,872,750)
	_label("01     /     GAME",126,202,600,52,24,MUTED,&"strong")
	options.game = _button(Game.TITLES[index]+"   ›" if host else Game.TITLES[index],126,274,456,_cycle_game,false,not host)
	options.teams = _button(_format(),598,274,288,_cycle_teams,false,not host or mode in ["dodge","lava"])
	_label(Game.RULES[index],126,368,753,157,26,T.PAPER,&"body",true)
	_block(126,548,760,2,T.LINE)
	_label("02     /     CONTROLS",126,563,650,52,24,MUTED,&"strong")
	_label(_bindings(),126,630,756,51,27,T.PAPER,&"strong")
	if not room and humans > 1:
		_label("P2    "+_bindings(1),126,681,758,51,26,T.PAPER,&"strong")
		var layouts := ["Devices   /   Auto","Devices   /   Split keys","Devices   /   Keyboard + pads"]
		if T.mobile:
			layouts = ["Devices   /   Auto","Devices   /   Touch + keyboard","Devices   /   Touch + pads"]
		options.layout = _button(layouts[layout],126,754,510,_cycle_layout)
	else:
		_label("Move with your directional controls. Press Jump again in the air. Use Pause to leave a round.",126,682,754,119,24,MUTED,&"body",true)
	_label("Equal stats   ·   Finish an active round for up to 30 coins",126,843,753,55,24,T.GOLD,&"strong")
	var title := "03     /     PLAYERS"
	if room:
		title += "      %s" % str(Net.lobby.get("code",""))
	_label(title,986,202,376 if room else 563,52,25,MUTED,&"strong")
	if room:
		options.friends = _button("Invite friends" if host else "Party",1378,197,200,Friends.open_overlay.bind("friends" if host else "party"))
		options.copy = _button("Copy code",1594,197,200,_copy)
		var cpus := 0
		for p in roster:
			if p.kind == "cpu":
				cpus += 1
		options.add = _button("Add CPU",986,280,394,_cpu.bind(true),false,not host or roster.size() >= 6)
		options.remove = _button("Remove CPU",1396,280,398,_cpu.bind(false),false,not host or cpus == 0)
	else:
		options.size = _button("%d players   ›" % count,986,280,394,_cycle_count)
		options.human = _button("%d %s   /   %d CPU   ›" % [humans,"human" if humans==1 else "humans",count-humans],1396,280,398,_cycle_humans)
	for i in roster.size():
		var p: Dictionary = roster[i]
		var yy := 369+i*74
		var tag := "CPU"
		if p.kind != "cpu":
			if room:
				tag = "Offline" if not p.connected else "Host" if i == 0 else "Ready" if room.ready_mask & (1<<i) else "Waiting"
			else:
				var d := Controls.assigned(i)
				tag = "Pad %d" % (d.id+1) if d.type=="pad" else str(d.name)
		var side: String = ["RED","BLUE"][i%2] if _teams() else ""
		var color := T.player_color(i%2 if _teams() else i).lightened(0.2)
		_block(986,yy+6,6,56,color)
		_label("P%d  %s" % [i+1,side],1004,yy,111,69,26,color)
		var icon := TextureRect.new()
		var custom: Dictionary = p.custom if p.get("custom") is Dictionary else {}
		var own := preload("res://Scripts/match/custom_portrait.gd").texture(custom)
		icon.texture = own if own != null else T.portrait(p.char,"icon")
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_place(icon,1120,yy+4,61,61)
		if room:
			_label(p.name,1195,yy,188,69,24,T.PAPER,&"strong")
			_label(str(custom.get("name",Content.character(p.char).get("name",p.char))),1396,yy,226,69,24,MUTED)
			_label(tag,1630,yy,160,69,23,T.PAPER)
		else:
			options["seat%d" % i] = _button(str(Content.character(p.char).get("name",p.char))+"   ›",1195,yy,265,_cycle_fighter.bind(i))
			_label(tag,1491,yy,291,69,24,MUTED,&"strong")
	if room:
		var note := "Invite a friend or add a CPU." if roster.size()<2 else "Ready when everyone is here."
		if room.interrupted:
			note = "Reconnecting…"
		elif host and room.can_start():
			note = "Everyone is ready."
		elif host and roster.size()>1:
			note = "Waiting for ready votes."
		_label(note,987,834,417,71,23,MUTED,&"strong")
	else:
		_label("Select a fighter to change.",987,834,414,71,23,MUTED,&"strong")
	options.play = _action(1410,834,384,false)
	_restore(options,focus)


func _restore(options: Dictionary, focus: String) -> void:
	for key: String in options:
		options[key].set_meta("key",key)
	for key: String in [focus,"play","add","game","copy"]:
		if options.has(key) and not options[key].disabled:
			_focus(options[key])
			return


func _action(x: int,y: int,w: int,again: bool) -> Button:
	if room and not room.host:
		var voted := bool(room.ready_mask & (1 << room.me))
		return _button("Cancel ready" if voted else "Vote rematch" if again else "Ready",x,y,w,_vote,true,room.revision == 0 or room.interrupted)
	return _button("Rematch" if again else "Start game",x,y,w,_start,true,room != null and not room.can_start())


func _vote() -> void:
	if room and not room.vote(not bool(room.ready_mask & (1 << room.me))):
		App.toast("Could not send ready. Please try again.",&"error")


func _copy() -> void:
	DisplayServer.clipboard_set(str(Net.lobby.get("code","")))
	App.toast("Room code copied.")


func _start() -> void:
	if room:
		if not room.start():
			App.toast("Waiting for all players to be ready.")
		return
	roster = _local_roster()
	_play(Game.new(mode,roster,paired,randi_range(1,2147483647)))


func _play(next: Game) -> void:
	_begin("play")
	game = next
	_activity = 0
	_mine = room.me if room else 0
	if room:
		roster = room.seats.duplicate(true)
	_result_roster = roster.duplicate(true)
	_result_mode = game.mode
	court = Court.new()
	_sheet.add_child(court)
	court.configure(game,roster,_mine,room != null and not room.host)
	if Controls.touch != null:
		Controls.touch.bind_court(court, mode)
	_refresh_prompts()
	Controls.release_all()
	var stage := Content.arena(game.arena)
	AudioDirector.play_arena_music(StringName(game.arena),StringName(stage.get("music","dojo")))


func _refresh_prompts() -> void:
	if page == "play" and is_instance_valid(court):
		court.controls = "P%d     /     " % (_mine+1) + _bindings() + "       ·       %s  Pause" % Controls.glyph_for_slot(0,"pause")
		if Controls.touch != null and not Controls.touch.pad_active:
			court.controls = "P%d     /     " % (_mine+1) + _bindings()


func _physics_process(_delta: float) -> void:
	if _closing:
		return
	if _refresh and room and page in ["setup","results"]:
		var old := get_viewport().gui_get_focus_owner()
		var focus := str(old.get_meta("key","")) if old else ""
		_refresh = false
		if page == "results" and mode == _result_mode and _result_roster == room.seats and game.teams == _teams():
			_results(focus)
		else:
			_setup(focus)
	if page != "play" or game == null or game.finished:
		if room:
			room.pump(0)
		return
	if not room and (_confirm or App.is_blocked()):
		return
	var bits := 0 if _confirm or App.is_blocked() else Controls.sample(0)
	if game.tick > 0 and bits & Game.INPUT_MASK and not game.players[_mine].out:
		_activity += 1
	if room:
		court.stalled = room.interrupted or not Net.in_room()
		room.pump(bits)
	else:
		var inputs := [bits]
		for i in range(1,humans):
			inputs.append(Controls.sample(i))
		game.step(inputs)
		if game.finished:
			_completed(game)


func _completed(ended: Game) -> void:
	if page != "play" or ended != game:
		return
	_reward = Record.finish(Save,Economy,ended,_mine,_activity)
	court.sync(0.0)
	await get_tree().create_timer(0.85).timeout
	if is_inside_tree() and page == "play" and game == ended:
		if room and (mode != _result_mode or _result_roster != room.seats or game.teams != _teams()):
			_setup()
		else:
			_results()


func _results(focus: String = "play") -> void:
	_begin("results","Round complete")
	var winner := "Draw"
	if game.winner >= 0:
		winner = ("Red team" if game.winner==0 else "Blue team") if game.teams else str(_result_roster[game.winner].name)
		winner += " wins"
	_block(94,190,709,742)
	_label(Game.TITLES[Game.MODES.find(game.mode)].to_upper(),130,230,620,68,36,T.PAPER_DIM)
	_label(winner.to_upper(),130,318,625,130,72,T.PAPER,&"poster")
	_label("%d seconds   /   %s" % [game.tick/60,_format()],130,475,625,67,28,MUTED)
	_label("P%d     /     %s" % [_mine+1,_result_roster[_mine].name],130,589,620,60,35)
	_label("+%d COINS" % _reward if _reward >= 0 else "SAVE FAILED",130,659,620,85,60,T.GOLD)
	var note := "Only active play earns coins." if _reward == 0 else "Stats and coins saved." if _reward > 0 else "The profile was unchanged. Check your save and retry."
	_label(note,130,761,600,115,26,MUTED,&"body",true)
	_block(837,190,989,742)
	_label("PLAYER",878,214,450,59,24,MUTED,&"strong")
	_label(UNIT[Game.MODES.find(game.mode)].to_upper(),1415,214,170,59,24,MUTED,&"strong")
	_label("RESULT",1620,214,175,59,24,MUTED,&"strong")
	for p: Dictionary in game.players:
		var y := 284 + int(p.slot)*76
		var tint := T.player_color(p.side).lightened(0.2)
		_block(875,y,910,1,T.LINE)
		_label("P%d     %s" % [p.slot+1,_result_roster[p.slot].name],878,y,493,73,30,tint)
		_label(str(p.score),1415,y,170,73,35)
		_label("DRAW" if game.winner<0 else "WIN" if p.side == game.winner else "LOSS",1620,y,175,73,28,T.PAPER)
	var options := {}
	if room and room.host and not room.can_start():
		_label("Waiting for rematch votes",878,742,880,56,23,MUTED,&"strong")
	if _reward < 0:
		options.retry = _button("Retry save",874,810,246,_retry_save)
	options.setup = _button("Change setup",1150,810,288,_setup)
	options.play = _action(1460,810,326,true)
	_restore(options,focus if options.play.disabled == false else "setup")


func _retry_save() -> void:
	_reward = Record.finish(Save,Economy,game,_mine,_activity)
	_results()


func _stats() -> void:
	_begin("stats","My records")
	var stats := Record.summary(Save.profile)
	_label("MINIGAME",120,213,562,75,25,MUTED,&"strong")
	_label("PLAYED",824,213,170,75,25,MUTED,&"strong")
	_label("WINS",1110,213,170,75,25,MUTED,&"strong")
	_label("BEST",1380,213,424,75,25,MUTED,&"strong")
	for i in 4:
		var row: Dictionary = stats.modes[Game.MODES[i]]
		var y := 301+i*115
		_block(94,y,1732,103)
		_label(Game.TITLES[i],120,y,643,103,43)
		_label(str(row.played),824,y,185,103,43)
		_label(str(row.wins),1110,y,185,103,43)
		_label("%d %s" % [row.best,UNIT[i]],1380,y,424,103,37)
	_label("%d COINS EARNED" % stats.coins,113,809,840,87,48,T.GOLD)
	_focus(_button("Choose game",1350,819,476,_home,true))


func _stop() -> void:
	if game != null:
		game = null
		AudioDirector.play_music(&"menu")
	Controls.use_single_player_devices()


func _pause_key(_slot: int) -> void:
	if page == "play" and not _confirm and not App.is_blocked():
		_ask_leave()


func handle_back() -> bool:
	if _confirm:
		return true
	if page == "home":
		App.goto(&"menu")
	elif page == "play" or room:
		_ask_leave()
	elif page == "results":
		_setup()
	else:
		_disconnect()
		_home()
	return true


func _ask_leave() -> void:
	_confirm = true
	var msg := "This round won’t count." if not room else "Leave this room? An unfinished round will be cancelled for everyone."
	var yes := await App.confirm("Leave room?" if room else "Quit this round?",msg,"Leave","Resume")
	_confirm = false
	Controls.release_all()
	if not yes or not is_inside_tree():
		return
	if room:
		_disconnect()
		_home()
	else:
		_stop()
		_setup()
