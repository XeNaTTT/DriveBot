extends SceneTree
var errors:=0
func check(ok:bool,what:String):
	if not ok:
		push_error(what)
		errors+=1

func touch(game,index:int,at:Vector2,pressed:bool):
	var event:=InputEventScreenTouch.new()
	event.index=index
	event.position=at
	event.pressed=pressed
	game._input(event)

func _initialize():
	run.call_deferred()

func run():
	var game=preload("res://DigitalWorldPrototype.tscn").instantiate()
	game.session.save_path="user://controls-test.json"
	game.session.marker="user://controls-boot"
	root.add_child(game)
	game.reset_player()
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
	touch(game,0,brake,false)
	await physics_frame
	touch(game,0,brake,true)
	for i in 35: await physics_frame
	check(car.reversing and car.linear_velocity.z< -0.5,"reverse on new press")
	touch(game,0,brake,false)
	await physics_frame
	touch(game,0,brake,true)
	for i in 120: await physics_frame
	touch(game,0,brake,false)
	game.switch_requested=true
	for i in 3: await physics_frame
	var walker=game.walker
	check(walker.visible and car.freeze,"exit")
	var origin:Vector3=walker.position
	var center:Vector2=walker.pad.get_global_rect().get_center()
	touch(game,1,center,true)
	var drag:=InputEventScreenDrag.new()
	drag.index=1
	drag.position=center+Vector2.UP*100
	game._input(drag)
	touch(game,2,center,false)
	for i in 20: await physics_frame
	check(walker.position.z>origin.z+1,"walk camera forward")
	touch(game,1,drag.position,false)
	for i in 5: await physics_frame
	check(walker.stick==Vector2.ZERO and walker.velocity.length()<0.1,"release")
	game.switch_requested=true
	for i in 3: await physics_frame
	check(not walker.visible and not car.freeze and game.buttons.GAS.visible,"re-enter")
	game.scan.cells={Vector2i.ZERO:true}
	car.spawn=Vector3(0,1.4,-3)
	game.reset_player()
	for i in 90: await physics_frame
	game.switch_requested=true
	for i in 4: await physics_frame
	check(walker.visible,"exit on small scan")
	touch(game,3,center+Vector2.UP*60,true)
	for i in 150: await physics_frame
	check(game.scan.supported(walker.position) and walker.position.z>4,"scan boundary")
	game.notification(MainLoop.NOTIFICATION_APPLICATION_PAUSED)
	game.notification(MainLoop.NOTIFICATION_APPLICATION_RESUMED)
	check(walker.finger==-1 and walker.stick==Vector2.ZERO,"pause cancels stick")
	game.reset_player()
	check(not walker.visible and not car.freeze,"reset on foot")
	print("Controls failures: ",errors)
	quit(1 if errors else 0)
