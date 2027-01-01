extends Node3D
const Space = preload("res://scripts/vehicle_space.gd")
const Models = preload("res://scripts/ar_models.gd")
var vehicles: Array[StaticBody3D] = []
var road: Array[Vector3] = []
var game

func setup(scene) -> void:
	game = scene
	game.car.add_to_group(Space.GROUP)
	if game.scan.living_room:
		for x in [-47,-37,34]:
			var p := Vector3(x,1.32,-65)
			if Space.clear(p,Space.occupied(self)): _spawn(p,Models.PROFILES[3+vehicles.size()])
		# Stay outside the course used by the living room time trials.
		road.assign([Vector3(46,1.32,-33),Vector3(46,1.32,32),Vector3(35,1.32,39),
			Vector3(-36,1.32,39),Vector3(-40,1.32,-29),Vector3(-29,1.32,-37)])
	else:
		var graph: AStar3D = game.jobs.patrol_path
		if game.jobs.route.size()<2: return
		var path := graph.get_point_path(graph.get_closest_point(game.jobs.route[0]),graph.get_closest_point(game.jobs.route[-1]))
		if path.size()<8: return
		for p in path: road.append(p+Vector3.UP*1.32)
		for i in range(path.size()-2,0,-1): road.append(road[i])
	for index in [1,road.size()/2]:
		var taken := Space.occupied(self)
		var start := -1
		for offset in road.size():
			var candidate: int = (index+offset)%road.size()
			if Space.clear(road[candidate],taken):
				start = candidate
				break
		if start<0: continue
		var vehicle := _spawn(road[start],"convertible" if index==1 else "sedan")
		vehicle.set_meta("next",(start+1)%road.size())
		vehicle.set_meta("speed",7.5 if index==1 else 6.5)

func _spawn(pos: Vector3, profile: String) -> StaticBody3D:
	var spot := StaticBody3D.new()
	add_child(spot)
	Space.register(spot,pos)
	var box := CollisionShape3D.new()
	box.shape = BoxShape3D.new()
	box.shape.size = Vector3(3,2.4,6)
	spot.add_child(box)
	park(spot,profile)
	vehicles.append(spot)
	return spot

func park(spot: StaticBody3D, profile: String) -> void:
	if spot.has_meta("next"): spot.remove_meta("next")
	spot.set_meta("profile",profile)
	var model := Models.parked(profile)
	spot.add_child(model)
	spot.set_meta("visual",model)

func _physics_process(dt: float) -> void:
	for traffic in vehicles:
		if not traffic.visible: continue
		if not traffic.has_meta("next"): continue
		var index: int = traffic.get_meta("next")
		var delta := road[index]-traffic.position
		if delta.length()<0.5:
			traffic.set_meta("next",(index+1)%road.size())
			continue
		var driver = game.driver
		if driver.walking and traffic.position.distance_to(driver.walker.position)<6: continue
		var buffer := 15.0 if driver.siren.visible else 8.0
		if traffic.position.distance_to(game.car.position)<buffer: continue
		var speed: float = traffic.get_meta("speed")
		traffic.rotation.y = lerp_angle(traffic.rotation.y,atan2(delta.x,delta.z),minf(1,dt*6))
		Space.advance(traffic,road[index],speed*dt,game.scan)
		var model: Node3D = traffic.get_meta("visual")
		for i in range(1,5): model.get_child(i).rotate_x(speed*dt/0.54)
