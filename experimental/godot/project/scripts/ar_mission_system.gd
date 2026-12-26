class_name ARMissionSystem
extends Node3D

## Dynamic Room Rallye Missions & Spontaneous Open-World Events.
## 4 iconic mission givers (Rico, Valentina, Frankie, Maya) with glowing beacon markers.
## Never auto-starts on drive-by — requires explicit accept from HUD offer card.

signal mission_completed(title: String, payout: int)
signal mission_failed(title: String)
signal police_trigger_requested(stars: int)
signal world_event_triggered(message: String)

const GIVERS := [
	{ "id": "rico", "initial": "R", "name": "Rico", "color": Color(1.0, 0.56, 0.14), "pos": Vector3(-0.20, 0.0, -0.02), "mission_title": "Pannenhilfe", "desc": "Fahre schnell zur liegengebliebenen Zielzone und sichere die Reparatur.", "payout": 600, "time_limit": 35.0, "type": "reach", "target": Vector3(0.24, 0.0, 0.02) },
	{ "id": "valentina", "initial": "V", "name": "Valentina", "color": Color(1.0, 0.24, 0.64), "pos": Vector3(0.16, 0.0, -0.18), "mission_title": "Sprint-Checkpoint", "desc": "Erreiche den Zielpunkt im Bezirk innerhalb des Zeitlimits.", "payout": 900, "time_limit": 24.0, "type": "reach", "target": Vector3(-0.18, 0.0, 0.16) },
	{ "id": "frankie", "initial": "F", "name": "Frankie", "color": Color(1.0, 0.80, 0.20), "pos": Vector3(-0.14, 0.0, 0.22), "mission_title": "Geldtransport", "desc": "Schnappe den Goldkoffer und liefere ihn trotz 2★ Fahndung ab!", "payout": 2500, "time_limit": 45.0, "type": "heist", "target": Vector3(0.14, 0.0, -0.18) },
	{ "id": "maya", "initial": "M", "name": "Maya", "color": Color(0.16, 0.92, 0.88), "pos": Vector3(0.22, 0.0, 0.16), "mission_title": "Expresslieferung", "desc": "Bringe das Paket in unter 30 Sekunden sicher zum Empfänger.", "payout": 1000, "time_limit": 30.0, "type": "reach", "target": Vector3(-0.22, 0.0, -0.14) },
]

var _root: Node3D = null
var _origin: Vector3 = Vector3.ZERO
var _giver_nodes: Array[Dictionary] = []
var _objective_node: Node3D = null
var _active_mission: Dictionary = {}
var _offered_mission: Dictionary = {}
var _time_remaining: float = 0.0
var _event_timer: float = 90.0
var _pulse: float = 0.0

func clear_missions() -> void:
	if _root != null:
		_root.queue_free()
		_root = null
	_giver_nodes.clear()
	_objective_node = null
	_active_mission.clear()
	_offered_mission.clear()
	_time_remaining = 0.0

func spawn_givers(origin: Vector3) -> void:
	clear_missions()
	_origin = origin
	_root = Node3D.new()
	_root.name = "MissionsRoot"
	_root.global_position = origin
	add_child(_root)

	for g in GIVERS:
		var marker := _create_beacon(g["color"], g["pos"], 0.022)
		marker.name = "Giver_" + String(g["id"])
		_root.add_child(marker)
		_giver_nodes.append({ "data": g, "node": marker })

func _create_beacon(color: Color, local_pos: Vector3, radius: float) -> Node3D:
	var n := Node3D.new()
	n.position = local_pos

	var mat := PBRMaterialLibrary.make_emissive(color, 3.6)
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.82
	torus.outer_radius = radius
	torus.rings = 24
	torus.ring_segments = 8
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	ring.material_override = mat
	ring.position = Vector3(0.0, 0.004, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(ring)

	var orb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.008
	sm.height = 0.016
	orb.mesh = sm
	orb.material_override = mat
	orb.position = Vector3(0.0, 0.036, 0.0)
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(orb)
	return n

func get_nearby_offer(world_pos: Vector3, radius: float = 0.085) -> Dictionary:
	if not _active_mission.is_empty():
		return {}
	for gn in _giver_nodes:
		var node: Node3D = gn["node"]
		if Vector2(world_pos.x - node.global_position.x, world_pos.z - node.global_position.z).length() <= radius:
			return gn["data"]
	return {}

func open_offer(mission_data: Dictionary) -> void:
	_offered_mission = mission_data.duplicate()

func accept_offered_mission() -> bool:
	if _offered_mission.is_empty():
		return false
	_active_mission = _offered_mission.duplicate()
	_offered_mission.clear()
	_time_remaining = float(_active_mission["time_limit"])
	if _objective_node != null:
		_objective_node.queue_free()
	_objective_node = _create_beacon(_active_mission["color"], _active_mission["target"], 0.034)
	_root.add_child(_objective_node)
	if String(_active_mission["type"]) == "heist":
		emit_signal("police_trigger_requested", 2)
	return true

func decline_offered_mission() -> void:
	_offered_mission.clear()

func get_active_target() -> Dictionary:
	if _active_mission.is_empty() or _objective_node == null:
		return { "found": false }
	return {
		"found": true,
		"pos": _objective_node.global_position,
		"label": String(_active_mission["mission_title"]),
	}

func update_missions(delta: float, player_pos: Vector3, paused: bool) -> Dictionary:
	_pulse += delta
	for gn in _giver_nodes:
		var node: Node3D = gn["node"]
		node.visible = _active_mission.is_empty()
		node.rotate_y(delta * 1.4)

	if not paused:
		_event_timer -= delta
		if _event_timer <= 0.0:
			_event_timer = 110.0
			SaveIsolation.add_cash(100)
			emit_signal("world_event_triggered", "SPONTAN-EVENT: Bonus-Drop +$100!")

	if not _active_mission.is_empty() and not paused:
		_time_remaining -= delta
		if _objective_node != null:
			_objective_node.rotate_y(delta * 2.2)
			var d := Vector2(player_pos.x - _objective_node.global_position.x, player_pos.z - _objective_node.global_position.z).length()
			if d <= 0.068:
				var title := String(_active_mission["mission_title"])
				var payout := int(_active_mission["payout"])
				var reward_id := "mission_%s_%d" % [String(_active_mission["id"]), Time.get_ticks_msec()]
				SaveIsolation.award_once(reward_id, payout)
				SaveIsolation.add_stat_total("missions_completed", 1.0)
				_objective_node.queue_free()
				_objective_node = null
				_active_mission.clear()
				emit_signal("mission_completed", title, payout)
				return get_hud_state()

		if _time_remaining <= 0.0:
			var f_title := String(_active_mission["mission_title"])
			if _objective_node != null:
				_objective_node.queue_free()
				_objective_node = null
			_active_mission.clear()
			emit_signal("mission_failed", f_title)

	return get_hud_state()

func get_hud_state() -> Dictionary:
	return {
		"active": not _active_mission.is_empty(),
		"title": String(_active_mission.get("mission_title", "")),
		"time_remaining": maxf(0.0, _time_remaining),
		"payout": int(_active_mission.get("payout", 0)),
		"offer": _offered_mission,
	}
