extends RefCounted
## The room establishes visits, not accounts. Prove possession of a persistent
## profile key for this pair of visits. Signed payments survive a room change.
## This authenticates intent only. Clients still control their saves and keys.

const Proto := preload("res://Networking/protocol.gd")
const SaveScript := preload("res://Scripts/meta/save.gd")
const HASH := HashingContext.HASH_SHA256
const DOMAIN := "sdms/gold/v1"


static func nonce() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func _sign(key: CryptoKey, fields: Array) -> String:
	var digest := JSON.stringify(fields).sha256_buffer()
	return Marshalls.raw_to_base64(Crypto.new().sign(HASH, digest, key))


static func _verify(key: CryptoKey, fields: Array, signature: Variant) -> bool:
	if key == null or not signature is String or signature.length() != 344 or not signature.ends_with("=="):
		return false
	var raw := Marshalls.base64_to_raw(signature)
	return raw.size() == 256 and Marshalls.raw_to_base64(raw) == signature \
		and Crypto.new().verify(HASH, JSON.stringify(fields).sha256_buffer(), raw, key)


static func identity(key: CryptoKey, challenge: String, own: String, other: String, display_name: String) -> Dictionary:
	var pub := key.save_to_string(true)
	var fields := [DOMAIN, "identity", challenge, own, other, display_name, pub]
	return {"kind": "identity", "nonce": challenge, "pub": pub, "sig": _sign(key, fields)}


static func check_identity(packet: Dictionary, challenge: String, sender: String, own: String,
		display_name: String) -> CryptoKey:
	if packet.size() != 4 or packet.get("kind") != "identity" or packet.get("nonce") != challenge \
			or not Proto.is_hex(challenge, 32) or not packet.get("pub") is String:
		return null
	var pub: String = packet.pub
	if pub.length() > 512 or not pub.begins_with("-----BEGIN PUBLIC KEY-----\n") \
			or not pub.ends_with("-----END PUBLIC KEY-----\n"):
		return null
	var key := CryptoKey.new()
	if key.load_from_string(pub, true) != OK or key.save_to_string(true) != pub:
		return null
	var fields := [DOMAIN, "identity", challenge, sender, own, display_name, pub]
	return key if _verify(key, fields, packet.get("sig")) else null


static func payment(key: CryptoKey, kind: String, tx: String, sender: String, target: String, amount: int) -> Dictionary:
	var fields := [DOMAIN, kind, tx, sender, target, amount]
	return {"kind": kind, "tx": tx, "from": sender, "to": target, "amount": amount, "sig": _sign(key, fields)}


static func valid_amount(value: Variant) -> bool:
	return value is int and value > 0 and value <= SaveScript.COIN_LIMIT


static func verified(packet: Dictionary, key: CryptoKey, sender: String, target: String) -> bool:
	if packet.size() != 6 or packet.get("kind") not in ["give", "receipt", "decline"] \
			or not Proto.is_hex(packet.get("tx"), 32) or not valid_amount(packet.get("amount")) \
			or sender == target or packet.get("from") != sender or packet.get("to") != target:
		return false
	var fields := [DOMAIN, packet.kind, packet.tx, sender, target, packet.amount]
	return _verify(key, fields, packet.get("sig"))
