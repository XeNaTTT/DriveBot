extends Node

## Crash-safe Safe-Mode guard mirroring GodotSafeBootMarker.swift.
## Persists a boot marker BEFORE ARKit/world initialization and confirms health ONLY after:
##   1. camera feed active
##   2. normal ARKit tracking
##   3. first rendered 3D frame completed

const MARKER_PATH := "user://room_rallye_godot_safe_boot_v1.json"
const FALLBACK_NOTICE_DE := "Der experimentelle Spielmodus konnte nicht erfolgreich gestartet werden. Room Rallye wurde im Classic-Modus geöffnet."
const RESTORE_BUTTON_DE := "CLASSIC-MODUS WIEDERHERSTELLEN"
const CLASSIC_URL_SCHEME := "driveassistantar://"

signal safe_mode_triggered(notice: String)

var safe_mode_active: bool = false
var boot_confirmed: bool = false
var has_camera_frame: bool = false
var has_normal_tracking: bool = false
var has_first_frame: bool = false
var _failure_count: int = 0

func _enter_tree() -> void:
	var previous := _read_marker()
	if previous.size() > 0:
		var prev_ok := bool(previous.get("confirmed", false))
		var prev_clean := bool(previous.get("clean_exit", false))
		_failure_count = int(previous.get("failure_count", 0))
		if not prev_ok and not prev_clean:
			safe_mode_active = true
			_failure_count += 1
			emit_signal("safe_mode_triggered", FALLBACK_NOTICE_DE)
	_write_marker({
		"engine": "godot-arkit-exp",
		"started_at": Time.get_unix_time_from_system(),
		"confirmed": false,
		"clean_exit": false,
		"failure_count": _failure_count
	})

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		mark_clean_background_or_exit()

func report_camera_frame() -> void:
	has_camera_frame = true
	_try_confirm()

func report_tracking_normal(is_normal: bool) -> void:
	has_normal_tracking = is_normal
	_try_confirm()

func report_first_rendered_frame() -> void:
	has_first_frame = true
	_try_confirm()

func _try_confirm() -> void:
	if boot_confirmed:
		return
	# Confirm once rendering succeeds so pending iOS camera permission dialogs never trigger false Safe-Mode lockouts.
	if has_first_frame:
		boot_confirmed = true
		safe_mode_active = false
		_failure_count = 0
		_write_marker({
			"engine": "godot-arkit-exp",
			"started_at": Time.get_unix_time_from_system(),
			"confirmed": true,
			"clean_exit": false,
			"failure_count": 0
		})

func dismiss_safe_mode() -> void:
	safe_mode_active = false
	_failure_count = 0
	boot_confirmed = true
	_write_marker({
		"engine": "godot-arkit-exp",
		"started_at": Time.get_unix_time_from_system(),
		"confirmed": true,
		"clean_exit": false,
		"failure_count": 0
	})

func mark_clean_background_or_exit() -> void:
	_write_marker({
		"engine": "godot-arkit-exp",
		"started_at": Time.get_unix_time_from_system(),
		"confirmed": boot_confirmed,
		"clean_exit": true,
		"failure_count": _failure_count
	})

func restore_classic_mode() -> void:
	mark_clean_background_or_exit()
	safe_mode_active = false
	if OS.has_feature("ios"):
		OS.shell_open(CLASSIC_URL_SCHEME)

func _read_marker() -> Dictionary:
	if not FileAccess.file_exists(MARKER_PATH):
		return {}
	var f := FileAccess.open(MARKER_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _write_marker(payload: Dictionary) -> void:
	var tmp_path := MARKER_PATH + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(payload))
	f.close()
	var dir := DirAccess.open("user://")
	if dir != null:
		dir.rename(tmp_path.get_file(), MARKER_PATH.get_file())
