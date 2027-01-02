extends Node3D
const Models = preload("res://scripts/ar_models.gd")
const Circuit = preload("res://scripts/gp/circuit.gd")
var road: Circuit
var lamps := []
var gates := []
var hazards := {}
var vehicles := []
var wear := [0,0,0,0,0,0]
const MINT = Color("38ffda")
const PINK = Color("ff4486")

func box(parent: Node3D, at: Vector3, size: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = glow
	mat.emission = color
	mesh.material_override = mat
	parent.add_child(mesh)
	mesh.position = at
	return mesh

func frame(s: float,x := 0.0) -> Transform3D:
	return Transform3D(Basis.looking_at(road.direction(s)),road.point(s,x))

func strip(left: float,right: float,y: float,color: Color,wall := false) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 128:
		var a := frame(road.arc[i])
		var b := frame(road.arc[i+1])
		var l := Vector3(left,y,0)
		var r := Vector3(right,y+(1.45 if wall else 0.0),0)
		for p in [a*l,a*r,b*r,a*l,b*r,b*l]: st.add_vertex(p)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.71
	if wall:
		mat.emission_enabled = true
		mat.emission = color*0.55
	st.set_material(mat)
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	add_child(mesh)
	if not wall and left<0 and right>0: mesh.create_trimesh_collision()

func setup(track: Circuit,profiles: Array) -> void:
	road = track
	var night := road.round_index==2
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("141134") if night else Color("378ca9")
	sky.sky_horizon_color = Color("ad327b") if night else Color("ff9965")
	sky.ground_horizon_color = sky.sky_horizon_color
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b595df") if night else Color("ffdfcc")
	env.ambient_light_energy = 0.62
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32,-56,0)
	sun.light_color = Color("ffc193")
	sun.light_energy = 0.5 if night else 1.65
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 55
	add_child(sun)
	box(self,Vector3.DOWN*4,Vector3(900,1,900),Color("137e88"))
	var w := road.width*0.5
	strip(-w,w,0,Color("303140"))
	for side in [-1.0,1.0]:
		strip(side*w*0.78,side*w,0.025,Color("bb8559"))
		strip(side*w*0.76,side*w*0.78,0.05,Color.WHITE)
		strip(side*w,side*w,0,MINT if side<0 else PINK,true)
	for i in range(0,128,2):
		var marker := box(self,Vector3.ZERO,Vector3(0.18,0.04,3),Color("ffdd92"))
		marker.transform = frame(road.arc[i])
		if i%6==0:
			var p := road.point(road.arc[i],w+22)
			p.y = -2
			Models.building(self,"House_"+Models.HOUSES[(i+road.round_index)%Models.HOUSES.size()],p,22,road.direction(road.arc[i]).signed_angle_to(Vector3.FORWARD,Vector3.UP))
	for f in [0.23,0.55]:
		var pad := box(self,Vector3.ZERO,Vector3(8,0.1,5),MINT if f<0.5 else PINK,true)
		pad.transform = frame(road.length*f)
		if f>0.5:
			pad.rotate_object_local(Vector3.RIGHT,0.16)
			pad.position.y += 0.4
	for i in 5:
		var gate := Node3D.new()
		add_child(gate)
		gate.transform = frame((i+0.5)*road.length/5)
		for x in [-w,w]: box(gate,Vector3(x,3,0),Vector3(0.5,6,0.5),MINT,true)
		box(gate,Vector3(0,6,0),Vector3(w*2,0.6,0.6),MINT,true)
		var sign := Label3D.new()
		sign.text = "◆   FUNK   ◆"
		sign.font_size = 100
		sign.pixel_size = 0.016
		sign.position.y = 7.6
		gate.add_child(sign)
		gates.append(gate)
	var start := Node3D.new()
	add_child(start)
	start.transform = frame(0)
	box(start,Vector3(0,6,0),Vector3(8,2.4,1),Color("171728"))
	for i in 3:
		lamps.append(box(start,Vector3((i-1)*2.5,6,0.6),Vector3(1.7,1.7,0.3),[Color.RED,Color.YELLOW,Color.GREEN][i],true))
	for profile in profiles:
		var car := Models.parked(profile)
		add_child(car)
		vehicles.append(car)

func update(race,clock: float) -> void:
	for i in 3: lamps[i].visible = clock>=i-2 and clock<2
	for i in 5: gates[i].visible = race.items.zones[i]<=0
	for key in hazards.keys():
		if not hazards[key].trap in race.items.traps:
			hazards[key].node.queue_free()
			hazards.erase(key)
	for trap in race.items.traps:
		if not trap.has("visual"):
			var prop := Node3D.new()
			add_child(prop)
			trap.visual = prop.get_instance_id()
			hazards[trap.visual] = {"node":prop,"trap":trap}
			box(prop,Vector3.UP*0.08,Vector3(trap.width,0.14,2),Color.BLACK if trap.id==5 else PINK)
			if trap.id in [0,3,6]:
				var interceptor := Models.parked("sedan")
				prop.add_child(interceptor)
				interceptor.position = Vector3(0,1.32,-3)
				box(interceptor,Vector3.UP*1.6,Vector3(2,0.36,0.5),Color.BLUE,true)
			if trap.id==3:
				box(prop,Vector3.UP*10,Vector3(3,2,5),Color("242733"))
				box(prop,Vector3.UP*11.3,Vector3(12,0.12,0.3),Color.BLACK)
				var spot := SpotLight3D.new()
				prop.add_child(spot)
				spot.position.y = 9
				spot.rotation.x = -PI/2
				spot.spot_range = 14
				spot.light_energy = 6
		hazards[trap.visual].node.transform = frame(trap.s,trap.x)
	for r in race.cars:
		var car: Node3D = vehicles[r.id]
		car.transform = frame(r.s,r.lane)
		car.position.y += 1.32+sin(PI*r.air/0.85)*3.2
		car.rotate_object_local(Vector3.UP,PI-r.lateral*(0.05 if r.slide else 0.014))
		car.visible = r.finish==0 or r.id==0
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

func furnish(data: Dictionary) -> void:
	if not data.get("scenery") is Array or not data.get("origin") is Array: return
	if data.origin.size()!=2 or data.scenery.size()>128: return
	var factor := clampf(float(data.scale)/0.08,4,150)
	var origin := Vector2(data.origin[0]+0.5,data.origin[1]+0.5)*0.08
	for item in data.scenery:
		if not item is Dictionary or not item.has_all(["x","z","width","depth","height","yaw","kind"]): continue
		var point := (Vector2(item.x,item.z)-origin)*factor
		if not point.is_finite() or point.length()>290: continue
		var width := clampf(item.width*factor,4,55)
		var depth := clampf(item.depth*factor,1,30)
		var height := clampf(item.height*factor,4,48)
		var extent := Vector2(width,depth).length()*0.5
		var nearest := INF
		var center := Vector2.ZERO
		for p in road.line:
			var q := Vector2(p.x,p.z)
			if q.distance_squared_to(point)<nearest:
				center = q
				nearest = q.distance_squared_to(point)
		var clearance := extent+road.width/2+6
		if nearest<clearance*clearance:
			point = center+center.normalized()*clearance
		var anchor := Node3D.new()
		add_child(anchor)
		anchor.position = Vector3(point.x,-3,point.y)
		anchor.rotation.y = item.yaw
		var tint := Color.hex((int(item.get("tint",0xc88872))<<8)|255)
		var table: bool = item.kind=="table"
		var seat: bool = item.kind=="seat"
		var surface := box(anchor,Vector3.UP*(height-1 if table else height/2),Vector3(width,2 if table else height,depth),tint)
		if item.get("tiles") is Array and item.tiles.size()==64:
			var image := Image.create_empty(8,8,false,Image.FORMAT_RGB8)
			for i in 64: image.set_pixel(i%8,floori(i/8.0),Color.hex((int(item.tiles[i])<<8)|255))
			image.generate_mipmaps()
			surface.material_override.albedo_color = Color.WHITE
			surface.material_override.albedo_texture = ImageTexture.create_from_image(image)
		if table:
			for x in [-0.42,0.42]:
				for z in [-0.42,0.42]: box(anchor,Vector3(width*x,height/2,depth*z),Vector3(1,height,1),tint.darkened(0.35))
		if seat: box(anchor,Vector3(0,height,-depth*0.42),Vector3(width,height,depth*0.16),tint.darkened(0.15))
