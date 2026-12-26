class_name PBRMaterialLibrary
extends RefCounted

## Shared procedural PBR material & contact-shadow factory for Godot 4.6 Mobile/Metal AR.
## Caches shaders and reusable materials to avoid redundant allocations and state churn.

const SHADER_PBR_PATH := "res://shaders/pbr_weathered_surface.gdshader"
const SHADER_SHADOW_CATCHER_PATH := "res://shaders/ar_shadow_catcher.gdshader"
const SHADER_CONTACT_SHADOW_PATH := "res://shaders/contact_shadow.gdshader"
const SHADER_VOLUMETRIC_PATH := "res://shaders/volumetric_shaft.gdshader"
const SHADER_OCCLUSION_PATH := "res://shaders/ar_depth_occlusion.gdshader"

static var _shader_cache: Dictionary = {}
static var _material_cache: Dictionary = {}

static func _get_shader(path: String) -> Shader:
	if _shader_cache.has(path):
		return _shader_cache[path] as Shader
	var s := load(path) as Shader
	if s != null:
		_shader_cache[path] = s
	return s

static func _make_weathered(
	style: int,
	base_color: Color,
	secondary_color: Color,
	bare_metal_color: Color,
	grime_color: Color,
	dust_color: Color,
	uv_scale: Vector2,
	world_scale: float,
	metallic: float,
	roughness: float,
	clearcoat: float,
	normal_strength: float,
	scratches: float,
	grime: float,
	oil: float,
	chip: float,
	dust: float
) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _get_shader(SHADER_PBR_PATH)
	mat.set_shader_parameter("material_style", style)
	mat.set_shader_parameter("base_color", base_color)
	mat.set_shader_parameter("secondary_color", secondary_color)
	mat.set_shader_parameter("bare_metal_color", bare_metal_color)
	mat.set_shader_parameter("grime_color", grime_color)
	mat.set_shader_parameter("dust_color", dust_color)
	mat.set_shader_parameter("uv_scale", uv_scale)
	mat.set_shader_parameter("world_scale", world_scale)
	mat.set_shader_parameter("base_metallic", metallic)
	mat.set_shader_parameter("base_roughness", roughness)
	mat.set_shader_parameter("clearcoat_amount", clearcoat)
	mat.set_shader_parameter("normal_strength", normal_strength)
	mat.set_shader_parameter("scratch_intensity", scratches)
	mat.set_shader_parameter("grime_intensity", grime)
	mat.set_shader_parameter("oil_smudge_intensity", oil)
	mat.set_shader_parameter("chip_intensity", chip)
	mat.set_shader_parameter("dust_intensity", dust)
	return mat

static func make_car_paint(color: Color, chip: float = 0.42, grime: float = 0.48, oil: float = 0.35) -> ShaderMaterial:
	var key := "car_%s_%.2f_%.2f_%.2f" % [color.to_html(false), chip, grime, oil]
	if _material_cache.has(key):
		return _material_cache[key] as ShaderMaterial
	var mat := _make_weathered(
		0,
		color,
		color.darkened(0.28),
		Color(0.74, 0.76, 0.79),
		Color(0.16, 0.11, 0.08),
		Color(0.54, 0.44, 0.34),
		Vector2(2.4, 2.4),
		58.0,
		0.56,
		0.24,
		0.88,
		2.8,
		0.58,
		grime,
		oil,
		chip,
		0.36
	)
	_material_cache[key] = mat
	return mat

static func make_bolted_steel(tint: Color = Color(0.32, 0.36, 0.40), dust: float = 0.45) -> ShaderMaterial:
	var key := "steel_%s_%.2f" % [tint.to_html(false), dust]
	if _material_cache.has(key):
		return _material_cache[key] as ShaderMaterial
	var mat := _make_weathered(
		1,
		tint,
		tint.darkened(0.35),
		Color(0.76, 0.78, 0.80),
		Color(0.15, 0.11, 0.08),
		Color(0.52, 0.42, 0.32),
		Vector2(2.6, 2.6),
		64.0,
		0.82,
		0.38,
		0.08,
		4.2,
		0.66,
		0.56,
		0.40,
		0.52,
		dust
	)
	_material_cache[key] = mat
	return mat

static func make_grated_floor(tint: Color = Color(0.20, 0.23, 0.26)) -> ShaderMaterial:
	var key := "grate_%s" % tint.to_html(false)
	if _material_cache.has(key):
		return _material_cache[key] as ShaderMaterial
	var mat := _make_weathered(
		2,
		tint,
		Color(0.06, 0.065, 0.075),
		Color(0.68, 0.70, 0.72),
		Color(0.13, 0.09, 0.06),
		Color(0.50, 0.39, 0.28),
		Vector2(3.6, 3.6),
		54.0,
		0.78,
		0.36,
		0.0,
		5.4,
		0.62,
		0.64,
		0.58,
		0.42,
		0.68
	)
	_material_cache[key] = mat
	return mat

static func make_quilted_padding(tint: Color = Color(0.76, 0.72, 0.65)) -> ShaderMaterial:
	var key := "quilt_%s" % tint.to_html(false)
	if _material_cache.has(key):
		return _material_cache[key] as ShaderMaterial
	var mat := _make_weathered(
		3,
		tint,
		tint.darkened(0.24),
		tint.lightened(0.10),
		Color(0.26, 0.20, 0.16),
		Color(0.58, 0.50, 0.42),
		Vector2(3.2, 3.2),
		72.0,
		0.04,
		0.74,
		0.0,
		5.2,
		0.18,
		0.36,
		0.16,
		0.08,
		0.38
	)
	_material_cache[key] = mat
	return mat

static func make_stitched_leather(tint: Color = Color(0.20, 0.12, 0.08)) -> ShaderMaterial:
	var key := "leather_%s" % tint.to_html(false)
	if _material_cache.has(key):
		return _material_cache[key] as ShaderMaterial
	var mat := _make_weathered(
		3,
		tint,
		tint.darkened(0.32),
		tint.lightened(0.16),
		Color(0.08, 0.05, 0.04),
		Color(0.42, 0.34, 0.26),
		Vector2(4.2, 4.2),
		92.0,
		0.08,
		0.42,
		0.18,
		4.8,
		0.28,
		0.32,
		0.26,
		0.12,
		0.24
	)
	_material_cache[key] = mat
	return mat

static func make_braided_cable(tint: Color = Color(0.11, 0.12, 0.14)) -> ShaderMaterial:
	var key := "cable_%s" % tint.to_html(false)
	if _material_cache.has(key):
		return _material_cache[key] as ShaderMaterial
	var mat := _make_weathered(
		4,
		tint,
		tint.lightened(0.14),
		Color(0.32, 0.34, 0.36),
		Color(0.10, 0.08, 0.06),
		Color(0.46, 0.38, 0.30),
		Vector2(4.8, 2.2),
		88.0,
		0.18,
		0.56,
		0.0,
		5.0,
		0.24,
		0.40,
		0.34,
		0.10,
		0.46
	)
	_material_cache[key] = mat
	return mat

static func make_tire_rubber() -> ShaderMaterial:
	const KEY := "tire_rubber_default"
	if _material_cache.has(KEY):
		return _material_cache[KEY] as ShaderMaterial
	var mat := _make_weathered(
		4,
		Color(0.08, 0.085, 0.095),
		Color(0.14, 0.14, 0.15),
		Color(0.28, 0.26, 0.24),
		Color(0.12, 0.09, 0.06),
		Color(0.48, 0.39, 0.30),
		Vector2(6.0, 2.0),
		120.0,
		0.05,
		0.84,
		0.0,
		4.6,
		0.20,
		0.48,
		0.22,
		0.08,
		0.52
	)
	_material_cache[KEY] = mat
	return mat

static func make_weathered_concrete(tint: Color, grime: float = 0.55) -> ShaderMaterial:
	var key := "concrete_%s_%.2f" % [tint.to_html(false), grime]
	if _material_cache.has(key):
		return _material_cache[key] as ShaderMaterial
	var mat := _make_weathered(
		5,
		tint,
		tint.darkened(0.22),
		tint.lightened(0.10),
		Color(0.22, 0.17, 0.13),
		Color(0.56, 0.47, 0.37),
		Vector2(2.2, 2.2),
		46.0,
		0.05,
		0.82,
		0.0,
		3.8,
		0.32,
		grime,
		0.18,
		0.36,
		0.50
	)
	_material_cache[key] = mat
	return mat

static func make_tinted_glass(tint: Color = Color(0.06, 0.12, 0.18, 0.78)) -> StandardMaterial3D:
	var key := "glass_%s" % tint.to_html(true)
	if _material_cache.has(key):
		return _material_cache[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.metallic = 0.25
	mat.roughness = 0.06
	mat.metallic_specular = 0.95
	mat.clearcoat_enabled = true
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.04
	_material_cache[key] = mat
	return mat

static func make_emissive(color: Color, energy: float = 3.2, cached: bool = true) -> StandardMaterial3D:
	if cached:
		var key := "emissive_%s_%.2f" % [color.to_html(false), energy]
		if _material_cache.has(key):
			return _material_cache[key] as StandardMaterial3D
		var mat_c := _build_emissive(color, energy)
		_material_cache[key] = mat_c
		return mat_c
	return _build_emissive(color, energy)

static func _build_emissive(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.18
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat

static func make_volumetric_beam(color: Color, intensity: float = 0.85, edge_power: float = 1.8) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _get_shader(SHADER_VOLUMETRIC_PATH)
	mat.set_shader_parameter("beam_color", color)
	mat.set_shader_parameter("intensity", intensity)
	mat.set_shader_parameter("edge_power", edge_power)
	mat.render_priority = 2
	return mat

static func make_contact_shadow(opacity: float = 0.78, roundness: float = 0.45, tightness: float = 2.0) -> ShaderMaterial:
	var key := "cshadow_%.2f_%.2f_%.2f" % [opacity, roundness, tightness]
	if _material_cache.has(key):
		return _material_cache[key] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = _get_shader(SHADER_CONTACT_SHADOW_PATH)
	mat.set_shader_parameter("shadow_color", Color(0.02, 0.025, 0.045, opacity))
	mat.set_shader_parameter("corner_roundness", roundness)
	mat.set_shader_parameter("tightness", tightness)
	mat.render_priority = 1
	_material_cache[key] = mat
	return mat

static func make_ar_shadow_catcher() -> ShaderMaterial:
	const KEY := "ar_shadow_catcher_default"
	if _material_cache.has(KEY):
		return _material_cache[KEY] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = _get_shader(SHADER_SHADOW_CATCHER_PATH)
	mat.set_shader_parameter("shadow_tint", Color(0.04, 0.05, 0.10, 0.68))
	mat.set_shader_parameter("edge_softness", 0.25)
	_material_cache[KEY] = mat
	return mat

static func make_ar_depth_occlusion() -> ShaderMaterial:
	const KEY := "ar_depth_occlusion_default"
	if _material_cache.has(KEY):
		return _material_cache[KEY] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = _get_shader(SHADER_OCCLUSION_PATH)
	mat.set_shader_parameter("has_live_feed", false)
	_material_cache[KEY] = mat
	return mat

static func update_occlusion_camera(y_tex: Texture2D, cbcr_tex: Texture2D, uv_row0: Vector4, uv_row1: Vector4) -> void:
	var mat := make_ar_depth_occlusion()
	if y_tex != null and cbcr_tex != null:
		mat.set_shader_parameter("y_texture", y_tex)
		mat.set_shader_parameter("cbcr_texture", cbcr_tex)
		mat.set_shader_parameter("uv_row0", uv_row0)
		mat.set_shader_parameter("uv_row1", uv_row1)
		mat.set_shader_parameter("has_live_feed", true)
	else:
		mat.set_shader_parameter("has_live_feed", false)

static func create_contact_shadow_quad(
	size: Vector2,
	opacity: float = 0.78,
	roundness: float = 0.45,
	y_offset: float = 0.0004
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = make_contact_shadow(opacity, roundness)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, y_offset, 0.0)
	mi.layers = 1
	return mi
