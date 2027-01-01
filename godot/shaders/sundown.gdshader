shader_type sky;
uniform sampler2D weather : filter_linear, repeat_enable;
uniform float evening : hint_range(0.,1.) = 0.;

void sky() {
	float elevation = max(EYEDIR.y, 0.);
	vec3 sun = normalize(vec3(0.39,0.82,0.43));
	float facing = max(dot(EYEDIR,sun),0.);
	vec3 horizon = mix(vec3(0.88,0.9,0.89),vec3(0.83,0.41,0.24),evening);
	vec3 zenith = mix(vec3(0.08,0.30,0.67),vec3(0.026,0.057,0.16),evening);
	vec3 air = mix(horizon,zenith,smoothstep(0.,0.76,sqrt(elevation)));
	vec2 uv = EYEDIR.xz / (0.15+elevation) * vec2(0.22,0.49);
	float cloud = texture(weather,uv).b*0.72 + texture(weather,uv*2.7).g*0.28;
	float vapor = smoothstep(0.48,0.72,cloud)*smoothstep(0.02,0.28,elevation);
	air = mix(air,horizon,0.46*vapor);
	air += vec3(1.,0.93,0.79)*(0.33*pow(facing,14.)+2.7*smoothstep(0.9996,0.99991,facing))*(1.-evening);
	COLOR = mix(vec3(0.38,0.39,0.35),air,smoothstep(-0.15,0.,EYEDIR.y));
}
