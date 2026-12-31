shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, depth_test_disabled, cull_disabled;
uniform sampler2D depth_map : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D clouds : filter_linear, repeat_enable;

uniform bool hazy;
uniform bool indoor;
uniform mat4 car;

void vertex() {
	POSITION = vec4(VERTEX.xy,1.,1.);
}

void fragment() {
	float z = texture(depth_map,SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV*2.-1.,mix(CLIP_SPACE_FAR,1.,z));
	vec4 end = INV_PROJECTION_MATRIX * vec4(ndc,1.);
	vec3 ray = mat3(INV_VIEW_MATRIX) * (end.xyz/end.w);
	float span = min(115.,length(ray));
	float fog = 0.;
	ALBEDO = vec3(.025,.008,.055);
	if (hazy) {
		vec3 step_ray = normalize(ray)*span/6.;
		float density = 0.;
		for (int i=0;i<6;i++) {
			vec3 p = CAMERA_POSITION_WORLD + step_ray*(float(i)+0.5);
			float haze = texture(clouds,(p.xz+p.y*vec2(0.6,-0.4))*0.006+TIME*0.001).b;
			density += exp(-max(p.y,0.)*0.125)*haze;
		}
		float shafts = pow(max(dot(normalize(ray),normalize(vec3(0.105,0.13,1.))),0.),14.);
		ALBEDO = mix(vec3(0.91,0.27,0.41),vec3(1.,0.63,0.24),shafts);
		fog = 1.-exp(-density*span*0.00092);
	}
	// Ink only the farther side of a depth break, preserving distant thin lines.
	vec2 pixel = 1.15 / VIEWPORT_SIZE;
	float near_z = max(max(texture(depth_map,SCREEN_UV+vec2(pixel.x,0.)).r,
		texture(depth_map,SCREEN_UV-vec2(pixel.x,0.)).r),
		max(texture(depth_map,SCREEN_UV+vec2(0.,pixel.y)).r,
		texture(depth_map,SCREEN_UV-vec2(0.,pixel.y)).r));
	float line = smoothstep(0.08,0.3,(near_z-z)/max(near_z,0.0001));
	vec2 print_grid = fract(mat2(vec2(.8,.6),vec2(-.6,.8))*FRAGCOORD.xy/4.)-.5;
	float dots = 1.-smoothstep(.1,.32,length(print_grid));
	float ink = 0.73*line + 0.085*dots*smoothstep(12.,60.,span);
	if (indoor) {
		vec3 pos = CAMERA_POSITION_WORLD + ray;
		vec3 local = (car*vec4(pos,1.)).xyz;
		float contact = 1.-smoothstep(.5,1.25,length(local.xz/vec2(1.95,3.55)));
		ink = max(ink,0.64*contact*(1.-smoothstep(.08,.33,abs(pos.y)))*(1.-smoothstep(1.7,4.,abs(local.y))));
	}
	ALPHA = ink + fog*(1.-ink);
	ALBEDO = mix(ALBEDO,vec3(.025,.008,.055),ink/max(ALPHA,0.0001));
}
