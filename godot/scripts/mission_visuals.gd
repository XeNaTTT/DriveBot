extends Node3D
var marker:=Node3D.new()
var chime:=AudioStreamPlayer.new()
var particles:=CPUParticles3D.new()
var gold:=StandardMaterial3D.new()
var painted:=false

func _ready():
	add_child(marker)
	add_child(chime)
	var wave:=AudioStreamWAV.new()
	wave.mix_rate=22050
	wave.format=AudioStreamWAV.FORMAT_8_BITS
	var bytes:=PackedByteArray()
	for i in 3300:
		bytes.append(int(45*sin(TAU*880*i/22050.0)*(1-i/3300.0)) & 255)
	wave.data=bytes
	chime.stream=wave
	add_child(particles)
	particles.emitting=false
	particles.one_shot=true
	particles.amount=22
	particles.lifetime=0.6
	particles.initial_velocity_min=3
	particles.initial_velocity_max=6
	particles.direction=Vector3.UP
	particles.spread=75
	var spark:=BoxMesh.new()
	spark.size=Vector3.ONE*0.14
	spark.material=paint(Color.GOLD)
	particles.mesh=spark

func paint(color:Color) -> StandardMaterial3D:
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=color
	mat.emission_enabled=true
	mat.emission=color*0.18
	return mat

func sunset(car:Node3D):
	if painted:return
	painted=true
	gold=paint(Color("ffab30"))
	gold.metallic=0.6
	for mesh in car.get_children():
		if mesh is MeshInstance3D: mesh.material_override=gold
	for side in [-1,1]:
		car.trim(Vector3(0.06,0.22,4.4),Vector3(side*1.22,0.3,0),Color.GOLD)

func burst(pos:Vector3):
	particles.position=pos+Vector3.UP*2
	particles.restart()
	particles.emitting=true
	chime.play()

func piece(mesh:PrimitiveMesh,pos:Vector3,color:Color):
	var body:=MeshInstance3D.new()
	body.mesh=mesh
	body.material_override=paint(color)
	body.position=pos
	marker.add_child(body)

func block(size:Vector3,pos:Vector3,color:Color):
	var box:=BoxMesh.new()
	box.size=size
	piece(box,pos,color)

func show_target(step:Dictionary):
	for child in marker.get_children(): child.queue_free()
	marker.position=Vector3(step.pos.x,0,step.pos.y)
	marker.show()
	var ring:=TorusMesh.new()
	ring.outer_radius=1.65 if step.kind in ["park","cone","precision"] else 2.5
	ring.inner_radius=ring.outer_radius-0.18
	piece(ring,Vector3.UP*0.15,Color.GOLD)
	match step.kind:
		"box","case","drop":
			block(Vector3(1.6,1.1,0.85),Vector3.UP,Color("d68138"))
			block(Vector3(0.35,1.24,0.94),Vector3.UP,Color.RED if step.kind=="case" else Color.GOLD)
		"cone":
			for side in [-3,3]:
				var cone:=CylinderMesh.new()
				cone.top_radius=0.08
				cone.bottom_radius=0.45
				cone.height=1.5
				piece(cone,Vector3(side,0.75,0),Color.ORANGE_RED)
		"medal","clue":
			var medal:=SphereMesh.new()
			piece(medal,Vector3.UP*1.6,Color.GOLD)
		_:
			block(Vector3(0.13,4,0.13),Vector3.UP*2,Color("68b2b5"))
	var pointer:=CylinderMesh.new()
	pointer.top_radius=0.7
	pointer.bottom_radius=0
	pointer.height=1.1
	piece(pointer,Vector3.UP*4.5,Color.GOLD)
