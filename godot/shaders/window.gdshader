shader_type spatial;
render_mode unshaded, fog_disabled;
varying vec3 world;
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}
void fragment() {
	vec2 p = (world.zy/30. - vec2(0.,0.72))/1.58;
	vec3 color = mix(vec3(1.,.51,.13),vec3(.86,.06,.24),smoothstep(.15,.82,p.y));
	color = mix(color, vec3(.2,.07,.39),smoothstep(.69,1.,p.y));
	float disc = 1.-smoothstep(.165,.17,length(p-vec2(.22,.55)));
	color = mix(color,vec3(1.,.88,.41),disc*step(.14,fract(p.y*35.)));
	float block = floor(p.x*19.);
	float top = .21+.2*fract(sin(block*23.)*935.);
	if(p.y<top) {
		color = vec3(.043,.047,.155);
		if(fract(p.x*19.)<.75 && fract(p.y*53.)<.19) color = vec3(1.,.45,.19);
	}
	if(p.y<.153) color = mix(vec3(.016,.34,.41),vec3(.27,.78,.62),step(.88,fract(64.*p.y)));
	ALBEDO = color;
}
