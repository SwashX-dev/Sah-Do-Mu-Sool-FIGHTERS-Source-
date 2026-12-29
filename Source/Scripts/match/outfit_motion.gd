extends RefCounted
## Cosmetic pose selection. Does not write simulation animation/ticks, move data,
## hitboxes, input or fighter state. Each pose uses this fighter's own paintings.

const Catalog = preload("res://Scripts/mastery/mastery_catalog.gd")
const Gear = preload("res://Scripts/match/legacy_gear.gd")


static func _clip(clips: Dictionary, name: String, progress: float, angle := 0.0) -> Dictionary:
	var anim := name if clips.has(name) else "idle"
	var count := maxi(1, (clips.get(anim, []) as Array).size())
	return {"anim": anim, "index": clampi(floori(progress * count), 0, count - 1), "angle": angle, "shift": Vector2.ZERO}


static func select(bank: Dictionary, gear: Dictionary, animation: String, index: int, seconds: float, reduce_motion: bool = false) -> Dictionary:
	var result := {"anim": animation, "index": index, "angle": 0.0, "shift": Vector2.ZERO}
	var clips: Dictionary = bank.get("anims", {})
	var breath := 0.0 if reduce_motion else sin(seconds * 2.0)
	if animation == "intro":
		var t := 0.65 if reduce_motion else fmod(seconds, 3.0)
		match str(gear.get("intro", "")):
			"salute":
				if t < 1.8:
					return _clip(clips, "victory", minf(t * 0.7, 0.46), 0.10 * sin(PI * t / 1.8))
			"ready":
				if t < 2.0:
					return _clip(clips, "block", smoothstep(0.1, 0.7, t), -0.013)
			"flourish":
				if t < 0.38:
					return _clip(clips, "block", t)
				if t < 1.05:
					return _clip(clips, "light1", (t - 0.38) / 0.67)
				if t < 1.85:
					return _clip(clips, "light2", (t - 1.05) / 0.80)
		return _clip(clips, "idle", 0.0)
	elif animation == "defeat":
		var t := 2.0 if reduce_motion else seconds
		match str(gear.get("defeat", "")):
			"kneel":
				return _clip(clips, "crouch", smoothstep(0.0, 0.65, t), 0.065)
			"recover":
				if t < 0.52:
					return _clip(clips, "down", t * 1.9)
				if t < 1.5:
					return _clip(clips, "getup", (t - 0.52) / 0.98)
				return _clip(clips, "idle", 0.0)
	elif animation == "idle":
		match str(gear.get("animation", "")):
			"relaxed":
				result.index = maxi(0, (clips.get("idle", []) as Array).size() - 1)
				result.angle = -0.011 + breath * 0.003
				result.shift = Vector2(-1.0, breath * 0.35)
			"traditional":
				result.index = 0
				result.shift = Vector2(0.0, -0.7 + breath * 0.25)
			"aggressive":
				if clips.has("light1"):
					result.anim = "light1"
					result.index = 0
				result.angle = 0.018 + breath * 0.004
				result.shift = Vector2(1.4, 0.6 + breath * 0.4)
			"defensive":
				if clips.has("block"):
					result.anim = "block"
					result.index = 0
				result.shift = Vector2(-0.6, 0.8 + breath * 0.3)
	elif animation == "victory" and clips.has("victory"):
		var id := str(gear.get("victory", ""))
		if id in Gear.VICTORIES:
			return _reward(clips, id, 2.0 if reduce_motion else seconds)
		var count := (clips.victory as Array).size()
		var winner := Catalog.char_of(str(gear.get("victory", "")))
		if not winner.is_empty():
			var mastery := Catalog.victory_pose(winner, seconds, reduce_motion)
			if not mastery.is_empty():
				return mastery
		match str(gear.get("victory", "")):
			"steady":
				return _clip(clips, "idle", 0.0) if reduce_motion or seconds > 1.4 else _clip(clips, "block", 1.0 - seconds / 1.4)
			"encore":
				if not reduce_motion and seconds < 1.1:
					return _clip(clips, "light1" if seconds < 0.55 else "light2", fmod(seconds, 0.55) / 0.55)
				return _clip(clips, "victory", 0.46)
			"confident":
				# The opening salute is held, with a breathing settle. Never run
				# through the final bow that belongs to the other purchased pose.
				result.index = 0
				result.shift = Vector2(0.0, -0.5 + breath * 0.25)
			"bow":
				# All roster result clips progress from salute to formal bow.
				var t := fmod(seconds, 4.2)
				result.index = mini(count - 1, 1 + floori(minf(t, 1.1) / 1.1 * maxi(count - 2, 0)))
				if t > 3.25:
					result.index = maxi(0, count - 1 - floori((t - 3.25) / 0.95 * count))
	return result


## Seekable beats, sampled from the equipped fighter's real painted clips.
## The match holds the final pose. FighterView loops the whole act in previews.
static func _reward(clips: Dictionary, id: String, t: float) -> Dictionary:
	match id:
		"rivalry_resolved":
			if t < 0.62:
				return _clip(clips, "block", 1.0 - smoothstep(0.25, 0.62, t))
			if t < 1.08:
				return _clip(clips, "idle", smoothstep(0.62, 1.08, t))
			return _clip(clips, "victory", 0.33, 0.064)
		"passing_torch":
			if t < 0.6:
				return _clip(clips, "crouch", 1.0 - smoothstep(0.23, 0.6, t))
			if t < 1.2:
				return _clip(clips, "block", smoothstep(0.6, 1.2, t))
			return _clip(clips, "victory", 0.33 * (1.0 - smoothstep(1.35, 1.86, t)))
		"grandmaster_slayer":
			if t < 0.31:
				return _clip(clips, "block", 1.0 - t / 0.31)
			if t < 0.92:
				return _clip(clips, "light2", (t - 0.31) / 0.61)
			return _clip(clips, "victory", 0.0 if t < 1.19 else 0.33)
		"brothers_in_arms":
			# A shared count, a fist extended toward a teammate and a bow.
			if t < 0.28:
				return _clip(clips, "idle", 0.0)
			if t < 1.05:
				return _clip(clips, "light1", 0.48 * smoothstep(0.28, 0.49, t) + 0.51 * smoothstep(0.83, 1.05, t))
			return _clip(clips, "victory", 0.0)
		"og":
			if t < 0.42:
				return _clip(clips, "block", 1.0 - t / 0.42)
			return _clip(clips, "victory", minf(0.47, (t - 0.42) * 0.83))
		"legend":
			if t < 0.86:
				return _clip(clips, "light1" if t < 0.43 else "light2", fmod(t, 0.43) / 0.43)
			if t < 1.21:
				return _clip(clips, "block", 1.0 - (t - 0.86) / 0.35)
			return _clip(clips, "victory", minf(1.0, (t - 1.21) * 1.6))
		"obsidian":
			if t < 0.45:
				return _clip(clips, "crouch", 0.95)
			if t < 1.0:
				return _clip(clips, "block", 1.0 - (t - 0.45) / 0.55)
	return _clip(clips, "victory", 0.0)
