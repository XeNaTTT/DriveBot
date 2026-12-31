extends CharacterBody3D

var stick:=Vector2.ZERO
var finger:=-1
var pad:=Control.new()
var body:=Node3D.new()
var legs:Array[MeshInstance3D]=[]
var phase:=0.0

func _ready():
	var collider:=CollisionShape3D.new()
	var shape:=CapsuleShape3D.new()
	shape.radius=0.35
	shape.height=1.85
	collider.shape=shape
	collider.position.y=0.93
	add_child(collider)
	floor_snap_length=0.35
	add_child(body)
	part(Vector3(0,1.08,0),Vector3(0.65,0.77,0.42),Color("19dace"))
	part(Vector3(0,1.66,0),Vector3(0.48,0.45,0.46),Color("ffa837"))
	part(Vector3(0,1.68,-0.2),Vector3(0.5,0.18,0.14),Color("181736"))
	for side in [-1,1]:
		legs.append(part(Vector3(side*0.17,0.37,0),Vector3(0.24,0.73,0.31),Color("312748")))
		part(Vector3(side*0.42,1.1,0),Vector3(0.17,0.65,0.24),Color("ffa837"))
	pad.size=Vector2(152,152)
	pad.mouse_filter=Control.MOUSE_FILTER_IGNORE
	pad.draw.connect(draw_pad)
	hide()
	pad.hide()

func part(at:Vector3,dimensions:Vector3,color:Color) -> MeshInstance3D:
	var mesh:=MeshInstance3D.new()
	var box:=BoxMesh.new()
	box.size=dimensions
	var material:=StandardMaterial3D.new()
	material.albedo_color=color
	box.material=material
	mesh.mesh=box
	mesh.position=at
	body.add_child(mesh)
	return mesh

func draw_pad():
	var center:=pad.size/2
	pad.draw_circle(center,74,Color("14142cc9"))
	pad.draw_arc(center,73,0,TAU,64,Color("65ffde"),3,true)
	pad.draw_circle(center+stick*46,26,Color("65ffde"))

func release():
	finger=-1
	stick=Vector2.ZERO
	pad.queue_redraw()

func input(event:InputEvent):
	if event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			if event.index==finger: release()
			return
		if finger!=-1 or not pad.get_global_rect().has_point(event.position): return
		finger=event.index
	elif not event is InputEventScreenDrag: return
	if finger<0 or finger!=event.index: return
	stick=((event.position-pad.get_global_rect().get_center())/46).limit_length()
	if stick.length()<0.12: stick=Vector2.ZERO
	pad.queue_redraw()

func spawn(car:VehicleBody3D,scan) -> bool:
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=get_child(0).shape
	query.exclude=[get_rid()]
	for offset in [Vector3(2.2,0,0),Vector3(-2.2,0,0),Vector3(0,0,-3.9),Vector3(0,0,3.9)]:
		var candidate:Vector3=car.global_transform*offset
		if not scan.cells.is_empty() and not scan.supported(candidate): continue
		var ray:=PhysicsRayQueryParameters3D.create(candidate+Vector3.UP*0.6,candidate-Vector3.UP*2)
		var floor_hit:=get_world_3d().direct_space_state.intersect_ray(ray)
		if floor_hit.is_empty() or floor_hit.normal.y<0.8: continue
		var feet:Vector3=floor_hit.position+Vector3.UP*0.04
		query.transform=Transform3D(Basis.IDENTITY,feet+Vector3.UP*0.93)
		if not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty(): continue
		position=feet
		velocity=Vector3.ZERO
		show()
		pad.show()
		return true
	return false

func walk(dt:float,view:Basis,scan):
	var keys:=Vector2(int(Input.is_key_pressed(KEY_D))-int(Input.is_key_pressed(KEY_A)),int(Input.is_key_pressed(KEY_S))-int(Input.is_key_pressed(KEY_W)))
	var axis:=(stick+keys).limit_length()
	var right:=Vector3(view.x.x,0,view.x.z).normalized()
	var motion:=(right*axis.x+right.cross(Vector3.UP)*axis.y)*4.8
	velocity=motion+Vector3.UP*(velocity.y-18*dt)
	var old:=position
	move_and_slide()
	if (not scan.cells.is_empty() and not scan.supported(position)) or position.y< -1:
		position=old
		velocity=Vector3.ZERO
	if motion.length()>0.01:
		body.rotation.y=atan2(-motion.x,-motion.z)
		phase+=dt*motion.length()*2.5
	legs[0].rotation.x=sin(phase)*axis.length()*0.55
	legs[1].rotation.x=-legs[0].rotation.x
