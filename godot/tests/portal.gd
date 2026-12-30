extends SceneTree
func _init() -> void:
	run.call_deferred()

func run() -> void:
	var scan = preload("res://scripts/scan_world.gd").new()
	scan.load_map({"points":10150,"cells":[[0,0],[0,1],[1,1]]})
	var city = preload("res://scripts/coast.gd").new()
	root.add_child(city)
	scan.build(city)
	var ok:bool = scan.points==10150 and scan.supported(Vector3(0,0,12)) and not scan.supported(Vector3(12,0,0))
	ok = ok and not scan.crossed(Vector3(0,1,-1)) and not scan.crossed(Vector3(0,1,1))
	ok = ok and not scan.crossed(Vector3(0,1,8)) and not scan.crossed(Vector3(0,1,-1))
	ok = ok and scan.crossed(Vector3(0,1,0.3)) and not scan.crossed(Vector3(0,1,-0.4))
	var room = preload("res://scripts/coast.gd").new()
	root.add_child(room)
	var cells := []
	for x in range(-5,6):
		for z in range(-5,6): cells.append([x,z])
	scan.load_map({"cells":cells,"surfaces":[
		{"kind":"wall","x":0.32,"z":0,"width":0.8,"height":2.4,"depth":0.035,"yaw":PI/2},
		{"kind":"seat","x":0.0,"z":-0.32,"width":0.3,"height":0.45,"depth":0.2,"yaw":0},
		{"kind":"table","x":-0.24,"z":0,"width":0.32,"height":0.75,"depth":0.32,"yaw":0},
		{"kind":"cabinet","x":0,"z":0.32,"width":0.2,"height":1.2,"depth":0.2,"yaw":0},
		{"kind":"seat","width":-1}]})
	scan.build(room)
	ok = ok and scan.apartment.surfaces.size()==4 and scan.routable(Vector2i.ZERO)
	ok = ok and not scan.routable(Vector2i(4,0)) and not scan.routable(Vector2i(0,4))
	ok = ok and not scan.routable(Vector2i(1,-3)) and scan.routable(Vector2i(0,-4)) and scan.routable(Vector2i(-3,0))
	var wall := false
	for body in room.get_children():
		if body is StaticBody3D and body.position.is_equal_approx(Vector3(48,180,0)):
			wall = absf(body.basis.x.z)>0.99
	ok = ok and wall
	print("Scan and return portal ",ok)
	quit(0 if ok else 1)
