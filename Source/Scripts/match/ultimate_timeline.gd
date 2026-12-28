extends RefCounted
## Shared, seekable choreography. All ages are 60 Hz simulation ticks. No timers,
## animation players or side effects: prediction can revisit any point safely.

const Sim = preload("res://Scripts/sim/match_sim.gd")
const NEW_FIGHTERS := ["nolan", "mason", "owen", "jonathan"]
const LEGACY := ["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
# End of the locked portion. For sustained fields the preview cycles only
# the opening and a short sample of the unlocked state.
const SHOWCASE := {"kyle": 44, "kaden": 80, "isaiah": 60, "noel": 47, "gavin": 68, "logan": 66,
	"nolan": 56, "mason": 62, "owen": 150, "jonathan": 100, "jovanni": 132,
	"natalie": 168, "annemarie": 168, "younggeorge": 150, "mastergeorge": 150}
const NOLAN_PULSE := Sim.SLUR_PULSE
const MASON_RELEASE := 30
const OWEN_THROW := Sim.TOUCHDOWN_THROW
const FOOTBALL_SHOW := 67
const FOOTBALL_DROP := 96
const FOOTBALL_IMPACT := Sim.TOUCHDOWN_IMPACT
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
		"jovanni":
			if age < 18:
				anim = "crouch" if age >= 11 else "idle"
				lean = 0.07 * smoothstep(2, 17, age)
			elif age < 78:
				var beat := fmod(age - 18, 12.0)
				anim = "light1" if int((age - 18) / 12) % 2 == 0 else "light2"
				frame = 0 if beat < 6 else (1 if beat <= 9 else 2)
				lean = 0.13 * (1.0 - smoothstep(4, 10, beat))
				shift.x = 6 * sin(PI * beat / 12)
			elif age < 112:
				anim = "light3"
				frame = 0 if age < 84 else (1 if age < 90 else mini(5, 2 + floori((age - 90) / 6)))
				lean = -0.075 + 0.145 * smoothstep(84, 91, age)
			else:
				anim = "land" if age < 120 else "idle"
				frame = 1
		"natalie":
			if age < 30 or age >= 146:
				anim = "block"
				frame = 1 if age >= 9 and age < 158 else 0
			elif age < 96:
				var beat := fmod(age - 30, 22.0)
				anim = "light2" if age >= 52 and age < 74 else "light1"
				frame = 0 if beat < 5 else (1 if beat < 11 else 2)
				shift.x = sin(beat / 22.0 * PI) * 5
				lean = 0.045 * sin(beat / 11.0 * PI)
			else:
				anim = "heavy_side"
				frame = 0 if age < 112 else (1 if age < 120 else mini(4, 2 + floori((age - 120) / 8)))
				# Natalie's own centreline palm extends both arms into the shaft.
				preferred = "special_n"
				custom_frame = frame
				lean = 0.075 * sin(PI * clampf((age - 112) / 24, 0, 1))
		"annemarie":
			if age < 24 or age >= 137:
				anim = "block"
				frame = 1 if age >= 10 and age < 149 else 0
			elif age < 106:
				var beat := fposmod(age - 30, 14.0)
				anim = "light1" if floori((age - 30) / 14) % 2 == 0 else "light2"
				frame = 1 if beat < 5 else (2 if beat < 10 else 0)
				lean = 0.055 * cos((age - 30) * PI / 14)
				shift.x = 3.5 * sin((age - 30) * PI / 14)
			else:
				anim = "light_up"
				frame = 0 if age < 114 else mini(3, 1 + int((age - 114) / 7))
				shift.y = -3.0 * sin((age - 106) * PI / 31)
		"younggeorge":
			if age < 16:
				anim = "block"
				frame = int(age >= 6)
			elif age < 52:
				var beat := fmod(age - 16, 8.0)
				anim = "light1" if floori((age - 16) / 8) % 2 == 0 else "light2"
				frame = 0 if beat < 3 else (1 if beat <= 5 else 2)
				shift.x = 5.5 * sin(PI * beat / 8)
			elif age < 90:
				var beat := fmod(age - 52, 12.0)
				anim = "light_side" if age < 76 else "light3"
				frame = (0 if beat < 5 else (1 if beat < 9 else 2)) if age < 76 else mini(5, int((age - 76) / 2.8))
				lean = -0.076 * sin(beat * PI / 12)
			elif age < 120:
				anim = "heavy_side"
				frame = 0 if age < 93 else (1 if age < 96 else mini(4, 2 + floori((age - 96) / 7)))
				# The counter drawing has the wrist and shoulder on the cane's arc.
				preferred = "special_d"
				custom_frame = 0 if age < 92 else (2 if age < 96 else mini(5, 3 + floori((age - 96) / 7)))
				shift.x = 7 * smoothstep(90, 96, age) * (1.0 - smoothstep(101, 115, age))
				lean = shift.x * 0.013
			else:
				frame = 1
		"mastergeorge":
			# Keep the feet quiet through the plant and through the wave.
			# The only attack is the open-hand extension on tick 60.
			if age < 54:
				frame = 1 if age < 15 else 0
				var plant := smoothstep(13, 22, age) * (1.0 - smoothstep(23, 36, age))
				shift.y = 2.2 * plant
				lean = 0.023 * plant
			elif age < 92:
				anim = "light1"
				frame = 0 if age < 60 else (1 if age < 76 else 2)
				preferred = "special_n"
				custom_frame = 1 if age < 60 else (2 if age < 72 else (3 if age < 76 else 4))
				lean = 0.026 * smoothstep(55, 60, age) * (1.0 - smoothstep(76, 90, age))
			else:
				frame = 1 if age < 112 else 0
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
		"kaden":
			# Compress into the takeoff, hold fists overhead, then drive down.
			# The pose is anchored to the same launch and impact ticks as the marker.
			if age < 12:
				anim = "crouch" if age < 10 else "jump"
				frame = 1 if age >= 5 and age < 10 else 0
				var coil := smoothstep(0, 8, age) * (1.0 - smoothstep(9, 12, age))
				lean = 0.097 * coil
				shift.y = 4.0 * coil
			elif age < 34:
				anim = "jump"
				frame = 1 if age < 22 else 2
				lean = -0.064 * (1.0 - smoothstep(16, 33, age))
			else:
				anim = "special_d"
				if age < 44:
					shift.y = -3 * sin(PI * (age - 34) / 10)
				elif age < Sim.HEAVENFALL_LAND:
					frame = 1 if age < 47 else 2
					lean = 0.14 * smoothstep(44, 50, age) * (1.0 - smoothstep(54, 56, age))
				else:
					frame = 3 if age < 68 else (4 if age < 75 else 5)
					shift.y = 5 * (1.0 - smoothstep(56, 64, age))
		"owen":
			if age < Sim.TOUCHDOWN_START:
				anim = "crouch"
				preferred = "ult_tackle"
				custom_frame = 0 if age < 12 else 1
				lean = 0.085 * smoothstep(0, Sim.TOUCHDOWN_START, age)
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
			elif age < Sim.TOUCHDOWN_LAST + 1:
				anim = "run"
				frame = floori((age - Sim.TOUCHDOWN_START) / 3) % 6
				preferred = "ult_tackle"
				custom_frame = 2 + floori((age - Sim.TOUCHDOWN_START) / 4) % 4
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
