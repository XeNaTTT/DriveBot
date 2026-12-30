extends Node3D
const Models = preload("res://scripts/ar_models.gd")
var variant := ""
var car
var rivals: Array[Node3D] = []
var rival_stage := [0,0,0,0]
var airtime := 0.0
var takeoff := Vector3.ZERO
var points := 0
var combo := 0
var streak := 0.0
var record := 0.0
var hint := ""
var entry_speed := 0.0
var direction := 0.0

func setup(vehicle, template: String, room: bool) -> void:
	car = vehicle
	variant = template.get_slice(".",2) if "." in template else ""
	if variant=="npc":
		for i in 4:
			var model := Models.parked(Models.PROFILES[i+2])
			add_child(model)
			model.position = car.position+Vector3((i%2*2-1)*4.2,0,-6*(1+floori(i/2.0)))
			model.position.y = 1.32
			rivals.append(model)
	if room and variant in ["jump","airtime","record","cleanLanding"]:
		var ramp := StaticBody3D.new()
		add_child(ramp)
		ramp.position = Vector3(32,1.1,2)
		ramp.rotation.x = -0.22
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = Vector3(12,0.5,13)
		ramp.add_child(shape)
		var surface := MeshInstance3D.new()
		surface.mesh = BoxMesh.new()
		surface.mesh.size = shape.shape.size
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color("ef6837")
		surface.material_override = paint
		ramp.add_child(surface)

func lost_race(dt: float, route: Array[Vector3]) -> bool:
	for i in rivals.size():
		var rival := rivals[i]
		var goal := route[rival_stage[i]%route.size()]+Vector3.UP*1.32
		var delta := goal-rival.position
		if delta.length()<2:
			rival_stage[i]+=1
			if rival_stage[i]>=5: return true
		else:
			rival.rotation.y = atan2(delta.x,delta.z)
			rival.position = rival.position.move_toward(goal,(11+i*1.4)*dt)
	return false

func stunt(dt: float, turbo: bool) -> bool:
	if variant in ["","drift"]: return turbo
	if variant in ["points","combo"]:
		streak -= dt
		if streak<=0: combo = 0
		if turbo:
			combo+=1
			streak = 8
			points += 500*combo
		hint = "Drift · %d/2000 PTS" % points if variant=="points" else "Drift · Combo %d/3" % combo
		return points>=2000 if variant=="points" else combo>=3
	hint = "Rampe · sauber landen"
	if variant=="record": hint = "Sprung über %.1f m" % record
	if variant=="airtime": hint = "Flugzeit · %.1f / 0.5 s" % airtime
	var contact := 0
	for wheel in car.wheels:
		if wheel.is_in_contact(): contact+=1
	if contact==0:
		if airtime==0: takeoff=car.position
		airtime+=dt
	elif contact>=2 and airtime>0:
		var air := airtime
		airtime = 0
		var distance := takeoff.distance_to(car.position)
		if air<0.24 or car.basis.y.y<0.8 or distance<4: return false
		var best := distance>record
		record = maxf(distance,record)
		if variant=="record": return best
		if variant=="airtime": return air>=0.5
		return distance>8 if variant=="jump" else true
	return false

func precision(distance: float, stage: int) -> bool:
	if variant in ["narrowGates","slalom"]: return distance<2.6
	if stage!=3: return true
	var v: float = car.linear_velocity.dot(car.basis.z)
	entry_speed = maxf(entry_speed,absf(v))
	if absf(v)>1.6: direction = v
	if variant=="reversePark":
		hint = "Rückwärts einparken"
		return direction<0
	if variant=="forwardPark":
		hint = "Vorwärts einparken"
		return direction>0
	if variant=="brake":
		hint = "Auf 45 km/h · im Ziel bremsen"
		return entry_speed>=12.5
	return true
