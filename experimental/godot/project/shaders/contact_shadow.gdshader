shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// Crisp contact shadow grounding decal for vehicles, chairs, cables, buildings, and props.
uniform vec4 shadow_color : source_color = vec4(0.02, 0.025, 0.045, 0.78);
uniform float corner_roundness : hint_range(0.05, 1.0) = 0.45;
uniform float tightness : hint_range(0.5, 4.0) = 2.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = clamp(corner_roundness, 0.05, 1.0);
	vec2 b = vec2(1.0 - r);
	vec2 q = abs(p) - b;
	float sd = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
	float core = 1.0 - smoothstep(-0.35, 0.0, sd);
	float penumbra = pow(clamp(1.0 - smoothstep(-0.65, 0.02, sd), 0.0, 1.0), tightness);
	float falloff = clamp(core * 0.65 + penumbra * 0.55, 0.0, 1.0);
	ALBEDO = shadow_color.rgb;
	ALPHA = shadow_color.a * falloff;
}
