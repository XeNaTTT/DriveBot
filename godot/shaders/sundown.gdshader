shader_type sky;
void sky() {
	float y = max(EYEDIR.y,0.0);
	vec3 sky_color = mix(vec3(1.,0.43,0.16), vec3(0.99,0.13,0.3),smoothstep(0.,0.23,y));
	sky_color = mix(sky_color,vec3(0.16,0.036,0.37),smoothstep(0.17,0.53,y));
	sky_color = mix(sky_color,vec3(0.022,0.07,0.24),smoothstep(0.4,0.96,y));
	vec3 sun = normalize(vec3(0.105,0.13,1.));
	float d = distance(EYEDIR,sun);
	float stripe = smoothstep(0.0,0.14,fract(y*44.0)) + smoothstep(0.11,0.15,y);
	sky_color += vec3(0.75,0.29,0.04)*exp(-d*7.);
	sky_color = mix(sky_color, vec3(2.6,1.85,0.5), (1.-smoothstep(0.127,0.13,d))*min(1.,stripe));
	COLOR = mix(vec3(0.15,0.035,0.17),sky_color,smoothstep(-0.15,0.,EYEDIR.y));
}
