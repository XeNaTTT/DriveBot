extends SceneTree
const Models = preload("res://scripts/ar_models.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var game = load("res://DigitalWorldPrototype.tscn").instantiate()
	game.scan.load_map({"preset":"living-room","vehicle":"offroad","cash":3010})
	game.session.marker = "user://test-gameplay"
	game.session.save_path = "user://test-gameplay.json"
	root.add_child(game)
	for i in 55: await physics_frame
	check(game.car.profile=="offroad" and game.scan.cash==3010,"Garage selection")
	for profile in Models.PROFILES:
		for damage in [0,20,70]:
			var model := Models.body(profile,damage)
			check(model.get_child_count()==3,"Missing car parts")
			model.free()
	for id in Models.HOUSES:
		check(Models.parts("House_"+id).size()==1,"House mesh")
		check(Models.parts("House_"+id+"_fractured").size()==12,"House debris")
	game.driver.switch_mode()
	check(game.driver.walking and game.car.brake>0,"Exit car")
	game.driver.walk(0.016,0,true,false,false)
	game.driver.show_gear()
	check(paused and game.driver.weapon_wheel.visible,"Equipment wheel")
	game.driver.select_weapon(0)
	check(not paused and game.driver.attack.text=="Messer","Equipment selection")
	game.driver.switch_mode()
	check(not game.driver.walking,"Enter car")
	var jobs = game.jobs
	check(game.driver.traffic.vehicles.size()==5,"Parked and moving cars")
	var parked = game.driver.traffic.vehicles[0]
	game.driver.switch_mode()
	game.driver.walker.position = parked.position+Vector3.RIGHT*3
	game.driver.walk(0.016,0,false,false,false)
	var old_pose: Vector3 = game.car.position
	parked.rotation.y = 0.73
	var destination: Vector3 = parked.position
	game.driver.use()
	for i in 12: await physics_frame
	check(game.car.position.distance_to(destination)<0.7 and absf(game.car.rotation.y-0.73)<0.02,"In-place takeover")
	check(parked.position.distance_to(old_pose)<0.8,"Old car remains behind")
	game.reset_player()
	check(game.car.position.distance_to(destination)<0.7 and absf(game.car.rotation.y-0.73)<0.02,"Reset at takeover site")
	check(game.car.profile=="sedan" and parked.get_meta("profile")=="offroad","Vehicle takeover")
	jobs.cancel()
	# Check actual swept motion and collision response on an open stretch.
	game.car.position = Vector3(0,1.0,-32)
	game.car.linear_velocity = Vector3.ZERO
	game.car.rotation = Vector3.ZERO
	jobs.pursue(1)
	var unit = jobs.police
	unit.position = Vector3(0,1.32,-45)
	for i in 55: await physics_frame
	check(unit.position.distance_to(game.car.position)>6.3 and unit.position.z> -42,"Police keep stopping distance")
	check(unit.test_move(unit.global_transform,Vector3.BACK*6),"Patrol collides with player")
	game.driver.switch_mode()
	game.driver.walker.position = unit.position+Vector3(3.35,-1.23,0)
	game.driver.walker.rotation.y = -PI/2
	for i in 3:
		game.driver.attack_target()
		for j in 34: await physics_frame
	check(jobs.police==null and jobs.stars==0 and game.driver.traffic.drops.size()==1,"Patrol destruction and cash")
	game.reset_player()
	jobs.pursue(3)
	jobs.tick(0.1,false)
	check(jobs.police.helicopter!=null,"Helicopter")
	jobs.cancel()
	game.reset_player()
	jobs.toggle()
	check(jobs.menu.visible and paused,"Menu")
	game.set_physics_process(false)
	for kind in jobs.IDS.size():
		jobs.start(kind)
		for step in 8:
			if jobs.job<0: break
			if kind==4 and jobs.stage==1:
				jobs.police.position = Vector3(40,1.32,-30)
				game.car.position = Vector3(-35,1,25)
				jobs.escape = 4.999
			else:
				game.car.position = jobs.target+Vector3.UP
			game.car.linear_velocity = Vector3.ZERO
			for i in 140:
				jobs.tick(1.0/60,kind==6)
				if jobs.job<0 or jobs.stage!=step: break
		check(jobs.job<0 and jobs.result=="Auftrag geschafft",jobs.NAMES[kind])
	game.scan.catalog = [
		{"id":"valentina.stunt.drift","kind":"stuntChallenge","giver":"valentina","level":1,"reward":500,"title":"Drift","stars":0},
		{"id":"valentina.stunt.combo","kind":"stuntChallenge","giver":"valentina","level":2,"reward":1400,"title":"Combo","stars":0}]
	jobs.toggle()
	jobs._choose(6)
	check(not jobs.choices.get_child(0).disabled and jobs.choices.get_child(1).disabled,"Giver levels")
	jobs.start(6,game.scan.catalog[1])
	for i in 3: jobs.tick(1.0/60,true)
	check(jobs.job<0 and jobs.result=="Auftrag geschafft","Drift combo")
	jobs.start(5,{"id":"valentina.race.npc"})
	check(jobs.challenge.rivals.size()==4,"Race participants")
	jobs.tick(0.1,false)
	jobs.cancel()
	game.car.position=Vector3(0,1.32,0)
	jobs.event_delay = 0
	jobs.tick(0.1,false)
	check(jobs.job>=0 and jobs.remaining>54,"World event")
	jobs.start(1)
	check(jobs.remaining==110,"Taxi extra time")
	for a in jobs.route:
		for b in jobs.route:
			check(jobs.taxi_pair[0].distance_to(jobs.taxi_pair[1])>=a.distance_to(b),"Longest taxi route")
	jobs.tick(111,false)
	check(jobs.job<0 and jobs.result=="Zeit abgelaufen","Time limit")
	for i in 5: game.driver.equip(i)
	check(game.driver.owned.size()==5 and game.car.profile=="motorcycle","Shop gear")
	game.scan.points = 750
	jobs.pursue(1)
	jobs.police.position = game.car.position
	jobs.caught = 1.99
	jobs.tick(0.02,false)
	check(game.scan.points==250 and game.scan.cash==0,"Arrest penalty")
	check(game.driver.owned.is_empty() and not game.driver.wings.visible and not game.driver.siren.visible,"Confiscation")
	check(game.car.profile!="motorcycle" and not game.driver.weapons.has("Rakete"),"Bike and rockets")
	jobs.tick(0.1,false)
	check(game.scan.points==250,"Single penalty per arrest")
	jobs.pursue(1)
	jobs.police.position = game.car.position
	jobs.caught = 1.99
	jobs.tick(0.02,false)
	check(game.scan.points==0,"No negative points")
	for lot in get_nodes_in_group("lots"):
		if lot.get_meta("asset").begins_with("House_"):
			jobs._break_house(lot,lot.get_meta("asset"))
			break
	await physics_frame
	print("Gameplay failures: ",failures)
	quit(0 if failures==0 else 1)
