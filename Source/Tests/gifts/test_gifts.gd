extends SceneTree
## No broker, WebRTC or live accounts. Both endpoints use real Save commits
## and the production protocol codec, with explicit control over delivery.

const GiftsService := preload("res://Scripts/gifts/gifts.gd")
const Book := preload("res://Scripts/gifts/gift_book.gd")
const Proof := preload("res://Scripts/gifts/gift_proof.gd")
const SaveScript := preload("res://Scripts/meta/save.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Proto := preload("res://Networking/protocol.gd")
const Harness := preload("res://Tests/meta/harness.gd")

class Store extends SaveScript:
	var fail := false

	func commit() -> bool:
		return not fail and super.commit()


class Room extends Node:
	signal gift_message(sender: String, packet: Dictionary)
	signal lobby_changed(lobby: Dictionary)
	signal state_changed(state: int)
	signal coins_changed(balance: int, delta: int)

	var id: String
	var members: Array
	var queue: Array
	var online := true
	var drop := false
	var rejected := 0
	var deltas := []

	func in_room() -> bool:
		return online

	func room_members() -> Array:
		var rows := members.duplicate(true)
		for row: Dictionary in rows:
			row.me = row.id == id
		return rows

	func send_gift(target: String, packet: Dictionary) -> bool:
		var frame := Proto.parse_ctl(Proto.encode_ctl({"t": "gift", "target": target, "message": packet}))
		if frame.is_empty() or JSON.stringify(frame).contains("PRIVATE KEY"):
			rejected += 1
			return false
		var wire := Proto.parse_ctl(Proto.encode_ctl({"t": "gift_from", "id": id, "target": target, "message": frame.message}))
		if wire.is_empty():
			rejected += 1
			return false
		if not online or drop:
			return false
		queue.append(wire)
		return true


var t := Harness.new()
var members := [
	{"id": "aaaa000000000001", "name": "Robin", "connected": true},
	{"id": "bbbb000000000002", "name": "Pat", "connected": true},
]
var queue := []
var rooms: Array[Room] = []
var stores: Array[Store] = []
var services: Array[GiftsService] = []


func _initialize() -> void:
	_run.call_deferred()


func _boot(slot: int, fresh: bool) -> void:
	var store := Store.new()
	store.dir = Files.base() + "gift_%d/" % slot
	if fresh:
		store.profile.coins = 5000 if slot == 0 else 100
		t.check(store.commit(), "save isolated wallet %d" % slot)
	else:
		store.load_profile()
		t.check(store.load_status == "ok", "restore wallet %d" % slot)
	var room := Room.new()
	room.id = members[slot].id
	room.members = members
	room.queue = queue
	room.coins_changed.connect(func(_balance: int, delta: int) -> void: room.deltas.append(delta))
	var service := GiftsService.new()
	service.configure(store, room, room)
	rooms.append(room)
	stores.append(store)
	services.append(service)


func _shutdown() -> void:
	for index: int in services.size():
		services[index]._exit_tree()
		services[index].free()
		rooms[index].free()
		stores[index].free()
	services.clear()
	rooms.clear()
	stores.clear()
	queue.clear()


func _drain() -> void:
	for i: int in 48:
		if queue.is_empty():
			return
		var wire: Dictionary = queue.pop_front()
		for room: Room in rooms:
			if room.id == wire.target:
				room.gift_message.emit(wire.id, wire.message)
	t.check(false, "no message echo loop")


func _run() -> void:
	if not Files.is_temporary():
		t.check(false, "requires isolated temporary save root")
		t.finish(self)
		return
	_boot(0, true)
	_boot(1, true)
	if services[0]._book == null:
		t.check(false, "service compiled and configured")
		_shutdown()
		t.finish(self)
		return
	rooms[0].online = false
	services[0].watch(true)
	t.check(services[0]._worker == null and services[0].recipients().is_empty() and queue.is_empty(),
		"offline history never starts discovery or generates an identity")
	services[0].watch(false)
	rooms[0].online = true
	rooms[0].state_changed.emit(1)
	services[0].pump()
	t.check(services[0]._worker == null and queue.is_empty(), "idle private room never broadcasts a profile key")
	services[0].watch(true)
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		for service: GiftsService in services:
			service._process(0.02)
		_drain()
		if services[0].recipients()[0].state == "verified" and services[1].recipients()[0].state == "verified":
			break
		await process_frame
	t.check(services[0].account_id() != "" and services[1].account_id() != "", "lazy key generation and committed identities")
	t.check(rooms[0].rejected == 0 and rooms[1].rejected == 0, "real wire validation and no private keys sent")
	t.check(services[0].recipients()[0].state == "verified" and services[1].recipients()[0].state == "verified",
		"mutual challenge completed with receiver screen closed")
	if t.failed == 0:
		_basic()
	if t.failed == 0:
		_validation()
		_interruptions()
	if t.failed == 0:
		_malicious()
		_rebind()
		_concurrent()
		_capacity()
	if t.failed == 0 and root.get_node_or_null("App") != null:
		await _screen()
	_shutdown()
	for index: int in 2:
		Files.remove_dir(Files.base() + "gift_%d/" % index)
	t.finish(self)


func _basic() -> void:
	var visit := rooms[1].id
	var a := services[0]
	var b := services[1]
	var quote := a.review(visit, 100)
	t.check(quote.get("balance") == 5000 and quote.get("peer") == b.account_id(), "quote binds recipient and balance")
	if quote.is_empty():
		return
	t.check(a.confirm(quote.token) == "pending" and queue.size() == 1, "one durable give queued")
	t.check(a.confirm(quote.token) == "stale" and a.review(visit, 100).is_empty(), "double confirmation and duplicate pending prevented")
	t.check(a.balance() == 4900 and b.balance() == 100 and a.pending_count() == 1, "debit committed before delivery")
	_drain()
	t.check(a.pending_count() == 0 and b.balance() == 200 and a.balance() == 4900, "acknowledged once by intended peer")
	t.check(rooms[0].deltas == [-100] and rooms[1].deltas == [100], "economy notified once on each device")
	t.check(a.history()[0].status == "delivered" and b.history()[0].status == "received" and a.history()[0].tx == b.history()[0].tx,
		"matching history with a unique transaction ID")


func _validation() -> void:
	var a := services[0]
	var visit := rooms[1].id
	for bad: Variant in [null, false, "1", -1, 0, 2.5, 1.0, 5001, 9999999999]:
		t.check(a.review(visit, bad).is_empty(), "reject invalid or unavailable amount %s" % str(bad))
	for bad: Variant in [null, true, -10, 14.4, "100", 1000000000]:
		stores[0].profile.coins = bad
		t.check(a.review(visit, 1).is_empty(), "fail closed for invalid balance %s" % str(bad))
	stores[0].profile.coins = 4900
	t.check(a.review(rooms[0].id, 1).is_empty() and a.review("cccc000000000003", 1).is_empty(), "no local, missing or CPU recipient")
	var quote := a.review(visit, 200)
	stores[0].profile.coins = 4899
	t.check(a.confirm(quote.token) == "stale", "second balance check at confirmation")
	stores[0].profile.coins = 4900
	quote = a.review(visit, 200)
	a.cancel()
	t.check(a.confirm(quote.token) == "stale", "cancel invalidates review")
	quote = a.review(visit, 200)
	members[1].connected = false
	rooms[0].lobby_changed.emit({})
	members[1].connected = true
	rooms[0].lobby_changed.emit({})
	t.check(a.confirm(quote.token) == "stale", "a disconnect cancels a pending review even when the same visit returns")
	a.pump()
	_drain()
	quote = a.review(visit, 200)
	var before := stores[0].profile.duplicate(true)
	stores[0].fail = true
	t.check(a.confirm(quote.token) == "save" and queue.is_empty() and stores[0].profile == before, "failed debit rolls back without transmitting")
	stores[0].fail = false
	t.check(a.confirm(quote.token) == "stale", "failed commitment consumes confirmation")


func _restart() -> void:
	_shutdown()
	members[0].id = Proof.nonce().left(16)
	members[1].id = Proof.nonce().left(16)
	_boot(0, false)
	_boot(1, false)


func _interruptions() -> void:
	var quote := services[0].review(rooms[1].id, 300)
	quote.amount = 1000
	quote.peer = "0000"
	rooms[0].drop = true
	t.check(services[0].confirm(quote.token) == "pending" and queue.is_empty(), "transport unavailable after debit leaves pending outbox")
	var first: Dictionary = services[0].history()[0]
	t.check(first.amount == 300 and first.peer == services[1].account_id(), "external mutation of quote cannot redirect or increase payment")
	_restart()
	var a := services[0]
	var b := services[1]
	t.check(a.pending_count() == 1 and a.balance() == 4600 and b.balance() == 200, "restart before first transmission retains debit and outbox")
	stores[1].fail = true
	a.pump()
	_drain()
	t.check(a.pending_count() == 1 and b.balance() == 200 and rooms[1].deltas.is_empty(), "failed credit does not acknowledge, notify or consume transaction")
	stores[1].fail = false
	a.pump()
	if queue.is_empty():
		t.check(false, "retry emitted")
		return
	var replay: Dictionary = queue.pop_front()
	t.check(replay.message.tx == first.tx and replay.target == rooms[1].id, "same transaction finds verified key at a new visit")
	rooms[1].gift_message.emit(rooms[0].id, replay.message)
	t.check(b.balance() == 500 and queue.size() == 1 and a.pending_count() == 1, "receiver committed, receipt still in flight")
	queue.clear()
	_restart()
	a = services[0]
	b = services[1]
	stores[0].fail = true
	a.pump()
	_drain()
	t.check(b.balance() == 500 and rooms[1].deltas.is_empty() and a.pending_count() == 1, "lost receipt after restart and failed settlement save cause no second credit")
	stores[0].fail = false
	a.pump()
	_drain()
	t.check(a.pending_count() == 0 and a.balance() == 4600 and b.balance() == 500, "reconnect settles only the original debit")
	var before: int = stores[1].profile.revision
	rooms[1].gift_message.emit(rooms[0].id, replay.message)
	_drain()
	t.check(stores[1].profile.revision == before and b.history().size() == 2 and a.history().size() == 2,
		"replayed give after successful receipt writes neither history nor gold")


func _malicious() -> void:
	var a := services[0]
	var b := services[1]
	var quote := a.review(rooms[1].id, 175)
	a.confirm(quote.token)
	var gift: Dictionary = queue.pop_front().message
	var sender := a.account_id()
	var target := b.account_id()
	var other := Crypto.new().generate_rsa(2048)
	var alien := other.save_to_string(true).sha256_text()
	var tx: String = gift.tx
	var tampering := [
		{"amount": -20}, {"amount": 0}, {"amount": 175.1}, {"amount": 1000000000}, {"amount": 176},
		{"amount": "175"}, {"id": "extra"}, {"from": target}, {"from": alien}, {"to": alien},
		{"tx": Proof.nonce()}, {"kind": "receipt"}, {"sig": "x"}, {"sig": "a".repeat(344)},
	]
	for edit: Dictionary in tampering:
		var fake := gift.duplicate()
		fake.merge(edit, true)
		rooms[1].gift_message.emit(rooms[0].id, fake)
	rooms[1].gift_message.emit("cccc000000000003", gift)
	rooms[1].gift_message.emit(rooms[0].id, Proof.payment(other, "give", tx, sender, target, 175))
	rooms[1].gift_message.emit(rooms[0].id, Proof.payment(a._key, "give", tx, sender, alien, 175))
	t.check(b.balance() == 500 and queue.is_empty(), "tamper, spoofed visit, forged sender, reflection and wrong destination all rejected")
	var receipt := Proof.payment(b._key, "receipt", tx, sender, target, 175)
	var flipped := receipt.duplicate()
	flipped.kind = "decline"
	for fake: Dictionary in [
		flipped, Proof.payment(other, "decline", tx, sender, target, 175),
		Proof.payment(a._key, "receipt", tx, sender, target, 175),
		Proof.payment(b._key, "decline", tx, sender, target, 176),
		Proof.payment(b._key, "receipt", Proof.nonce(), sender, target, 175),
		Proof.payment(b._key, "receipt", tx, alien, target, 175),
	]:
		rooms[0].gift_message.emit(rooms[1].id, fake)
	rooms[0].gift_message.emit("cccc000000000003", receipt)
	t.check(a.balance() == 4425 and a.pending_count() == 1, "forged, altered, stale and misrouted receipts cannot settle or refund")
	rooms[1].gift_message.emit(rooms[0].id, gift)
	_drain()
	rooms[1].gift_message.emit(rooms[0].id, Proof.payment(a._key, "give", tx, sender, target, 999))
	rooms[0].gift_message.emit(rooms[1].id, receipt)
	rooms[0].gift_message.emit(rooms[1].id, Proof.payment(b._key, "decline", tx, sender, target, 175))
	t.check(b.balance() == 675 and a.balance() == 4425 and a.pending_count() == 0 and queue.is_empty(),
		"same ID with conflicting signed amount and late contradictory decisions have no effect")
	# Rebind the visit, capture its challenge, then try an old proof or a proof
	# made for another room name, destination or source visit.
	rooms[0].online = false
	rooms[0].state_changed.emit(0)
	rooms[0].online = true
	a.watch(true)
	var nonce: String = queue.pop_front().message.nonce
	var src := rooms[1].id
	var dst := rooms[0].id
	for bad: Dictionary in [
		Proof.identity(b._key, Proof.nonce(), src, dst, "Pat"),
		Proof.identity(b._key, nonce, dst, src, "Pat"),
		Proof.identity(b._key, nonce, src, dst, "Robin"),
	]:
		rooms[0].gift_message.emit(src, bad)
	t.check(a.review(src, 10).is_empty(), "reject replayed or cross-visit identity proofs and renamed identity")
	rooms[0].gift_message.emit(src, Proof.identity(a._key, nonce, src, dst, "Pat"))
	t.check(a.recipients()[0].state == "self" and a.review(src, 10).is_empty(), "different room slots sharing same profile key cannot self-gift")
	rooms[0].online = false
	rooms[0].state_changed.emit(0)
	rooms[0].online = true
	a.pump()
	_drain()


func _rebind() -> void:
	var a := services[0]
	var b := services[1]
	var visit := rooms[1].id
	var old := a.review(visit, 100)
	members.append({"id": "cccc000000000003", "name": "Pat", "connected": true})
	a.pump()
	var nonce: String = queue.pop_front().message.nonce
	rooms[0].gift_message.emit(members[2].id, Proof.identity(b._key, nonce, members[2].id, rooms[0].id, "Pat"))
	t.check(a.recipients()[0].state == "duplicate" and a.confirm(old.token) == "stale", "two visits presenting the same recipient key invalidate confirmation")
	members.pop_back()
	rooms[0].lobby_changed.emit({})
	# Replay decisions are not evicted when the visible journal fills.
	var original := Proof.payment(a._key, "give", Proof.nonce(), a.account_id(), b.account_id(), 7)
	rooms[1].gift_message.emit(rooms[0].id, original)
	queue.clear()
	var recent: Array = stores[1].profile.gifts.history
	var exemplar: Dictionary = recent[0].duplicate()
	exemplar.tx = Proof.nonce()
	recent.clear()
	for i: int in Book.HISTORY_LIMIT:
		recent.append(exemplar.duplicate())
	var new_gift := Proof.payment(a._key, "give", Proof.nonce(), a.account_id(), b.account_id(), 1)
	rooms[1].gift_message.emit(rooms[0].id, new_gift)
	queue.clear()
	t.check(b.history().size() == Book.HISTORY_LIMIT and b.history()[0].tx == new_gift.tx, "bounded visible history rolls over")
	var saved_balance := b.balance()
	rooms[1].gift_message.emit(rooms[0].id, original)
	t.check(b.balance() == saved_balance and queue.pop_front().message.kind == "receipt", "replay after history rotation returns receipt without credit")


func _concurrent() -> void:
	var a := services[0]
	var b := services[1]
	var left := a.balance()
	var right := b.balance()
	var first := a.review(rooms[1].id, 100)
	var second := b.review(rooms[0].id, 50)
	a.confirm(first.token)
	b.confirm(second.token)
	queue.reverse()
	_drain()
	t.check(a.pending_count() == 0 and b.pending_count() == 0 and a.balance() == left - 50 and b.balance() == right + 50,
		"simultaneous two-way gifts settle independently in reverse order")


func _capacity() -> void:
	var a := services[0]
	var b := services[1]
	var limit := SaveScript.COIN_LIMIT
	stores[1].profile.coins = limit - 1
	var quote := a.review(rooms[1].id, 200)
	a.confirm(quote.token)
	var gift: Dictionary = queue.pop_front().message
	stores[1].fail = true
	rooms[1].gift_message.emit(rooms[0].id, gift)
	t.check(queue.is_empty() and a.pending_count() == 1, "decline never leaves a failed recipient save")
	stores[1].fail = false
	rooms[1].gift_message.emit(rooms[0].id, gift)
	var decline: Dictionary = queue.pop_front().message
	t.check(decline.kind == "decline" and b.balance() == limit - 1, "recipient never receives a partial credit")
	stores[1].profile.coins = 675
	t.check(stores[1].commit(), "persist recipient spending before restart")
	rooms[1].gift_message.emit(rooms[0].id, gift)
	t.check(queue.pop_front().message.kind == "decline" and b.balance() == 675, "decline remembered after recipient spends")
	stores[0].profile.coins = limit
	rooms[0].gift_message.emit(rooms[1].id, decline)
	t.check(a.pending_count() == 1 and a.history()[0].status == "returning" and a.balance() == limit, "wallet filled after debit preserves refund due")
	_restart()
	a = services[0]
	rooms[0].online = false
	stores[0].profile.coins = limit - 200
	stores[0].fail = true
	a.pump()
	t.check(a.pending_count() == 1 and a.balance() == limit - 200, "failed offline refund save stays retryable")
	stores[0].fail = false
	a.pump()
	a.pump()
	t.check(a.balance() == limit and a.pending_count() == 0 and rooms[0].deltas == [200], "refund completes once offline after restart when space opens")
	rooms[0].online = true
	a.watch(true)
	_drain()
	rooms[0].gift_message.emit(rooms[1].id, decline)
	t.check(a.balance() == limit and rooms[0].deltas == [200], "replayed decline cannot refund twice")


func _screen() -> void:
	var scene: PackedScene = load("res://UI/Screens/gifts.tscn")
	var screen: Variant = scene.instantiate()
	if not screen.has_method("enter"):
		t.check(false, "gift screen loads")
		screen.free()
		return
	screen.service = services[0]
	root.add_child(screen)
	screen.enter({"recipient": rooms[1].id})
	await process_frame
	await process_frame
	t.check(screen._picker.selected == 1 and screen._identity.text.contains("Verified"), "preselected recipient is verified and visible")
	t.check(screen._entry.get_global_rect().end.y < screen._review.get_global_rect().position.y \
		and screen._review.get_global_rect().end.y < screen.size.y - 104, "amount and review fit above the footer")
	t.check(screen._entry.get_global_rect().end.x < screen._history.get_global_rect().position.x \
		and screen._history.get_global_rect().end.x < screen.size.x, "entry and history stay in separate columns")
	var col: Control = screen._entry.get_parent()
	var scroll: ScrollContainer = col.get_parent().get_parent()
	var shortcuts: HBoxContainer = col.get_child(screen._entry.get_index() - 1)
	var first: Button = shortcuts.get_child(0)
	var clip := scroll.get_global_rect()
	t.check(clip.encloses(screen._back.get_global_rect().grow(7)) and clip.encloses(first.get_global_rect().grow(7)),
		"Back and first shortcut focus rings fit inside the scroll clip")
	var style: StyleBoxFlat = first.get_theme_stylebox(&"normal")
	t.check(style.border_width_left > 0 and style.content_margin_left == 8 and screen._picker.get_theme_constant(&"arrow_margin") == 18,
		"shortcuts have compact bordered styles and recipient arrow is inset")
	for invalid: String in ["", "-1", "+12", "0", " 5", "1.2", "1,000", "1e4", "1000000000"]:
		screen._entry.text = invalid
		screen._edit(invalid)
		t.check(screen._review.disabled, "screen rejects '%s'" % invalid)
	for index: int in 5:
		var preset: int = [100, 500, 1000, 5000, 10000][index]
		shortcuts.get_child(index).pressed.emit()
		t.check(not screen._review.disabled and screen._entry.text == str(preset), "shortcut %d previews valid gift" % preset)
	screen._entry.text = "125"
	screen._edit("125")
	t.check(screen._remaining.text == "999,999,874", "custom amount previews remaining gold")
	screen._ask()
	t.check(screen._dialog.first_focus().text == "Cancel", "safe default focus for confirmation")
	screen._dialog.cancel()
	t.check(services[0].pending_count() == 0, "back from dialog abandons review")
	screen._ask()
	screen._dialog.answered.emit(true)
	_drain()
	await process_frame
	t.check(services[0].history()[0].status == "delivered" and screen._entry.text == "", "confirmed custom amount delivers and resets input")
	t.check(screen._history.get_child_count() == 3 and not screen._older.disabled, "history page bounded")
	screen._move_page(1)
	t.check(screen._page == 1 and not screen._newer.disabled, "history navigable")
	rooms[0].online = false
	rooms[0].state_changed.emit(0)
	await process_frame
	t.check(screen._picker.disabled and screen._review.disabled and screen.first_focus() == screen._back, "disconnected screen keeps history and cannot confirm")
	screen.leave()
	screen.queue_free()
	await process_frame
