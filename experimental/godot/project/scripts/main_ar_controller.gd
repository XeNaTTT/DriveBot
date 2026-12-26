extends Node3D

## Main AR controller integrating the GodotARKitBridge plugin (when running on iOS),
## next-gen GTA 6 Mobile/Metal lighting rig, procedural PBR buildings & vehicles,
## checkpoint race gates & stunt ramp, holographic reticle placement, driving/walking
## toggle, quality presets, Safe-Mode banner, and diagnostics HUD.

@onready var _camera: Camera3D = $ARCamera
@onready var _sun_light: DirectionalLight3D = $SunLight
@onready var _lighting_rig: ARLightingRig = $ARLightingRig
@onready var _backdrop: ColorRect = $CameraLayer/CameraBackdrop
@onready var _post_rect: ColorRect = $PostProcessLayer/CinematicPostRect
@onready var _world_sync: ARWorldSync = $ARWorldSync
@onready var _district: ARDistrictBuilder = $ARDistrict
@onready var _game_elements: ARGameElements = $ARGameElements
@onready var _caravan: CaravanController = $Caravan
@onready var _walker: PilotWalker = $PilotWalker
@onready var _status_label: Label = $HUD/StatusLabel
@onready var _diag_label: Label = $HUD/DiagLabel
@onready var _race_label: Label = $HUD/RaceLabel
@onready var _vehicle_button: Button = $HUD/TopRightControls/VehicleButton
@onready var _quality_button: Button = $HUD/TopRightControls/QualityButton
@onready var _mode_button: Button = $HUD/Controls/ModeButton
@onready var _safe_panel: PanelContainer = $HUD/SafeModePanel
@onready var _safe_notice: Label = $HUD/SafeModePanel/VBox/NoticeLabel

var _ar_plugin: Object = null
var _post_mat: ShaderMaterial = null
var _placed: bool = false
var _on_foot: bool = false
var _first_frame_reported: bool = false
var _last_hud_update: float = 0.0
var _gas_held: bool = false
var _brake_held: bool = false

func _ready() -> void:
	_caravan.visible = false
	_caravan.controls_enabled = false
	_walker.deactivate()
	_safe_panel.visible = SafeModeGuard.safe_mode_active
	_safe_notice.text = SafeModeGuard.FALLBACK_NOTICE_DE

	_post_mat = _post_rect.material as ShaderMaterial
	_lighting_rig.setup(_sun_light)
	_lighting_rig.apply_quality_preset("ULTRA", _post_mat)
	_style_hud_for_driving()
	_update_vehicle_button_label()

	if Engine.has_singleton("GodotARKitBridge"):
		_ar_plugin = Engine.get_singleton("GodotARKitBridge")
		_ar_plugin.call("start_session", true)
		_status_label.text = "Boden scannen und tippen zum Platzieren"
	else:
		# Standard Godot 4.6 iOS export path: live rear camera + tilt steering + tabletop ground plane.
		_backdrop.start_live_camera()
		_camera.position = Vector3(0.0, 0.36, 0.58)
		_camera.look_at(Vector3(0.0, 0.02, -0.02), Vector3.UP)
		_world_sync.sync_planes([{
			"identifier": "tabletop_ground_default",
			"center": Vector3.ZERO,
			"extent": Vector2(2.6, 2.6),
			"transform": Transform3D.IDENTITY,
		}])
		_status_label.text = "Live-Kamera aktiv – Tippen zum Platzieren"

	PerfDiagnostics.mark_boot_complete()

func _style_hud_for_driving() -> void:
	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = Color(0.05, 0.07, 0.11, 0.84)
	btn_style.border_color = Color(0.18, 0.86, 1.0, 0.72)
	btn_style.set_border_width_all(2)
	btn_style.set_corner_radius_all(10)
	btn_style.content_margin_left = 14
	btn_style.content_margin_right = 14
	btn_style.content_margin_top = 8
	btn_style.content_margin_bottom = 8

	var pressed_style := btn_style.duplicate() as StyleBoxFlat
	pressed_style.bg_color = Color(0.16, 0.68, 0.82, 0.92)
	pressed_style.border_color = Color(1.0, 0.78, 0.36, 0.95)

	var buttons := [
		$HUD/Controls/ResetButton,
		$HUD/Controls/ModeButton,
		$HUD/Controls/BrakeButton,
		$HUD/Controls/GasButton,
		_vehicle_button,
		_quality_button,
	]
	for b in buttons:
		var btn := b as Button
		if btn == null:
			continue
		btn.add_theme_stylebox_override("normal", btn_style)
		btn.add_theme_stylebox_override("hover", btn_style)
		btn.add_theme_stylebox_override("pressed", pressed_style)
		btn.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))

	for lbl in [_status_label, _diag_label, _race_label]:
		var l := lbl as Label
		if l == null:
			continue
		l.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
		l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.88))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 2)

func _update_vehicle_button_label() -> void:
	var cfg := VehicleProfiles.get_profile(_caravan.profile_id)
	if _vehicle_button != null:
		_vehicle_button.text = String(cfg.get("title", "Camper")).to_upper()

func _process(delta: float) -> void:
	_last_hud_update += delta
	if not _first_frame_reported:
		_first_frame_reported = true
		SafeModeGuard.report_first_rendered_frame()

	var steer_input := 0.0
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
			steer_input = float(motion.get("tilt_steer", 0.0))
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
		steer_input = lerpf(_caravan.tilt_steer, target_steer, clampf(delta * 8.0, 0.0, 1.0))

	_caravan.tilt_steer = steer_input

	if not _placed:
		_update_placement_reticle()
		_game_elements.update_gameplay(Vector3.ZERO, delta)
	else:
		var race_state := _game_elements.update_gameplay(_caravan.global_position, delta)
		if _on_foot:
			_walker.throttle_input = (1.0 if _gas_held else 0.0) - (1.0 if _brake_held else 0.0)
			_walker.turn_input = steer_input
		if _last_hud_update >= 0.1 or bool(race_state.get("passed_now", false)):
			var best_air := float(SaveIsolation.data.get("best_airtime_sec", 0.0))
			_race_label.text = "TOR %d/%d · RUNDE %d · AIR %.1fs" % [
				int(race_state.get("active_gate", 1)),
				maxi(int(race_state.get("total_gates", 3)), 1),
				int(race_state.get("laps", 0)),
				best_air,
			]

	PerfDiagnostics.physics_body_count = (
		_world_sync.get_active_plane_count()
		+ _district.get_body_count()
		+ _game_elements.get_body_count()
		+ (1 if _placed else 0)
		+ (1 if _on_foot else 0)
	)
	PerfDiagnostics.visible_object_count = (
		get_child_count()
		+ _world_sync.get_active_plane_count()
		+ _district.get_visual_count()
		+ _game_elements.get_visual_count()
	)

	if _last_hud_update >= 0.1:
		_last_hud_update = 0.0
		_diag_label.text = PerfDiagnostics.format_compact()

func _update_placement_reticle() -> void:
	var vp_center := get_viewport().get_visible_rect().size * 0.5
	if _ar_plugin != null:
		var hit: Dictionary = _ar_plugin.call("raycast_floor", vp_center.x, vp_center.y)
		if bool(hit.get("hit", false)):
			_game_elements.show_reticle_at(hit["position"])
		else:
			_game_elements.hide_reticle()
	else:
		var ray_origin := _camera.project_ray_origin(vp_center)
		var ray_dir := _camera.project_ray_normal(vp_center)
		var ground := Plane(Vector3.UP, 0.0)
		var hit_obj = ground.intersects_ray(ray_origin, ray_dir)
		if hit_obj is Vector3:
			var hp: Vector3 = hit_obj
			hp.x = clampf(hp.x, -0.45, 0.45)
			hp.z = clampf(hp.z, -0.45, 0.45)
			_game_elements.show_reticle_at(hp)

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
			_place_caravan(hit["position"])
	else:
		var ray_origin := _camera.project_ray_origin(tap_pos)
		var ray_dir := _camera.project_ray_normal(tap_pos)
		var ground := Plane(Vector3.UP, 0.0)
		var hit_obj = ground.intersects_ray(ray_origin, ray_dir)
		if hit_obj is Vector3:
			var hit_pos: Vector3 = hit_obj
			hit_pos.x = clampf(hit_pos.x, -0.55, 0.55)
			hit_pos.z = clampf(hit_pos.z, -0.55, 0.55)
			_place_caravan(hit_pos)

func _place_caravan(pos: Vector3) -> void:
	_placed = true
	_game_elements.hide_reticle()
	_district.build_at(pos)
	_game_elements.build_course_at(pos)
	_lighting_rig.anchor_atmosphere_to(pos)
	var spawn := Transform3D(Basis.IDENTITY, pos + Vector3(0.0, 0.016, 0.0))
	_caravan.visible = true
	_caravan.controls_enabled = true
	_caravan.place_at(spawn)
	_status_label.text = "AR-Bezirk aktiv – Fahren oder Aussteigen"

func _on_gas_down() -> void:
	_gas_held = true
	_caravan.throttle_pressed = true

func _on_gas_up() -> void:
	_gas_held = false
	_caravan.throttle_pressed = false

func _on_brake_down() -> void:
	_brake_held = true
	_caravan.brake_pressed = true

func _on_brake_up() -> void:
	_brake_held = false
	_caravan.brake_pressed = false

func _on_vehicle_pressed() -> void:
	_caravan.cycle_next_profile()
	_update_vehicle_button_label()

func _on_quality_pressed() -> void:
	var preset := _lighting_rig.cycle_next_preset(_post_mat)
	if _quality_button != null:
		_quality_button.text = "GRAFIK: " + preset

func _on_mode_pressed() -> void:
	if not _placed:
		return
	if not _on_foot:
		_on_foot = true
		_caravan.controls_enabled = false
		_walker.activate_at(_caravan.get_door_world_position())
		_mode_button.text = "EINSTEIGEN"
		_status_label.text = "Pilot zu Fuß – Garage & Bezirk erkunden"
	else:
		_on_foot = false
		_walker.deactivate()
		_caravan.controls_enabled = true
		_mode_button.text = "AUSSTEIGEN"
		_status_label.text = "AR-Bezirk aktiv – Fahren oder Aussteigen"

func _on_reset_pressed() -> void:
	SaveIsolation.increment_resets()
	if _placed:
		_on_foot = false
		_walker.deactivate()
		_caravan.controls_enabled = true
		_caravan.reset_in_place()
		_game_elements.reset_progress()
		_mode_button.text = "AUSSTEIGEN"
		_status_label.text = "AR-Bezirk aktiv – Fahren oder Aussteigen"
	PerfDiagnostics.export_report()

func _on_restore_classic_pressed() -> void:
	SafeModeGuard.restore_classic_mode()
