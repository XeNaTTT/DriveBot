extends Node3D
const State = preload("res://scripts/state.gd")
const Life = preload("res://scripts/lifecycle.gd")
const Coast = preload("res://scripts/coast.gd")
const Camper = preload("res://scripts/camper.gd")
var session := Life.new()
var car: Camper
var walker:=preload("res://scripts/walker.gd").new()
var interaction:Button
var switch_requested:=false
var camera := Camera3D.new()
var arm := SpringArm3D.new()
var hud := CanvasLayer.new()
var speed := Label.new()
var stats := Label.new()
var held := {}
var buttons := {}
var inverted := true
var sensitivity := 1.0
var yaw := PI
var slow := 0.0
var elapsed := 0.0
var average := 0.016
var flip_time := 0.0

static var prefer_coast := false
var has_scan := false
var scan := preload("res://scripts/scan_world.gd").new()
var missions := preload("res://scripts/mission_hud.gd").new()
var display_points := 0
var award_delta:=0
var award_time := 0.0

func _ready() -> void:
	add_child(hud)
	if not session.initialize():
		var retry := button(session.error,Vector2(120,180),Vector2(730,60))
		retry.pressed.connect(func():
			DirAccess.remove_absolute(ProjectSettings.globalize_path(session.marker))
			get_tree().reload_current_scene())
		return
	scan.read_bridge()
	has_scan=not scan.cells.is_empty()
	if prefer_coast: scan.cells.clear()
	display_points=scan.points
	var city := Coast.new()
	add_child(city)
	if not city.load_world(State.read("res://data/world.json"),scan):
		session.error = "Ungültige Welt"
		push_error(session.error)
		return
	car = Camper.new()
	add_child(car)
	if car.wheels.size()!=4:
		push_error("Camper requires four wheels")
		return
	if not scan.cells.is_empty():
		car.scan_mode=true
		car.spawn=Vector3(0,1.4,-3)
		car.reset_car()
		scan.send("ready")
	elif not car.import_vehicle_state(State.read(session.save_path)): car.reset_car()
	arm.spring_length = 9
	var sphere := SphereShape3D.new()
	sphere.radius = 0.35
	arm.shape = sphere
	arm.add_excluded_object(car.get_rid())
	add_child(arm)
	arm.add_child(camera)
	camera.current = true
	camera.near = 0.08
	snap_camera()
	add_child(walker)
	walker.collision_layer=0
	arm.add_excluded_object(walker.get_rid())
	hud.add_child(walker.pad)
	controls()
	relayout()
	add_child(missions)
	missions.setup(self,city)
	get_viewport().size_changed.connect(relayout)
	session.start()

func relayout() -> void:
	var size := get_viewport().get_visible_rect().size
	walker.pad.position=Vector2(56,size.y-178)
	interaction.position=Vector2(size.x/2-80,size.y-78)
	for title in buttons:
		var b:Button=buttons[title]
		b.position.y=size.y-94-(82 if title in ["NOS","DRIFT"] else 0)
		if title in ["BREMSE","GAS","NOS"]: b.position.x=size.x-(266 if title=="BREMSE" else 158)
	speed.size.x=size.x-320
	stats.size.x=size.x

func snap_camera() -> void:
	yaw = atan2(car.basis.z.x,car.basis.z.z)+PI
	arm.position = car.position+Vector3.UP*1.35
	if not scan.cells.is_empty(): arm.position.y+=1.2
	arm.rotation = Vector3(-0.19,yaw,0)

func button(title:String, p:Vector2, size:Vector2) -> Button:
	var b := Button.new()
	b.text = title
	b.position = p
	b.size = size
	b.focus_mode = Control.FOCUS_NONE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("201431dd")
	style.set_corner_radius_all(16)
	style.set_border_width_all(2)
	style.border_color = Color("65ffde")
	style.shadow_size = 3
	b.add_theme_stylebox_override("normal",style)
	b.add_theme_font_size_override("font_size",18)
	hud.add_child(b)
	return b

func controls() -> void:
	var prefs := ConfigFile.new()
	if prefs.load("user://controls.cfg")==OK:
		sensitivity = clampf(float(prefs.get_value("steering","gain",1.0)),0.5,2.0)
	var size := get_viewport().get_visible_rect().size
	var y := size.y-94
	for item in [["DRIFT",56,y-82],["<",56,y],[">",164,y],["BREMSE",size.x-266,y],["GAS",size.x-158,y],["NOS",size.x-158,y-82]]:
		var b := button(item[0],Vector2(item[1],item[2]),Vector2(102,72))
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		buttons[item[0]] = b
	interaction=button("Aussteigen",Vector2.ZERO,Vector2(160,54))
	interaction.disabled=true
	interaction.pressed.connect(func(): switch_requested=true)
	var reset := button("RESET",Vector2(56,16),Vector2(90,44))
	reset.pressed.connect(reset_player)
	var inv := button("INV ON",Vector2(154,16),Vector2(86,44))
	inv.pressed.connect(func():
		inverted = not inverted
		inv.text = "INV ON" if inverted else "INV –")
	var sense := button("%.1f×" % sensitivity,Vector2(248,16),Vector2(70,44))
	sense.pressed.connect(func():
		sensitivity = 0.5 if sensitivity>=2 else sensitivity+0.5
		sense.text = "%.1f×" % sensitivity
		prefs.set_value("steering","gain",sensitivity)
		prefs.save("user://controls.cfg"))
	var debug := button("FPS",Vector2(size.x-136,16),Vector2(80,44))
	debug.visible=not has_scan
	debug.pressed.connect(func(): stats.visible = not stats.visible)
	for label in [speed,stats]:
		hud.add_child(label)
		label.add_theme_constant_override("outline_size",6)
		label.add_theme_color_override("font_outline_color",Color("171226"))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.size.x = size.x
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speed.position.y = 19
	speed.position.x = 180
	speed.size.x = size.x-320
	speed.add_theme_font_size_override("font_size",23)
	stats.position.y = 68
	stats.hide()

func _input(e:InputEvent) -> void:
	if not session.running or get_tree().paused or missions.panel.visible: return
	if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_R: reset_player()
	if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_E: switch_requested=true
	if walker.visible:
		walker.input(e)
		return
	if e is InputEventScreenTouch or e is InputEventScreenDrag:
		held.erase(e.index)
		if e is InputEventScreenTouch and not e.pressed: return
		for k in buttons:
			if buttons[k].get_global_rect().has_point(e.position):
				held[e.index] = k
				break

func reset_player() -> void:
	if missions.panel.visible: return
	if walker.visible: enter_car()
	if missions.m.active: missions.m.reset(Vector2(car.spawn.x,car.spawn.z))
	held.clear()
	car.reset_car()
	snap_camera()

func _physics_process(dt:float) -> void:
	if not session.running: return
	if missions.panel.visible: return
	if switch_requested:
		switch_requested=false
		if walker.visible:
			if walker.position.distance_to(car.position)<4.6: enter_car()
		elif car.stopped() and walker.spawn(car,scan):
			cancel_controls()
			car.freeze=true
			for b in buttons.values(): b.hide()
			interaction.text="Einsteigen"
			missions.hide()
	if walker.visible:
		walker.walk(dt,camera.global_basis,scan)
		var nearby:=walker.position.distance_to(car.position)<4.6
		interaction.disabled=not nearby
		interaction.text="Einsteigen" if nearby else "Zum Wagen · %d m" % ceil(walker.position.distance_to(car.position))
		arm.position=walker.position+Vector3.UP*1.65
		arm.spring_length=5.5
		arm.rotation.x=-0.32
		camera.fov=66
		return
	var fingers := held.values()
	var turn := float(Input.is_physical_key_pressed(KEY_A) or "<" in fingers)-float(Input.is_physical_key_pressed(KEY_D) or ">" in fingers)
	if turn==0 and OS.has_feature("ios"):
		var tilt := Input.get_gravity().x/4.5
		if absf(tilt)>0.06: turn = tilt*sensitivity*(-1 if inverted else 1)
	var boost := Input.is_physical_key_pressed(KEY_SHIFT) or "NOS" in fingers
	var old_tier := car.tier
	car.drive(dt,clampf(turn,-1,1),Input.is_physical_key_pressed(KEY_W) or "GAS" in fingers or boost,
		Input.is_physical_key_pressed(KEY_S) or "BREMSE" in fingers,
		Input.is_physical_key_pressed(KEY_SPACE) or "DRIFT" in fingers,boost)
	interaction.disabled=not car.stopped()
	buttons["BREMSE"].text="REVERSE" if car.stopped() or car.reversing else "BREMSE"
	if not scan.cells.is_empty():
		if not scan.supported(car.position):
			scan.armed=false
			reset_player()
			return
		if missions.m.active:
			scan.armed=false
			scan.previous=car.position
		elif scan.crossed(car.position): scan.send("back")
		if car.tier>old_tier: scan.send("turbo")
	flip_time = flip_time+dt if car.basis.y.y<0.25 and car.linear_velocity.length()<1 else 0
	if flip_time>2:
		flip_time = 0
		reset_player()
	missions.drive(dt)
	var forward := car.basis.z
	if car.basis.y.y>0.45: yaw = lerp_angle(yaw,atan2(forward.x,forward.z)+PI,1-exp(-5*dt))
	var velocity := car.linear_velocity.length()
	arm.rotation = Vector3(-0.19,yaw,0)
	arm.position = arm.position.lerp(car.position+Vector3.UP*(1.35 if scan.cells.is_empty() else 2.55),1-exp(-16*dt))
	arm.spring_length = lerpf(arm.spring_length,8.5+minf(4,velocity*0.11),1-exp(-4*dt))
	camera.fov = lerpf(camera.fov,78 if car.boosting or car.tier>0 else 66,1-exp(-5*dt))

func _process(dt:float) -> void:
	if not session.running: return
	elapsed += dt
	average = lerpf(average,dt,0.07)
	slow = slow+dt if average>0.023 else 0
	if slow>4: Engine.max_fps = 30
	if elapsed<0.12: return
	elapsed = 0
	if walker.visible:
		speed.text="ZU FUSS"
		return
	speed.text = "%d km/h   NOS %d%%   %s %d" % [car.linear_velocity.length()*3.6,car.nos*100,"TURBO" if car.tier else "DRIFT",maxi(car.tier,car.level())]
	if not scan.cells.is_empty():
		var score = JavaScriptBridge.get_interface("window").rallyScore if OS.has_feature("web") else null
		if score is float and int(score)>scan.points:
			award_delta=int(score)-scan.points
			scan.points=int(score)
			award_time=1.6
		display_points=mini(scan.points,display_points+25)
		award_time-=0.12
		speed.text+="\n%d PTS   %s" % [display_points,"+%d" % award_delta if award_time>0 else "AR  /  CYAN PORTAL"]
	speed.modulate = [Color.WHITE,Color("65dfff"),Color("ffb64a"),Color("ef81ff")][maxi(car.tier,car.level())]
	for k in buttons: buttons[k].modulate = Color("ff60af") if k in held.values() else Color.WHITE
	if stats.visible: stats.text = session.diagnostics(average)

func _notification(what:int) -> void:
	if not session or not session.running: return
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		cancel_controls()
		get_tree().paused = true
		RenderingServer.render_loop_enabled = false
		save_game()
	elif what in [NOTIFICATION_APPLICATION_RESUMED,NOTIFICATION_APPLICATION_FOCUS_IN]:
		RenderingServer.render_loop_enabled = true
		get_tree().paused = false

func _exit_tree() -> void:
	if session.running and is_instance_valid(car): save_game()
	session.running = false

func save_game():
	missions.m.checkpoint()
	var state:=car.export_vehicle_state()
	state.tuning.engine=missions.original_tune
	if not car.scan_mode: session.save(state)

func switch_world():
	prefer_coast=not scan.cells.is_empty()
	get_tree().reload_current_scene()

func cancel_controls():
	held.clear()
	walker.release()
	switch_requested=false
	car.cancel_pedal()

func enter_car():
	cancel_controls()
	walker.hide()
	walker.pad.hide()
	car.freeze=false
	for b in buttons.values(): b.show()
	interaction.text="Aussteigen"
	interaction.disabled=true
	missions.show()
	snap_camera()
