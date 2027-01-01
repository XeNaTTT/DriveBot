extends Node3D

# Coordinates relative to the right shoulder of SunsetDriver.
const CONTACT := 0.21
const DURATION := 0.54
var time := DURATION
var torso: Node3D
var arm: Node3D
var guard_arm: Node3D
var ribbon := MeshInstance3D.new()
var strip := ImmediateMesh.new()
var samples: Array[Vector3] = []

func attach_to(upper: Node3D, right: Node3D, left: Node3D) -> void:
	torso = upper
	arm = right
	guard_arm = left
	right.add_child(self)
	position = Vector3(-0.035,-0.56,0.10)
	rotation.x = -0.38
	_part(Vector3(0.06,0.24,0.055),Vector3.ZERO,Color("3c2923"))
	for y in [-0.105,0.088]:
		_part(Vector3(0.068,0.026,0.063),Vector3(0,y,0),Color("cd9b55"))
	_part(Vector3(0.075,0.036,0.19),Vector3(0,-0.13,0),Color("edbf79"))
	# Two bevels meet at a spine and taper to the point.
	var blade := SurfaceTool.new()
	blade.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1,1]:
		var ridge := Vector3(0.018*side,-0.14,0.008)
		var tip := Vector3(0,-0.62,0.045)
		for edge in [-1,1]:
			var a := Vector3(0,-0.14,0.062*edge)
			var b := Vector3(0,-0.45,0.062*edge)
			blade.set_color(Color("eef6f8") if edge<0 else Color("92acb9"))
			for p in [a,b,ridge,ridge,b,tip]: blade.add_vertex(p)
	blade.generate_normals()
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	steel.metallic = 0.42
	steel.roughness = 0.22
	var knife := MeshInstance3D.new()
	knife.mesh = blade.commit()
	knife.material_override = steel
	add_child(knife)
	add_child(ribbon)
	ribbon.top_level = true
	ribbon.global_transform = Transform3D.IDENTITY
	ribbon.mesh = strip
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sheen := StandardMaterial3D.new()
	sheen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sheen.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sheen.vertex_color_use_as_albedo = true
	sheen.cull_mode = BaseMaterial3D.CULL_DISABLED
	ribbon.material_override = sheen

func _part(size: Vector3, offset: Vector3, color: Color) -> void:
	var model := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	model.mesh = box
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	model.material_override = paint
	model.position = offset
	add_child(model)

func reset() -> void:
	time = DURATION
	samples.clear()
	strip.clear_surfaces()
	torso.rotation = Vector3.ZERO
	arm.rotation = Vector3.ZERO
	guard_arm.rotation = Vector3.ZERO

func start() -> void:
	time = 0

# Called after the walk cycle so that feet keep moving under the swing.
func advance(dt: float) -> bool:
	if time>=DURATION: return false
	var before := time
	time += dt
	var contact := before<CONTACT and time>=CONTACT
	if time>=DURATION:
		reset()
		return contact
	var lift := smoothstep(0,0.135,time)
	var cut := smoothstep(0.135,0.29,time)
	var weight := 1.0-smoothstep(0.29,DURATION,time)
	var pose := lift*weight
	torso.rotation.y = (-0.38+cut*0.84)*pose
	torso.rotation.x = 0.14*pose
	arm.rotation = arm.rotation.lerp(Vector3(-1.85+cut*0.95,-0.85+cut*1.78,-0.12),pose)
	guard_arm.rotation = guard_arm.rotation.lerp(Vector3(-0.8,0.22,0.28),pose)
	if time>=0.13 and time<=0.30:
		samples.append(to_global(Vector3(0,-0.62,0.045)))
		samples.append(to_global(Vector3(0,-0.25,0.015)))
	elif samples.size()>=2:
		samples.pop_front()
		samples.pop_front()
	if samples.size()>12:
		samples.pop_front()
		samples.pop_front()
	strip.clear_surfaces()
	if samples.size()>=4:
		strip.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in samples.size():
			strip.surface_set_color(Color(0.93,0.97,1.0,0.5*i/samples.size() if i%2==0 else 0.0))
			strip.surface_add_vertex(samples[i])
		strip.surface_end()
	return contact
