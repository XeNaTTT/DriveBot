extends Node3D
const State = preload("res://scripts/state.gd")
const Life = preload("res://scripts/lifecycle.gd")
const Coast = preload("res://scripts/coast.gd")
const Camper = preload("res://scripts/camper.gd")
var session := Life.new()
var car: Camper
var camera: Camera3D
var arm: SpringArm3D
var hud := CanvasLayer.new()
var speed: Label
var stats: Label
var held := {}
const Pad = preload("res://scripts/rally_controls.gd")
var pad: Pad
var buttons := {}
var inverted := true
var sensitivity := 1.0
var yaw := PI
var slow := 0.0
var elapsed := 0.0
var average := 0.016
var flip_time := 0.0

var scan := preload("res://scripts/scan_world.gd").new()
var jobs
const MissionHUD = preload("res://scripts/mission_hud.gd")
var missions: MissionHUD:
	get:
		if missions==null: missions = MissionHUD.new()
		return missions
static var prefer_coast:=false
var has_scan:=false
var driver
var display_points := 0
var award_time := 0.0

var effects := AudioStreamPlayer.new()
var was_boosting := false

func fx(id: String) -> void:
	if DisplayServer.get_name()=="headless": return
	effects.stream = load("res://data/ar/"+id+".wav")
	effects.play()

func _ready() -> void:
	add_child(effects)
	effects.volume_db = -9
	add_child(hud)
	if not session.initialize():
		var retry := button(session.error,Vector2(120,180),Vector2(730,60))
		retry.pressed.connect(func():
			DirAccess.remove_absolute(ProjectSettings.globalize_path(session.marker))
			get_tree().reload_current_scene())
		return
	scan.read_bridge()
	if not scan.gp.is_empty():
		var director := preload("res://scripts/gp/race_director.gd").new()
		add_child(director)
		session.start()
		session.running = false
		if not director.setup(scan):
			director.queue_free()
			scan.send("back")
		return
	camera = Camera3D.new()
	arm = SpringArm3D.new()
	speed = Label.new()
	stats = Label.new()
	pad = preload("res://scripts/rally_controls.gd").new()
	has_scan=scan.active()
	if has_scan and prefer_coast: scan.use_coast()
	display_points=scan.points
	var city := Coast.new()
	add_child(city)
	if not city.load_world(State.read("res://data/world.json"),scan):
		session.error = "Ungültige Welt"
		push_error(session.error)
		return
	car = Camper.new()
	car.spawn_world = scan
	if scan.active(): car.profile = scan.profile
	add_child(car)
	if car.wheels.size()!=4:
		push_error("Camper requires four wheels")
		return
	if scan.active():
		car.spawn=scan.spawn()
		car.reset_car()
		car.rotation.y=scan.entry_yaw
	elif not car.import_vehicle_state(State.read(session.save_path)): car.reset_car()
	arm.spring_length = 9
	var sphere := SphereShape3D.new()
	sphere.radius = 0.35
	arm.shape = sphere
	arm.add_excluded_object(car.get_rid())
	add_child(arm)
	arm.add_child(camera)
	camera.current = true
	city.style.follow(camera,car)
	camera.near = 0.22 if scan.living_room else 0.08
	snap_camera()
	controls()
	jobs = preload("res://scripts/rally_jobs.gd").new()
	add_child(jobs)
	jobs.setup(self)
	driver = preload("res://scripts/rally_driver.gd").new()
	add_child(driver)
	driver.setup(self)
	add_child(missions)
	missions.setup(self,city)
	relayout()
	get_viewport().size_changed.connect(relayout)
	session.start()
	if scan.arrival_speed>0:
		var yaw = scan.arrival.get("yaw",0)
		if State.number(yaw,-0.25,0.25): car.rotation.y = yaw
		var charge = scan.arrival.get("nos",1)
		if State.number(charge,0,1): car.nos = charge
		driver.wings.visible = scan.arrival.get("wings",false)==true
		driver.siren.visible = scan.arrival.get("siren",false)==true
		car.linear_velocity = car.transform.basis.z*scan.arrival_speed
		snap_camera()
		preload("res://scripts/story_arrival.gd").welcome(self)
	if scan.native_wallet(): scan.send("ready")

func relayout() -> void:
	var size := get_viewport().get_visible_rect().size
	pad.position = Vector2(56,size.y-pad.size.y-17)
	var base := size.y-94
	buttons["DRIFT"].position = Vector2(56,base-100)
	buttons["BREMSE"].position = Vector2(size.x-276,base)
	buttons["NOS"].position = Vector2(size.x-164,base)
	buttons["GAS"].position = Vector2(size.x-106,base)
	if driver:
		driver.attack.position.y = base-96
		driver.attack.position.x = size.x-182
	speed.size.x=size.x-480
	stats.size.x=size.x

func snap_camera() -> void:
	yaw = atan2(car.basis.z.x,car.basis.z.z)+PI
	arm.position = car.position+Vector3.UP*1.35
	if scan.active(): arm.position.y+=1.2
	arm.rotation = Vector3(-0.19,yaw,0)

func button(title:String, p:Vector2, size:Vector2) -> Button:
	var b := Button.new()
	b.text = title
	b.position = p
	b.size = size
	b.focus_mode = Control.FOCUS_NONE
	pad.decorate(b)
	hud.add_child(b)
	return b

func controls() -> void:
	var prefs := ConfigFile.new()
	if prefs.load("user://controls.cfg")==OK:
		inverted = bool(prefs.get_value("steering","inverted",true))
		sensitivity = clampf(float(prefs.get_value("steering","gain",1.0)),0.5,2.0)
	var size := get_viewport().get_visible_rect().size
	hud.add_child(pad)
	for item in [["DRIFT",120],["BREMSE",102],["GAS",60],["NOS",60]]:
		var b := button(item[0],Vector2.ZERO,Vector2(item[1],72))
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		buttons[item[0]] = b
	var reset := button("RESET",Vector2(56,16),Vector2(90,44))
	reset.pressed.connect(reset_player)
	var inv := button("INV ON" if inverted else "INV –",Vector2(154,16),Vector2(86,44))
	inv.pressed.connect(func():
		inverted = not inverted
		prefs.set_value("steering","inverted",inverted)
		prefs.save("user://controls.cfg")
		inv.text = "INV ON" if inverted else "INV –")
	var sense := button("%.1f×" % sensitivity,Vector2(248,16),Vector2(70,44))
	sense.pressed.connect(func():
		sensitivity = 0.5 if sensitivity>=2 else sensitivity+0.5
		sense.text = "%.1f×" % sensitivity
		prefs.set_value("steering","gain",sensitivity)
		prefs.save("user://controls.cfg"))
	var debug := button("FPS",Vector2(size.x-136,16),Vector2(80,44))
	debug.visible=not scan.active()
	debug.pressed.connect(func(): stats.visible = not stats.visible)
	for label in [speed,stats]:
		hud.add_child(label)
		label.add_theme_constant_override("outline_size",6)
		label.add_theme_color_override("font_outline_color",Color("171226"))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.size.x = size.x
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speed.position.y = 13
	speed.position.x = 330
	speed.size.x = size.x-480
	speed.add_theme_font_size_override("font_size",19)
	stats.position.y = 211
	stats.hide()

func _input(e:InputEvent) -> void:
	if not session.running or get_tree().paused: return
	if missions.panel.visible or (jobs and jobs.menu.visible): return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_R: reset_player()
		if e.keycode==KEY_E: driver.switch_mode()
	if e is InputEventScreenTouch:
		_pointer(e.index,e.position,e.pressed,not e.pressed or e.canceled)
	elif e is InputEventScreenDrag:
		_pointer(e.index,e.position,false,false)
	elif e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.device!=InputEvent.DEVICE_ID_EMULATION:
		_pointer(1000,e.position,e.pressed,not e.pressed)
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and e.device!=InputEvent.DEVICE_ID_EMULATION:
		_pointer(1000,e.position,false,false)

func _pointer(id: int, pos: Vector2, down: bool, up: bool) -> void:
	# A release and a new touch can arrive between two physics frames.
	if up and held.get(id)=="BREMSE" and held.values().count("BREMSE")==1:
		car.pedal_down = false
		car.reversing = false
	held.erase(id)
	if pad.pointer(id,pos,down,up) or up: return
	for k in buttons:
		if buttons[k].visible and buttons[k].get_global_rect().has_point(pos):
			held[id] = k
			break

func release_input() -> void:
	held.clear()
	pad.release()
	if car: car.cancel_pedal()

func reset_player() -> void:
	release_input()
	pad.calibrate()
	if driver and driver.walking: driver.enter()
	if jobs and car.damage>0:
		car.damage = 0
		car.refresh_body()
	car.reset_car()
	if missions.m.active: missions.m.reset(Vector2(car.spawn.x,car.spawn.z))
	snap_camera()

func _physics_process(dt:float) -> void:
	if not session.running: return
	if missions.panel.visible or (jobs and jobs.menu.visible): return
	var fingers := held.values()
	var turn := float(Input.is_physical_key_pressed(KEY_A))-float(Input.is_physical_key_pressed(KEY_D))
	var tilt := pad.steering(dt,sensitivity,inverted)
	if turn==0: turn = tilt
	var boost := Input.is_physical_key_pressed(KEY_SHIFT) or "NOS" in fingers
	if driver:
		driver.cooldown -= dt
		if driver.walking:
			driver.walk(dt,turn,Input.is_physical_key_pressed(KEY_W) or pad.stick.y < -0.18,Input.is_physical_key_pressed(KEY_S) or pad.stick.y > 0.18,boost)
			jobs.tick(dt,false)
			return
		driver.drive(dt)
	var old_tier := car.tier
	car.drive(dt,clampf(turn,-1,1),Input.is_physical_key_pressed(KEY_W) or "GAS" in fingers or boost,
		Input.is_physical_key_pressed(KEY_S) or "BREMSE" in fingers,
		Input.is_physical_key_pressed(KEY_SPACE) or "DRIFT" in fingers,boost)
	buttons["BREMSE"].text="REVERSE" if car.stopped() or car.reversing else "BREMSE"
	jobs.tick(dt,car.tier>old_tier)
	if scan.active():
		if car.boosting and not was_boosting: fx("boost")
		was_boosting = car.boosting
		if car.tier>old_tier: fx("trick")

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
	arm.position = arm.position.lerp(car.position+Vector3.UP*(1.35 if not scan.active() else 2.55),1-exp(-16*dt))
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
	speed.text = "%d km/h   NOS %d%%   %s %d" % [car.linear_velocity.length()*3.6,car.nos*100,"TURBO" if car.tier else "DRIFT",maxi(car.tier,car.level())]
	if driver.walking: speed.text = "ZU FUSS · Ausdauer %d%%" % int(driver.endurance*100)
	if scan.native_wallet():
		var cash = JavaScriptBridge.get_interface("window").rallyCash
		if cash is float or cash is int: scan.cash = int(cash)
		var purchase = JavaScriptBridge.get_interface("window").rallyPurchase
		if (purchase is float or purchase is int) and int(purchase)>=0:
			driver.equip(int(purchase))
			JavaScriptBridge.get_interface("window").rallyPurchase = -1
	if scan.active():
		var score = JavaScriptBridge.get_interface("window").rallyScore if OS.has_feature("web") else null
		if score is float and int(score)>scan.points:
			scan.points=int(score)
			award_time=1.6
		display_points=mini(scan.points,display_points+25)
		award_time-=0.12
		var hint := "WOHNZIMMER" if scan.living_room else "AR  /  CYAN PORTAL"
		speed.text+="\n%d PTS · $%d · %s" % [display_points,scan.cash,hint]
	else:
		speed.text+="\n$%d  ·  KÜSTENSTADT" % scan.cash
	speed.modulate = [Color.WHITE,Color("65dfff"),Color("ffb64a"),Color("ef81ff")][maxi(car.tier,car.level())]
	for k in buttons: buttons[k].modulate = Color("efbb89") if k in held.values() else Color.WHITE
	if stats.visible: stats.text = session.diagnostics(average)

func _notification(what:int) -> void:
	if not session or not session.running: return
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT]:
		release_input()
		get_tree().paused = true
		RenderingServer.render_loop_enabled = false
		save_game()
	elif what in [NOTIFICATION_APPLICATION_RESUMED,NOTIFICATION_APPLICATION_FOCUS_IN]:
		pad.calibrate()
		RenderingServer.render_loop_enabled = true
		get_tree().paused = missions.panel.visible or (jobs!=null and (jobs.menu.visible or driver.weapon_wheel.visible))

func _exit_tree() -> void:
	if session.running and is_instance_valid(car): save_game()
	session.running = false

func save_game():
	missions.m.checkpoint()
	if scan.active(): return
	var state:=car.export_vehicle_state()
	state.tuning.engine=missions.original_tune
	session.save(state)

func switch_world():
	prefer_coast=scan.active()
	get_tree().reload_current_scene()
