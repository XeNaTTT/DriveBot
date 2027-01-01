extends SceneTree
const Manager=preload("res://scripts/mission_manager.gd")
var failures:=0
func check(ok:bool,message:String):
	if not ok:
		failures+=1
		push_error(message)

func _initialize():
	run.call_deferred()

func campaign(cells:Dictionary):
	var m:=Manager.new()
	m.progress.path="user://test-missions-%d.json" % Time.get_ticks_usec()
	m.setup(cells)
	check(not m.unlocked(1),"locked")
	for n in 9:
		check(m.unlocked(n),"unlock %d" % n)
		m.start(n,Vector2.ZERO)
		var count:=0
		while m.active and count<25:
			var step:Dictionary=m.steps[m.index]
			var p:Vector2=step.pos
			if m.map.scan: check(m.map.connected.has(Vector2i((p/12).round())),"disconnected")
			var turbo:=2 if step.kind in ["drift","boost"] else 0
			if step.kind=="drift": m.tick(0.1,p,20,0,false,2)
			m.tick(1.1,p,0 if step.kind=="park" else 22,turbo,true,2)
			count+=1
		check(not m.active and m.index==m.steps.size(),"finish %d" % n)
	check(m.points()==11000,"points")
	check(m.progress.data.records.size()==3,"records")
	m.start(0,Vector2.ZERO)
	m.reset(Vector2.ZERO)
	m.finish(true)
	check(m.points()==11000 and m.result.contains("+0 PTS"),"no duplicate reward")
	check(m.progress.data.stars["0"]==3,"retain best stars")
	m.start(0,Vector2.ZERO)
	m.tick(0.1,m.steps[0].pos,0,0,false,0)
	var other:=Manager.new()
	other.progress.path=m.progress.path
	other.setup({Vector2i.ZERO:true})
	other.start(0,Vector2.ZERO,0,false,true)
	check(other.index==1 and other.points()==11000,"restore")
	m.start(3,Vector2.ZERO)
	m.tick(m.limit+1,Vector2.ZERO,0,0,false,0)
	check(not m.active and m.result=="Zeit abgelaufen","timeout")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(m.progress.path))

func run():
	campaign({})
	campaign({Vector2i.ZERO:true})
	campaign({Vector2i.ZERO:true,Vector2i.RIGHT:true,Vector2i(1,1):true,Vector2i(2,1):true,Vector2i(99,99):true})
	var large:={}
	for x in range(-2,3):
		for z in range(-4,5): large[Vector2i(x,z)]=true
	campaign(large)
	var placement:=preload("res://scripts/mission_placement.gd").new({Vector2i.ZERO:true,Vector2i.UP:true,Vector2i(1,-1):true})
	check(placement.route(Vector2.ZERO,Vector2(12,-12))==[Vector2(0,-12),Vector2(12,-12)],"turn guidance")
	var game=preload("res://DigitalWorldPrototype.tscn").instantiate()
	game.session.save_path="user://test-drive.json"
	game.session.marker="user://test-boot"
	game.missions.m.progress.path="user://test-hud.json"
	root.add_child(game)
	await process_frame
	var ui=game.missions
	ui.menu()
	ui.select(0)
	await process_frame
	check(paused,"menu pause")
	check(not game.hud.visible and not ui.menu_button.visible,"briefing hides controls")
	ui.launch(false)
	await physics_frame
	check(ui.m.active and not paused,"launch")
	await process_frame
	check(game.hud.visible and ui.status.visible,"driving HUD restored")
	for button in game.buttons.values()+[ui.menu_button,ui.hint,game.driver.action,game.speed]:
		check(not ui.status.get_global_rect().intersects(button.get_global_rect()),"mission status clear of controls")
	ui.menu()
	var elapsed:float=ui.m.elapsed
	await physics_frame
	check(ui.m.elapsed==elapsed,"paused timer")
	ui.abort()
	check(not ui.m.active and not ui.panel.visible,"abort")
	for n in 9:
		ui.select(n)
		ui.launch(false)
		for step in ui.m.steps: ui.fx.show_target(step)
		ui.m.finish(true)
		ui.outcome()
		await process_frame
		check(ui.panel.visible and paused,"result overlay")
		check(not game.hud.visible and not ui.status.visible,"results hide driving HUD")
		ui.close()
	check(ui.fx.painted and game.car.tune==ui.original_tune,"final look and tuning")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ui.m.progress.path))
	print("Mission checks: ",failures," failures")
	quit(1 if failures else 0)
