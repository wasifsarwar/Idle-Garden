shader_type spatial;
render_mode unshaded, cull_back;
varying vec2 island_pos;

void vertex() {
	island_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = island_pos;
	float depth = smoothstep(0.8, 10.0, length(p));
	vec3 color = mix(vec3(0.67, 0.89, 0.92), vec3(0.57, 0.82, 0.88), depth);
	vec2 patch = floor(p / 1.8);
	float seed = fract(sin(dot(patch, vec2(13.17, 45.81))) * 3241.13);
	vec2 wave = fract(p / 1.8) - vec2(0.32 + 0.34 * seed, 0.30 + 0.4 * seed);
	wave.y += 0.018 * sin(TIME * 0.65 + 9.0 * seed + wave.x * 11.0);
	float glint = 1.0 - smoothstep(0.6, 1.0, length(wave * vec2(7.0, 92.0)));
	color += vec3(0.065) * glint * smoothstep(0.25, 0.8, seed);
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(color, vec3(2.2));
}
