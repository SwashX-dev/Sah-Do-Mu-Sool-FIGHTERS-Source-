extends "res://Tests/net/test_recovery112.gd"
## Arena voting, pools, friend codes and room facts for invitations, with complete Net nodes over in-memory links.
## Options: only=<name,name> runs those parts.

const Book := preload("res://Scripts/meta/arena_book.gd")
const VOTES := ["wire", "winner", "pools", "vote", "ties", "timer", "rematch", "stopped", "leaver", "reconnect", "cheats", "random", "codes", "facts"]


class LocalHost extends "res://Networking/net.gd":
	func _new_code() -> void:
		_room = {"code": _fixed_code}
		_open_room()


func _initialize() -> void:
	await process_frame
	var wanted := PackedStringArray(VOTES)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("only="):
			wanted = arg.trim_prefix("only=").split(",")
	for part in wanted:
		await call("t_" + part)
		await close_all()
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func drain(frames: int = 6) -> void:
	for i in frames:
		await process_frame


func decode(packet: Dictionary) -> Dictionary:
	return Proto.parse_ctl(Proto.encode_ctl(packet))


## A room that votes. Signals of every member are counted.
func voters(humans: int, cpus: int = 0, rules: Dictionary = {}) -> Array:
	var group := await room(humans, cpus)
	for net: Node in group:
		net.set_meta("opened", 0)
		net.set_meta("closed", [])
		net.arena_vote_opened.connect(func(_v: Dictionary) -> void: net.set_meta("opened", net.get_meta("opened") + 1))
		net.arena_vote_closed.connect(func(id: String) -> void: net.get_meta("closed").append(id))
	group[0].set_match_settings(({"arena_mode": "vote"} as Dictionary).merged(rules, true))
	await settle(group)
	return group


func open_vote(group: Array) -> bool:
	for net: Node in group:
		net.set_ready(true)
	return await until(func() -> bool: return group.all(func(net: Node) -> bool: return not net.arena_vote().is_empty()), 5.0)


func playing(group: Array, seconds: float = 10.0) -> bool:
	return await until(func() -> bool: return all_state(group, group[0].S.IN_MATCH), seconds)


func same_arena(group: Array) -> String:
	var id: String = group[0].get_meta("cfg").arena
	return id if group.all(func(net: Node) -> bool: return net.get_meta("cfg").arena == id) else ""


func t_wire() -> void:
	check(Proto.PROTOCOL == 7, "protocol 7")
	var good: Array = [
		{"t": "vote_open", "vid": 1, "commit": "a".repeat(64), "ms": 15000, "options": ["dojo", "temple"]},
		{"t": "vote_cast", "vid": 65535, "arena": "", "done": true},
		{"t": "vote_state", "vid": 1, "ms": 0, "picks": ["", "dojo"], "done": [true, false]},
		{"t": "vote_end", "vid": 1, "n": "b".repeat(32), "arena": "dojo", "picks": ["dojo", ""]},
		{"t": "vote_stop", "vid": 1, "why": "left"}]
	check(good.all(func(m: Dictionary) -> bool: return decode(m) == m), "vote messages survive JSON intact")
	var bad: Array = [good[0].merged({"options": ["dojo", ""]}, true), good[0].merged({"options": "dojo"}, true), good[0].merged({"ms": 60001}, true),
		good[0].merged({"options": range(65).map(func(i: int) -> String: return "a%d" % i)}, true), good[1].merged({"done": 1}, true),
		good[1].merged({"arena": "x".repeat(33)}, true), good[2].merged({"picks": ["", "", "", "", "", "", ""]}, true),
		good[2].merged({"done": [true, null]}, true), good[2].merged({"picks": [3]}, true), good[3].merged({"n": "zz"}, true), good[3].merged({"arena": ""}, true)]
	check(bad.all(func(m: Dictionary) -> bool: return decode(m).is_empty()), "malformed vote messages refused")
	var clean := Proto.clean_settings({"arena_mode": "chaos", "arena_pool": 4, "arena_list": ["dojo", "dojo", "nowhere", "temple"], "arena_count": 2, "vote_time": 14,
			"arena_fresh": 1}, Proto.DEFAULT_SETTINGS, PackedStringArray(["dojo", "temple"]))
	check(clean.arena_mode == "host" and clean.arena_pool == "all" and clean.arena_list == ["dojo", "temple"] and clean.arena_count == 0 and clean.vote_time == 15
		and clean.arena_fresh == false, "settings keep their value for anything unknown, lists hold installed arenas once")
	clean.arena_list.append("other")
	check(Proto.DEFAULT_SETTINGS.arena_list.is_empty() and Proto.clean_settings({}, {}, PackedStringArray()).arena_list.is_empty(), "defaults are never shared")
	var seat := {"slot": 0, "id": "1".repeat(16), "name": "A", "char": "noel", "rarity": "standard", "friend_code": "c".repeat(20)}
	var lobby := {"settings": Proto.DEFAULT_SETTINGS.duplicate(true), "players": [seat], "recent": ["dojo"]}
	check(Proto.clean_lobby(lobby).get("players", [{}])[0].get("friend_code") == "c".repeat(20) and Proto.clean_lobby(lobby).recent == ["dojo"], "friend code and recent arenas arrive")
	var broken := true
	for change: Dictionary in [{"friend_code": "C".repeat(20)}, {"friend_code": "c".repeat(19)}, {"friend_code": null}]:
		broken = broken and Proto.clean_lobby(lobby.merged({"players": [seat.merged(change, true)]}, true)).is_empty()
	for change: Dictionary in [{"arena_mode": "x"}, {"arena_pool": null}, {"arena_list": [1]}, {"arena_fresh": 0}, {"arena_count": 1}, {"vote_time": 12}]:
		broken = broken and Proto.clean_lobby(lobby.merged({"settings": lobby.settings.merged(change, true)}, true)).is_empty()
	check(broken and Proto.clean_lobby(lobby.merged({"recent": range(9).map(func(i: int) -> String: return "a%d" % i)}, true)).is_empty(), "a lobby with broken rules, codes or history is refused")


func t_winner() -> void:
	var options := ["a", "b", "c"]
	check(Proto.vote_winner(options, ["b", "a", "b", ""], "n").arena == "b", "most votes win")
	check(Proto.vote_winner(options, ["b", "x", "x"], "n").arena == "b", "votes for something else do not count")
	var tied := {}
	var empty := {}
	for i in 200:
		var t := Proto.vote_winner(options, ["a", "c", ""], str(i))
		tied[t.arena] = int(tied.get(t.arena, 0)) + 1
		if t.tied != ["a", "c"]:
			tied["wrong"] = 1
		var none := Proto.vote_winner(options, ["", ""], str(i))
		empty[none.arena] = int(empty.get(none.arena, 0)) + 1
	check(tied.size() == 2 and tied.values().min() > 60, "ties are settled among the tied arenas only, about evenly")
	check(empty.size() == 3 and empty.values().min() > 40, "without votes any option can win")
	check(Proto.vote_winner([], [], "n").is_empty(), "nothing to vote on")


func t_pools() -> void:
	var content := root.get_node("Content")
	var all := Array(content.arena_ids())
	var rules: Dictionary = Proto.DEFAULT_SETTINGS.duplicate(true)
	check(Book.pool(rules, [], content) == all, "whole pool in menu order (%d arenas)" % all.size())
	var fair := Book.pool(rules.merged({"arena_pool": "competitive"}, true), [], content)
	check(fair.size() >= 3 and fair.size() < all.size() and "dojo" in all, "competitive pool has %d arenas" % fair.size())
	var custom := rules.merged({"arena_pool": "custom", "arena_list": [all[4], all[1], "gone"]}, true)
	check(Book.pool(custom, [], content) == [all[1], all[4]], "custom pool holds the chosen arenas")
	check(Book.pool(rules.merged({"arena_pool": "favorites"}, true), [], content) == all, "no favorites means every arena")
	var fresh := rules.merged({"arena_fresh": true}, true)
	check(Book.pool(fresh, all.slice(0, 5), content) == all.slice(5), "recently played arenas are left out")
	var small := custom.merged({"arena_fresh": true, "arena_list": all.slice(0, 4)}, true)
	check(Book.pool(small, [all[2], all[0], all[1]], content) == [all[0], all[1], all[3]], "the newest go first, and three always remain")
	var book := Book.clean({"favorites": ["a", 3, "a", "", null, "b"], "recent": range(40).map(func(i: int) -> String: return "r%d" % i), "extra": 1})
	check(book == {"favorites": ["a", "b"], "recent": range(12).map(func(i: int) -> String: return "r%d" % i)} and Book.clean("x") == {"favorites": [], "recent": []}, "saved lists are cleaned")


func t_vote() -> void:
	var group := await voters(3, 1)
	var host: Node = group[0]
	check(await open_vote(group), "vote opens for everybody once all are ready")
	var vote: Dictionary = group[2].arena_vote()
	check(group.all(func(n: Node) -> bool: return n.arena_vote().options == vote.options and n.get_meta("opened") == 1 and n.state == n.S.LOBBY) and vote.options.size() == root.get_node("Content").arena_ids().size() and vote.done == [false, false, false, true], "same options everywhere, CPUs need no vote")
	check(vote.ends_ms - Time.get_ticks_msec() in range(12000, 15001), "fifteen seconds by default")
	host.set_match_settings({"stocks": 9})
	host.add_cpu("kyle", "easy")
	group[1].set_loadout("kyle", "standard")
	await drain()
	check(host.lobby.settings.stocks == 3 and host.lobby.players.size() == 4 and host.lobby.players[1].char == "noel" and host.invite_slots() == 0, "the room is locked while it votes")
	check(not host.cast_arena_vote("nowhere", true), "only the offered arenas")
	host.cast_arena_vote("dojo", false)
	group[1].cast_arena_vote("temple", false)
	group[2].cast_arena_vote("dojo", true)
	await drain()
	check(group.all(func(n: Node) -> bool: return n.arena_vote().picks == ["dojo", "temple", "dojo", ""] and n.arena_vote().done == [false, false, true, true]), "everybody sees every pick")
	host.cast_arena_vote("temple", true)
	await drain()
	check(group[2].arena_vote().picks[0] == "temple" and group[2].arena_vote().result == "", "a pick can change until the vote closes")
	group[1].cast_arena_vote("temple", true)
	await drain()
	check(group.all(func(n: Node) -> bool: return n.arena_vote().result == "temple" and n.get_meta("closed") == ["temple"]), "it ends as soon as everybody confirmed")
	check(not host.cast_arena_vote("dojo", true) and host.state == host.S.LOBBY, "closed is closed, and the winner is shown first")
	check(await playing(group) and same_arena(group) == "temple", "the match starts in the winning arena on every PC")
	check(host.arena_vote().is_empty() and host.lobby.recent[0] == "temple" and group[1].lobby.recent == host.lobby.recent, "both sides remember where they played")


func t_ties() -> void:
	var group := await voters(2, 0, {"arena_pool": "custom", "arena_list": ["dojo", "temple", "bridge"], "arena_count": 3, "vote_time": 10})
	check(await open_vote(group), "vote opens")
	group[0].cast_arena_vote("dojo", true)
	group[1].cast_arena_vote("bridge", true)
	await drain()
	var a: Dictionary = group[0].arena_vote()
	check(a.result in ["dojo", "bridge"] and a.tied == group[1].arena_vote().tied and a.tied.size() == 2 and a.result == group[1].arena_vote().result, "a tie is drawn between the tied arenas, the same on both sides")
	check(await playing(group) and same_arena(group) == a.result, "and the match uses it")


func t_timer() -> void:
	var group := await voters(2, 0, {"arena_count": 3})
	check(await open_vote(group) and group[0].arena_vote().options.size() == 3 and group[1].arena_vote().options == group[0].arena_vote().options, "three random maps")
	group[1].cast_arena_vote(group[1].arena_vote().options[1], false)
	await drain()
	group[0]._ballot.ends = Time.get_ticks_msec() + 300
	await create_timer(0.1).timeout
	check(group[0].arena_vote().result == "", "nobody confirmed, so the clock runs")
	check(await until(func() -> bool: return group[1].arena_vote().result != "", 3.0) and group[1].arena_vote().result == group[1].arena_vote().options[1], "an unconfirmed pick counts when time runs out")
	check(await playing(group), "started")
	await close_all()
	group = await voters(2)
	check(await open_vote(group), "vote opens")
	group[0].cast_arena_vote("", true)
	group[1].cast_arena_vote("", true)
	await drain()
	var vote: Dictionary = group[1].arena_vote()
	check(vote.result in vote.options and vote.tied.size() == vote.options.size(), "everybody abstained: a random arena")
	check(await playing(group) and same_arena(group) == vote.result, "started there")


func t_rematch() -> void:
	# Earlier random ballots may already have played Dojo. This room starts
	# with a fresh history so the first vote is legal on every test seed.
	var save := root.get_node_or_null("Save")
	if save != null:
		save.profile["arenas"] = {}
	var group := await voters(2, 1, {"arena_fresh": true, "arena_pool": "custom", "arena_list": ["dojo", "temple", "bridge", "summit"]})
	check(await open_vote(group), "vote opens")
	for net: Node in group:
		net.cast_arena_vote("dojo", true)
	check(await playing(group) and same_arena(group) == "dojo" and await play(group, 30), "first match")
	for net: Node in group:
		finish(net)
	await drain()
	for net: Node in group:
		net.vote_rematch(true)
	check(await until(func() -> bool: return group.all(func(n: Node) -> bool: return n.get_meta("opened") == 2), 5.0), "a rematch votes again")
	check(group.all(func(n: Node) -> bool: return n.state == n.S.LOBBY and "dojo" not in n.arena_vote().options and n.arena_vote().options.size() == 3 and n.get_meta("returned") == 0),
		"without the arena just played, and without a detour over the lobby")
	for net: Node in group:
		net.cast_arena_vote("summit", true)
	check(await playing(group) and same_arena(group) == "summit" and await play(group, 30), "second match")
	for net: Node in group:
		finish(net)
	await drain()
	group[0].vote_rematch(true)
	group[1].vote_rematch(true)
	group[1].vote_rematch(false)
	check(await until(func() -> bool: return group.all(func(n: Node) -> bool: return n.arena_vote().is_empty() and n.state in [n.S.LOBBY, n.S.RESULTS]), 5.0), "a change of mind stops the vote")
	await drain(20)
	check(group[0].get_meta("starts") == 2 and group[0].state == group[1].state, "nobody is pulled into a match, and nobody is left behind")


func t_stopped() -> void:
	var group := await voters(3)
	check(await open_vote(group), "vote opens")
	group[2].set_ready(false)
	await drain()
	check(group.all(func(n: Node) -> bool: return n.arena_vote().is_empty() and n.get_meta("closed") == [""] and n.state == n.S.LOBBY and n.lobby.players.all(func(p: Dictionary) -> bool: return not p.ready)), "one player going back ends the vote for all, nobody stays ready")
	check(await open_vote(group), "it can be opened again")
	group[1].cancel_arena_vote()
	await drain()
	check(not group[0].arena_vote().is_empty(), "a guest cannot cancel for the host")
	group[0].cancel_arena_vote()
	await drain()
	check(group.all(func(n: Node) -> bool: return n.arena_vote().is_empty()), "the host can")
	group[0].set_match_settings({"arena_pool": "custom", "arena_list": ["bridge"]})
	await settle(group)
	check(await start(group) and same_arena(group) == "bridge" and group[1].get_meta("opened") == 2, "a pool of one needs no vote")


func t_leaver() -> void:
	var group := await voters(3)
	check(await open_vote(group), "vote opens")
	group[0].cast_arena_vote("dojo", true)
	group[1].leave_room()
	group.remove_at(1)
	await drain()
	check(group.all(func(n: Node) -> bool: return n.arena_vote().is_empty() and n.lobby.players.size() == 2 and not n.lobby.players[0].ready), "a leaver stops the vote and the others keep the room")
	check(await open_vote(group), "the two who stayed vote again")
	for net: Node in group:
		net.cast_arena_vote("temple", true)
	await drain()
	group[1].leave_room()
	await drain()
	check(group[0].arena_vote().is_empty() and group[0].state == group[0].S.WAITING and group[0].get_meta("starts") == 0, "also while the winner is shown")
	await close_all()
	group = await voters(2)
	check(await open_vote(group), "vote opens")
	group[0].leave_room()
	await until(func() -> bool: return group[1].state == group[1].S.OFFLINE, 5.0)
	check(group[1].arena_vote().is_empty() and group[1].state == group[1].S.OFFLINE, "a host who leaves closes the room")


func t_reconnect() -> void:
	var group := await voters(3)
	var host: Node = group[0]
	var guest: Node = group[1]
	check(await open_vote(group), "vote opens")
	guest.cast_arena_vote("bridge", false)
	await drain()
	cut(guest)
	host._interrupt(1)
	guest._interrupt()
	check(not guest.cast_arena_vote("dojo", true), "no vote over a dead line")
	host.cast_arena_vote("dojo", true)
	group[2].cast_arena_vote("bridge", true)
	await drain()
	resume(host, guest)
	await drain()
	check(guest.arena_vote().picks == ["dojo", "bridge", "bridge"] and guest.arena_vote().done == [true, false, true] and guest.get_meta("opened") == 1, "back in the same vote, up to date, own pick kept")
	cut(guest)
	host._interrupt(1)
	guest._interrupt()
	host._ballot.ends = Time.get_ticks_msec()
	await until(func() -> bool: return host.arena_vote().result == "bridge", 3.0)
	host._ballot.reveal = Time.get_ticks_msec()
	await drain()
	check(host.arena_vote().result == "bridge" and host.state == host.S.LOBBY and host._start.is_empty(), "the match waits for whoever is missing")
	resume(host, guest)
	await drain()
	check(guest.get_meta("closed") == ["bridge"], "the result arrives late")
	check(await playing(group) and same_arena(group) == "bridge", "then all three start")


func t_cheats() -> void:
	var group := await voters(3, 0, {"arena_pool": "custom", "arena_list": ["dojo", "temple", "bridge"]})
	var host: Node = group[0]
	var guest: Node = group[1]
	guest._send({"t": "vote_open", "vid": 9, "commit": "a".repeat(64), "ms": 1000, "options": ["dojo", "temple"]})
	host._send({"t": "vote_open", "vid": 9, "commit": "a".repeat(64), "ms": 1000, "options": ["dojo", "temple"]})
	await drain()
	check(host.arena_vote().is_empty() and guest.arena_vote().is_empty(), "nobody votes before being ready, and guests cannot open one")
	check(await open_vote(group), "vote opens")
	guest._send({"t": "vote_cast", "vid": host.arena_vote().vid, "arena": "summit", "done": true})
	guest._send({"t": "vote_cast", "vid": host.arena_vote().vid + 1, "arena": "dojo", "done": true})
	await drain()
	check(host.arena_vote().picks == ["", "", ""], "votes outside the pool or for another vote do not count")
	for i in 60:
		guest._send({"t": "vote_cast", "vid": host.arena_vote().vid, "arena": ["dojo", "temple"][i % 2], "done": false})
	await drain()
	check(guest.state == guest.S.LOBBY and host._budgets["vote:" + host._player_id(1)][0] < 1.0, "a flood of votes is cut off without ending the vote")
	# A host that announces another winner than the picks give.
	var vid: int = host.arena_vote().vid
	host.cast_arena_vote("dojo", true)
	host._send({"t": "vote_end", "vid": vid, "n": host._ballot.n, "arena": "bridge", "picks": ["dojo", "dojo", "dojo"]})
	await drain()
	check(guest.arena_vote().is_empty() and guest.get_meta("closed") == [""] and guest.get_meta("starts") == 0, "a false winner is refused and the vote stops")
	await close_all()
	group = await voters(2)
	host = group[0]
	guest = group[1]
	check(await open_vote(group), "vote opens")
	host.cast_arena_vote("dojo", true)
	guest.cast_arena_vote("dojo", true)
	await drain()
	host._ballot.result = "temple"
	host._ballot.reveal = 0
	await drain(12)
	check(guest.get_meta("starts") == 0 and host.get_meta("starts") == 0 and host.arena_vote().is_empty(), "a start in an arena nobody chose is refused")


func t_random() -> void:
	var group := await voters(2, 0, {"arena_mode": "random", "arena_pool": "custom", "arena_list": ["bridge", "summit"], "arena": "dojo", "arena_fresh": true})
	check(await start(group) and same_arena(group) in ["bridge", "summit"], "random draws from the pool")
	var first := same_arena(group)
	check(await play(group, 20), "played")
	for net: Node in group:
		finish(net)
	await drain()
	for net: Node in group:
		net.vote_rematch(true)
	check(await until(func() -> bool: return group[0].get_meta("starts") == 2 and group[1].get_meta("starts") == 2, 5.0) and same_arena(group) != first and same_arena(group) != "", "and not the same one twice in a row")
	check(group[0].get_meta("opened") == 0, "without a vote")
	await close_all()
	group = await voters(2, 0, {"arena_mode": "host", "arena": "summit", "arena_pool": "competitive"})
	check(await start(group) and same_arena(group) == "summit", "host selection is exact, whatever the pool says")


## Stands in for the Friends service. Every test node asks the same one, so its answer changes between them.
class Directory extends Node:
	var code := ""
	func wire_code() -> String:
		return code


func t_codes() -> void:
	var friends := root.get_node_or_null("Friends")
	if friends != null:
		print("INFO the real Friends service is loaded, skipped")
		return
	friends = Directory.new()
	friends.name = "Friends"
	root.add_child(friends)
	friends.code = "a1".repeat(10)
	var group := await room(1)
	friends.code = "b2".repeat(10)
	var guest := make("Guest")
	join(group[0], guest)
	await drain()
	check(guest.lobby.players[0].friend_code == "a1".repeat(10) and group[0].lobby.players[1].friend_code == "b2".repeat(10), "both sides see each other's friend code")
	var copy := make("Copy")
	join(group[0], copy)
	friends.code = ""
	var quiet := make("Quiet")
	join(group[0], quiet)
	await drain()
	check(copy.state == copy.S.LOBBY and not group[0].lobby.players[2].has("friend_code") and not group[0].lobby.players[3].has("friend_code"), "a copied code is dropped, no code is fine")
	friends.code = "c3".repeat(10)
	quiet.set_loadout("kyle", "standard")
	guest.set_loadout("kyle", "standard")
	await drain()
	check(group[0].lobby.players[3].get("friend_code") == "c3".repeat(10) and group[0].lobby.players[1].friend_code == "b2".repeat(10), "a late code is added, a known one never changes")
	await close_all()
	root.remove_child(friends)
	friends.free()


func t_facts() -> void:
	var host := LocalHost.new()
	root.add_child(host)
	nodes.append(host)
	prepare(host, "Host")
	check(host.room_info().is_empty() and host.invite_slots() == 0, "nothing to report outside a room")
	host.create_room({"code": "ABC234"})
	check(host.room_info() == {"code": "ABC234", "kind": "match", "mode": "", "players": 1, "max": 6, "joinable": true, "host": true} and host.invite_slots() == 5, "an open room")
	var guest := make("Guest")
	join(host, guest)
	host.add_cpu("noel", "easy")
	await drain()
	check(guest.invite_slots() == 0 and guest.room_info().joinable and guest.room_info().players == 3 and host.invite_slots() == 3, "guests know the room, only the host counts seats")
	host._attempts["x"] = {"nj": "x", "cid": "x", "at": Time.get_ticks_msec()}
	check(host.invite_slots() == 2, "somebody who is joining keeps their seat")
	host._attempts.clear()
	check(await start([host, guest]) and host.invite_slots() == 0 and not host.room_info().joinable and not guest.room_info().joinable, "closed during a match")
	host.create_room({"code": "ABC234", "minigames": true})
	host.set_minigame_locked(true)
	check(host.room_info().kind == "minigames" and host.invite_slots() == 0, "a locked minigame takes nobody")
	host.create_room({"code": "ABC234", "lounge": true})
	check(host.room_info().kind == "lounge" and host.invite_slots() == 5, "the lounge")
