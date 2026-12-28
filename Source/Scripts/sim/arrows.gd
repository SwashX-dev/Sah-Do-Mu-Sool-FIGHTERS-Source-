extends RefCounted
## Arrows in flight. They live at the end of MatchSim.S, so a snapshot carries them. Integers only.
## The region exists only when somebody in the match has a bow. Slots belong to their archer.
@warning_ignore_start("integer_division")

const C = preload("res://Scripts/sim/sim_const.gd")

## Arrows one archer can have in the air. A further shot replaces the oldest.
const SLOTS := 3
enum A {
	LIVE, X, Y, VX, VY, ## 0/1, centre in sub-units, sub-units per tick
	AGE, LIFE, TRAVEL, ## ticks flown, ticks allowed, horizontal + vertical distance flown
	RANGE, FALL_FROM, FALL_PCT, ## sub-units, sub-units, percent of damage and launch past FALL_FROM
	GRAVITY, W, H, ## sub-units per tick squared, half box in sub-units
	DMG, ANGLE, BASE, GROWTH, STUN, ## compiled hit with the charge applied
	KIND, SIZE ## 0 short bow, 1 longbow
}
const MAX_LIFE := 600
const MAX_SPEED := 100 * C.SUB
const MAX_REACH := 1 << 22


static func offset(count: int) -> int:
	return C.H.SIZE + count * C.F.SIZE


static func region_size(count: int) -> int:
	return count * SLOTS * A.SIZE


static func present(S: PackedInt64Array, count: int) -> bool:
	return S.size() >= offset(count) + region_size(count)


## Everything a view or a CPU needs, in slot order. id = owner * SLOTS + slot.
static func list(S: PackedInt64Array, count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if count <= 0 or not present(S, count):
		return out
	for id in count * SLOTS:
		var o := offset(count) + id * A.SIZE
		if S[o + A.LIVE] == 1:
			out.append({"id": id, "owner": id / SLOTS, "kind": C.BOW_KINDS[S[o + A.KIND]], "x": S[o + A.X], "y": S[o + A.Y],
				"vx": S[o + A.VX], "vy": S[o + A.VY], "gravity": S[o + A.GRAVITY], "age": S[o + A.AGE], "life": S[o + A.LIFE]})
	return out


## Range check for a snapshot received from another machine.
static func valid(S: PackedInt64Array, count: int) -> bool:
	if S.size() == offset(count):
		return true
	if S.size() != offset(count) + region_size(count):
		return false
	for id in count * SLOTS:
		var o := offset(count) + id * A.SIZE
		if S[o + A.LIVE] == 0:
			for k in A.SIZE:
				if S[o + k] != 0:
					return false
			continue
		if S[o + A.LIVE] != 1 or S[o + A.KIND] < 0 or S[o + A.KIND] >= C.BOW_KINDS.size():
			return false
		if S[o + A.LIFE] < 1 or S[o + A.LIFE] > MAX_LIFE or S[o + A.AGE] < 0 or S[o + A.AGE] > S[o + A.LIFE]:
			return false
		for k: int in [A.X, A.Y]:
			if absi(S[o + k]) > MAX_REACH:
				return false
		for k: int in [A.VX, A.VY]:
			if absi(S[o + k]) > MAX_SPEED:
				return false
		for k: int in [A.TRAVEL, A.RANGE, A.FALL_FROM]:
			if S[o + k] < 0 or S[o + k] > MAX_REACH:
				return false
		if absi(S[o + A.GRAVITY]) > 16 * C.SUB or S[o + A.FALL_PCT] < 0 or S[o + A.FALL_PCT] > 100:
			return false
		for k: int in [A.W, A.H]:
			if S[o + k] < 1 or S[o + k] > 200 * C.SUB:
				return false
		if S[o + A.DMG] < 1 or S[o + A.DMG] > 2000 or absi(S[o + A.ANGLE]) > 360 or S[o + A.STUN] < 0 or S[o + A.STUN] > 120:
			return false
		if S[o + A.BASE] < 0 or S[o + A.BASE] > 10000 or S[o + A.GROWTH] < 0 or S[o + A.GROWTH] > 10000:
			return false
	return true


## How the bow is held right now, derived from the state, so a rolled back frame draws correctly.
## {} when the fighter is not shooting. angle is in radians, +x forward and +y down whatever the facing.
static func pose(S: PackedInt64Array, base: int, loadout: Dictionary) -> Dictionary:
	var mi := S[base + C.F.MOVE]
	if mi < 0 or S[base + C.F.STATE] != C.St.ATTACK or not S[base + C.F.WEAPON]:
		return {}
	var extra: Dictionary = loadout["moves"][mi]["extra"]
	if not extra.has("projectile"):
		return {}
	var shot: Dictionary = extra["projectile"]
	var t := S[base + C.F.MOVE_T]
	var bow: Dictionary = extra.get("bow", {})
	var first: int = bow.get("draw", 0)
	var full: int = maxi(first + 1, bow.get("full", shot["at"]))
	var nocked := t < int(shot["at"])
	return {"angle": Vector2(shot["vx"], shot["vy"]).angle() + deg_to_rad(S[base + C.F.AIM]),
		"draw": clampi((t - first) * 1000 / (full - first), 0, 1000) if nocked else 0,
		"nocked": nocked, "kind": loadout["weapon"]["kind"]}
