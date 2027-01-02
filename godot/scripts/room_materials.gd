extends RefCounted

var cache := {}

func finish(kind: String, tint: Color, scale: float, photo := "") -> StandardMaterial3D:
	var key := [kind,tint,scale,photo]
	if cache.has(key): return cache[key]
	var mat := StandardMaterial3D.new()
	cache[key] = mat
	var base := "res://data/room/"+kind
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if kind.begins_with("volume"):
		mat.set_meta("spine",true)
		mat.albedo_texture = load(base+".png")
		mat.normal_texture = preload("res://data/room/linen_normal.png")
		mat.normal_enabled = true
		mat.normal_scale = 0.23
		mat.roughness = 0.56
		return mat
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE/scale
	if kind in ["rose","lagoon"]:
		mat.albedo_texture = load(base+".png")
		mat.normal_enabled = true
		mat.normal_texture = preload("res://data/room/linen_normal.png")
		mat.normal_scale = 0.1
		mat.roughness = 0.86
		return mat
	mat.albedo_color = tint
	mat.albedo_texture = load(base+".png")
	mat.normal_enabled = true
	mat.normal_texture = load(base+"_normal.png")
	mat.normal_scale = 0.84
	mat.roughness_texture = load(base+"_rough.png")
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.roughness = 1.0
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	if not photo.is_empty() and photo.length()<=65536:
		var image := Image.new()
		if image.load_jpg_from_buffer(Marshalls.base64_to_raw(photo))==OK and image.get_size()==Vector2i(256,256):
			image.generate_mipmaps()
			mat.albedo_color = Color.WHITE
			mat.albedo_texture = ImageTexture.create_from_image(image)
			# Estimate fine relief from the captured patch, ignoring broad lighting.
			image.clear_mipmaps()
			image.convert(Image.FORMAT_L8)
			image.bump_map_to_normal_map(1.7)
			image.generate_mipmaps()
			mat.normal_texture = ImageTexture.create_from_image(image)
	return mat
