extends RefCounted
## Independent 20 ms IMA ADPCM blocks. No decoder state crosses a packet boundary.
## Header: format, step index, little-endian signed predictor. Low nibble first.
const RATE := 16000
const FRAME_MS := 20
const SAMPLES := 320
const BYTES := 164
const FORMAT := 1
const STEPS := [
	7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
	34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143,
	157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544,
	598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707,
	1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871,
	5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635,
	13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
]
const ADJUST := [-1, -1, -1, -1, 2, 4, 6, 8]


## Average the stereo source over each output sample interval, including at 44.1 kHz.
static func downmix(source: PackedVector2Array, gain: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if source.is_empty():
		return out
	out.resize(SAMPLES)
	var ratio := float(source.size()) / SAMPLES
	for i in SAMPLES:
		var first := int(i * ratio)
		var end := mini(source.size(), maxi(first + 1, int((i + 1) * ratio)))
		var sum := 0.0
		for j in range(first, end):
			var frame := source[j]
			sum += frame.x + frame.y
		out[i] = clampf(sum * gain * 0.5 / (end - first), -1.0, 1.0)
	return out


static func level_db(pcm: PackedFloat32Array) -> float:
	var sum := 0.0
	for sample: float in pcm:
		sum += sample * sample
	return linear_to_db(sqrt(sum / SAMPLES)) if sum > 0.0 else -96.0


static func encode(pcm: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	if pcm.size() != SAMPLES:
		return out
	out.resize(BYTES)
	var pred := roundi(pcm[0] * 32767.0)
	var index := 0
	var slope := absi(roundi(pcm[1] * 32767.0) - pred)
	while index < 88 and STEPS[index] < slope:
		index += 1
	out[0] = FORMAT
	out[1] = index
	out.encode_s16(2, pred)
	for i in range(1, SAMPLES):
		var diff := roundi(pcm[i] * 32767.0) - pred
		var step: int = STEPS[index]
		var nibble := 8 if diff < 0 else 0
		diff = absi(diff)
		var delta := step >> 3
		if diff >= step:
			nibble |= 4
			diff -= step
			delta += step
		if diff >= (step >> 1):
			nibble |= 2
			diff -= step >> 1
			delta += step >> 1
		if diff >= (step >> 2):
			nibble |= 1
			delta += step >> 2
		pred = clampi(pred - delta if nibble & 8 else pred + delta, -32768, 32767)
		index = clampi(index + int(ADJUST[nibble & 7]), 0, 88)
		var offset := 4 + ((i - 1) >> 1)
		out[offset] |= nibble << (((i - 1) & 1) * 4)
	return out


static func valid(data: PackedByteArray) -> bool:
	return data.size() == BYTES and data[0] == FORMAT and data[1] <= 88 and data[-1] < 16


static func decode(data: PackedByteArray) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not valid(data):
		return out
	out.resize(SAMPLES)
	var pred := data.decode_s16(2)
	var index := data[1]
	out[0] = Vector2.ONE * (pred / 32768.0)
	for i in range(1, SAMPLES):
		var byte := data[4 + ((i - 1) >> 1)]
		var nibble := (byte >> (((i - 1) & 1) * 4)) & 15
		var step: int = STEPS[index]
		var delta := step >> 3
		if nibble & 4:
			delta += step
		if nibble & 2:
			delta += step >> 1
		if nibble & 1:
			delta += step >> 2
		pred = clampi(pred - delta if nibble & 8 else pred + delta, -32768, 32767)
		index = clampi(index + int(ADJUST[nibble & 7]), 0, 88)
		out[i] = Vector2.ONE * (pred / 32768.0)
	return out
