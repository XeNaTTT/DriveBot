class_name ARGameElements
extends Node3D

## Manages next-gen AR game elements:
## - Holographic placement reticle before tap-to-place
## - 3 bolted-steel & glowing HDR checkpoint race gates with pass-through detection
## - Weathered grated-metal stunt ramp with inclined Jolt physics collider
## - 4 golden/cyan streetlamps with volumetric light cones & trackside props

const GATE_TRIGGER_RADIUS := 0.055

var _reticle: Node3D = null
var _course_root: Node3D = null
var _gates: Array[Dictionary] = []
var _active_gate_idx: int = 0
var _gates_passed: int = 0
var _laps: int = 0
var _pulse_time: float = 0.0
var _body_count: int = 0
var _visual_count: int = 0
var _gate_flash: float = 0.0

func _ready() -> void:
	_build_reticle()

func get_body_count() -> int:
	return _body_count

func get_visual_count() -> int:
	return _visual_count

func get_gates_passed() -> int:
	return _gates_passed

func get_laps() -> int:
	return _laps

func reset_progress() -> void:
	_active_gate_idx = 0
	_gates_passed = 0
	_laps = 0
	_gate_flash = 0.0
	_refresh_gate_visuals()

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

func _build_reticle() -> void:
	_reticle = Node3D.new()
	_reticle.name = "PlacementReticle"
	_reticle.visible = false
	add_child(_reticle)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.056
	torus.outer_radius = 0.062
	torus.rings = 32
	torus.ring_segments = 8
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	ring.material_override = PBRMaterialLibrary.make_emissive(Color(0.16, 0.92, 1.0), 3.4)
	ring.position = Vector3(0.0, 0.004, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reticle.add_child(ring)

	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.36, 0.40, 0.45), 0.30)
	for i in range(4):
		var a := float(i) * PI * 0.5 + PI * 0.25
		var p := Vector3(cos(a) * 0.072, 0.005, sin(a) * 0.072)
		_add_box(_reticle, Vector3(0.018, 0.004, 0.006), p, steel, Vector3(0.0, -a + PI * 0.5, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	_reticle.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.15, 0.15), 0.45, 1.0, 0.0006))

func show_reticle_at(world_pos: Vector3) -> void:
	if _reticle == null:
		return
	_reticle.visible = true
	_reticle.global_position = world_pos

func hide_reticle() -> void:
	if _reticle != null:
		_reticle.visible = false

func clear_course() -> void:
	if _course_root != null:
		_course_root.queue_free()
		_course_root = null
	_gates.clear()
	_body_count = 0
	_visual_count = 0
	_active_gate_idx = 0
	_gates_passed = 0
	_laps = 0

func build_course_at(origin: Vector3) -> void:
	clear_course()
	_course_root = Node3D.new()
	_course_root.name = "ARCourseRoot"
	_course_root.global_position = origin
	add_child(_course_root)

	# 3 Next-gen checkpoint race gates around the open plaza.
	var gate_defs := [
		{ "pos": Vector3(0.0, 0.0, -0.10), "yaw": 0.0 },
		{ "pos": Vector3(0.14, 0.0, 0.04), "yaw": -1.32 },
		{ "pos": Vector3(-0.10, 0.0, 0.08), "yaw": 1.12 },
	]
	for i in range(gate_defs.size()):
		var gdef: Dictionary = gate_defs[i]
		_build_gate(i, gdef["pos"], gdef["yaw"])

	_refresh_gate_visuals()

	# Weathered grated-metal stunt ramp positioned cleanly along the straightaway.
	_build_stunt_ramp(Vector3(0.02, 0.0, 0.16), 0.08)

	# 4 streetlamps with alternating golden/cyan HDR lamps and soft volumetric cones.
	var lamp_positions := [
		{ "pos": Vector3(-0.16, 0.0, -0.10), "warm": false },
		{ "pos": Vector3(0.16, 0.0, -0.10), "warm": true },
		{ "pos": Vector3(-0.18, 0.0, 0.10), "warm": true },
		{ "pos": Vector3(0.20, 0.0, 0.08), "warm": false },
	]
	for lp in lamp_positions:
		_build_streetlamp(lp["pos"], lp["warm"])

	# Trackside bolted jersey barrier and quilted crates for tactile depth.
	_build_jersey_barrier(Vector3(0.0, 0.0, -0.26), 0.0)
	_build_jersey_barrier(Vector3(-0.02, 0.0, 0.28), 0.05)

func _build_gate(idx: int, pos: Vector3, yaw: float) -> void:
	var gate := Node3D.new()
	gate.name = "CheckpointGate_%d" % idx
	gate.position = pos
	gate.rotation = Vector3(0.0, yaw, 0.0)
	_course_root.add_child(gate)

	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.30, 0.34, 0.39), 0.44)
	var cable_mat := PBRMaterialLibrary.make_braided_cable(Color(0.12, 0.12, 0.14))
	var glow_mat := PBRMaterialLibrary.make_emissive(Color(0.16, 0.92, 1.0), 3.2, false)
	var chevron_mat := PBRMaterialLibrary.make_emissive(Color(1.0, 0.72, 0.22), 2.4, false)

	var half_span := 0.054
	var gate_h := 0.072

	for sx in [-1.0, 1.0]:
		# Bolted gantry pillar + hazard base block.
		_add_box(gate, Vector3(0.011, gate_h, 0.011), Vector3(sx * half_span, gate_h * 0.5, 0.0), steel)
		_add_box(gate, Vector3(0.020, 0.010, 0.022), Vector3(sx * half_span, 0.005, 0.0), steel)
		# Coiled braided power cable at each pillar foot.
		_add_cyl(gate, 0.012, 0.004, Vector3(sx * (half_span + 0.014), 0.002, 0.008), cable_mat, Vector3.ZERO, 10)
		var pcs := PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.036, 0.038), 0.78, 0.40, 0.0005)
		pcs.position = Vector3(sx * half_span, 0.0005, 0.0)
		gate.add_child(pcs)

	# Glowing HDR overhead arch bar + directional chevron.
	_add_box(gate, Vector3(half_span * 2.08, 0.008, 0.010), Vector3(0.0, gate_h, 0.0), steel)
	_add_box(gate, Vector3(half_span * 1.92, 0.005, 0.005), Vector3(0.0, gate_h - 0.005, 0.006), glow_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_add_box(gate, Vector3(0.028, 0.004, 0.004), Vector3(0.0, gate_h + 0.006, 0.0), chevron_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Vertical glowing inner edge strips.
	for sx in [-1.0, 1.0]:
		_add_box(gate, Vector3(0.003, gate_h * 0.88, 0.003), Vector3(sx * (half_span - 0.007), gate_h * 0.45, 0.005), glow_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	_gates.append({
		"node": gate,
		"glow_mat": glow_mat,
		"chevron_mat": chevron_mat,
	})

func _refresh_gate_visuals() -> void:
	for i in range(_gates.size()):
		var g: Dictionary = _gates[i]
		var glow_mat: StandardMaterial3D = g["glow_mat"]
		var chev_mat: StandardMaterial3D = g["chevron_mat"]
		var is_active := (i == _active_gate_idx)
		if is_active:
			glow_mat.albedo_color = Color(0.16, 0.94, 1.0)
			glow_mat.emission = Color(0.16, 0.94, 1.0)
			glow_mat.emission_energy_multiplier = 3.8 + _gate_flash * 3.0
			chev_mat.emission_energy_multiplier = 3.4
		else:
			glow_mat.albedo_color = Color(1.0, 0.24, 0.62)
			glow_mat.emission = Color(1.0, 0.24, 0.62)
			glow_mat.emission_energy_multiplier = 0.85
			chev_mat.emission_energy_multiplier = 0.35

func _build_stunt_ramp(pos: Vector3, yaw: float) -> void:
	var ramp := Node3D.new()
	ramp.name = "StuntRamp"
	ramp.position = pos
	ramp.rotation = Vector3(0.0, yaw, 0.0)
	_course_root.add_child(ramp)

	var grated := PBRMaterialLibrary.make_grated_floor(Color(0.22, 0.25, 0.29))
	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.32, 0.36, 0.40), 0.48)
	var cyan_edge := PBRMaterialLibrary.make_emissive(Color(0.16, 0.92, 1.0), 3.0)

	var ramp_len := 0.115
	var ramp_w := 0.068
	var ramp_pitch := 0.24

	# Inclined grated deck + bolted side rails + edge glow strips.
	var deck := _add_box(ramp, Vector3(ramp_w, 0.008, ramp_len), Vector3(0.0, 0.014, 0.0), grated, Vector3(-ramp_pitch, 0.0, 0.0))
	for sx in [-ramp_w * 0.48, ramp_w * 0.48]:
		_add_box(ramp, Vector3(0.005, 0.012, ramp_len), Vector3(sx, 0.017, 0.0), steel, Vector3(-ramp_pitch, 0.0, 0.0))
		_add_box(ramp, Vector3(0.002, 0.002, ramp_len * 0.90), Vector3(sx, 0.023, 0.0), cyan_edge, Vector3(-ramp_pitch, 0.0, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Structural support legs at elevated end.
	for sx in [-ramp_w * 0.44, ramp_w * 0.44]:
		_add_box(ramp, Vector3(0.007, 0.026, 0.009), Vector3(sx, 0.013, ramp_len * 0.42), steel)

	# Inclined static collider aligned identically to deck.
	var sb := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(ramp_w, 0.008, ramp_len)
	col.shape = shape
	col.position = deck.position
	col.rotation = deck.rotation
	sb.add_child(col)
	ramp.add_child(sb)
	_body_count += 1

	ramp.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(ramp_w * 1.24, ramp_len * 1.15), 0.78, 0.25, 0.0005))

func _build_streetlamp(pos: Vector3, is_warm: bool) -> void:
	var lamp := Node3D.new()
	lamp.position = pos
	_course_root.add_child(lamp)

	var steel := PBRMaterialLibrary.make_bolted_steel(Color(0.28, 0.31, 0.36), 0.45)
	var col := Color(1.0, 0.76, 0.40) if is_warm else Color(0.18, 0.90, 1.0)
	var bulb_mat := PBRMaterialLibrary.make_emissive(col, 3.8)

	_add_cyl(lamp, 0.008, 0.006, Vector3(0.0, 0.003, 0.0), steel, Vector3.ZERO, 8)
	_add_cyl(lamp, 0.0024, 0.088, Vector3(0.0, 0.046, 0.0), steel, Vector3.ZERO, 8)
	_add_box(lamp, Vector3(0.014, 0.004, 0.018), Vector3(0.0, 0.090, 0.0), steel)
	_add_box(lamp, Vector3(0.010, 0.0024, 0.014), Vector3(0.0, 0.087, 0.0), bulb_mat, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Soft downward volumetric light cone.
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.005
	cm.bottom_radius = 0.046
	cm.height = 0.084
	cm.radial_segments = 14
	cm.cap_top = false
	cm.cap_bottom = false
	cone.mesh = cm
	cone.material_override = PBRMaterialLibrary.make_volumetric_beam(Color(col.r, col.g, col.b, 0.14), 0.65, 1.7)
	cone.position = Vector3(0.0, 0.044, 0.0)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp.add_child(cone)

	lamp.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.026, 0.026), 0.72, 0.90, 0.0005))

func _build_jersey_barrier(pos: Vector3, yaw: float) -> void:
	var bar := Node3D.new()
	bar.position = pos
	bar.rotation = Vector3(0.0, yaw, 0.0)
	_course_root.add_child(bar)

	var concrete := PBRMaterialLibrary.make_weathered_concrete(Color(0.56, 0.54, 0.50), 0.60)
	var amber := PBRMaterialLibrary.make_emissive(Color(1.0, 0.62, 0.18), 2.4)
	_add_box(bar, Vector3(0.110, 0.018, 0.016), Vector3(0.0, 0.009, 0.0), concrete)
	_add_box(bar, Vector3(0.098, 0.004, 0.017), Vector3(0.0, 0.015, 0.0), amber, Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	bar.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.125, 0.032), 0.76, 0.30, 0.0005))

func update_gameplay(caravan_pos: Vector3, delta: float) -> Dictionary:
	_pulse_time += delta
	if _reticle != null and _reticle.visible:
		_reticle.rotate_y(delta * 0.95)
	if _gate_flash > 0.0:
		_gate_flash = maxf(0.0, _gate_flash - delta * 2.8)

	var passed_now := false
	if not _gates.is_empty():
		var active_dict: Dictionary = _gates[_active_gate_idx]
		var gate_node: Node3D = active_dict["node"]
		var flat_dist := Vector2(caravan_pos.x - gate_node.global_position.x, caravan_pos.z - gate_node.global_position.z).length()
		if flat_dist <= GATE_TRIGGER_RADIUS and absf(caravan_pos.y - gate_node.global_position.y) < 0.08:
			_gates_passed += 1
			_active_gate_idx = (_active_gate_idx + 1) % _gates.size()
			if _active_gate_idx == 0:
				_laps += 1
			_gate_flash = 1.0
			passed_now = true
		var glow_mat: StandardMaterial3D = _gates[_active_gate_idx]["glow_mat"]
		var pulse := 0.85 + 0.25 * sin(_pulse_time * 5.0)
		glow_mat.emission_energy_multiplier = 3.6 * pulse + _gate_flash * 3.0
		if passed_now:
			_refresh_gate_visuals()

	return {
		"passed_now": passed_now,
		"gates_passed": _gates_passed,
		"laps": _laps,
		"active_gate": _active_gate_idx + 1,
		"total_gates": _gates.size(),
	}
