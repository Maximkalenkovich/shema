shader_type spatial;
// Холмы: фото-текстура травы и камня в двух масштабах, чтобы не было повторов с высоты.

uniform sampler2D hills_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D hills_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D hills_rough : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world;
varying vec3 up;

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

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL;
	TANGENT = normalize(cross(vec3(0.0, 0.0, -1.0), NORMAL));
	BINORMAL = normalize(cross(NORMAL, TANGENT));
}

void fragment() {
	vec2 p = world.xz;
	vec2 uv_a = p * 0.022;
	vec2 uv_b = p * 0.0055 + vec2(0.37, 0.19);
	float blend = noise(p * 0.014);
	vec3 tex = mix(texture(hills_diff, uv_a).rgb, texture(hills_diff, uv_b).rgb, blend * 0.55);
	vec3 nmap = mix(texture(hills_nor, uv_a).rgb, texture(hills_nor, uv_b).rgb, blend * 0.55);
	float r = mix(texture(hills_rough, uv_a).r, texture(hills_rough, uv_b).r, blend * 0.55);
	tex = mix(tex, vec3(dot(tex, vec3(0.3, 0.59, 0.11))), 0.45);
	// Калифорнийский сухой склон с кустарником и светлыми осыпями на крутых участках.
	vec3 color = tex * mix(vec3(1.05, 0.95, 0.72), vec3(0.55, 0.68, 0.42), smoothstep(0.45, 0.7, noise(p * 0.08)));
	color = mix(tex * vec3(1.15, 0.98, 0.8), color, smoothstep(0.62, 0.85, normalize(up).y));
	ALBEDO = color;
	NORMAL_MAP = nmap;
	NORMAL_MAP_DEPTH = 0.8;
	ROUGHNESS = mix(0.82, 0.99, r);
	SPECULAR = 0.12;
}
