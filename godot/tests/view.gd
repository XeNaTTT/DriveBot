extends SceneTree
func _initialize():
	capture.call_deferred()
func capture():
	var scene = load("res://DigitalWorldPrototype.tscn").instantiate()
	scene.session.save_path = "user://test-drive.json"
	scene.session.marker = "user://test-boot"
	root.add_child(scene)
	for i in 45: await process_frame
	await RenderingServer.frame_post_draw
	var img = root.get_texture().get_image()
	img.save_png(OS.get_cache_dir()+"/coast463.png")
	quit()
