extends Node3D
const VALUE := 50
var age := 0.0
var bundle := Node3D.new()

func _ready() -> void:
	add_child(bundle)
	for i in 3:
		_note(Vector3(1.05,0.077,0.56),i*0.085,Color("3c7855") if i!=1 else Color("b6d59e"))
	_note(Vector3(0.26,0.27,0.58),0.085,Color("f1d9a1"))
	var label := Label3D.new()
	label.text = "$%d" % VALUE
	label.font_size = 52
	label.pixel_size = 0.018
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 1.94
	label.modulate = Color("fff0b3")
	label.outline_size = 10
	add_child(label)

func _note(size: Vector3, y: float, color: Color) -> void:
	var note := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	note.mesh = box
	note.position.y = y
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	note.material_override = mat
	bundle.add_child(note)

func collect(dt: float, player: Vector3, radius: float) -> bool:
	age += dt
	bundle.position.y = 0.82+0.12*sin(age*4)
	bundle.rotation = Vector3(0.28,age*2,0.14)
	var diff := player-position
	return age>0.45 and absf(diff.y)<3 and Vector2(diff.x,diff.z).length()<=radius

static func sparks(parent: Node3D, at: Vector3) -> void:
	var burst := CPUParticles3D.new()
	burst.amount = 14
	burst.lifetime = 0.33
	burst.one_shot = true
	burst.explosiveness = 1
	burst.direction = Vector3.UP
	burst.spread = 78
	burst.initial_velocity_min = 2.4
	burst.initial_velocity_max = 6.4
	burst.gravity = Vector3.DOWN*15
	var spark := BoxMesh.new()
	spark.size = Vector3(0.04,0.16,0.04)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("ffcb73")
	spark.material = mat
	burst.mesh = spark
	burst.position = at
	parent.add_child(burst)
	burst.finished.connect(burst.queue_free)
	burst.emitting = true

# Separate the wheels from the wreck. The debris is visual only, so neither
# the walking character nor the mission route is blocked during collection.
static func break_apart(model: Node3D) -> void:
	for part: Node3D in model.get_children():
		var wheel := part.get_index()>0
		var drift := Vector3(part.position.x,0,part.position.z)*0.82
		var tween := model.create_tween().set_parallel()
		tween.tween_property(part,"rotation:x",TAU if wheel else -0.15,0.75)
		tween.tween_property(part,"position",part.position+drift+Vector3.UP*(1.3 if wheel else 0.24),0.27).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(part,"position",part.position+drift*1.5+Vector3.DOWN*(0.0 if wheel else 0.55),0.39).set_delay(0.27).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_property(part,"scale",Vector3.ONE*0.001,0.34).set_delay(0.66)
	model.create_tween().tween_callback(model.queue_free).set_delay(1.05)
