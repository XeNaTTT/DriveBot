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

@onready var _wheel_fl: VehicleWheel3D = $WheelFL
@onready var _wheel_fr: VehicleWheel3D = $WheelFR
@onready var _wheel_rl: VehicleWheel3D = $WheelRL
@onready var _wheel_rr: VehicleWheel3D = $WheelRR
@onready var _body_mesh: MeshInstance3D = $BodyMesh

func _ready() -> void:
	apply_profile(SaveIsolation.data.get("selected_vehicle", "compact"))
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)

func apply_profile(id: String) -> void:
	profile_id = id
	var cfg := VehicleProfiles.get_profile(id)
	_engine_force = float(cfg["engine_force"])
	_brake_force = float(cfg["brake_force"])
	_max_steer = float(cfg["max_steer_rad"])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = cfg["body_color"]
	mat.roughness = 0.38
	if _body_mesh != null:
		_body_mesh.material_override = mat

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
		return

	var inverted := bool(SaveIsolation.data.get("steering_inverted", false))
	var sens := clampf(float(SaveIsolation.data.get("steering_sensitivity", 1.0)), 0.5, 2.0)
	var target_steer := clampf(tilt_steer * sens * (-1.0 if inverted else 1.0), -1.0, 1.0) * _max_steer
	steering = move_toward(steering, target_steer, delta * 3.5)

	var forward_speed := linear_velocity.dot(global_transform.basis.z)
	if brake_pressed:
		if forward_speed > 0.015:
			engine_force = 0.0
			brake = _brake_force
		else:
			brake = 0.0
			engine_force = -_engine_force * 0.65
	elif throttle_pressed:
		brake = 0.0
		engine_force = _engine_force
	else:
		engine_force = 0.0
		brake = _brake_force * 0.15

	var grounded := (
		(_wheel_fl != null and _wheel_fl.is_in_contact()) or
		(_wheel_fr != null and _wheel_fr.is_in_contact()) or
		(_wheel_rl != null and _wheel_rl.is_in_contact()) or
		(_wheel_rr != null and _wheel_rr.is_in_contact())
	)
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
