extends SceneTree
const State = preload("res://scripts/state.gd")
const Camper = preload("res://scripts/camper.gd")
var failures := 0

func check(ok:bool, description:String) -> void:
	if not ok:
		push_error(description)
		failures += 1

func _initialize():
	run.call_deferred()

func run():
	var lifecycle = preload("res://scripts/lifecycle.gd").new()
	lifecycle.marker = "user://test-initializing"
	check(lifecycle.initialize(),"first boot")
	check(not lifecycle.initialize(),"block crash loop")
	lifecycle.start()
	check(lifecycle.initialize(),"subsequent boot")
	lifecycle.start()
	var world := State.read("res://data/world.json")
	check(State.world(world),"valid world")
	world.chunks[0].surfaces[0].size[2] = -1
	check(not State.world(world),"negative surface extent")
	var test_vehicle := State.read("res://data/vehicle.json")
	var vehicle := Camper.new()
	root.add_child(vehicle)
	check(vehicle.import_vehicle_state(test_vehicle),"fixture import")
	var first := vehicle.export_vehicle_state()
	check(vehicle.import_vehicle_state(JSON.parse_string(JSON.stringify(first))),"roundtrip")
	check(vehicle.export_vehicle_state()==first,"stable state")
	var args := OS.get_cmdline_user_args()
	if args.size()==2:
		var input := State.read(args[0])
		check(vehicle.import_vehicle_state(input),"Dart import")
		var file := FileAccess.open(args[1],FileAccess.WRITE)
		file.store_string(JSON.stringify(vehicle.export_vehicle_state()))
		file.close()
	test_vehicle.rotation = [0,0,0,0]
	check(not vehicle.import_vehicle_state(test_vehicle),"invalid quaternion")
	test_vehicle.rotation = [0,0,0,1]
	test_vehicle.linearVelocity[0] = NAN
	check(not vehicle.import_vehicle_state(test_vehicle),"nonfinite velocity")
	vehicle.clear_drift()
	for i in 150:
		vehicle.drift(true,true,0.5,23,3,true)
		if i in [41,89,149]: check(vehicle.level()==[41,89,149].find(i)+1,"drift thresholds")
	vehicle.drift(false,true,0.5,23,3,true)
	check(vehicle.tier==3 and vehicle.remaining==108,"release turbo")
	for i in 108: vehicle.drift(false,true,0,23,0,true)
	check(vehicle.tier==0,"expire turbo")
	vehicle.drift(true,true,0,16,0,true)
	check(vehicle.hop and vehicle.direction==0,"hop before steering")
	vehicle.drift(true,true,1,16,0,false)
	check(not vehicle.hop and vehicle.direction==1,"choose direction in air")
	vehicle.clear_drift()
	vehicle.drift(true,true,1,16,0,true)
	check(vehicle.hop and vehicle.direction==1,"engage at apartment speeds")
	for i in 8: vehicle.drift(true,true,-1,16,0,false)
	check(not vehicle.hop and vehicle.direction==1,"hop keeps side")
	var broad: float = vehicle.curve(-1)
	var tight: float = vehicle.curve(1)
	for i in 30: vehicle.drift(true,true,-1,16,0,true)
	var slow: int = vehicle.charge
	for i in 30: vehicle.drift(true,true,1,16,0,true)
	check(vehicle.charge-slow>slow and tight>broad and broad>0,"countersteer widens and charges slower")
	vehicle.profile = "motorcycle"
	check(vehicle.curve(1)>tight,"bike turns inside")
	vehicle.profile = ""
	vehicle.drift(false,false,0,16,0,true)
	check(vehicle.tier==1 and vehicle.direction==0,"blue turbo on release")
	vehicle.clear_drift()
	for i in 90: vehicle.drift(true,true,0.5,16,0,true)
	vehicle.drift(false,true,0,16,0,true)
	check(vehicle.tier==2 and vehicle.remaining==72,"orange turbo")
	vehicle.clear_drift()
	vehicle.drive(1.0/60,1,true,false,false,true)
	check(vehicle.steering>0 and vehicle.boosting and vehicle.nos<1,"steer and NOS")
	vehicle.linear_velocity = Vector3(0,0,8)
	vehicle.drive(1.0/60,0,false,true,false,false)
	check(vehicle.brake>0 and vehicle.engine_force==0,"braking")
	vehicle.linear_velocity = Vector3.ZERO
	vehicle.drive(1.0/60,0,false,true,false,false)
	check(vehicle.brake>0 and vehicle.engine_force==0 and not vehicle.reversing,"held brake stays engaged at rest")
	vehicle.reset_car()
	check(vehicle.position==vehicle.spawn and vehicle.linear_velocity==Vector3.ZERO,"reset")
	print("Contract failures: ",failures)
	quit(1 if failures else 0)
