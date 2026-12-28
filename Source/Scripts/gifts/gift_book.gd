extends RefCounted
## Each local change to gold and its evidence is one Save transaction.
## Only the presentation log rotates. Losing a reply or filling the visible
## history must never cause an old payment to be credited again.

const Proof := preload("res://Scripts/gifts/gift_proof.gd")
const SaveScript := preload("res://Scripts/meta/save.gd")
const HISTORY_LIMIT := 100
const LIMIT := SaveScript.COIN_LIMIT

var _save: SaveScript
var _economy: Node
var _busy := false


func _init(store: SaveScript, economy: Node = null) -> void:
	_save = store
	_economy = economy


func ledger() -> Dictionary:
	var section: Variant = _save.profile.get("gifts", {})
	return section if section is Dictionary else {"invalid": true}


func balance() -> int:
	var coins: Variant = _save.profile.get("coins")
	return coins if coins is int and coins >= 0 and coins <= LIMIT else -1


func usable() -> bool:
	var data := ledger()
	return not _busy and balance() >= 0 and data.get("private") is String \
		and data.get("outbox") is Dictionary and data.get("decisions") is Dictionary and data.get("history") is Array


func initialize(key: CryptoKey) -> bool:
	if _busy or balance() < 0 or not ledger().is_empty() or key == null:
		return false
	return _commit({"private": key.save_to_string(), "id": key.save_to_string(true).sha256_text(),
		"outbox": {}, "decisions": {}, "history": []}, 0)


func _commit(data: Dictionary, delta: int) -> bool:
	var coins := balance()
	if _busy or coins < 0 or coins + delta < 0 or coins + delta > LIMIT:
		return false
	_busy = true
	var before := _save.profile.duplicate(true)
	_save.profile.gifts = data
	_save.profile.coins = coins + delta
	var ok := _save.commit()
	if not ok:
		_save.profile = before
	elif delta != 0 and _economy != null:
		_economy.emit_signal(&"coins_changed", coins + delta, delta)
	_busy = false
	return ok


func pending() -> Dictionary:
	var box: Variant = ledger().get("outbox")
	return box if box is Dictionary else {}


func history() -> Array:
	var rows := []
	for entry: Variant in pending().values():
		if entry is Dictionary and _valid_row(entry.get("row")):
			rows.append(entry.row.duplicate())
	var log_rows: Variant = ledger().get("history")
	if log_rows is Array:
		for row: Variant in log_rows:
			if _valid_row(row):
				rows.append(row.duplicate())
	return rows


static func _valid_row(row: Variant) -> bool:
	return row is Dictionary and row.get("peer") is String and row.get("name") is String \
		and row.get("time") is int and row.get("status") is String and row.get("tx") is String \
		and Proof.valid_amount(row.get("amount"))


static func _row(packet: Dictionary, peer: String, display_name: String, status: String) -> Dictionary:
	return {"tx": packet.tx, "peer": peer, "name": display_name, "amount": packet.amount,
		"time": int(Time.get_unix_time_from_system()), "status": status}


static func _record(data: Dictionary, row: Dictionary) -> void:
	data.history.push_front(row)
	if data.history.size() > HISTORY_LIMIT:
		data.history.pop_back()


## One unresolved gift per destination. The signed packet can be replayed
## unchanged after a restart, even if the recipient has a new visit ID.
func reserve(packet: Dictionary, display_name: String) -> bool:
	if not usable() or pending().has(packet.to) or not Proof.valid_amount(packet.amount):
		return false
	var data := ledger().duplicate(true)
	data.outbox[packet.to] = {"packet": packet.duplicate(), "row": _row(packet, packet.to, display_name, "pending")}
	return _commit(data, -packet.amount)


func decided(packet: Dictionary) -> bool:
	var decisions: Variant = ledger().get("decisions")
	return decisions is Dictionary and decisions.has((packet.from + packet.tx).sha256_text())


## Only called after verification. A negative decision is durable too, so
## a declined payment cannot become spendable after a refund.
func receive(packet: Dictionary, display_name: String) -> String:
	if not usable() or not Proof.valid_amount(packet.get("amount")):
		return ""
	var id: String = (packet.from + packet.tx).sha256_text()
	var decisions: Dictionary = ledger().decisions
	if decisions.has(id):
		var saved: Variant = decisions[id]
		if saved is int and saved == packet.amount:
			return "receipt"
		if saved is int and saved == -packet.amount:
			return "decline"
		return ""
	var data := ledger().duplicate(true)
	var fits: bool = balance() + packet.amount <= LIMIT
	data.decisions[id] = packet.amount if fits else -packet.amount
	_record(data, _row(packet, packet.from, display_name, "received" if fits else "declined"))
	if not _commit(data, packet.amount if fits else 0):
		return ""
	return "receipt" if fits else "decline"


## A disconnect is never evidence for a refund. Only a verified decline
## for the exact queued payment can put these coins back in the wallet.
func settle(reply: Dictionary) -> bool:
	if not usable() or not Proof.valid_amount(reply.get("amount")) or not pending().get(reply.to) is Dictionary:
		return false
	var data := ledger().duplicate(true)
	var entry: Dictionary = data.outbox[reply.to]
	if not entry.get("row") is Dictionary or not entry.get("packet") is Dictionary:
		return false
	for field: String in ["from", "to", "tx", "amount"]:
		if entry.packet.get(field) != reply[field]:
			return false
	var refund: bool = reply.kind == "decline"
	if entry.row.get("status") != "pending" or (not refund and reply.kind != "receipt"):
		return false
	if refund and balance() + reply.amount > LIMIT:
		entry.row.status = "returning"
		entry.decline = reply.duplicate()
		return _commit(data, 0)
	entry.row.status = "returned" if refund else "delivered"
	_record(data, entry.row)
	data.outbox.erase(reply.to)
	return _commit(data, reply.amount if refund else 0)


func collect_return(peer: String) -> bool:
	if not usable() or not pending().get(peer) is Dictionary:
		return false
	var data := ledger().duplicate(true)
	var entry: Dictionary = data.outbox[peer]
	if not _valid_row(entry.get("row")) or entry.row.status != "returning" \
			or not entry.get("decline") is Dictionary or entry.decline.get("kind") != "decline" \
			or entry.decline.get("tx") != entry.row.tx or entry.decline.get("amount") != entry.row.amount \
			or entry.decline.get("from") != data.id or entry.decline.get("to") != peer:
		return false
	entry.row.status = "returned"
	_record(data, entry.row)
	data.outbox.erase(peer)
	return _commit(data, entry.decline.amount)
