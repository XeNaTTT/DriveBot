shader_type canvas_item;

// Converts ARKit CVPixelBuffer bi-planar YCbCr (BT.601 video range) to RGB live camera feed,
// applying ARKit's inverted displayTransform UV matrix for exact Landscape Left/Right crop.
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
uniform float ar_contrast : hint_range(0.9, 1.2) = 1.02;

void fragment() {
	if (!has_live_feed) {
		float horizon = smoothstep(0.0, 1.0, 1.0 - UV.y);
		vec3 deep_teal = vec3(0.04, 0.08, 0.13);
		vec3 warm_amber = vec3(0.24, 0.14, 0.08);
		float glow = smoothstep(0.85, 0.10, length((UV - vec2(0.22, 0.42)) * vec2(1.0, 1.35)));
		vec3 bg = mix(deep_teal * 0.72, deep_teal * 1.15, horizon);
		bg = mix(bg, warm_amber, glow * 0.55);
		COLOR = vec4(bg, 1.0);
	} else {
		vec2 cam_uv = vec2(
			dot(vec3(UV, 1.0), uv_row0.xyz),
			dot(vec3(UV, 1.0), uv_row1.xyz)
		);
		cam_uv = clamp(cam_uv, vec2(0.001), vec2(0.999));
		float y = texture(y_texture, cam_uv).r - (16.0 / 255.0);
		vec2 cbcr = texture(cbcr_texture, cam_uv).rg - vec2(0.5, 0.5);
		vec3 rgb = clamp(color_matrix * vec3(y, cbcr.x, cbcr.y), 0.0, 1.0);
		rgb = clamp((rgb - vec3(0.5)) * ar_contrast + vec3(0.5), 0.0, 1.0);
		COLOR = vec4(rgb, 1.0);
	}
}
