shader_type spatial;
// Океан: рябь, блики и пена у пляжа.

global uniform float city_clock;
uniform float coast_x = -120.0;
varying vec3 world;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float waves(vec2 p) {
	float t = city_clock;
	return noise(p * 0.05 + vec2(t * 0.12, t * 0.05)) * 1.6
		+ noise(p * 0.16 - vec2(t * 0.1, t * 0.22)) * 0.6
		+ noise(p * 0.5 + vec2(t * 0.5, -t * 0.3)) * 0.18;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world.xz;
	float calm = 1.0 - smoothstep(0.3, 3.0, fwidth(p.x) + fwidth(p.y));
	float h = waves(p);
	vec2 slope = vec2(waves(p + vec2(1.0, 0.0)) - h, waves(p + vec2(0.0, 1.0)) - h) * mix(0.25, 1.0, calm);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(-slope.x, 1.0, -slope.y)), 0.0)).xyz);
	float offshore = coast_x - p.x + noise(vec2(p.y * 0.03, 1.0)) * 12.0;
	vec3 deep = vec3(0.006, 0.04, 0.07);
	vec3 shallow = vec3(0.03, 0.2, 0.2);
	vec3 color = mix(shallow, deep, smoothstep(0.0, 130.0, abs(offshore)));
	float roll = sin(offshore * 0.22 + city_clock * 0.8 + noise(p * 0.04) * 5.0);
	float foam = smoothstep(0.86, 1.0, roll) * (1.0 - smoothstep(5.0, 60.0, abs(offshore)));
	ALBEDO = mix(color, vec3(0.85), foam * 0.8);
	ROUGHNESS = mix(0.16, 0.6, foam);
	SPECULAR = 0.6;
}
