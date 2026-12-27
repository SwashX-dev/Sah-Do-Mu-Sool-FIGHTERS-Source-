extends SceneTree
## Crypto round trip, tamper rejection, key separation and derivation speed.
const Box := preload("res://Networking/crypto_box.gd")
var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	# RFC 7914 section 11 test vector for PBKDF2-HMAC-SHA256.
	var v := Box.pbkdf2("passwd".to_utf8_buffer(), "salt".to_utf8_buffer(), 1).hex_encode()
	check(v == "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc", "pbkdf2 matches the RFC 7914 vector")
	var t0 := Time.get_ticks_usec()
	var a := Box.derive_room("K7MX42")
	print("INFO derive_room %.0f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	check(a == Box.derive_room("K7MX42"), "derivation is repeatable")
	var b := Box.derive_room("K7MX43")
	check(a.topic != b.topic and a.master != b.master and str(a.topic).length() == 32, "neighbouring codes give unrelated topics")
	var ba := Box.from_secret(a.master, "room")
	var bb := Box.from_secret(b.master, "room")
	var ok := true
	for n in [0, 1, 15, 16, 17, 31, 32, 500, 4096]:
		var plain := Crypto.new().generate_random_bytes(n) if n > 0 else PackedByteArray()
		var sealed: PackedByteArray = ba.seal(plain, "h")
		ok = ok and ba.open(sealed, "h") == plain and sealed.size() >= Box.MIN_SEALED
	check(ok, "round trip at block boundaries")
	var msg := {"t": "find", "n": 3, "sdp": "v=0 candidate 192.0.2.10"}
	var s: PackedByteArray = ba.seal_json(msg, "h")
	check(ba.open_json(s, "h").get("sdp") == msg.sdp, "json round trip")
	check(ba.open_json(s, "j").is_empty(), "wrong direction rejected")
	check(bb.open_json(s, "h").is_empty(), "wrong room rejected")
	check(s.get_string_from_ascii().find("192.0.2.10") < 0, "address not visible")
	check(ba.seal_json(msg, "h") != ba.seal_json(msg, "h"), "fresh iv every time")
	var bad := 0
	for i in s.size():
		var t := s.duplicate()
		t[i] ^= 1 << (i % 8)
		if not ba.open(t, "h").is_empty():
			bad += 1
	check(bad == 0, "a flipped bit in any of %d bytes is rejected" % s.size())
	bad = 0
	for i in s.size():
		if not ba.open(s.slice(0, i), "h").is_empty():
			bad += 1
	check(bad == 0, "every truncation rejected")
	t0 = Time.get_ticks_usec()
	var c := Crypto.new()
	var key := c.generate_rsa(Box.RSA_BITS)
	print("INFO rsa keygen %.0f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	var pub := CryptoKey.new()
	check(pub.load_from_string(key.save_to_string(true), true) == OK, "public key survives a round trip as text")
	var secret := c.generate_random_bytes(32)
	check(c.decrypt(key, c.encrypt(pub, secret)) == secret, "session secret wrap and unwrap")
	var counts := {}
	const AB := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
	for _i in 2000:
		for ch in Box.random_code(AB, 6):
			counts[ch] = int(counts.get(ch, 0)) + 1
	var lo := 1 << 30
	var hi := 0
	for k: String in counts:
		lo = mini(lo, counts[k])
		hi = maxi(hi, counts[k])
	check(counts.size() == AB.length() and lo > 250 and hi < 540, "room codes cover the alphabet evenly (%d..%d around 387)" % [lo, hi])
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)
