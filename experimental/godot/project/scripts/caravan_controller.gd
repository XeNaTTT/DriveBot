class_name CaravanController
extends VehicleBody3D

## Miniature 5 cm vehicle controller using Godot's Jolt Physics VehicleBody3D.
## Supports gas, brake/reverse, tilt steering, miniature suspension tuning,
## garage upgrades (engine/turbo/suspension/tires), NOS boost, Cessna glider wings,
## flashing police siren lightbar, damage, and street-car takeover overrides.

signal impact_detected(speed: float)
signal jump_landed(airtime_sec: float)

var profile_id: String = "compact"
var street_override_variant: String = ""
var street_override_color: Color = Color.WHITE
var throttle_pressed: bool = false
var brake_pressed: bool = false
var nos_pressed: bool = false
var tilt_steer: float = 0.0
var controls_enabled: bool = true
var collision_count: int = 0
var airtime_sec: float = 0.0
var was_airborne: bool = false

# Room Rallye equipment & telemetry state.
var wings_installed: bool = false
var nos_installed: bool = false
var nos_fuel: float = 0.0
var is_boosting: bool = false
var siren_installed: bool = false
var siren_active: bool = false
var damage_pct: float = 0.0
var speed_mps: float = 0.0
var is_grounded: bool = true
var wheel_contact_count: int = 0
var lateral_slip: float = 0.0
var total_distance_m: float = 0.0

var _engine_force: float = 0.62
var _brake_force: float = 0.42
var _max_steer: float = 0.58
var _spawn_transform: Transform3D = Transform3D.IDENTITY
var _visual_root: Node3D = null
var _brake_mat: StandardMaterial3D = null
var _reverse_mat: StandardMaterial3D = null
var _contact_shadow: MeshInstance3D = null
var _wing_root: Node3D = null
var _siren_root: Node3D = null
var _siren_red_mat: StandardMaterial3D = null
var _siren_blue_mat: StandardMaterial3D = null
var _nos_root: Node3D = null
var _wheels_upgraded: bool = false
var _siren_phase: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _has_last_pos: bool = false

const PROFILE_ORDER: PackedStringArray = PackedStringArray(["compact", "sport", "offroad"])

@onready var _wheel_fl: VehicleWheel3D = $WheelFL
@onready var _wheel_fr: VehicleWheel3D = $WheelFR
@onready var _wheel_rl: VehicleWheel3D = $WheelRL
@onready var _wheel_rr: VehicleWheel3D = $WheelRR
@onready var _body_mesh: MeshInstance3D = $BodyMesh

func _ready() -> void:
	_upgrade_wheels()
	_tune_miniature_suspension("stock", "stock")
	apply_profile(SaveIsolation.data.get("selected_vehicle", "compact"))
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)

func _upgrade_wheels() -> void:
	if _wheels_upgraded:
		return
	_wheels_upgraded = true
	for wheel in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		if wheel == null:
			continue
		var old_mesh := wheel.get_node_or_null("Mesh") as MeshInstance3D
		if old_mesh != null:
			old_mesh.visible = false
		var upgraded := VehicleVisualBuilder.build_wheel_visual(wheel.wheel_radius, 0.0042)
		wheel.add_child(upgraded)

func _tune_miniature_suspension(susp_tier: String, tire_tier: String) -> void:
	var stiffness := 32.0
	var rest := 0.0045
	var travel := 0.0040
	if susp_tier == "sport":
		stiffness = 40.0
		rest = 0.0038
	elif susp_tier == "rally":
		stiffness = 34.0
		rest = 0.0052
		travel = 0.0050
	elif susp_tier == "offroad":
		stiffness = 28.0
		rest = 0.0058
		travel = 0.0056

	var friction := 3.2
	if tire_tier == "sport":
		friction = 4.0
	elif tire_tier == "drift":
		friction = 1.9
	elif tire_tier == "offroad":
		friction = 3.6

	for wheel in [_wheel_fl, _wheel_fr, _wheel_rl, _wheel_rr]:
		if wheel == null:
			continue
		wheel.position.y = -0.0042
		wheel.wheel_rest_length = rest
		wheel.suspension_travel = travel
		wheel.suspension_stiffness = stiffness
		wheel.suspension_max_force = 6.0
		wheel.damping_compression = 1.2
		wheel.damping_relaxation = 1.6
		wheel.wheel_friction_slip = friction

func apply_profile(id: String) -> void:
	profile_id = id
	var active_cfg_id := street_override_variant if not street_override_variant.is_empty() else id
	var cfg := VehicleProfiles.get_profile(active_cfg_id)
	var up := SaveIsolation.get_upgrades(id)
	var engine_lv := clampi(int(up.get("engine", 0)), 0, 3)
	var has_turbo := bool(up.get("turbo", false))
	var susp_tier := String(up.get("suspension", "stock"))
	var tire_tier := String(up.get("tires", "stock"))

	var power_mult := 1.0 + float(engine_lv) * 0.14 + (0.18 if has_turbo else 0.0)
	_engine_force = minf(1.45, float(cfg["engine_force"]) * power_mult)
	_brake_force = float(cfg["brake_force"]) * (1.15 if tire_tier == "sport" else 1.0)
	_max_steer = float(cfg["max_steer_rad"])
	_tune_miniature_suspension(susp_tier, tire_tier)

	if _visual_root != null:
		_visual_root.queue_free()
		_visual_root = null
	_brake_mat = null
	_reverse_mat = null
	_contact_shadow = null
	_wing_root = null
	_siren_root = null
	_siren_red_mat = null
	_siren_blue_mat = null
	_nos_root = null

	var display_color: Color = street_override_color if not street_override_variant.is_empty() else cfg["body_color"]
	var built := VehicleVisualBuilder.build_player_vehicle_visual(
		id,
		display_color,
		{
			"wings": wings_installed,
			"siren": siren_installed,
			"street_variant": street_override_variant,
		}
	)
	_visual_root = built["root"] as Node3D
	_brake_mat = built["brake_mat"] as StandardMaterial3D
	_reverse_mat = built["reverse_mat"] as StandardMaterial3D
	_contact_shadow = built["contact_shadow"] as MeshInstance3D
	_wing_root = built["wing_root"] as Node3D
	_siren_root = built["siren_root"] as Node3D
	_siren_red_mat = built["siren_red_mat"] as StandardMaterial3D
	_siren_blue_mat = built["siren_blue_mat"] as StandardMaterial3D
	_nos_root = built["nos_root"] as Node3D
	add_child(_visual_root)
	if _body_mesh != null:
		_body_mesh.visible = false

func set_street_override(variant: String, color: Color) -> void:
	street_override_variant = variant
	street_override_color = color
	damage_pct = 0.0
	apply_profile(profile_id)

func restore_owned_vehicle() -> void:
	street_override_variant = ""
	apply_profile(SaveIsolation.data.get("selected_vehicle", "compact"))

func install_wings() -> void:
	wings_installed = true
	if _wing_root != null:
		_wing_root.visible = true

func install_nos() -> void:
	nos_installed = true
	nos_fuel = 10.0

func install_siren() -> void:
	siren_installed = true
	siren_active = true
	if _siren_root != null:
		_siren_root.visible = true

func toggle_siren() -> bool:
	if not siren_installed:
		return false
	siren_active = not siren_active
	return siren_active

func repair_vehicle() -> void:
	damage_pct = 0.0

func cycle_next_profile() -> String:
	var idx := PROFILE_ORDER.find(profile_id)
	var next_id: String = PROFILE_ORDER[(idx + 1) % PROFILE_ORDER.size()]
	street_override_variant = ""
	SaveIsolation.data["selected_vehicle"] = next_id
	SaveIsolation.save_state()
	apply_profile(next_id)
	return next_id

func place_at(target_transform: Transform3D) -> void:
	_spawn_transform = target_transform
	reset_in_place()

func reset_in_place() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = _spawn_transform
	airtime_sec = 0.0
	was_airborne = false
	is_boosting = false
	engine_force = 0.0
	brake = _brake_force
	steering = 0.0
	_has_last_pos = false

func get_door_world_position() -> Vector3:
	return global_transform * Vector3(-0.028, 0.0, 0.004)

func _physics_process(delta: float) -> void:
	# Siren lightbar strobing at 7 Hz.
	if _siren_root != null and _siren_root.visible:
		if siren_active:
			_siren_phase += delta * 14.0
			var flip := sin(_siren_phase) >= 0.0
			if _siren_red_mat != null:
				_siren_red_mat.emission_energy_multiplier = 4.6 if flip else 0.4
			if _siren_blue_mat != null:
				_siren_blue_mat.emission_energy_multiplier = 0.4 if flip else 4.6
		else:
			if _siren_red_mat != null:
				_siren_red_mat.emission_energy_multiplier = 0.35
			if _siren_blue_mat != null:
				_siren_blue_mat.emission_energy_multiplier = 0.35

	speed_mps = linear_velocity.length()
	if _has_last_pos:
		var step_d := Vector2(global_position.x - _last_pos.x, global_position.z - _last_pos.z).length()
		if step_d < 0.25:
			total_distance_m += step_d
	_last_pos = global_position
	_has_last_pos = true

	var forward_dir := global_transform.basis.z
	var right_dir := global_transform.basis.x
	var forward_speed := linear_velocity.dot(forward_dir)
	var lat_speed := absf(linear_velocity.dot(right_dir))
	lateral_slip = lat_speed / maxf(speed_mps, 0.05)

	if not controls_enabled:
		engine_force = 0.0
		brake = _brake_force
		is_boosting = false
		if _nos_root != null:
			_nos_root.visible = false
		if _brake_mat != null:
			_brake_mat.emission_energy_multiplier = 1.1
		if _reverse_mat != null:
			_reverse_mat.emission_energy_multiplier = 0.2
		return

	var inverted := bool(SaveIsolation.data.get("steering_inverted", false))
	var sens := clampf(float(SaveIsolation.data.get("steering_sensitivity", 1.0)), 0.5, 2.0)
	var target_steer := clampf(tilt_steer * sens * (-1.0 if inverted else 1.0), -1.0, 1.0) * _max_steer
	steering = move_toward(steering, target_steer, delta * 3.8)

	is_boosting = nos_installed and nos_fuel > 0.01 and nos_pressed and throttle_pressed
	var boost_mult := 1.50 if is_boosting else 1.0
	if is_boosting:
		nos_fuel = maxf(0.0, nos_fuel - maxf(speed_mps * delta, delta * 0.45))
	if _nos_root != null:
		_nos_root.visible = is_boosting

	var reversing := false
	var braking_hard := false
	if brake_pressed:
		if forward_speed > 0.015:
			engine_force = 0.0
			brake = _brake_force
			braking_hard = true
		else:
			brake = 0.0
			engine_force = -_engine_force * 0.65
			reversing = true
	elif throttle_pressed:
		brake = 0.0
		engine_force = _engine_force * boost_mult
	else:
		engine_force = 0.0
		brake = _brake_force * 0.14

	if _brake_mat != null:
		_brake_mat.emission_energy_multiplier = 4.2 if braking_hard else 1.1
	if _reverse_mat != null:
		_reverse_mat.emission_energy_multiplier = 3.2 if reversing else 0.25

	var contacts := 0
	if _wheel_fl != null and _wheel_fl.is_in_contact(): contacts += 1
	if _wheel_fr != null and _wheel_fr.is_in_contact(): contacts += 1
	if _wheel_rl != null and _wheel_rl.is_in_contact(): contacts += 1
	if _wheel_rr != null and _wheel_rr.is_in_contact(): contacts += 1
	wheel_contact_count = contacts
	is_grounded = contacts > 0

	# Glider wings provide smooth aerodynamic glide lift when airborne & moving forward.
	if not is_grounded and wings_installed and forward_speed > 0.08:
		if linear_velocity.y < 0.0:
			apply_central_force(Vector3.UP * mass * 6.2)

	if _contact_shadow != null:
		var air_fade := clampf(1.0 - airtime_sec * 1.4, 0.20, 1.0)
		_contact_shadow.visible = air_fade > 0.22
		var spread := lerpf(1.0, 1.35, 1.0 - air_fade)
		_contact_shadow.scale = Vector3(spread, 1.0, spread)

	if not is_grounded:
		airtime_sec += delta
		was_airborne = true
	elif was_airborne:
		if airtime_sec >= 0.22:
			emit_signal("jump_landed", airtime_sec)
			SaveIsolation.record_airtime(airtime_sec)
		airtime_sec = 0.0
		was_airborne = false

func _on_body_entered(_body: Node) -> void:
	var spd := linear_velocity.length()
	if spd >= 0.05:
		collision_count += 1
		if spd >= 0.20:
			damage_pct = minf(100.0, damage_pct + clampf((spd - 0.14) * 32.0, 4.0, 26.0))
		emit_signal("impact_detected", spd)
