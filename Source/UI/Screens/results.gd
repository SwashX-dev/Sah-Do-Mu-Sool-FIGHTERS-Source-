extends "res://UI/widgets/screen.gd"
## enter({result, award, cfg, online}). Economy has already settled the award.

const Kit = preload("res://UI/Screens/select_kit.gd")
const Portrait = preload("res://UI/Screens/select_portrait.gd")
const Coin = preload("res://UI/widgets/coin_counter.gd")
const Tabs = preload("res://UI/widgets/tabs.gd")
const Data = preload("res://UI/Screens/results_data.gd")
const Table = preload("res://UI/Screens/results_table.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const Achievements = preload("res://Scripts/meta/achievements.gd")
const MasteryStrip = preload("res://UI/widgets/mastery_strip.gd")

const REASONS := {"time": "Time limit", "disconnect": "Player disconnected", "forfeit": "Match forfeited", "no_contest": "Match could not be verified"}
const UNPAID := {
	"forfeit": "No coins for a forfeited match", "short": "No coins for a very short match",
	"left": "No coins for leaving the match", "no_contest": "This match does not count",
	"save": "Reward could not be saved", "busy": "Reward could not be saved", "balance": "Reward could not be saved",
	"duplicate": "This match was already recorded",
}

var keep_history := true
var result: Dictionary = {}
var award: Dictionary = {}
var cfg: Dictionary = {}
var online := false

var _data: Data
var _portrait: Portrait
var _finisher: Fighter
var _title: Label
var _sub: Label
var _mvp: Label
var _table: Table
var _tabs: Tabs
var _coin_box: Control
var _coin: Coin
var _coin_title: Label
var _coin_lines: Label
var _mastery: MasteryStrip
var _footer_line: Control
var _buttons: Array[Button] = []
var _rematch: Button
var _return: Button
var _votes_label: Label
var _votes: Array = []
var _voted := false
var _transitioning := false
var _leaving := false
var _net: Node
var _app: Node


func _init() -> void:
	bg = &"dim"


func enter(args: Dictionary) -> void:
	Kit.node("AudioDirector").call("play_music", &"victory_ceremony")
	result = args.get("result", {}).duplicate(true)
	award = args.get("award", {}).duplicate(true)
	cfg = args.get("cfg", {}).duplicate(true)
	_data = Data.new(result, cfg)
	if award.get("paid") == true and award.get("replayed") != true:
		_data.collect_progress(award, Achievements.collection())
	online = bool(args.get("online", _data.mode == "online"))
	if _net == null:
		_net = Kit.node("Net")
	if _app == null:
		_app = Kit.node("App")
	_portrait = Portrait.new()
	_portrait.contain = true
	add_child(_portrait)
	_show_star()
	_title = T.label(_data.headline(), &"hero")
	add_child(_title)
	var bits := PackedStringArray()
	if not _data.winners.is_empty():
		if _data.winner_team > 0:
			bits.append("Team %d wins" % _data.winner_team)
		else:
			var star := _data.players[_data.winners[0]]
			bits.append("%s with %s" % [star.name, Kit.char_name(str(star.char))])
	bits.append("Duration " + Kit.clock(maxi(0, int(result.get("duration_ticks", 0))) / 60))
	if REASONS.has(str(result.get("reason", ""))):
		bits.append(REASONS[str(result.reason)])
	_sub = T.label("   ·   ".join(bits), &"label", T.PAPER_DIM)
	add_child(_sub)
	var names := PackedStringArray()
	for slot in _data.mvps:
		names.append(str(_data.players[slot].name))
	_mvp = T.label(("MVP  ·  " if names.size() == 1 else "CO-MVPs  ·  ") + " / ".join(names), &"h3", T.GOLD)
	_mvp.visible = not names.is_empty()
	_mvp.mouse_filter = Control.MOUSE_FILTER_PASS
	_mvp.tooltip_text = " / ".join(names) + "\n" + Data.MVP_RULE
	add_child(_mvp)
	_tabs = Tabs.new()
	add_child(_tabs)
	_table = Table.new()
	add_child(_table)
	_table.setup(_data)
	_tabs.setup(_table.tabs)
	_tabs.tab_changed.connect(_table.select_page)
	_build_award()
	_rematch = Btn.make("Rematch", &"primary", _on_rematch)
	_return = Btn.make("Back to lobby" if online else ("Battle setup" if bool(cfg.get("custom", false)) else "Change fighters"), &"secondary", _on_return)
	_buttons.assign([_rematch, _return, Btn.make("Main menu", &"secondary", _on_menu)])
	if online:
		_buttons.insert(2, Btn.make("Add friend", &"secondary", Friends.open_overlay.bind("recent")))
	for button in _buttons:
		button.clip_text = true
		add_child(button)
	_votes_label = T.label("", &"small", T.PAPER_DIM)
	add_child(_votes_label)
	_footer_line = Control.new()
	_footer_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer_line.draw.connect(func() -> void: T.draw_double(_footer_line, Vector2.ZERO, Vector2(_footer_line.size.x, 0), T.LINE, -5.0))
	add_child(_footer_line)
	prompts = Prompts.new()
	add_child(prompts)
	prompts.set_prompts([[&"nav_h", "Choose"], [&"ui_accept", "Select"], [&"menu_tab_next", "More stats"], [&"ui_cancel", "Lobby" if online else "Setup"]])
	if online:
		_net.connect("rematch_changed", _on_votes)
		_net.connect("peer_left", _on_peer_left)
		_net.connect("lobby_changed", _on_lobby)
		if _net.has_method("rematch_votes"):
			_on_votes(_net.call("rematch_votes"))
		else:
			_refresh_network()
	else:
		_rematch.disabled = Data.array_value(cfg.get("players", [])).size() < 2
	resized.connect(_layout)
	_layout()
	if _data.is_winner(_data.local_slot) and _data.mode not in ["local", "training"]:
		Kit.ui_sound(&"ready")


func _show_star() -> void:
	var slot := _data.star_slot()
	if slot < 0:
		return
	var player := _data.players[slot]
	var id := str(player.char)
	var gear: Dictionary = player.gear
	var custom: Dictionary = player.custom if player.get("custom") is Dictionary else {}
	# A last-stock win can be decided in the air, before a fighter can land
	# and bow. Reprise the winner's own match outfit and pose on the score sheet.
	if not _data.is_winner(slot) or (not gear.has("victory") and not gear.has("outfit")) or Kit.character(id).is_empty():
		_portrait.show_character(id,false,custom)
		return
	_finisher = Fighter.new()
	_finisher.preview_effects = false
	_portrait.add_child(_finisher)
	_finisher.setup(id, str(player.get("rarity", "standard")))
	_finisher.set_gear(gear)
	if not custom.is_empty():
		_finisher.set_custom(custom)
	_finisher.play("victory", false)
	if Kit.reduced_motion():
		_finisher.set_process(false)
		_finisher._process(1.0)


func leave() -> void:
	_leaving = true
	if online and is_instance_valid(_net):
		for pair: Array in [["rematch_changed", _on_votes], ["peer_left", _on_peer_left], ["lobby_changed", _on_lobby]]:
			if _net.is_connected(pair[0], pair[1]):
				_net.disconnect(pair[0], pair[1])


func first_focus() -> Control:
	return _rematch if not _rematch.disabled else _return


func handle_back() -> bool:
	_on_return()
	return true


func _build_award() -> void:
	_coin_box = Control.new()
	_coin_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_coin_box)
	_coin_title = T.label("COINS EARNED", &"small", T.PAPER_DIM)
	_coin_box.add_child(_coin_title)
	_coin = Coin.make(false)
	_coin_box.add_child(_coin)
	var gain: Dictionary = award.get("mastery", {})
	if int(gain.get("xp", 0)) > 0 and not gain.get("replayed", false):
		_mastery = MasteryStrip.new()
		_coin_box.add_child(_mastery)
		_mastery.show_gain(gain)
	var total := maxi(0, int(award.get("coins", 0)))
	_coin_lines = T.label("", &"small", T.PAPER_DIM)
	_coin_box.add_child(_coin_lines)
	var parts := PackedStringArray()
	if total > 0:
		parts.append("%s %s" % [{"win": "Win", "loss": "Match played", "draw": "Draw"}.get(str(award.get("reason", "")), "Match"), Kit.comma(int(award.get("base", total)))])
		if int(award.get("daily_bonus", 0)) > 0:
			parts.append("First win today %s" % Kit.comma(int(award.daily_bonus)))
	else:
		var fallback := "Training does not award coins" if _data.mode == "training" else ("Local matches do not award coins" if _data.mode == "local" else "No coins awarded")
		parts.append(str(UNPAID.get(str(award.get("reason", "")), fallback)))
	if award.has("balance"):
		parts.append("Balance %s" % Kit.comma(int(award.balance)))
	_coin_lines.text = "   ·   ".join(parts)
	_coin_lines.tooltip_text = _coin_lines.text
	_coin_lines.mouse_filter = Control.MOUSE_FILTER_PASS
	if Kit.reduced_motion():
		_coin.set_amount(total)
	else:
		_coin.set_amount(0)
		get_tree().create_timer(0.7).timeout.connect(func() -> void:
			if is_inside_tree() and not _leaving:
				_coin.count_to(total, 1.1))


func _layout() -> void:
	if _votes_label == null or size.x < 1.0 or size.y < 1.0:
		return
	var compact := size.y < 900.0
	var margin := clampf(size.x * 0.05, 32.0, float(T.MARGIN_X))
	var portrait_w := size.x * (0.31 if _data.players.size() <= 2 else 0.16)
	if size.x < 1500.0 and _data.players.size() > 2:
		portrait_w = 0.0
	var x := margin + portrait_w
	var cw := size.x - margin - x
	_portrait.visible = portrait_w > 0.0
	_portrait.position = Vector2(margin * 0.25, 80 if compact else 140)
	_portrait.size = Vector2(portrait_w + margin * 0.5, size.y - _portrait.position.y - 85)
	if _finisher:
		var box := _portrait.size
		_finisher.position = box * Vector2(0.48, 0.83)
		_finisher.floor_y = _finisher.position.y
		_finisher.scale = Vector2.ONE * minf(box.x * 0.8, box.y * 0.68) / _finisher.height
	_place_label(_title, Vector2(x, 18 if compact else 38), Vector2(cw, 72 if compact else 126), &"hero")
	_place_label(_sub, Vector2(x, 94 if compact else 172), Vector2(cw, 28 if compact else 34), &"label")
	_sub.tooltip_text = _sub.text
	_place_label(_mvp, Vector2(x, 123 if compact else 212), Vector2(cw, 28 if compact else 34), &"h3")
	_tabs.position = Vector2(x, 151 if compact else 250)
	var tab_min := _tabs.get_combined_minimum_size()
	var tab_scale := minf(1.0, minf((44.0 if compact else 58.0) / maxf(1.0, tab_min.y), cw / maxf(1.0, tab_min.x)))
	_tabs.scale = Vector2(tab_scale, tab_scale)
	_tabs.size = Vector2(cw / tab_scale, _tabs.get_combined_minimum_size().y)
	var button_h := 68.0
	var natural_width := 0.0
	for button in _buttons:
		button.add_theme_font_size_override(&"font_size", T.fs(&"button"))
		natural_width += _button_width(button, T.fs(&"button"))
	var gap := 12.0
	var gaps := gap * (_buttons.size() - 1)
	var button_font := T.fs(&"button")
	if natural_width + gaps > cw:
		var padding := 80.0 * _buttons.size()
		button_font = maxi(18, floori(float(button_font) * (cw - gaps - padding) / maxf(1.0, natural_width - padding)))
	natural_width = 0.0
	for button in _buttons:
		button.add_theme_font_size_override(&"font_size", button_font)
		natural_width += _button_width(button, button_font)
		button_h = maxf(button_h, button.get_combined_minimum_size().y)
	var footer_h := 60.0 if compact else 88.0
	var by := size.y - footer_h - button_h - 12.0
	var bx := x
	for button in _buttons:
		var bw := (cw - gaps) * _button_width(button, button_font) / maxf(1.0, natural_width)
		button.position = Vector2(bx, by)
		button.size = Vector2(bw, button_h)
		bx += bw + gap
	var vote_h := 28.0 if compact else 34.0
	_place_label(_votes_label, Vector2(x, by - vote_h - 6), Vector2(cw, vote_h), &"small")
	_votes_label.tooltip_text = _votes_label.text
	_votes_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_coin_box.position = Vector2(x, _votes_label.position.y - (66.0 if compact else 84.0))
	_coin_box.size = Vector2(cw, 56 if compact else 74)
	_place_label(_coin_title, Vector2.ZERO, Vector2(164, 32), &"small")
	_coin.position = Vector2(174, -4)
	_coin.scale = Vector2.ONE * minf(1.0, (30.0 if compact else 38.0) / maxf(1.0, _coin.get_combined_minimum_size().y))
	var coin_w := cw
	if _mastery:
		_mastery.size = Vector2(460, 84)
		_mastery.scale = Vector2.ONE * minf(_coin_box.size.y / 84.0, cw * 0.48 / 460.0)
		_mastery.position = Vector2(cw - _mastery.size.x * _mastery.scale.x, 0)
		coin_w = _mastery.position.x - 12
	_place_label(_coin_lines, Vector2(0, 32 if compact else 43), Vector2(coin_w, 24 if compact else 31), &"small")
	_table.position = Vector2(x, 202 if compact else 320)
	_table.size = Vector2(cw, maxf(200, _coin_box.position.y - 16 - _table.position.y))
	_footer_line.position = Vector2(margin, size.y - footer_h + 2)
	_footer_line.size = Vector2(size.x - margin * 2, 1)
	_footer_line.queue_redraw()
	prompts.position = Vector2(margin, size.y - footer_h + 14)
	var prompt_min := prompts.get_combined_minimum_size()
	prompts.scale = Vector2.ONE * minf(1.0, minf((size.x - margin * 2) / maxf(1.0, prompt_min.x), (footer_h - 18.0) / maxf(1.0, prompt_min.y)))
	_link_focus()
	_table.queue_redraw()


func _place_label(label: Label, at: Vector2, box: Vector2, style: StringName) -> void:
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	Kit.fit(label, label.text, style, box.x)
	var font := T.style_font(style)
	var px := label.get_theme_font_size(&"font_size")
	label.add_theme_font_size_override(&"font_size", mini(px, floori(box.y * float(px) / font.get_height(px))))
	label.position = at
	label.size = box


func _button_width(button: Button, px: int) -> float:
	var box := button.get_theme_stylebox(&"normal")
	return button.get_theme_font(&"font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + box.get_content_margin(SIDE_LEFT) + box.get_content_margin(SIDE_RIGHT)


func _link_focus() -> void:
	var available: Array[Button] = []
	for button in _buttons:
		if not button.disabled:
			available.append(button)
	for i in available.size():
		var button := available[i]
		var previous := button.get_path_to(available[posmod(i - 1, available.size())])
		var next := button.get_path_to(available[(i + 1) % available.size()])
		button.focus_neighbor_left = previous
		button.focus_neighbor_top = previous
		button.focus_previous = previous
		button.focus_neighbor_right = next
		button.focus_neighbor_bottom = next
		button.focus_next = next


func _roster() -> Array:
	var lobby: Variant = _net.get("lobby") if is_instance_valid(_net) else {}
	return Data.array_value(lobby.get("players", [])) if lobby is Dictionary else []


func _network_available() -> bool:
	if not is_instance_valid(_net):
		return false
	var roster := _roster()
	if roster.size() != _data.players.size() or roster.is_empty():
		return false
	var humans := 0
	for i in roster.size():
		var p := Data.dict_at(roster, i)
		if str(p.get("kind", _data.players[i].kind)) != "cpu":
			humans += 1
			if not bool(p.get("connected", true)):
				return false
	return bool(_net.call("has_peer")) or (humans == 1 and bool(_net.call("is_host")))


func _refresh_network() -> void:
	if _leaving or _transitioning:
		return
	var had_focus := _rematch.has_focus()
	_rematch.disabled = not _network_available() or str(result.get("reason", "")) in ["disconnect", "forfeit", "no_contest"]
	_rematch.text = "Cancel rematch" if _voted else "Rematch"
	_return.text = "Back to lobby" if not _roster().is_empty() and (bool(_net.call("is_host")) or bool(_net.call("has_peer"))) else "Play Online"
	if _rematch.disabled:
		_votes_label.text = "Return to the lobby to start another match." if _return.text == "Back to lobby" else "The room is no longer connected."
	else:
		_votes_label.text = _data.vote_summary(_votes, _roster(), _voted)
	_layout()
	if had_focus and _rematch.disabled:
		_return.grab_focus()


# ---- Actions ----

func _on_rematch() -> void:
	if _transitioning or _leaving or _rematch.disabled:
		return
	if online:
		_voted = not _voted
		_refresh_network()
		_net.call("vote_rematch", _voted)
		return
	_begin_transition()
	_app.call("start_match", _data.rematch_config(randi()))


func _on_votes(votes: Array) -> void:
	if _leaving:
		return
	_votes = votes.duplicate()
	if _data.local_slot >= 0 and _data.local_slot < votes.size():
		_voted = votes[_data.local_slot] is bool and votes[_data.local_slot] == true
	_refresh_network()


func _on_peer_left(_reason: String) -> void:
	_refresh_network()


func _on_lobby(_lobby: Dictionary) -> void:
	_refresh_network()


func _on_return() -> void:
	if _transitioning or _leaving:
		return
	_begin_transition()
	if online:
		if int(_net.get("state")) in [Net.S.IN_MATCH, Net.S.RESULTS]:
			_net.call("return_to_lobby")
		else:
			_app.call("clear_history")
			_app.call("goto", &"lobby" if not _roster().is_empty() else &"online")
		return
	var target := _data.setup_target()
	_app.call("clear_history")
	_app.call("goto", target.screen, target.args)


func _on_menu() -> void:
	if _transitioning or _leaving:
		return
	_begin_transition()
	if online:
		_net.call("leave_room")
	_app.call("clear_history")
	_app.call("goto", &"menu")


func _begin_transition() -> void:
	_transitioning = true
	for button in _buttons:
		button.disabled = true
