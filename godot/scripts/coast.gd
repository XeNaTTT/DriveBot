extends Node3D
const State = preload("res://scripts/state.gd")
const GAS = preload("res://data/sunset_gas.glb")
const HOTEL = preload("res://data/ocean_breeze_hotel.glb")
const CUSTOMS = preload("res://data/rally_customs.glb")
var materials := {}
var batches := {}

func paint(color: Color, glow := false) -> StandardMaterial3D:
	var key := color.to_html()+str(glow)
	if not materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.63
		if glow:
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = 2.8
		materials[key] = m
	return materials[key]

func box(pos: Vector3, size: Vector3, color: Color, solid := false, angle := 0.0, glow := false) -> Node3D:
	var basis3 := Basis(Vector3.RIGHT,angle)
	var mat := paint(color,glow)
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
		mm.mesh = BoxMesh.new()
		mm.instance_count = batches[mat].size()
		for i in mm.instance_count: mm.set_instance_transform(i,batches[mat][i])
		inst.multimesh = mm
		inst.material_override = mat
		add_child(inst)
	batches.clear()

func palm(pos: Vector3, height: float) -> void:
	var trunk := MeshInstance3D.new()
	var stem := CylinderMesh.new()
	stem.radial_segments = 7
	stem.rings = 1
	stem.height = height
	stem.bottom_radius = 0.34
	stem.top_radius = 0.17
	trunk.mesh = stem
	trunk.material_override = paint(Color("884944"))
	trunk.position = pos+Vector3.UP*height/2
	add_child(trunk)
	collider(trunk.position,Vector3(0.5,height,0.5))
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 12:
		var axis := Vector3.RIGHT.rotated(Vector3.UP,i*2.4)
		var side := axis.cross(Vector3.UP)*0.48
		var mid := axis*1.6+Vector3.UP*(0.5+sin(i)*0.6)
		var tip := axis*(3.7+sin(i))+Vector3.UP*(cos(i)*1.25-0.7)
		for v in [Vector3.ZERO,mid+side,mid,mid,mid+side,tip,Vector3.ZERO,mid,mid-side,mid,tip,mid-side]:
			leaves.add_vertex(v)
	leaves.generate_normals()
	var crown := MeshInstance3D.new()
	crown.mesh = leaves.commit()
	var m := paint(Color("138274"))
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	crown.material_override = m
	crown.position = pos+Vector3.UP*height
	add_child(crown)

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
		if "neon" in part.name or "trim" in part.name:
			part.material_override = paint(Color("29ffe2"),true)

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
	env.fog_light_color = Color("f991aa")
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
	if scan and scan.active():
		if scan.living_room:
			env.fog_enabled = false
			env.ambient_light_color = Color("fff3e7")
			env.ambient_light_energy = 0.73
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
	var asphalt := paint(Color("383749"))
	var noise := FastNoiseLite.new()
	noise.frequency = 0.42
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.noise = noise
	tex.seamless = true
	tex.as_normal_map = true
	asphalt.normal_enabled = true
	asphalt.normal_texture = tex
	asphalt.normal_scale = 0.13
	asphalt.uv1_scale = Vector3.ONE*16
	asphalt.roughness = 0.71
	box(Vector3(0,-1.3,0),Vector3(700,1,700),Color("148491"))
	# Offshore silhouettes stay outside the driveable area and share the same batches.
	for i in range(-12,13):
		var h := 10.0+absf(sin(i*12.7))*29
		var pos := Vector3(i*9,h/2,120+cos(i)*12)
		box(pos,Vector3(8,h,10),Color("594678"))
		for j in 4:
			box(pos+Vector3(0,h/2-2-j*2,-5.1),Vector3(6,0.3,0.1),Color("ff8970"),false,0,true)
	for side in [-1,1]:
		box(Vector3(43.6*side,0.45,0),Vector3(0.6,0.9,116),Color("f7cfa7"),true)
		box(Vector3(0,0.45,57.6*side),Vector3(88,0.9,0.6),Color("f7cfa7"),true)
		for j in range(-48,49,6):
			box(Vector3(7.5*side,0.01,j),Vector3(0.14,0.02,3),Color("ffdb83"))
		for j in range(-36,37,18):
			palm(Vector3(11*side,0,j),7+sin(j))
			palm(Vector3(39*side,0,j),8+cos(j))
		for j in [-30,0,30]:
			var scene := HOTEL if j!=0 else (GAS if side==1 else CUSTOMS)
			landmark(scene,Vector3(side*23,0,j),-side*PI/2,135)
			if scene==HOTEL:
				for story in 5:
					var height := 4.5+story*3.1
					box(Vector3(16.8*side,height,j),Vector3(0.5,1.8,12),Color("253560"))
					box(Vector3(16.5*side,height-1,j),Vector3(0.55,0.16,12.5),Color("ff558c"),false,0,true)
			box(Vector3(23*side,0.06,j),Vector3(18,0.12,19),Color("ad8693"))
			box(Vector3(14*side,0.14,j),Vector3(0.16,0.05,19),Color("ff3185"),false,0,true)
	box(Vector3(0,0.79,11),Vector3(6,0.24,10),Color("db487c"),true,-0.18)
	for x in [-2.7,2.7]:
		box(Vector3(x,0.93,11),Vector3(0.2,0.04,10),Color("52ffea"),false,-0.18,true)
	finish_batches()
	return true
