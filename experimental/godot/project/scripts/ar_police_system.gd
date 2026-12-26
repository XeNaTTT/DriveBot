class_name ARPoliceSystem
extends Node3D

## Full Room Rallye 1–5 Star Wanted & Pursuit System (matching RallyPursuit.h thresholds):
## - 1★=100, 2★=250, 3★=450, 4★=700, 5★=1000
## - Hide timers: 6 / 10 / 15 / 20 / 25 s
## - Spawns up to 4 BAY-PD units (cruiser, interceptor, suv) + 5-star Helicopter with searchlight!

signal player_busted()
signal player_escaped(stars: int, bonus: int)
signal unit_destroyed(bonus: int)

const STAR_THRESHOLDS: PackedInt32Array = PackedInt32Array([100, 250, 450, 700, 1000])
const HIDE_TIMES: PackedFloat32Array = PackedFloat32Array([6.0, 10.0, 15.0, 20.0, 25.0])

var heat_points: int = 0
var wanted_stars: int = 0
var hide_timer: float = 0.0
var bust_timer: float = 0.0
var in_sight: bool = false
var banner_text: String = ""
var banner_timer: float = 0.0

var _root: Node3D = null
var _units: Array[Dictionary] = []
var _heli: Dictionary = {}
var _heli_angle: float = 0.0
var _siren_phase: float = 0.0

func _ready() -> void:
	_root = Node3D.new()
	_root.name = "PoliceRoot"
	add_child(_root)

func reset_pursuit() -> void:
	heat_points = 0
	wanted_stars = 0
	hide_timer = 0.0
	bust_timer = 0.0
	in_sight = false
	for u in _units:
		(u["node"] as Node3D).queue_free()
	_units.clear()
	if not _heli.is_empty():
		(_heli["root"] as Node3D).queue_free()
		_heli.clear()

func add_offense(points: int, _reason: String = "") -> void:
	if points <= 0:
		return
	heat_points += points
	var new_stars := 0
	for i in range(STAR_THRESHOLDS.size()):
		if heat_points >= STAR_THRESHOLDS[i]:
			new_stars = i + 1
	if new_stars > wanted_stars:
		wanted_stars = new_stars
		hide_timer = HIDE_TIMES[wanted_stars - 1]
	in_sight = wanted_stars > 0

func trigger_stars(stars: int) -> void:
	var clamped := clampi(stars, 1, 5)
	if wanted_stars < clamped:
		heat_points = STAR_THRESHOLDS[clamped - 1]
		wanted_stars = clamped
		hide_timer = HIDE_TIMES[clamped - 1]
		in_sight = true

func _desired_unit_count() -> int:
	return mini(wanted_stars, 4)

func _spawn_unit(tier: String, origin: Vector3, idx: int) -> void:
	var built := VehicleVisualBuilder.build_police_car(tier)
	var node: Node3D = built["root"]
	_root.add_child(node)
	var ang := float(idx) * (PI * 0.5) + 0.35
	node.global_position = origin + Vector3(cos(ang) * 0.32, 0.0, sin(ang) * 0.32)
	_units.append({
		"node": node,
		"red_mat": built["red_mat"],
		"blue_mat": built["blue_mat"],
		"speed": 0.105 if tier == "cruiser" else (0.122 if tier == "interceptor" else 0.095),
		"tier": tier,
	})

func _ensure_heli(origin: Vector3) -> void:
	if not _heli.is_empty():
		return
	_heli = VehicleVisualBuilder.build_police_helicopter()
	_root.add_child(_heli["root"])
	(_heli["root"] as Node3D).global_position = origin + Vector3(0.24, 0.24, 0.0)

func damage_police_near(world_pos: Vector3, radius: float = 0.095) -> int:
	var destroyed := 0
	var i := _units.size() - 1
	while i >= 0:
		var node: Node3D = _units[i]["node"]
		if Vector2(node.global_position.x - world_pos.x, node.global_position.z - world_pos.z).length() <= radius:
			node.queue_free()
			_units.remove_at(i)
			destroyed += 1
			add_offense(150, "Polizeifahrzeug zerstört")
			SaveIsolation.add_stat_total("total_stunt_points", 150.0)
			emit_signal("unit_destroyed", 150)
		i -= 1
	return destroyed

func update_pursuit(delta: float, player_pos: Vector3, player_speed: float, paused: bool) -> Dictionary:
	if banner_timer > 0.0:
		banner_timer = maxf(0.0, banner_timer - delta)
		if banner_timer <= 0.0:
			banner_text = ""

	if wanted_stars <= 0 or paused:
		return get_hud_state()

	_siren_phase += delta * 15.0
	var flip := sin(_siren_phase) >= 0.0

	while _units.size() < _desired_unit_count():
		var idx := _units.size()
		var tier := "cruiser" if idx == 0 else ("interceptor" if idx == 1 else ("suv" if idx == 3 else "cruiser"))
		_spawn_unit(tier, player_pos, idx)

	if wanted_stars >= 5:
		_ensure_heli(player_pos)

	var nearest_d := 99.0
	for u in _units:
		var node: Node3D = u["node"]
		var to_p := player_pos - node.global_position
		to_p.y = 0.0
		var d := to_p.length()
		nearest_d = minf(nearest_d, d)
		if d > 0.068:
			var dir := to_p.normalized()
			node.global_position += dir * float(u["speed"]) * delta
			node.global_position.y = 0.0
			node.rotation.y = lerp_angle(node.rotation.y, atan2(dir.x, dir.z), clampf(delta * 5.0, 0.0, 1.0))

		(u["red_mat"] as StandardMaterial3D).emission_energy_multiplier = 4.6 if flip else 0.4
		(u["blue_mat"] as StandardMaterial3D).emission_energy_multiplier = 0.4 if flip else 4.6

	if not _heli.is_empty():
		_heli_angle += delta * 0.95
		var heli_root: Node3D = _heli["root"]
		var target_h := player_pos + Vector3(cos(_heli_angle) * 0.16, 0.23, sin(_heli_angle) * 0.16)
		heli_root.global_position = heli_root.global_position.lerp(target_h, clampf(delta * 2.5, 0.0, 1.0))
		heli_root.look_at(player_pos, Vector3.UP)
		(_heli["main_rotor"] as Node3D).rotate_y(delta * 24.0)
		(_heli["tail_rotor"] as Node3D).rotate_x(delta * 30.0)
		nearest_d = minf(nearest_d, 0.26)

	# Detection & hide timer.
	in_sight = nearest_d < 0.36
	if in_sight:
		hide_timer = HIDE_TIMES[wanted_stars - 1]
	else:
		hide_timer -= delta
		if hide_timer <= 0.0:
			var esc_stars := wanted_stars
			var bonus := esc_stars * 100
			SaveIsolation.add_stat_total("total_stunt_points", float(bonus))
			SaveIsolation.add_stat_total("police_escapes", 1.0)
			banner_text = "ENTKOMMEN! +%d" % bonus
			banner_timer = 3.2
			reset_pursuit()
			emit_signal("player_escaped", esc_stars, bonus)
			return get_hud_state()

	# Busted check: close officer + player stopped for 3 seconds.
	if nearest_d < 0.095 and player_speed < 0.032:
		bust_timer += delta
		if bust_timer >= 3.0:
			banner_text = "GESTELLT!"
			banner_timer = 3.2
			reset_pursuit()
			emit_signal("player_busted")
			return get_hud_state()
	else:
		bust_timer = maxf(0.0, bust_timer - delta * 0.5)

	return get_hud_state()

func get_hud_state() -> Dictionary:
	var max_h: float = HIDE_TIMES[maxi(wanted_stars - 1, 0)]
	return {
		"stars": wanted_stars,
		"in_sight": in_sight,
		"hide_progress": clampf(1.0 - (hide_timer / max_h), 0.0, 1.0) if wanted_stars > 0 else 0.0,
		"bust_progress": clampf(bust_timer / 3.0, 0.0, 1.0),
		"banner": banner_text,
		"unit_count": _units.size(),
	}
