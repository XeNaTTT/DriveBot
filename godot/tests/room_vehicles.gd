extends SceneTree
const Space = preload("res://scripts/vehicle_space.gd")
const Models = preload("res://scripts/ar_models.gd")
var passed := true

func _init() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		passed = false

func run() -> void:
	var scan := preload("res://scripts/scan_world.gd").new()
	scan.load_map({"preset":"living-room"})
	var car := Node3D.new()
	root.add_child(car)
	car.position = scan.spawn()
	var traffic := preload("res://scripts/rally_traffic.gd").new()
	root.add_child(traffic)
	var game := {"scan":scan,"car":car,"driver":{"walking":false,"siren":{"visible":false}}}
	traffic.setup(game)
	traffic.set_physics_process(false)
	check(traffic.vehicles.size()==5,"living room fleet")
	var parked := traffic.vehicles[0]
	car.position = parked.position
	parked.position = scan.spawn()
	Space.release_start(car,scan.spawn(),scan)
	car.position = scan.spawn()
	check(Space.clear(car.position,Space.occupied(car,car)),"reset after takeover")
	var race := preload("res://scripts/rally_challenge.gd").new()
	root.add_child(race)
	var route: Array[Vector3] = [Vector3(26,0,29),Vector3(-29,0,29),Vector3(-32,0,-36)]
	race.setup(car,"valentina.race.npc",true,scan,route)
	check(race.rivals.size()==4,"four rivals")
	for frame in 900:
		traffic._physics_process(1.0/60)
		race.lost_race(1.0/60,route)
		var taken := []
		for p in Space.occupied(car):
			if not Space.clear(p,taken,7.19):
				check(false,"overlapping vehicles at frame "+str(frame))
				quit(1)
				return
			taken.append(p)
	check(not Space.choose([Vector3.ZERO],[Vector3.ZERO]).is_finite(),"skip blocked slot")
	var skin := preload("res://data/props/Driver.glb").instantiate()
	root.add_child(skin)
	var anim := skin.find_child("AnimationPlayer",true,false) as AnimationPlayer
	var bones := skin.find_children("*","Skeleton3D",true,false)[0] as Skeleton3D
	for action in ["Idle","Walk","Run"]:
		check(anim.has_animation(action),action)
		anim.play(action)
		anim.seek(0,true)
		anim.advance(0)
		var joint := bones.find_bone("AnkleL")
		var pos := bones.get_bone_global_pose(joint).origin
		anim.seek(0.5,true)
		anim.advance(0)
		if action!="Idle": check(pos.z-bones.get_bone_global_pose(joint).origin.z>0.45,"stride "+action)
	print("Fleet, takeover, race spacing and animation clips ",passed)
	quit(0 if passed else 1)
