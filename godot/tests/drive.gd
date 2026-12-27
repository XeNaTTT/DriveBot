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
	for i in 80:
		await physics_frame
		car.drive(1.0/60,0.65,true,false,true,false)
		best = maxi(best,car.charge)
	print("drift ",best," x ",car.position.x)
	car.drive(1.0/60,0,true,false,false,false)
	print("turbo ",car.tier)
	quit(0 if lifted and landed and best>=42 and car.tier>0 else 1)
