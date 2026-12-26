class_name ARWorldSync
extends Node3D

## Pools bounded ARKit plane colliders (max 48) as StaticBody3D floor/wall slabs.
## Prevents per-frame allocations and unbounded collider growth.

const MAX_PLANES := 48
const MAX_MESHES := 48
const SLAB_THICKNESS := 0.02

var _plane_bodies: Dictionary = {} # String identifier -> StaticBody3D
var _mesh_entries: Dictionary = {} # String identifier -> { body, mesh_instance, version }
var _active_count: int = 0

func get_active_plane_count() -> int:
	return _active_count

func get_active_mesh_count() -> int:
	return _mesh_entries.size()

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

func sync_lidar_meshes(meshes: Array) -> void:
	var seen := {}
	var count := 0
	var occ_mat := PBRMaterialLibrary.make_ar_depth_occlusion()
	for entry in meshes:
		if count >= MAX_MESHES:
			break
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var id := String(entry.get("identifier", ""))
		if id.is_empty():
			continue
		var version := int(entry.get("version", 0))
		seen[id] = true
		count += 1
		var existing: Dictionary = _mesh_entries.get(id, {})
		if not existing.is_empty() and int(existing.get("version", -1)) == version:
			continue
		var verts: PackedVector3Array = entry.get("vertices", PackedVector3Array())
		var indices: PackedInt32Array = entry.get("indices", PackedInt32Array())
		if verts.is_empty() or indices.size() < 3 or (indices.size() % 3) != 0:
			continue

		var body: StaticBody3D
		var mi: MeshInstance3D
		var col: CollisionShape3D
		if existing.is_empty():
			body = StaticBody3D.new()
			body.name = "ARMesh_" + id.left(8)
			mi = MeshInstance3D.new()
			mi.name = "OcclusionMesh"
			mi.material_override = occ_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			body.add_child(mi)
			col = CollisionShape3D.new()
			col.name = "ConcaveCol"
			col.shape = ConcavePolygonShape3D.new()
			body.add_child(col)
			add_child(body)
		else:
			body = existing["body"]
			mi = existing["mesh_instance"]
			col = body.get_node("ConcaveCol")

		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_INDEX] = indices
		var arr_mesh := ArrayMesh.new()
		arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mi.mesh = arr_mesh

		var faces := PackedVector3Array()
		faces.resize(indices.size())
		var v_len := verts.size()
		for i in range(indices.size()):
			var idx := indices[i]
			if idx >= 0 and idx < v_len:
				faces[i] = verts[idx]
		var concave := col.shape as ConcavePolygonShape3D
		concave.set_faces(faces)

		_mesh_entries[id] = {
			"body": body,
			"mesh_instance": mi,
			"version": version,
		}

	var stale_meshes := []
	for id in _mesh_entries.keys():
		if not seen.has(id):
			stale_meshes.append(id)
	for id in stale_meshes:
		var node: StaticBody3D = _mesh_entries[id]["body"]
		node.queue_free()
		_mesh_entries.erase(id)

func clear_all() -> void:
	for node in _plane_bodies.values():
		node.queue_free()
	_plane_bodies.clear()
	for entry in _mesh_entries.values():
		(entry["body"] as StaticBody3D).queue_free()
	_mesh_entries.clear()
	_active_count = 0
