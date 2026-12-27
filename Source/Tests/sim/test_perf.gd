extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## Step cost with two and four active fighters. The contract allows 0.25 ms with two.
## Wall-clock time includes moments when the system runs something else, so the result is judged by the median of
## 40 blocks of 300 ticks. The plain mean is printed next to it.

const BLOCKS := 40
const BLOCK := 300


func run() -> void:
	for chars: Array in [["kyle", "kaden"], ["kyle", "kaden", "noel", "kyle"]]:
		var sim := make(chars, {"mode": "training"})
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var ins: Array[PackedInt32Array] = []
		for t in BLOCKS * BLOCK:
			if t % 7 == 0:
				var row := PackedInt32Array()
				for i in 4:
					row.append(rng.randi() & 0x7ff & ~(C.IN_BLOCK if rng.randi() % 4 else 0))
				ins.append(row)
			else:
				ins.append(ins[t - 1])
		var blocks := PackedInt64Array()
		var total := 0
		for k in BLOCKS:
			var t0 := Time.get_ticks_usec()
			for t in range(k * BLOCK, (k + 1) * BLOCK):
				sim.step(ins[t])
			var el := Time.get_ticks_usec() - t0
			total += el
			blocks.append(el)
		blocks.sort()
		var per := 1000.0 * BLOCK
		var median := blocks[BLOCKS / 2] / per
		check(median < (0.25 if chars.size() == 2 else 0.5), "%d fighters: median %.4f ms per step (fastest block %.4f, slowest %.4f, plain average %.4f)" % [
			chars.size(), median, blocks[0] / per, blocks[BLOCKS - 1] / per, total / (per * BLOCKS)])
		var saved := sim.save_state()
		var rb := PackedInt64Array()
		for k in 200:
			var t0 := Time.get_ticks_usec()
			sim.load_state(saved)
			for t in 8:
				sim.step(ins[t])
				sim.save_state()
			rb.append(Time.get_ticks_usec() - t0)
		rb.sort()
		check(rb[100] < 16000, "%d fighters: rollback of 8 ticks takes %.3f ms (median)" % [chars.size(), rb[100] / 1000.0])
