class_name VehicleVisualBuilder
extends RefCounted

## Builds weathered, high-detail miniature 5 cm coachwork, glowing cyan hover-wheels,
## Cessna glider wings, police siren lightbars, NOS exhaust flames, Sunset Moto,
## BAY-PD police cars/helicopter, and street traffic vehicles (+Z = forward, -Z = rear).

static func _add_box(
	parent: Node3D,
	size: Vector3,
	pos: Vector3,
	mat: Material,
	rot: Vector3 = Vector3.ZERO,
	cast_shadow: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = cast_shadow
	parent.add_child(mi)
	return mi

static func _add_cyl(
	parent: Node3D,
	radius: float,
	height: float,
	pos: Vector3,
	mat: Material,
	rot: Vector3 = Vector3.ZERO,
	segments: int = 16,
	cast_shadow: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = cast_shadow
	parent.add_child(mi)
	return mi

static func build_wheel_visual(radius: float, width: float) -> Node3D:
	var root := Node3D.new()
	root.name = "NextGenWheelVisual"

	var tire := _add_cyl(
		root,
		radius,
		width,
		Vector3.ZERO,
		PBRMaterialLibrary.make_tire_rubber(),
		Vector3(0.0, 0.0, PI * 0.5),
		18
	)
	tire.name = "TireTread"

	var hub := _add_cyl(
		root,
		radius * 0.62,
		width * 1.08,
		Vector3.ZERO,
		PBRMaterialLibrary.make_bolted_steel(Color(0.42, 0.45, 0.49), 0.25),
		Vector3(0.0, 0.0, PI * 0.5),
		12
	)
	hub.name = "AlloyHub"

	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.56
	torus.outer_radius = radius * 0.72
	torus.rings = 16
	torus.ring_segments = 8
	var hover_mat := PBRMaterialLibrary.make_emissive(Color(0.15, 0.92, 1.0), 3.6)

	for side in [-1.0, 1.0]:
		var ring := MeshInstance3D.new()
		ring.name = "HoverRimOuter" if side > 0.0 else "HoverRimInner"
		ring.mesh = torus
		ring.material_override = hover_mat
		ring.rotation = Vector3(0.0, 0.0, PI * 0.5)
		ring.position = Vector3(side * width * 0.52, 0.0, 0.0)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring)

	_add_box(
		root,
		Vector3(width * 0.55, radius * 0.45, radius * 0.36),
		Vector3(0.0, radius * 0.26, -radius * 0.32),
		PBRMaterialLibrary.make_car_paint(Color(0.88, 0.14, 0.16), 0.18, 0.24, 0.18),
		Vector3.ZERO,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)

	return root

static func _attach_glider_wings(root: Node3D, wing_y: float) -> Node3D:
	var wings := Node3D.new()
	wings.name = "WingRoot"
	var wing_mat := PBRMaterialLibrary.make_car_paint(Color(0.86, 0.88, 0.90), 0.34, 0.38, 0.20)
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.30, 0.34, 0.38), 0.35)
	var tip_cyan := PBRMaterialLibrary.make_emissive(Color(0.16, 0.92, 1.0), 3.4)
	var tip_red := PBRMaterialLibrary.make_emissive(Color(1.0, 0.22, 0.26), 3.4)

	# High-wing Cessna span with subtle dihedral.
	for sx in [-1.0, 1.0]:
		_add_box(
			wings,
			Vector3(0.036, 0.0018, 0.0115),
			Vector3(sx * 0.022, wing_y + 0.0018, -0.002),
			wing_mat,
			Vector3(0.0, 0.0, sx * 0.06)
		)
		# Bolted diagonal struts.
		_add_box(
			wings,
			Vector3(0.0014, 0.011, 0.0016),
			Vector3(sx * 0.014, wing_y - 0.004, -0.002),
			steel,
			Vector3(0.0, 0.0, sx * -0.58)
		)
		# Wingtip nav strobes.
		_add_box(
			wings,
			Vector3(0.0024, 0.0022, 0.0038),
			Vector3(sx * 0.040, wing_y + 0.0030, -0.001),
			tip_cyan if sx > 0.0 else tip_red,
			Vector3.ZERO,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)

	root.add_child(wings)
	return wings

static func _attach_siren_lightbar(root: Node3D, roof_y: float) -> Dictionary:
	var bar := Node3D.new()
	bar.name = "SirenBarRoot"
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.20, 0.22, 0.25), 0.25)
	var red_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.14, 0.18), 1.4, false)
	var blue_mat := PBRMaterialLibrary.make_emissive(Color(0.14, 0.56, 1.0), 1.4, false)

	_add_box(bar, Vector3(0.016, 0.0022, 0.0044), Vector3(0.0, roof_y, 0.002), steel)
	_add_box(bar, Vector3(0.0068, 0.0024, 0.0046), Vector3(-0.0042, roof_y + 0.0012, 0.002), red_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(bar, Vector3(0.0068, 0.0024, 0.0046), Vector3(0.0042, roof_y + 0.0012, 0.002), blue_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	root.add_child(bar)
	return { "root": bar, "red_mat": red_mat, "blue_mat": blue_mat }

static func _attach_nos_flames(root: Node3D, rear_z: float) -> Node3D:
	var nos_root := Node3D.new()
	nos_root.name = "NosFlameRoot"
	nos_root.visible = false
	var outer_mat := PBRMaterialLibrary.make_volumetric_beam(Color(0.18, 0.88, 1.0, 0.65), 1.65, 1.3)
	var core_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.72, 0.26), 4.6)

	for sx in [-0.0048, 0.0048]:
		var flame := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0005
		cm.bottom_radius = 0.0032
		cm.height = 0.022
		cm.radial_segments = 10
		flame.mesh = cm
		flame.material_override = outer_mat
		flame.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
		flame.position = Vector3(sx, -0.0052, rear_z - 0.012)
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		nos_root.add_child(flame)

		_add_box(nos_root, Vector3(0.0020, 0.0020, 0.009), Vector3(sx, -0.0052, rear_z - 0.005), core_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	root.add_child(nos_root)
	return nos_root

static func build_player_vehicle_visual(profile_id: String, body_color: Color, options: Dictionary = {}) -> Dictionary:
	var root := Node3D.new()
	root.name = "VisualRoot"

	var show_wings := bool(options.get("wings", false))
	var show_siren := bool(options.get("siren", false))
	var street_variant := String(options.get("street_variant", ""))

	var paint := PBRMaterialLibrary.make_car_paint(body_color, 0.44, 0.46, 0.36)
	var accent_steel := PBRMaterialLibrary.make_bolted_steel(Color(0.28, 0.32, 0.36), 0.42)
	var trim_dark := PBRMaterialLibrary.make_braided_cable(Color(0.10, 0.11, 0.13))
	var leather := PBRMaterialLibrary.make_stitched_leather(Color(0.24, 0.13, 0.08))
	var glass := PBRMaterialLibrary.make_tinted_glass(Color(0.05, 0.12, 0.19, 0.72))
	var headlight_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.90, 0.70), 4.2)
	var cyan_glow := PBRMaterialLibrary.make_emissive(Color(0.16, 0.90, 1.0), 3.0)
	var brake_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.12, 0.14), 1.1, false)
	var reverse_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.72, 0.22), 0.25, false)

	var body_len := 0.050
	var body_w := 0.024
	var body_h := 0.014
	var roof_y := 0.0155

	if profile_id == "motorcycle":
		# Sculpted weathered Sunset Moto sport bike frame!
		body_len = 0.040
		body_w = 0.011
		_add_box(root, Vector3(0.0068, 0.0065, 0.026), Vector3(0.0, 0.0005, 0.0), accent_steel)
		_add_box(root, Vector3(0.0086, 0.0052, 0.014), Vector3(0.0, 0.0048, 0.006), paint, Vector3(0.22, 0.0, 0.0))
		_add_box(root, Vector3(0.0074, 0.0032, 0.013), Vector3(0.0, 0.0042, -0.006), leather)
		_add_box(root, Vector3(0.014, 0.0018, 0.0018), Vector3(0.0, 0.0086, 0.010), accent_steel)
		_add_box(root, Vector3(0.0058, 0.0036, 0.0020), Vector3(0.0, 0.0062, 0.015), headlight_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_box(root, Vector3(0.0048, 0.0018, 0.0018), Vector3(0.0, 0.0048, -0.015), brake_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_box(root, Vector3(0.0036, 0.0012, 0.0014), Vector3(0.0, 0.0026, -0.015), reverse_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		roof_y = 0.0105
	elif not street_variant.is_empty():
		body_len = 0.056 if street_variant == "pickup" else 0.050
		body_w = 0.024 if street_variant == "pickup" else 0.023
		_add_box(root, Vector3(body_w, 0.0085, body_len * 0.94), Vector3(0.0, 0.0, 0.0), paint)
		_add_box(root, Vector3(body_w * 1.03, 0.0032, 0.0032), Vector3(0.0, -0.0036, body_len * 0.48), accent_steel)
		_add_box(root, Vector3(body_w * 1.03, 0.0032, 0.0032), Vector3(0.0, -0.0036, -body_len * 0.48), accent_steel)
		if street_variant == "convertible":
			for sx in [-0.0046, 0.0046]:
				_add_box(root, Vector3(0.0056, 0.0026, 0.0062), Vector3(sx, 0.0050, -0.003), leather)
				_add_box(root, Vector3(0.0052, 0.0052, 0.0018), Vector3(sx, 0.0072, -0.0062), leather, Vector3(-0.24, 0.0, 0.0))
			_add_box(root, Vector3(body_w * 0.86, 0.0052, 0.0022), Vector3(0.0, 0.0062, 0.0072), glass, Vector3(-0.42, 0.0, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			roof_y = 0.0102
		elif street_variant == "pickup":
			_add_box(root, Vector3(body_w * 0.88, 0.0078, 0.020), Vector3(0.0, 0.0080, 0.005), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			_add_box(root, Vector3(body_w * 0.90, 0.0022, 0.021), Vector3(0.0, 0.0120, 0.005), paint)
			_add_box(root, Vector3(body_w * 0.82, 0.0016, 0.019), Vector3(0.0, 0.0044, -0.015), PBRMaterialLibrary.make_grated_floor(Color(0.20, 0.22, 0.25)))
			roof_y = 0.0145
		else:
			_add_box(root, Vector3(body_w * 0.86, 0.0068, 0.025), Vector3(0.0, 0.0072, -0.002), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			_add_box(root, Vector3(body_w * 0.88, 0.0022, 0.026), Vector3(0.0, 0.0108, -0.002), paint)
			roof_y = 0.0132
		for sx in [-body_w * 0.32, body_w * 0.32]:
			_add_box(root, Vector3(0.0048, 0.0022, 0.0016), Vector3(sx, 0.0005, body_len * 0.47), headlight_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_box(root, Vector3(body_w * 0.82, 0.0020, 0.0016), Vector3(0.0, 0.0008, -body_len * 0.47), brake_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		for sx in [-body_w * 0.30, body_w * 0.30]:
			_add_box(root, Vector3(0.0034, 0.0014, 0.0016), Vector3(sx, -0.0016, -body_len * 0.47), reverse_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	else:
		if profile_id == "sport":
			body_len = 0.052
			body_w = 0.025
			body_h = 0.011
		elif profile_id == "offroad":
			body_len = 0.054
			body_w = 0.027
			body_h = 0.016

		_add_box(root, Vector3(body_w * 0.96, 0.0045, body_len * 0.94), Vector3(0.0, -0.0048, 0.0), accent_steel)
		_add_box(root, Vector3(body_w * 1.04, 0.0038, 0.0035), Vector3(0.0, -0.0040, body_len * 0.49), accent_steel)
		_add_box(root, Vector3(body_w * 1.04, 0.0040, 0.0038), Vector3(0.0, -0.0038, -body_len * 0.49), accent_steel)
		_add_box(root, Vector3(body_w, body_h * 0.62, body_len * 0.92), Vector3(0.0, -0.0002, 0.0), paint)
		_add_box(root, Vector3(body_w * 0.92, 0.0032, body_len * 0.30), Vector3(0.0, body_h * 0.26, body_len * 0.31), paint, Vector3(0.11, 0.0, 0.0))

		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_add_box(root, Vector3(0.0032, 0.0052, 0.0125), Vector3(sx * (body_w * 0.50), -0.0018, sz * (body_len * 0.30)), accent_steel)

		var cabin_len := body_len * (0.64 if profile_id == "compact" else (0.48 if profile_id == "sport" else 0.56))
		var cabin_z := -0.004 if profile_id == "compact" else (-0.001 if profile_id == "sport" else -0.004)
		var cabin_h := 0.0092 if profile_id == "compact" else (0.0068 if profile_id == "sport" else 0.0086)
		var cabin_y := body_h * 0.42 + cabin_h * 0.38
		roof_y = cabin_y + cabin_h * 0.58

		for sx in [-0.0048, 0.0048]:
			_add_box(root, Vector3(0.0056, 0.0024, 0.0062), Vector3(sx, body_h * 0.22, 0.004), leather)
			_add_box(root, Vector3(0.0052, 0.0056, 0.0018), Vector3(sx, body_h * 0.42, 0.0015), leather, Vector3(-0.22, 0.0, 0.0))
		_add_box(root, Vector3(body_w * 0.68, 0.0014, 0.0020), Vector3(0.0, body_h * 0.36, 0.0095), cyan_glow, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

		_add_box(root, Vector3(body_w * 0.88, cabin_h * 0.78, cabin_len * 0.96), Vector3(0.0, cabin_y, cabin_z), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_box(root, Vector3(body_w * 0.90, 0.0024, cabin_len * 0.98), Vector3(0.0, cabin_y + cabin_h * 0.42, cabin_z), paint)
		for sx in [-1.0, 1.0]:
			_add_box(root, Vector3(0.0020, cabin_h * 0.82, 0.0020), Vector3(sx * body_w * 0.42, cabin_y, cabin_z + cabin_len * 0.44), accent_steel)
			_add_box(root, Vector3(0.0022, cabin_h * 0.84, 0.0024), Vector3(sx * body_w * 0.42, cabin_y, cabin_z - cabin_len * 0.44), paint)

		if profile_id == "compact":
			_add_box(root, Vector3(body_w * 0.86, 0.0040, 0.011), Vector3(0.0, cabin_y + cabin_h * 0.30, cabin_z + cabin_len * 0.56), paint)
			_add_box(root, Vector3(0.011, 0.0032, 0.012), Vector3(0.0, cabin_y + cabin_h * 0.56, cabin_z - 0.004), accent_steel)
			_add_box(root, Vector3(body_w * 0.88, 0.0012, 0.0014), Vector3(0.0, cabin_y + cabin_h * 0.55, cabin_z + 0.005), trim_dark)
			_add_cyl(root, 0.0015, cabin_len * 0.82, Vector3(body_w * 0.48, cabin_y + cabin_h * 0.38, cabin_z), accent_steel, Vector3(PI * 0.5, 0.0, 0.0), 10)
		elif profile_id == "sport":
			for sx in [-0.0068, 0.0068]:
				_add_box(root, Vector3(0.0016, 0.0048, 0.0024), Vector3(sx, body_h * 0.46, -body_len * 0.41), accent_steel)
			_add_box(root, Vector3(body_w * 1.06, 0.0016, 0.0055), Vector3(0.0, body_h * 0.68, -body_len * 0.42), paint, Vector3(0.18, 0.0, 0.0))
			_add_box(root, Vector3(body_w * 0.44, 0.0012, 0.0075), Vector3(0.0, body_h * 0.36, body_len * 0.30), trim_dark)
		else:
			for sx in [-0.0095, 0.0095]:
				_add_box(root, Vector3(0.0016, 0.0028, cabin_len * 0.90), Vector3(sx, cabin_y + cabin_h * 0.56, cabin_z), accent_steel)
			_add_box(root, Vector3(body_w * 0.80, 0.0014, 0.0014), Vector3(0.0, cabin_y + cabin_h * 0.56, cabin_z + cabin_len * 0.36), cyan_glow, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			_add_box(root, Vector3(0.011, 0.0042, 0.012), Vector3(0.0, cabin_y + cabin_h * 0.64, cabin_z - 0.002), PBRMaterialLibrary.make_quilted_padding(Color(0.58, 0.52, 0.44)))
			_add_box(root, Vector3(0.012, 0.0010, 0.0014), Vector3(0.0, cabin_y + cabin_h * 0.84, cabin_z - 0.002), trim_dark)
			_add_cyl(root, 0.0054, 0.0038, Vector3(0.0, 0.002, -body_len * 0.50), PBRMaterialLibrary.make_tire_rubber(), Vector3(PI * 0.5, 0.0, 0.0), 14)

		for sx in [-1.0, 1.0]:
			_add_box(root, Vector3(0.0014, 0.0009, body_len * 0.54), Vector3(sx * body_w * 0.46, -0.0066, 0.0), cyan_glow, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

		for sx in [-body_w * 0.33, body_w * 0.33]:
			_add_box(root, Vector3(0.0054, 0.0024, 0.0016), Vector3(sx, 0.0, body_len * 0.47), headlight_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			var beam := MeshInstance3D.new()
			var bm := CylinderMesh.new()
			bm.top_radius = 0.0022
			bm.bottom_radius = 0.014
			bm.height = 0.048
			bm.radial_segments = 12
			bm.cap_top = false
			bm.cap_bottom = false
			beam.mesh = bm
			beam.material_override = PBRMaterialLibrary.make_volumetric_beam(Color(1.0, 0.90, 0.68, 0.22), 0.72, 1.9)
			beam.rotation = Vector3(-PI * 0.5 + 0.08, 0.0, 0.0)
			beam.position = Vector3(sx, -0.0018, body_len * 0.47 + 0.025)
			beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(beam)

		_add_box(root, Vector3(body_w * 0.84, 0.0020, 0.0016), Vector3(0.0, 0.0008, -body_len * 0.47), brake_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		for sx in [-body_w * 0.30, body_w * 0.30]:
			_add_box(root, Vector3(0.0036, 0.0015, 0.0016), Vector3(sx, -0.0016, -body_len * 0.47), reverse_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		for sx in [-0.0048, 0.0048]:
			_add_cyl(root, 0.0012, 0.0034, Vector3(sx, -0.0056, -body_len * 0.50), accent_steel, Vector3(PI * 0.5, 0.0, 0.0), 8)

	# Modular Room Rallye attachments (wings, siren lightbar, NOS exhaust flames).
	var wing_root := _attach_glider_wings(root, roof_y + 0.004)
	wing_root.visible = show_wings

	var siren_dict := _attach_siren_lightbar(root, roof_y + 0.0024)
	var siren_root: Node3D = siren_dict["root"]
	siren_root.visible = show_siren

	var nos_root := _attach_nos_flames(root, -body_len * 0.50)

	var contact_shadow := PBRMaterialLibrary.create_contact_shadow_quad(
		Vector2(body_w * 1.48, body_len * 1.32),
		0.80,
		0.52,
		-0.0110
	)
	contact_shadow.name = "ChassisContactShadow"
	root.add_child(contact_shadow)

	return {
		"root": root,
		"brake_mat": brake_mat,
		"reverse_mat": reverse_mat,
		"contact_shadow": contact_shadow,
		"wing_root": wing_root,
		"siren_root": siren_root,
		"siren_red_mat": siren_dict["red_mat"],
		"siren_blue_mat": siren_dict["blue_mat"],
		"nos_root": nos_root,
	}

static func build_street_car(variant: String, paint_color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "StreetCar_" + variant

	var length := 0.048
	var width := 0.022
	var height := 0.016
	if variant == "pickup":
		length = 0.056
		width = 0.024
		height = 0.018
	elif variant == "convertible":
		length = 0.050
		width = 0.023
		height = 0.013

	var col_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, height, length)
	col_shape.shape = box
	col_shape.position = Vector3(0.0, height * 0.5 + 0.002, 0.0)
	body.add_child(col_shape)

	var paint := PBRMaterialLibrary.make_car_paint(paint_color, 0.38, 0.44, 0.30)
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.30, 0.34, 0.38), 0.40)
	var leather := PBRMaterialLibrary.make_stitched_leather(Color(0.28, 0.14, 0.08))
	var glass := PBRMaterialLibrary.make_tinted_glass(Color(0.06, 0.12, 0.18, 0.72))
	var head_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.86, 0.62), 2.8)
	var tail_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.14, 0.18), 2.4)

	_add_box(body, Vector3(width, 0.0085, length * 0.94), Vector3(0.0, 0.0088, 0.0), paint)
	_add_box(body, Vector3(width * 1.03, 0.0032, 0.0030), Vector3(0.0, 0.0062, length * 0.48), steel)
	_add_box(body, Vector3(width * 1.03, 0.0032, 0.0030), Vector3(0.0, 0.0062, -length * 0.48), steel)

	if variant == "convertible":
		for sx in [-0.0046, 0.0046]:
			_add_box(body, Vector3(0.0056, 0.0026, 0.0062), Vector3(sx, 0.0138, -0.003), leather)
			_add_box(body, Vector3(0.0052, 0.0052, 0.0018), Vector3(sx, 0.0160, -0.0062), leather, Vector3(-0.24, 0.0, 0.0))
		_add_box(body, Vector3(width * 0.86, 0.0052, 0.0022), Vector3(0.0, 0.0148, 0.0072), glass, Vector3(-0.42, 0.0, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	elif variant == "pickup":
		_add_box(body, Vector3(width * 0.88, 0.0078, 0.020), Vector3(0.0, 0.0168, 0.005), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_box(body, Vector3(width * 0.90, 0.0022, 0.021), Vector3(0.0, 0.0208, 0.005), paint)
		_add_box(body, Vector3(width * 0.82, 0.0016, 0.019), Vector3(0.0, 0.0132, -0.015), PBRMaterialLibrary.make_grated_floor(Color(0.20, 0.22, 0.25)))
	else:
		_add_box(body, Vector3(width * 0.86, 0.0068, 0.025), Vector3(0.0, 0.0158, -0.002), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_box(body, Vector3(width * 0.88, 0.0022, 0.026), Vector3(0.0, 0.0194, -0.002), paint)

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var w := build_wheel_visual(0.0050, 0.0036)
			w.position = Vector3(sx * (width * 0.50), 0.0050, sz * (length * 0.30))
			body.add_child(w)

	for sx in [-width * 0.32, width * 0.32]:
		_add_box(body, Vector3(0.0046, 0.0020, 0.0014), Vector3(sx, 0.0094, length * 0.475), head_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(body, Vector3(width * 0.80, 0.0018, 0.0014), Vector3(0.0, 0.0098, -length * 0.475), tail_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	body.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(width * 1.48, length * 1.32), 0.82, 0.50, 0.0005))
	return body

static func build_police_car(tier: String) -> Dictionary:
	var root := Node3D.new()
	root.name = "BAYPD_" + tier

	var length := 0.039 if tier == "cruiser" else (0.036 if tier == "interceptor" else 0.050)
	var width := 0.020 if tier != "suv" else 0.024
	var body_h := 0.0085 if tier != "suv" else 0.0115

	var black := PBRMaterialLibrary.make_car_paint(Color(0.08, 0.09, 0.11), 0.42, 0.38, 0.30)
	var white := PBRMaterialLibrary.make_car_paint(Color(0.90, 0.91, 0.93), 0.36, 0.40, 0.25)
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.28, 0.31, 0.35), 0.40)
	var glass := PBRMaterialLibrary.make_tinted_glass(Color(0.05, 0.10, 0.16, 0.78))
	var head_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.92, 0.72), 3.4)
	var tail_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.16, 0.20), 2.6)

	_add_box(root, Vector3(width, body_h, length * 0.94), Vector3(0.0, 0.009, 0.0), black)
	_add_box(root, Vector3(width * 1.02, body_h * 0.75, length * 0.44), Vector3(0.0, 0.0092, 0.0), white)
	_add_box(root, Vector3(width * 1.05, 0.0040, 0.0036), Vector3(0.0, 0.0068, length * 0.49), steel)
	_add_box(root, Vector3(width * 0.86, 0.0066, length * 0.50), Vector3(0.0, 0.0155, -0.001), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(root, Vector3(width * 0.88, 0.0022, length * 0.52), Vector3(0.0, 0.0190, -0.001), white)

	var siren := _attach_siren_lightbar(root, 0.0212)

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var w := build_wheel_visual(0.0046, 0.0034)
			w.position = Vector3(sx * (width * 0.50), 0.0046, sz * (length * 0.30))
			root.add_child(w)

	for sx in [-width * 0.32, width * 0.32]:
		_add_box(root, Vector3(0.0042, 0.0018, 0.0012), Vector3(sx, 0.0096, length * 0.475), head_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(root, Vector3(width * 0.78, 0.0018, 0.0012), Vector3(0.0, 0.0098, -length * 0.475), tail_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	root.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(width * 1.48, length * 1.32), 0.80, 0.50, 0.0005))
	return {
		"root": root,
		"red_mat": siren["red_mat"],
		"blue_mat": siren["blue_mat"],
	}

static func build_police_helicopter() -> Dictionary:
	var root := Node3D.new()
	root.name = "BAYPD_Helicopter"

	var body_mat := PBRMaterialLibrary.make_car_paint(Color(0.10, 0.14, 0.20), 0.38, 0.36, 0.26)
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.32, 0.36, 0.40), 0.35)
	var glass := PBRMaterialLibrary.make_tinted_glass(Color(0.08, 0.22, 0.32, 0.72))
	var beacon := PBRMaterialLibrary.make_emissive(Color(1.0, 0.20, 0.24), 4.0)

	_add_box(root, Vector3(0.022, 0.018, 0.036), Vector3(0.0, 0.0, 0.0), body_mat)
	_add_box(root, Vector3(0.018, 0.012, 0.014), Vector3(0.0, 0.002, 0.015), glass, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(root, Vector3(0.006, 0.007, 0.036), Vector3(0.0, 0.002, -0.034), body_mat)
	_add_box(root, Vector3(0.004, 0.014, 0.010), Vector3(0.0, 0.007, -0.050), body_mat)
	for sx in [-0.012, 0.012]:
		_add_box(root, Vector3(0.002, 0.002, 0.034), Vector3(sx, -0.013, 0.0), steel)
		_add_box(root, Vector3(0.002, 0.006, 0.002), Vector3(sx * 0.75, -0.010, 0.008), steel)
		_add_box(root, Vector3(0.002, 0.006, 0.002), Vector3(sx * 0.75, -0.010, -0.008), steel)
	_add_box(root, Vector3(0.004, 0.004, 0.004), Vector3(0.0, -0.010, 0.012), beacon, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Spinning main rotor.
	var main_rotor := Node3D.new()
	main_rotor.position = Vector3(0.0, 0.013, 0.0)
	_add_box(main_rotor, Vector3(0.088, 0.0014, 0.0048), Vector3.ZERO, steel)
	_add_box(main_rotor, Vector3(0.0048, 0.0014, 0.088), Vector3.ZERO, steel)
	root.add_child(main_rotor)

	# Spinning tail rotor.
	var tail_rotor := Node3D.new()
	tail_rotor.position = Vector3(0.004, 0.008, -0.050)
	_add_box(tail_rotor, Vector3(0.0012, 0.018, 0.0028), Vector3.ZERO, steel)
	root.add_child(tail_rotor)

	# Volumetric sweeping searchlight cone pointing downward.
	var spot := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.005
	cm.bottom_radius = 0.068
	cm.height = 0.24
	cm.radial_segments = 16
	cm.cap_top = false
	cm.cap_bottom = false
	spot.mesh = cm
	spot.material_override = PBRMaterialLibrary.make_volumetric_beam(Color(0.92, 0.96, 1.0, 0.22), 1.1, 1.65)
	spot.position = Vector3(0.0, -0.125, 0.018)
	spot.rotation = Vector3(0.18, 0.0, 0.0)
	spot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(spot)

	return {
		"root": root,
		"main_rotor": main_rotor,
		"tail_rotor": tail_rotor,
	}
