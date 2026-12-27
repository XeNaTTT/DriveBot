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
	print("Scan and return portal ",ok)
	quit(0 if ok else 1)
