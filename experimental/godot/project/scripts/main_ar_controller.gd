extends Node3D

## Main AR controller combining native iOS camera passthrough (Environment.BG_CAMERA_FEED),
## next-gen GTA 6 Mobile/Metal PBR visuals, and the complete Room Rallye gameplay suite:
## 5 shops, fracturable houses, street traffic + takeover, 4-rival checkpoint race,
## 1–5 star police + helicopter, dynamic missions, combat/weapons, stunts/records, & garage.

@onready var _camera: Camera3D = $ARCamera
@onready var _sun_light: DirectionalLight3D = $SunLight
@onready var _lighting_rig: ARLightingRig = $ARLightingRig
@onready var _backdrop: ColorRect = $CameraLayer/CameraBackdrop
@onready var _post_rect: ColorRect = $PostProcessLayer/CinematicPostRect
@onready var _world_sync: ARWorldSync = $ARWorldSync
@onready var _district: ARDistrictBuilder = $ARDistrict
@onready var _game_elements: ARGameElements = $ARGameElements
@onready var _audio: ARAudioSFX = $ARAudioSFX
@onready var _traffic: ARTrafficSystem = $ARTraffic
@onready var _race: ARRaceSystem = $ARRace
@onready var _police: ARPoliceSystem = $ARPolice
@onready var _missions: ARMissionSystem = $ARMissions
@onready var _combat: ARInventoryCombat = $ARInventoryCombat
@onready var _stunts: ARStuntsRecords = $ARStunts
@onready var _caravan: CaravanController = $Caravan
@onready var _walker: PilotWalker = $PilotWalker
@onready var _hud_overlays: ARHudOverlays = $HUD/HudOverlays
@onready var _status_label: Label = $HUD/StatusLabel
@onready var _diag_label: Label = $HUD/DiagLabel
@onready var _race_label: Label = $HUD/RaceLabel
@onready var _garage_button: Button = $HUD/TopRightControls/GarageButton
@onready var _records_button: Button = $HUD/TopRightControls/RecordsButton
@onready var _race_button: Button = $HUD/TopRightControls/RaceButton
@onready var _quality_button: Button = $HUD/TopRightControls/QualityButton
@onready var _nos_button: Button = $HUD/ActionControls/NosButton
@onready var _siren_button: Button = $HUD/ActionControls/SirenButton
@onready var _weapon_wheel_button: Button = $HUD/ActionControls/WeaponWheelButton
@onready var _fire_button: Button = $HUD/ActionControls/FireButton
@onready var _mode_button: Button = $HUD/Controls/ModeButton
@onready var _brake_button: Button = $HUD/Controls/BrakeButton
@onready var _gas_button: Button = $HUD/Controls/GasButton
@onready var _safe_panel: PanelContainer = $HUD/SafeModePanel
@onready var _safe_notice: Label = $HUD/SafeModePanel/VBox/NoticeLabel

var _ar_plugin: Object = null
var _post_mat: ShaderMaterial = null
var _placed: bool = false
var _origin: Vector3 = Vector3.ZERO
var _on_foot: bool = false
var _first_frame_reported: bool = false
var _last_hud_update: float = 0.0
var _last_mesh_sync: float = 0.0
var _ar_tracking_label: String = "WAIT"
var _lidar_supported: bool = false
var _gas_held: bool = false
var _brake_held: bool = false

# Context interaction state.
var _ctx_kind: String = "" # "shop", "takeover", "mission"
var _ctx_data: Dictionary = {}

func _ready() -> void:
	_caravan.visible = false
	_caravan.controls_enabled = false
	_walker.deactivate()
	_safe_panel.visible = SafeModeGuard.safe_mode_active
	_safe_notice.text = SafeModeGuard.FALLBACK_NOTICE_DE

	_post_mat = _post_rect.material as ShaderMaterial
	_lighting_rig.setup(_sun_light)
	_lighting_rig.apply_quality_preset("ULTRA", _post_mat)
	if _quality_button != null:
		_quality_button.text = "GRAFIK: " + _lighting_rig.get_active_preset()
	_style_hud_for_driving()
	_connect_signals()

	if Engine.has_singleton("GodotARKitBridge"):
		_ar_plugin = Engine.get_singleton("GodotARKitBridge")
		_lidar_supported = bool(_ar_plugin.call("supports_scene_reconstruction"))
		_lighting_rig.set_external_camera_backdrop(true)
		_ar_plugin.call("start_session", _lidar_supported)
		_status_label.text = "Boden scannen und tippen zum Platzieren"
	else:
		_backdrop.start_live_camera()
		_camera.position = Vector3(0.0, 0.36, 0.58)
		_camera.look_at(Vector3(0.0, 0.02, -0.02), Vector3.UP)
		_world_sync.sync_planes([{
			"identifier": "tabletop_ground_default",
			"center": Vector3.ZERO,
			"extent": Vector2(2.6, 2.6),
			"transform": Transform3D.IDENTITY,
		}])
		_status_label.text = "Tippen zum Platzieren des Room-Rallye-Bezirks"

	PerfDiagnostics.mark_boot_complete()

func _connect_signals() -> void:
	_backdrop.live_camera_feed_ready.connect(func(feed_id: int):
		_lighting_rig.bind_live_camera_feed(feed_id)
		_status_label.text = "Live-Kamera aktiv – Tippen zum Platzieren"
	)
	_caravan.impact_detected.connect(func(spd: float):
		_audio.play_cue("impact", -5.0)
		if spd >= 0.24:
			_police.add_offense(40, "Unfall")
			_stunts.cancel_combo()
	)
	_caravan.jump_landed.connect(func(_air: float):
		_audio.play_cue("landing", -5.0)
	)
	_race.race_finished.connect(func(rank: int, time_sec: float, reward: int):
		_audio.play_cue("pickup", -3.0)
		_hud_overlays.show_toast("ZIEL! Platz %d/5 · %.1fs · +$%d" % [rank, time_sec, reward], 4.2)
	)
	_police.player_busted.connect(func():
		_stunts.cancel_combo()
		_audio.set_siren_active(false)
		_caravan.repair_vehicle()
		_caravan.reset_in_place()
		_hud_overlays.show_toast("GESTELLT! Fahrzeug repariert & zurückgesetzt.", 3.6)
	)
	_police.player_escaped.connect(func(stars: int, bonus: int):
		_audio.play_cue("bank", -3.0)
		_hud_overlays.show_toast("ENTKOMMEN (%d★)! +%d Stunt-Punkte" % [stars, bonus], 3.8)
	)
	_missions.mission_completed.connect(func(title: String, payout: int):
		_audio.play_cue("pickup", -3.0)
		_hud_overlays.show_toast("MISSION GELÖST: %s (+$%d)" % [title, payout], 4.0)
	)
	_missions.mission_failed.connect(func(title: String):
		_hud_overlays.show_toast("MISSION FEHLGESCHLAGEN: %s" % title, 3.2)
	)
	_missions.police_trigger_requested.connect(func(stars: int):
		_police.trigger_stars(stars)
	)
	_missions.world_event_triggered.connect(func(msg: String):
		_audio.play_cue("pickup", -5.0)
		_hud_overlays.show_toast(msg, 4.0)
	)
	_combat.explosion_at.connect(func(pos: Vector3, radius: float):
		_audio.play_cue("pulse", -4.0)
		var res := _district.fracture_house_near(pos, radius)
		if bool(res.get("fractured", false)):
			_combat.spawn_cash_bills(res["bill_positions"])
			_police.add_offense(100, "Sachbeschädigung")
		_police.damage_police_near(pos, radius)
	)
	_combat.cash_collected.connect(func(_amt: int):
		_audio.play_cue("pickup", -4.0)
		_hud_overlays.show_toast("+$50 Bargeld gesammelt!", 2.0)
	)
	_combat.weapon_fired.connect(func(w: String):
		_audio.play_cue("pulse", -6.0)
		if w != "sword":
			_police.add_offense(80, "Schuss abgegeben")
	)
	_stunts.stunt_triggered.connect(func(_lbl: String, _pts: int, _mult: float):
		_audio.play_cue("trick", -5.0)
	)
	_stunts.combo_banked.connect(func(total_pts: int):
		_audio.play_cue("bank", -4.0)
		_hud_overlays.show_toast("COMBO GESICHERT: +%d Pkt!" % total_pts, 2.8)
	)
	_hud_overlays.context_action_pressed.connect(_on_context_action_pressed)
	_hud_overlays.weapon_selected.connect(func(w: String):
		_combat.select_weapon(w)
		_walker.set_equipped_weapon(w)
	)
	_hud_overlays.mission_accept_pressed.connect(func():
		if _missions.accept_offered_mission():
			_hud_overlays.show_toast("Mission angenommen!", 2.4)
	)
	_hud_overlays.mission_decline_pressed.connect(func():
		_missions.decline_offered_mission()
	)
	_hud_overlays.garage_buy_vehicle.connect(_on_garage_buy_vehicle)
	_hud_overlays.garage_select_vehicle.connect(_on_garage_select_vehicle)
	_hud_overlays.garage_buy_upgrade.connect(_on_garage_buy_upgrade)
	_hud_overlays.garage_repair_pressed.connect(_on_garage_repair)

func _style_hud_for_driving() -> void:
	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = Color(0.05, 0.07, 0.11, 0.86)
	btn_style.border_color = Color(0.18, 0.86, 1.0, 0.72)
	btn_style.set_border_width_all(2)
	btn_style.set_corner_radius_all(10)
	btn_style.content_margin_left = 12
	btn_style.content_margin_right = 12
	btn_style.content_margin_top = 7
	btn_style.content_margin_bottom = 7

	var pressed_style := btn_style.duplicate() as StyleBoxFlat
	pressed_style.bg_color = Color(0.16, 0.68, 0.82, 0.92)
	pressed_style.border_color = Color(1.0, 0.78, 0.36, 0.95)

	var buttons := [
		$HUD/Controls/ResetButton, _mode_button, _brake_button, _gas_button,
		_garage_button, _records_button, _race_button, _quality_button,
		_nos_button, _siren_button, _weapon_wheel_button, _fire_button,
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
		lbl.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
		lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.90))
		lbl.add_theme_constant_override("shadow_offset_x", 1)
		lbl.add_theme_constant_override("shadow_offset_y", 2)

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
			_ar_tracking_label = "NORM" if tracking_state == 2 else ("LIM" if tracking_state == 1 else "LOST")
			SafeModeGuard.report_tracking_normal(tracking_state == 2)
			if cam_data.has("view_transform"):
				_camera.global_transform = cam_data["view_transform"]
			if cam_data.has("fov_y"):
				var fov_y := float(cam_data["fov_y"])
				if fov_y > 15.0 and fov_y < 120.0:
					_camera.fov = fov_y
			if bool(cam_data.get("has_light_estimate", false)):
				_lighting_rig.apply_ar_light_estimate(
					float(cam_data.get("ambient_intensity", 1000.0)),
					float(cam_data.get("color_temperature", 6500.0))
				)
			var uv_row0: Vector4 = cam_data.get("uv_row0", Vector4(1.0, 0.0, 0.0, 0.0))
			var uv_row1: Vector4 = cam_data.get("uv_row1", Vector4(0.0, 1.0, 0.0, 0.0))
			_backdrop.update_uv_transform(uv_row0, uv_row1)
			var tex_res: Dictionary = _ar_plugin.call("update_camera_textures")
			if bool(tex_res.get("ok", false)):
				var y_tex: Texture2D = tex_res.get("y_texture")
				var c_tex: Texture2D = tex_res.get("cbcr_texture")
				_backdrop.update_camera_textures(y_tex, c_tex)
				PBRMaterialLibrary.update_occlusion_camera(y_tex, c_tex, uv_row0, uv_row1)

		var planes: Array = _ar_plugin.call("get_planes")
		_world_sync.sync_planes(planes)
		_last_mesh_sync += delta
		if _lidar_supported and _last_mesh_sync >= 0.25:
			_last_mesh_sync = 0.0
			var meshes: Array = _ar_plugin.call("get_lidar_meshes")
			_world_sync.sync_lidar_meshes(meshes)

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

	var active_pos := _walker.global_position if _on_foot else _caravan.global_position
	var race_hud: Dictionary = {}
	var police_hud: Dictionary = {}
	var mission_hud: Dictionary = {}

	if not _placed:
		_update_placement_reticle()
		_game_elements.update_gameplay(Vector3.ZERO, delta)
	else:
		_game_elements.update_gameplay(_caravan.global_position, delta)
		if _on_foot:
			_walker.throttle_input = (1.0 if _gas_held else 0.0) - (1.0 if _brake_held else 0.0)
			_walker.turn_input = steer_input
		_traffic.update_traffic(delta, _caravan.global_position, _walker.global_position, _on_foot, _caravan.siren_active)
		race_hud = _race.update_race(delta, _caravan)
		police_hud = _police.update_pursuit(delta, active_pos, _caravan.speed_mps, _race.is_active())
		mission_hud = _missions.update_missions(delta, active_pos, _race.is_active())
		_combat.update_combat(delta, active_pos)
		_stunts.update_stunts(delta, _caravan, _traffic.get_moving_car_positions())
		_update_context_prompt(active_pos)
		_audio.set_siren_active(_caravan.siren_active or int(police_hud.get("stars", 0)) > 0)

	_update_hud_overlays(delta, race_hud, police_hud, mission_hud)

	PerfDiagnostics.physics_body_count = (
		_world_sync.get_active_plane_count()
		+ _district.get_body_count()
		+ _game_elements.get_body_count()
		+ _traffic.get_active_count()
		+ int(police_hud.get("unit_count", 0))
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
		var cam_str := ""
		if _ar_plugin != null:
			cam_str = "ARKit: %s | LiDAR: %s (%d) | Planes: %d" % [
				_ar_tracking_label,
				"ON" if _lidar_supported else "OFF",
				_world_sync.get_active_mesh_count(),
				_world_sync.get_active_plane_count(),
			]
		else:
			cam_str = "Cam: LIVE(%d)" % _backdrop.active_feed_id if _backdrop.has_live_feed else "Cam: WAIT"
		_diag_label.text = "%s | %s" % [cam_str, PerfDiagnostics.format_compact()]
		_race_label.text = "$%d" % SaveIsolation.get_cash()

func _update_context_prompt(active_pos: Vector3) -> void:
	_ctx_kind = ""
	_ctx_data = {}
	if _race.is_active():
		_hud_overlays.set_context_action("")
		return

	var shop := _district.get_nearby_shop(active_pos, 0.095)
	if not shop.is_empty():
		var item_id := String(shop["item"])
		if not _combat.has_item(item_id):
			_ctx_kind = "shop"
			_ctx_data = shop
			_hud_overlays.set_context_action("BETRETEN: %s ($%d)" % [String(shop["item_title"]), int(shop["price"])])
			return

	if _on_foot:
		var cand := _traffic.find_takeover_candidate(active_pos, 0.088)
		if not cand.is_empty():
			_ctx_kind = "takeover"
			_ctx_data = cand
			_hud_overlays.set_context_action("ÜBERNEHMEN: %s" % String(cand["title"]))
			return

	var offer := _missions.get_nearby_offer(active_pos, 0.090)
	if not offer.is_empty():
		_ctx_kind = "mission"
		_ctx_data = offer
		_hud_overlays.set_context_action("AUFTRAG: %s" % String(offer["mission_title"]))
		return

	_hud_overlays.set_context_action("")

func _on_context_action_pressed() -> void:
	if _ctx_kind == "shop":
		var item_id := String(_ctx_data["item"])
		var price := int(_ctx_data["price"])
		if SaveIsolation.spend_cash(price):
			_combat.add_item(item_id)
			_district.mark_shop_visited(int(_ctx_data["id"]))
			_audio.play_cue("pickup", -3.0)
			if item_id == "nos":
				_caravan.install_nos()
			elif item_id == "wings":
				_caravan.install_wings()
			elif item_id == "siren":
				_caravan.install_siren()
			elif item_id == "motorcycle":
				_caravan.street_override_variant = ""
				_caravan.apply_profile("motorcycle")
			elif item_id == "rocket":
				_walker.set_equipped_weapon("rocket")
			_refresh_action_buttons()
			_hud_overlays.show_toast("GEKAUFT: %s!" % String(_ctx_data["item_title"]), 3.0)
		else:
			_hud_overlays.show_toast("Nicht genug Geld ($%d nötig)" % price, 2.6)
	elif _ctx_kind == "takeover":
		var res := _traffic.takeover_car(int(_ctx_data["id"]))
		if bool(res.get("ok", false)):
			_on_foot = false
			_walker.deactivate()
			_caravan.controls_enabled = true
			_caravan.set_street_override(String(res["variant"]), res["color"])
			_caravan.place_at(res["transform"])
			_police.add_offense(100, "Fahrzeugübernahme")
			_refresh_action_buttons()
			_hud_overlays.show_toast("FAHRZEUG ÜBERNOMMEN! (+100 Fahndung)", 3.0)
	elif _ctx_kind == "mission":
		_missions.open_offer(_ctx_data)
		_hud_overlays.show_mission_offer(_ctx_data)

func _update_hud_overlays(delta: float, race_hud: Dictionary, police_hud: Dictionary, mission_hud: Dictionary) -> void:
	var st_hud := _stunts.get_hud_state()
	var race_banner := ""
	var r_state := int(race_hud.get("state", ARRaceSystem.STATE_IDLE))
	if r_state == ARRaceSystem.STATE_COUNTDOWN:
		race_banner = "START IN %d..." % maxi(int(race_hud.get("countdown", 1)), 1)
	elif r_state == ARRaceSystem.STATE_RACING:
		race_banner = "PLATZ %d/5 · TOR %d/%d · %.1fs" % [
			int(race_hud.get("rank", 1)),
			int(race_hud.get("gate", 1)),
			int(race_hud.get("total_gates", 6)),
			float(race_hud.get("time_sec", 0.0)),
		]

	var mission_text := ""
	if bool(mission_hud.get("active", false)):
		mission_text = "%s · %.0fs · $%d" % [
			String(mission_hud.get("title", "")),
			float(mission_hud.get("time_remaining", 0.0)),
			int(mission_hud.get("payout", 0)),
		]

	# Directional edge arrow toward Race Gate > Mission Target > Unvisited Shop.
	var target_dict: Dictionary = { "found": false }
	var arrow_col := Color(0.18, 0.94, 1.0)
	if r_state == ARRaceSystem.STATE_RACING:
		target_dict = _race.get_active_target()
		arrow_col = Color(1.0, 0.24, 0.64)
	elif bool(mission_hud.get("active", false)):
		target_dict = _missions.get_active_target()
		arrow_col = Color(1.0, 0.80, 0.20)
	elif _placed:
		target_dict = _district.get_unvisited_shop_position()
		arrow_col = Color(0.18, 0.94, 1.0)

	var arrow_vis := false
	var arrow_pos := Vector2.ZERO
	var arrow_ang := 0.0
	var arrow_lbl := ""
	if bool(target_dict.get("found", false)):
		var wp: Vector3 = target_dict["pos"]
		var vp_sz := get_viewport().get_visible_rect().size
		var sp := _camera.unproject_position(wp)
		var behind := _camera.is_position_behind(wp)
		if behind:
			sp = vp_sz - sp
		if behind or sp.x < 40.0 or sp.x > vp_sz.x - 40.0 or sp.y < 60.0 or sp.y > vp_sz.y - 60.0:
			var center := vp_sz * 0.5
			var dir := (sp - center).normalized()
			arrow_vis = true
			arrow_ang = dir.angle()
			arrow_pos = Vector2(
				clampf(center.x + dir.x * (vp_sz.x * 0.42), 48.0, vp_sz.x - 48.0),
				clampf(center.y + dir.y * (vp_sz.y * 0.36), 86.0, vp_sz.y - 110.0)
			)
			arrow_lbl = String(target_dict.get("label", target_dict.get("title", "")))

	_hud_overlays.update_hud_state({
		"speed_mps": _caravan.speed_mps,
		"damage_pct": _caravan.damage_pct,
		"nos_fraction": _caravan.nos_fuel / 10.0 if _caravan.nos_installed else 0.0,
		"wings": _caravan.wings_installed,
		"on_foot": _on_foot,
		"cash": SaveIsolation.get_cash(),
		"held_weapon": _combat.held_weapon,
		"wanted_stars": int(police_hud.get("stars", 0)),
		"hide_progress": float(police_hud.get("hide_progress", 0.0)),
		"in_sight": bool(police_hud.get("in_sight", false)),
		"wanted_banner": String(police_hud.get("banner", "")),
		"stunt_label": String(st_hud["label"]),
		"combo_count": int(st_hud["combo_count"]),
		"combo_mult": float(st_hud["combo_mult"]),
		"combo_progress": float(st_hud["combo_progress"]),
		"mission_text": mission_text,
		"race_banner": race_banner,
		"arrow_visible": arrow_vis,
		"arrow_pos": arrow_pos,
		"arrow_angle": arrow_ang,
		"arrow_color": arrow_col,
		"arrow_label": arrow_lbl,
	}, delta)

func _refresh_action_buttons() -> void:
	_nos_button.visible = not _on_foot and _caravan.nos_installed
	_siren_button.visible = not _on_foot and _caravan.siren_installed
	_weapon_wheel_button.visible = _on_foot
	_fire_button.visible = _on_foot
	_mode_button.text = "EINSTEIGEN" if _on_foot else "AUSSTEIGEN"
	_gas_button.text = "VOR" if _on_foot else "GAS"
	_brake_button.text = "ZURÜCK" if _on_foot else "BREMSE"

func _update_placement_reticle() -> void:
	var vp_size := get_viewport().get_visible_rect().size
	var vp_center := vp_size * 0.5
	if _ar_plugin != null:
		var hit: Dictionary = _ar_plugin.call("raycast_floor", 0.5, 0.5)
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
		var vp_size := get_viewport().get_visible_rect().size
		var nx := clampf(tap_pos.x / maxf(vp_size.x, 1.0), 0.0, 1.0)
		var ny := clampf(tap_pos.y / maxf(vp_size.y, 1.0), 0.0, 1.0)
		var hit: Dictionary = _ar_plugin.call("raycast_floor", nx, ny)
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
	_origin = pos
	_game_elements.hide_reticle()
	_district.build_at(pos)
	_game_elements.build_course_at(pos)
	_traffic.spawn_traffic(_district.get_street_waypoints())
	_missions.spawn_givers(pos)
	_lighting_rig.anchor_atmosphere_to(pos)
	var spawn := Transform3D(Basis.IDENTITY, pos + Vector3(0.0, 0.016, 0.0))
	_caravan.visible = true
	_caravan.controls_enabled = true
	_caravan.place_at(spawn)
	_refresh_action_buttons()
	_status_label.text = "Room Rallye aktiv – Bezirk erkunden!"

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

func _on_nos_down() -> void:
	_caravan.nos_pressed = true
	if _caravan.nos_installed and _caravan.nos_fuel > 0.01:
		_audio.play_cue("boost", -4.0)

func _on_nos_up() -> void:
	_caravan.nos_pressed = false

func _on_siren_pressed() -> void:
	var active := _caravan.toggle_siren()
	_siren_button.text = "SIRENE: AN" if active else "SIRENE: AUS"

func _on_weapon_wheel_pressed() -> void:
	_hud_overlays.show_weapon_wheel(_combat.get_weapons(), _combat.held_weapon)

func _on_fire_pressed() -> void:
	if not _on_foot:
		return
	_walker.play_attack_swing()
	_combat.fire_active_weapon(_walker.global_position, _walker.global_transform.basis.z)

func _on_garage_pressed() -> void:
	_hud_overlays.toggle_garage(_caravan.profile_id, _caravan.damage_pct)

func _on_records_pressed() -> void:
	_hud_overlays.toggle_records()

func _on_race_pressed() -> void:
	if not _placed:
		return
	if _race.is_active():
		_race.cancel_race()
		_caravan.controls_enabled = true
		_race_button.text = "RENNEN"
		_hud_overlays.show_toast("Rennen abgebrochen", 2.0)
	else:
		_on_foot = false
		_walker.deactivate()
		_refresh_action_buttons()
		_race.start_race(_origin, _caravan)
		_race_button.text = "ABBRUCH"

func _on_quality_pressed() -> void:
	var preset := _lighting_rig.cycle_next_preset(_post_mat)
	if _quality_button != null:
		_quality_button.text = "GRAFIK: " + preset

func _on_garage_buy_vehicle(vid: String) -> void:
	var cfg := VehicleProfiles.get_profile(vid)
	var price := int(cfg["price"])
	if SaveIsolation.spend_cash(price):
		SaveIsolation.own_vehicle(vid)
		_on_garage_select_vehicle(vid)
		_hud_overlays.show_toast("GEKAUFT: %s!" % String(cfg["title"]), 2.8)
	else:
		_hud_overlays.show_toast("Nicht genug Geld ($%d nötig)" % price, 2.5)

func _on_garage_select_vehicle(vid: String) -> void:
	SaveIsolation.data["selected_vehicle"] = vid
	SaveIsolation.save_state()
	_caravan.restore_owned_vehicle()
	_hud_overlays.show_toast("Aktiv: %s" % String(VehicleProfiles.get_profile(vid)["title"]), 2.0)

func _on_garage_buy_upgrade(key: String, val, cost: int) -> void:
	if SaveIsolation.spend_cash(cost):
		SaveIsolation.set_upgrade(_caravan.profile_id, key, val)
		_caravan.apply_profile(_caravan.profile_id)
		_audio.play_cue("pickup", -4.0)
		_hud_overlays.show_toast("Upgrade installiert!", 2.2)
	else:
		_hud_overlays.show_toast("Nicht genug Geld ($%d nötig)" % cost, 2.4)

func _on_garage_repair() -> void:
	var cost := int(ceil(_caravan.damage_pct * 2.0))
	if SaveIsolation.spend_cash(cost):
		_caravan.repair_vehicle()
		_hud_overlays.show_toast("Fahrzeug repariert!", 2.2)
	else:
		_hud_overlays.show_toast("Nicht genug Geld ($%d nötig)" % cost, 2.4)

func _on_mode_pressed() -> void:
	if not _placed:
		return
	if not _on_foot:
		_on_foot = true
		_caravan.controls_enabled = false
		_walker.activate_at(_caravan.get_door_world_position())
		_walker.set_equipped_weapon(_combat.held_weapon)
		_status_label.text = "Pilot zu Fuß – Shops, Waffen & Autos"
	else:
		_on_foot = false
		_walker.deactivate()
		_caravan.controls_enabled = true
		_status_label.text = "Room Rallye aktiv – Bezirk erkunden!"
	_refresh_action_buttons()

func _on_reset_pressed() -> void:
	SaveIsolation.increment_resets()
	_race.cancel_race()
	_police.reset_pursuit()
	_stunts.cancel_combo()
	_combat.clear_all()
	_race_button.text = "RENNEN"
	if _placed:
		_on_foot = false
		_walker.deactivate()
		_caravan.controls_enabled = true
		_caravan.restore_owned_vehicle()
		_caravan.repair_vehicle()
		_caravan.reset_in_place()
		_game_elements.reset_progress()
		_district.build_at(_origin)
		_traffic.spawn_traffic(_district.get_street_waypoints())
		_missions.spawn_givers(_origin)
		_refresh_action_buttons()
		_status_label.text = "Room Rallye aktiv – Bezirk erkunden!"
	PerfDiagnostics.export_report()

func _on_restore_classic_pressed() -> void:
	SafeModeGuard.restore_classic_mode()

func _on_dismiss_safe_mode_pressed() -> void:
	SafeModeGuard.dismiss_safe_mode()
	_safe_panel.visible = false
