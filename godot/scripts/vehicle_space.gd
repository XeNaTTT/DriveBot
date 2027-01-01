extends RefCounted

# A 3 x 6 car fits inside a radius of 3.36, even when turning.
const GAP := 7.2
const GROUP := &"room_vehicles"

static func clear(p: Vector3, others: Array, gap := GAP) -> bool:
	if not p.is_finite(): return false
	for q: Vector3 in others:
		if Vector2(p.x-q.x,p.z-q.z).length_squared()<gap*gap: return false
	return true

static func occupied(scene: Node, skip: Node = null) -> Array:
	var result := []
	for obj in scene.get_tree().get_nodes_in_group(GROUP):
		if obj!=skip and not obj.is_queued_for_deletion() and obj.is_visible_in_tree():
			result.append(obj.global_position)
	return result

static func register(vehicle: Node3D, p: Vector3) -> void:
	vehicle.global_position = p
	vehicle.add_to_group(GROUP)

static func choose(candidates: Array, taken: Array, scan = null) -> Vector3:
	for p: Vector3 in candidates:
		if not clear(p,taken): continue
		if scan and scan.active():
			if not scan.supported(p): continue
			if not scan.living_room and not scan.routable(Vector2i(roundi(p.x/12),roundi(p.z/12))): continue
		return p
	return Vector3.INF

static func advance(vehicle: Node3D, goal: Vector3, step: float, scan, gap := GAP) -> void:
	var start := vehicle.global_position
	var taken := occupied(vehicle,vehicle)
	var delta := (goal-start).limit_length(step)
	for angle in [0.0,0.82,-0.82,1.48,-1.48]:
		var p := start+delta.rotated(Vector3.UP,angle)
		if scan and scan.active() and not scan.supported(p): continue
		if scan and scan.apartment and not scan.routable(Vector2i(roundi(p.x/12),roundi(p.z/12))): continue
		var ok := true
		for q: Vector3 in taken:
			var a := Vector2(p.x-q.x,p.z-q.z).length_squared()
			var b := Vector2(start.x-q.x,start.z-q.z).length_squared()
			if a<gap*gap and a<=b:
				ok = false
				break
		if ok:
			vehicle.global_position = p
			return

# Taking over an NPC leaves the old vehicle at the player's previous position.
# Clear that slot before a reset, including resets initiated by vehicle physics.
static func release_start(car: Node3D, spawn: Vector3, scan) -> void:
	var taken := occupied(car,car)
	for other in car.get_tree().get_nodes_in_group(GROUP):
		if other==car or other.is_queued_for_deletion(): continue
		if clear(spawn,[other.global_position]): continue
		var slots := []
		for radius in [9,18,27,36]:
			for i in 12:
				var pos: Vector3 = spawn+Vector3(sin(i*PI/6),0,cos(i*PI/6))*radius
				pos.y = 1.32
				slots.append(pos)
		var vacant := choose(slots,taken+[spawn],scan)
		if vacant.is_finite():
			other.global_position = vacant
			taken.append(vacant)
		elif other is StaticBody3D:
			other.hide()
			other.collision_layer = 0
			other.collision_mask = 0
