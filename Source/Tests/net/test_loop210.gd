extends SceneTree
## Gifts and minigames over real WebRTC data channels between three complete peers in this process.
## Everything from room keys to reconnect is the production path. Only the broker hop is replaced, by an
## in-memory route, and the ICE server list is empty: no broker, STUN or TURN is ever contacted.
## Each peer has its own throwaway save on disk and its own gift key. Run through the isolated test runner.
## Also checks whether a gift gets through after its sender froze for a moment.

const PeerLink := preload("res://Networking/peer_link.gd")
const SaveScript := preload("res://Scripts/meta/save.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const GiftService := preload("res://Scripts/gifts/gifts.gd")
const MiniRoom := preload("res://Scripts/minigames/room.gd")
const Snapshot := preload("res://Scripts/minigames/snapshot.gd")
const Game := preload("res://Scripts/minigames/round.gd")
const C := preload("res://Scripts/sim/sim_const.gd")

const COINS := 1000
const LIMIT_SECONDS := 210.0
const HELD := [0, C.IN_RIGHT, C.IN_LEFT | C.IN_BLOCK]
var owed := [] # balances once a gift sent during a round has settled
var early := [] # balances that changed before the round was over


## Stands in for a broker: forwards sealed payloads by topic, a frame later.
class LocalBus extends RefCounted:
	var routes: Array = []


class LocalRoute extends RefCounted:
	signal received(topic: String, payload: PackedByteArray)
	signal became_ready()
	var bus: LocalBus
	var url := ""
	var ready := false
	var ready_after_ms := -1
	var last_error := ""
	var topics := PackedStringArray()
	var queue: Array = []

	func open(p_url: String, p_topics: PackedStringArray) -> void:
		url = p_url
		topics = p_topics
		bus.routes.append(self)

	func set_topics(p_topics: PackedStringArray) -> void:
		topics = p_topics

	func recheck() -> void:
		pass

	func close() -> void:
		ready = false
		queue.clear()
		bus.routes.erase(self)

	func publish(topic: String, payload: PackedByteArray) -> bool:
		if not ready:
			return false
		for route: LocalRoute in bus.routes:
			if route.topics.has(topic):
				route.queue.append([topic, payload])
		return true

	func poll() -> void:
		if not ready and not topics.is_empty():
			ready = true
			ready_after_ms = 0
			became_ready.emit()
		var batch := queue
		queue = []
		for m: Array in batch:
			received.emit(m[0], m[1])


class LocalNet extends "res://Networking/net.gd":
	# Offers may be rate limited. Cut only after the credit has been committed.
	func send_gift(target_id: String, message: Dictionary) -> bool:
		if message.kind == "receipt" and get_meta("cut_on_receipt", false):
			set_meta("cut_on_receipt", false)
			_link.close()
			return false
		return super.send_gift(target_id, message)


	var bus: LocalBus
	var candidates: Array = []
	var ice_servers_used := 0

	func _open_signaling(listen: PackedStringArray) -> void:
		super._open_signaling(listen)
		var route := LocalRoute.new()
		route.bus = bus
		_sig._add(route, "memory")

	func _make_link(as_host: bool, attempt: Dictionary = {}) -> bool:
		ice_servers_used += NetConfig.ice_servers(config, _sig.turn if _sig != null else []).size()
		var made := super._make_link(as_host, attempt)
		if made:
			var a: Dictionary = attempt if as_host else _attempt
			a.link.local_candidates.connect(_note_candidates)
		return made

	func _note_candidates(list: Array) -> void:
		for c: Array in list:
			candidates.append(c[2])


## The autoload finds its save and room by path. These are given theirs.
class PeerGifts extends "res://Scripts/gifts/gifts.gd":
	func _ready() -> void:
		pass


var fails := 0
var bus := LocalBus.new()
var nodes: Array = []
var stores: Array = []
var services: Array = []
var adapters: Array = []
var sent := {} # Vector2i(round id, tick) -> what the host simulated
var heard := [0, 0, 0, 0]
var seen := [{}, {}, {}] # per peer: frames, wrong, back, last
var results := [[], [], []]


func check(ok: bool, what: String) -> bool:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1
	return ok


func until(condition: Callable, seconds: float = 25.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await process_frame
	return false


func make(who: String) -> LocalNet:
	var net := LocalNet.new()
	net.bus = bus
	root.add_child(net)
	net.config = {"signaling_url": "", "mqtt_brokers": [], "stun": [], "turn": [], "force_relay": false}
	net.player_name = who
	net.set_meta("error", "")
	net.set_meta("inbox", [])
	net.set_meta("cut_on_receipt", false)
	net.room_error.connect(func(kind: String, _text: String) -> void: net.set_meta("error", kind))
	net.gift_message.connect(func(_id: String, m: Dictionary) -> void:
		net.get_meta("inbox").append(m))
	nodes.append(net)
	return net


func _initialize() -> void:
	create_timer(LIMIT_SECONDS).timeout.connect(func() -> void:
		print("FAIL the whole test finishes in %d seconds\nRESULT FAIL" % LIMIT_SECONDS)
		quit(1))
	await process_frame
	if await open_room():
		await gifts()
		await receipt_lost()
		await minigames()
		if OS.get_cmdline_user_args().has("probe=stall"):
			await probe_stall()
		saves()
	await close_all()
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func in_sync() -> bool:
	return nodes.all(func(n: LocalNet) -> bool: return n.state == n.S.LOBBY and n.lobby.get("players") == nodes[0].lobby.players)


func open_room() -> bool:
	var host := make("Alpha")
	host.create_room({"minigames": true})
	if not check(await until(func() -> bool: return host.state == host.S.WAITING), "room keys and a dedicated minigame room"):
		return false
	for who: String in ["Bravo", "Charlie"]:
		var guest := make(who)
		guest.join_room(host.lobby.code)
		if not check(await until(func() -> bool: return in_sync(), 40.0), "%s joins through find, offer, answer and candidates" % who):
			print("INFO error=%s diagnostics=%s" % [guest.get_meta("error"), guest.diagnostics])
			return false
	host.add_cpu("noel", "normal")
	await until(in_sync)
	var real := true
	for slot in [1, 2]:
		for link: RefCounted in [host._peers[slot].link, nodes[slot]._link]:
			real = real and link is PeerLink and link._pc.get_connection_state() == WebRTCPeerConnection.STATE_CONNECTED \
				and link._ctl.get_ready_state() == WebRTCDataChannel.STATE_OPEN
	check(real, "both guests hold connected WebRTC peers with open control channels")
	local_only()
	return true


## Every address offered so far belongs to this machine, and no server was configured to learn another.
func local_only() -> void:
	var mine := IP.get_local_addresses()
	var total := 0
	var ok := true
	for net: LocalNet in nodes:
		ok = ok and net.ice_servers_used == 0 and net.config.mqtt_brokers.is_empty() and net.config.signaling_url == ""
		for line: String in net.candidates:
			total += 1
			var address := line.get_slice(" ", 4)
			ok = ok and line.contains(" typ host") and (address.contains(":") or address in mine)
	check(ok and total > 0, "no brokers or ICE servers, only this machine's own addresses (%d candidates)" % total)


func visit(slot: int) -> String:
	return nodes[0].lobby.players[slot].id


## The state one wallet shows for another peer in the room.
func trust(from: int, to: int) -> String:
	for row: Dictionary in services[from].recipients():
		if row.visit == visit(to):
			return row.state
	return ""


func pay(from: int, to: int, amount: int) -> String:
	services[from].watch(true)
	if not check(await until(func() -> bool: return trust(from, to) == "verified", 40.0), "peer %d verifies the key of peer %d" % [from, to]):
		return "unverified"
	var quote: Dictionary = services[from].review(visit(to), amount)
	return services[from].confirm(quote.get("token", "-"))


func coins() -> Array:
	return services.map(func(s: GiftService) -> int: return s.balance())


func settled() -> bool:
	return services.all(func(s: GiftService) -> bool: return s.pending_count() == 0)


func gifts() -> void:
	for i in 3:
		var store := SaveScript.new()
		store.dir = Files.base() + "loop210_%d/" % i
		store.profile.coins = COINS
		check(store.commit(), "separate save for peer %d" % i)
		stores.append(store)
		var service := PeerGifts.new()
		service.configure(store, nodes[i])
		root.add_child(service)
		services.append(service)
	check(await pay(1, 2, 125) == "pending" and await until(settled) and coins() == [1000, 875, 1125], "guest to guest gift %s" % [coins()])
	check(await pay(0, 1, 50) == "pending" and await until(settled) and coins() == [950, 925, 1125], "host to guest gift %s" % [coins()])
	check(await pay(2, 0, 25) == "pending" and await until(settled) and coins() == [975, 925, 1100], "guest to host gift %s" % [coins()])
	var ids: Array = services.map(func(s: GiftService) -> String: return s.account_id())
	check(ids[0] != ids[1] and ids[1] != ids[2] and ids[0] != ids[2], "three independent gift keys")
	var stray := false
	for i in 3:
		for m: Dictionary in nodes[i].get_meta("inbox"):
			if m.kind == "give":
				stray = stray or m.to != ids[i]
			elif m.kind in ["receipt", "decline"]:
				stray = stray or m.from != ids[i]
	check(not stray, "payments and receipts surface only at the peer they are for")


## The recipient has saved the credit when its connection dies, so the sender never hears about it.
func receipt_lost() -> void:
	var before := coins()
	var guest: LocalNet = nodes[2]
	guest.get_meta("inbox").clear()
	guest.set_meta("cut_on_receipt", true)
	check(await pay(1, 2, 100) == "pending", "a gift leaves just before the cut")
	if not check(await until(func() -> bool: return coins() == [before[0], before[1] - 100, before[2] + 100]) and services[1].pending_count() == 1,
			"credited, receipt lost, still pending for the sender"):
		return
	var id := visit(2)
	guest._interrupt()
	check(await until(func() -> bool: return guest.diagnostics.get("reconnects", 0) == 1 and in_sync() \
		and guest.lobby.players.all(func(p: Dictionary) -> bool: return p.connected), 30.0) and visit(2) == id, "a new WebRTC link resumes the same visit")
	check(await until(settled, 30.0), "the retry is answered with a receipt")
	var gives: Array = guest.get_meta("inbox").filter(func(m: Dictionary) -> bool: return m.kind == "give")
	check(gives.size() >= 2 and gives.all(func(m: Dictionary) -> bool: return m == gives[0]), "the same signed payment arrived %d times" % gives.size())
	check(coins() == [before[0], before[1] - 100, before[2] + 100], "one debit and one credit %s" % [coins()])
	var tx: String = gives[0].tx if not gives.is_empty() else "-"
	check([1, 2].all(func(i: int) -> bool: return services[i].history().filter(func(r: Dictionary) -> bool: return r.tx == tx).size() == 1), "one history entry on each side")


# ---- Minigames ----

## What the minigame screen does every physics tick.
func _pump() -> void:
	for i in adapters.size():
		var lead: MiniRoom = adapters[0]
		adapters[i].pump(HELD[i])
		if i == 0 and lead.current != null:
			sent[Vector2i(lead.revision, lead.current.tick)] = Snapshot.pack(lead.current)
			for slot in [1, 2]:
				heard[slot] |= int(lead._inputs[slot])


func _on_frame(i: int, m: Dictionary) -> void:
	var a: MiniRoom = adapters[i]
	if m.op != "frame" or a.current == null or m.id != a.revision:
		return
	var s: Dictionary = seen[i]
	s.frames += 1
	if m.data != sent.get(Vector2i(m.id, m.data[1])) or Snapshot.pack(a.current) != m.data:
		s.wrong += 1
	if m.data[1] < s.last:
		s.back += 1
	s.last = m.data[1]


func _on_completed(i: int, game: Game) -> void:
	var data := Snapshot.pack(game)
	results[i].append(data)
	if i == 0:
		sent[Vector2i(adapters[0]._ended, game.tick)] = data


func minigames() -> void:
	for i in 3:
		var a := MiniRoom.new()
		a.completed.connect(func(game: Game) -> void: _on_completed(i, game))
		a.attach(nodes[i], "dojo", false)
		adapters.append(a)
		if i > 0: # after the adapter, so it sees what the adapter made of the frame
			nodes[i].minigame_message.connect(func(_sender: int, m: Dictionary) -> void: _on_frame(i, m))
	physics_frame.connect(_pump)
	for mode: String in Game.MODES:
		if not await play(mode):
			break
	physics_frame.disconnect(_pump)
	for a: MiniRoom in adapters:
		a.close()


func play(mode: String) -> bool:
	var lead: MiniRoom = adapters[0]
	var guests: Array = adapters.slice(1)
	lead.configure(mode, mode == "staff")
	if not check(await until(func() -> bool: return guests.all(func(a: MiniRoom) -> bool: return a.revision == lead.revision and a.mode == mode)), "%s rules reach both guests" % mode):
		return false
	check(not lead.can_start(), "%s waits for this round's votes" % mode)
	for a: MiniRoom in guests:
		a.vote(true)
	if not check(await until(lead.can_start) and lead.start(), "%s starts once both have voted" % mode):
		return false
	sent[Vector2i(lead.revision, lead.current.tick)] = Snapshot.pack(lead.current)
	for i in 3:
		seen[i] = {"frames": 0, "wrong": 0, "back": 0, "last": -1000}
		results[i].clear()
	heard.fill(0)
	var seed_value: int = lead.current.round_seed
	if not check(await until(func() -> bool: return guests.all(func(a: MiniRoom) -> bool: return a.current != null and a.current.round_seed == seed_value)), "%s has one seed everywhere" % mode):
		return false
	if mode == "dojo": # the full countdown, then a refused visitor, a gift and a lost connection during play
		await until(func() -> bool: return lead.current == null or lead.current.tick >= 60)
		await busy_round(lead, seed_value)
	else:
		lead.current.tick = 0
	var from := [seen[1].frames, seen[2].frames]
	check(await until(func() -> bool: return seen[1].frames >= from[0] + 40 and seen[2].frames >= from[1] + 40), "%s streams at least 40 frames to each guest" % mode)
	if not check(lead.current != null, "%s is still running" % mode):
		return false
	check(heard[1] == HELD[1] and heard[2] == HELD[2], "%s: the host hears each guest's own buttons" % mode)
	# Decide the round on its next tick.
	if mode == "dojo":
		lead.current.tick = lead.current.limit - 1
		lead.current.players[0].score = 390
	else:
		for p: Dictionary in lead.current.players.slice(1):
			p.out = true
			p.lives = 0
	check(await until(func() -> bool: return results.all(func(r: Array) -> bool: return r.size() == 1)), "%s ends once for everybody" % mode)
	check(results.all(func(r: Array) -> bool: return r.size() == 1 and r[0] == results[0][0] and r[0][2] == 1), "%s: identical final state" % mode)
	check([1, 2].all(func(i: int) -> bool: return seen[i].wrong == 0 and seen[i].back == 0), "%s: every frame equals the host's own tick (%d and %d frames)" % [mode, seen[1].frames, seen[2].frames])
	check(not nodes[0]._minigame_locked, "%s reopens the room" % mode)
	if not owed.is_empty():
		check(early.is_empty(), "the receiver's wallet stays untouched during the round")
		check(await until(settled) and coins() == owed, "the gift settles once the round is over %s" % [coins()])
		owed = []
	return true


func busy_round(lead: MiniRoom, seed_value: int) -> void:
	var before := coins()
	check(await pay(1, 0, 10) == "pending", "a gift can be sent in the middle of a round")
	owed = [before[0] + 10, before[1] - 10, before[2]]
	var late := make("Delta")
	nodes.erase(late) # not one of the players
	late.join_room(nodes[0].lobby.code)
	check(await until(func() -> bool: return late.get_meta("error") != "", 30.0) and late.get_meta("error") == "full" and nodes[0].lobby.players.size() == 4, "a visitor is refused while the round is locked")
	late.free()
	var guest: LocalNet = nodes[2]
	guest._link.close()
	guest._interrupt()
	if not check(await until(func() -> bool: return lead.interrupted), "the host notices the lost link"):
		return
	var frozen: int = lead.current.tick
	for i in 10:
		await physics_frame
	check(not lead.interrupted or lead.current.tick == frozen, "the round pauses meanwhile")
	var had: int = seen[2].frames
	check(await until(func() -> bool: return guest.diagnostics.get("reconnects", 0) == 2 and not lead.interrupted and seen[2].frames > had, 30.0), "the guest reconnects over WebRTC and gets frames again")
	check(lead.current != null and lead.current.round_seed == seed_value and adapters[2].current != null and adapters[2].current.round_seed == seed_value \
		and lead.current.tick >= frozen, "the same round goes on")
	if services[1].pending_count() != 1 or coins()[0] != before[0]:
		early.append(coins())


## A sender whose game hangs longer than INTERRUPT_MS. The others see it leave and return, it notices nothing.
func probe_stall() -> void:
	for service: GiftService in services:
		service.watch(false) # nobody has the gift screen open
	await until(func() -> bool: return trust(2, 1) == "verified" and trust(1, 2) == "verified", 5.0)
	print("INFO before the stall: sender sees %s, recipient sees %s" % [trust(2, 1), trust(1, 2)])
	var frozen: Array = [nodes[2], services[2]]
	for n: Node in frozen:
		n.process_mode = Node.PROCESS_MODE_DISABLED
	var noticed := await until(func() -> bool: return not nodes[1].lobby.players[2].connected, 8.0)
	for n: Node in frozen:
		n.process_mode = Node.PROCESS_MODE_ALWAYS
	await until(func() -> bool: return in_sync() and nodes[1].lobby.players[2].connected, 10.0)
	print("INFO after the stall: noticed=%s reconnects=%s, sender sees %s, recipient sees %s" % [noticed, nodes[2].diagnostics.get("reconnects", 0), trust(2, 1), trust(1, 2)])
	var before := coins()
	var state := await pay(2, 1, 40)
	services[2].watch(false)
	var began := Time.get_ticks_msec()
	var arrived := await until(settled, 13.0)
	print("PROBE gift after a stall: %s, settled=%s after %.1f s, coins %s -> %s" % [state, arrived, (Time.get_ticks_msec() - began) / 1000.0, before, coins()])
	check(noticed and state == "pending" and arrived and coins() == [before[0], before[1] + 40, before[2] - 40],
			"post-stall transfer settles once with both gift screens closed")


func saves() -> void:
	var total := 0
	var same := true
	for i in 3:
		var again := SaveScript.new()
		again.dir = stores[i].dir
		again.load_profile()
		total += int(again.profile.coins)
		same = same and again.load_status == "ok" and again.profile.coins == services[i].balance() and again.profile.gifts == stores[i].profile.gifts
		again.free()
	check(same and total == COINS * 3, "all three saves reload with their gifts, and no gold appeared or vanished (%d)" % total)
	local_only()


func close_all() -> void:
	for service: Node in services:
		service.free()
	for net: LocalNet in nodes:
		net.leave_room()
	for i in 3:
		await process_frame
	for net: LocalNet in nodes:
		net.free()
	for store: Node in stores:
		Files.remove_dir(store.dir)
		store.free()
	Files.cleanup()
	bus.routes.clear()
