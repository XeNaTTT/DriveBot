extends CharacterBody3D
var model := Node3D.new()
var impacts := 0
var hull := BoxShape3D.new()
const Models = preload("res://scripts/ar_models.gd")
const NAVY := Color("09101f")
const GLASS := Color("173d52")
var helicopter: Node3D
var rotor: MeshInstance3D
var tail: MeshInstance3D
var lamp: SpotLight3D
var clock := 0.0
var lamps := []

func block(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = BoxMesh.new()
	piece.mesh.size = size
	piece.position = pos
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.metallic = 0.17
	paint.roughness = 0.31
	piece.material_override = paint
	parent.add_child(piece)
	return piece

func build(stars: int) -> void:
	hull.size = Vector3(3.35,2.55,6.18)
	var collider := CollisionShape3D.new()
	collider.shape = hull
	collider.position.y = 0.36
	add_child(collider)
	add_child(model)
	var suv := stars>=3
	var sport := stars==2
	var top := 0.356 if suv else (0.255 if sport else 0.315)
	var shell := Node3D.new()
	model.add_child(shell)
	shell.scale = Vector3.ONE*6
	block(shell,Vector3(0.447,0.183,0.97),Vector3(0,0.035,0),NAVY)
	block(shell,Vector3(0.39,top-0.09,0.69 if suv else 0.54),Vector3(0,top/2+0.035,-0.064),GLASS)
	block(shell,Vector3(0.381,0.037,0.64 if suv else 0.44),Vector3(0,top,-0.076),NAVY if suv else Color.WHITE)
	block(shell,Vector3(0.45,0.086 if suv else 0.045,0.06),Vector3(0,-0.021,0.48),Color.DIM_GRAY)
	block(shell,Vector3(0.22,0.077,0.025),Vector3(0,0.044,0.484),Color.BLACK)
	for side in [-1,1]:
		block(shell,Vector3(0.014,0.154,0.47),Vector3(side*0.224,0.047,-0.02),Color.WHITE)
		block(shell,Vector3(0.018,0.019,0.43),Vector3(side*0.224,0.003,-0.016),Color.ORANGE if sport else Color.TEAL)
		block(shell,Vector3(0.096,0.04,0.021),Vector3(side*0.16,0.07,0.485),Color.WHITE)
		block(shell,Vector3(0.118,0.035,0.027),Vector3(side*0.153,0.054,-0.48),Color.RED)
		var bar := block(shell,Vector3(0.154,0.04,0.07),Vector3(side*0.08,top+0.043,0),Color.BLUE if side<0 else Color.RED)
		bar.material_override.emission = bar.material_override.albedo_color
		bar.material_override.emission_energy_multiplier = 6
		lamps.append(bar)
		for end in [-1,1]:
			var wheel := Models.wheel(suv)
			wheel.position = Vector3(1.38*side,-0.78,end*1.98)
			model.add_child(wheel)

func launch() -> void:
	helicopter = Node3D.new()
	add_child(helicopter)
	helicopter.top_level = true
	var body := Node3D.new()
	helicopter.add_child(body)
	body.scale = Vector3.ONE*150
	block(body,Vector3(0.029,0.024,0.049),Vector3.ZERO,NAVY)
	block(body,Vector3(0.0295,0.015,0.027),Vector3(0,0.003,0.016),GLASS)
	block(body,Vector3(0.031,0.003,0.043),Vector3(0,-0.004,0),Color.WHITE)
	block(body,Vector3(0.006,0.007,0.047),Vector3(0,0.004,-0.038),NAVY)
	block(body,Vector3(0.003,0.017,0.01),Vector3(0,0.01,-0.06),Color.WHITE)
	block(body,Vector3(0.004,0.009,0.004),Vector3(0,0.014,0),Color.GRAY)
	for side in [-1,1]:
		block(body,Vector3(0.002,0.002,0.04),Vector3(side*0.011,-0.018,0),Color.DIM_GRAY)
		for end in [-1,1]:
			block(body,Vector3(0.002,0.009,0.002),Vector3(side*0.011,-0.014,end*0.008),Color.GRAY)
	rotor = block(body,Vector3(0.11,0.001,0.005),Vector3(0,0.019,0),Color.BLACK)
	tail = block(body,Vector3(0.001,0.002,0.021),Vector3(0.004,0.013,-0.06),Color.BLACK)
	lamp = SpotLight3D.new()
	lamp.light_energy = 9
	lamp.spot_range = 54
	lamp.spot_angle = 10
	lamp.position.y = -2
	helicopter.add_child(lamp)

func track(dt: float, point: Vector3, stars: int) -> void:
	clock += dt
	for i in lamps.size(): lamps[i].material_override.emission_enabled = int(clock*8)%2==i
	if stars<3: return
	if not helicopter: launch()
	var offset := Vector3(cos(clock)*14,24,sin(clock)*14)
	helicopter.global_position = point+offset
	helicopter.rotation.y = atan2(-offset.x,-offset.z)
	rotor.rotate_y(dt*35)
	tail.rotate_x(dt*40)
	lamp.look_at(point)

func clear_pose(pose: Transform3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = hull
	query.transform = pose.translated(Vector3.UP*0.36)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func approach(target: Vector3, distance: float, walking: bool, speed: float, dt: float) -> void:
	var gap := distance-(4.25 if walking else 6.85)
	var delta := target-global_position
	delta.y = 0
	if gap<=0 or delta.length()<0.1: return
	var yaw := rotate_toward(rotation.y,atan2(delta.x,delta.z),dt*4.5)
	if clear_pose(Transform3D(Basis(Vector3.UP,yaw),global_position)): rotation.y = yaw
	var push := delta.limit_length(minf(speed*dt,gap))
	var collision := move_and_collide(push)
	if collision:
		var slide := collision.get_remainder().slide(collision.get_normal())
		slide.y = 0
		move_and_collide(slide)
