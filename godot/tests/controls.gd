extends SceneTree
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _init() -> void:
	run.call_deferred()

func touch(game, index: int, p: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = p
	event.pressed = down
	game._input(event)

func run() -> void:
	var game = load("res://DigitalWorldPrototype.tscn").instantiate()
	game.session.marker = "user://control-test"
	game.session.save_path = "user://control-test.json"
	root.add_child(game)
	for i in 55: await physics_frame
	var pad = game.pad
	check(not game.buttons.has("<") and not game.buttons.has(">"),"no arrow buttons")
	pad.sample(1,0.6)
	var turn: float = pad.steering(0.016,1,true)
	check(turn<0 and turn> -0.6 and not pad.visible,"filtered tilt")
	check(pad.steering(0.016,1,false)>0,"inversion")
	pad.sample(1,-1.0)
	check(pad.steering(0.32,1,true)==0 and pad.visible,"stale sensor releases steering")
	var center: Vector2 = pad.get_global_rect().get_center()
	touch(game,3,center+Vector2.LEFT*32,true)
	touch(game,4,game.buttons["GAS"].get_global_rect().get_center(),true)
	check(pad.steering(0.016,1,true)>0.8 and game.held.get(4)=="GAS","simultaneous pad and throttle")
	game.release_input()
	check(pad.stick==Vector2.ZERO and game.held.is_empty(),"input release")
	game.driver.switch_mode()
	check(game.driver.walking and not game.buttons["GAS"].visible,"coast pedestrian")
	var start: Vector3 = game.driver.walker.position
	center = pad.get_global_rect().get_center()
	touch(game,2,center,true)
	var drag := InputEventScreenDrag.new()
	drag.index = 2
	drag.position = center+Vector2.UP*48
	root.push_input(drag,true)
	for i in 20: await physics_frame
	touch(game,2,center,false)
	check(game.driver.walker.position.z>start.z+0.5,"walk with stick")
	touch(game,5,center+Vector2.LEFT*78,true)
	drag.index=5
	game._input(drag)
	check(pad.finger==5 and pad.stick.y< -0.8,"drag into walking stick")
	touch(game,5,center,false)
	start = game.driver.walker.position
	touch(game,6,center+Vector2.RIGHT*48,true)
	touch(game,7,game.buttons["NOS"].get_global_rect().get_center(),true)
	for i in 12: await physics_frame
	check(game.driver.walker.position.x<start.x-1.6,"horizontal stick moves relative to camera with sprint")
	touch(game,6,center,false)
	touch(game,7,center,false)
	game.driver.switch_mode()
	check(not game.driver.walking and game.buttons["GAS"].visible,"coast re-entry")
	pad.sample(2,-0.8)
	for i in 5: await physics_frame
	check(game.car.steering>0,"tilt reaches wheels")
	game.reset_player()
	check(pad.filtered==0 and pad.finger<0,"reset")
	var car=game.car
	for i in 80: await physics_frame
	var brake:Vector2=game.buttons.BREMSE.get_global_rect().get_center()
	touch(game,0,game.buttons.GAS.get_global_rect().get_center(),true)
	for i in 70: await physics_frame
	touch(game,0,brake,false)
	check(car.linear_velocity.z>3 and game.buttons.BREMSE.text=="BREMSE","moving forward")
	touch(game,0,brake,true)
	for i in 180: await physics_frame
	check(car.stopped() and game.buttons.BREMSE.text=="REVERSE","stop and change label")
	check(not car.reversing and car.engine_force==0,"holding brake cannot reverse")
	# On touch screens a new tap can arrive before another physics tick.
	touch(game,0,brake,false)
	car.sleeping=true
	touch(game,0,brake,true)
	for i in 35: await physics_frame
	check(car.reversing and car.linear_velocity.z< -0.5,"reverse on new press")
	touch(game,0,brake,false)
	await physics_frame
	touch(game,0,brake,true)
	for i in 120: await physics_frame
	touch(game,0,brake,false)
	print("Controls failures ",failures)
	quit(0 if failures==0 else 1)
