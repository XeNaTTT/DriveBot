extends Node
# Layer 20 contains the receiving surface and camera-only atmosphere.
const SURFACE := preload("res://data/miami_surface.png")
const NORMAL := preload("res://data/miami_normal.png")
const FLOOR_LAYER := 1 << 19
var road := ShaderMaterial.new()
var reflection: SubViewport
var lens: Camera3D
var player: Node3D
var camera: Camera3D
var mist := ShaderMaterial.new()
var frame := 0
var slow_frames := 0
var cooldown := 0.0

static func texture_finish(mat: StandardMaterial3D, wood := false) -> void:
	mat.normal_enabled = true
	mat.normal_texture = NORMAL
	mat.normal_scale = 0.13
	mat.roughness_texture = SURFACE
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.ao_enabled = true
	mat.ao_texture = SURFACE
	mat.ao_light_affect = 0.45
	mat.uv1_scale = Vector3(1,6,1) if wood else Vector3.ONE*2
	mat.clearcoat_enabled = wood
	mat.clearcoat = 0.32

func setup(env: Environment, sun: DirectionalLight3D, indoor: bool) -> void:
	sun.shadow_blur = 1.65
	sun.directional_shadow_blend_splits = true
	sun.shadow_normal_bias = 1.1
	atmosphere(env,indoor)
	if indoor: return
	var sunset := ShaderMaterial.new()
	sunset.shader = preload("res://shaders/sundown.gdshader")
	sunset.set_shader_parameter("weather",SURFACE)
	env.sky.sky_material = sunset
	env.fog_sky_affect = 0.04
	env.ambient_light_color = Color("d5e6f4")
	env.ambient_light_energy = 0.51
	env.tonemap_exposure = 0.91
	sun.rotation_degrees = Vector3(-55,42,0)
	sun.light_color = Color("fff0d6")
	sun.light_energy = 0.87
	road.shader = preload("res://shaders/avenue.gdshader")
	road.set_shader_parameter("finish",SURFACE)
	road.set_shader_parameter("bumps",NORMAL)

func atmosphere(env: Environment, indoor: bool) -> void:
	if DisplayServer.get_name()=="headless": return
	var advanced := RenderingServer.get_current_rendering_method()=="forward_plus"
	if advanced:
		env.ssao_enabled = true
		env.volumetric_fog_enabled = not indoor
		env.volumetric_fog_density = 0.008
		env.volumetric_fog_albedo = Color("c4d6e0")
	var veil := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	veil.mesh = quad
	veil.layers = FLOOR_LAYER
	veil.ignore_occlusion_culling = true
	veil.extra_cull_margin = 16384
	veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mist.shader = preload("res://shaders/haze.gdshader")
	mist.set_shader_parameter("clouds",SURFACE)
	mist.set_shader_parameter("hazy",not indoor and not advanced)
	mist.set_shader_parameter("indoor",indoor)
	veil.material_override = mist
	add_child(veil)

func follow(view: Camera3D, car: Node3D) -> void:
	if DisplayServer.get_name()=="headless": return
	camera = view
	player = car
	if not road.shader: return
	reflection = SubViewport.new()
	reflection.render_target_update_mode = SubViewport.UPDATE_DISABLED
	reflection.positional_shadow_atlas_size = 0
	add_child(reflection)
	lens = Camera3D.new()
	lens.cull_mask &= ~FLOOR_LAYER
	lens.far = 105
	reflection.add_child(lens)
	road.set_shader_parameter("mirror",reflection.get_texture())

func _process(delta: float) -> void:
	if not player: return
	if not reflection:
		mist.set_shader_parameter("car",player.global_transform.affine_inverse())
		return
	var axis := player.global_basis.z
	road.set_shader_parameter("forward",Vector2(axis.x,axis.z))
	road.set_shader_parameter("vehicle",player.global_position)
	frame += 1
	# Drop the extra pass under sustained GPU pressure.
	slow_frames = clampi(slow_frames + (2 if delta>0.042 else -1),0,15)
	if slow_frames>=12:
		cooldown = 3.0
	if cooldown>0:
		cooldown -= delta
		road.set_shader_parameter("reflecting",false)
		return
	if frame%3!=1: return
	var size := camera.get_viewport().get_visible_rect().size
	reflection.size = Vector2i(320,maxi(1,roundi(320*size.y/size.x)))
	var pose := camera.global_transform
	pose.origin.y *= -1
	pose.basis = Basis.FLIP_Y * pose.basis * Basis.FLIP_Y
	lens.global_transform = pose
	lens.fov = camera.fov
	reflection.render_target_update_mode = SubViewport.UPDATE_ONCE
	road.set_shader_parameter("reflecting",true)
