extends SceneTree
const Coast = preload("res://scripts/coast.gd")
const Models = preload("res://scripts/ar_models.gd")
const State = preload("res://scripts/state.gd")

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var city := Coast.new()
	root.add_child(city)
	var ok := city.load_world(State.read("res://data/world.json"))
	var sun := city.find_children("*","DirectionalLight3D",false,false)[0] as DirectionalLight3D
	ok = ok and sun.shadow_enabled and sun.shadow_blur>1.0
	ok = ok and city.foliage.get_faces().size()>=3000
	ok = ok and city.style.road.get_shader_parameter("bumps")!=null
	ok = ok and city.style.road.get_shader_parameter("finish")!=null
	var street := false
	for batch in city.find_children("*","MultiMeshInstance3D",false,false):
		if batch.material_override==city.style.road:
			street = batch.layers==Coast.Miami.FLOOR_LAYER
	ok = ok and street
	var car := Models.body("sport")
	root.add_child(car)
	var body := car.get_child(0) as MeshInstance3D
	var paint := body.get_active_material(0) as StandardMaterial3D
	ok = ok and paint.clearcoat_enabled
	if paint.normal_enabled:
		ok = ok and body.mesh.surface_get_arrays(0)[Mesh.ARRAY_TANGENT]!=null
	var oak := city.finishes.finish("oak",Color.WHITE,24.0)
	var cloth := city.finishes.finish("linen",Color.WHITE,6.0)
	ok = ok and oak.normal_enabled and cloth.normal_enabled and oak.normal_texture!=cloth.normal_texture
	ok = ok and oak.albedo_texture!=null and cloth.roughness_texture!=null and oak.uv1_world_triplanar
	var image := Image.create(256,256,false,Image.FORMAT_RGB8)
	image.fill(Color("654321"))
	image.fill_rect(Rect2i(0,0,128,256),Color("c08558"))
	var patch := Marshalls.raw_to_base64(image.save_jpg_to_buffer())
	var captured := city.finishes.finish("oak",Color.WHITE,48.0,patch)
	ok = ok and captured.albedo_texture.get_width()==256 and captured.normal_texture.get_width()==256
	ok = ok and captured.albedo_texture.get_image().get_pixel(5,5).r>0.6
	ok = ok and captured.normal_texture.get_image().get_pixel(127,10).r!=captured.normal_texture.get_image().get_pixel(8,10).r
	var scan := preload("res://scripts/scan_world.gd").new()
	scan.load_map({"cells":[[0,0]],"floorPhoto":patch,"surfaces":[{"photo":patch,"kind":"table",
		"x":1,"z":2,"width":0.8,"depth":1.1,"height":0.75,"yaw":0.6}]})
	var room := Coast.new()
	root.add_child(room)
	scan.build(room)
	var matched := false
	for group in room.find_children("*","MultiMeshInstance3D",false,false):
		if group.material_override==room.finishes.finish("oak",Color.WHITE,48.0,patch):
			matched = group.multimesh.instance_count>=2
	ok = ok and matched
	print("Miami surfaces, lighting and mesh detail ",ok)
	quit(0 if ok else 1)
