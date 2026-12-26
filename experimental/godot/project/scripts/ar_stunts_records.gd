class_name ARStuntsRecords
extends Node

## Real-time Room Rallye Stunt Detector & Combo Manager:
## Detects Airtime/Big Air/Mega Air, Long Jump, High Jump, Perfect Landing,
## Drift, Donut, Near Miss, and Top Speed ("Vollgas"), banking combos into SaveIsolation.

signal stunt_triggered(label: String, points: int, combo_mult: float)
signal combo_banked(total_points: int)

var combo_count: int = 0
var combo_base_points: int = 0
var combo_timer: float = 0.0
var last_label: String = ""
var last_label_timer: float = 0.0

var _was_grounded: bool = true
var _air_time: float = 0.0
var _jump_origin: Vector3 = Vector3.ZERO
var _jump_peak_y: float = 0.0
var _drift_time: float = 0.0
var _drift_dist: float = 0.0
var _drift_yaw: float = 0.0
var _last_yaw: float = 0.0
var _top_speed_armed: bool = true
var _near_miss_cooldown: float = 0.0

func get_combo_multiplier() -> float:
	if combo_count <= 1:
		return 1.0
	return minf(5.0, 1.0 + 0.5 * float(combo_count - 1))

func cancel_combo() -> void:
	combo_count = 0
	combo_base_points = 0
	combo_timer = 0.0

func _award_stunt(label: String, pts: int) -> void:
	combo_count += 1
	combo_base_points += pts
	combo_timer = 3.0
	last_label = "%s +%d" % [label, pts]
	last_label_timer = 2.4
	emit_signal("stunt_triggered", label, pts, get_combo_multiplier())

func update_stunts(delta: float, car: CaravanController, traffic_cars: Array[Dictionary]) -> void:
	if last_label_timer > 0.0:
		last_label_timer = maxf(0.0, last_label_timer - delta)
	if _near_miss_cooldown > 0.0:
		_near_miss_cooldown = maxf(0.0, _near_miss_cooldown - delta)

	if car == null or not car.controls_enabled:
		return

	var pos := car.global_position
	var spd := car.speed_mps
	var yaw := car.rotation.y
	SaveIsolation.record_stat_max("best_speed_mps", spd)

	# Airborne jump detection.
	if not car.is_grounded:
		if _was_grounded:
			_was_grounded = false
			_air_time = 0.0
			_jump_origin = pos
			_jump_peak_y = pos.y
		_air_time += delta
		_jump_peak_y = maxf(_jump_peak_y, pos.y)
		if combo_timer > 0.0:
			combo_timer = 3.0
	elif not _was_grounded:
		_was_grounded = true
		if _air_time >= 0.22:
			SaveIsolation.record_stat_max("best_airtime_sec", _air_time)
			if _air_time >= 1.0:
				_award_stunt("MEGA AIR", 500)
			elif _air_time >= 0.50:
				_award_stunt("BIG AIR", 250)
			else:
				_award_stunt("AIRTIME", 100)
			var long_d := Vector2(pos.x - _jump_origin.x, pos.z - _jump_origin.z).length()
			if long_d >= 0.06:
				SaveIsolation.record_stat_max("best_long_jump_m", long_d)
				_award_stunt("WEITSPRUNG", int(clampf(long_d * 540.0, 100.0, 1000.0)))
			var high_d := _jump_peak_y - _jump_origin.y
			if high_d >= 0.015:
				SaveIsolation.record_stat_max("best_high_jump_m", high_d)
				_award_stunt("HOCHSPRUNG", int(clampf(high_d * 3100.0, 100.0, 750.0)))
			if car.global_transform.basis.y.dot(Vector3.UP) >= 0.94 and car.wheel_contact_count >= 3:
				_award_stunt("PERFEKTE LANDUNG", 250)

	# Drift & Donut detection.
	var drifting := car.is_grounded and spd >= 0.14 and car.lateral_slip >= 0.28
	if drifting:
		_drift_time += delta
		_drift_dist += spd * delta
		_drift_yaw += absf(angle_difference(_last_yaw, yaw))
		if combo_timer > 0.0:
			combo_timer = 3.0
	else:
		if _drift_time >= 0.35:
			if _drift_yaw >= TAU * 0.92:
				_award_stunt("DONUT", 150)
			else:
				SaveIsolation.record_stat_max("best_drift_m", _drift_dist)
				_award_stunt("DRIFT", int(clampf(_drift_dist * 640.0, 50.0, 1000.0)))
		_drift_time = 0.0
		_drift_dist = 0.0
		_drift_yaw = 0.0
	_last_yaw = yaw

	# Top Speed ("VOLLGAS").
	if _top_speed_armed and spd >= 0.55 and car.is_grounded:
		_top_speed_armed = false
		_award_stunt("VOLLGAS", 50)
	elif not _top_speed_armed and spd < 0.30:
		_top_speed_armed = true

	# Near Miss with moving traffic.
	if _near_miss_cooldown <= 0.0 and spd >= 0.18:
		for tc in traffic_cars:
			var tpos: Vector3 = tc["pos"]
			var d := Vector2(pos.x - tpos.x, pos.z - tpos.z).length()
			if d > 0.032 and d < 0.064:
				_near_miss_cooldown = 1.6
				_award_stunt("BEINAHEUNFALL", 200)
				break

	# Combo expiry banks score once.
	if combo_timer > 0.0 and car.is_grounded and not drifting:
		combo_timer -= delta
		if combo_timer <= 0.0:
			var banked := int(round(float(combo_base_points) * get_combo_multiplier()))
			SaveIsolation.add_stat_total("total_stunt_points", float(banked))
			SaveIsolation.record_stat_max("best_combo_score", float(banked))
			emit_signal("combo_banked", banked)
			combo_count = 0
			combo_base_points = 0

func get_hud_state() -> Dictionary:
	return {
		"label": last_label if last_label_timer > 0.0 else "",
		"combo_count": combo_count,
		"combo_mult": get_combo_multiplier(),
		"combo_progress": clampf(combo_timer / 3.0, 0.0, 1.0),
	}
