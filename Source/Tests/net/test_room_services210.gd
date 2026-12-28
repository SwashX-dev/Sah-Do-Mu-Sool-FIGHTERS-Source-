extends "res://Tests/net/test_recovery112.gd"
## Integration of the production adapters with Net over isolated in-process links.
## The wallets live only in memory. Save persistence is covered in Tests/gifts.

const GiftService := preload("res://Scripts/gifts/gifts.gd")
const MiniRoom := preload("res://Scripts/minigames/room.gd")
const Snapshot := preload("res://Scripts/minigames/snapshot.gd")
const Game := preload("res://Scripts/minigames/round.gd")


class Wallet extends "res://Scripts/meta/save.gd":
	func commit() -> bool:
		return true


func _initialize() -> void:
	await process_frame
	await partial_roster()
	await receipt_lost()
	await rounds(2, 0)
	await rounds(3, 3)
	await rounds(6, 0)
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func flush_links() -> void:
	for i in 10:
		await process_frame


func partial_roster() -> void:
	var net := make("Host")
	var store := Wallet.new()
	var service := GiftService.new()
	service.configure(store, net)
	var events := []
	service.changed.connect(func() -> void: events.append(net.room_members()))
	net._host = true
	net.lobby = {"players": [{"slot": 0, "name": "Alpha", "char": "noel", "connected": true},
			{"slot": 1, "name": "Bravo", "char": "kyle", "connected": true}]}
	net._set_state(net.S.LOBBY)
	check(events == [[]] and service.recipients().is_empty(), "Gifts observes a lobby transition safely before visit IDs are available")
	net.lobby.players[0]["id"] = "1".repeat(16)
	net.lobby.players.append({"slot": 2, "id": "2".repeat(16)})
	net.lobby_changed.emit(net.lobby)
	var members: Array = net.room_members()
	check(members.size() == 2 and members[0].me and members[0].team == 0 and not members[0].voice \
		and not members[1].connected and service.recipients().is_empty(), "partial seats default to disconnected with no team or voice")
	service.free()
	var received: Array = []
	net.gift_message.connect(func(_id: String, packet: Dictionary) -> void: received.append(packet))
	net._set_state(net.S.IN_MATCH)
	net._receive_gift("guest", {"kind": "give"})
	check(received.is_empty(), "combat defers incoming wallet work until a later retry")
	net._set_state(net.S.LOBBY)
	net.minigame_playing = true
	net._receive_gift("guest", {"kind": "give"})
	check(received.is_empty(), "a minigame round defers incoming wallet work too")
	net.minigame_playing = false
	net._receive_gift("guest", {"kind": "give"})
	check(received.size() == 1 and net.allow_new_payment("guest") and not net.allow_new_payment("guest")
			and net.allow_new_payment("other"), "new payment budget applies independently for each sender")
	store.free()
	await close_all()


func receipt_lost() -> void:
	var keys := [Crypto.new().generate_rsa(2048), Crypto.new().generate_rsa(2048)]
	var group := await room(3)
	var host: Node = group[0]
	var sender: Node = group[1]
	var recipient: Node = group[2]
	var destination: String = host.lobby.players[2].id
	var stores := [Wallet.new(), Wallet.new()]
	var services := [GiftService.new(), GiftService.new()]
	for i in 2:
		stores[i].profile.coins = 500
		services[i].configure(stores[i], group[i+1])
		check(services[i]._book.initialize(keys[i]), "initialize isolated wallet %d" % i)
	var a: GiftService = services[0]
	var b: GiftService = services[1]
	a.watch(true)
	await flush_links()
	var quote := a.review(destination, 100)
	if check(quote.get("peer") == b.account_id() and not b.account_id().is_empty(), "guest-to-guest challenge and proof verify over the host relay"):
		# Recipient has committed the credit when the return path fails. The sender must retry the same payment.
		recipient.get_meta("wire").cut_at = "gift"
		check(a.confirm(quote.token) == "pending" and a.confirm(quote.token) == "stale", "only one confirmation debits the sender")
		await flush_links()
		check(a.pending_count() == 1 and a.balance() == 400 and b.balance() == 600, "lost receipt leaves the debit pending")
		cut(recipient)
		host._interrupt(2)
		recipient._interrupt()
		await flush_links()
		resume(host, recipient)
		await flush_links()
		a.pump()
		await flush_links()
		check(a.pending_count() == 0 and a.balance() == 400 and b.balance() == 600, "reconnect, identify and retry settles without a second credit")
		check(a.history().size() == 1 and b.history().size() == 1 and a.history()[0].tx == b.history()[0].tx \
			and a.history()[0].status == "delivered" and b.history()[0].status == "received", "both histories retain one matching transaction")
	for i in 2:
		services[i].free()
		stores[i].free()
	await close_all()


func rounds(humans: int, cpus: int) -> void:
	var group := await room(humans, cpus)
	var host: Node = group[0]
	host.set_minigames(true)
	await flush_links()
	var adapters: Array[MiniRoom] = []
	var results := []
	for net: Node in group:
		var adapter := MiniRoom.new()
		adapter.completed.connect(func(game: Game) -> void: results.append(Snapshot.pack(game)))
		adapter.attach(net, "dojo", false)
		adapters.append(adapter)
	await flush_links()
	var lead := adapters[0]
	var label := "%d humans and %d CPUs" % [humans, cpus]
	for mode: String in Game.MODES:
		lead.configure(mode, mode == "staff")
		await flush_links()
		for client: MiniRoom in adapters.slice(1):
			client.vote(true)
		await flush_links()
		if not check(lead.start(), "%s starts after a fresh vote with %s" % [mode, label]):
			break
		await flush_links()
		if not check(adapters.all(func(a: MiniRoom) -> bool: return a.current != null and a.current.mode == mode and a.current.round_seed == lead.current.round_seed), "round and seed agree"):
			break
		# Skip the countdown and sample live physics, inputs and one transmitted frame.
		lead.current.tick = 0
		for i in 6:
			for adapter: MiniRoom in adapters:
				adapter.pump(Game.C.IN_RIGHT)
			await process_frame
		await flush_links()
		var frame := Snapshot.pack(lead.current)
		check(adapters.all(func(a: MiniRoom) -> bool: return a.current != null and Snapshot.pack(a.current) == frame), "every presentation field matches the host")
		# Advance to a decisive final tick, then rematch under a different ruleset.
		results.clear()
		if mode == "dojo":
			lead.current.tick = lead.current.limit - 1
			lead.current.players[0].score = 5
		else:
			for p: Dictionary in lead.current.players.slice(1):
				p.out = true
				p.lives = 0
		lead.pump(0)
		await flush_links()
		check(results.size() == humans and results.all(func(data: Array) -> bool: return data == results[0]) \
			and not host._minigame_locked, "all %d participants receive the final score once, with admission reopened" % humans)
	for adapter: MiniRoom in adapters:
		adapter.close()
	await close_all()
