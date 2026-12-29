shader_type spatial;
// Земля города одним куском: дороги, разметка, тротуары, пятна фонарей и пляж считаются
// по мировым координатам. Размеры совпадают с CityLayout.

uniform sampler2D blocks : source_color, filter_nearest, repeat_disable;
uniform sampler2D asphalt_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_rough : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sidewalk_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sidewalk_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sidewalk_rough : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D hills_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D hills_nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 pitch = vec2(84.0, 64.0);
uniform vec2 grid = vec2(18.0, 14.0);
uniform float road_half = 8.0;
uniform float walk_edge = 12.0;
uniform float coast_x = -120.0;
global uniform float city_night;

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

// Полоса шириной w вокруг d = 0, сглаженная по размеру пикселя.
float band(float d, float w) {
	float px = fwidth(d) + 0.001;
	return (1.0 - smoothstep(w, w + px, abs(d))) * min(1.0, w * 2.0 / px);
}

// Разметка дороги: across — от оси, along — от ближайшего перекрёстка.
float yellow_lines(float across) {
	return band(abs(across) - 0.22, 0.09);
}

float white_lines(float across, float along, float free) {
	float dash = step(0.5, fract(along / 8.0)) * band(abs(across) - 4.0, 0.08);
	float stop = band(free - 13.0, 0.25) * step(abs(across), 7.6);
	float zebra = step(9.0, free) * step(free, 12.0) * step(0.5, fract(across / 1.2)) * step(abs(across), 7.6);
	return max(dash * step(14.0, free), max(stop, zebra * 0.85));
}

float lamp_pool(vec2 p, vec2 road) {
	vec2 ns = vec2(abs(road.x) - 7.5, mod(p.y, 32.0) - 16.0);
	vec2 ew = vec2(mod(p.x, 28.0) - 14.0, abs(road.y) - 7.5);
	return exp(-dot(ns, ns) / 70.0) + exp(-dot(ew, ew) / 70.0);
}

vec3 grey(vec3 c, float amount) {
	return mix(c, vec3(dot(c, vec3(0.3, 0.59, 0.11))), amount);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world.xz;
	vec2 size = pitch * grid;
	vec2 road = p - round(p / pitch) * pitch;
	float grain = noise(p * 0.9) * 0.5 + noise(p * 0.12) * 0.5;

	bool in_grid = p.x > -walk_edge && p.y > -walk_edge && p.x < size.x + walk_edge && p.y < size.y + walk_edge;
	vec3 color;
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	float rough = 0.92;
	float lamps = 0.0;
	if (in_grid) {
		vec2 cell = clamp(floor(p / pitch), vec2(0.0), grid - 1.0);
		// Зелёные кварталы покрыты травой, деловые бетоном.
		vec3 base = texture(blocks, (cell + 0.5) / grid).rgb;
		float green = smoothstep(0.02, 0.08, base.g - max(base.r, base.b));
		vec3 lawn = grey(texture(hills_diff, p * 0.11).rgb, 0.3) * vec3(0.62, 0.8, 0.42) * mix(0.8, 1.15, grain);
		vec3 slab = base * texture(concrete_diff, p * 0.12).rgb / max(dot(textureLod(concrete_diff, p, 9.0).rgb, vec3(0.333)), 0.02);
		vec2 joint = abs(fract(p / 4.0) - 0.5);
		slab *= 0.75 * mix(1.0, 0.7, smoothstep(0.485, 0.495, max(joint.x, joint.y)) * (1.0 - smoothstep(0.1, 0.6, fwidth(p.x))));
		color = mix(slab, lawn, green);
		nmap = mix(nmap, texture(hills_nor, p * 0.11).rgb, green);
		vec2 d = abs(road);
		float nearest = min(d.x, d.y);
		if (nearest < walk_edge) {
			vec2 suv = p / 6.0;
			color = grey(texture(sidewalk_diff, suv).rgb, 0.7) * mix(0.75, 0.95, grain);
			color = mix(color, vec3(0.36), band(nearest - road_half, 0.18));
			nmap = texture(sidewalk_nor, suv).rgb;
			rough = mix(0.65, 0.95, texture(sidewalk_rough, suv).r);
		}
		if (nearest < road_half) {
			vec2 auv = p * 0.14;
			color = grey(texture(asphalt_diff, auv).rgb, 0.6) * 0.42 * mix(0.8, 1.15, noise(p * 0.05));
			// Накатанные колеи темнее и глаже.
			float lane = d.x < road_half ? road.x : road.y;
			color *= mix(0.82, 1.0, smoothstep(0.2, 0.7, abs(abs(fract(lane / 4.0) - 0.5) * 4.0 - 0.9)));
			nmap = texture(asphalt_nor, auv).rgb;
			rough = mix(0.42, 0.85, texture(asphalt_rough, auv).r);
			bool crossing = d.x < road_half && d.y < road_half;
			if (!crossing) {
				bool along_z = d.x < road_half;
				float across = along_z ? road.x : road.y;
				float along = along_z ? p.y : p.x;
				float free = along_z ? d.y : d.x;
				float yline = yellow_lines(across) * step(12.5, free);
				float wline = white_lines(across, along, free) * 0.85;
				color = mix(color, vec3(0.7, 0.42, 0.04), yline);
				color = mix(color, vec3(0.66), wline);
				rough = mix(rough, 0.78, max(yline, wline));
			}
		}
		lamps = lamp_pool(p, road);
	} else if (p.x < 0.0) {
		// Набережная, песок и мокрая кромка у воды.
		vec2 suv = p * 0.08;
		vec3 sand = grey(texture(sand_diff, suv).rgb, 0.35) * vec3(1.75, 1.62, 1.4);
		nmap = texture(sand_nor, suv).rgb;
		float edge = p.x - coast_x - noise(vec2(p.y * 0.03, 1.0)) * 12.0;
		float wet = 1.0 - smoothstep(2.0, 16.0, edge);
		color = mix(sand, sand * 0.42, wet);
		rough = mix(rough, 0.25, wet);
		float path = 1.0 - smoothstep(4.0, 4.6, abs(p.x + 24.0));
		color = mix(color, grey(texture(sidewalk_diff, p / 6.0).rgb, 0.5) * 0.8, path);
		nmap = mix(nmap, texture(sidewalk_nor, p / 6.0).rgb, path);
		vec2 bulb = vec2(p.x + 24.0, mod(p.y, 32.0) - 16.0);
		lamps = exp(-dot(bulb, bulb) / 60.0);
	} else {
		vec2 huv = p * 0.03;
		color = grey(texture(hills_diff, huv).rgb, 0.45) * vec3(1.0, 0.91, 0.7) * mix(0.85, 1.15, grain);
		nmap = texture(hills_nor, huv).rgb;
	}
	ALBEDO = color;
	NORMAL_MAP = nmap;
	NORMAL_MAP_DEPTH = 0.65;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
	EMISSION = color * vec3(1.0, 0.62, 0.3) * lamps * city_night * 1.35;
}
