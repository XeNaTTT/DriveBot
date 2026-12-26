class_name ARTrafficSystem
extends Node3D

## Living District street traffic loop with 4 next-gen street cars, pedestrian yielding,
## police-siren shoulder pull-over, and vehicle takeover support.

var _root: Node3D = null
var _cars: Array[Dictionary] = []
var _waypoints: Array[Vector3] = []

func clear_traffic() -> void:
	if _root != null:
		_root.queue_free()
		_root = null
	_cars.clear()

func spawn_traffic(waypoints: Array[Vector3]) -> void:
	clear_traffic()
	if waypoints.size() < 3:
		return
	_waypoints = waypoints.duplicate()
	_root = Node3D.new()
	_root.name = "TrafficRoot"
	add_child(_root)

	var defs := [
		{ "id": 0, "variant": "convertible", "color": Color(0.96, 0.34, 0.42), "speed": 0.085, "wp": 0, "t": 0.15 },
		{ "id": 1, "variant": "pickup", "color": Color(0.14, 0.66, 0.72), "speed": 0.072, "wp": 1, "t": 0.35 },
		{ "id": 2, "variant": "sedan", "color": Color(0.56, 0.60, 0.66), "speed": 0.078, "wp": 2, "t": 0.25 },
		{ "id": 3, "variant": "convertible", "color": Color(0.98, 0.74, 0.20), "speed": 0.090, "wp": 3, "t": 0.40 },
	]
	for d in defs:
		var node := VehicleVisualBuilder.build_street_car(d["variant"], d["color"])
		node.name = "TrafficCar_%d" % int(d["id"])
		_root.add_child(node)
		var wp_idx: int = int(d["wp"]) % _waypoints.size()
		var next_idx: int = (wp_idx + 1) % _waypoints.size()
		var pos := _waypoints[wp_idx].lerp(_waypoints[next_idx], float(d["t"]))
		node.global_position = pos
		_cars.append({
			"id": int(d["id"]),
			"variant": String(d["variant"]),
			"color": d["color"],
			"node": node,
			"wp_idx": next_idx,
			"speed": float(d["speed"]),
			"active": true,
			"pause_timer": 0.0,
		})

func update_traffic(delta: float, player_pos: Vector3, walker_pos: Vector3, walker_active: bool, siren_on: bool) -> void:
	if _waypoints.size() < 3:
		return
	for c in _cars:
		if not bool(c["active"]):
			continue
		var node: Node3D = c["node"]
		if node == null:
			continue
		if float(c["pause_timer"]) > 0.0:
			c["pause_timer"] = maxf(0.0, float(c["pause_timer"]) - delta)
			continue

		var pos := node.global_position
		# Yield for nearby pedestrian.
		if walker_active and Vector2(pos.x - walker_pos.x, pos.z - walker_pos.z).length() < 0.085:
			continue
		# Yield politely for player car directly close ahead.
		var to_player := player_pos - pos
		var player_dist := Vector2(to_player.x, to_player.z).length()
		var fwd := node.global_transform.basis.z
		if player_dist < 0.072 and Vector2(fwd.x, fwd.z).normalized().dot(Vector2(to_player.x, to_player.z).normalized()) > 0.55:
			continue

		var target := _waypoints[int(c["wp_idx"])]
		var to_target := target - pos
		to_target.y = 0.0
		if to_target.length() < 0.025:
			c["wp_idx"] = (int(c["wp_idx"]) + 1) % _waypoints.size()
			continue

		var dir := to_target.normalized()
		# Pull toward the outer shoulder when player's police siren is active nearby.
		var spd := float(c["speed"])
		if siren_on and player_dist < 0.28:
			var side := Vector3(-dir.z, 0.0, dir.x)
			pos += side * delta * 0.025
			spd *= 0.35

		pos += dir * spd * delta
		node.global_position = Vector3(pos.x, 0.0, pos.z)
		var target_yaw := atan2(dir.x, dir.z)
		node.rotation.y = lerp_angle(node.rotation.y, target_yaw, clampf(delta * 5.0, 0.0, 1.0))

func find_takeover_candidate(walker_pos: Vector3, radius: float = 0.085) -> Dictionary:
	var best: Dictionary = {}
	var best_d := radius
	for c in _cars:
		if not bool(c["active"]):
			continue
		var node: Node3D = c["node"]
		var d := Vector2(node.global_position.x - walker_pos.x, node.global_position.z - walker_pos.z).length()
		if d < best_d:
			best_d = d
			best = {
				"id": int(c["id"]),
				"variant": String(c["variant"]),
				"color": c["color"],
				"world_pos": node.global_position,
				"title": String(VehicleProfiles.get_profile(String(c["variant"])).get("title", "Street Car")),
			}
	return best

func takeover_car(car_id: int) -> Dictionary:
	for c in _cars:
		if int(c["id"]) == car_id and bool(c["active"]):
			c["active"] = false
			var node: Node3D = c["node"]
			var xform := node.global_transform
			node.queue_free()
			c["node"] = null
			return {
				"ok": true,
				"variant": String(c["variant"]),
				"color": c["color"],
				"transform": Transform3D(xform.basis, xform.origin + Vector3(0.0, 0.016, 0.0)),
			}
	return { "ok": false }

func get_moving_car_positions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in _cars:
		if not bool(c["active"]) or c["node"] == null:
			continue
		out.append({
			"id": int(c["id"]),
			"pos": (c["node"] as Node3D).global_position,
			"speed": float(c["speed"]),
		})
	return out

func get_active_count() -> int:
	var n := 0
	for c in _cars:
		if bool(c["active"]):
			n += 1
	return n
