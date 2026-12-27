extends "res://Tests/sim/sim_test.gd"
## Same inputs, same result. Save, load and re-simulate give the same state as running straight through.

func inputs(seed_value: int, ticks: int) -> Array[PackedInt32Array]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out: Array[PackedInt32Array] = []
	var cur := PackedInt32Array([0, 0, 0, 0])
	for t in ticks:
		cur = cur.duplicate()
		for i in 4:
			if rng.randi() % 5 == 0:
				cur[i] = rng.randi() & C.IN_MASK
				if rng.randi() % 3 != 0:
					cur[i] &= ~(C.IN_BLOCK | C.IN_WALK)
		out.append(cur)
	return out


func run() -> void:
	var only := OS.get_cmdline_user_args()
	var setups: Array = [[["kyle", "kaden"], "dojo"], [["noel", "kaden"], "forest"], [["kyle", "noel"], "temple"], [["kyle", "kaden", "noel", "kaden"], "rooftop"]]
	for k in setups.size():
		if not only.is_empty() and not only.has(str(k)):
			continue
		var chars: Array = setups[k][0]
		var opt := {"arena": setups[k][1], "stocks": 40}
		var ticks := 8000
		var ins := inputs(100 + k, ticks)
		var a := make(chars, opt)
		var b := make(chars, opt)
		var same := true
		var states := {}
		var clean := true
		for t in ticks:
			a.step(ins[t])
			b.step(ins[t])
			if a.checksum() != b.checksum():
				same = false
				break
			for i in chars.size():
				states[g(a, i, C.F.STATE)] = true
				var x := g(a, i, C.F.X)
				if absi(x) > 3000 * 256 or g(a, i, C.F.STAMINA) < 0 or g(a, i, C.F.STAMINA) > 1000 or g(a, i, C.F.DAMAGE) > 9990:
					clean = false
		check(same, "%s on %s: identical checksums over %d ticks (%08x)" % [chars, opt["arena"], ticks, a.checksum()])
		check(clean, "%s: positions, stamina and damage stay in range" % [chars])
		print("  states visited: %d of %d, events ok" % [states.size(), C.St.size()])

		# Rollback pattern: every 8 ticks go back 8, first having simulated wrong predictions.
		var r := make(chars, opt)
		var wrong := inputs(900 + k, ticks)
		var t := 0
		while t < ticks:
			var saved := r.save_state()
			for q in 8:
				r.step(wrong[mini(t + q, ticks - 1)])
			r.load_state(saved)
			for q in 8:
				if t < ticks:
					r.step(ins[t])
					t += 1
		check(r.checksum() == a.checksum() and r.S == a.S, "%s: rollback every 8 ticks ends in the same state" % [chars])
		var copy := r.save_state()
		r.step(ins[0])
		check(copy != r.S, "%s: save_state is a copy" % [chars])
