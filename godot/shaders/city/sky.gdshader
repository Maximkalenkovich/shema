shader_type sky;
// Небо по часам: цвета задаёт CitySky, ночью звёзды, луна и зарево города над горизонтом.

uniform vec3 top_color : source_color = vec3(0.2, 0.4, 0.8);
uniform vec3 horizon_color : source_color = vec3(0.7, 0.8, 0.9);
uniform vec3 sun_color : source_color = vec3(1.0, 0.8, 0.6);
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_direction = vec3(0.3, 0.6, -0.7);
uniform float night = 0.0;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	float h = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 color = mix(horizon_color, top_color, pow(h, 0.45));
	float sun = max(dot(EYEDIR, sun_direction), 0.0);
	color += sun_color * (pow(sun, 12.0) * 0.35 + smoothstep(0.9993, 0.9997, sun) * 12.0) * (1.0 - night);
	color += vec3(0.5, 0.26, 0.16) * exp(-h * 9.0) * 0.35 * night;
	if (night > 0.05 && !AT_CUBEMAP_PASS) {
		vec3 cell = floor(EYEDIR * 160.0);
		float star = step(0.9965, hash(cell)) * smoothstep(0.05, 0.4, h);
		color += vec3(0.8, 0.88, 1.0) * star * night * 0.8;
		float moon = dot(EYEDIR, moon_direction);
		color += vec3(0.95, 0.93, 0.85) * smoothstep(0.9994, 0.9997, moon) * 3.0 * night;
		color += vec3(0.25, 0.3, 0.42) * pow(max(moon, 0.0), 300.0) * 0.4 * night;
	}
	COLOR = color;
}
