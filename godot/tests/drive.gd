extends SceneTree
const Camper = preload("res://scripts/camper.gd")
const Coast = preload("res://scripts/coast.gd")
const State = preload("res://scripts/state.gd")
func _initialize():
	run.call_deferred()

func run():
	var city := Coast.new()
	root.add_child(city)
	if not city.load_world(State.read("res://data/world.json")): quit(1);return
	var car := Camper.new()
	root.add_child(car)
	var lifted := false
	var landed := false
	for i in 365:
		await physics_frame
		car.drive(1.0/60,0,i>=60,false,false,false)
		if i%45==0: print(i," ",car.position," v=",car.linear_velocity)
		if car.position.y>2 and car.position.z>10: lifted=true
		if lifted and car.position.y<1.4: landed=true
	print("ramp ",lifted," landing ",landed)
	car.reset_car()
	car.position.x = -4
	for i in 60: await physics_frame
	car.linear_velocity = Vector3(0,0,26)
	var best := 0
	var height := car.position.y
	var peak := height
	var sparks := false
	for i in 80:
		await physics_frame
		car.drive(1.0/60,0.65,true,false,true,false)
		peak = maxf(peak,car.position.y)
		sparks = sparks or (car.trails.stage==1 and car.trails.jets[0].emitting and car.trails.jets[1].emitting)
		best = maxi(best,car.charge)
	print("drift ",best," x ",car.position.x," hop ",peak-height," sparks ",sparks)
	car.drive(1.0/60,0,true,false,false,false)
	print("turbo ",car.tier)
	var ok := lifted and landed and sparks and peak-height>0.04 and best>=42 and car.tier>0
	# Hold a full turn away from the ramp and buildings.
	city.collider(Vector3(0,25,0),Vector3(250,1,250))
	car.reset_car()
	car.position.y = 27.0
	for i in 60: await physics_frame
	car.linear_velocity = Vector3(0,0,26)
	for i in 175:
		await physics_frame
		car.drive(1.0/60,1,true,false,true,false)
	var purple := car.trails.stage==3
	car.drive(1.0/60,0,true,false,false,false)
	var before := car.linear_velocity.length()
	for i in 20:
		await physics_frame
		car.drive(1.0/60,0,true,false,false,false)
	print("Long drift ",purple," turbo ",car.tier," velocity ",before," -> ",car.linear_velocity.length())
	quit(0 if ok and purple and car.tier==3 and car.linear_velocity.length()>before else 1)
