extends VehicleBody3D
const State = preload("res://scripts/state.gd")
const VAN = preload("res://data/sunset_van.glb")
var wheels: Array[VehicleWheel3D] = []
var rules := State.read("res://data/drift.json")
var charge := 0
var tier := 0
var remaining := 0
var grace := 0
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

var scan_mode := false
var spawn := Vector3(0,1.4,-32)

func _ready() -> void:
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
	var model := VAN.instantiate() as Node3D
	add_child(model)
	model.scale = Vector3(54,54,60)
	var board := model.find_child("surfboard",true,false) as MeshInstance3D
	if board:
		board.rotation.x = PI/2
		board.position = Vector3(0,0.034,0)-board.basis*board.get_aabb().get_center()
	trim(Vector3(1.95,0.76,0.13),Vector3(0,0.83,-2.045),Color("153455"))
	trim(Vector3(0.06,0.8,0.15),Vector3(0,0.83,-2.05),Color("ffd19a"))
	trim(Vector3(2.31,0.14,0.09),Vector3(0,0.19,-2.055),Color("10aaac"))
	trim(Vector3(0.66,0.2,0.06),Vector3(0,-0.23,-3.04),Color("ffba41"))
	for part in model.find_children("wheel_*","MeshInstance3D",true,false):
		var wheel := VehicleWheel3D.new()
		var front := "front" in part.name
		wheel.position = Vector3(-1.22 if "left" in part.name else 1.22,-0.12,2.04 if front else -2.04)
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
		var center: Vector3 = part.get_aabb().get_center()
		part.reparent(wheel,false)
		part.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*54),-center*54)
	position = spawn

func reset_car() -> void:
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
	grace = 0
	blend = 0

func level() -> int:
	var result := 0
	for ticks in rules.chargeTicks:
		if charge>=ticks: result+=1
	return result

func drift(held: bool, gas: bool, turn: float, forward: float, side: float, grounded: bool) -> void:
	if not grounded or forward < rules.minForward or not is_finite(side):
		clear_drift()
		return
	if remaining>0:
		remaining -= 1
		if remaining==0: tier = 0
	var slip := absf(side)/forward
	var engage := held and gas and (absf(turn)>=0.12 or (blend>0 and slip>=0.06))
	if not held:
		if gas and level()>tier:
			tier = level()
			remaining = int(rules.duration[tier])
		charge = 0
		grace = 0
	elif engage and slip>=0.06 and slip<0.80 and tier==0:
		charge = mini(150,charge+1)
		grace = 8
	elif grace>0: grace-=1
	else: charge=0
	var target := clampf((0.72-slip)/0.47,0,1) if engage else 0.0
	blend += clampf(target-blend,-0.07,0.10)

func drive(dt: float, turn: float, gas: bool, stop: bool, held: bool, boost: bool) -> void:
	if not global_transform.is_finite() or not linear_velocity.is_finite() or not angular_velocity.is_finite() or position.y < -3 or (not scan_mode and (absf(position.x)>45 or absf(position.z)>59)):
		reset_car()
		return
	var local := global_basis.inverse()*linear_velocity
	var contacts := 0
	for wheel in wheels:
		if wheel.is_in_contact(): contacts+=1
	if stop: clear_drift()
	else: drift(held,gas,turn,local.z,local.x,contacts>=3)
	for wheel in wheels:
		if not wheel.use_as_steering: wheel.wheel_friction_slip = 2.8*(1.0-0.48*blend)
	# Velocity feedback limits the spin while the rear tires are unloaded.
	# Apply forces in the existing solver; never teleport or steer a second body.
	if blend>0 and contacts>=3 and held:
		var slip := local.x/maxf(1,local.z)
		var desired := clampf(turn*1.3 + (slip+0.20*turn)*5.0,-1.45,1.45)
		var torque := clampf((desired-angular_velocity.y)*38000,-40000,40000)
		apply_torque(global_basis.y*torque*blend)
		apply_central_force(global_basis.z*mass*minf(6,absf(local.x)*0.85)*blend)
	steering = move_toward(steering,turn*lerpf(0.52,0.21,clampf(absf(local.z)/30,0,1)),2.8*dt)
	boosting = boost and gas and not stop and nos>0
	nos = clampf(nos+dt*(-0.28 if boosting else 0.055),0,1)
	var gain := 1.5 if boosting else 1.0+float(rules.bonus[tier])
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
	elif gas and not stop and local.z < 32*gain: engine_force = (1770+100*tune)*gain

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
