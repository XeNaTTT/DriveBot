extends SceneTree
func _initialize():
	run.call_deferred()

func run():
	var game := preload("res://DigitalWorldPrototype.tscn").instantiate()
	game.session.save_path = "user://test-drive.json"
	game.session.marker = "user://test-boot"
	root.add_child(game)
	await process_frame
	if not game.session.running:
		quit(1)
		return
	for i in 20:
		game.notification(MainLoop.NOTIFICATION_APPLICATION_PAUSED)
		if not paused or RenderingServer.render_loop_enabled:
			quit(1)
			return
		game.notification(MainLoop.NOTIFICATION_APPLICATION_RESUMED)
		if paused or not RenderingServer.render_loop_enabled:
			quit(1)
			return
		await process_frame
	print("20 pause/resume cycles")
	quit()
