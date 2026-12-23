extends Node3D

## Main AR controller integrating the GodotARKitBridge plugin (when running on iOS),
## scan reticle placement, driving/walking toggle, reset, Safe-Mode banner, and diagnostics HUD.

@onready var _camera: Camera3D = $ARCamera
@onready var _backdrop: ColorRect = $CameraLayer/CameraBackdrop
@onready var _world_sync: ARWorldSync = $ARWorldSync
@onready var _caravan: CaravanController = $Caravan
@onready var _walker: PilotWalker = $PilotWalker
@onready var _status_label: Label = $HUD/StatusLabel
@onready var _diag_label: Label = $HUD/DiagLabel
@onready var _mode_button: Button = $HUD/Controls/ModeButton
@onready var _safe_panel: PanelContainer = $HUD/SafeModePanel
@onready var _safe_notice: Label = $HUD/SafeModePanel/VBox/NoticeLabel

var _ar_plugin: Object = null
var _placed: bool = false
var _on_foot: bool = false
var _first_frame_reported: bool = false
var _last_hud_update: float = 0.0

func _ready() -> void:
	_caravan.visible = false
	_caravan.controls_enabled = false
	_walker.deactivate()
	_safe_panel.visible = SafeModeGuard.safe_mode_active
	_safe_notice.text = SafeModeGuard.FALLBACK_NOTICE_DE

	if Engine.has_singleton("GodotARKitBridge"):
		_ar_plugin = Engine.get_singleton("GodotARKitBridge")
		_ar_plugin.call("start_session", true)
		_status_label.text = "Boden scannen und tippen zum Platzieren"
	else:
		# Standard Godot 4.6 iOS export path: live rear camera + tilt steering + tabletop ground plane
		_backdrop.start_live_camera()
		_camera.position = Vector3(0.0, 0.36, 0.56)
		_camera.look_at(Vector3(0.0, 0.02, 0.0), Vector3.UP)
		_world_sync.sync_planes([{
			"identifier": "tabletop_ground_default",
			"center": Vector3.ZERO,
			"extent": Vector2(2.6, 2.6),
			"transform": Transform3D.IDENTITY,
		}])
		_status_label.text = "Live-Kamera aktiv – Tippen zum Platzieren"

	PerfDiagnostics.mark_boot_complete()

func _process(delta: float) -> void:
	_last_hud_update += delta
	if not _first_frame_reported:
		_first_frame_reported = true
		SafeModeGuard.report_first_rendered_frame()

	if _ar_plugin != null:
		var cam_data: Dictionary = _ar_plugin.call("get_camera")
		if bool(cam_data.get("has_frame", false)):
			SafeModeGuard.report_camera_frame()
			var tracking_state := int(cam_data.get("tracking_state", 0))
			SafeModeGuard.report_tracking_normal(tracking_state == 2)
			if cam_data.has("view_transform"):
				_camera.global_transform = cam_data["view_transform"]
		var planes: Array = _ar_plugin.call("get_planes")
		_world_sync.sync_planes(planes)
		var motion: Dictionary = _ar_plugin.call("get_motion")
		if bool(motion.get("available", false)):
			_caravan.tilt_steer = float(motion.get("tilt_steer", 0.0))
		PerfDiagnostics.tracking_interruptions = int(_ar_plugin.call("tracking_interruptions"))
	else:
		if _backdrop.has_live_feed:
			SafeModeGuard.report_camera_frame()
			SafeModeGuard.report_tracking_normal(true)
		var g := Input.get_gravity()
		var target_steer := 0.0
		if g.length() > 0.5:
			var raw := clampf(g.y / 4.2, -1.0, 1.0)
			if absf(raw) > 0.06:
				target_steer = raw
		var key_axis := Input.get_axis("ui_right", "ui_left")
		if absf(key_axis) > 0.01:
			target_steer = key_axis
		_caravan.tilt_steer = lerpf(_caravan.tilt_steer, target_steer, clampf(delta * 8.0, 0.0, 1.0))

	PerfDiagnostics.physics_body_count = _world_sync.get_active_plane_count() + (1 if _placed else 0) + (1 if _on_foot else 0)
	PerfDiagnostics.visible_object_count = get_child_count() + _world_sync.get_active_plane_count()

	if _last_hud_update >= 0.1:
		_last_hud_update = 0.0
		_diag_label.text = PerfDiagnostics.format_compact()

func _unhandled_input(event: InputEvent) -> void:
	if _placed:
		return
	var tapped := false
	var tap_pos := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		tapped = true
		tap_pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tapped = true
		tap_pos = event.position
	if not tapped:
		return
	if _ar_plugin != null:
		var hit: Dictionary = _ar_plugin.call("raycast_floor", tap_pos.x, tap_pos.y)
		if bool(hit.get("hit", false)):
			var pos: Vector3 = hit["position"]
			_place_caravan(pos)
	else:
		var ray_origin := _camera.project_ray_origin(tap_pos)
		var ray_dir := _camera.project_ray_normal(tap_pos)
		var ground := Plane(Vector3.UP, 0.0)
		var hit_obj = ground.intersects_ray(ray_origin, ray_dir)
		if hit_obj is Vector3:
			var hit_pos: Vector3 = hit_obj
			hit_pos.x = clampf(hit_pos.x, -0.85, 0.85)
			hit_pos.z = clampf(hit_pos.z, -0.85, 0.85)
			_place_caravan(hit_pos)

func _place_caravan(pos: Vector3) -> void:
	_placed = true
	var spawn := Transform3D(Basis.IDENTITY, pos + Vector3(0.0, 0.016, 0.0))
	_caravan.visible = true
	_caravan.controls_enabled = true
	_caravan.place_at(spawn)
	_status_label.text = "Bereit – Fahren oder Aussteigen"

func _on_gas_down() -> void:
	_caravan.throttle_pressed = true

func _on_gas_up() -> void:
	_caravan.throttle_pressed = false

func _on_brake_down() -> void:
	_caravan.brake_pressed = true

func _on_brake_up() -> void:
	_caravan.brake_pressed = false

func _on_mode_pressed() -> void:
	if not _placed:
		return
	if not _on_foot:
		_on_foot = true
		_caravan.controls_enabled = false
		_walker.activate_at(_caravan.get_door_world_position())
		_mode_button.text = "EINSTEIGEN"
	else:
		_on_foot = false
		_walker.deactivate()
		_caravan.controls_enabled = true
		_mode_button.text = "AUSSTEIGEN"

func _on_reset_pressed() -> void:
	SaveIsolation.increment_resets()
	if _placed:
		_on_foot = false
		_walker.deactivate()
		_caravan.controls_enabled = true
		_caravan.reset_in_place()
		_mode_button.text = "AUSSTEIGEN"
	PerfDiagnostics.export_report()

func _on_restore_classic_pressed() -> void:
	SafeModeGuard.restore_classic_mode()
