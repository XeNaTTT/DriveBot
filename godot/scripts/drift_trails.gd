extends Node3D
# Small local emitters follow the rear contact patches without inheriting tire spin.
const COLORS := [Color("cde6ff"),Color("18aaff"),Color("ff710c"),Color("cc36ff")]
var jets: Array[CPUParticles3D] = []
var stage := -1

func _ready() -> void:
	var streak := BoxMesh.new()
	streak.size = Vector3(0.06,0.06,0.38)
	for side in [-1,1]:
		var jet := CPUParticles3D.new()
		jet.emitting = false
		jet.mesh = streak
		jet.amount = 22
		jet.lifetime = 0.21
		jet.direction = Vector3(side*0.42,0.54,-1)
		jet.spread = 32
		jet.gravity = Vector3.DOWN*12
		jet.initial_velocity_min = 3
		jet.initial_velocity_max = 10
		jet.scale_amount_min = 0.45
		jet.scale_amount_max = 1.3
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var paint := StandardMaterial3D.new()
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint.vertex_color_use_as_albedo = true
		jet.material_override = paint
		add_child(jet)
		jets.append(jet)

func update(car, active: bool, level: int) -> void:
	for i in jets.size():
		var jet := jets[i]
		jet.emitting = active
		if not active: continue
		var wheel: VehicleWheel3D = car.wheels[2+i]
		jet.position = wheel.position+Vector3(0,-0.43,-0.18)
		if car.profile=="motorcycle": jet.position.x = -0.15 if i==0 else 0.15
		if stage!=level:
			jet.color = COLORS[level]*1.45
			jet.scale_amount_max = 0.9+level*0.45
	stage = level if active else -1
