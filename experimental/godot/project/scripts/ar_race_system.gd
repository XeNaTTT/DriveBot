class_name ARRaceSystem
extends Node3D

## Full Room Rallye Checkpoint Race:
## - 3-2-1-GO! countdown
## - 4 AI rivals with distinct liveries & pacing
## - 6-gate circuit (only next active gate glows) + Turquoise Checkerboard FINISH arch
## - Tracks live rank (1./5), elapsed time, and $250 one-time victory prize.

signal race_finished(rank: int, time_sec: float, reward: int)

const STATE_IDLE := 0
const STATE_COUNTDOWN := 1
const STATE_RACING := 2
const STATE_FINISHED := 3

const GATE_RADIUS := 0.062

var state: int = STATE_IDLE
var countdown_sec: float = 0.0
var race_time_sec: float = 0.0
var active_gate_idx: int = 0
var player_rank: int = 1
var last_finish_rank: int = 1
var last_finish_time: float = 0.0

var _root: Node3D = null
var _gates: Array[Dictionary] = []
var _rivals: Array[Dictionary] = []
var _race_id: String = ""
var _pulse: float = 0.0

func is_active() -> bool:
	return state == STATE_COUNTDOWN or state == STATE_RACING

func cancel_race() -> void:
	state = STATE_IDLE
	countdown_sec = 0.0
	race_time_sec = 0.0
	active_gate_idx = 0
	if _root != null:
		_root.queue_free()
		_root = null
	_gates.clear()
	_rivals.clear()

func get_active_target() -> Dictionary:
	if state != STATE_RACING or active_gate_idx >= _gates.size():
		return { "found": false }
	return {
		"found": true,
		"pos": (_gates[active_gate_idx]["node"] as Node3D).global_position,
		"label": "ZIEL" if active_gate_idx == _gates.size() - 1 else "TOR %d" % (active_gate_idx + 1),
	}

func start_race(origin: Vector3, player_car: CaravanController) -> void:
	cancel_race()
	_race_id = "race_%d" % Time.get_ticks_msec()
	_root = Node3D.new()
	_root.name = "RaceRoot"
	_root.global_position = origin
	add_child(_root)

	# 6-gate circuit ending at the turquoise checkerboard FINISH arch.
	var gate_defs := [
		{ "pos": Vector3(0.0, 0.0, -0.14), "yaw": 0.0 },
		{ "pos": Vector3(0.18, 0.0, -0.12), "yaw": -1.1 },
		{ "pos": Vector3(0.22, 0.0, 0.10), "yaw": -2.4 },
		{ "pos": Vector3(0.06, 0.0, 0.18), "yaw": 1.6 },
		{ "pos": Vector3(-0.18, 0.0, 0.12), "yaw": 0.6 },
		{ "pos": Vector3(-0.08, 0.0, -0.06), "yaw": 0.0, "finish": true },
	]
	for i in range(gate_defs.size()):
		_build_gate(i, gate_defs[i])

	# Spawn 4 AI rivals beside the start grid.
	var rival_defs := [
		{ "color": Color(1.0, 0.25, 0.58), "speed": 0.122, "offset": Vector3(-0.04, 0.0, 0.02) },
		{ "color": Color(1.0, 0.68, 0.16), "speed": 0.112, "offset": Vector3(0.04, 0.0, 0.02) },
		{ "color": Color(0.22, 0.72, 1.0), "speed": 0.106, "offset": Vector3(-0.04, 0.0, 0.07) },
		{ "color": Color(0.62, 0.34, 1.0), "speed": 0.098, "offset": Vector3(0.04, 0.0, 0.07) },
	]
	for i in range(rival_defs.size()):
		var rd: Dictionary = rival_defs[i]
		var built := VehicleVisualBuilder.build_player_vehicle_visual("sport", rd["color"], {})
		var node: Node3D = built["root"]
		node.name = "RaceRival_%d" % i
		_root.add_child(node)
		node.position = rd["offset"] + Vector3(0.0, 0.012, 0.0)
		_rivals.append({
			"node": node,
			"gate_idx": 0,
			"speed": float(rd["speed"]),
			"finished": false,
			"finish_time": 9999.0,
		})

	if player_car != null:
		player_car.place_at(Transform3D(Basis.IDENTITY, origin + Vector3(0.0, 0.016, 0.03)))
		player_car.controls_enabled = false

	state = STATE_COUNTDOWN
	countdown_sec = 3.0
	race_time_sec = 0.0
	active_gate_idx = 0
	player_rank = 1
	_refresh_visibility()

func _build_gate(idx: int, gd: Dictionary) -> void:
	var is_finish := bool(gd.get("finish", false))
	var gate := Node3D.new()
	gate.position = gd["pos"]
	gate.rotation = Vector3(0.0, float(gd["yaw"]), 0.0)
	_root.add_child(gate)

	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.32, 0.36, 0.40), 0.40)
	var accent := Color(0.14, 0.96, 0.84) if is_finish else Color(1.0, 0.22, 0.64)
	var glow := PBRMaterialLibrary.make_emissive(accent, 3.8, false)

	var half_span := 0.062
	var gate_h := 0.078
	for sx in [-1.0, 1.0]:
		var p := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.009, gate_h, 0.009)
		p.mesh = pm
		p.material_override = steel
		p.position = Vector3(sx * half_span, gate_h * 0.5, 0.0)
		gate.add_child(p)

		var strip := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.004, gate_h * 0.92, 0.004)
		strip.mesh = sm
		strip.material_override = glow
		strip.position = Vector3(sx * (half_span - 0.006), gate_h * 0.46, 0.004)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gate.add_child(strip)

	var top := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(half_span * 2.12, 0.008, 0.010)
	top.mesh = tm
	top.material_override = glow if is_finish else steel
	top.position = Vector3(0.0, gate_h, 0.0)
	gate.add_child(top)

	if is_finish:
		# Turquoise checkerboard FINISH banner blocks.
		var dark_mat := PBRMaterialLibrary.make_car_paint(Color(0.05, 0.06, 0.08), 0.1, 0.1, 0.1)
		var white_mat := PBRMaterialLibrary.make_emissive(Color(0.95, 1.0, 1.0), 1.6)
		for bx in range(8):
			var sq := MeshInstance3D.new()
			var sqm := BoxMesh.new()
			sqm.size = Vector3(0.014, 0.010, 0.004)
			sq.mesh = sqm
			sq.material_override = white_mat if bx % 2 == 0 else dark_mat
			sq.position = Vector3(-0.049 + float(bx) * 0.014, gate_h - 0.008, 0.006)
			sq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			gate.add_child(sq)

	_gates.append({ "node": gate, "glow": glow, "is_finish": is_finish })

func _refresh_visibility() -> void:
	for i in range(_gates.size()):
		var g: Dictionary = _gates[i]
		(g["node"] as Node3D).visible = (i == active_gate_idx)

func update_race(delta: float, player_car: CaravanController) -> Dictionary:
	_pulse += delta
	if state == STATE_COUNTDOWN:
		countdown_sec -= delta
		if countdown_sec <= 0.0:
			state = STATE_RACING
			countdown_sec = 0.0
			if player_car != null:
				player_car.controls_enabled = true
		return get_hud_state()

	if state != STATE_RACING or player_car == null:
		return get_hud_state()

	race_time_sec += delta

	# Move 4 AI rivals smoothly through all 6 gates.
	for r in _rivals:
		if bool(r["finished"]):
			continue
		var node: Node3D = r["node"]
		var gi: int = int(r["gate_idx"])
		var target_pos: Vector3 = (_gates[gi]["node"] as Node3D).global_position
		var to_t := target_pos - node.global_position
		to_t.y = 0.0
		if to_t.length() < 0.032:
			gi += 1
			if gi >= _gates.size():
				r["finished"] = true
				r["finish_time"] = race_time_sec
				continue
			r["gate_idx"] = gi
			continue
		var dir := to_t.normalized()
		node.global_position += dir * float(r["speed"]) * delta
		node.global_position.y = 0.012
		node.rotation.y = lerp_angle(node.rotation.y, atan2(dir.x, dir.z), clampf(delta * 6.0, 0.0, 1.0))

	# Check player gate pass-through.
	var active_node: Node3D = _gates[active_gate_idx]["node"]
	var glow_mat: StandardMaterial3D = _gates[active_gate_idx]["glow"]
	glow_mat.emission_energy_multiplier = 3.2 + sin(_pulse * 6.5) * 1.1

	var dist := Vector2(player_car.global_position.x - active_node.global_position.x, player_car.global_position.z - active_node.global_position.z).length()
	if dist <= GATE_RADIUS:
		active_gate_idx += 1
		if active_gate_idx >= _gates.size():
			state = STATE_FINISHED
			last_finish_rank = _compute_rank(player_car.global_position)
			last_finish_time = race_time_sec
			var reward := 250 if last_finish_rank == 1 else (120 if last_finish_rank <= 3 else 50)
			if SaveIsolation.award_once(_race_id, reward) and last_finish_rank == 1:
				SaveIsolation.add_stat_total("races_won", 1.0)
			emit_signal("race_finished", last_finish_rank, last_finish_time, reward)
			return get_hud_state()
		_refresh_visibility()

	player_rank = _compute_rank(player_car.global_position)
	return get_hud_state()

func _compute_rank(player_pos: Vector3) -> int:
	var rank := 1
	var p_score := float(active_gate_idx) * 10.0
	if active_gate_idx < _gates.size():
		var gn: Node3D = _gates[active_gate_idx]["node"]
		p_score -= Vector2(player_pos.x - gn.global_position.x, player_pos.z - gn.global_position.z).length()
	for r in _rivals:
		var rs := float(_gates.size()) * 10.0 if bool(r["finished"]) else float(int(r["gate_idx"])) * 10.0
		if not bool(r["finished"]) and int(r["gate_idx"]) < _gates.size():
			var rgn: Node3D = _gates[int(r["gate_idx"])]["node"]
			var rn: Node3D = r["node"]
			rs -= Vector2(rn.global_position.x - rgn.global_position.x, rn.global_position.z - rgn.global_position.z).length()
		if rs > p_score:
			rank += 1
	return rank

func get_hud_state() -> Dictionary:
	return {
		"state": state,
		"countdown": ceili(countdown_sec),
		"time_sec": race_time_sec,
		"gate": mini(active_gate_idx + 1, maxi(_gates.size(), 1)),
		"total_gates": _gates.size(),
		"rank": player_rank,
	}
