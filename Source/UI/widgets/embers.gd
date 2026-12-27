extends CPUParticles2D
## Embers that rise slowly across a whole area. Amount follows the particle setting.

const T := preload("res://UI/theme/ui_theme.gd")


func _init() -> void:
	emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	direction = Vector2(0.35, -1)
	spread = 22.0
	gravity = Vector2(3, -6)
	initial_velocity_min = 14.0
	initial_velocity_max = 58.0
	lifetime = 9.0
	preprocess = 9.0
	scale_amount_min = 1.2
	scale_amount_max = 3.6
	tangential_accel_min = -5.0
	tangential_accel_max = 5.0
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 0.6, 1.0])
	g.colors = PackedColorArray([Color(0.95, 0.42, 0.2, 0.0), Color(0.95, 0.42, 0.2, 0.85), Color(0.75, 0.12, 0.1, 0.55), Color(0.5, 0.05, 0.06, 0.0)])
	color_ramp = g


func fit(area: Vector2, count: int = 70) -> void:
	position = Vector2(area.x * 0.5, area.y * 0.62)
	emission_rect_extents = Vector2(area.x * 0.55, area.y * 0.5)
	var k := 1.0
	if Settings.has_method(&"particle_scale"):
		k = float(Settings.call(&"particle_scale"))
	if T.reduced_motion():
		k *= 0.25
	var want := maxi(1, int(count * k))
	if amount != want:
		amount = want
	emitting = k > 0.01
	visible = emitting
