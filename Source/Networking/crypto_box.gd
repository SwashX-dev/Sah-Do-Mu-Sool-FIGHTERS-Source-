extends RefCounted
## Key derivation and authenticated encryption for signaling messages.
##
## The room code is the only secret both players share, so it is stretched with PBKDF2-HMAC-SHA256
## and split into a broker topic and two keys. Messages are AES-256-CBC, then HMAC-SHA256 over
## version | iv | ciphertext | context. The context string binds a message to its direction, so a
## message to the host cannot be reflected to a guest.
##
## A six character code has about 30 bits, which a determined eavesdropper could search offline.
## Network addresses are therefore never protected by the room keys alone: the guest sends a one-time
## RSA key and everything address-like travels under a random session secret wrapped to that key.

const VERSION := 1
const PBKDF2_ITERATIONS := 200000
const SALT := "sah-do-mu-sool-fighters/signaling/v1"
const IV_SIZE := 16
const MAC_SIZE := 32
const RSA_BITS := 2048
## version + iv + one block + mac
const MIN_SEALED := 1 + IV_SIZE + 16 + MAC_SIZE

var enc_key := PackedByteArray()
var mac_key := PackedByteArray()
var _crypto := Crypto.new()


static func from_secret(secret: PackedByteArray, label: String) -> RefCounted:
	var box: RefCounted = (load("res://Networking/crypto_box.gd") as GDScript).new()
	var c := Crypto.new()
	box.enc_key = c.hmac_digest(HashingContext.HASH_SHA256, secret, (label + "/enc").to_utf8_buffer())
	box.mac_key = c.hmac_digest(HashingContext.HASH_SHA256, secret, (label + "/mac").to_utf8_buffer())
	return box


## Slow on purpose. Use key_work.gd, which keeps the game running meanwhile.
static func pbkdf2(password: PackedByteArray, salt: PackedByteArray, iterations: int) -> PackedByteArray:
	var state := pbkdf2_start(password, salt)
	pbkdf2_step(password, state, iterations - 1)
	return pbkdf2_result(state)


## The same in parts: start, any number of steps that add up to iterations - 1, result.
static func pbkdf2_start(password: PackedByteArray, salt: PackedByteArray) -> Array:
	var first := salt.duplicate()
	first.append_array(PackedByteArray([0, 0, 0, 1]))
	var u := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, password, first)
	return [u, u.decode_s64(0), u.decode_s64(8), u.decode_s64(16), u.decode_s64(24)]


static func pbkdf2_step(password: PackedByteArray, state: Array, rounds: int) -> void:
	var c := Crypto.new()
	var u: PackedByteArray = state[0]
	var a: int = state[1]
	var b: int = state[2]
	var d: int = state[3]
	var e: int = state[4]
	for _i in rounds:
		u = c.hmac_digest(HashingContext.HASH_SHA256, password, u)
		a ^= u.decode_s64(0)
		b ^= u.decode_s64(8)
		d ^= u.decode_s64(16)
		e ^= u.decode_s64(24)
	state.assign([u, a, b, d, e])


static func pbkdf2_result(state: Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(32)
	for i in 4:
		out.encode_s64(i * 8, state[i + 1])
	return out


## {"master", "topic"} for a room code.
static func derive_room(code: String) -> Dictionary:
	return room_keys(pbkdf2(code.to_utf8_buffer(), SALT.to_utf8_buffer(), PBKDF2_ITERATIONS))


static func room_keys(master: PackedByteArray) -> Dictionary:
	var topic := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, master, "topic".to_utf8_buffer())
	return {"master": master, "topic": topic.slice(0, 16).hex_encode()}


func seal(plain: PackedByteArray, context: String) -> PackedByteArray:
	var pad := 16 - (plain.size() % 16)
	var padded := plain.duplicate()
	for _i in pad:
		padded.append(pad)
	var iv := _crypto.generate_random_bytes(IV_SIZE)
	var aes := AESContext.new()
	if aes.start(AESContext.MODE_CBC_ENCRYPT, enc_key, iv) != OK:
		return PackedByteArray()
	var out := PackedByteArray([VERSION])
	out.append_array(iv)
	out.append_array(aes.update(padded))
	aes.finish()
	out.append_array(_mac(out, context))
	return out


## Empty result = not ours, tampered with, or for another direction.
func open(sealed: PackedByteArray, context: String) -> PackedByteArray:
	var n := sealed.size()
	if n < MIN_SEALED or sealed[0] != VERSION or (n - 1 - IV_SIZE - MAC_SIZE) % 16 != 0:
		return PackedByteArray()
	var body := sealed.slice(0, n - MAC_SIZE)
	if not _crypto.constant_time_compare(_mac(body, context), sealed.slice(n - MAC_SIZE)):
		return PackedByteArray()
	var aes := AESContext.new()
	if aes.start(AESContext.MODE_CBC_DECRYPT, enc_key, body.slice(1, 1 + IV_SIZE)) != OK:
		return PackedByteArray()
	var plain := aes.update(body.slice(1 + IV_SIZE))
	aes.finish()
	if plain.is_empty():
		return PackedByteArray()
	var pad := plain[plain.size() - 1]
	if pad < 1 or pad > 16:
		return PackedByteArray()
	return plain.slice(0, plain.size() - pad)


func seal_json(d: Dictionary, context: String) -> PackedByteArray:
	return seal(JSON.stringify(d).to_utf8_buffer(), context)


func open_json(sealed: PackedByteArray, context: String) -> Dictionary:
	var plain := open(sealed, context)
	if plain.is_empty():
		return {}
	var j := JSON.new()
	if j.parse(plain.get_string_from_utf8()) != OK or not (j.data is Dictionary):
		return {}
	return j.data


func _mac(body: PackedByteArray, context: String) -> PackedByteArray:
	var msg := body.duplicate()
	msg.append_array(context.to_utf8_buffer())
	return _crypto.hmac_digest(HashingContext.HASH_SHA256, mac_key, msg)


static func random_hex(bytes: int) -> String:
	return Crypto.new().generate_random_bytes(bytes).hex_encode()


## Uniform pick from the alphabet: bytes past the last full multiple are thrown away.
static func random_code(alphabet: String, length: int) -> String:
	var c := Crypto.new()
	var n := alphabet.length()
	var limit := 256 - (256 % n)
	var out := ""
	while out.length() < length:
		for v in c.generate_random_bytes(16):
			if v < limit and out.length() < length:
				out += alphabet[v % n]
	return out
