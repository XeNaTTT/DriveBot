class_name ARDistrictBuilder
extends Node3D

## Builds the miniature next-gen AR architectural block around the placed origin:
## - Hero Panoramic Space-Window Garage & Command Bay (grated deck, bolted steel, quilted padding,
##   glowing cyan neon ceiling ring, dual monitors, 2 stitched leather office chairs, braided cables)
## - Vice Art-Deco Neon Diner & Shopfront
## - Coastal Concrete Mid-Rise Tower
## - Bolted Steel Motor Depot
## - 3 Parked Next-Gen Street Cars (convertible, pickup, sedan)

var _district_root: Node3D = null
var _body_count: int = 0
var _visual_count: int = 0

func get_body_count() -> int:
	return _body_count

func get_visual_count() -> int:
	return _visual_count

func clear_district() -> void:
	if _district_root != null:
		_district_root.queue_free()
		_district_root = null
	_body_count = 0
	_visual_count = 0

func build_at(origin: Vector3) -> void:
	clear_district()
	_district_root = Node3D.new()
	_district_root.name = "DistrictRoot"
	_district_root.global_position = origin
	add_child(_district_root)

	_build_hero_garage(Vector3(-0.24, 0.0, -0.22))
	_build_neon_diner(Vector3(0.26, 0.0, -0.20))
	_build_coastal_tower(Vector3(0.30, 0.0, 0.14))
	_build_steel_depot(Vector3(-0.28, 0.0, 0.16))
	_build_parked_cars()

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

	# Concrete perimeter apron + crisp contact shadow.
	_add_box(bay, Vector3(bay_w + 0.03, 0.004, bay_d + 0.03), Vector3(0.0, 0.002, 0.0), concrete)
	bay.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(bay_w + 0.08, bay_d + 0.08), 0.76, 0.22, 0.0005))

	# Grated industrial metal floor deck with cyan safety edge strips.
	_add_box(bay, Vector3(bay_w, 0.003, bay_d), Vector3(0.0, 0.0042, 0.0), grated)
	for sx in [-bay_w * 0.48, bay_w * 0.48]:
		_add_box(bay, Vector3(0.003, 0.0012, bay_d * 0.90), Vector3(sx, 0.0062, 0.0), cyan_neon, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Heavy bolted steel structural corner pillars & roof truss frame.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(bay, Vector3(0.012, bay_h, 0.012), Vector3(sx * bay_w * 0.48, bay_h * 0.5, sz * bay_d * 0.46), steel)

	# Overhead bolted steel roof canopy leaving front open to showcase glowing neon ring.
	_add_box(bay, Vector3(bay_w + 0.012, 0.008, bay_d + 0.010), Vector3(0.0, bay_h, 0.0), steel)
	for rz in [-0.045, 0.0, 0.045]:
		_add_box(bay, Vector3(bay_w * 0.96, 0.006, 0.008), Vector3(0.0, bay_h - 0.006, rz), steel)

	# Large panoramic golden-hour space window spanning the back wall (-Z).
	_add_box(bay, Vector3(bay_w * 0.88, 0.018, 0.010), Vector3(0.0, 0.012, -bay_d * 0.46), steel)
	_add_box(bay, Vector3(bay_w * 0.86, bay_h * 0.68, 0.004), Vector3(0.0, bay_h * 0.54, -bay_d * 0.48), golden_window, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(bay, Vector3(bay_w * 0.86, bay_h * 0.68, 0.005), Vector3(0.0, bay_h * 0.54, -bay_d * 0.465), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	# Bolted window mullions.
	for mx in [-0.055, 0.0, 0.055]:
		_add_box(bay, Vector3(0.006, bay_h * 0.72, 0.009), Vector3(mx, bay_h * 0.54, -bay_d * 0.46), steel)
	_add_box(bay, Vector3(bay_w * 0.90, 0.006, 0.010), Vector3(0.0, bay_h * 0.56, -bay_d * 0.46), steel)

	# Quilted acoustic padded bulkhead wall panels lining left (-X) and right (+X) sides.
	_add_box(bay, Vector3(0.009, bay_h * 0.92, bay_d * 0.88), Vector3(-bay_w * 0.48, bay_h * 0.48, 0.0), steel)
	_add_box(bay, Vector3(0.006, bay_h * 0.76, bay_d * 0.74), Vector3(-bay_w * 0.455, bay_h * 0.48, 0.0), quilted)
	_add_box(bay, Vector3(0.009, bay_h * 0.92, bay_d * 0.42), Vector3(bay_w * 0.48, bay_h * 0.48, -bay_d * 0.24), steel)
	_add_box(bay, Vector3(0.006, bay_h * 0.74, bay_d * 0.34), Vector3(bay_w * 0.455, bay_h * 0.48, -bay_d * 0.24), quilted)

	# Glowing cyan neon ceiling light ring (8-segment octagon rig).
	var ring_radius := 0.048
	for i in range(8):
		var a := float(i) / 8.0 * TAU
		var px := cos(a) * ring_radius
		var pz := sin(a) * ring_radius
		_add_box(
			bay,
			Vector3(0.0045, 0.0045, 0.040),
			Vector3(px, bay_h - 0.012, pz),
			cyan_neon,
			Vector3(0.0, -a, 0.0),
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)

	# Local cool cyan GI fill light inside the garage (layer 1 only — does NOT wash out AR shadow catcher).
	var bay_light := OmniLight3D.new()
	bay_light.light_color = Color(0.20, 0.88, 1.0)
	bay_light.light_energy = 0.85
	bay_light.omni_range = 0.42
	bay_light.shadow_enabled = false
	bay_light.light_cull_mask = 1
	bay_light.position = Vector3(0.0, bay_h - 0.022, 0.0)
	bay.add_child(bay_light)

	# Command desk console with dual glowing cyan HDR monitors.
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

	# 2 Stitched leather office chairs with crisp contact shadows.
	_add_office_chair(bay, Vector3(-0.062, 0.006, -0.020), 0.35, leather, steel)
	_add_office_chair(bay, Vector3(-0.016, 0.006, -0.022), -0.45, leather, steel)

	# Braided industrial floor cables snaking across the grated deck with contact shadows.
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

	# Perimeter static wall colliders (front +Z apron left open so cars and pilot can enter!).
	_add_static_box_collider(bay, Vector3(bay_w, bay_h, 0.012), Vector3(0.0, bay_h * 0.5, -bay_d * 0.46))
	_add_static_box_collider(bay, Vector3(0.012, bay_h, bay_d), Vector3(-bay_w * 0.48, bay_h * 0.5, 0.0))
	_add_static_box_collider(bay, Vector3(0.012, bay_h, bay_d * 0.44), Vector3(bay_w * 0.48, bay_h * 0.5, -bay_d * 0.24))

func _add_office_chair(parent: Node3D, pos: Vector3, yaw: float, leather: Material, steel: Material) -> void:
	var chair := Node3D.new()
	chair.position = pos
	chair.rotation = Vector3(0.0, yaw, 0.0)
	parent.add_child(chair)

	# 5-star caster base + pneumatic stem.
	_add_cyl(chair, 0.012, 0.0022, Vector3(0.0, 0.0025, 0.0), steel, Vector3.ZERO, 10)
	_add_cyl(chair, 0.0022, 0.011, Vector3(0.0, 0.0085, 0.0), steel, Vector3.ZERO, 8)
	# Quilted stitched leather seat cushion & contoured backrest.
	_add_box(chair, Vector3(0.019, 0.0042, 0.018), Vector3(0.0, 0.0155, 0.0), leather)
	_add_box(chair, Vector3(0.018, 0.022, 0.0045), Vector3(0.0, 0.0275, -0.0082), leather, Vector3(-0.16, 0.0, 0.0))
	# Armrests.
	for sx in [-0.010, 0.010]:
		_add_box(chair, Vector3(0.0024, 0.0020, 0.012), Vector3(sx, 0.0215, -0.001), steel)

	chair.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.032, 0.032), 0.80, 0.72, 0.0002))

func _build_neon_diner(offset: Vector3) -> void:
	var diner := Node3D.new()
	diner.name = "ViceNeonDiner"
	diner.position = offset
	diner.rotation = Vector3(0.0, -0.24, 0.0)
	_district_root.add_child(diner)

	var stucco := PBRMaterialLibrary.make_weathered_concrete(Color(0.76, 0.70, 0.64), 0.56)
	var coral_trim := PBRMaterialLibrary.make_car_paint(Color(0.95, 0.34, 0.42), 0.32, 0.40, 0.22)
	var teal_trim := PBRMaterialLibrary.make_car_paint(Color(0.10, 0.76, 0.78), 0.36, 0.42, 0.24)
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.32, 0.35, 0.40), 0.45)
	var warm_win := PBRMaterialLibrary.make_emissive(Color(1.0, 0.68, 0.34), 2.2)
	var neon_pink := PBRMaterialLibrary.make_emissive(Color(1.0, 0.22, 0.66), 3.4)
	var neon_cyan := PBRMaterialLibrary.make_emissive(Color(0.18, 0.92, 1.0), 3.2)

	# Stepped Art-Deco building volume.
	_add_box(diner, Vector3(0.155, 0.078, 0.115), Vector3(0.0, 0.039, 0.0), stucco)
	_add_box(diner, Vector3(0.110, 0.030, 0.095), Vector3(0.0, 0.092, -0.008), stucco)
	# Coral & teal Art-Deco banding.
	_add_box(diner, Vector3(0.160, 0.006, 0.120), Vector3(0.0, 0.058, 0.0), coral_trim)
	_add_box(diner, Vector3(0.160, 0.005, 0.120), Vector3(0.0, 0.074, 0.0), teal_trim)
	# Bolted steel awning over front entrance.
	_add_box(diner, Vector3(0.145, 0.005, 0.034), Vector3(0.0, 0.044, 0.068), steel, Vector3(0.10, 0.0, 0.0))
	# Recessed glowing diner windows.
	for wx in [-0.042, 0.0, 0.042]:
		_add_box(diner, Vector3(0.030, 0.024, 0.003), Vector3(wx, 0.024, 0.058), warm_win, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	# Rooftop HDR neon sign bars.
	_add_box(diner, Vector3(0.128, 0.005, 0.005), Vector3(0.0, 0.112, 0.038), neon_pink, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(diner, Vector3(0.128, 0.004, 0.004), Vector3(0.0, 0.046, 0.084), neon_cyan, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	# Rooftop AC unit.
	_add_box(diner, Vector3(0.032, 0.016, 0.026), Vector3(-0.028, 0.115, -0.020), steel)

	var neon_light := OmniLight3D.new()
	neon_light.light_color = Color(1.0, 0.30, 0.68)
	neon_light.light_energy = 0.72
	neon_light.omni_range = 0.36
	neon_light.shadow_enabled = false
	neon_light.light_cull_mask = 1
	neon_light.position = Vector3(0.0, 0.085, 0.090)
	diner.add_child(neon_light)

	diner.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.21, 0.17), 0.78, 0.24, 0.0005))
	_add_static_box_collider(diner, Vector3(0.155, 0.080, 0.115), Vector3(0.0, 0.040, 0.0))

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

	# Balcony slabs & lit apartment window bands.
	for floor_idx in range(4):
		var fy := 0.036 + float(floor_idx) * 0.040
		_add_box(tower, Vector3(0.128, 0.005, 0.128), Vector3(0.0, fy, 0.0), steel)
		var win_mat := warm_win if floor_idx % 2 == 0 else cyan_win
		_add_box(tower, Vector3(0.092, 0.016, 0.003), Vector3(0.0, fy + 0.014, 0.060), win_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_box(tower, Vector3(0.003, 0.016, 0.092), Vector3(-0.060, fy + 0.014, 0.0), win_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Rooftop water tower on bolted steel legs.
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
	# Roll-up grated shutter door facing plaza.
	_add_box(depot, Vector3(0.088, 0.052, 0.004), Vector3(0.0, 0.026, 0.057), grated)
	# Warm amber loading beacon above shutter.
	_add_box(depot, Vector3(0.018, 0.007, 0.007), Vector3(0.0, 0.060, 0.060), amber, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Quilted cargo crates & coiled braided cable beside depot.
	_add_box(depot, Vector3(0.028, 0.022, 0.028), Vector3(0.094, 0.011, 0.018), quilt)
	_add_box(depot, Vector3(0.020, 0.016, 0.020), Vector3(0.092, 0.029, 0.016), steel)
	_add_cyl(depot, 0.012, 0.006, Vector3(0.092, 0.003, -0.024), cable_mat, Vector3.ZERO, 12)

	depot.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.22, 0.16), 0.78, 0.22, 0.0005))
	_add_static_box_collider(depot, Vector3(0.148, 0.072, 0.112), Vector3(0.0, 0.036, 0.0))

func _build_parked_cars() -> void:
	var placements := [
		{ "variant": "convertible", "color": Color(0.96, 0.32, 0.38), "pos": Vector3(0.18, 0.0, -0.05), "yaw": -0.52 },
		{ "variant": "pickup", "color": Color(0.12, 0.62, 0.66), "pos": Vector3(-0.14, 0.0, 0.19), "yaw": 1.15 },
		{ "variant": "sedan", "color": Color(0.46, 0.50, 0.56), "pos": Vector3(0.18, 0.0, 0.20), "yaw": -2.35 },
	]
	for p in placements:
		var car := VehicleVisualBuilder.build_street_car(p["variant"], p["color"])
		car.position = p["pos"]
		car.rotation = Vector3(0.0, p["yaw"], 0.0)
		_district_root.add_child(car)
		_body_count += 1
		_visual_count += 1
