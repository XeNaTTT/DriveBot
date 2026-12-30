extends SceneTree

const Room = preload("res://scripts/living_room.gd")

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var game = load("res://DigitalWorldPrototype.tscn").instantiate()
	game.scan.load_map({"preset": "living-room", "points": 150})
	game.session.marker = "user://room-test-boot"
	game.session.save_path = "user://room-test-drive.json"
	root.add_child(game)
	if not game.session.running or not game.scan.living_room or game.scan.points != 150:
		quit(1)
		return
	var ok: bool = game.car.position == Room.SPAWN and game.scan.supported(Room.SPAWN)
	ok = ok and game.scan.supported(Vector3(2.49,0,-2.49)*Room.SCALE)
	ok = ok and not game.scan.supported(Vector3(2.51,0,0)*Room.SCALE)
	# Straight ahead from the default spawn there must be a clear driving lane.
	for i in 45: await physics_frame
	game.held[0] = "GAS"
	for i in 110: await physics_frame
	ok = ok and game.car.position.z > Room.SPAWN.z+5
	# Isolate the sofa collision from moving traffic crossing the same lane.
	for vehicle in game.driver.traffic.vehicles:
		if vehicle.has_meta("next"): vehicle.collision_layer = 0
	# Line up with the table. The van should pass underneath and stop at the sofa.
	game.reset_player()
	game.car.position = Vector3(-0.25*Room.SCALE,1.4,-0.6*Room.SCALE)
	for i in 45: await physics_frame
	game.held[0] = "GAS"
	var farthest := -INF
	for i in 280:
		await physics_frame
		farthest = maxf(farthest, game.car.position.z/Room.SCALE)
	ok = ok and farthest > 1.35 and farthest < 1.52
	ok = ok and not game.scan.returning and "WOHNZIMMER" in game.speed.text
	game.reset_player()
	ok = ok and game.car.position == Room.SPAWN
	print("Living room driving and collisions ",ok," (furthest z in metres ",farthest,")")
	quit(0 if ok else 1)
