class_name ARLightingRig
extends Node3D

## Next-gen Godot 4.6 Mobile/Metal lighting, simulated GI bounce, reflection probe,
## volumetric golden-hour shafts, atmospheric haze, and drifting dust motes.
## Strictly avoids Forward+-only features so iOS Metal maintains transparent AR + 60 FPS target.

const MAX_DUST_MOTES := 140
const QUALITY_PRESETS: PackedStringArray = PackedStringArray(["ULTRA", "BALANCED", "RAW AR"])

var _world_env: WorldEnvironment = null
var _env: Environment = null
var _sun_light: DirectionalLight3D = null
var _warm_bounce: DirectionalLight3D = null
var _cyan_bounce: DirectionalLight3D = null
var _reflection_probe: ReflectionProbe = null
var _atmosphere_root: Node3D = null
var _shaft_mats: Array[ShaderMaterial] = []
var _dust_mmi: MultiMeshInstance3D = null
var _dust_mm: MultiMesh = null

var _mote_base_pos: PackedVector3Array = PackedVector3Array()
var _mote_phase: PackedFloat32Array = PackedFloat32Array()
var _mote_speed: PackedFloat32Array = PackedFloat32Array()
var _mote_scale: PackedFloat32Array = PackedFloat32Array()
var _elapsed: float = 0.0
var _active_preset: String = "ULTRA"
var _initialized: bool = false

func setup(sun_light: DirectionalLight3D) -> void:
	if _initialized:
		return
	_initialized = true
	_sun_light = sun_light

	_build_environment()
	_configure_lights()
	_build_reflection_probe()
	_build_atmosphere()
	anchor_atmosphere_to(Vector3.ZERO)

func _build_environment() -> void:
	_world_env = WorldEnvironment.new()
	_world_env.name = "ARWorldEnvironment"

	_env = Environment.new()
	# Golden-hour sky fallback until live camera feed activates (never blinding white).
	_env.background_mode = Environment.BG_SKY

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.08, 0.19, 0.28)
	sky_mat.sky_horizon_color = Color(0.95, 0.54, 0.26)
	sky_mat.ground_bottom_color = Color(0.09, 0.08, 0.09)
	sky_mat.ground_horizon_color = Color(0.55, 0.34, 0.22)
	sky_mat.sun_angle_max = 28.0

	var sky := Sky.new()
	sky.sky_material = sky_mat
	_env.sky = sky

	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_sky_contribution = 0.85
	_env.ambient_light_energy = 0.78
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 1.08
	_env.tonemap_white = 6.0

	# Natural HDR lens bloom around the neon ceiling ring, hover-wheels, and window.
	_env.glow_enabled = true
	_env.glow_intensity = 0.58
	_env.glow_strength = 0.90
	_env.glow_bloom = 0.14
	_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	_env.glow_hdr_threshold = 0.90
	_env.glow_hdr_scale = 2.0
	_env.set_glow_level(0, 0.40)
	_env.set_glow_level(1, 0.75)
	_env.set_glow_level(2, 0.55)
	_env.set_glow_level(3, 0.28)

	_env.adjustment_enabled = true
	_env.adjustment_brightness = 1.02
	_env.adjustment_contrast = 1.12
	_env.adjustment_saturation = 1.15

	_world_env.environment = _env
	add_child(_world_env)

func _configure_lights() -> void:
	if _sun_light != null:
		# Intense warm golden-hour sunlight casting long, soft-edged directional shadows.
		_sun_light.light_color = Color(1.0, 0.80, 0.52)
		_sun_light.light_energy = 2.75
		_sun_light.rotation = Vector3(-0.46, 0.74, 0.0)
		_sun_light.shadow_enabled = true
		_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		_sun_light.directional_shadow_max_distance = 3.2
		_sun_light.shadow_blur = 2.4
		_sun_light.shadow_bias = 0.006
		_sun_light.shadow_normal_bias = 0.45
		# Illuminates both geometry (layer 1) and AR shadow catcher planes (layer 2).
		_sun_light.light_cull_mask = 3

	# Simulated warm GI bounce off the scuffed metal deck & concrete plaza (layer 1 only).
	_warm_bounce = DirectionalLight3D.new()
	_warm_bounce.name = "WarmDeckBounce"
	_warm_bounce.rotation = Vector3(0.68, -2.35, 0.0)
	_warm_bounce.light_color = Color(1.0, 0.58, 0.28)
	_warm_bounce.light_energy = 0.62
	_warm_bounce.shadow_enabled = false
	_warm_bounce.light_cull_mask = 1
	add_child(_warm_bounce)

	# Simulated cool cyan GI glow from the neon ceiling rig & monitors (layer 1 only).
	_cyan_bounce = DirectionalLight3D.new()
	_cyan_bounce.name = "CyanRigBounce"
	_cyan_bounce.rotation = Vector3(-0.92, -1.95, 0.0)
	_cyan_bounce.light_color = Color(0.18, 0.88, 1.0)
	_cyan_bounce.light_energy = 0.74
	_cyan_bounce.shadow_enabled = false
	_cyan_bounce.light_cull_mask = 1
	add_child(_cyan_bounce)

func _build_reflection_probe() -> void:
	_reflection_probe = ReflectionProbe.new()
	_reflection_probe.name = "ARReflectionProbe"
	_reflection_probe.size = Vector3(2.8, 1.4, 2.8)
	_reflection_probe.box_projection = true
	_reflection_probe.intensity = 1.15
	_reflection_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	_reflection_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	_reflection_probe.position = Vector3(0.0, 0.35, 0.0)
	add_child(_reflection_probe)

func _build_atmosphere() -> void:
	_atmosphere_root = Node3D.new()
	_atmosphere_root.name = "VolumetricAtmosphere"
	add_child(_atmosphere_root)

	# 4 slanted golden-hour light shafts blasting through the panoramic space window.
	var shaft_offsets := [
		Vector3(-0.20, 0.14, -0.17),
		Vector3(-0.10, 0.13, -0.12),
		Vector3(-0.02, 0.12, -0.05),
		Vector3(-0.14, 0.12, -0.02),
	]
	for i in range(shaft_offsets.size()):
		var cone := MeshInstance3D.new()
		cone.name = "GoldenShaft_%d" % i
		var cm := CylinderMesh.new()
		cm.top_radius = 0.018 + float(i) * 0.005
		cm.bottom_radius = 0.085 + float(i) * 0.014
		cm.height = 0.42
		cm.radial_segments = 16
		cm.cap_top = false
		cm.cap_bottom = false
		cone.mesh = cm
		var mat := PBRMaterialLibrary.make_volumetric_beam(Color(1.0, 0.78, 0.44, 0.17), 0.85, 1.75)
		cone.material_override = mat
		_shaft_mats.append(mat)
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.position = shaft_offsets[i]
		cone.rotation = Vector3(0.55, 0.42, -0.88)
		_atmosphere_root.add_child(cone)

	# Cool cyan volumetric shaft descending from the garage neon ceiling rig.
	var cyan_cone := MeshInstance3D.new()
	cyan_cone.name = "CyanRigShaft"
	var cy_mesh := CylinderMesh.new()
	cy_mesh.top_radius = 0.045
	cy_mesh.bottom_radius = 0.085
	cy_mesh.height = 0.11
	cy_mesh.radial_segments = 16
	cy_mesh.cap_top = false
	cy_mesh.cap_bottom = false
	cyan_cone.mesh = cy_mesh
	var cyan_mat := PBRMaterialLibrary.make_volumetric_beam(Color(0.18, 0.88, 1.0, 0.13), 0.72, 1.65)
	cyan_cone.material_override = cyan_mat
	_shaft_mats.append(cyan_mat)
	cyan_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cyan_cone.position = Vector3(-0.24, 0.055, -0.22)
	_atmosphere_root.add_child(cyan_cone)

	# 2 subtle atmospheric haze veils hovering across the plaza.
	for i in range(2):
		var veil := MeshInstance3D.new()
		veil.name = "AtmoHaze_%d" % i
		var pm := PlaneMesh.new()
		pm.size = Vector2(0.95, 0.34)
		veil.mesh = pm
		var hm := PBRMaterialLibrary.make_volumetric_beam(
			Color(0.98, 0.72, 0.46, 0.045) if i == 0 else Color(0.24, 0.78, 0.96, 0.035),
			0.62,
			1.2
		)
		veil.material_override = hm
		_shaft_mats.append(hm)
		veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		veil.position = Vector3(0.0, 0.075 + float(i) * 0.045, -0.14 + float(i) * 0.24)
		veil.rotation = Vector3(1.18, 0.15 if i == 0 else -0.18, 0.0)
		_atmosphere_root.add_child(veil)

	_build_dust_motes()

func _build_dust_motes() -> void:
	_dust_mm = MultiMesh.new()
	_dust_mm.transform_format = MultiMesh.TRANSFORM_3D
	_dust_mm.use_colors = true
	_dust_mm.instance_count = MAX_DUST_MOTES
	_dust_mm.visible_instance_count = MAX_DUST_MOTES

	var mote_mesh := SphereMesh.new()
	mote_mesh.radius = 0.0018
	mote_mesh.height = 0.0036
	mote_mesh.radial_segments = 6
	mote_mesh.rings = 3
	_dust_mm.mesh = mote_mesh

	var mote_mat := StandardMaterial3D.new()
	mote_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mote_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mote_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mote_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mote_mat.vertex_color_use_as_albedo = true
	mote_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.72)

	_dust_mmi = MultiMeshInstance3D.new()
	_dust_mmi.name = "FloatingDustMotes"
	_dust_mmi.multimesh = _dust_mm
	_dust_mmi.material_override = mote_mat
	_dust_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_atmosphere_root.add_child(_dust_mmi)

	_mote_base_pos.resize(MAX_DUST_MOTES)
	_mote_phase.resize(MAX_DUST_MOTES)
	_mote_speed.resize(MAX_DUST_MOTES)
	_mote_scale.resize(MAX_DUST_MOTES)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261226
	for i in range(MAX_DUST_MOTES):
		var px := rng.randf_range(-0.46, 0.44)
		var py := rng.randf_range(0.015, 0.24)
		var pz := rng.randf_range(-0.38, 0.34)
		_mote_base_pos[i] = Vector3(px, py, pz)
		_mote_phase[i] = rng.randf_range(0.0, TAU)
		_mote_speed[i] = rng.randf_range(0.32, 0.95)
		_mote_scale[i] = rng.randf_range(0.55, 1.55)
		var is_warm := rng.randf() < 0.68
		var col := Color(1.0, 0.82, 0.52, 0.68) if is_warm else Color(0.28, 0.90, 1.0, 0.55)
		_dust_mm.set_instance_color(i, col)
		var basis := Basis.IDENTITY.scaled(Vector3.ONE * _mote_scale[i])
		_dust_mm.set_instance_transform(i, Transform3D(basis, _mote_base_pos[i]))

func bind_live_camera_feed(feed_id: int) -> void:
	if _env == null:
		return
	_env.background_mode = Environment.BG_CAMERA_FEED
	_env.background_camera_feed_id = feed_id
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

func set_external_camera_backdrop(active: bool) -> void:
	if _env == null:
		return
	if active:
		# Renders CanvasLayer -1 (ARKit YCbCr live camera) cleanly behind all 3D geometry.
		_env.background_mode = Environment.BG_CANVAS
		_env.background_canvas_max_layer = -1
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	else:
		_env.background_mode = Environment.BG_SKY

func apply_ar_light_estimate(ambient_intensity: float, color_temp_kelvin: float) -> void:
	if _env == null:
		return
	var norm_int := clampf(ambient_intensity / 1000.0, 0.35, 1.65)
	_env.ambient_light_energy = lerpf(0.38, 1.05, clampf((norm_int - 0.35) / 1.30, 0.0, 1.0))
	if _sun_light != null:
		var warmth := clampf((6500.0 - color_temp_kelvin) / 3000.0, -0.4, 0.8)
		var base_col := Color(1.0, 0.84, 0.60)
		if warmth > 0.0:
			base_col = base_col.lerp(Color(1.0, 0.72, 0.44), warmth * 0.5)
		else:
			base_col = base_col.lerp(Color(0.86, 0.94, 1.0), -warmth * 0.5)
		_sun_light.light_color = base_col
		_sun_light.light_energy = clampf(2.1 * norm_int, 1.0, 3.2)

func anchor_atmosphere_to(origin: Vector3) -> void:
	if _reflection_probe != null:
		_reflection_probe.global_position = origin + Vector3(0.0, 0.35, 0.0)
	if _atmosphere_root != null:
		_atmosphere_root.global_position = origin

func _process(delta: float) -> void:
	if _dust_mm == null or _dust_mm.visible_instance_count == 0:
		return
	_elapsed += delta
	var count := _dust_mm.visible_instance_count
	for i in range(count):
		var bp := _mote_base_pos[i]
		var ph := _mote_phase[i]
		var sp := _mote_speed[i]
		var t := _elapsed * sp + ph
		var pos := Vector3(
			bp.x + sin(t * 0.7) * 0.022,
			bp.y + sin(t * 1.1 + 1.4) * 0.014,
			bp.z + cos(t * 0.55) * 0.020
		)
		var pulse := _mote_scale[i] * (0.75 + 0.35 * sin(t * 2.1))
		var basis := Basis.IDENTITY.scaled(Vector3.ONE * pulse)
		_dust_mm.set_instance_transform(i, Transform3D(basis, pos))

func apply_quality_preset(preset_name: String, post_mat: ShaderMaterial) -> void:
	_active_preset = preset_name
	if _env == null:
		return

	if preset_name == "ULTRA":
		if _sun_light != null:
			_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			_sun_light.directional_shadow_max_distance = 3.2
			_sun_light.shadow_blur = 2.4
		_env.glow_enabled = true
		_env.glow_intensity = 0.58
		_env.glow_bloom = 0.14
		_env.adjustment_contrast = 1.12
		_env.adjustment_saturation = 1.15
		if _atmosphere_root != null:
			_atmosphere_root.visible = true
		for sm in _shaft_mats:
			sm.set_shader_parameter("intensity", 0.85)
		if _dust_mm != null:
			_dust_mm.visible_instance_count = MAX_DUST_MOTES
		if post_mat != null:
			post_mat.set_shader_parameter("effect_strength", 1.0)
			post_mat.set_shader_parameter("grade_strength", 0.55)
			post_mat.set_shader_parameter("ca_strength", 0.0005)
			post_mat.set_shader_parameter("grain_strength", 0.014)
			post_mat.set_shader_parameter("vignette_strength", 0.16)
	elif preset_name == "BALANCED":
		if _sun_light != null:
			_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			_sun_light.directional_shadow_max_distance = 2.0
			_sun_light.shadow_blur = 1.6
		_env.glow_enabled = true
		_env.glow_intensity = 0.36
		_env.glow_bloom = 0.08
		_env.adjustment_contrast = 1.08
		_env.adjustment_saturation = 1.08
		if _atmosphere_root != null:
			_atmosphere_root.visible = true
		for sm in _shaft_mats:
			sm.set_shader_parameter("intensity", 0.45)
		if _dust_mm != null:
			_dust_mm.visible_instance_count = 60
		if post_mat != null:
			post_mat.set_shader_parameter("effect_strength", 0.72)
			post_mat.set_shader_parameter("grade_strength", 0.56)
			post_mat.set_shader_parameter("ca_strength", 0.0014)
			post_mat.set_shader_parameter("grain_strength", 0.020)
			post_mat.set_shader_parameter("vignette_strength", 0.16)
	else:
		# RAW AR: preserves real camera tone with PBR lighting/shadows and no cinematic post-FX.
		if _sun_light != null:
			_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			_sun_light.directional_shadow_max_distance = 2.2
			_sun_light.shadow_blur = 1.8
		_env.glow_enabled = false
		_env.adjustment_contrast = 1.0
		_env.adjustment_saturation = 1.0
		if _atmosphere_root != null:
			_atmosphere_root.visible = false
		if _dust_mm != null:
			_dust_mm.visible_instance_count = 0
		if post_mat != null:
			post_mat.set_shader_parameter("effect_strength", 0.0)

func get_active_preset() -> String:
	return _active_preset

func cycle_next_preset(post_mat: ShaderMaterial) -> String:
	var idx := QUALITY_PRESETS.find(_active_preset)
	var next: String = QUALITY_PRESETS[(idx + 1) % QUALITY_PRESETS.size()]
	apply_quality_preset(next, post_mat)
	return next
