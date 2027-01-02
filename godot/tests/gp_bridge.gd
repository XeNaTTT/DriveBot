extends SceneTree
class LocalBridge:
	var gp: Dictionary
	var events: Array[String] = []
	func send(event: String) -> void: events.append(event)

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var dir := OS.get_environment("GP_FIXTURES")
	var bridge := LocalBridge.new()
	bridge.gp = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("load.json"))).grandPrix
	var director := preload("res://scripts/gp/race_director.gd").new()
	root.add_child(director)
	if not director.setup(bridge):
		quit(1)
		return
	director.set_physics_process(false)
	director.hud.held["GAS"] = true
	for i in 9000:
		director._physics_process(1.0/30)
		if director.done: break
		if i%120==0: await process_frame
	if not director.done:
		push_error("Player never finished")
		quit(1)
		return
	director.hud.back.emit()
	var file := FileAccess.open(dir.path_join("events"),FileAccess.WRITE)
	file.store_string("\n".join(bridge.events))
	file.close()
	director.queue_free()
	await process_frame
	await process_frame
	quit()
