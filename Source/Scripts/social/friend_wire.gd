extends RefCounted
## A friend code is an 80-bit public key fingerprint, never a secret. A knock
## contains only a public key and a challenge. All player and room information
## is signed and sealed to the intended recipient, including on public brokers.
const Proto := preload("res://Networking/protocol.gd")
const Box := preload("res://Networking/crypto_box.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const DOMAIN := "sdmsf/friends/1/"
const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
const MAX_AGE := 60
const SCHEMA := {
	"knock": {"token":["h",32]},
	"key": {"token":["h",32]},
	"ask": {"token":["h",32], "name":["s",16], "char":["id",32], "title":["s",48]},
	"accept": {"token":["h",32], "name":["s",16], "char":["id",32], "title":["s",48]},
	"end": {"token":["h",32]},
	"presence": {"token":["h",32], "name":["s",16], "char":["id",32], "title":["s",48],
		"state":["id",16], "session":["h",32], "echo":["h",32], "seq":["i",1,2147483647],
		"room":["s",32], "mode":["id",16], "slots":["i",0,5], "version":["s",32]},
	"offline": {"token":["h",32], "session":["h",32], "seq":["i",1,2147483647]},
	"invite": {"token":["h",32], "nonce":["h",32], "room":["h",32], "mode":["id",16],
		"slots":["i",1,5], "until":["i",1,1 << 40], "version":["s",32]},
	"decline": {"token":["h",32], "nonce":["h",32]},
	"delivered": {"token":["h",32], "nonce":["h",32]},
	"withdraw": {"token":["h",32], "nonce":["h",32]},
	"check": {"token":["h",32], "room":["h",32], "nonce":["h",32], "challenge":["h",32], "version":["s",32]},
	"answer": {"token":["h",32], "challenge":["h",32], "room":["h",32], "code":["s",6],
		"reason":["id",16], "version":["s",32]},
}


static func display(id: String) -> String:
	if not Proto.is_hex(id, 20):
		return ""
	var out := "FIGHTER"
	for i in 4:
		var value := id.substr(i * 5, 5).hex_to_int()
		out += "-"
		for bit in [15, 10, 5, 0]:
			out += ALPHABET[(value >> bit) & 31]
	return out


static func parse(code: String) -> String:
	var s := code.strip_edges().to_upper().trim_prefix("FIGHTER-").replace("-", "").replace(" ", "")
	if s.length() != 16:
		return ""
	var out := ""
	for i in 4:
		var value := 0
		for ch in s.substr(i * 4, 4):
			var n := ALPHABET.find(ch)
			if n < 0:
				return ""
			value = value * 32 + n
		out += "%05x" % value
	return out


static func fingerprint(pub: String) -> String:
	return pub.sha256_text().left(20)


static func public_key(pub: String) -> CryptoKey:
	var key := CryptoKey.new()
	if pub.length() > 512 or not pub.begins_with("-----BEGIN PUBLIC KEY-----\n") or not pub.ends_with("-----END PUBLIC KEY-----\n"):
		return null
	if key.load_from_string(pub, true) != OK or key.save_to_string(true) != pub:
		return null
	return key


static func sign_card(key: CryptoKey, context: String) -> Dictionary:
	return {"pub": key.save_to_string(true), "signature": Marshalls.raw_to_base64(
		Crypto.new().sign(HashingContext.HASH_SHA256, (DOMAIN + "card/" + context).sha256_buffer(), key))}


static func verify_card(raw: Dictionary, context: String) -> String:
	if not raw.get("pub") is String or not raw.get("signature") is String or raw.signature.length() != 344 or not Proto._base64_ok(raw.signature):
		return ""
	var key := public_key(raw.pub)
	if key == null or not Crypto.new().verify(HashingContext.HASH_SHA256, (DOMAIN + "card/" + context).sha256_buffer(),
			Marshalls.base64_to_raw(raw.signature), key):
		return ""
	return fingerprint(raw.pub)


static func _mailbox(id: String) -> RefCounted:
	return Box.from_secret((DOMAIN + id).sha256_buffer(), "inbox")


static func pack(key: CryptoKey, id: String, pub: String, message: Dictionary) -> PackedByteArray:
	var crypto := Crypto.new()
	var my_pub := key.save_to_string(true)
	var context := DOMAIN + fingerprint(my_pub) + "/" + id
	var wrapping := ""
	var payload := ""
	if message.t == "knock":
		payload = message.token
	else:
		if fingerprint(pub) != id:
			return PackedByteArray()
		var target := public_key(pub)
		if target == null:
			return PackedByteArray()
		var secret := crypto.generate_random_bytes(32)
		wrapping = Marshalls.raw_to_base64(crypto.encrypt(target, secret))
		payload = Marshalls.raw_to_base64(Box.from_secret(secret, DOMAIN).seal_json(message, context))
	var packet := JSON.stringify([context, Box.random_hex(16), int(Time.get_unix_time_from_system()), wrapping, payload])
	var signature := crypto.sign(HashingContext.HASH_SHA256, packet.sha256_buffer(), key)
	return _mailbox(id).seal_json({"pub":my_pub, "packet":packet, "sig":Marshalls.raw_to_base64(signature)}, DOMAIN)


static func unpack(key: CryptoKey, id: String, bytes: PackedByteArray) -> Dictionary:
	var envelope: Dictionary = _mailbox(id).open_json(bytes, DOMAIN)
	if not envelope.get("packet") is String or not envelope.get("pub") is String or not envelope.get("sig") is String:
		return {}
	var src := fingerprint(envelope.pub)
	var context := DOMAIN + src + "/" + id
	var parts: Variant = Files.parse(envelope.packet)
	if src == id or not parts is Array or parts.size() != 5 or parts[0] != context or not Proto.is_hex(parts[1], 32) \
			or not Proto.is_int(parts[2], 0, 1 << 40) or absi(int(parts[2]) - int(Time.get_unix_time_from_system())) > MAX_AGE \
			or not parts[3] is String or not parts[4] is String or envelope.sig.length() != 344 or not Proto._base64_ok(envelope.sig):
		return {}
	var from := public_key(envelope.pub)
	var crypto := Crypto.new()
	if from == null or not crypto.verify(HashingContext.HASH_SHA256, envelope.packet.sha256_buffer(), Marshalls.base64_to_raw(envelope.sig), from):
		return {}
	var body := {}
	if parts[3] == "":
		body = {"t":"knock", "token":parts[4]}
	elif parts[3].length() == 344 and Proto._base64_ok(parts[3]) and Proto._base64_ok(parts[4]):
		var secret := crypto.decrypt(key, Marshalls.base64_to_raw(parts[3]))
		if secret.size() != 32:
			return {}
		body = Box.from_secret(secret, DOMAIN).open_json(Marshalls.base64_to_raw(parts[4]), context)
		if body.get("t") == "knock":
			return {}
	var msg := Proto.validate(body, SCHEMA)
	if msg.is_empty():
		return {}
	return {"src":src, "pub":envelope.pub, "msg":msg, "mid":parts[1]}
