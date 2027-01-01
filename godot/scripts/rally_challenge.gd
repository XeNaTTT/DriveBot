extends Node3D
const Space = preload("res://scripts/vehicle_space.gd")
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

var scan

func setup(vehicle, template: String, room: bool, world = null, route := []) -> void:
	car = vehicle
	scan = world
	variant = template.get_slice(".",2) if "." in template else ""
	if variant=="npc":
		for i in 4:
			var slots := []
			for row in 5:
				for side in [-1,1]:
					var slot: Vector3 = car.position+car.basis.orthonormalized()*Vector3(side*4.3,0,-8*(row+1))
					slot.y = 1.32
					slots.append(slot)
			for p in route: slots.append(p+Vector3.UP*1.32)
			var pos := Space.choose(slots,Space.occupied(self)+[car.position],scan)
			if not pos.is_finite(): break
			var model := Models.parked(Models.PROFILES[i+2])
			add_child(model)
			Space.register(model,pos)
			model.rotation.y = car.rotation.y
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
		if delta.length()<4.5:
			rival_stage[i]+=1
			if rival_stage[i]>=5: return true
		else:
			rival.rotation.y = atan2(delta.x,delta.z)
			Space.advance(rival,goal,(11+i*1.4)*dt,scan)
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
