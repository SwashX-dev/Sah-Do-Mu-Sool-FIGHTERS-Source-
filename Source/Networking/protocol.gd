extends RefCounted
## Wire format and validation. Everything that arrives from a peer passes through here first.
## A message either comes out complete, typed and inside its bounds, or it does not come out at all.

const C := preload("res://Scripts/sim/sim_const.gd")

## Raise when any message, packet or signaling format changes.
const PROTOCOL := 4 # 3: six seats, host relay, teams, gear, lounge and expanded snapshots. 4: the welcome names the running match.
const DEFAULT_SETTINGS := {"stocks": 3, "time": 420, "arena": "dojo", "balanced": false, "weapons": true, "weapon_interval": 20,
	"ultimates": true, "bonuses": true, "friendly_fire": false, "difficulty": "normal"}
const WEAPON_INTERVALS := [10, 20, 30]
const MAX_POSITION := 1 << 24
const ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 6
const NAME_MAX := 16
const MAX_PLAYERS := 6
const DIFFICULTIES := ["easy", "normal", "hard", "expert", "nightmare"]
const GEAR_KEYS := ["outfit", "weapon", "skin", "animation", "style", "attribute", "effect", "victory", "banner"]

const CTL_MAX := 32768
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
## First byte on the reliable channel. JSON messages start with "{".
const PK_STATE := 4
const INPUT_HEADER := 30
const STATE_HEADER := 15
const MAX_INPUTS_PER_PACKET := 64

## Reliable messages. ["s", max length], ["i", min, max], ["b"], ["h", hex length], ["id", max length],
## ["ia", count max, min, max], ["d"] (checked by its own function).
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


static func encode_ctl(msg: Dictionary) -> PackedByteArray:
	return JSON.stringify(msg).to_utf8_buffer()


static func parse_ctl(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 8 or bytes.size() > CTL_MAX or bytes[0] != 0x7B or not utf8_ok(bytes):
		return {}
	var j := JSON.new()
	if j.parse(bytes.get_string_from_utf8()) != OK:
		return {}
	if bytes.size() > 8192 and (not (j.data is Dictionary) or j.data.get("t") != "lounge"):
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
			if v < 0xC2 or v >= 0xF0:
				return false # overlong, or outside the basic plane (clean_name never produces those)
			more = 1 if v < 0xE0 else 2
			lo = 0xA0 if v == 0xE0 else 0x80 # overlong
			hi = 0x9F if v == 0xED else 0xBF # surrogates
		elif v < 0x20:
			return false
	return more == 0


## Returns a new dictionary holding only known fields, or {} when any field is wrong.
static func validate(data: Variant, schema: Dictionary) -> Dictionary:
	if not (data is Dictionary):
		return {}
	var t: Variant = (data as Dictionary).get("t")
	if not (t is String) or not schema.has(t):
		return {}
	var out := {"t": t}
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
			"d":
				v = clean_lobby(v)
				if (v as Dictionary).is_empty():
					return {}
			"j":
				if not lounge_ok(v):
					return {}
				v = _whole_numbers(v)
		out[k] = v
	# Optional additions keep legacy callers and local tests valid; present values must be valid.
	if t in ["hello", "loadout"]:
		var gear: Variant = data.get("gear", {})
		if not gear_shape_ok(gear):
			return {}
		out["gear"] = (gear as Dictionary).duplicate()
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


static func gear_shape_ok(raw: Variant) -> bool:
	if not (raw is Dictionary) or raw.size() > GEAR_KEYS.size():
		return false
	for key: Variant in raw:
		if key not in GEAR_KEYS or not (raw[key] is String) or (raw[key] != "" and not is_id(raw[key], 40)):
			return false
	return true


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
	return out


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
	var players := []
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
		players.append({"slot": int(p.slot), "name": clean_name(p.get("name")), "char": p.char, "rarity": p.rarity,
				"ready": p.get("ready") == true, "connected": p.get("connected") == true, "kind": kind,
				"id": p.get("id", "") if is_hex(p.get("id", ""), 16) else "",
				"team": int(p.get("team", 0)), "difficulty": p.get("difficulty", "normal"), "gear": p.get("gear", {}).duplicate()})
	var out := {"code": "", "host_slot": 0, "settings": clean_settings(st, {}, PackedStringArray()), "players": players, "lounge": d.get("lounge") == true}
	if d.has("you"):
		if not is_int(d.you, 0, players.size() - 1) or players[int(d.you)].kind != "human":
			return {}
		out["you"] = int(d.you)
	return out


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
		var mark := s[o + C.F.MARK] # Kyle's slot plus one, zero when unmarked.
		if mark < 0 or mark > count or mark == i + 1 or (ended and mark != 0):
			return false
		if mark > 0 and mark <= loadouts.size() and loadouts[mark - 1].get("id", "kyle") != "kyle":
			return false
		# These values can reach the permanent profile through the results screen.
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
	return true


static func encode_ping(kind: int, stamp: int) -> PackedByteArray:
	var b := PackedByteArray([kind, 0, 0, 0, 0])
	b.encode_u32(1, stamp & 0xFFFFFFFF)
	return b
