extends RefCounted
## Shared, seekable choreography. All ages are 60 Hz simulation ticks. No timers,
## animation players or side effects: prediction can revisit any point safely.

const NEW_FIGHTERS := ["nolan", "mason", "owen", "jonathan"]
const NOLAN_PULSE := 30
const MASON_RELEASE := 30
const OWEN_THROW := 66
const FOOTBALL_SHOW := 67
const FOOTBALL_DROP := 96
const FOOTBALL_IMPACT := 112
const JUDGMENT_LOCK := 56
const JUDGMENT_IMPACT := 72
const CENSOR_TICKS := 20
static var _beep: AudioStreamWAV


static func hero_pose(id: String, age: float, stage: int) -> Dictionary:
	if stage <= 0 or age < 0:
		return {}
	var anim := "idle"
	var frame := 0
	var preferred := ""
	var custom_frame := 0
	var lean := 0.0
	var shift := Vector2.ZERO
	match id:
		"nolan":
			if age < 18:
				anim = "block"
				frame = 0 if age < 8 else 1
				preferred = "ult_breath"
				custom_frame = mini(2, floori(age / 6))
				lean = -0.035 * sin(age * PI / 36)
				shift.y = -2.5 * sin(age * PI / 36)
			else:
				anim = "special_n"
				frame = 0 if age < 25 else (1 if age < 30 else (2 if age < 37 else 3))
				preferred = "ult_shout"
				custom_frame = frame
				var shout := smoothstep(24, 30, age) * (1.0 - smoothstep(36, 42, age))
				lean = 0.065 * shout
				shift.x = 5.0 * shout
		"mason":
			anim = "block"
			frame = 0 if age < 7 else 1
			preferred = "ult_prayer"
			custom_frame = 0 if age < 6 else (1 if age < 13 else (2 if age < 24 else 3))
			lean = 0.028 * smoothstep(0, 12, age)
			shift.y = 2.0 * smoothstep(0, 12, age)
		"owen":
			if age < 18:
				anim = "crouch"
				preferred = "ult_tackle"
				custom_frame = 0 if age < 10 else 1
				lean = 0.055 * smoothstep(0, 18, age)
			elif stage == 3 and age < OWEN_THROW - 9:
				anim = "hold"
				preferred = "ult_carry"
				custom_frame = floori(age / 5) % 4
				lean = 0.08
			elif stage == 3 and age <= OWEN_THROW:
				anim = "throw_f"
				frame = clampi(floori((age - 57) / 3), 0, 3)
				preferred = "ult_throw"
				custom_frame = frame
				lean = lerpf(-0.045, 0.09, smoothstep(57, 66, age))
			elif age < 48:
				anim = "run"
				frame = floori((age - 18) / 3) % 6
				preferred = "ult_tackle"
				custom_frame = 2 + floori(age / 4) % 4
				lean = 0.11
			elif age < 67:
				anim = "land"
				frame = 0 if age < 58 else 1
			elif age < FOOTBALL_IMPACT:
				anim = "block"
				frame = 1
			else:
				anim = "land" if age < 126 else "idle"
				frame = 0 if age < 118 else 1
		"jonathan":
			if age < 12:
				anim = "crouch"
				preferred = "ult_axe"
				custom_frame = 0
				shift.y = 3.0 * smoothstep(0, 11, age)
			elif age < 38:
				anim = "jump"
				frame = 1 if age < 23 else 2
				preferred = "ult_axe"
				custom_frame = 1 if age < 24 else 2
			elif age < JUDGMENT_LOCK:
				anim = "air_d"
				frame = 0 if age < 46 else 1
				preferred = "ult_axe"
				custom_frame = 3 if age < 46 else 4
			elif age < JUDGMENT_IMPACT:
				anim = "air_d"
				frame = 2
				preferred = "ult_axe"
				custom_frame = 5
				lean = 0.055 * smoothstep(56, 63, age)
			else:
				anim = "land"
				frame = 0 if age < 84 else 1
				preferred = "ult_axe"
				custom_frame = 6 if age < 84 else 7
		_:
			return {}
	return {"anim": anim, "frame": frame, "lean": lean, "shift": shift,
		"preferred": preferred, "preferred_frame": custom_frame}


## Foot of the football, its dimensions and opacity. Same result on a missed
## tackle; each caller supplies that caster's immutable landing coordinates.
static func football(landing: Vector2, age: float, lane: int = 0) -> Dictionary:
	if age < FOOTBALL_SHOW or age >= 138:
		return {}
	var reveal := smoothstep(FOOTBALL_SHOW, 91, age)
	var drop := clampf((age - FOOTBALL_DROP) / float(FOOTBALL_IMPACT - FOOTBALL_DROP), 0.0, 1.0)
	var fall := drop * drop * drop
	var size := Vector2(298, 174) * lerpf(0.23, 1.0, reveal)
	var height := lerpf(480.0, size.y * 0.46, fall)
	# Duplicate casts get small, stable silhouette offsets during their warning.
	# Their impact always converges on the simulation landing point.
	var offset := (lane % 3 - 1) * 18.0 * (1.0 - fall)
	return {"center": landing + Vector2(offset, -height), "size": size,
		"alpha": smoothstep(FOOTBALL_SHOW, FOOTBALL_SHOW + 5, age) * (1.0 - smoothstep(FOOTBALL_IMPACT, 129, age)),
		"drop": drop, "reveal": reveal, "impact": age >= FOOTBALL_IMPACT}


## A pure censor tone only. Creating this resource does not play audio. Parent
## routes it through the existing SFX bus, gain, pause and mute controls.
static func censor_stream() -> AudioStreamWAV:
	if _beep != null:
		return _beep
	const RATE := 24000
	var samples := RATE * CENSOR_TICKS / 60
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in samples:
		var seconds := float(i) / RATE
		var envelope := minf(1.0, float(i) / 144.0) * minf(1.0, float(samples - 1 - i) / 192.0)
		var value := roundi(sin(seconds * TAU * 1000.0) * envelope * 0.24 * 32767.0)
		data.encode_s16(i * 2, value)
	_beep = AudioStreamWAV.new()
	_beep.format = AudioStreamWAV.FORMAT_16_BITS
	_beep.mix_rate = RATE
	_beep.stereo = false
	_beep.data = data
	return _beep
