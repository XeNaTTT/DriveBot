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
	print("Miami surfaces, lighting and mesh detail ",ok)
	quit(0 if ok else 1)
