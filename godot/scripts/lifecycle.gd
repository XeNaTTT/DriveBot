extends RefCounted
var marker := "user://initializing"
var save_path := "user://vehicle-v1.json"
const State = preload("res://scripts/state.gd")
var began := Time.get_ticks_msec()
var error := ""
var launches := 0
var loaded_ms := 0
var running := false

func initialize() -> bool:
	if FileAccess.file_exists(marker):
		error = "Start unterbrochen – zurück zur AR-App oder erneut versuchen."
		return false
	var f := FileAccess.open(marker, FileAccess.WRITE)
	if not f:
		error = "Startmarker nicht verfügbar"
		return false
	f.store_8(1)
	f.close()
	return true

func start() -> void:
	loaded_ms = Time.get_ticks_msec()-began
	DirAccess.remove_absolute(ProjectSettings.globalize_path(marker))
	launches += 1
	running = true

func save(data: Dictionary) -> void:
	if not State.vehicle(data): return
	var f := FileAccess.open(save_path+".tmp",FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))
		f.close()
		DirAccess.rename_absolute(ProjectSettings.globalize_path(save_path+".tmp"),ProjectSettings.globalize_path(save_path))

func diagnostics(dt: float) -> String:
	return "GODOT • %d FPS   %.1f ms   %.1f MiB (Godot)   %d draws   %d aktiv\nStart %d ms   Sitzungen %d   Thermik n/v   %s" % [
		Engine.get_frames_per_second(),dt*1000,Performance.get_monitor(Performance.MEMORY_STATIC)/1048576,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),loaded_ms,launches,error]
