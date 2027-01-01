extends Node3D
const State = preload("res://scripts/state.gd")
const GAS = preload("res://data/sunset_gas.glb")
const HOTEL = preload("res://data/ocean_breeze_hotel.glb")
const CUSTOMS = preload("res://data/rally_customs.glb")
const Miami = preload("res://scripts/miami.gd")
var style := Miami.new()
var foliage: ArrayMesh
var pavements := []
var materials := {}
var batches := {}
var finishes := preload("res://scripts/room_materials.gd").new()

func _init() -> void:
	add_child(style)

func paint(color: Color, glow := false) -> StandardMaterial3D:
	var key := color.to_html()+str(glow)
	if not materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.63
		if glow:
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = 0.18
		materials[key] = m
		if color in [Color("383749"), Color("363449")] and not glow: pavements.append(m)
	return materials[key]

func box(pos: Vector3, size: Vector3, color: Color, solid := false, angle := 0.0, glow := false) -> Node3D:
	return oriented_box(pos,size,color,Basis(Vector3.RIGHT,angle),solid,glow)

func oriented_box(pos: Vector3, size: Vector3, color: Color, basis3: Basis, solid := false, glow := false) -> Node3D:
	return material_box(pos,size,paint(color,glow),basis3,solid)

func material_box(pos: Vector3, size: Vector3, mat: Material, basis3 := Basis.IDENTITY, solid := false) -> Node3D:
	if not batches.has(mat): batches[mat] = []
	batches[mat].append(Transform3D(basis3.scaled_local(size),pos))
	if solid: return collider(pos,size,basis3)
	return null

func collider(pos: Vector3, size: Vector3, basis3 := Basis.IDENTITY) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.transform = Transform3D(basis3,pos)
	var shape := CollisionShape3D.new()
	var hull := BoxShape3D.new()
	hull.size = size
	shape.shape = hull
	body.add_child(shape)
	add_child(body)
	return body

func finish_batches() -> void:
	for mat in batches:
		var inst := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = QuadMesh.new() if mat.get_meta("spine",false) else BoxMesh.new()
		mm.instance_count = batches[mat].size()
		for i in mm.instance_count: mm.set_instance_transform(i,batches[mat][i])
		inst.multimesh = mm
		if mat in pavements and style.road.shader:
			inst.material_override = style.road
			inst.layers = Miami.FLOOR_LAYER
		else:
			inst.material_override = mat
		add_child(inst)
	batches.clear()

func palm(pos: Vector3, height: float) -> void:
	var trunk := MeshInstance3D.new()
	var stem := CylinderMesh.new()
	stem.radial_segments = 24
	stem.rings = 8
	stem.height = height
	stem.bottom_radius = 0.34
	stem.top_radius = 0.17
	trunk.mesh = stem
	trunk.material_override = paint(Color("816349"))
	trunk.position = pos+Vector3.UP*height/2
	add_child(trunk)
	collider(trunk.position,Vector3(0.5,height,0.5))
	if not foliage:
		var leaves := SurfaceTool.new()
		leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 16:
			var axis := Vector3.RIGHT.rotated(Vector3.UP,i*2.4)
			var side := axis.cross(Vector3.UP)
			var last := Vector3.ZERO
			for j in range(1,19):
				var t := j/18.0
				var next := axis*(3.7+sin(i))*t + Vector3.UP*(sin(t*PI)*1.12+t*(cos(i)*1.25-0.7))
				var width := pow(sin(t*PI),0.65)*0.55
				for signum in [-1,1]:
					var tip: Vector3 = side*signum*width + axis*width*0.52 - Vector3.UP*width*0.42
					for v in [last,last+tip,next,last+tip,next+tip*0.85,next]:
						leaves.set_color(Color("78974a") if signum==1 else Color("365c38"))
						leaves.add_vertex(v)
				last = next
		leaves.generate_normals()
		foliage = leaves.commit()
	var crown := MeshInstance3D.new()
	crown.mesh = foliage
	crown.rotation.y = height*3
	var m := paint(Color("fffaf1"))
	m.vertex_color_use_as_albedo = true
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	crown.material_override = m
	crown.position = pos+Vector3.UP*height
	add_child(crown)

# Painted side-wall bands and a raised, two-sided hotel blade.
func motel(bounds: AABB, side: float) -> void:
	var face := bounds.get_center()
	face.z = bounds.position.z-0.09
	var ink := Color("264952")
	var stripes := [Color("ead2ad"), Color("d19479"), Color("b75645"), Color("406b73")]
	for i in 4:
		box(face+Vector3.UP*(i-2)*0.55, Vector3(bounds.size.x,0.56,0.11),stripes[i])
	var blade := face+Vector3(-side*bounds.size.x*0.27,0.0,-0.25)
	box(blade,Vector3(2.28,9.3,0.39),ink)
	for edge in [-1,1]:
		box(blade+Vector3(edge*1.03,0,-0.2),Vector3(0.085,9.15,0.12),Color("dab381"),false,0,true)
	for j in 5:
		var letter := Label3D.new()
		letter.text = "HOTEL"[j]
		letter.position = blade+Vector3(0,3.38-j*1.69,-0.23)
		letter.rotation.y = PI
		letter.font_size = 92
		letter.pixel_size = 0.019
		letter.modulate = Color("fff0d6")
		letter.outline_size = 4
		add_child(letter)

func landmark(scene: PackedScene, pos: Vector3, angle: float, factor: float) -> void:
	var model := scene.instantiate() as Node3D
	model.position = pos
	model.rotation.y = angle
	model.scale = Vector3.ONE*factor
	add_child(model)
	for part in model.find_children("*","MeshInstance3D",true,false):
		if "shell" in part.name or "pump" in part.name or "canopy_roof" in part.name:
			var bounds: AABB = part.global_transform * part.get_aabb()
			collider(bounds.get_center(),bounds.size.max(Vector3.ONE*0.1))
			if scene==HOTEL and "shell" in part.name and bounds.size.y>9:
				motel(bounds,signf(pos.x))
		if "shell" in part.name:
			part.material_override = paint(Color("c6b496") if pos.z>0 else Color("b89080"))
		elif "neon" in part.name or "trim" in part.name or "sign" in part.name:
			part.material_override = paint(Color("286574"))
		elif "window" in part.name or "display" in part.name or "garage_door" in part.name:
			part.material_override = paint(Color("304851"))
		elif "canopy" in part.name:
			part.material_override = paint(Color("96362c"))
		elif "marker" in part.name or "interaction" in part.name:
			part.material_override = paint(Color("ae855c"))

# Batched sidewalk furniture stays outside the drive lane and hotel entrances.
func terrace(side:int,z:int):
	var canvas:=Color("97332b")
	var ivory:=Color("f1e4ce")
	var frame:=Color("354348")
	for end in [-1,1]:
		var station:=Vector3(14.9*side,0,z+end*4.2)
		oriented_box(station+Vector3.UP*3.1,Vector3(3.8,0.12,5.5),canvas,Basis(Vector3.BACK,side*0.18))
		box(station+Vector3(-1.85*side,2.61,0),Vector3(0.13,0.34,5.5),canvas)
		box(station+Vector3(-1.85*side,2.46,0),Vector3(0.15,0.055,5.5),ivory)
		for offset in [-1.4,1.4]:
			var table:=station+Vector3(-0.75*side,0,offset)
			box(table+Vector3.UP*0.52,Vector3(0.09,0.98,0.09),frame)
			box(table+Vector3.UP*1.03,Vector3(1.05,0.08,1.05),ivory)
			for seat in [-1,1]:
				var chair:=table+Vector3(0,0,seat*0.91)
				box(chair+Vector3.UP*0.61,Vector3(0.55,0.11,0.52),frame)
				box(chair+Vector3(0,0.65,seat*0.24),Vector3(0.55,1.1,0.07),frame)
				box(chair+Vector3(0,0.35,-seat*0.22),Vector3(0.5,0.48,0.07),frame)

# Open-front metal street phone, facing the boulevard.
func payphone(side:int,z:float):
	var base:=Vector3(11.8*side,0.08,z)
	var frame:=Basis(Vector3.UP,-side*PI/2)
	var enamel:=Color("225263")
	var steel:=Color("7c8788")
	var ink:=Color("172023")
	var ivory:=Color("e0d4b8")
	paint(steel).metallic=0.36
	paint(steel).roughness=0.48
	var pieces:=[
		[Vector3(0,0.04,0),Vector3(0.94,0.08,0.78),ink],
		[Vector3(0,0.48,-0.05),Vector3(0.5,0.88,0.42),steel],
		[Vector3(0,0.44,0.17),Vector3(0.41,0.6,0.02),ink],
		[Vector3(0,0.9,0),Vector3(1,0.08,0.81),steel],
		[Vector3(0,1.49,-0.33),Vector3(1,1.12,0.1),ink],
		[Vector3(0,2.07,0),Vector3(1,0.1,0.81),steel],
		[Vector3(0,1.94,0.36),Vector3(0.88,0.16,0.07),enamel],
		[Vector3(0,1.43,-0.16),Vector3(0.75,0.91,0.28),steel],
		[Vector3(0,1.73,0),Vector3(0.73,0.22,0.05),enamel],
		[Vector3(0.13,1.38,0),Vector3(0.33,0.41,0.05),ink],
		[Vector3(0.13,1.09,0),Vector3(0.23,0.05,0.06),ink],
		[Vector3(-0.2,1.45,0.12),Vector3(0.11,0.57,0.12),ink],
		[Vector3(-0.2,1.06,0.12),Vector3(0.025,0.21,0.025),ink],
		[Vector3(-0.13,0.96,0.12),Vector3(0.16,0.025,0.025),ink],
		[Vector3(-0.06,1.02,0.12),Vector3(0.025,0.13,0.025),ink],
		[Vector3(-0.06,1.08,0.06),Vector3(0.025,0.025,0.13),ink],
		[Vector3(0.11,1.76,0.028),Vector3(0.35,0.017,0.01),ivory],
		[Vector3(0.08,1.7,0.028),Vector3(0.29,0.017,0.01),ivory]
	]
	for edge in [-1,1]:
		pieces.append([Vector3(edge*0.41,1.48,0),Vector3(0.022,1,0.64),ink])
		pieces.append([Vector3(edge*0.46,1.48,0),Vector3(0.08,1.1,0.78),steel])
		pieces.append([Vector3(-0.2,1.45+edge*0.27,0.09),Vector3(0.21,0.16,0.22),ink])
	for row in 4:
		for col in 3:
			pieces.append([Vector3(0.04+col*0.09,1.51-row*0.09,0.04),Vector3(0.063,0.054,0.04),ivory])
	for piece in pieces: oriented_box(base+frame*piece[0],piece[1],piece[2],frame)
	collider(base+Vector3.UP*1.05,Vector3(1,2.1,0.8),frame)
	var sign:=Label3D.new()
	sign.text="TELEFON"
	sign.position=base+frame*Vector3(0,1.94,0.401)
	sign.basis=frame
	sign.pixel_size=0.004
	sign.modulate=ivory
	sign.outline_size=0
	add_child(sign)

func load_world(data: Dictionary, scan = null) -> bool:
	if not State.world(data): return false
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("5731a0")
	sky.sky_horizon_color = Color("ff9c88")
	sky.sky_curve = 0.18
	sky.ground_horizon_color = Color("ff92a7")
	sky.sun_angle_max = 12
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d7c6ff")
	env.ambient_light_energy = 0.36
	env.tonemap_exposure = 0.78
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color("c4d8e6")
	env.fog_density = 0.0016
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-13,15,0)
	sun.light_color = Color("ffbd85")
	sun.light_energy = 0.95
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 43
	add_child(sun)
	style.setup(env,sun,scan != null and scan.living_room)
	if scan and scan.active():
		if scan.living_room or scan.apartment!=null:
			env.fog_enabled = false
			env.ambient_light_color = Color("fff3e7")
			env.ambient_light_energy = 0.31 if scan.living_room else 0.64
			env.ambient_light_sky_contribution = 0.0
			env.tonemap_exposure = 0.95
			sun.rotation_degrees = Vector3(-30, 103, 0)
			sun.light_color = Color("fff2d6")
			sun.light_energy = 0.28
			sun.directional_shadow_max_distance = 185
		scan.build(self)
		return true
	for chunk in data.chunks:
		for surface in chunk.surfaces:
			box(State.point(surface.center),State.point(surface.size),Color("383749"),true)
		for obstacle in chunk.obstacles:
			var crate := RigidBody3D.new()
			crate.mass = 45
			crate.position = State.point(obstacle.center)
			var shape := CollisionShape3D.new()
			var hull := BoxShape3D.new()
			hull.size = State.point(obstacle.size)
			shape.shape = hull
			crate.add_child(shape)
			var visual := MeshInstance3D.new()
			var cube := BoxMesh.new()
			cube.size = hull.size
			visual.mesh = cube
			visual.material_override = paint(Color("fc7550"))
			crate.add_child(visual)
			add_child(crate)
	box(Vector3(0,-1.3,0),Vector3(700,1,700),Color("148491"))
	# Offshore silhouettes stay outside the driveable area and share the same batches.
	for i in range(-12,13):
		var h := 10.0+absf(sin(i*12.7))*29
		var pos := Vector3(i*9,h/2,120+cos(i)*12)
		box(pos,Vector3(8,h,10),[Color("d5bda8"),Color("e5d6bd"),Color("a1bbb8")][absi(i)%3])
		box(pos+Vector3.UP*(h/2+0.65),Vector3(5,1.3,7),Color("7c8987"))
		for j in 4:
			box(pos+Vector3(0,h/2-2-j*2,-5.1),Vector3(6,0.3,0.1),Color("44626e"),false,0,true)
	for side in [-1,1]:
		box(Vector3(43.6*side,0.45,0),Vector3(0.6,0.9,116),Color("f7cfa7"),true)
		box(Vector3(0,0.45,57.6*side),Vector3(88,0.9,0.6),Color("f7cfa7"),true)
		payphone(side,-21.5*side)
		# Scored paving and a shallow sandstone curb between road and palm row.
		box(Vector3(12.1*side,0.036,0),Vector3(4.0,0.072,115),Color("aa7669"))
		box(Vector3(10.08*side,0.043,0),Vector3(0.20,0.086,115),Color("d8cbb5"))
		for j in range(-57,58,3):
			box(Vector3(12.18*side,0.073,j),Vector3(3.88,0.006,0.033),Color("71514a"))
		for j in range(-48,49,6):
			box(Vector3(7.5*side,0.01,j),Vector3(0.14,0.02,3),Color("ede3c5"))
		for j in range(-36,37,18):
			palm(Vector3(11*side,0,j),7+sin(j))
			palm(Vector3(39*side,0,j),8+cos(j))
		for j in [-30,0,30]:
			var scene := HOTEL if j!=0 else (GAS if side==1 else CUSTOMS)
			landmark(scene,Vector3(side*23,0,j),-side*PI/2,135)
			if scene==HOTEL:
				terrace(side,j)
				for story in 5:
					var height := 4.5+story*3.1
					box(Vector3(16.8*side,height,j),Vector3(0.5,1.8,12),Color("3d5962"))
					box(Vector3(16.5*side,height-1,j),Vector3(0.55,0.16,12.5),Color("f2e4cf"),false,0,true)
			box(Vector3(23*side,0.06,j),Vector3(18,0.12,19),Color("a67568"))
			box(Vector3(14*side,0.14,j),Vector3(0.16,0.05,19),Color("e9d8bd"),false,0,true)
	# Street-facing stores in the gaps between the hotels and service stations.
	var lots := [Vector2(-18,-15),Vector2(18,-15),Vector2(-18,15),Vector2(18,15),Vector2(-18,-48)]
	for i in lots.size():
		var p: Vector2 = lots[i]
		preload("res://scripts/ar_models.gd").building(self,"Shop"+str(i),Vector3(p.x,0,p.y),8.6,-signf(p.x)*PI/2)
	box(Vector3(0,0.79,11),Vector3(6,0.24,10),Color("aa6149"),true,-0.18)
	for x in [-2.7,2.7]:
		box(Vector3(x,0.93,11),Vector3(0.2,0.04,10),Color("ffe1a3"),false,-0.18,true)
	finish_batches()
	return true
