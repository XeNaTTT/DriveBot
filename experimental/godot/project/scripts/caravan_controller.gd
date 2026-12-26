class_name CaravanController
extends VehicleBody3D

## Miniature 5 cm caravan controller using Godot's Jolt Physics VehicleBody3D.
## Supports gas, brake/reverse, CoreMotion tilt steering, visible wheel rotation,
## collision counting, slope/jump airtime tracking, and in-place reset (no ARSession teardown).

signal impact_detected(speed: float)
signal jump_landed(airtime_sec: float)

var profile_id: String = "compact"
var throttle_pressed: bool = false
var brake_pressed: bool = false
var tilt_steer: float = 0.0
var controls_enabled: bool = true
var collision_count: int = 0
var airtime_sec: float = 0.0
var was_airborne: bool = false

var _engine_force: float = 0.52
var _brake_force: float = 0.34
var _max_steer: float = 0.58
var _spawn_transform: Transform3D = Transform3D.IDENTITY
var _visual_root: Node3D = null
var _brake_mat: StandardMaterial3D = null
var _reverse_mat: StandardMaterial3D = null
var _contact_shadow: MeshInstance3D = null
var _wheels_upgraded: bool = false

const PROFILE_ORDER := ["compact", "sport", "offroad"]

@onready var _wheel_fl: VehicleWheel3D = $WheelFL
@onready var _wheel_fr: VehicleWheel3D = $WheelFR
@onready var _wheel_rl: VehicleWheel3D = $WheelRL
@onready var _wheel_rr: VehicleWheel3D = $WheelRR
@onready var _body_mesh: MeshInstance3D = $BodyMesh

func _ready() -> void:
	_upgrade_wheels()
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

func apply_profile(id: String) -> void:
	profile_id = id
	var cfg := VehicleProfiles.get_profile(id)
	_engine_force = float(cfg["engine_force"])
	_brake_force = float(cfg["brake_force"])
	_max_steer = float(cfg["max_steer_rad"])

	if _visual_root != null:
		_visual_root.queue_free()
		_visual_root = null
	_brake_mat = null
	_reverse_mat = null
	_contact_shadow = null

	var built := VehicleVisualBuilder.build_player_vehicle_visual(id, cfg["body_color"])
	_visual_root = built["root"] as Node3D
	_brake_mat = built["brake_mat"] as StandardMaterial3D
	_reverse_mat = built["reverse_mat"] as StandardMaterial3D
	_contact_shadow = built["contact_shadow"] as MeshInstance3D
	add_child(_visual_root)
	if _body_mesh != null:
		_body_mesh.visible = false

func cycle_next_profile() -> String:
	var idx := PROFILE_ORDER.find(profile_id)
	var next_id := PROFILE_ORDER[(idx + 1) % PROFILE_ORDER.size()]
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
	engine_force = 0.0
	brake = _brake_force
	steering = 0.0

func get_door_world_position() -> Vector3:
	return global_transform * Vector3(-0.024, 0.0, 0.004)

func _physics_process(delta: float) -> void:
	if not controls_enabled:
		engine_force = 0.0
		brake = _brake_force
		if _brake_mat != null:
			_brake_mat.emission_energy_multiplier = 1.1
		if _reverse_mat != null:
			_reverse_mat.emission_energy_multiplier = 0.2
		return

	var inverted := bool(SaveIsolation.data.get("steering_inverted", false))
	var sens := clampf(float(SaveIsolation.data.get("steering_sensitivity", 1.0)), 0.5, 2.0)
	var target_steer := clampf(tilt_steer * sens * (-1.0 if inverted else 1.0), -1.0, 1.0) * _max_steer
	steering = move_toward(steering, target_steer, delta * 3.5)

	var forward_speed := linear_velocity.dot(global_transform.basis.z)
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
		engine_force = _engine_force
	else:
		engine_force = 0.0
		brake = _brake_force * 0.15

	# Dynamic HDR brake/reverse light feedback for natural lens bloom.
	if _brake_mat != null:
		_brake_mat.emission_energy_multiplier = 4.2 if braking_hard else 1.1
	if _reverse_mat != null:
		_reverse_mat.emission_energy_multiplier = 3.2 if reversing else 0.25

	var grounded := (
		(_wheel_fl != null and _wheel_fl.is_in_contact()) or
		(_wheel_fr != null and _wheel_fr.is_in_contact()) or
		(_wheel_rl != null and _wheel_rl.is_in_contact()) or
		(_wheel_rr != null and _wheel_rr.is_in_contact())
	)
	if _contact_shadow != null:
		var air_fade := clampf(1.0 - airtime_sec * 1.4, 0.20, 1.0)
		_contact_shadow.visible = air_fade > 0.22
		var spread := lerpf(1.0, 1.35, 1.0 - air_fade)
		_contact_shadow.scale = Vector3(spread, 1.0, spread)
	if not grounded:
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
		emit_signal("impact_detected", spd)
