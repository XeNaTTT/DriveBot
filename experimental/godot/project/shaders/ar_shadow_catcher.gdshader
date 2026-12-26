shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadow_to_opacity, ambient_light_disabled;

// Native Godot 4 Mobile/Metal AR shadow catcher.
// Lit areas become transparent over the live camera feed; shadowed areas gain alpha.
// Placed on render layer 2 so only SunLight drives the shadow mask.

uniform vec4 shadow_tint : source_color = vec4(0.04, 0.05, 0.10, 0.68);
uniform float edge_softness : hint_range(0.05, 0.5) = 0.25;

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float max_axis = max(abs(centered.x), abs(centered.y)) * 2.0;
	float edge = 1.0 - smoothstep(1.0 - edge_softness, 1.0, max_axis);
	ALBEDO = shadow_tint.rgb;
	ALPHA = shadow_tint.a * edge;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}
