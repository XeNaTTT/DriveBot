class_name ARWorldSync
extends Node3D

## Pools bounded ARKit plane colliders (max 48) as StaticBody3D floor/wall slabs.
## Prevents per-frame allocations and unbounded collider growth.

const MAX_PLANES := 48
const SLAB_THICKNESS := 0.02

var _plane_bodies: Dictionary = {} # String identifier -> StaticBody3D
var _active_count: int = 0

func get_active_plane_count() -> int:
	return _active_count

func sync_planes(planes: Array) -> void:
	var seen := {}
	var count := 0
	for plane in planes:
		if count >= MAX_PLANES:
			break
		if typeof(plane) != TYPE_DICTIONARY:
			continue
		var id := String(plane.get("identifier", ""))
		if id.is_empty():
			continue
		var center: Vector3 = plane.get("center", Vector3.ZERO)
		var extent: Vector2 = plane.get("extent", Vector2.ZERO)
		var xform: Transform3D = plane.get("transform", Transform3D.IDENTITY)
		if not (center.is_finite() and extent.is_finite() and xform.is_finite()):
			continue
		if extent.x < 0.04 or extent.y < 0.04:
			continue
		seen[id] = true
		count += 1
		var body: StaticBody3D = _plane_bodies.get(id)
		if body == null:
			body = StaticBody3D.new()
			body.name = "ARPlane_" + id.left(8)
			var col := CollisionShape3D.new()
			col.name = "Box"
			col.shape = BoxShape3D.new()
			body.add_child(col)
			# Layer 2 AR shadow catcher: catches long soft golden-hour shadows onto real surfaces.
			var catcher := MeshInstance3D.new()
			catcher.name = "ShadowCatcher"
			catcher.mesh = PlaneMesh.new()
			catcher.material_override = PBRMaterialLibrary.make_ar_shadow_catcher()
			catcher.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			catcher.layers = 2
			body.add_child(catcher)
			add_child(body)
			_plane_bodies[id] = body
		body.global_transform = xform
		var box_node: CollisionShape3D = body.get_node("Box")
		var shape: BoxShape3D = box_node.shape as BoxShape3D
		shape.size = Vector3(extent.x, SLAB_THICKNESS, extent.y)
		box_node.position = Vector3(center.x, center.y - SLAB_THICKNESS * 0.5, center.z)
		var catcher_node: MeshInstance3D = body.get_node("ShadowCatcher")
		var plane_mesh: PlaneMesh = catcher_node.mesh as PlaneMesh
		plane_mesh.size = extent
		catcher_node.position = Vector3(center.x, center.y + 0.0002, center.z)

	var stale := []
	for id in _plane_bodies.keys():
		if not seen.has(id):
			stale.append(id)
	for id in stale:
		var node: StaticBody3D = _plane_bodies[id]
		node.queue_free()
		_plane_bodies.erase(id)
	_active_count = _plane_bodies.size()

func clear_all() -> void:
	for node in _plane_bodies.values():
		node.queue_free()
	_plane_bodies.clear()
	_active_count = 0
