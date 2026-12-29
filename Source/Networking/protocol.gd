extends RefCounted
## Wire format and validation. Everything that arrives from a peer passes through here first.
## A message either comes out complete, typed and inside its bounds, or it does not come out at all.

const C := preload("res://Scripts/sim/sim_const.gd")
const Arrows := preload("res://Scripts/sim/arrows.gd")
const RunMods := preload("res://Scripts/sim/run_mods.gd")

## Raise when any message, packet or signaling format changes.
## 3: six seats, host relay, teams, gear, lounge and expanded snapshots. 4: the welcome names the running match.
## 5: George and custom fighter rules, custom fighters in seats, room text and voice.
## 6: targeted gifts, minigame rooms, badges, nameplates and expanded combat snapshots.
## 7: arena voting and pools, cooperative rooms, friend codes, compact custom fighters and endless snapshots.
const PROTOCOL := 7
const DEFAULT_SETTINGS := {"stocks": 3, "time": 420, "arena": "dojo", "balanced": false, "weapons": true, "weapon_interval": 20,
	"ultimates": true, "bonuses": true, "friendly_fire": false, "difficulty": "normal",
	"no_george": 1, "custom_fighters": false,
	"arena_mode": "host", "arena_pool": "all", "arena_list": [], "arena_fresh": false, "arena_count": 0, "vote_time": 15}
## host: `arena` as chosen. vote: everybody picks from the pool. random: drawn from the pool.
const ARENA_MODES := ["host", "vote", "random"]
## arena_list holds the ids for favorites (the host's own) and custom.
const ARENA_POOLS := ["all", "favorites", "custom", "competitive"]
const ARENA_COUNTS := [0, 3] ## 0 = the whole pool
const VOTE_TIMES := [10, 15, 20, 30]
## Settings that say how a room finds its arena. Offline matches do not use them.
const ARENA_KEYS := ["arena_mode", "arena_pool", "arena_list", "arena_fresh", "arena_count", "vote_time"]
const MAX_ARENAS := 64
const RECENT_MAX := 8
const COOP_SEATS := 2
const FRIEND_CODE := 20 ## hex digits, see Friends
## no_george: 0 allows everybody, 1 excludes the first of these, 2 excludes both.
const GEORGES := ["mastergeorge", "younggeorge"]
const GRANDMASTER := "grandmaster"
const WEAPON_INTERVALS := [10, 20, 30]
const MAX_POSITION := 1 << 24
const ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 6
const NAME_MAX := 16
const MAX_PLAYERS := 6
const DIFFICULTIES := ["easy", "normal", "hard", "expert", "nightmare"]
const GEAR_KEYS := ["outfit", "weapon", "skin", "animation", "style", "attribute", "effect", "victory", "banner",
	"intro", "defeat", "trail", "knockout", "frame", "title", "hair", "accessory", "icon", "badge", "nameplate"]

const CTL_MAX := 32768
## Limits by message type. A lobby can hold six custom fighters with a full set of gear.
const CTL_LIMITS := {"lounge": CTL_MAX, "lobby": 24576, "start": 24576, "welcome": 24576, "coop": 8704}
const CTL_MESSAGE_MAX := 8192 ## all other types
const CUSTOM_MAX := 2048 ## one custom fighter as JSON
const LOOK_MAX := 128 ## its appearance, packed into one string
const COOP_MAX := 8192 ## one cooperative message
const COOP_OPTIONS_MAX := 4096
const TEXT_MAX := 240
const VOICE_MAX := 960 ## one datagram on any usual route, envelope included
const LOUNGE_MAX := 24576
const RELAY_INPUT_MAX := 4096
const PK_RELAY := 5
const STATE_MAX := 65536
const INPUT_MAX := 256
const SDP_MAX := 6000
const CANDIDATE_MAX := 300

## Unreliable channel packet types.
const PK_INPUT := 1
const PK_PING := 2
const PK_PONG := 3
## Voice channel: what a guest sends, and what the host hands on with the speaker's id.
const PK_VOICE := 6
const PK_VOICE_FROM := 7
const AUDIENCE_BYTES := 8
const VOICE_HEADER := 4 + AUDIENCE_BYTES
const VOICE_FROM_HEADER := VOICE_HEADER + 8
## First byte on the reliable channel. JSON messages start with "{".
const PK_STATE := 4
const INPUT_HEADER := 30
const STATE_HEADER := 15
const MAX_INPUTS_PER_PACKET := 64

## Reliable messages. ["s", max length], ["i", min, max], ["b"], ["h", hex length], ["id", max length],
## ["ia", count max, min, max], ["ids", count max, may be empty], ["ba", count max], ["d"] (checked by its own function).
const SCHEMA := {
	"hello": {"name": ["s", 64], "char": ["id", 32], "rarity": ["id", 24], "ver": ["s", 24], "proto": ["i", 0, 99999], "hash": ["s", 128]},
	"welcome": {"slot": ["i", 1, 5], "token": ["h", 32], "lobby": ["d"]},
	"deny": {"why": ["id", 16], "info": ["s", 64]},
	"lobby": {"lobby": ["d"]},
	"loadout": {"char": ["id", 32], "rarity": ["id", 24], "name": ["s", 64]},
	"ready": {"on": ["b"]},
	"start": {"mid": ["i", 1, 65535], "commit": ["h", 64], "lobby": ["d"]},
	"start_ack": {"mid": ["i", 1, 65535], "n": ["h", 32]},
	"start_go": {"mid": ["i", 1, 65535], "n": ["h", 32], "check": ["h", 64]},
	"start_fail": {"mid": ["i", 0, 65535], "why": ["id", 16]},
	"resync": {"mid": ["i", 1, 65535], "req": ["i", 1, 65535]},
	"result": {"mid": ["i", 1, 65535], "winner": ["i", -1, 5], "stocks": ["ia", 6, 0, 99], "kos": ["ia", 6, 0, 999], "ticks": ["i", 0, 10000000]},
	"rematch": {"mid": ["i", 1, 65535], "yes": ["b"]},
	"to_lobby": {"mid": ["i", 0, 65535], "forfeit": ["b"]},
	"bye": {"why": ["id", 16]},
	"match_abort": {"mid": ["i", 1, 65535], "why": ["id", 16]},
	"peer_state": {"slot": ["i", 1, 5], "state": ["i", 0, 5]},
	"votes": {"mid": ["i", 1, 65535]},
	"lounge": {"message": ["j"]},
	"gift": {"target": ["h", 16], "message": ["gift"]}, # guest to host
	"gift_from": {"target": ["h", 16], "id": ["h", 16], "message": ["gift"]}, # host to recipient
	"minigame": {"message": ["minigame"]},
	# aud: audience() the line was written for, empty when it is for the whole room.
	"say": {"text": ["s", TEXT_MAX], "team": ["b"], "aud": ["s", 16]}, # to the host
	"said": {"id": ["h", 16], "text": ["s", TEXT_MAX], "team": ["b"], "aud": ["s", 16]}, # from the host, id = who wrote it
	"unsaid": {"why": ["id", 16]}, # from the host: the last team line reached nobody
	"voice": {"on": ["b"]},
	# Arena vote. Only the guest sends vote_cast, everything else comes from the host. "" is no pick.
	"vote_open": {"vid": ["i", 1, 65535], "commit": ["h", 64], "ms": ["i", 0, 60000], "options": ["ids", MAX_ARENAS, false]},
	"vote_cast": {"vid": ["i", 1, 65535], "arena": ["s", 32], "done": ["b"]},
	"vote_state": {"vid": ["i", 1, 65535], "ms": ["i", 0, 60000], "picks": ["ids", MAX_PLAYERS, true], "done": ["ba", MAX_PLAYERS]},
	"vote_end": {"vid": ["i", 1, 65535], "n": ["h", 32], "arena": ["id", 32], "picks": ["ids", MAX_PLAYERS, true]},
	"vote_stop": {"vid": ["i", 1, 65535], "why": ["id", 16]},
	"coop": {"message": ["c"]},
}

const TRANSFER := {"tx": ["h", 32], "from": ["h", 64], "to": ["h", 64], "amount": ["i", 1, 999999999], "sig": ["s", 344]}
const GIFT_SCHEMA := {
	"challenge": {"nonce": ["h", 32]},
	"identity": {"nonce": ["h", 32], "pub": ["s", 512], "sig": ["s", 344]},
	"give": TRANSFER, "receipt": TRANSFER, "decline": TRANSFER,
}
const ROUND_ID := ["i", 1, 2147483647]
const HOST_OPS := ["setup", "start", "frame"]
const MINIGAME_SCHEMA := {
	"setup": {"id": ROUND_ID, "mode": ["id", 5], "teams": ["b"], "ready": ["i", 0, 63]},
	"start": {"id": ROUND_ID, "seed": ROUND_ID},
	"frame": {"id": ROUND_ID, "data": ["ia", 210, -2147483648, 2147483647]},
	"input": {"id": ROUND_ID, "bits": ["i", 0, 32767]},
	"ready": {"id": ROUND_ID, "yes": ["b"]},
	"hello": {},
}

const SIGNAL_SCHEMA := {
	"probe": {"np": ["h", 16]},
	"taken": {"np": ["h", 16]},
	"find": {"nj": ["h", 32], "cid": ["h", 32], "pub": ["s", 1000], "proto": ["i", 0, 99999], "ver": ["s", 24], "hash": ["s", 128], "token": ["s", 32]},
	"no": {"nj": ["h", 32], "why": ["id", 16], "info": ["s", 64]},
	"offer": {"nj": ["h", 32], "key": ["s", 600], "box": ["s", 9000]},
	"answer": {"nj": ["h", 32], "box": ["s", 9000]},
	"cand": {"nj": ["h", 32], "box": ["s", 9000]},
}


static func normalise_code(raw: String) -> String:
	var out := ""
	for ch in raw.to_upper():
		if ch in ALPHABET:
			out += ch
		elif not (ch in " -_\t"):
			return ""
	return out if out.length() == CODE_LENGTH else ""


## Printable, trimmed, no control, bidirectional or zero-width characters.
static func clean_name(raw: Variant) -> String:
	if not (raw is String):
		return "Player"
	var out := ""
	var space := false
	for ch in (raw as String).left(64):
		var u := ch.unicode_at(0)
		if u == 0x20 or u == 0x09 or u == 0xA0:
			space = not out.is_empty()
			continue
		if u < 0x20 or (u >= 0x7F and u < 0xA0) or u == 0xAD or (u >= 0x300 and u <= 0x36F) or u == 0x61C or u == 0x180E \
				or (u >= 0x2000 and u <= 0x20FF) or (u >= 0xD800 and u <= 0xF8FF) or (u >= 0xFE00 and u <= 0xFE0F) or u == 0xFEFF or u >= 0xFFF0:
			continue
		if space:
			out += " "
			space = false
		out += ch
		if out.length() >= NAME_MAX:
			break
	out = out.left(NAME_MAX).strip_edges()
	return "Player" if out.is_empty() else out


## One line of chat. Emoji stay, anything that is invisible or changes the direction of other text does not.
static func clean_text(raw: Variant) -> String:
	if not (raw is String):
		return ""
	var out := ""
	var space := false
	for ch in (raw as String).left(TEXT_MAX * 4):
		var u := ch.unicode_at(0)
		if u == 0x20 or (u >= 0x09 and u <= 0x0D) or u == 0xA0 or u == 0x2028 or u == 0x2029 or u == 0x3000:
			space = not out.is_empty()
			continue
		if u < 0x20 or (u >= 0x7F and u < 0xA0) or u == 0xAD or (u >= 0x300 and u <= 0x36F) or u == 0x61C or u == 0x180E \
				or (u >= 0x2000 and u <= 0x200F) or (u >= 0x202A and u <= 0x202E) or (u >= 0x2060 and u <= 0x206F) or (u >= 0x20D0 and u <= 0x20FF) \
				or (u >= 0xD800 and u <= 0xF8FF) or (u >= 0xFE00 and u <= 0xFE0F) or u == 0xFEFF or (u >= 0xFFF0 and u <= 0xFFFF) or u >= 0xE0000:
			continue
		if space:
			out += " "
			space = false
		out += ch
		if out.length() >= TEXT_MAX:
			break
	return out.left(TEXT_MAX).strip_edges()


static func character_allowed(id: String, no_george: int) -> bool:
	return id not in GEORGES.slice(0, clampi(no_george, 0, 2))


static func encode_ctl(msg: Dictionary) -> PackedByteArray:
	return JSON.stringify(_pack_custom(msg)).to_utf8_buffer()


## Custom fighters are expanded inside the game and compact on the wire. The message itself is not changed.
static func _pack_custom(msg: Dictionary) -> Dictionary:
	if msg.get("custom") is Dictionary:
		var out := msg.duplicate()
		out.custom = _custom().to_wire(msg.custom)
		return out
	if not msg.get("lobby") is Dictionary or not msg.lobby.get("players") is Array:
		return msg
	var out := msg.duplicate()
	out.lobby = msg.lobby.duplicate()
	out.lobby.players = msg.lobby.players.map(func(p: Variant) -> Variant:
		return _pack_custom(p) if p is Dictionary else p)
	return out


static func _unpack_custom(raw: Dictionary) -> Dictionary:
	return _custom().from_wire(_whole_numbers(raw))


## Loaded on demand: the catalog behind it is not needed by rooms without custom fighters.
static func _custom() -> GDScript:
	return load("res://Scripts/story/custom_fighter.gd")


static func parse_ctl(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 8 or bytes.size() > CTL_MAX or bytes[0] != 0x7B or not utf8_ok(bytes):
		return {}
	var j := JSON.new()
	if j.parse(bytes.get_string_from_utf8()) != OK:
		return {}
	if bytes.size() > CTL_MESSAGE_MAX and (not (j.data is Dictionary) or bytes.size() > int(CTL_LIMITS.get(j.data.get("t"), CTL_MESSAGE_MAX))):
		return {}
	return validate(j.data, SCHEMA)


## The engine logs an error for every broken sequence, which would let a peer flood the log.
static func utf8_ok(b: PackedByteArray) -> bool:
	var more := 0
	var lo := 0x80
	var hi := 0xBF
	for v in b:
		if more > 0:
			if v < lo or v > hi:
				return false
			more -= 1
			lo = 0x80
			hi = 0xBF
		elif v >= 0x80:
			if v < 0xC2 or v > 0xF4:
				return false # overlong, or past the last code point
			more = 1 if v < 0xE0 else 2 if v < 0xF0 else 3
			lo = 0xA0 if v == 0xE0 else 0x90 if v == 0xF0 else 0x80 # overlong
			hi = 0x9F if v == 0xED else 0x8F if v == 0xF4 else 0xBF # surrogates, past the last code point
		elif v < 0x20:
			return false
	return more == 0


## Returns a new dictionary holding only known fields, or {} when any field is wrong.
static func validate(data: Variant, schema: Dictionary, tag: String = "t") -> Dictionary:
	if not (data is Dictionary):
		return {}
	var t: Variant = (data as Dictionary).get(tag)
	if not (t is String) or not schema.has(t):
		return {}
	var out := {}
	out[tag] = t
	var fields: Dictionary = schema[t]
	for k: String in fields:
		if not (data as Dictionary).has(k):
			return {}
		var v: Variant = data[k]
		var rule: Array = fields[k]
		match rule[0]:
			"s":
				if not (v is String) or (v as String).length() > rule[1]:
					return {}
			"id":
				if not is_id(v, rule[1]):
					return {}
			"h":
				if not is_hex(v, rule[1]):
					return {}
			"b":
				if not (v is bool):
					return {}
			"i":
				if not is_int(v, rule[1], rule[2]):
					return {}
				v = int(v)
			"ia":
				if not (v is Array) or (v as Array).size() > rule[1]:
					return {}
				var ints := []
				for e: Variant in v:
					if not is_int(e, rule[2], rule[3]):
						return {}
					ints.append(int(e))
				v = ints
			"ids":
				if not _ids_ok(v, rule[1], rule[2]):
					return {}
				v = (v as Array).duplicate()
			"ba":
				if not (v is Array) or (v as Array).size() > rule[1] or not (v as Array).all(func(e: Variant) -> bool: return e is bool):
					return {}
				v = (v as Array).duplicate()
			"c":
				if not coop_ok(v):
					return {}
				v = _whole_numbers(v)
			"d":
				v = clean_lobby(v)
				if (v as Dictionary).is_empty():
					return {}
			"j":
				if not lounge_ok(v):
					return {}
				v = _whole_numbers(v)
			"gift", "minigame":
				v = clean_gift(v) if rule[0] == "gift" else clean_minigame(v)
				if (v as Dictionary).is_empty():
					return {}
		out[k] = v
	# Everything below belongs to the room messages. The global chat has types of the same name with other fields.
	if not is_same(schema, SCHEMA):
		return out
	if t in ["say", "said"] and not (is_hex(out.aud, AUDIENCE_BYTES * 2) if out.team else out.aud == ""):
		return {}
	# Optional additions keep legacy callers and local tests valid; present values must be valid.
	if t in ["hello", "loadout"]:
		var gear: Variant = data.get("gear", {})
		if not gear_shape_ok(gear):
			return {}
		out["gear"] = (gear as Dictionary).duplicate()
		if (data as Dictionary).has("custom"):
			if not custom_shape_ok(data.custom):
				return {}
			out["custom"] = _unpack_custom(data.custom)
		if (data as Dictionary).has("friend_code"):
			if not is_hex(data.friend_code, FRIEND_CODE):
				return {}
			out["friend_code"] = data.friend_code
	if t == "start_go":
		var nonces: Variant = data.get("nonces", [])
		if not (nonces is Array) or nonces.size() > MAX_PLAYERS:
			return {}
		for nonce: Variant in nonces:
			if nonce != "" and not is_hex(nonce, 32):
				return {}
		out["nonces"] = nonces.duplicate()
	if t == "welcome":
		if not is_int(data.get("phase", 4), 0, 6):
			return {}
		out["phase"] = int(data.get("phase", 4))
		if not is_int(data.get("mid", 0), 0, 65535):
			return {}
		out["mid"] = int(data.get("mid", 0))
	if t == "votes":
		var votes: Variant = data.get("votes")
		if not (votes is Array) or votes.size() > MAX_PLAYERS:
			return {}
		for vote: Variant in votes:
			if vote != null and not (vote is bool):
				return {}
		out["votes"] = votes.duplicate()
	return out


## Only the gift service verifies signed identities, receipts and the durable transaction ledger.
## Keep its payload exact. Never relay private keys or let extensions change what the parties sign.
static func clean_gift(raw: Variant) -> Dictionary:
	var msg := validate(raw, GIFT_SCHEMA, "kind")
	if msg.is_empty() or msg.size() != raw.size():
		return {}
	if msg.has("sig") and not _base64_ok(msg.sig):
		return {}
	if msg.kind == "identity":
		const BEGIN := "-----BEGIN PUBLIC KEY-----\n"
		const END := "\n-----END PUBLIC KEY-----"
		var pem: String = msg.pub.replace("\r\n", "\n").trim_suffix("\n")
		if not pem.begins_with(BEGIN) or not pem.ends_with(END) or not _base64_ok(pem.trim_prefix(BEGIN).trim_suffix(END).replace("\n", "")):
			return {}
	if msg.has("tx") and msg.from == msg.to:
		return {}
	return msg


static func _base64_ok(value: String) -> bool:
	if value.is_empty() or value.length() % 4 != 0:
		return false
	for ch in value.trim_suffix("=").trim_suffix("="):
		if ch not in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/":
			return false
	return true


## The game additionally checks round IDs and the mode-specific layout of each frame.
static func clean_minigame(raw: Variant) -> Dictionary:
	var msg := validate(raw, MINIGAME_SCHEMA, "op")
	if msg.is_empty() or msg.size() != raw.size():
		return {}
	if msg.op == "setup" and msg.mode not in ["dojo", "dodge", "lava", "staff"]:
		return {}
	if msg.op == "frame" and msg.data.is_empty():
		return {}
	return msg


static func gear_shape_ok(raw: Variant) -> bool:
	if not (raw is Dictionary) or raw.size() > GEAR_KEYS.size():
		return false
	for key: Variant in raw:
		if key not in GEAR_KEYS or not (raw[key] is String) or (raw[key] != "" and not is_id(raw[key], 40)):
			return false
	return true


## Bounds only. Whether the build is legal (budget, ids, gear) is decided by CustomFighter.validated(), see Net.
static func custom_shape_ok(raw: Variant) -> bool:
	if not (raw is Dictionary) or raw.is_empty() or raw.size() > 16:
		return false
	for key: Variant in raw:
		if not is_id(key, 24):
			return false
		var value: Variant = raw[key]
		if key == "look" and value is String:
			if value.length() > LOOK_MAX:
				return false
		elif value is Dictionary:
			if value.size() > 40:
				return false
			for inner: Variant in value:
				if not is_id(inner, 24) or not _custom_value_ok(value[inner]):
					return false
		elif not _custom_value_ok(value):
			return false
	return JSON.stringify(raw).to_utf8_buffer().size() <= CUSTOM_MAX


static func _custom_value_ok(value: Variant) -> bool:
	return value is bool or (value is String and value.length() <= 64) or is_int(value, -100000, 100000)


## Bounds only, like the lounge. The cooperative screens check what the message means.
static func coop_ok(raw: Variant) -> bool:
	return raw is Dictionary and not raw.is_empty() and _json_ok(raw, 0, [0]) and JSON.stringify(raw).to_utf8_buffer().size() <= COOP_MAX


static func _ids_ok(raw: Variant, count: int, may_be_empty: bool) -> bool:
	if not (raw is Array) or (raw as Array).size() > count:
		return false
	return (raw as Array).all(func(id: Variant) -> bool: return is_id(id, 32) or (may_be_empty and id is String and id == ""))


## Everybody works out the same winner from the same picks. Ties, and a vote without any picks, are settled by a
## number the host fixed (and sent as a hash) before the first pick arrived.
static func vote_winner(options: Array, picks: Array, nonce: String) -> Dictionary:
	var votes := {}
	var most := 0
	for id: String in picks:
		if id in options:
			votes[id] = int(votes.get(id, 0)) + 1
			most = maxi(most, votes[id])
	var tied := options.filter(func(id: String) -> bool: return int(votes.get(id, 0)) == most)
	if tied.is_empty():
		return {}
	var draw := (nonce + "," + ",".join(PackedStringArray(picks))).sha256_text().left(8).hex_to_int()
	return {"arena": tied[draw % tied.size()], "tied": tied, "votes": most}


static func lounge_ok(raw: Variant) -> bool:
	return raw is Dictionary and _json_ok(raw, 0, [0]) and JSON.stringify(raw).to_utf8_buffer().size() <= LOUNGE_MAX


## JSON turns every number into a float. Table commands are compared with the originals, so whole numbers become ints again.
static func _whole_numbers(value: Variant) -> Variant:
	if value is float and floorf(value) == value:
		return int(value)
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[key] = _whole_numbers(value[key])
		return out
	if value is Array:
		return (value as Array).map(_whole_numbers)
	return value


static func _json_ok(value: Variant, depth: int, count: Array) -> bool:
	count[0] += 1
	if depth > 10 or count[0] > 2048:
		return false
	if value == null or value is bool:
		return true
	if value is int:
		return is_int(value, -1000000000, 1000000000)
	if value is float:
		return is_finite(value) and absf(value) <= 1000000000.0
	if value is String:
		return value.length() <= 2048
	if value is Dictionary:
		if value.size() > 128:
			return false
		for key: Variant in value:
			if not (key is String) or key.length() > 64 or not _json_ok(value[key], depth + 1, count):
				return false
		return true
	if value is Array:
		if value.size() > 128:
			return false
		for entry: Variant in value:
			if not _json_ok(entry, depth + 1, count):
				return false
		return true
	return false


static func is_int(v: Variant, lo: int, hi: int) -> bool:
	if v is int:
		return v >= lo and v <= hi
	return v is float and is_finite(v) and floorf(v) == v and v >= lo and v <= hi


static func is_hex(v: Variant, length: int) -> bool:
	if not (v is String) or (v as String).length() != length:
		return false
	for ch in v as String:
		if not (ch in "0123456789abcdef"):
			return false
	return true


static func is_id(v: Variant, max_length: int) -> bool:
	if not (v is String) or (v as String).is_empty() or (v as String).length() > max_length:
		return false
	for ch in v as String:
		if not (ch in "abcdefghijklmnopqrstuvwxyz0123456789_"):
			return false
	return true


## Settings keep their previous value for every field that is missing or out of range.
static func clean_settings(raw: Variant, base: Dictionary, arenas: PackedStringArray) -> Dictionary:
	var out := DEFAULT_SETTINGS.duplicate()
	for k: String in DEFAULT_SETTINGS:
		if base.has(k):
			out[k] = base[k]
	if raw is Dictionary:
		var d := raw as Dictionary
		if is_int(d.get("stocks"), 1, 10):
			out.stocks = int(d.stocks)
		if is_int(d.get("time"), 0, 3600):
			out.time = int(d.time)
		if is_id(d.get("arena"), 32) and (d.arena == "random" or arenas.is_empty() or arenas.has(d.arena)):
			out.arena = d.arena
		if d.get("balanced") is bool:
			out.balanced = d.balanced
		if d.get("weapons") is bool:
			out.weapons = d.weapons
		if _valid_interval(d.get("weapon_interval")):
			out.weapon_interval = int(d.weapon_interval)
		for key: String in ["ultimates", "bonuses", "friendly_fire"]:
			if d.get(key) is bool:
				out[key] = d[key]
		if d.get("difficulty") in DIFFICULTIES:
			out.difficulty = d.difficulty
		if is_int(d.get("no_george"), 0, 2):
			out.no_george = int(d.no_george)
		if d.get("custom_fighters") is bool:
			out.custom_fighters = d.custom_fighters
		if d.get("arena_mode") in ARENA_MODES:
			out.arena_mode = d.arena_mode
		if d.get("arena_pool") in ARENA_POOLS:
			out.arena_pool = d.arena_pool
		if _ids_ok(d.get("arena_list"), MAX_ARENAS, false):
			out.arena_list = d.arena_list
		if d.get("arena_fresh") is bool:
			out.arena_fresh = d.arena_fresh
		if _one_of(d.get("arena_count"), ARENA_COUNTS):
			out.arena_count = int(d.arena_count)
		if _one_of(d.get("vote_time"), VOTE_TIMES):
			out.vote_time = int(d.vote_time)
	# Never the caller's own array, and each installed arena once.
	var list := []
	for id: String in out.arena_list:
		if id not in list and (arenas.is_empty() or arenas.has(id)):
			list.append(id)
	out.arena_list = list
	return out


static func _one_of(v: Variant, choices: Array) -> bool:
	return is_int(v, 0, 1000) and int(v) in choices


static func _valid_interval(v: Variant) -> bool:
	return is_int(v, 10, 30) and int(v) in WEAPON_INTERVALS


## Shape check only. Net checks the ids against Content.
static func clean_lobby(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var d := raw as Dictionary
	var st: Variant = d.get("settings")
	var pl: Variant = d.get("players")
	if not (st is Dictionary) or not (pl is Array) or (pl as Array).is_empty() or (pl as Array).size() > MAX_PLAYERS:
		return {}
	if not is_int(st.get("stocks"), 1, 10) or not is_int(st.get("time"), 0, 3600) or not is_id(st.get("arena"), 32) or not (st.get("balanced") is bool):
		return {}
	if not (st.get("weapons") is bool) or not _valid_interval(st.get("weapon_interval")):
		return {}
	for flag: String in ["ultimates", "bonuses", "friendly_fire"]:
		if st.has(flag) and not (st[flag] is bool):
			return {}
	if st.has("difficulty") and st.difficulty not in DIFFICULTIES:
		return {}
	if not is_int(st.get("no_george"), 0, 2) or not (st.get("custom_fighters") is bool):
		return {}
	if st.get("arena_mode") not in ARENA_MODES or st.get("arena_pool") not in ARENA_POOLS or not _ids_ok(st.get("arena_list"), MAX_ARENAS, false) \
			or not (st.get("arena_fresh") is bool) or not _one_of(st.get("arena_count"), ARENA_COUNTS) or not _one_of(st.get("vote_time"), VOTE_TIMES):
		return {}
	var players := []
	var identities := {}
	for p: Variant in pl:
		if not (p is Dictionary) or not is_int(p.get("slot"), 0, MAX_PLAYERS - 1) or not is_id(p.get("char"), 32) or not is_id(p.get("rarity"), 24):
			return {}
		if int(p.slot) != players.size():
			return {}
		var kind: Variant = p.get("kind", "human")
		if kind not in ["human", "cpu"] or (players.is_empty() and kind != "human") or not is_int(p.get("team", 0), 0, 3):
			return {}
		if p.get("difficulty", "normal") not in DIFFICULTIES or not gear_shape_ok(p.get("gear", {})):
			return {}
		if kind == "human":
			var identity: Variant = p.get("id", "")
			if not is_hex(identity, 16) or identities.has(identity):
				return {}
			identities[identity] = true
		if p.has("custom") and (kind == "cpu" or not custom_shape_ok(p.custom)):
			return {}
		if p.has("friend_code") and (kind == "cpu" or not is_hex(p.friend_code, FRIEND_CODE)):
			return {}
		players.append({"slot": int(p.slot), "name": clean_name(p.get("name")), "char": p.char, "rarity": p.rarity,
				"ready": p.get("ready") == true, "connected": p.get("connected") == true, "kind": kind,
				"id": p.get("id", "") if is_hex(p.get("id", ""), 16) else "",
				"team": int(p.get("team", 0)), "difficulty": p.get("difficulty", "normal"), "gear": p.get("gear", {}).duplicate(),
				"voice": p.get("voice") == true})
		if p.has("custom"):
			players[-1]["custom"] = _unpack_custom(p.custom)
		if p.has("friend_code"):
			players[-1]["friend_code"] = p.friend_code
	if not (d.get("lounge", false) is bool) or not (d.get("minigames", false) is bool) or (d.get("lounge", false) and d.get("minigames", false)):
		return {}
	var out := {"code": "", "host_slot": 0, "settings": clean_settings(st, {}, PackedStringArray()), "players": players,
			"lounge": d.get("lounge", false), "minigames": d.get("minigames", false)}
	if not _ids_ok(d.get("recent", []), RECENT_MAX, false):
		return {}
	out["recent"] = d.get("recent", []).duplicate()
	if d.has("pick"):
		if not is_id(d.pick, 32):
			return {}
		out["pick"] = d.pick
	if d.has("coop"):
		var coop := clean_coop(d.coop)
		if coop.is_empty() or out.lounge or out.minigames or players.size() > COOP_SEATS or players.any(func(p: Dictionary) -> bool: return p.kind == "cpu"):
			return {}
		out["coop"] = coop
	if d.has("you"):
		if not is_int(d.you, 1, players.size() - 1) or players[int(d.you)].kind != "human":
			return {}
		out["you"] = int(d.you)
	return out


## What a cooperative room is about. The catalog decides, so an unknown mission never reaches a screen.
static func clean_coop(raw: Variant) -> Dictionary:
	if not (raw is Dictionary) or not _json_ok(raw, 0, [0]) or JSON.stringify(raw).to_utf8_buffer().size() > COOP_OPTIONS_MAX:
		return {}
	return load("res://Scripts/coop/coop_rules.gd").clean(_whole_numbers(raw))


## Source and target belong to Net, never to the opaque session payload.
static func encode_relay(bytes: PackedByteArray, sender: int, target: int) -> PackedByteArray:
	var out := PackedByteArray([PK_RELAY, sender, 255 if target == -1 else target])
	out.append_array(bytes)
	return out


static func decode_relay(bytes: PackedByteArray, reliable: bool) -> Dictionary:
	if bytes.size() < 4 or bytes.size() > (STATE_MAX + 3 if reliable else RELAY_INPUT_MAX + 3) or bytes[0] != PK_RELAY:
		return {}
	if bytes[1] >= MAX_PLAYERS or (bytes[2] != 255 and bytes[2] >= MAX_PLAYERS):
		return {}
	return {"sender": int(bytes[1]), "target": -1 if bytes[2] == 255 else int(bytes[2]), "bytes": bytes.slice(3)}


# ---- Unreliable packets ----

## Who a message is for: every person in the room with their team and whether they are connected, for voice also
## who is listening. The same text on every machine that knows the same roster, and a different one as soon as any
## of that changes or somebody joins or leaves. Slots and CPUs do not matter. Team text and all voice carry it, so
## that whatever is on its way during a change is dropped instead of being delivered by the new roster.
static func audience(players: Array, listeners: bool = false) -> String:
	var people := PackedStringArray()
	for p: Dictionary in players:
		if p.get("kind") != "cpu":
			people.append("%s:%d:%d:%d" % [p.get("id", ""), int(p.get("team", 0)), int(p.get("connected") == true), int(listeners and p.get("voice") == true)])
	people.sort()
	return ",".join(people).sha256_text().left(AUDIENCE_BYTES * 2)


## `aud`: audience(players, true) as the speaker knows it.
## `from` is the speaker's player id. Only the host fills it in, a guest is known by the connection.
static func encode_voice(payload: PackedByteArray, seq: int, team_only: bool, aud: String, from: String = "") -> PackedByteArray:
	var b := PackedByteArray([PK_VOICE if from == "" else PK_VOICE_FROM, int(team_only), 0, 0])
	b.encode_u16(2, seq & 0xFFFF)
	b.append_array(aud.hex_decode())
	b.append_array(from.hex_decode())
	b.append_array(payload)
	return b


## {"seq","team","aud","id","bytes"} or {}. The id is empty in a guest's packet.
static func decode_voice(b: PackedByteArray, from_host: bool) -> Dictionary:
	var header := VOICE_FROM_HEADER if from_host else VOICE_HEADER
	if b.size() <= header or b.size() > header + VOICE_MAX or b[0] != (PK_VOICE_FROM if from_host else PK_VOICE) or b[1] > 1:
		return {}
	return {"seq": b.decode_u16(2), "team": b[1] == 1, "aud": b.slice(4, VOICE_HEADER).hex_encode(),
		"id": b.slice(VOICE_HEADER, header).hex_encode(), "bytes": b.slice(header)}



static func encode_input(match_id: int, slot: int, tick: int, advantage: int, ack: int, cs_tick: int, cs: int, first: int, inputs: PackedInt32Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(INPUT_HEADER + inputs.size() * 2)
	b[0] = PK_INPUT
	b.encode_u16(1, match_id)
	b[3] = slot
	b.encode_s32(4, tick)
	b.encode_s32(8, ack)
	b.encode_s8(12, clampi(advantage, -100, 100))
	b.encode_s32(13, cs_tick)
	b.encode_u32(17, cs & 0xFFFFFFFF)
	b.encode_s32(21, first)
	b.encode_u32(25, 0)
	b[29] = inputs.size()
	for i in inputs.size():
		b.encode_u16(INPUT_HEADER + i * 2, inputs[i] & C.IN_MASK)
	return b


## {"mid","slot","tick","ack","adv","cs_tick","cs","first","inputs"} or {}.
static func decode_input(b: PackedByteArray) -> Dictionary:
	if b.size() < INPUT_HEADER or b.size() > INPUT_MAX or b[0] != PK_INPUT:
		return {}
	var n := b[29]
	if n > MAX_INPUTS_PER_PACKET or b.size() != INPUT_HEADER + n * 2 or b[3] >= MAX_PLAYERS:
		return {}
	var tick := b.decode_s32(4)
	var ack := b.decode_s32(8)
	var cs_tick := b.decode_s32(13)
	var first := b.decode_s32(21)
	if tick < -1 or tick > 10000000 or ack < -1 or ack > 10000000 or cs_tick < -1 or cs_tick > tick or first < 0 or first > 10000000:
		return {}
	var inputs := PackedInt32Array()
	inputs.resize(n)
	for i in n:
		inputs[i] = b.decode_u16(INPUT_HEADER + i * 2) & C.IN_MASK
	return {"mid": b.decode_u16(1), "slot": b[3], "tick": tick, "ack": ack, "adv": b.decode_s8(12),
			"cs_tick": cs_tick, "cs": b.decode_u32(17), "first": first, "inputs": inputs}


static func encode_state(match_id: int, req: int, tick: int, state: PackedInt64Array) -> PackedByteArray:
	var body := state.to_byte_array()
	var packed := body.compress(FileAccess.COMPRESSION_DEFLATE)
	var b := PackedByteArray()
	b.resize(STATE_HEADER)
	b[0] = PK_STATE
	b.encode_u16(1, match_id)
	b.encode_u16(3, req)
	b.encode_s32(5, tick)
	b.encode_u32(9, body.size())
	b.encode_u16(13, packed.size())
	b.append_array(packed)
	return b


## `expected_ints` is the size of the local state. Nothing is unpacked unless the sender claims exactly that.
static func decode_state(b: PackedByteArray, expected_ints: int) -> Dictionary:
	if b.size() <= STATE_HEADER or b.size() > STATE_MAX or b[0] != PK_STATE:
		return {}
	if b.decode_u16(13) != b.size() - STATE_HEADER:
		return {}
	var tick := b.decode_s32(5)
	if tick < 0 or tick > 10000000 or b.decode_u32(9) != expected_ints * 8:
		return {}
	var body := b.slice(STATE_HEADER).decompress(expected_ints * 8, FileAccess.COMPRESSION_DEFLATE)
	if body.size() != expected_ints * 8:
		return {}
	return {"mid": b.decode_u16(1), "req": b.decode_u16(3), "tick": tick, "state": body.to_int64_array()}


## A custom fighter has the body of one character and the ultimate of another.
static func ultimate_of(loadout: Dictionary, fallback: String = "") -> String:
	return str(loadout.get("ultimate_id", loadout.get("id", fallback)))


## MARK names the visible owner plus one. MARKS holds two bits per owner for the remaining knockouts.
static func _marks_ok(mark: int, marks: int, victim: int, count: int, ended: bool, loadouts: Array) -> bool:
	if marks == 0:
		return mark == 0
	if ended or marks < 0 or marks >= (1 << (2 * count)) or mark < 1 or mark > count:
		return false
	for owner in count:
		var left := (marks >> (2 * owner)) & 3
		if left == 0:
			if mark == owner + 1:
				return false
			continue
		if left > 2 or owner == victim or (owner < loadouts.size() and ultimate_of(loadouts[owner], "kyle") != "kyle"):
			return false
	return true


## Range check for a state sent by the host before it is loaded into the local simulation.
static func state_ok(s: PackedInt64Array, reference: PackedInt64Array, loadouts: Array, arena: Dictionary = {}, rules: Dictionary = {}) -> bool:
	if s.size() != reference.size():
		return false
	if s.size() < C.H.SIZE + C.F.SIZE:
		return true
	var count := reference[C.H.COUNT]
	if s[C.H.COUNT] != count or count < 1 or count > C.MAX_FIGHTERS or s[C.H.PHASE] < 0 or s[C.H.PHASE] > C.Ph.DONE:
		return false
	if s[C.H.WINNER] < -2 or s[C.H.WINNER] >= count or s.size() < C.H.SIZE + count * C.F.SIZE:
		return false
	var ticks := s[C.H.TICK]
	if ticks < 0 or ticks > 10000000 or s[C.H.PHASE_T] < 0 or s[C.H.PHASE_T] > ticks:
		return false
	if s[C.H.TIME_LEFT] < 0 or s[C.H.TIME_LEFT] > 3600 * C.TICK_RATE or s[C.H.RNG] != reference[C.H.RNG]:
		return false
	var weapons: bool = rules.get("weapons", DEFAULT_SETTINGS.weapons)
	var interval: int = rules.get("weapon_interval", DEFAULT_SETTINGS.weapon_interval)
	var ended := s[C.H.PHASE] >= C.Ph.GAME_SET
	var sites := {} # weapon classes that are in this match
	# A dropped weapon keeps its own life, so a fighter can hold one that lasts longer than their own.
	var longest := 0
	for i in count:
		longest = maxi(longest, int(loadouts[i].get("duration", 90 * C.TICK_RATE)) if i < loadouts.size() else 90 * C.TICK_RATE)
	for i in count:
		var o: int = C.H.SIZE + i * C.F.SIZE
		var slot := reference[o + C.F.PICKUP_SLOT]
		if s[o + C.F.PICKUP_SLOT] != slot or slot not in C.PICKUP_SLOTS:
			return false
		sites[slot] = true
		if not is_int(s[o + C.F.DRAW_T], 0, C.DRAW_TICKS) or (s[o + C.F.DRAW_T] > 0 and (ended or not s[o + C.F.WEAPON])):
			return false
		if not is_int(s[o + C.F.DRAW_X], -MAX_POSITION, MAX_POSITION) or not is_int(s[o + C.F.DRAW_Y], -MAX_POSITION, MAX_POSITION):
			return false
	if not is_int(s[C.H.WINNER_TEAM], -1, 3):
		return false
	for slot: int in C.PICKUP_SLOTS:
		if weapons and not ended and sites.has(slot):
			if not is_int(s[C.H.PICKUP_T + slot], 0, interval * C.TICK_RATE):
				return false
		elif s[C.H.PICKUP_T + slot] != -1:
			return false
		if not is_int(s[C.H.PICKUP_INDEX + slot], 0, ticks) or not is_int(s[C.H.PICKUP_X + slot], -MAX_POSITION, MAX_POSITION) or not is_int(s[C.H.PICKUP_Y + slot], -MAX_POSITION, MAX_POSITION):
			return false
	for i in count:
		var o: int = C.H.SIZE + i * C.F.SIZE
		if not is_int(s[o + C.F.WEAPON], 0, int(weapons)) or not is_int(s[o + C.F.ULT_METER], 0, C.ULT_MAX):
			return false
		if not is_int(s[o + C.F.IN_PREV], 0, C.IN_MASK) or not is_int(s[o + C.F.BUF_BTN], 0, C.IN_MASK):
			return false
		var remaining := s[o + C.F.ULT_T]
		var age := s[o + C.F.ULT_AGE]
		var stage := s[o + C.F.ULT_STAGE]
		if not is_int(remaining, 0, 30 * C.TICK_RATE) or not is_int(age, 0, 30 * C.TICK_RATE - remaining) or not is_int(stage, 0, 5):
			return false
		if (remaining == 0 and (age != 0 or stage != 0)) or (ended and remaining != 0):
			return false
		if not is_int(s[o + C.F.ULT_AUX], -MAX_POSITION, MAX_POSITION) or not is_int(s[o + C.F.ULT_AUX2], 0, 200) or not is_int(s[o + C.F.RATE_ACCUM], 0, 1000):
			return false
		if not _marks_ok(s[o + C.F.MARK], s[o + C.F.MARKS], i, count, ended, loadouts):
			return false
		for flag: int in [C.F.AERIAL_HIT, C.F.OFFSTAGE, C.F.EVADED]:
			if not is_int(s[o + flag], 0, 1):
				return false
		if not is_int(s[o + C.F.AIR_SHOTS], 0, (1 << Arrows.SLOTS) - 1):
			return false
		# These values can reach the permanent profile through the results screen.
		if not is_int(s[o + C.F.AERIAL_KOS], 0, s[o + C.F.KOS]) or not is_int(s[o + C.F.RECOVERIES], 0, ticks) or not is_int(s[o + C.F.DODGES], 0, ticks):
			return false
		for stat: int in [C.F.KOS, C.F.FALLS, C.F.HITS, C.F.MAX_COMBO, C.F.COMBO_HITS]:
			if s[o + stat] < 0 or s[o + stat] > ticks * count:
				return false
		if s[o + C.F.DMG_DEALT] < 0 or s[o + C.F.DMG_DEALT] > s[o + C.F.HITS] * 100000:
			return false
		for life: Array in [[C.F.DURABILITY, C.F.DURABILITY_MAX], [C.F.WEAPON_DROP_DUR, C.F.WEAPON_DROP_MAX]]:
			if not is_int(s[o + life[1]], 0, longest) or not is_int(s[o + life[0]], 0, s[o + life[1]]):
				return false
		if not is_int(s[o + C.F.WEAPON_DROP_X], -MAX_POSITION, MAX_POSITION) or not is_int(s[o + C.F.WEAPON_DROP_Y], -MAX_POSITION, MAX_POSITION):
			return false
		if not is_int(s[o + C.F.COMBO_TARGET], -1, count - 1):
			return false
		for stat: int in [C.F.COMBOS, C.F.ULT_USES, C.F.PICKUPS]:
			if not is_int(s[o + stat], 0, ticks * count):
				return false
		for stat: int in [C.F.DMG_TAKEN, C.F.DMG_AVOIDED]:
			if not is_int(s[o + stat], 0, ticks * count * 100000):
				return false
		if not is_int(s[o + C.F.ULT_TARGET], -1, count - 1) or not is_int(s[o + C.F.ULT_MASK], 0, (1 << count) - 1):
			return false
		if not is_int(s[o + C.F.ULT_X], -MAX_POSITION, MAX_POSITION) or not is_int(s[o + C.F.ULT_Y], -MAX_POSITION, MAX_POSITION):
			return false
		if not is_int(s[o + C.F.WIND_T], 0, C.TICK_RATE) or not is_int(s[o + C.F.AIM], -60, 60):
			return false
		if not is_int(s[o + C.F.SLOW_T], 0, 30 * C.TICK_RATE) or not is_int(s[o + C.F.GUARD_T], 0, 30 * C.TICK_RATE):
			return false
		if s[o + C.F.TEAM] != reference[o + C.F.TEAM] or s[o + C.F.LEDGE_N] < 0 or s[o + C.F.COMBO] < 0:
			return false
		if s[o + C.F.STATE] in [C.St.LEDGE, C.St.LEDGE_CLIMB]:
			var ledge := s[o + C.F.LEDGE_ID]
			if ledge < 0 or ledge >= (arena.get("ledges", []) as Array).size():
				return false
			if s[o + C.F.STATE] == C.St.LEDGE_CLIMB and s[o + C.F.STATE_D] < 2:
				return false
		var moves := 256
		if i < loadouts.size() and (loadouts[i] as Dictionary).get("moves") is Array:
			moves = (loadouts[i].moves as Array).size()
		if not is_int(s[o + C.F.X], -MAX_POSITION, MAX_POSITION) or not is_int(s[o + C.F.Y], -MAX_POSITION, MAX_POSITION) or absi(s[o + C.F.VX]) > 1 << 20 or absi(s[o + C.F.VY]) > 1 << 20:
			return false
		if absi(s[o + C.F.FACING]) != 1 or s[o + C.F.STATE] < 0 or s[o + C.F.STATE] > C.St.DEFEAT:
			return false
		if s[o + C.F.MOVE] < -1 or s[o + C.F.MOVE] >= moves or s[o + C.F.DAMAGE] < 0 or s[o + C.F.DAMAGE] > 100000:
			return false
		if s[o + C.F.STOCKS] < 0 or s[o + C.F.STOCKS] > 99 or s[o + C.F.LAST_HIT_BY] < -1 or s[o + C.F.LAST_HIT_BY] >= count:
			return false
		if s[o + C.F.GRAB_OTHER] < -1 or s[o + C.F.GRAB_OTHER] >= count or absi(s[o + C.F.LEDGE_ID]) > 64 or absi(s[o + C.F.PLATFORM]) > 64:
			return false
	return RunMods.valid(s, count, loadouts, rules)


static func encode_ping(kind: int, stamp: int) -> PackedByteArray:
	var b := PackedByteArray([kind, 0, 0, 0, 0])
	b.encode_u32(1, stamp & 0xFFFFFFFF)
	return b
