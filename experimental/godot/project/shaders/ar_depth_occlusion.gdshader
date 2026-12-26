shader_type spatial;
render_mode depth_draw_opaque, cull_back, unshaded;

// LiDAR depth occlusion shader for ARMeshAnchor geometry.
// Discards flat floor/table surfaces so grounded virtual cars & buildings never z-fight,
// while vertical walls/sofas/furniture legs occlude virtual objects in hardware Early-Z
// and paint the matching live ARKit camera pixel directly onto the occluded silhouette.

uniform sampler2D y_texture : filter_linear, repeat_disable;
uniform sampler2D cbcr_texture : filter_linear, repeat_disable;
uniform mat3 color_matrix = mat3(
	vec3(1.164383,  1.164383, 1.164383),
	vec3(0.0,      -0.391762, 2.017232),
	vec3(1.596027, -0.812968, 0.0)
);
uniform vec4 uv_row0 = vec4(1.0, 0.0, 0.0, 0.0);
uniform vec4 uv_row1 = vec4(0.0, 1.0, 0.0, 0.0);
uniform bool has_live_feed = false;

varying vec3 v_world_normal;

void vertex() {
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	if (abs(v_world_normal.y) > 0.82) {
		discard;
	}
	if (!has_live_feed) {
		discard;
	}
	vec2 cam_uv = vec2(
		dot(vec3(SCREEN_UV, 1.0), uv_row0.xyz),
		dot(vec3(SCREEN_UV, 1.0), uv_row1.xyz)
	);
	cam_uv = clamp(cam_uv, vec2(0.001), vec2(0.999));
	float y = texture(y_texture, cam_uv).r - (16.0 / 255.0);
	vec2 cbcr = texture(cbcr_texture, cam_uv).rg - vec2(0.5, 0.5);
	ALBEDO = clamp(color_matrix * vec3(y, cbcr.x, cbcr.y), 0.0, 1.0);
}
