class_name ARDistrictBuilder
extends Node3D

## Builds the complete miniature next-gen AR Room Rallye district:
## - Hero Panoramic Space-Window Garage & Command Bay (grated deck, bolted steel, quilted padding,
##   glowing cyan neon ceiling ring, dual monitors, 2 stitched leather office chairs, braided cables)
## - All 5 interactive Room Rallye shops (NOS, Sunset Moto, Blue Patrol Siren, Aero Hangar Wings, Rocket Works)
## - 3 fracturable residential houses (Ocean, Palm Heights, Downtown) that shatter into debris + cash bills
## - Coastal Concrete Tower, Bolted Steel Motor Depot, and 3 parked next-gen street cars

var _district_root: Node3D = null
var _origin: Vector3 = Vector3.ZERO
var _body_count: int = 0
var _visual_count: int = 0
var _shops: Array[Dictionary] = []
var _houses: Array[Dictionary] = []
var _debris_chunks: Array[Dictionary] = []
var _spin_time: float = 0.0

func get_body_count() -> int:
	return _body_count

func get_visual_count() -> int:
	return _visual_count

func get_district_bounds_origin() -> Vector3:
	return _origin

func get_street_waypoints() -> Array[Vector3]:
	return [
		_origin + Vector3(-0.20, 0.0, -0.10),
		_origin + Vector3(0.20, 0.0, -0.10),
		_origin + Vector3(0.22, 0.0, 0.14),
		_origin + Vector3(-0.20, 0.0, 0.14),
	]

func get_shops() -> Array[Dictionary]:
	return _shops

func get_nearby_shop(world_pos: Vector3, radius: float = 0.090) -> Dictionary:
	var best: Dictionary = {}
	var best_d := radius
	for s in _shops:
		var door: Vector3 = s["door_world"]
		var d := Vector2(world_pos.x - door.x, world_pos.z - door.z).length()
		if d < best_d:
			best_d = d
			best = s
	return best

func mark_shop_visited(shop_id: int) -> void:
	for s in _shops:
		if int(s["id"]) == shop_id:
			s["visited"] = true
			var item_node: Node3D = s["item_node"]
			if item_node != null:
				item_node.visible = false
			var door_mat: StandardMaterial3D = s["door_mat"]
			if door_mat != null:
				door_mat.albedo_color = Color(0.18, 0.96, 0.46)
				door_mat.emission = Color(0.18, 0.96, 0.46)
				door_mat.emission_energy_multiplier = 2.4

func get_unvisited_shop_position() -> Dictionary:
	for s in _shops:
		if not bool(s["visited"]):
			return { "found": true, "pos": s["door_world"], "title": s["title"] }
	return { "found": false }

func fracture_house_near(world_pos: Vector3, radius: float = 0.12) -> Dictionary:
	var fractured_any := false
	var bill_positions: Array[Vector3] = []
	for h in _houses:
		if bool(h["fractured"]):
			continue
		var hpos: Vector3 = h["node"].global_position
		var d := Vector2(world_pos.x - hpos.x, world_pos.z - hpos.z).length()
		if d <= radius:
			h["fractured"] = true
			fractured_any = true
			var intact: Node3D = h["intact"]
			if intact != null:
				intact.visible = false
			var col: StaticBody3D = h["collider"]
			if col != null:
				col.queue_free()
				h["collider"] = null
				_body_count = maxi(0, _body_count - 1)
			_spawn_debris(hpos, h["tint"])
			for i in range(3):
				var ang := float(i) * (TAU / 3.0) + 0.4
				bill_positions.append(hpos + Vector3(cos(ang) * 0.038, 0.012, sin(ang) * 0.038))
	return { "fractured": fractured_any, "bill_positions": bill_positions }

func clear_district() -> void:
	if _district_root != null:
		_district_root.queue_free()
		_district_root = null
	_shops.clear()
	_houses.clear()
	_debris_chunks.clear()
	_body_count = 0
	_visual_count = 0

func build_at(origin: Vector3) -> void:
	clear_district()
	_origin = origin
	_district_root = Node3D.new()
	_district_root.name = "DistrictRoot"
	_district_root.global_position = origin
	add_child(_district_root)

	_build_hero_garage(Vector3(-0.24, 0.0, -0.26))
	_build_coastal_tower(Vector3(0.36, 0.0, 0.22))
	_build_steel_depot(Vector3(-0.34, 0.0, 0.20))

	# All 5 interactive Room Rallye shops facing the central driving plaza.
	var shop_defs := [
		{ "id": 0, "item": "nos", "title": "NOS Garage", "item_title": "NOS-Booster", "price": 50, "color": Color(0.14, 0.86, 0.96), "pos": Vector3(0.06, 0.0, -0.28), "yaw": 0.0 },
		{ "id": 1, "item": "motorcycle", "title": "Sunset Moto", "item_title": "Motorrad", "price": 250, "color": Color(1.0, 0.46, 0.16), "pos": Vector3(0.28, 0.0, -0.24), "yaw": -0.35 },
		{ "id": 2, "item": "siren", "title": "Blue Patrol", "item_title": "Polizeisirene", "price": 150, "color": Color(0.22, 0.56, 1.0), "pos": Vector3(0.34, 0.0, -0.02), "yaw": -1.52 },
		{ "id": 3, "item": "wings", "title": "Aero Hangar", "item_title": "Cessna-Tragflächen", "price": 150, "color": Color(0.92, 0.78, 0.24), "pos": Vector3(-0.36, 0.0, -0.02), "yaw": 1.52 },
		{ "id": 4, "item": "rocket", "title": "Rocket Works", "item_title": "Raketenwerfer", "price": 300, "color": Color(1.0, 0.24, 0.54), "pos": Vector3(-0.04, 0.0, 0.30), "yaw": PI },
	]
	for sd in shop_defs:
		_build_shop(sd)

	# 3 fracturable residential houses (Ocean, Palm Heights, Downtown).
	_build_fracturable_house("OceanHouse", Vector3(0.14, 0.0, 0.30), PI, Color(0.84, 0.72, 0.64), Color(0.14, 0.72, 0.76))
	_build_fracturable_house("PalmHouse", Vector3(-0.22, 0.0, 0.30), PI - 0.15, Color(0.88, 0.78, 0.66), Color(0.96, 0.42, 0.48))
	_build_fracturable_house("DowntownHouse", Vector3(0.34, 0.0, 0.10), -1.45, Color(0.66, 0.64, 0.62), Color(0.98, 0.68, 0.22))

	_build_parked_cars()

func _process(delta: float) -> void:
	_spin_time += delta
	for s in _shops:
		var item_node: Node3D = s["item_node"]
		if item_node != null and item_node.visible:
			item_node.rotate_y(delta * 1.45)
			item_node.position.y = 0.095 + sin(_spin_time * 3.2 + float(s["id"])) * 0.005

	var i := _debris_chunks.size() - 1
	while i >= 0:
		var c: Dictionary = _debris_chunks[i]
		var node: MeshInstance3D = c["node"]
		var vel: Vector3 = c["vel"]
		vel.y -= 9.81 * delta * 0.45
		node.position += vel * delta
		node.rotate_x(delta * 4.2)
		node.rotate_z(delta * 3.1)
		if node.position.y <= 0.006:
			node.position.y = 0.006
			vel = Vector3(vel.x * 0.45, absf(vel.y) * 0.25, vel.z * 0.45)
			if vel.length() < 0.015:
				vel = Vector3.ZERO
		c["vel"] = vel
		c["life"] = float(c["life"]) - delta
		if float(c["life"]) <= 0.0:
			node.queue_free()
			_debris_chunks.remove_at(i)
		i -= 1

func _spawn_debris(origin_world: Vector3, tint: Color) -> void:
	var mat := PBRMaterialLibrary.make_weathered_concrete(tint, 0.68)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for idx in range(10):
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(rng.randf_range(0.010, 0.022), rng.randf_range(0.008, 0.018), rng.randf_range(0.010, 0.020))
		mi.mesh = bm
		mi.material_override = mat
		_district_root.add_child(mi)
		mi.global_position = origin_world + Vector3(rng.randf_range(-0.025, 0.025), rng.randf_range(0.012, 0.048), rng.randf_range(-0.025, 0.025))
		var vel := Vector3(rng.randf_range(-0.18, 0.18), rng.randf_range(0.24, 0.48), rng.randf_range(-0.18, 0.18))
		_debris_chunks.append({ "node": mi, "vel": vel, "life": 6.5 })

func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, cast_shadow: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = cast_shadow
	parent.add_child(mi)
	_visual_count += 1
	return mi

func _add_cyl(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, segs: int = 12, cast_shadow: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segs
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = cast_shadow
	parent.add_child(mi)
	_visual_count += 1
	return mi

func _add_static_box_collider(parent: Node3D, size: Vector3, pos: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = pos
	sb.add_child(col)
	parent.add_child(sb)
	_body_count += 1
	return sb

func _build_shop(sd: Dictionary) -> void:
	var shop := Node3D.new()
	shop.name = "Shop_%d_%s" % [int(sd["id"]), String(sd["item"])]
	shop.position = sd["pos"]
	shop.rotation = Vector3(0.0, float(sd["yaw"]), 0.0)
	_district_root.add_child(shop)

	var accent: Color = sd["color"]
	var stucco := PBRMaterialLibrary.make_weathered_concrete(Color(0.72, 0.68, 0.64), 0.56)
	var trim := PBRMaterialLibrary.make_car_paint(accent, 0.34, 0.42, 0.24)
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.30, 0.34, 0.39), 0.45)
	var neon := PBRMaterialLibrary.make_emissive(accent, 3.2)
	var door_mat := PBRMaterialLibrary.make_emissive(accent, 2.8, false)

	_add_box(shop, Vector3(0.095, 0.068, 0.072), Vector3(0.0, 0.034, 0.0), stucco)
	_add_box(shop, Vector3(0.100, 0.008, 0.078), Vector3(0.0, 0.056, 0.0), trim)
	_add_box(shop, Vector3(0.094, 0.005, 0.026), Vector3(0.0, 0.038, 0.044), steel, Vector3(0.08, 0.0, 0.0))
	_add_box(shop, Vector3(0.082, 0.004, 0.004), Vector3(0.0, 0.072, 0.036), neon, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Glowing doorway marker on floor (+Z entry).
	_add_box(shop, Vector3(0.028, 0.028, 0.003), Vector3(0.0, 0.014, 0.037), door_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var pad := _add_cyl(shop, 0.022, 0.0018, Vector3(0.0, 0.0015, 0.058), door_mat, Vector3.ZERO, 16, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	pad.name = "DoorBeacon"

	# Floating rotating 3D item preview above roof.
	var item_node := Node3D.new()
	item_node.position = Vector3(0.0, 0.095, 0.0)
	_add_box(item_node, Vector3(0.022, 0.014, 0.014), Vector3.ZERO, neon, Vector3(0.25, 0.40, 0.15), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	shop.add_child(item_node)

	shop.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.14, 0.12), 0.78, 0.24, 0.0005))
	_add_static_box_collider(shop, Vector3(0.095, 0.068, 0.072), Vector3(0.0, 0.034, 0.0))

	var door_local := Vector3(0.0, 0.0, 0.060)
	var door_world := shop.global_transform * door_local
	_shops.append({
		"id": int(sd["id"]),
		"item": String(sd["item"]),
		"title": String(sd["title"]),
		"item_title": String(sd["item_title"]),
		"price": int(sd["price"]),
		"door_world": door_world,
		"item_node": item_node,
		"door_mat": door_mat,
		"visited": false,
	})

func _build_fracturable_house(name_str: String, pos: Vector3, yaw: float, wall_tint: Color, roof_tint: Color) -> void:
	var root := Node3D.new()
	root.name = name_str
	root.position = pos
	root.rotation = Vector3(0.0, yaw, 0.0)
	_district_root.add_child(root)

	var intact := Node3D.new()
	root.add_child(intact)

	var wall := PBRMaterialLibrary.make_weathered_concrete(wall_tint, 0.56)
	var roof := PBRMaterialLibrary.make_car_paint(roof_tint, 0.38, 0.45, 0.24)
	var win := PBRMaterialLibrary.make_emissive(Color(1.0, 0.76, 0.42), 1.8)
	_add_box(intact, Vector3(0.088, 0.056, 0.068), Vector3(0.0, 0.028, 0.0), wall)
	_add_box(intact, Vector3(0.098, 0.012, 0.078), Vector3(0.0, 0.060, 0.0), roof)
	for wx in [-0.024, 0.024]:
		_add_box(intact, Vector3(0.018, 0.016, 0.003), Vector3(wx, 0.032, 0.035), win, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	root.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.13, 0.11), 0.76, 0.22, 0.0005))
	var col := _add_static_box_collider(root, Vector3(0.088, 0.058, 0.068), Vector3(0.0, 0.029, 0.0))

	_houses.append({
		"node": root,
		"intact": intact,
		"collider": col,
		"tint": wall_tint,
		"fractured": false,
	})

func _build_hero_garage(offset: Vector3) -> void:
	var bay := Node3D.new()
	bay.name = "HeroSpaceWindowGarage"
	bay.position = offset
	bay.rotation = Vector3(0.0, 0.28, 0.0)
	_district_root.add_child(bay)

	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.28, 0.32, 0.36), 0.48)
	var grated := PBRMaterialLibrary.make_grated_floor(Color(0.20, 0.23, 0.27))
	var concrete := PBRMaterialLibrary.make_weathered_concrete(Color(0.32, 0.31, 0.30), 0.58)
	var quilted := PBRMaterialLibrary.make_quilted_padding(Color(0.72, 0.68, 0.61))
	var leather := PBRMaterialLibrary.make_stitched_leather(Color(0.22, 0.12, 0.08))
	var cable_mat := PBRMaterialLibrary.make_braided_cable(Color(0.11, 0.12, 0.14))
	var glass := PBRMaterialLibrary.make_tinted_glass(Color(0.10, 0.18, 0.24, 0.38))
	var cyan_neon := PBRMaterialLibrary.make_emissive(Color(0.16, 0.90, 1.0), 3.6)
	var golden_window := PBRMaterialLibrary.make_emissive(Color(1.0, 0.72, 0.38), 2.8)
	var monitor_mat := PBRMaterialLibrary.make_emissive(Color(0.20, 0.85, 1.0), 2.4)

	var bay_w := 0.22
	var bay_d := 0.18
	var bay_h := 0.105

	_add_box(bay, Vector3(bay_w + 0.03, 0.004, bay_d + 0.03), Vector3(0.0, 0.002, 0.0), concrete)
	bay.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(bay_w + 0.08, bay_d + 0.08), 0.76, 0.22, 0.0005))

	_add_box(bay, Vector3(bay_w, 0.003, bay_d), Vector3(0.0, 0.0042, 0.0), grated)
	for sx in [-bay_w * 0.48, bay_w * 0.48]:
		_add_box(bay, Vector3(0.003, 0.0012, bay_d * 0.90), Vector3(sx, 0.0062, 0.0), cyan_neon, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(bay, Vector3(0.012, bay_h, 0.012), Vector3(sx * bay_w * 0.48, bay_h * 0.5, sz * bay_d * 0.46), steel)

	_add_box(bay, Vector3(bay_w + 0.012, 0.008, bay_d + 0.010), Vector3(0.0, bay_h, 0.0), steel)
	for rz in [-0.045, 0.0, 0.045]:
		_add_box(bay, Vector3(bay_w * 0.96, 0.006, 0.008), Vector3(0.0, bay_h - 0.006, rz), steel)

	_add_box(bay, Vector3(bay_w * 0.88, 0.018, 0.010), Vector3(0.0, 0.012, -bay_d * 0.46), steel)
	_add_box(bay, Vector3(bay_w * 0.86, bay_h * 0.68, 0.004), Vector3(0.0, bay_h * 0.54, -bay_d * 0.48), golden_window, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(bay, Vector3(bay_w * 0.86, bay_h * 0.68, 0.005), Vector3(0.0, bay_h * 0.54, -bay_d * 0.465), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	for mx in [-0.055, 0.0, 0.055]:
		_add_box(bay, Vector3(0.006, bay_h * 0.72, 0.009), Vector3(mx, bay_h * 0.54, -bay_d * 0.46), steel)
	_add_box(bay, Vector3(bay_w * 0.90, 0.006, 0.010), Vector3(0.0, bay_h * 0.56, -bay_d * 0.46), steel)

	_add_box(bay, Vector3(0.009, bay_h * 0.92, bay_d * 0.88), Vector3(-bay_w * 0.48, bay_h * 0.48, 0.0), steel)
	_add_box(bay, Vector3(0.006, bay_h * 0.76, bay_d * 0.74), Vector3(-bay_w * 0.455, bay_h * 0.48, 0.0), quilted)
	_add_box(bay, Vector3(0.009, bay_h * 0.92, bay_d * 0.42), Vector3(bay_w * 0.48, bay_h * 0.48, -bay_d * 0.24), steel)
	_add_box(bay, Vector3(0.006, bay_h * 0.74, bay_d * 0.34), Vector3(bay_w * 0.455, bay_h * 0.48, -bay_d * 0.24), quilted)

	var ring_radius := 0.048
	for i in range(8):
		var a := float(i) / 8.0 * TAU
		var px := cos(a) * ring_radius
		var pz := sin(a) * ring_radius
		_add_box(bay, Vector3(0.0045, 0.0045, 0.040), Vector3(px, bay_h - 0.012, pz), cyan_neon, Vector3(0.0, -a, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	var bay_light := OmniLight3D.new()
	bay_light.light_color = Color(0.20, 0.88, 1.0)
	bay_light.light_energy = 0.85
	bay_light.omni_range = 0.42
	bay_light.shadow_enabled = false
	bay_light.light_cull_mask = 1
	bay_light.position = Vector3(0.0, bay_h - 0.022, 0.0)
	bay.add_child(bay_light)

	var desk_pos := Vector3(-0.048, 0.006, -0.056)
	_add_box(bay, Vector3(0.068, 0.004, 0.024), desk_pos + Vector3(0.0, 0.018, 0.0), steel)
	for lx in [-0.028, 0.028]:
		_add_box(bay, Vector3(0.004, 0.018, 0.020), desk_pos + Vector3(lx, 0.009, 0.0), steel)
	for mx in [-0.016, 0.016]:
		_add_box(bay, Vector3(0.026, 0.015, 0.003), desk_pos + Vector3(mx, 0.030, -0.004), steel, Vector3(-0.08, 0.08 if mx < 0.0 else -0.08, 0.0))
		_add_box(bay, Vector3(0.023, 0.012, 0.0012), desk_pos + Vector3(mx, 0.030, -0.002), monitor_mat, Vector3(-0.08, 0.08 if mx < 0.0 else -0.08, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var desk_cs := PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.078, 0.034), 0.78, 0.35, 0.0059)
	desk_cs.position = Vector3(desk_pos.x, 0.0059, desk_pos.z)
	bay.add_child(desk_cs)

	_add_office_chair(bay, Vector3(-0.062, 0.006, -0.020), 0.35, leather, steel)
	_add_office_chair(bay, Vector3(-0.016, 0.006, -0.022), -0.45, leather, steel)

	var cable_pts := [
		Vector3(-0.082, 0.008, -0.048),
		Vector3(-0.044, 0.008, -0.004),
		Vector3(0.012, 0.008, 0.020),
		Vector3(0.068, 0.008, 0.032),
		Vector3(0.088, 0.008, -0.018),
	]
	for i in range(cable_pts.size() - 1):
		var a: Vector3 = cable_pts[i]
		var b: Vector3 = cable_pts[i + 1]
		var mid := (a + b) * 0.5
		var seg_len := a.distance_to(b)
		var yaw := atan2(b.x - a.x, b.z - a.z)
		_add_cyl(bay, 0.0024, seg_len, mid, cable_mat, Vector3(PI * 0.5, yaw, 0.0), 8)
		var ccs := PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.010, seg_len * 1.05), 0.72, 0.85, 0.0059)
		ccs.position = Vector3(mid.x, 0.0059, mid.z)
		ccs.rotation = Vector3(0.0, yaw, 0.0)
		bay.add_child(ccs)

	_add_static_box_collider(bay, Vector3(bay_w, bay_h, 0.012), Vector3(0.0, bay_h * 0.5, -bay_d * 0.46))
	_add_static_box_collider(bay, Vector3(0.012, bay_h, bay_d), Vector3(-bay_w * 0.48, bay_h * 0.5, 0.0))
	_add_static_box_collider(bay, Vector3(0.012, bay_h, bay_d * 0.44), Vector3(bay_w * 0.48, bay_h * 0.5, -bay_d * 0.24))

func _add_office_chair(parent: Node3D, pos: Vector3, yaw: float, leather: Material, steel: Material) -> void:
	var chair := Node3D.new()
	chair.position = pos
	chair.rotation = Vector3(0.0, yaw, 0.0)
	parent.add_child(chair)
	_add_cyl(chair, 0.012, 0.0022, Vector3(0.0, 0.0025, 0.0), steel, Vector3.ZERO, 10)
	_add_cyl(chair, 0.0022, 0.011, Vector3(0.0, 0.0085, 0.0), steel, Vector3.ZERO, 8)
	_add_box(chair, Vector3(0.019, 0.0042, 0.018), Vector3(0.0, 0.0155, 0.0), leather)
	_add_box(chair, Vector3(0.018, 0.022, 0.0045), Vector3(0.0, 0.0275, -0.0082), leather, Vector3(-0.16, 0.0, 0.0))
	for sx in [-0.010, 0.010]:
		_add_box(chair, Vector3(0.0024, 0.0020, 0.012), Vector3(sx, 0.0215, -0.001), steel)
	chair.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.032, 0.032), 0.80, 0.72, 0.0002))

func _build_coastal_tower(offset: Vector3) -> void:
	var tower := Node3D.new()
	tower.name = "CoastalConcreteTower"
	tower.position = offset
	tower.rotation = Vector3(0.0, 0.18, 0.0)
	_district_root.add_child(tower)

	var concrete := PBRMaterialLibrary.make_weathered_concrete(Color(0.58, 0.56, 0.54), 0.62)
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.30, 0.33, 0.38), 0.50)
	var warm_win := PBRMaterialLibrary.make_emissive(Color(1.0, 0.76, 0.44), 1.6)
	var cyan_win := PBRMaterialLibrary.make_emissive(Color(0.22, 0.76, 0.96), 1.5)

	_add_box(tower, Vector3(0.118, 0.195, 0.118), Vector3(0.0, 0.0975, 0.0), concrete)
	_add_box(tower, Vector3(0.088, 0.045, 0.088), Vector3(0.0, 0.218, 0.0), concrete)
	for floor_idx in range(4):
		var fy := 0.036 + float(floor_idx) * 0.040
		_add_box(tower, Vector3(0.128, 0.005, 0.128), Vector3(0.0, fy, 0.0), steel)
		var win_mat := warm_win if floor_idx % 2 == 0 else cyan_win
		_add_box(tower, Vector3(0.092, 0.016, 0.003), Vector3(0.0, fy + 0.014, 0.060), win_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_box(tower, Vector3(0.003, 0.016, 0.092), Vector3(-0.060, fy + 0.014, 0.0), win_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_cyl(tower, 0.018, 0.032, Vector3(0.014, 0.268, -0.012), steel, Vector3.ZERO, 12)
	for lx in [-0.010, 0.010]:
		for lz in [-0.010, 0.010]:
			_add_box(tower, Vector3(0.003, 0.018, 0.003), Vector3(0.014 + lx, 0.246, -0.012 + lz), steel)
	tower.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.18, 0.18), 0.80, 0.20, 0.0005))
	_add_static_box_collider(tower, Vector3(0.118, 0.195, 0.118), Vector3(0.0, 0.0975, 0.0))

func _build_steel_depot(offset: Vector3) -> void:
	var depot := Node3D.new()
	depot.name = "BoltedSteelMotorDepot"
	depot.position = offset
	depot.rotation = Vector3(0.0, -0.18, 0.0)
	_district_root.add_child(depot)

	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.26, 0.30, 0.35), 0.56)
	var grated := PBRMaterialLibrary.make_grated_floor(Color(0.22, 0.25, 0.28))
	var quilt := PBRMaterialLibrary.make_quilted_padding(Color(0.60, 0.54, 0.44))
	var cable_mat := PBRMaterialLibrary.make_braided_cable(Color(0.12, 0.12, 0.14))
	var amber := PBRMaterialLibrary.make_emissive(Color(1.0, 0.62, 0.16), 3.0)

	_add_box(depot, Vector3(0.148, 0.072, 0.112), Vector3(0.0, 0.036, 0.0), steel)
	_add_box(depot, Vector3(0.156, 0.007, 0.120), Vector3(0.0, 0.074, 0.0), steel)
	_add_box(depot, Vector3(0.088, 0.052, 0.004), Vector3(0.0, 0.026, 0.057), grated)
	_add_box(depot, Vector3(0.018, 0.007, 0.007), Vector3(0.0, 0.060, 0.060), amber, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(depot, Vector3(0.028, 0.022, 0.028), Vector3(0.094, 0.011, 0.018), quilt)
	_add_box(depot, Vector3(0.020, 0.016, 0.020), Vector3(0.092, 0.029, 0.016), steel)
	_add_cyl(depot, 0.012, 0.006, Vector3(0.092, 0.003, -0.024), cable_mat, Vector3.ZERO, 12)
	depot.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.22, 0.16), 0.78, 0.22, 0.0005))
	_add_static_box_collider(depot, Vector3(0.148, 0.072, 0.112), Vector3(0.0, 0.036, 0.0))

func _build_parked_cars() -> void:
	var placements := [
		{ "variant": "convertible", "color": Color(0.96, 0.32, 0.38), "pos": Vector3(0.18, 0.0, -0.14), "yaw": -0.52 },
		{ "variant": "pickup", "color": Color(0.12, 0.62, 0.66), "pos": Vector3(-0.18, 0.0, 0.08), "yaw": 1.15 },
		{ "variant": "sedan", "color": Color(0.46, 0.50, 0.56), "pos": Vector3(0.18, 0.0, 0.18), "yaw": -2.35 },
	]
	for p in placements:
		var car := VehicleVisualBuilder.build_street_car(p["variant"], p["color"])
		car.position = p["pos"]
		car.rotation = Vector3(0.0, p["yaw"], 0.0)
		_district_root.add_child(car)
		_body_count += 1
		_visual_count += 1
