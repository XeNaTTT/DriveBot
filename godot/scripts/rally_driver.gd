extends Node3D
const Models = preload("res://scripts/ar_models.gd")
const Stores = preload("res://scripts/storefronts.gd")
const GOODS = Stores.GOODS
const PRICE = Stores.PRICE
var knife := preload("res://scripts/knife_swing.gd").new()
var game
var car
var walker := CharacterBody3D.new()
var animator: AnimationPlayer
var walking := false
var weapons := ["Messer"]
var selected := 0
var gear: Button
var attack: Button
var weapon_wheel := ColorRect.new()
var pickup: Node3D
var action: Button
var interact: Button
var closest: StaticBody3D
var owned := []
var siren := Node3D.new()
var wings := Node3D.new()
var cooldown := 0.0
var endurance := 1.0
var traffic := preload("res://scripts/rally_traffic.gd").new()

func setup(scene) -> void:
	game = scene
	car = game.car
	add_child(walker)
	walker.floor_snap_length = 0.3
	var hull := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.height = 3.2
	shape.radius = 0.52
	hull.shape = shape
	hull.position.y = 1.6
	walker.add_child(hull)
	var skin := preload("res://data/props/Driver.glb").instantiate() as Node3D
	walker.add_child(skin)
	var cloth := Models.material("704daabc19db24d8")
	for part in skin.find_children("*","MeshInstance3D",true,false):
		part.material_override = cloth
	animator = skin.find_child("AnimationPlayer",true,false) as AnimationPlayer
	for clip in ["Idle","Walk","Run"]:
		animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	animator.play("Idle")
	var upper := Node3D.new()
	walker.add_child(upper)
	var right := Node3D.new()
	var left := Node3D.new()
	upper.add_child(right)
	upper.add_child(left)
	right.position = Vector3(-0.22,1.31,0)
	left.position = Vector3(0.22,1.31,0)
	knife.attach_to(upper,right,left)
	walker.scale = Vector3.ONE*1.65
	walker.hide()
	walker.process_mode = Node.PROCESS_MODE_DISABLED
	action = game.button("Aussteigen",Vector2(56,124),Vector2(140,46))
	action.pressed.connect(switch_mode)
	interact = game.button("",Vector2(56,178),Vector2(182,46))
	interact.pressed.connect(use)
	interact.hide()
	car.add_child(siren)
	car.add_child(wings)
	siren.hide()
	wings.hide()
	for side in [-1,1]:
		var bar := BoxMesh.new()
		bar.size = Vector3(0.7,0.2,0.36)
		game.jobs._shape(siren,bar,Color("108bff") if side<0 else Color("ff2020"),Vector3(side*0.36,2.1,0))
	var wing := BoxMesh.new()
	wing.size = Vector3(9,0.14,1.3)
	game.jobs._shape(wings,wing,Color("55e4d7"),Vector3(0,1.8,0))
	add_child(traffic)
	traffic.setup(game)
	for item in game.scan.gear.duplicate():
		if int(item)!=1: equip(int(item))
		elif not 1 in owned: owned.append(1)
	gear = game.button("Ausrüstung",Vector2(205,124),Vector2(138,46))
	gear.pressed.connect(show_gear)
	attack = game.button("Messer",Vector2(56,game.get_viewport().get_visible_rect().size.y-176),Vector2(126,72))
	attack.pressed.connect(attack_target)
	gear.hide()
	attack.hide()
	game.hud.add_child(weapon_wheel)
	weapon_wheel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	weapon_wheel.process_mode = Node.PROCESS_MODE_ALWAYS
	weapon_wheel.z_index = 25
	weapon_wheel.color = Color("110924dd")
	weapon_wheel.hide()
	if not game.jobs.route.is_empty() or not game.scan.active():
		pickup = Node3D.new()
		add_child(pickup)
		pickup.position = (game.jobs.route[-1] if not game.jobs.route.is_empty() else Vector3(6,0,9))+Vector3.UP*0.035
		var rifle := preload("res://data/props/Rifle.glb").instantiate() as Node3D
		rifle.scale = Vector3.ONE*2.35
		rifle.rotation.y = 0.42
		pickup.add_child(rifle)
		var label := Label3D.new()
		label.text = "GEWEHR"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.025
		label.position.y = 1.4
		pickup.add_child(label)

func _supported(p: Vector3) -> bool:
	if game.scan.active(): return game.scan.supported(p)
	return absf(p.x)<43 and absf(p.z)<57 and p.y > -1

func switch_mode() -> void:
	if game.jobs.menu.visible: return
	if walking:
		if walker.position.distance_to(car.position)>6:
			game.jobs.notify("Näher ans Fahrzeug gehen")
			return
		enter()
		return
	if car.linear_velocity.length()>2:
		game.jobs.notify("Zum Aussteigen anhalten")
		return
	for side in [-1,1]:
		var p: Vector3 = car.position+side*car.basis.x*2.9
		p.y = 0.25
		if not _supported(p): continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = SphereShape3D.new()
		query.shape.radius = 1.05
		query.transform.origin = p+Vector3.UP
		if not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty(): continue
		walker.position = p
		walker.rotation.y = car.rotation.y
		walker.process_mode = Node.PROCESS_MODE_INHERIT
		animator.speed_scale = 0.42
		animator.play("Idle")
		walker.show()
		game.arm.add_excluded_object(walker.get_rid())
		car.engine_force = 0
		car.brake = 50
		walking = true
		gear.show()
		attack.show()
		action.text = "Einsteigen"
		game.pad.walking = true
		game.relayout()
		car.clear_drift()
		game.buttons["GAS"].hide()
		game.buttons["BREMSE"].hide()
		game.buttons["NOS"].size.x = 118
		game.buttons["NOS"].text = "RENNEN"
		game.buttons["DRIFT"].hide()
		game.release_input()
		return
	game.jobs.notify("Kein Platz zum Aussteigen")

func enter() -> void:
	knife.reset()
	interact.hide()
	walker.hide()
	walker.process_mode = Node.PROCESS_MODE_DISABLED
	game.arm.remove_excluded_object(walker.get_rid())
	car.brake = 0
	walking = false
	closest = null
	gear.hide()
	attack.hide()
	action.text = "Aussteigen"
	game.pad.walking = false
	game.relayout()
	game.pad.calibrate()
	game.buttons["GAS"].show()
	game.buttons["BREMSE"].show()
	game.buttons["NOS"].text = "NOS"
	game.buttons["NOS"].size.x = 60
	game.buttons["DRIFT"].show()
	game.release_input()
	game.snap_camera()

func walk(dt: float, turn: float, forward: bool, back: bool, run: bool) -> void:
	# Keep the camera frame stable while the avatar turns towards the stick.
	var input: Vector2 = game.pad.stick
	if input.length()>0.12:
		input = input.normalized()*inverse_lerp(0.12,1.0,input.length())
	else:
		input = Vector2(-turn if absf(turn)>0.12 else 0.0,int(back)-int(forward)).limit_length()
	var moving := input.length_squared()>0.001
	var sprint := moving and run and endurance>0
	endurance = clampf(endurance+dt*(-0.15 if run and moving else 0.12),0,1)
	var speed := (12.0 if sprint else 6.0)*input.length()
	var direction := Vector3(input.x,0,input.y).rotated(Vector3.UP,game.yaw).normalized()
	if moving:
		walker.rotation.y = lerp_angle(walker.rotation.y,atan2(direction.x,direction.z),1-exp(-20*dt))
	walker.velocity = direction*speed+Vector3.DOWN*4
	var last := walker.position
	walker.move_and_slide()
	if not _supported(walker.position): walker.position = last
	if pickup and walker.position.distance_to(pickup.position)<3.0:
		weapons.append("Gewehr")
		game.jobs.notify("Gewehr eingesammelt")
		game.fx("pickup")
		pickup.queue_free()
		pickup = null
	var travel := Vector2(walker.position.x-last.x,walker.position.z-last.z).length()
	var pace := travel/maxf(dt,0.001)
	var clip := "Idle" if pace<0.15 else ("Run" if pace>7.5 else "Walk")
	if animator.current_animation != clip: animator.play(clip,0.15)
	animator.speed_scale = 0.42 if clip=="Idle" else clampf(pace/(3.95 if clip=="Run" else 2.65),0.38,2.65)
	if knife.advance(dt): _slash()
	game.arm.rotation = Vector3(-0.2,game.yaw,0)
	# Keep the blade visible to the right of the character's silhouette.
	game.arm.position = walker.position+Vector3.UP*2.8+game.arm.basis.x*1.05
	game.arm.spring_length = 7
	closest = null
	var distance := 9.0
	for lot in get_tree().get_nodes_in_group("lots")+traffic.vehicles:
		if not lot.is_visible_in_tree(): continue
		if lot.is_queued_for_deletion(): continue
		var point: Vector3 = lot.get_meta("entrance",lot.position)
		var offset := walker.position-point
		var d := Vector2(offset.x,offset.z).length()
		if lot.has_meta("entrance"):
			if d>4.8 or offset.dot(lot.basis.z)<0: continue
			# A parked vehicle beside the entrance must not hide the buy button.
			d *= 0.6
		if lot.has_meta("profile") and d>=5: continue
		if d<distance:
			distance = d
			closest = lot
	interact.visible = closest!=null
	if not closest: return
	if closest.has_meta("profile"):
		interact.visible = distance<5
		interact.text = "Übernehmen"
	else:
		var id: String = closest.get_meta("asset")
		if id.begins_with("Shop"):
			var item := id.right(1).to_int()
			interact.text = GOODS[item]+(" ✓" if item in owned else " $"+str(PRICE[item]))
		else:
			interact.text = "Besuchen"

func use() -> void:
	if game.jobs.menu.visible or cooldown>0: return
	if not walking or not is_instance_valid(closest):
		if 4 in owned: fire()
		return
	if closest.is_queued_for_deletion(): return
	if closest.has_meta("profile"):
		var old: String = "sunset_van" if car.profile.is_empty() else car.profile
		var target := closest.global_transform
		var profile: String = closest.get_meta("profile")
		var impacts: int = closest.get_meta("impacts",0)
		var wear: float = car.damage
		# Remove the traffic visual before relocating its collider. Never render
		# the selected vehicle at the old parking spot, even for one frame.
		closest.get_meta("visual").free()
		closest.global_transform = Transform3D(Basis(Vector3.UP,car.global_rotation.y),car.global_position)
		closest.global_position.y = 1.32
		closest.reset_physics_interpolation()
		traffic.park(closest,old,wear)
		car.take_over(target,profile,impacts)
		game.scan.previous = car.position
		game.scan.armed = false
		game.flip_time = 0
		game.jobs.previous_speed = 0
		enter()
		game.jobs.pursue(1)
		return
	var id: String = closest.get_meta("asset")
	if not id.begins_with("Shop"):
		game.jobs.notify(id.split("_")[1]+" · "+id.split("_")[2]+" Etagen")
		return
	var item := id.right(1).to_int()
	if item in owned:
		if item==1 and car.profile!="motorcycle":
			car.change_vehicle("motorcycle")
			game.jobs.notify("Motorrad einsatzbereit")
		return
	if game.scan.cash<PRICE[item]:
		game.jobs.notify("Zu wenig Geld")
		return
	if game.scan.native_wallet():
		game.scan.send("buy:"+str(item))
	else:
		game.scan.cash -= PRICE[item]
		equip(item)
	cooldown = 0.5

func confiscate() -> void:
	if car.profile=="motorcycle" and (1 in owned or game.scan.profile=="motorcycle"):
		car.change_vehicle("sport" if game.scan.profile=="motorcycle" else game.scan.profile)
	for vehicle in traffic.vehicles:
		if vehicle.get_meta("profile")=="motorcycle":
			vehicle.get_meta("visual").queue_free()
			traffic.park(vehicle,"sedan")
	owned.clear()
	game.scan.gear.clear()
	siren.hide()
	wings.hide()
	weapons.erase("Rakete")
	selected = 0
	knife.reset()
	knife.show()
	attack.text = weapons[0]
	interact.hide()
	car.nos = 0
	car.boosting = false

func equip(item: int) -> void:
	if item in owned or item<0 or item>=GOODS.size(): return
	owned.append(item)
	if not item in game.scan.gear: game.scan.gear.append(item)
	if item==4: weapons.append("Rakete")
	if item==0: car.nos = 1
	if item==1: car.change_vehicle("motorcycle")
	if item==2: siren.show()
	if item==3: wings.show()
	game.jobs.notify(GOODS[item]+" einsatzbereit")

func drive(dt: float) -> void:
	interact.visible = 4 in owned
	interact.text = "Rakete"
	if 0 in owned: car.nos = minf(1,car.nos+dt*0.1)
	if 2 in owned: siren.get_child(0).visible = int(Time.get_ticks_msec()/160)%2==0
	if 3 in owned and car.linear_velocity.y<0 and car.linear_velocity.length()>12:
		car.apply_central_force(Vector3.UP*car.mass*7.5)

func show_gear() -> void:
	if game.jobs.menu.visible or not walking: return
	game.release_input()
	for child in weapon_wheel.get_children(): child.queue_free()
	var center := get_viewport().get_visible_rect().size/2
	for i in weapons.size()+1:
		var b := Button.new()
		b.text = weapons[i] if i<weapons.size() else "Zurück"
		game.pad.decorate(b)
		b.size = Vector2(124,58)
		b.position = center-b.size/2
		if i<weapons.size(): b.position += Vector2.UP.rotated(TAU*i/weapons.size())*132
		b.pressed.connect(select_weapon.bind(i))
		weapon_wheel.add_child(b)
	weapon_wheel.show()
	get_tree().paused = true

func select_weapon(i: int) -> void:
	if i<weapons.size():
		selected = i
		knife.reset()
		knife.visible = i==0
		attack.text = weapons[i]
	weapon_wheel.hide()
	get_tree().paused = false

func _slash() -> void:
	var origin := walker.position+Vector3.UP*1.65
	var forward := walker.basis.z.normalized()
	# Centre first, then both sides. One swing hits at most one visible target.
	for angle in [0.0,-0.26,0.26,-0.52,0.52]:
		var ray := PhysicsRayQueryParameters3D.create(origin,origin+forward.rotated(Vector3.UP,angle)*2.65)
		ray.exclude = [walker.get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if hit and hit.collider==game.jobs.police:
			game.jobs.hit_patrol(hit.collider,hit.position,1)
			return
		if hit and hit.collider in traffic.vehicles:
			game.jobs.pursue(1)
			traffic.damage(hit.collider,hit.position,1)
			if closest==hit.collider and not closest in traffic.vehicles:
				closest = null
				interact.hide()
			return

func attack_target() -> void:
	if not walking or cooldown>0 or game.jobs.menu.visible: return
	if weapons[selected]=="Rakete":
		fire()
		return
	if weapons[selected]=="Messer":
		cooldown = knife.DURATION
		knife.start()
		game.fx("tap")
		return
	cooldown = 0.32
	var origin := walker.position+Vector3.UP*1.8
	var end := origin+walker.basis.z.normalized()*55
	var query := PhysicsRayQueryParameters3D.create(origin,end)
	query.exclude = [walker.get_rid(),car.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	game.fx("tap")
	if hit:
		end = hit.position
		var obj = hit.collider
		if obj==game.jobs.police:
			game.jobs.hit_patrol(obj,hit.position,1)
		elif obj in traffic.vehicles:
			game.jobs.pursue(1)
			traffic.damage(obj,hit.position,1)
		elif obj.has_meta("asset") and obj.get_meta("asset").begins_with("House_"):
			game.jobs.pursue(1)
			var hits: int = obj.get_meta("impacts",0)+1
			obj.set_meta("impacts",hits)
			if hits>=4: game.jobs._break_house(obj,obj.get_meta("asset"))
	var flash := Node3D.new()
	add_child(flash)
	flash.position = (origin+end)/2
	var beam := BoxMesh.new()
	beam.size = Vector3(0.06,0.06,maxf(0.01,origin.distance_to(end)))
	game.jobs._shape(flash,beam,Color("ffbd51"),Vector3.ZERO)
	flash.rotation.y = walker.rotation.y
	get_tree().create_timer(0.08).timeout.connect(flash.queue_free)

func fire() -> void:
	cooldown = 1.3
	var forward: Vector3 = walker.basis.z.normalized() if walking else car.basis.z
	var start: Vector3 = walker.position+Vector3.UP*1.85+forward if walking else car.position+forward*3.4+Vector3.UP*0.55
	var end: Vector3 = start+forward*65
	var query := PhysicsRayQueryParameters3D.create(start,end)
	query.exclude = [car.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit: end = hit.position
	var shot := Node3D.new()
	add_child(shot)
	shot.position = start
	var projectile := Models.attach(shot,"Item4")
	projectile.scale = Vector3.ONE*(1.8/projectile.get_aabb().size.length())
	shot.rotation.y = atan2(forward.x,forward.z)
	var tween := create_tween()
	tween.tween_property(shot,"position",end,start.distance_to(end)/80)
	tween.tween_callback(func():
		shot.queue_free()
		if not hit or not is_instance_valid(hit.collider) or hit.collider.is_queued_for_deletion(): return
		if hit.collider==game.jobs.police:
			game.jobs.hit_patrol(hit.collider,hit.position,3)
		elif hit.collider in traffic.vehicles:
			game.jobs.pursue(2)
			traffic.damage(hit.collider,hit.position,3)
		elif hit.collider.has_meta("asset"):
			var id: String = hit.collider.get_meta("asset")
			if id.begins_with("House_"): game.jobs._break_house(hit.collider,id)
			game.jobs.pursue(2))
