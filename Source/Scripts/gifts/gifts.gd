extends Node
## Session adapter for private-room gold. The UI can close at any time.
## No timeout refunds: a lost receipt is indistinguishable from a lost gift.
## A trusted account ledger would need to own both balances for independent
## validation of earnings, protection from save rollback or offline delivery.

signal changed()

const Book := preload("res://Scripts/gifts/gift_book.gd")
const Proof := preload("res://Scripts/gifts/gift_proof.gd")
const Proto := preload("res://Networking/protocol.gd")
const SaveScript := preload("res://Scripts/meta/save.gd")
const RETRY_SECONDS := 3.0

var error := ""
var _net: Node
var _book: Book
var _key: CryptoKey
var _account := ""
var _worker: Thread
var _watching := false
var _until_retry := 0.0
var _visit := ""
var _display_name := ""
var _peers := {}
var _draft := {}


func _ready() -> void:
	configure(get_node("/root/Save"), get_node("/root/Net"), get_node("/root/Economy"))


## Tests provide independent saves and offline endpoints.
func configure(store: SaveScript, room: Node, economy: Node = null) -> void:
	_net = room
	_book = Book.new(store, economy)
	_net.connect(&"gift_message", _on_packet)
	_net.connect(&"lobby_changed", _on_room)
	_net.connect(&"state_changed", _on_room)
	store.profile_changed.connect(_on_profile)


func _exit_tree() -> void:
	if _worker != null:
		_worker.wait_to_finish()
		_worker = null


func _on_profile() -> void:
	changed.emit()


func _on_room(_event: Variant) -> void:
	_refresh_members()
	_until_retry = 0.0
	changed.emit()


func watch(on: bool) -> void:
	_watching = on
	if on:
		pump()
	else:
		_draft.clear()


func _process(delta: float) -> void:
	if _worker != null and not _worker.is_alive():
		var generated: CryptoKey = _worker.wait_to_finish()
		_worker = null
		if not _book.initialize(generated):
			error = "Could not save your gift key. Check your save and try again."
			changed.emit()
			_until_retry = RETRY_SECONDS
			return
		_until_retry = 0.0
	_until_retry -= delta
	if _until_retry <= 0.0:
		pump()


static func _generate_key() -> CryptoKey:
	return Crypto.new().generate_rsa(2048)


## Never silently replace an existing profile key. A replacement could not
## collect a receipt for a debit made under the original identity.
func _load_key() -> bool:
	var data := _book.ledger()
	if _key != null and data.get("id") == _account and data.get("private") == _key.save_to_string():
		return _book.usable()
	_key = null
	_account = ""
	_draft.clear()
	if data.is_empty() and _book.balance() >= 0:
		if OS.has_feature("web"):
			# The single-threaded web template cannot start a worker thread.
			if not _book.initialize(_generate_key()):
				error = "Could not save your gift key. Check browser storage and try again."
				return false
			return _load_key()
		if _worker == null:
			_worker = Thread.new()
			if _worker.start(_generate_key) != OK:
				_worker = null
				error = "Could not create your gift key."
		return false
	if _book.usable() and data.private.begins_with("-----BEGIN RSA PRIVATE KEY-----"):
		var key := CryptoKey.new()
		if key.load_from_string(data.private) == OK and key.save_to_string(true).sha256_text() == data.get("id"):
			_key = key
			_account = data.id
			error = ""
			return true
	error = "Your wallet or gift records could not be verified."
	return false


func account_id() -> String:
	return _account


func balance() -> int:
	return _book.balance()


func history() -> Array:
	return _book.history()


func pending_count() -> int:
	return _book.pending().size()


## Only connected people have routes. Bind a challenge to both the visit
## and display name, discard it on a disconnect, rename or roster replacement.
func _refresh_members() -> void:
	var own := ""
	var own_name := ""
	var present := {}
	if _net.in_room():
		for member: Dictionary in _net.room_members():
			if not member.connected or not Proto.is_hex(member.id, 16):
				continue
			if member.me:
				own = member.id
				own_name = member.name
			else:
				present[member.id] = member.name
	if own.is_empty() or own != _visit or own_name != _display_name:
		_peers.clear()
		_draft.clear()
		_visit = own
		_display_name = own_name
	if own.is_empty():
		return
	present.erase(own)
	for visit: String in _peers.keys():
		if present.get(visit) != _peers[visit].name:
			if _draft.get("visit") == visit:
				_draft.clear()
			_peers.erase(visit)
	for visit: String in present:
		if not _peers.has(visit):
			_peers[visit] = {"name": present[visit], "id": "", "nonce": "", "reply": "", "key": null}


func _unique(peer_id: String) -> bool:
	if peer_id.is_empty() or peer_id == _account:
		return false
	var count := 0
	for peer: Dictionary in _peers.values():
		if peer.id == peer_id:
			count += 1
	return count == 1


func recipients() -> Array:
	_refresh_members()
	var result := []
	for visit: String in _peers:
		var peer: Dictionary = _peers[visit]
		var state := "verified"
		if peer.id == "":
			state = "checking"
		elif peer.id == _account:
			state = "self"
		elif not _unique(peer.id):
			state = "duplicate"
		elif _book.pending().has(peer.id):
			state = "pending"
		result.append({"visit": visit, "peer": peer.id, "name": peer.name, "state": state})
	return result


## No discovery traffic in an idle room. Open the gift screen, recover a
## queued payment or respond to a connected player's challenge.
func pump() -> void:
	_until_retry = RETRY_SECONDS
	if not _watching and pending_count() == 0 and not _handshaking():
		return
	_refresh_members()
	if _peers.is_empty() and _book.ledger().is_empty():
		return
	if not _load_key():
		return
	for id: String in _book.pending().keys():
		var entry: Variant = _book.pending()[id]
		if entry is Dictionary and entry.has("decline"):
			_book.collect_return(id)
	for visit: String in _peers.keys():
		var peer: Dictionary = _peers[visit]
		if peer.id == "" and (_watching or pending_count() > 0 or peer.reply != "" or peer.nonce != ""):
			_challenge(visit, peer)
		if peer.reply != "":
			_reply(visit, peer)
		_dispatch(visit, peer)


func _handshaking() -> bool:
	for peer: Dictionary in _peers.values():
		if peer.nonce != "" or peer.reply != "":
			return true
	return false


func _challenge(visit: String, peer: Dictionary) -> void:
	if peer.nonce == "":
		peer.nonce = Proof.nonce()
	_net.send_gift(visit, {"kind": "challenge", "nonce": peer.nonce})


func _reply(visit: String, peer: Dictionary) -> void:
	var nonce: String = peer.reply
	peer.reply = ""
	_net.send_gift(visit, Proof.identity(_key, nonce, _visit, visit, _display_name))


func _dispatch(visit: String, peer: Dictionary) -> void:
	if not _unique(peer.id):
		return
	var entry: Variant = _book.pending().get(peer.id)
	if not entry is Dictionary or entry.has("decline") or not entry.get("packet") is Dictionary:
		return
	var packet: Dictionary = entry.packet
	if packet.get("kind") == "give" and Proof.verified(packet, _key, _account, peer.id):
		_net.send_gift(visit, packet.duplicate())


func _on_packet(visit: String, raw: Dictionary) -> void:
	_refresh_members()
	if not _peers.has(visit):
		return
	var packet := Proto.clean_gift(raw)
	if packet.is_empty():
		return
	var peer: Dictionary = _peers[visit]
	if packet.kind == "challenge":
		peer.reply = packet.nonce
		if _load_key():
			if peer.id == "" and peer.nonce == "":
				_challenge(visit, peer)
			_reply(visit, peer)
		return
	if _key == null or not _load_key():
		return
	if packet.kind == "identity":
		if peer.id != "" or peer.nonce == "":
			return
		var key := Proof.check_identity(packet, peer.nonce, visit, _visit, peer.name)
		if key != null:
			peer.key = key
			peer.id = packet.pub.sha256_text()
			peer.nonce = ""
			changed.emit()
			_dispatch(visit, peer)
		return
	# A brief stall can clear only the recipient's copy of the verified key.
	# Recheck the sender, then let the normal retry deliver the signed packet.
	if packet.kind == "give" and peer.id == "" and peer.nonce == "":
		_challenge(visit, peer)
		return
	if not _unique(peer.id):
		return
	if packet.kind == "give":
		if not Proof.verified(packet, peer.key, peer.id, _account):
			return
		# Receipt retries only read the ledger. Never delay those after a reconnect.
		if _net.has_method("allow_new_payment") and not _book.decided(packet) and not _net.allow_new_payment(visit):
			return
		var decision := _book.receive(packet, peer.name)
		if decision != "":
			_net.send_gift(visit, Proof.payment(_key, decision, packet.tx, peer.id, _account, packet.amount))
	elif Proof.verified(packet, peer.key, _account, peer.id):
		_book.settle(packet)


## Only one confirmation can be live. The UI never supplies a destination
## or amount at confirmation time, and even a failed attempt consumes it.
func review(visit: String, amount: Variant) -> Dictionary:
	_draft.clear()
	_refresh_members()
	if not Proof.valid_amount(amount) or not _peers.has(visit) or not _load_key() or amount > balance():
		return {}
	var peer: Dictionary = _peers[visit]
	if not _unique(peer.id) or _book.pending().has(peer.id):
		return {}
	_draft = {"token": Proof.nonce(), "visit": visit, "peer": peer.id, "name": peer.name,
		"amount": amount, "balance": balance(), "sender": _account}
	return _draft.duplicate()


func cancel() -> void:
	_draft.clear()


func confirm(token: String) -> String:
	_refresh_members()
	if _draft.is_empty() or token != _draft.token or not _peers.has(_draft.visit):
		return "stale"
	var quote := _draft
	_draft = {}
	var peer: Dictionary = _peers[quote.visit]
	if not _load_key() or quote.sender != _account or quote.balance != balance() or quote.name != peer.name \
			or quote.peer != peer.id or not _unique(peer.id) or _book.pending().has(peer.id):
		return "stale"
	var packet := Proof.payment(_key, "give", Proof.nonce(), _account, peer.id, quote.amount)
	if not Proof.verified(packet, _key, _account, peer.id) or not _book.reserve(packet, peer.name):
		return "save"
	_dispatch(quote.visit, peer)
	return "pending"
