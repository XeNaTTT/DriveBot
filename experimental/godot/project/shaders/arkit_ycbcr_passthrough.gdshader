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

void fragment() {
	if (!has_live_feed) {
		COLOR = vec4(0.04, 0.06, 0.09, 1.0);
	} else {
		float y = texture(y_texture, UV).r - (16.0 / 255.0);
		vec2 cbcr = texture(cbcr_texture, UV).rg - vec2(0.5, 0.5);
		vec3 rgb = clamp(color_matrix * vec3(y, cbcr.x, cbcr.y), 0.0, 1.0);
		COLOR = vec4(rgb, 1.0);
	}
}
