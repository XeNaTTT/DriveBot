extends Node3D
const Circuit = preload("res://scripts/gp/circuit.gd")
var race := preload("res://scripts/gp/race_session.gd").new()
var view := preload("res://scripts/gp/track_view.gd").new()
var hud := preload("res://scripts/gp/race_hud.gd").new()
var camera := Camera3D.new()
var clock := -3.0
var bridge
var pressed := -10.0
var last_gas := false
var done := false
var finish_wait := 0.0
var audio := AudioStreamPlayer.new()

func setup(scan) -> bool:
	bridge = scan
	var course := Circuit.new()
	if not course.load_track(scan.gp.track) or not race.setup(course): return false
	add_child(view)
	view.setup(course,scan.gp.profiles)
	view.furnish(scan.gp.track)
	view.paint(scan.gp.get("paints",[]))
	add_child(camera)
	camera.current = true
	camera.near = 0.15
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	hud.setup(race)
	hud.back.connect(func(): bridge.send("back"))
	add_child(audio)
	race.items.sound.connect(func(id):
		if DisplayServer.get_name()!="headless":
			audio.stream = load("res://data/ar/"+id+".wav")
			audio.play())
	show_frame()
	bridge.send("ready")
	return true

func _physics_process(dt: float) -> void:
	if done:
		if OS.has_feature("web"):
			var summary = JavaScriptBridge.get_interface("window").gpStandings
			if summary is String and summary!=hud.result:
				hud.result = summary
				hud.queue_redraw()
		return
	if race.cars.is_empty(): return
	var r := race.cars[0]
	var gas := hud.held.has("GAS") or Input.is_action_pressed("ui_up")
	if gas and not last_gas: pressed = clock
	last_gas = gas
	var before := clock
	clock += dt
	if before<0 and clock>=0:
		bridge.send("gp:start")
		if pressed> -0.32 and gas: r.boost = 0.75
	if clock>=0:
		r.gas = 1 if gas and (pressed> -1 or clock>0.6) else 0
		r.brake = hud.held.has("BREMSE") or Input.is_action_pressed("ui_down")
		r.slide = hud.held.has("DRIFT") or Input.is_key_pressed(KEY_SPACE)
		r.steer = float(hud.held.has("▶"))-float(hud.held.has("◀"))+Input.get_axis("ui_left","ui_right")
		var rank := race.order.find(0)
		var prev := r.s
		var impact := r.impact
		race.step(dt)
		if r.impact>impact:
			bridge.send("gp:impact")
		if r.s>=race.distance-race.road.length and prev<race.distance-race.road.length:
			hud.announce("LETZTE RUNDE")
		elif rank>race.order.find(0):
			hud.announce("ÜBERHOLT   +"+str(rank-race.order.find(0)))
		if r.finish>0:
			finish_wait += dt
			if finish_wait>15 or (finish_wait>2 and race.cars[race.order.back()].finish>0): finish()
	show_frame()

func show_frame() -> void:
	var r := race.cars[0]
	view.update(race,clock)
	var center: Vector3 = view.vehicles[0].position
	var intro := smoothstep(0,2.8,-clock)
	var finish := smoothstep(0,2,finish_wait)
	var angle := finish*2.3
	var offset := -race.road.direction(r.s).rotated(Vector3.UP,angle)
	camera.position = center+offset*(12+intro*32)+Vector3.UP*(5.6+intro*15+finish*2)
	camera.look_at(race.road.point(r.s+6-6*finish,r.lane*(0.7-0.7*intro))+Vector3.UP*1.6)
	if r.impact>0: camera.position.y += sin(clock*78)*r.impact*0.22
	camera.fov = lerpf(camera.fov,65+0.65*r.speed,0.12)
	hud.clock = clock
	hud.queue_redraw()

func finish() -> void:
	done = true
	var times := []
	var r := race.cars[0]
	for car in race.cars: times.append(roundi(car.finish*1000) if car.finish>0 else null)
	var result := {"track":race.road.track_id,"times":times,"bestLap":roundi(r.best*1000),
		"toll":race.items.slots[0].toll,"passes":r.passes,"driftMS":roundi(r.longest*1000),"pickups":race.items.slots[0].pickups}
	bridge.send("gp:finish:"+JSON.stringify(result))
	hud.result = "ZIEL   %d / 6     %.2f s     Beste Runde %.2f s\n" % [race.order.find(0)+1,r.finish,r.best]
	for i in 6:
		var id: int = race.order[i]
		var time: float = race.cars[id].finish
		hud.result += "%d   %s     %s\n" % [i+1,race.NAMES[id],"%.2f s" % time if time>0 else "DNF"]
