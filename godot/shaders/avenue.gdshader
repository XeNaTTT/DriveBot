shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D finish : filter_linear_mipmap, repeat_enable;
uniform sampler2D bumps : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D mirror : source_color, filter_linear, repeat_disable;
uniform bool reflecting = false;
uniform vec3 vehicle;
uniform vec2 forward;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world.xz * 0.095;
	vec3 grain = texture(finish, uv).rgb;
	vec3 n = texture(bumps, uv).rgb;
	float wet = 1.0 - smoothstep(0.18, 0.53, grain.b);
	vec2 offset = world.xz - vehicle.xz;
	vec2 local = vec2(dot(offset, forward.yx * vec2(-1.,1.)), dot(offset, forward));
	float contact = (1.0 - smoothstep(0.55,1.3,length(local/vec2(1.75,3.35)))) * (1.0-smoothstep(1.4,4.,vehicle.y));
	ALBEDO = mix(vec3(0.075,0.081,0.085),vec3(0.24,0.235,0.22),grain.g) * (1.0-0.64*contact);
	AO = grain.r * (1.0-0.8*contact);
	AO_LIGHT_AFFECT = 0.48;
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = mix(0.26,0.05,wet);
	ROUGHNESS = 0.56 + 0.36*grain.g;
	if (reflecting) {
		vec2 sample_uv = vec2(SCREEN_UV.x,1.0-SCREEN_UV.y) + (n.xy-0.5)*vec2(0.009,0.035);
		float grazing = pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),2.0);
		EMISSION = texture(mirror,sample_uv).rgb * (0.01+0.12*wet) * (0.25+grazing) * (1.0-contact);
	}
}
