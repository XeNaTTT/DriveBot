extends Node3D
const Space = preload("res://scripts/vehicle_space.gd")
const Models = preload("res://scripts/ar_models.gd")
const Loot = preload("res://scripts/vehicle_loot.gd")
var drops: Array[Loot] = []
var replacements: Array[Dictionary] = []
var vehicles: Array[StaticBody3D] = []
var road: Array[Vector3] = []
var game

func setup(scene) -> void:
	game = scene
	game.car.add_to_group(Space.GROUP)
	if not game.scan.active():
		# Parallel parking leaves the centre lanes and the ramp free.
		var index := 1
		for bay in [Vector3(-8.5,1.32,-26),Vector3(8.5,1.32,-9),Vector3(-8.5,1.32,23),Vector3(8.5,1.32,40)]:
			index += 1
			var offset: Vector3 = game.car.position-bay
			# A resumed player may already occupy this space.
			if Vector2(offset.x,offset.z).length()<7: continue
			_spawn(bay,Models.PROFILES[index])
		return
	if game.scan.living_room:
		for x in [-47,-37,34]:
			var p := Vector3(x,1.32,-65)
			if Space.clear(p,Space.occupied(self)): _spawn(p,Models.PROFILES[3+vehicles.size()])
		# Stay outside the course used by the living room time trials.
		road.assign([Vector3(46,1.32,-33),Vector3(46,1.32,32),Vector3(35,1.32,39),
			Vector3(-36,1.32,39),Vector3(-40,1.32,-29),Vector3(-29,1.32,-37)])
	else:
		var graph: AStar3D = game.jobs.patrol_path
		if game.jobs.route.size()<2:
			_park_at_edge()
			return
		var path := graph.get_point_path(graph.get_closest_point(game.jobs.route[0]),graph.get_closest_point(game.jobs.route[-1]))
		if path.size()<8:
			_park_at_edge()
			return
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

func _park_at_edge() -> void:
	var places: Array = game.jobs.route.duplicate()
	if places.is_empty():
		# The portal and both exit points share this single tile.
		var lone := _spawn(Vector3(0,1.32,4.35),"sedan")
		lone.rotation.y = PI/2
		return
	for p: Vector3 in places:
		for side in [-1,1]:
			var bay := p+Vector3(side*4.4,1.32,0)
			if game.scan.supported(bay+Vector3.RIGHT*side*3): continue
			_spawn(bay,"sedan" if vehicles.is_empty() else "pickup")
			if vehicles.size()==2: return
	if vehicles.is_empty(): _spawn(places.front()+Vector3(4.4,1.32,0),"sedan")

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

func park(spot: StaticBody3D, profile: String, wear := 0.0) -> void:
	if spot.has_meta("next"): spot.remove_meta("next")
	spot.set_meta("impacts",2 if wear>=0.7 else (1 if wear>=0.2 else 0))
	spot.set_meta("profile",profile)
	var model := Models.parked(profile,wear)
	spot.add_child(model)
	spot.set_meta("visual",model)

func damage(spot: StaticBody3D, impact: Vector3, strength: int) -> void:
	if not vehicles.has(spot): return
	var hits := mini(3,int(spot.get_meta("impacts"))+strength)
	spot.set_meta("impacts",hits)
	var model: Node3D = spot.get_meta("visual")
	var profile: String = spot.get_meta("profile")
	var body := model.get_child(0)
	body.free()
	var shell := Models.body(profile,25 if hits==1 else 80)
	model.add_child(shell)
	model.move_child(shell,0)
	Loot.sparks(self,impact)
	game.fx("crunch")
	if hits<3:
		game.jobs.notify("Fahrzeug · %d/3 Treffer" % hits)
		return
	vehicles.erase(spot)
	replacements.append({"time":35.0,"position":spot.position,"angle":spot.rotation.y,
		"profile":profile,"next":spot.get_meta("next",-1),"speed":spot.get_meta("speed",0.0)})
	wreck(spot,model)

func wreck(spot: PhysicsBody3D, model: Node3D) -> void:
	var drop := Loot.new()
	drop.position = spot.position*Vector3(1,0,1)
	add_child(drop)
	drops.append(drop)
	model.reparent(self)
	Loot.break_apart(model)
	spot.collision_layer = 0
	spot.queue_free()
	game.jobs.notify("Totalschaden · Geld einsammeln")

func _salvage(dt: float) -> void:
	var on_foot: bool = game.driver.walking
	var player: Vector3 = game.driver.walker.position if on_foot else game.car.position
	for i in range(drops.size()-1,-1,-1):
		var drop := drops[i]
		if drop.collect(dt,player,1.75 if on_foot else 3.2):
			game.scan.collect_bill()
			game.fx("bank")
			game.jobs.notify("+$%d eingesammelt" % Loot.VALUE)
			drops.remove_at(i)
			drop.queue_free()
		elif drop.age>=34:
			drops.remove_at(i)
			drop.queue_free()
	for i in range(replacements.size()-1,-1,-1):
		var bay := replacements[i]
		bay.time -= dt
		if bay.time>0: continue
		bay.time = 2.0
		if player.distance_to(bay.position)<9 or game.car.position.distance_to(bay.position)<8: continue
		var occupied := false
		for other in vehicles:
			if other.position.distance_to(bay.position)<7: occupied = true
		if occupied: continue
		var replacement := _spawn(bay.position,bay.profile)
		replacement.rotation.y = bay.angle
		if bay.next>=0:
			replacement.set_meta("next",bay.next)
			replacement.set_meta("speed",bay.speed)
		replacements.remove_at(i)

func _physics_process(dt: float) -> void:
	if not drops.is_empty() or not replacements.is_empty(): _salvage(dt)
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
