extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _init() -> void:
	run.call_deferred()

func game_for(data: Dictionary, resume := false):
	var scene = load("res://DigitalWorldPrototype.tscn").instantiate()
	scene.scan.load_map(data)
	scene.session.marker = "user://test-salvage"
	scene.session.save_path = "user://test-salvage.json"
	if not resume and FileAccess.file_exists(scene.session.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(scene.session.save_path))
	root.add_child(scene)
	for i in 55: await physics_frame
	scene.driver.switch_mode()
	check(scene.driver.walking,"Start on foot")
	return scene

func run() -> void:
	var game = await game_for({})
	var driver = game.driver
	var traffic = driver.traffic
	var car = traffic.vehicles[0]
	var origin: Vector3 = car.position
	var initial: int = game.scan.cash
	driver.walker.position = origin+Vector3(3.35,-1.23,0)
	driver.walker.rotation.y = PI/2
	driver.attack_target()
	for i in 35: await physics_frame
	check(car.get_meta("impacts")==0,"A swing facing away misses")
	driver.walker.rotation.y = -PI/2+0.32
	for n in 3:
		driver.attack_target()
		driver.attack_target()
		for i in 8: await physics_frame
		check(car.get_meta("impacts")==n,"No hit during windup")
		check(driver.knife.torso.rotation.y< -0.2,"Upper body winds up")
		for i in 27: await physics_frame
		if n<2: check(car.get_meta("impacts")==n+1,"One hit per swing")
	check(not is_instance_valid(car) and traffic.vehicles.size()==3,"Vehicle and collision removed")
	check(traffic.drops.size()==1 and game.scan.cash==initial,"Drop before credit")
	check(not driver.interact.visible,"Destroyed vehicle cannot be taken over")
	driver.walker.position = origin*Vector3(1,0,1)
	for i in 40: await physics_frame
	check(traffic.drops.is_empty() and game.scan.cash==initial+50,"Collect exactly once")
	var lots := get_nodes_in_group("lots")
	check(lots.size()==5,"All coastal storefronts")
	for shop in lots:
		var item := str(shop.get_meta("asset")).right(1).to_int()
		driver.walker.position = shop.get_meta("entrance")+shop.basis.z*2
		for i in 3: await physics_frame
		check(driver.closest==shop and driver.interact.visible,"Reach shop "+str(item))
		check(driver.interact.text.contains(str(driver.PRICE[item])),"Price displayed")
		var before: int = game.scan.cash
		game.scan.cash = 0
		driver.use()
		check(not item in driver.owned and game.scan.cash==0,"Insufficient funds")
		game.scan.cash = before
		driver.use()
		driver.cooldown = 0
		driver.use()
		check(item in driver.owned and game.scan.cash==before-driver.PRICE[item],"Single purchase")
	check(game.car.profile=="motorcycle" and driver.owned.size()==5,"Equip purchases")
	var bike_shop = lots[1]
	var balance: int = game.scan.cash
	game.car.change_vehicle("sedan")
	driver.walker.position = bike_shop.get_meta("entrance")+bike_shop.basis.z*2
	for i in 3: await physics_frame
	driver.use()
	check(game.car.profile=="motorcycle" and game.scan.cash==balance,"Reclaim owned bike without another charge")
	game.reset_player()
	var other = traffic.vehicles[0]
	game.car.position = other.position
	initial = game.scan.cash
	traffic.damage(other,other.position,3)
	for i in 42: await physics_frame
	check(game.scan.cash==initial+50,"Collect from car")
	traffic._salvage(36.0)
	check(traffic.vehicles.size()==3 and traffic.replacements.size()==1,"Respawn only at clear locations")
	game.queue_free()
	await process_frame
	game = await game_for({})
	driver = game.driver
	var bay = driver.traffic.vehicles[0]
	var start: Vector3 = game.car.position
	var goal: Vector3 = bay.position
	driver.walker.position = goal+Vector3.RIGHT*3
	for i in 3: await physics_frame
	driver.use()
	for i in 30: await physics_frame
	check(game.car.position.distance_to(goal)<0.8 and bay.position.distance_to(start)<0.8,"Coast takeover in place")
	check(bay.get_meta("profile")=="sunset_van","Original van remains parked")
	var active_profile: String = game.car.profile
	game.queue_free()
	await process_frame
	game = await game_for({},true)
	check(game.car.position.distance_to(goal)<0.8 and game.car.profile==active_profile,"Resume in claimed vehicle")
	for parked in game.driver.traffic.vehicles:
		check(parked.position.distance_to(goal)>7,"No overlapping spawn on reload")
	game.queue_free()
	await process_frame
	for data in [{"cells":[[0,0]]},{"cells":[[0,0],[0,1],[0,2],[9,9]],"surfaces":[]},{"preset":"living-room"}]:
		game = await game_for(data)
		var count := 0
		for shop in get_nodes_in_group("lots"):
			if not shop.has_meta("entrance"): continue
			count += 1
			var approach: Vector3 = shop.get_meta("entrance")+shop.basis.z*2
			check(game.scan.supported(approach) and approach.x<75,"Reachable shop on connected floor")
		check(count==5,"Five shops on small scans and room")
		check(not game.driver.traffic.vehicles.is_empty(),"Available target on every map")
		game.queue_free()
		await process_frame
	print("Salvage and shops failures: ",failures)
	quit(0 if failures==0 else 1)
