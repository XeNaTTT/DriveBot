extends SceneTree
const State = preload("res://scripts/state.gd")
func _init() -> void:
	run.call_deferred()

func run() -> void:
	var game = load("res://DigitalWorldPrototype.tscn").instantiate()
	game.scan.load_map({"cells":[[0,0],[0,1]],"vehicle":"offroad","points":10000,
		"story":{"chapter":1,"energy":100,"speed":12,"yaw":0.08,"nos":0.4,"wings":true}})
	game.session.marker = "user://test-story"
	game.session.save_path = "user://test-story.json"
	root.add_child(game)
	var ok: bool = game.session.running and game.car.profile=="offroad" and game.buttons.has("GAS")
	ok = ok and game.car.position.z>4 and game.car.basis.z.z>0.95
	var small = preload("res://scripts/scan_world.gd").new()
	small.load_map({"cells":[[0,0]],"entryYaw":-0.1})
	ok = ok and small.supported(small.spawn()) and small.spawn().z-small.portal_z()>4
	ok = ok and small.spawn().x<0
	ok = ok and game.driver.wings.visible and is_equal_approx(game.car.nos,0.4) and game.car.linear_velocity.x>0
	ok = ok and game.scan.points==10000 and State.arrival_speed({"energy":80})==0
	for i in 45: await physics_frame
	ok = ok and game.car.position.z>0 and not game.scan.returning
	game.scan.crossed(Vector3(0,1,8))
	game.scan.crossed(Vector3(0,1,0.5))
	ok = ok and game.scan.crossed(Vector3(0,1,-0.5))
	print("Story arrival and return ",ok)
	quit(0 if ok else 1)
