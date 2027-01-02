extends SceneTree
func _init() -> void:
	run.call_deferred()

func run() -> void:
	var scene = load("res://DigitalWorldPrototype.tscn").instantiate()
	var track = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("GP_FIXTURES").path_join("0.json")))
	track.scenery = [{"kind":"table","x":0.2,"z":0.4,"width":0.6,"depth":0.4,"height":0.5,"yaw":0.2,"tiles":range(64)}]
	scene.scan.load_map({"grandPrix":{"track":track,"profiles":["sport","offroad","compact","sedan","pickup","convertible"]}})
	scene.session.marker = "user://gp-test"
	root.add_child(scene)
	var director = scene.get_child(-1)
	if not director.get("race"):
		quit(1)
		return
	director.hud.held["GAS"] = true
	for i in 250: await physics_frame
	var success: bool = director.race.cars[0].s> -4 and director.view.vehicles.size()==6
	var ref: WeakRef = weakref(director)
	scene.queue_free()
	await process_frame
	await process_frame
	print("Scene startup, acceleration and release ",success and ref.get_ref()==null)
	quit(0 if success and ref.get_ref()==null else 1)
