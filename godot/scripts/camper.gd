extends VehicleBody3D
const State = preload("res://scripts/state.gd")
const Models = preload("res://scripts/ar_models.gd")
var profile := ""
var body_visual: Node3D
const VAN = preload("res://data/sunset_van.glb")
var wheels: Array[VehicleWheel3D] = []
var rules := State.read("res://data/drift.json")
var charge := 0
var tier := 0
var remaining := 0
var direction := 0.0
var fraction := 0.0
var airborne := 0
var hop := false
var hop_started := false
var trails := preload("res://scripts/drift_trails.gd").new()
var blend := 0.0
var nos := 1.0
var boosting := false
var damage := 0.0
var tune := 1
func trim(size: Vector3, pos: Vector3, color: Color) -> void:
	var m := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	m.mesh = box
	m.position = pos
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.metallic = 0.26
	paint.roughness = 0.29
	m.material_override = paint
	add_child(m)

var stopped_time := 0.0
var reversing := false
var pedal_down := false

func stopped() -> bool:
	return stopped_time >= 0.25

func cancel_pedal():
	reversing=false
	pedal_down=false
	stopped_time=0
	engine_force=0


var spawn_world
var spawn := Vector3(0,1.4,-32)

func _ready() -> void:
	add_child(trails)
	mass = 980
	continuous_cd = true
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0,-0.25,0)
	var shape := CollisionShape3D.new()
	var hull := BoxShape3D.new()
	hull.size = Vector3(2.42,1.94,5.75)
	shape.shape = hull
	shape.position.y = 0.62
	add_child(shape)
	var legacy: Array = []
	if profile.is_empty():
		var model := VAN.instantiate() as Node3D
		add_child(model)
		model.scale = Vector3(54,54,60)
		for paint_id in ["body_paint","camper_shell","front_cab","lower_accent","surfboard"]:
			var part := model.find_child(paint_id,true,false) as MeshInstance3D
			if part and part.get_active_material(0) is StandardMaterial3D:
				var lacquer := part.get_active_material(0).duplicate() as StandardMaterial3D
				lacquer.clearcoat_enabled = true
				lacquer.clearcoat = 0.84
				lacquer.clearcoat_roughness = 0.17
				lacquer.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
				part.material_override = lacquer
		var board := model.find_child("surfboard",true,false) as MeshInstance3D
		if board:
			board.rotation.x = PI/2
			board.position = Vector3(0,0.034,0)-board.basis*board.get_aabb().get_center()
		trim(Vector3(1.95,0.76,0.13),Vector3(0,0.83,-2.045),Color("153455"))
		trim(Vector3(0.06,0.8,0.15),Vector3(0,0.83,-2.05),Color("ffd19a"))
		trim(Vector3(2.31,0.14,0.09),Vector3(0,0.19,-2.055),Color("10aaac"))
		trim(Vector3(0.66,0.2,0.06),Vector3(0,-0.23,-3.04),Color("ffba41"))
		legacy = model.find_children("wheel_*","MeshInstance3D",true,false)
	for i in 4:
		var part = legacy[i] if not legacy.is_empty() else null
		var front: bool = "front" in part.name if part else i<2
		var left: bool = "left" in part.name if part else i%2==1
		var wheel := VehicleWheel3D.new()
		wheel.position = Vector3(-1.22 if left else 1.22,-0.12,2.04 if front else -2.04)
		wheel.wheel_radius = 0.54
		wheel.wheel_rest_length = 0.34
		wheel.suspension_travel = 0.24
		wheel.suspension_stiffness = 38
		wheel.suspension_max_force = 11000
		wheel.damping_compression = 1.35
		wheel.damping_relaxation = 1.65
		wheel.wheel_friction_slip = 2.8
		wheel.use_as_steering = front
		wheel.use_as_traction = true
		add_child(wheel)
		wheels.append(wheel)
		if part:
			var center: Vector3 = part.get_aabb().get_center()
			part.reparent(wheel,false)
			part.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*54),-center*54)
	if not profile.is_empty(): change_vehicle(profile)
	position = spawn

func change_vehicle(id: String) -> void:
	if not id in Models.PROFILES and id!="motorcycle": return
	clear_drift()
	profile = id
	damage = 0
	refresh_body()
	for wheel in wheels:
		for old in wheel.get_children(): old.queue_free()
		if id!="motorcycle" or wheel.position.x>0:
			var visual := Models.wheel(id=="offroad")
			if id=="motorcycle": visual.position.x = -1.38
			wheel.add_child(visual)
		wheel.position.x = signf(wheel.position.x)*1.38
		wheel.position.z = signf(wheel.position.z)*1.98

func refresh_body() -> void:
	if body_visual: body_visual.queue_free()
	body_visual = Models.body(profile,damage*100)
	body_visual.position.y = 0.42
	add_child(body_visual)

func reset_car() -> void:
	if is_inside_tree() and is_in_group("room_vehicles"):
		preload("res://scripts/vehicle_space.gd").release_start(self,spawn,spawn_world)
	cancel_pedal()
	global_transform = Transform3D(Basis.IDENTITY,spawn)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	steering = 0
	engine_force = 0
	brake = 0
	clear_drift()
	sleeping = false

func clear_drift() -> void:
	tier = 0
	remaining = 0
	charge = 0
	direction = 0
	fraction = 0
	airborne = 0
	blend = 0
	hop = false
	hop_started = false
	trails.update(self,false,0)

func level() -> int:
	var result := 0
	for ticks in rules.chargeTicks:
		if charge>=ticks: result+=1
	return result

func drift(held: bool, gas: bool, turn: float, forward: float, side: float, grounded: bool) -> void:
	hop = false
	if remaining>0:
		remaining -= 1
		if remaining==0: tier = 0
	airborne = 0 if grounded else airborne+1
	if not is_finite(side) or airborne>20 or forward<3:
		clear_drift()
		return
	if not held:
		hop_started = false
		if grounded and direction!=0 and level()>tier:
			tier = level()
			remaining = int(rules.duration[tier])
		direction = 0
		charge = 0
		fraction = 0
		blend = move_toward(blend,0,0.15)
		return
	# Lower entry speed for the small rooms. Once engaged, steering adjusts
	# the radius without changing the chosen side.
	if not hop_started and grounded and forward>=rules.minForward*0.36:
		hop_started = true
		hop = true
	if direction==0 and hop_started and absf(turn)>=0.12:
		direction = signf(turn)
	if direction==0: return
	blend = move_toward(blend,1,0.12)
	if grounded and tier==0:
		fraction += clampf(0.7+0.6*turn*direction,0.28,1.3)
		charge = mini(150,charge+int(fraction))
		fraction -= floorf(fraction)

func curve(turn: float) -> float:
	var bike := profile=="motorcycle"
	return direction*((1.5 if bike else 1.05)+0.76*turn*direction)

func drive(dt: float, turn: float, gas: bool, stop: bool, held: bool, boost: bool) -> void:
	if not global_transform.is_finite() or not linear_velocity.is_finite() or not angular_velocity.is_finite() or position.y < -3 or (profile.is_empty() and (absf(position.x)>45 or absf(position.z)>59)):
		reset_car()
		return
	var local := global_basis.inverse()*linear_velocity
	var contacts := 0
	for wheel in wheels:
		if wheel.is_in_contact(): contacts+=1
	if stop: clear_drift()
	else: drift(held,gas,turn,local.z,local.x,contacts>=3)
	if hop: apply_central_impulse(Vector3.UP*mass*1.65)
	var sliding := direction!=0
	var bike := profile=="motorcycle"
	trails.update(self,sliding and contacts>=2,level())
	for wheel in wheels:
		var loss := 0.36 if bike else 0.64
		if not wheel.use_as_steering: wheel.wheel_friction_slip = 2.8*(1.0-loss*blend)
	var steer := turn
	if sliding:
		steer = direction*(0.39+0.24*turn*direction)
		var slip := local.x/maxf(1,local.z)
		var target := direction*(0.10 if bike else 0.32)*blend
		var desired := curve(turn)+clampf((slip+target)*3.2,-0.8,0.8)
		var torque := clampf((desired-angular_velocity.y)*21000,-34000,34000)
		apply_torque(global_basis.y*torque*(blend if contacts>=2 else 0.35))
		if contacts>=2:
			var lateral := clampf((-target*local.z-local.x)*5,-24,24)
			var sustain := clampf((19-local.z)*2.0+absf(local.x)*0.9,0,15) if gas else 0.0
			apply_central_force((global_basis.x*lateral+global_basis.z*sustain)*mass*blend)
	elif blend>0 and contacts>=2:
		apply_central_force(-global_basis.x*local.x*mass*6)
	steering = move_toward(steering,steer*lerpf(0.52,0.21,clampf(absf(local.z)/30,0,1)),2.8*dt)
	boosting = boost and gas and not stop and nos>0
	nos = clampf(nos+dt*(-0.28 if boosting else 0.055),0,1)
	var gain := (1.5 if boosting else 1.0)+float(rules.bonus[tier])
	if tier>0 and contacts>=2 and local.z<32*gain and damage<1:
		apply_central_force(global_basis.z*mass*(4+3*tier))
	# A braking press stays a brake even after the label changes.
	var at_rest := contacts>=3 and linear_velocity.length()<0.12 and angular_velocity.length()<0.15
	if not stop or gas:
		reversing=false
	elif not pedal_down:
		reversing=stopped() and at_rest
	pedal_down=stop
	stopped_time=stopped_time+dt if at_rest and not gas and not reversing else 0.0
	brake = 36.0 if stop and not reversing else 0.0
	engine_force = 0.0
	if reversing and local.z > -9: engine_force = -820
	elif (gas or tier>0) and not stop and local.z < 32*gain: engine_force = (1770+100*tune)*gain
	if not profile.is_empty():
		var power := 0.0 if damage>=1 else (0.32 if damage>=0.9 else (0.6 if damage>=0.7 else (0.84 if damage>=0.4 else 1.0)))
		engine_force *= power

func export_vehicle_state() -> Dictionary:
	var q := basis.get_rotation_quaternion().normalized()
	var p := position
	var v := linear_velocity
	var w := angular_velocity
	return {"id":"sunset_van","version":1,"position":[p.x,p.y,p.z],"rotation":[q.x,q.y,q.z,q.w],
		"linearVelocity":[v.x,v.y,v.z],"angularVelocity":[w.x,w.y,w.z],"damage":damage,
		"nos":nos,"tuning":{"engine":tune},"driftCharge":charge,"miniTurbo":{"tier":tier,"ticks":remaining}}

func import_vehicle_state(d: Dictionary) -> bool:
	if not State.vehicle(d) or d.id not in ["sunset_van","family"]: return false
	var p := State.point(d.position)
	var v := State.point(d.linearVelocity)
	var w := State.point(d.angularVelocity)
	if absf(p.x)>43 or absf(p.z)>57 or p.y<0 or p.y>20 or v.length()>70 or w.length()>25: return false
	var q: Array = d.rotation
	transform = Transform3D(Basis(Quaternion(q[0],q[1],q[2],q[3]).normalized()),p)
	linear_velocity = v
	angular_velocity = w
	damage = d.damage
	tune = int(d.tuning.engine)
	nos = d.nos
	charge = int(d.driftCharge)
	tier = int(d.miniTurbo.tier)
	remaining = int(d.miniTurbo.ticks)
	return true
