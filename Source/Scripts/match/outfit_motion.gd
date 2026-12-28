extends RefCounted
## Cosmetic pose selection. Does not write simulation animation/ticks, move data,
## hitboxes, input or fighter state. Each pose uses this fighter's own paintings.

static func select(bank: Dictionary, gear: Dictionary, animation: String, index: int, seconds: float, reduce_motion: bool = false) -> Dictionary:
	var result := {"anim": animation, "index": index, "angle": 0.0, "shift": Vector2.ZERO}
	var clips: Dictionary = bank.get("anims", {})
	var breath := 0.0 if reduce_motion else sin(seconds * 2.0)
	if animation == "idle":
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
		var count := (clips.victory as Array).size()
		match str(gear.get("victory", "")):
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
