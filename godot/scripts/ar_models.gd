extends RefCounted

const PROFILES := ["sport","offroad","compact","sedan","pickup","convertible"]
const HOUSES := ["Ocean_2","Palm_1","Cinema_2","Market_3","Motor_2","Downtown_5",
	"Ocean_3","Palm_2","Cinema_3","Market_2","Motor_3","Downtown_6",
	"Ocean_4","Cinema_4","Market_4","Motor_4","Downtown_7"]
const DIR := "res://data/ar/"
static var materials := {}
static var meshes := {}

static func material(key: String) -> StandardMaterial3D:
	if materials.has(key): return materials[key]
	var file := FileAccess.open(DIR+key+".rrtex", FileAccess.READ)
	var mat := StandardMaterial3D.new()
	for prop in ["albedo_texture","normal_texture","metallic_texture","roughness_texture"]:
		if file.get_position()==file.get_length(): break
		var image := Image.new()
		var size := file.get_32()
		if image.load_png_from_buffer(file.get_buffer(size)) != OK: return null
		image.generate_mipmaps()
		mat.set(prop,ImageTexture.create_from_image(image))
	mat.normal_enabled = mat.normal_texture != null
	mat.metallic = 1.0 if mat.metallic_texture else 0.0
	mat.roughness = 1.0
	materials[key] = mat
	return mat

static func parts(id: String) -> Array:
	if meshes.has(id): return meshes[id]
	var file := FileAccess.open(DIR+id+".rrmesh", FileAccess.READ)
	var mat := material(file.get_buffer(16).get_string_from_ascii())
	var result := []
	for i in file.get_32():
		var count := file.get_32()
		var indices := file.get_32()
		var data := []
		data.resize(Mesh.ARRAY_MAX)
		data[Mesh.ARRAY_VERTEX] = file.get_buffer(12*count).to_vector3_array()
		data[Mesh.ARRAY_NORMAL] = file.get_buffer(12*count).to_vector3_array()
		data[Mesh.ARRAY_TEX_UV] = file.get_buffer(8*count).to_vector2_array()
		data[Mesh.ARRAY_INDEX] = file.get_buffer(4*indices).to_int32_array()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
		if mat.normal_enabled:
			mesh.regen_normal_maps()
		mesh.surface_set_material(0,mat)
		result.append(mesh)
	meshes[id] = result
	return result

static func attach(parent: Node3D, id: String) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = parts(id)[0]
	if id.begins_with("Car_"):
		var lacquer := part.mesh.surface_get_material(0) as StandardMaterial3D
		lacquer.clearcoat_enabled = true
		lacquer.clearcoat = 0.82
		lacquer.clearcoat_roughness = 0.19
		lacquer.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	parent.add_child(part)
	return part

const VAN = preload("res://data/sunset_van.glb")
static func trim(body_visual: Node3D, size: Vector3, pos: Vector3, color: Color) -> void:
	var m := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	m.mesh = box
	m.position = pos
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.metallic = 0.26
	paint.roughness = 0.29
	m.material_override = paint
	body_visual.add_child(m)

static func van() -> Node3D:
	var body_visual := Node3D.new()
	var model := VAN.instantiate() as Node3D
	body_visual.add_child(model)
	model.scale = Vector3(54,54,60)
	for paint_id in ["body_paint","camper_shell","front_cab","lower_accent","surfboard"]:
		var part := model.find_child(paint_id,true,false) as MeshInstance3D
		if part and part.get_active_material(0) is StandardMaterial3D:
			var lacquer := part.get_active_material(0).duplicate() as StandardMaterial3D
			lacquer.clearcoat_enabled = true
			lacquer.clearcoat = 0.84
			lacquer.clearcoat_roughness = 0.17
			lacquer.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
			part.material_override = lacquer
	var board := model.find_child("surfboard",true,false) as MeshInstance3D
	if board:
		board.rotation.x = PI/2
		board.position = Vector3(0,0.034,0)-board.basis*board.get_aabb().get_center()
	trim(body_visual,Vector3(1.95,0.76,0.13),Vector3(0,0.83,-2.045),Color("153455"))
	trim(body_visual,Vector3(0.06,0.8,0.15),Vector3(0,0.83,-2.05),Color("ffd19a"))
	trim(body_visual,Vector3(2.31,0.14,0.09),Vector3(0,0.19,-2.055),Color("10aaac"))
	trim(body_visual,Vector3(0.66,0.2,0.06),Vector3(0,-0.23,-3.04),Color("ffba41"))
	return body_visual

static func body(profile: String, damage := 0.0) -> Node3D:
	if profile=="motorcycle": return motorcycle()
	if profile=="sunset_van":
		var frame := Node3D.new()
		var shell := van()
		for tire in shell.find_children("wheel_*","MeshInstance3D",true,false): tire.hide()
		shell.position.y = -0.42
		frame.add_child(shell)
		return frame
	var root := Node3D.new()
	var prefix := "Car_"+profile+"_"
	var state := "wreck" if damage>=70 else ("dented" if damage>=20 else "intact")
	attach(root,prefix+state)
	var hood := attach(root,prefix+"hood")
	var bumper := attach(root,prefix+"bumper")
	if damage>=20:
		hood.position = Vector3(0,0.015,-0.15 if damage>=70 else -0.055)
		bumper.position.z = -0.19 if damage>=70 else -0.075
	root.scale = Vector3.ONE*6
	return root

static func wheel(offroad: bool) -> Node3D:
	var root := Node3D.new()
	var edge := 0.0635 if offroad else 0.043
	var rings := [[0.044,-edge],[0.074,-edge],[0.09,-edge*0.72],[0.09,edge*0.72],[0.074,edge],[0.044,edge]]
	var tyre := SurfaceTool.new()
	tyre.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in rings.size():
		for i in 49:
			var angle := TAU*i/48
			var r: float = rings[row][0]
			if offroad and r==0.09 and i%2==0: r-=0.007
			tyre.add_vertex(Vector3(r*cos(angle),rings[row][1],r*sin(angle)))
			if i==48 or row==5: continue
			var a := row*49+i
			for index in [a,a+1,a+49,a+1,a+50,a+49]: tyre.add_index(index)
	tyre.generate_normals()
	var rubber := MeshInstance3D.new()
	rubber.mesh = tyre.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("242526")
	rubber.material_override = mat
	root.add_child(rubber)
	var rim := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.height = 2*edge
	cylinder.top_radius = 0.048
	cylinder.bottom_radius = 0.048
	rim.mesh = cylinder
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("909a9e")
	metal.metallic = 0.6
	rim.material_override = metal
	root.add_child(rim)
	for i in 5:
		var insert := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.02,2*edge+0.002,0.01)
		insert.mesh = box
		insert.material_override = mat
		insert.rotation.y = TAU*i/5
		insert.position = insert.basis.x*0.028
		root.add_child(insert)
	root.rotation.z = PI/2
	root.scale = Vector3.ONE*6
	return root

static func parked(profile: String, wear := 0.0) -> Node3D:
	var root := Node3D.new()
	root.add_child(body(profile,wear*100))
	for side in [-1,1]:
		for end in [-1,1]:
			var tire := wheel(profile=="offroad")
			tire.position = Vector3(side*1.38,-0.78,end*1.98)
			root.add_child(tire)
	return root

static func building(city: Node3D, id: String, pos: Vector3, width: float, angle := 0.0) -> StaticBody3D:
	var model := attach(city,id)
	var bounds := model.get_aabb()
	var factor := width/bounds.size.x
	model.rotation.y = angle
	model.scale = Vector3.ONE*factor
	model.position = pos-model.basis*Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
	var body: StaticBody3D = city.collider(pos+Vector3.UP*bounds.size.y*factor/2,bounds.size*factor,Basis(Vector3.UP,angle))
	body.set_meta("model",model)
	body.set_meta("asset",id)
	body.add_to_group("lots")
	if id.begins_with("Shop"):
		preload("res://scripts/storefronts.gd").dress(city,body,id.right(1).to_int(),bounds.size*factor)
	return body

# Procedural counterpart of RallyVehicleVisual.motorcycle, in AR model coordinates.
static func motorcycle() -> Node3D:
	var root := Node3D.new()
	var ink := Color("192132")
	var coral := Color("ff435e")
	var metal := Color("a6bfc9")
	var parts_list := [
		[Vector3(0.19,0.2,0.37),Vector3(0,-0.05,0),ink,0],
		[Vector3(0.22,0.17,0.27),Vector3(0,0.075,0.1),coral,-0.28],
		[Vector3(0.17,0.065,0.32),Vector3(0,0.085,-0.17),ink,0.12],
		[Vector3(0.15,0.07,0.21),Vector3(0,0.095,-0.3),coral,0.26],
		[Vector3(0.34,0.026,0.032),Vector3(0,0.19,0.21),ink,0],
		[Vector3(0.18,0.27,0.14),Vector3(0,0.24,-0.047),ink,0.42],
		[Vector3(0.17,0.065,0.08),Vector3(0,0.435,0.094),ink,0]]
	for side in [-1,1]:
		parts_list.append([Vector3(0.024,0.43,0.03),Vector3(side*0.062,-0.005,0.278),metal,-0.26])
		parts_list.append([Vector3(0.027,0.05,0.34),Vector3(side*0.065,-0.14,-0.18),ink,-0.32])
		parts_list.append([Vector3(0.06,0.055,0.26),Vector3(side*0.112,0.262,0.078),ink,0.54])
		parts_list.append([Vector3(0.067,0.25,0.09),Vector3(side*0.126,0.04,-0.026),ink,0.25])
	for spec in parts_list:
		var part := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = spec[0]
		part.mesh = box
		part.position = spec[1]
		part.rotation.x = spec[3]
		var mat := StandardMaterial3D.new()
		mat.albedo_color = spec[2]
		part.material_override = mat
		root.add_child(part)
	var helmet := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.099
	sphere.height = 0.198
	helmet.mesh = sphere
	helmet.position.y = 0.43
	helmet.material_override = root.get_child(1).material_override
	root.add_child(helmet)
	root.scale = Vector3.ONE*6
	return root
