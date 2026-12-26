shader_type canvas_item;

// Converts ARKit CVPixelBuffer bi-planar YCbCr (BT.601 video range) to RGB live camera feed.
uniform sampler2D y_texture : filter_linear, repeat_disable;
uniform sampler2D cbcr_texture : filter_linear, repeat_disable;
uniform mat3 color_matrix = mat3(
	vec3(1.164383,  1.164383, 1.164383),
	vec3(0.0,      -0.391762, 2.017232),
	vec3(1.596027, -0.812968, 0.0)
);
uniform bool has_live_feed = false;
uniform float ar_contrast : hint_range(0.9, 1.2) = 1.04;

void fragment() {
	if (!has_live_feed) {
		// Clean dark studio golden-hour/teal gradient when no live camera feed is active (never fake footage).
		float horizon = smoothstep(0.0, 1.0, 1.0 - UV.y);
		vec3 deep_teal = vec3(0.03, 0.07, 0.11);
		vec3 warm_amber = vec3(0.22, 0.12, 0.07);
		float glow = smoothstep(0.85, 0.10, length((UV - vec2(0.22, 0.42)) * vec2(1.0, 1.35)));
		vec3 bg = mix(deep_teal * 0.72, deep_teal * 1.15, horizon);
		bg = mix(bg, warm_amber, glow * 0.65);
		COLOR = vec4(bg, 1.0);
	} else {
		float y = texture(y_texture, UV).r - (16.0 / 255.0);
		vec2 cbcr = texture(cbcr_texture, UV).rg - vec2(0.5, 0.5);
		vec3 rgb = clamp(color_matrix * vec3(y, cbcr.x, cbcr.y), 0.0, 1.0);
		rgb = clamp((rgb - vec3(0.5)) * ar_contrast + vec3(0.5), 0.0, 1.0);
		COLOR = vec4(rgb, 1.0);
	}
}
