extends Node3D
const Space = preload("res://scripts/vehicle_space.gd")
const Models = preload("res://scripts/ar_models.gd")
const IDS := ["expressDelivery","taxiRide","vehicleAcquisition","cashTransport","getawayDriver",
	"raceChallenge","stuntChallenge","treasureHunt","roadsideAssistance","precisionDriving"]
const NAMES := ["Expresslieferung","Taxifahrt","Fahrzeugbeschaffung","Geldtransport","Fluchtwagen",
	"Rennen","Stunt-Challenge","Schatzsuche","Pannenhilfe","Präzisionsfahren"]
const STEPS := [
	["Paket abholen","Paket liefern"],
	["Fahrgast abholen · halten","Fahrgast absetzen · halten"],
	["Pickup übernehmen · halten","Zur Garage · halten"],
	["Geld laden · halten","Geld sicher abliefern"],
	["Komplizen abholen","Polizei abschütteln","Versteck erreichen"],
	["Tor 1/5","Tor 2/5","Tor 3/5","Tor 4/5","Ziel"],
	["Drift laden und Turbo auslösen"],
	["Schatz orten"],
	["Am Pannenauto halten und reparieren"],
	["Tor 1/3","Tor 2/3","Tor 3/3","Einparken · halten"]]
const LIMIT := [45,110,75,60,90,50,60,75,60,65]
# A continuous loop on open floor around the table.
const TRACK := [Vector2(36,29),Vector2(-30,34),Vector2(-38,-24),Vector2(0,-34),Vector2(39,-23)]
const EVENTS := [["roadsideBreakdown",8],["droppedCargo",0],["streetRivalChallenge",5],
	["rareVehicleSpotted",2],["quickLift",1],["timedTreasure",7]]
var event_delay := randf_range(90,180)
var template := ""
var wanted := 0
var best_jump := 0.0
var challenge
var main_grid := GridContainer.new()
var choices := GridContainer.new()
var game
var car
var route: Array[Vector3] = []
var marker := Node3D.new()
var prop: Node3D
var police
var stars := 0
var arrests := 0
var taxi_pair: Array[Vector3] = []
var escape := 0.0
var caught := 0.0
var job := -1
var stage := 0
var remaining := 0.0
var clean := true
var hold := 0.0
var result := ""
var notice := 0.0
var target := Vector3.ZERO
var status := Label.new()
var menu := ColorRect.new()
var job_button: Button
var hit_delay := 0.0
var previous_speed := 0.0
var patrol_path := AStar3D.new()
var chase_target := Vector3.ZERO
var chase_delay := 0.0

func setup(scene) -> void:
	game = scene
	car = game.car
	if game.scan.living_room:
		for p in TRACK: route.append(Vector3(p.x,0,p.y))
	else:
		_scan_route()
	_build_paths()
	add_child(marker)
	var ring := TorusMesh.new()
	ring.inner_radius = 3.8
	ring.outer_radius = 4.25
	_shape(marker,ring,Color("ffe175"),Vector3.UP*0.25)
	var beacon := CylinderMesh.new()
	beacon.top_radius = 0.85
	beacon.bottom_radius = 0
	beacon.height = 2
	_shape(marker,beacon,Color("ffb632"),Vector3.UP*5)
	marker.hide()
	job_button = game.button("JOBS",Vector2(56,70),Vector2(90,44))
	job_button.pressed.connect(toggle)
	game.hud.add_child(status)
	status.add_theme_font_size_override("font_size",18)
	status.add_theme_constant_override("outline_size",6)
	status.add_theme_color_override("font_outline_color",Color("171226"))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	status.grow_horizontal = Control.GROW_DIRECTION_BOTH
	status.position.y = 181
	game.hud.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.color = Color("10242cec")
	menu.process_mode = Node.PROCESS_MODE_ALWAYS
	menu.z_index = 20
	var center := CenterContainer.new()
	menu.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(choices)
	choices.columns = 2
	choices.hide()
	var grid := main_grid
	grid.columns = 2
	center.add_child(grid)
	for i in NAMES.size():
		var b := _option(grid,NAMES[i])
		b.disabled = route.size()<2 and i!=6
		b.pressed.connect(_choose.bind(i))
	_option(grid,"Auftrag abbrechen").pressed.connect(cancel)
	_option(grid,"Weiter").pressed.connect(toggle)
	menu.hide()
	if not game.scan.active():
		job_button.hide()
		return
	car.contact_monitor = true
	car.max_contacts_reported = 8
	car.body_entered.connect(_collision)

func _option(grid: GridContainer, title: String) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size = Vector2(259,49)
	b.add_theme_font_size_override("font_size",18)
	game.pad.decorate(b)
	grid.add_child(b)
	return b

func _shape(parent: Node3D, mesh: Mesh, tint: Color, pos: Vector3) -> void:
	var shape := MeshInstance3D.new()
	shape.position = pos
	shape.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.emission_enabled = true
	mat.emission = tint*0.2
	shape.material_override = mat
	parent.add_child(shape)

func _scan_route() -> void:
	# Only offer destinations connected to the entry, never the archived islands.
	var queue := [Vector2i.ZERO]
	var seen := {Vector2i.ZERO:true}
	var index := 0
	while index<queue.size():
		var cell: Vector2i = queue[index]
		index+=1
		for d in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			var next: Vector2i = cell+d
			if game.scan.routable(next) and not seen.has(next):
				seen[next]=true
				queue.append(next)
	var count := mini(queue.size()-1,5)
	for i in count:
		var p: Vector2i = queue[1+floori(float(i)*(queue.size()-1)/count)]
		route.append(Vector3(p.x,0,p.y)*12)

func _build_paths() -> void:
	if game.scan.living_room:
		for i in route.size(): patrol_path.add_point(i,route[i])
		for i in route.size(): patrol_path.connect_points(i,(i+1)%route.size())
	else:
		var ids := {}
		for cell: Vector2i in game.scan.cells:
			if not game.scan.routable(cell): continue
			var id := ids.size()
			ids[cell]=id
			patrol_path.add_point(id,Vector3(cell.x,0,cell.y)*12)
			for d in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				if ids.has(cell+d): patrol_path.connect_points(id,ids[cell+d])

func _categories() -> void:
	choices.hide()
	main_grid.show()

func _choose(kind: int) -> void:
	if game.scan.catalog.is_empty():
		start(kind)
		return
	if OS.has_feature("web"):
		var latest = JavaScriptBridge.get_interface("window").rallyLevels
		if latest is String: game.scan.levels = JSON.parse_string(latest)
	for child in choices.get_children():
		choices.remove_child(child)
		child.queue_free()
	main_grid.hide()
	choices.show()
	for spec in game.scan.catalog:
		if spec.kind!=IDS[kind]: continue
		var locked: bool = game.scan.levels.get(spec.giver,1)<spec.level
		var title: String = spec.title+" · $"+str(int(spec.reward))
		if locked: title = spec.title+" · Lv. "+str(int(spec.level))
		var b := _option(choices,title)
		b.disabled = locked or (not game.scan.living_room and spec.id.get_slice(".",2) in ["jump","record","airtime","cleanLanding","npc"])
		b.pressed.connect(start.bind(kind,spec))
	_option(choices,"Zurück").pressed.connect(_categories)

func toggle() -> void:
	_categories()
	menu.visible = not menu.visible
	game.release_input()
	game.driver.action.visible = not menu.visible
	game.driver.interact.hide()
	game.driver.gear.visible = game.driver.walking and not menu.visible
	game.driver.attack.visible = game.driver.walking and not menu.visible
	get_tree().paused = menu.visible

# The connected route contains at most six waypoints. Use the widest pair
# and make the nearer end the pickup. Keep endpoints stable during the fare.
func taxi_stops() -> Array[Vector3]:
	var stops: Array[Vector3] = []
	var longest := -1.0
	for a in route:
		for b in route:
			var distance := a.distance_squared_to(b)
			if distance>longest:
				longest = distance
				stops.assign([a,b])
	if stops.size()==2 and car.position.distance_squared_to(stops[1])<car.position.distance_squared_to(stops[0]):
		stops.reverse()
	return stops

func start(kind: int, spec := {}) -> void:
	if menu.visible: toggle()
	_clear()
	if kind==1: taxi_pair = taxi_stops()
	job = kind
	stage = 0
	remaining = LIMIT[kind]
	game.fx("tap")
	notice = 0
	clean = true
	template = spec.get("id",IDS[kind])
	wanted = int(spec.get("stars",2 if kind==4 else 0))
	challenge = preload("res://scripts/rally_challenge.gd").new()
	add_child(challenge)
	challenge.setup(car,template,game.scan.living_room,game.scan,route)
	challenge.record = best_jump
	if challenge.variant in ["medium","hard","timetrial"]: remaining *= 0.8
	game.scan.send("job:"+template)
	_next()

func cancel() -> void:
	if menu.visible: toggle()
	_clear()
	game.scan.send("job:cancel")

func _clear() -> void:
	if challenge:
		best_jump = maxf(best_jump,challenge.record)
		challenge.queue_free()
		challenge = null
	job = -1
	marker.hide()
	hold = 0
	if prop: prop.queue_free()
	prop = null
	if police: police.queue_free()
	police = null
	stars = 0
	caught = 0
	escape = 0

func _next() -> void:
	hold = 0
	if prop: prop.queue_free()
	prop = null
	if stage>0: game.fx("pickup")
	if stage>=STEPS[job].size():
		var bonus: bool = remaining>LIMIT[job]*0.5 if job==0 else clean
		game.scan.send("done:"+template+(":clean" if bonus else ":base"))
		game.fx("bank")
		finish("Auftrag geschafft")
		return
	if job==6: return
	if job==4 and stage==1:
		marker.hide()
		pursue(wanted)
		return
	if stage==1 and wanted>0: pursue(wanted)
	var index := stage if job in [5,9] else job*2+stage
	if job==7: index = randi_range(0,route.size()-1)
	target = taxi_pair[stage] if job==1 else route[index%route.size()]
	marker.position = target
	marker.visible = job!=7
	if job in [2,8] and stage==0:
		var slots := [target+Vector3.UP*1.32]
		for p in route: slots.append(p+Vector3.UP*1.32)
		var spot := Space.choose(slots,Space.occupied(self),game.scan)
		if not spot.is_finite(): return
		target = spot-Vector3.UP*1.32
		marker.position = target
		prop = Models.parked("pickup" if job==2 else "sedan")
		add_child(prop)
		Space.register(prop,spot)

func finish(text: String) -> void:
	result = text
	notice = 3
	_clear()

func pursue(level: int) -> void:
	if route.size()<2: return
	game.fx("siren")
	stars = mini(5,stars+level)
	escape = 0
	if police: return
	var slots := []
	for p in route:
		if p.distance_to(car.position)>24: slots.append(p+Vector3.UP*1.32)
	for p in route: slots.append(p+Vector3.UP*1.32)
	var spot := Space.choose(slots,Space.occupied(self),game.scan)
	if not spot.is_finite():
		stars = 0
		return
	police = preload("res://scripts/rally_patrol.gd").new()
	add_child(police)
	police.build(stars)
	Space.register(police,spot)
	chase_delay = 0

func _chase(dt: float) -> void:
	if not police: return
	chase_delay -= dt
	var player: Vector3 = game.driver.walker.position if game.driver.walking else car.position
	police.track(dt,player,stars)
	var distance: float = player.distance_to(police.position)
	if chase_delay<=0:
		chase_delay = 0.3
		var path := patrol_path.get_point_path(patrol_path.get_closest_point(police.position),patrol_path.get_closest_point(player))
		chase_target = player if path.size()<2 or distance<16 else path[1]
		chase_target.y = 1.32
	police.approach(chase_target,distance,game.driver.walking,10+stars*2,dt)
	var near: bool = distance<(5.5 if game.driver.walking else 7.5)
	var stopped: bool = game.driver.walking or car.linear_velocity.length()<2
	caught = caught+dt if near and stopped else 0
	escape = escape+dt if distance>22 else 0
	if caught>2:
		arrests += 1
		var lost := mini(500,game.scan.points)
		game.scan.points -= lost
		game.display_points = game.scan.points
		game.scan.cash = 0
		game.driver.confiscate()
		game.scan.send("arrest:"+str(arrests))
		finish("Erwischt · Geld und Käufe weg · −%d PTS" % lost)
		game.reset_player()
	elif escape>=5:
		police.queue_free()
		end_chase()

func end_chase() -> void:
	police = null
	stars = 0
	caught = 0
	escape = 0
	if job==4 and stage==1:
		stage+=1
		_next()

func hit_patrol(unit: Node, impact: Vector3, strength: int) -> void:
	if not is_instance_valid(unit) or unit!=police: return
	police.impacts += strength
	caught = 0
	game.driver.traffic.Loot.sparks(self,impact)
	game.fx("crunch")
	if police.impacts<3:
		police.model.get_child(0).rotation.x = 0.045*police.impacts
		notify("Streifenwagen · %d/3 Treffer" % police.impacts)
		return
	game.driver.traffic.wreck(police,police.model)
	end_chase()

func _collision(other: Node) -> void:
	if hit_delay>0 or previous_speed<9: return
	if other==police:
		hit_patrol.call_deferred(other,car.position.lerp(other.position,0.5),3 if previous_speed>=23 else 1)
	elif car.linear_velocity.length()>previous_speed-2 and not other.has_meta("asset"): return
	game.fx("crunch")
	hit_delay = 0.65
	clean = false
	car.damage = minf(1,car.damage+previous_speed*0.009)
	car.refresh_body()
	if other.has_meta("asset") and previous_speed>=16:
		pursue(1)
		var id: String = other.get_meta("asset")
		if id.begins_with("House_"): _break_house.call_deferred(other,id)
	if car.damage>=1:
		finish("Totalschaden · RESET für Reparatur")

func _break_house(other: StaticBody3D, id: String) -> void:
	var model: MeshInstance3D = other.get_meta("model")
	for mesh in Models.parts(id+"_fractured"):
		var bounds: AABB = mesh.get_aabb()
		var piece := RigidBody3D.new()
		add_child(piece)
		piece.global_position = model.to_global(bounds.get_center())
		piece.rotation = model.global_rotation
		var visual := MeshInstance3D.new()
		visual.mesh = mesh
		visual.scale = model.global_basis.get_scale()
		visual.position = -bounds.get_center()*visual.scale
		piece.add_child(visual)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = (bounds.size*visual.scale).max(Vector3.ONE*0.1)
		shape.shape = box
		piece.add_child(shape)
		piece.linear_velocity = Vector3(randf_range(-4,4),6,randf_range(-4,4))
		get_tree().create_timer(4).timeout.connect(piece.queue_free)
	model.queue_free()
	other.queue_free()

func tick(dt: float, turbo: bool) -> void:
	if menu.visible: return
	hit_delay -= dt
	notice -= dt
	previous_speed = car.linear_velocity.length()
	_chase(dt)
	if not game.missions.m.active and job<0 and stars==0 and route.size()>=2 and not game.driver.walking:
		event_delay -= dt
		if event_delay<=0:
			event_delay = randf_range(90,180)
			var event: Array = EVENTS.pick_random()
			start(event[1],{"id":event[0]})
			remaining = 55
			notify("Spontanes Ereignis")
	var line := result if notice>0 else ""
	if car.damage>0 and notice<=0: line = "Schaden %d%%" % int(car.damage*100)
	if stars:
		var chase := "★".repeat(stars)+"   Flucht %d/5" % int(escape)
		line = chase+"   "+line if notice>0 and job<0 else chase
	if job>=0:
		remaining -= dt
		if remaining<=0:
			finish("Zeit abgelaufen")
			return
		if challenge.lost_race(dt,route):
			finish("Rennen verloren")
			return
		var diff: Vector3 = target-car.position
		diff.y = 0
		var local: Vector3 = car.global_basis.inverse()*diff
		var angle := atan2(-local.x,local.z)
		var arrow: String = ["↑","↗","→","↘","↓","↙","←","↖"][posmod(roundi(angle*4/PI),8)]
		var distance := diff.length()
		var nav := "%s %d m" % [arrow,ceil(distance)]
		if job==7: marker.visible = distance<14
		if job==6 or (job==4 and stage==1): nav = ""
		line = "%s   %s   %ds   %s" % [STEPS[job][stage],nav,ceil(remaining),line]
		var near: bool = distance<4.4 and not game.driver.walking
		var stop := job in [1,2,8] or (job in [3,4] and stage==0) or (job==9 and stage==3)
		var required := 2.2 if job==8 else 0.55
		hold = hold+dt if near and previous_speed<1.6 else 0
		if near and stop: line += "  %d%%" % mini(100,int(hold*100/required))
		var reached := near and (not stop or hold>=required)
		if job==6: reached = challenge.stunt(dt,turbo)
		if job==9: reached = challenge.precision(distance,stage) and reached
		if not challenge.hint.is_empty(): line = challenge.hint+"   %ds" % ceil(remaining)
		if job==2 and stage==1 and stars>0: reached = false
		if job==4 and stage==1: reached = false
		if reached:
			if job==2 and stage==0: car.change_vehicle("pickup")
			stage+=1
			_next()
	status.text = line

func notify(text: String) -> void:
	result = text
	notice = 2.5
