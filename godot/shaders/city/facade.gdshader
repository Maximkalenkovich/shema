shader_type spatial;
// Дом: фото-фасад с рамами и рельефом, витрины на первом этаже, парапет и карниз.
// COLOR — цвет стен. INSTANCE_CUSTOM: x — seed, y — стиль, z — доля горящих окон, w — неон 0..1.
// Стили: 0 стеклянная башня, 1 жилой дом, 2 склад, 3 магазины с витриной, 4 офис.
// UV: x — часть (0 стена, 1 парапет, 2 карниз над витринами), y — вынос наружу в метрах;
// UV2.x — смещение по высоте в метрах (см. CityMeshes.house_box).
// Слои фасадов готовит tools/city_textures.py.

global uniform float city_night;
global uniform float city_clock;

uniform sampler2DArray facade_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray facade_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray facade_surface : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray facade_light : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D metal_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D metal_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_nor : filter_linear_mipmap_anisotropic, repeat_enable;

// Окон по горизонтали и вертикали в плитке, сдвиг простенка. Печатает city_textures.py.
const vec4 GRID[9] = {
	vec4(6.0, 6.0, 0.0675, 0.0675),
	vec4(6.0, 6.0, 0.0675, 0.0675),
	vec4(6.0, 6.0, 0.0675, 0.0675),
	vec4(16.0, 12.0, 0.0, 0.0821),
	vec4(12.0, 12.0, 0.0, 0.0),
	vec4(4.0, 8.0, 0.1163, 0.0),
	vec4(8.0, 12.0, 0.0, 0.0),
	vec4(12.0, 12.0, 0.0, 0.0),
	vec4(14.0, 8.0, 0.0707, 0.0)
};
const float FLOOR_HEIGHT = 3.4;
const float SHOP_HEIGHT = 4.2;

varying vec3 local;
varying flat vec3 box_size;
varying flat vec3 face;
varying flat vec4 info;
varying flat float part;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

vec3 hue(float h) {
	return clamp(abs(fract(h + vec3(0.0, 0.667, 0.333)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

// Фото без своего цвета: остаётся только фактура вокруг единицы.
vec3 grain(sampler2D tex, vec2 uv) {
	return texture(tex, uv).rgb / max(dot(textureLod(tex, uv, 9.0).rgb, vec3(0.333)), 0.02);
}

int pick_layer(int style, float r) {
	int i = int(r * 2.999);
	if (style == 0) { return i == 0 ? 8 : (i == 1 ? 5 : 8); }
	if (style == 1) { return i == 0 ? 0 : (i == 1 ? 2 : 6); }
	if (style == 3) { return i == 0 ? 0 : (i == 1 ? 7 : 2); }
	return i == 0 ? 1 : (i == 1 ? 3 : 4);
}

void vertex() {
	box_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	info = INSTANCE_CUSTOM;
	part = UV.x;
	local = VERTEX * box_size + vec3(sign(VERTEX.x) * UV.y, UV2.x, sign(VERTEX.z) * UV.y);
	bool hidden = (part > 0.5 && part < 1.5 && box_size.y < 7.0) || (part > 1.5 && int(info.y + 0.5) != 3);
	VERTEX = hidden ? vec3(0.0, 0.5, 0.0) : local / box_size;
	face = NORMAL;
	bool side = abs(NORMAL.x) > 0.5;
	bool flat_face = abs(NORMAL.y) > 0.5;
	TANGENT = side ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	BINORMAL = flat_face ? vec3(0.0, 0.0, -1.0) : vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec3 wall = COLOR.rgb;
	float seed = info.x * 97.0;
	int style = int(info.y + 0.5);
	bool side = abs(face.x) > 0.5;
	float along = side ? local.z : local.x;
	float width = side ? box_size.z : box_size.x;
	vec3 glow = vec3(0.0);
	METALLIC = 0.0;
	SPECULAR = 0.4;
	if (part > 0.5) {
		vec2 uv = abs(face.y) > 0.5 ? local.xz * 0.25 : vec2(along, local.y) * 0.25;
		ALBEDO = mix(wall, vec3(dot(wall, vec3(0.333))), 0.45) * 0.68 * grain(plaster_diff, uv).g;
		NORMAL_MAP = texture(plaster_nor, uv).rgb;
		ROUGHNESS = 0.85;
		if (info.w > 0.0) {
			float middle = part > 1.5 ? 4.4 : box_size.y + 0.45;
			float tube = step(abs(local.y - middle), 0.13) * step(abs(face.y), 0.5) * step(0.1, UV.y);
			glow = hue(info.w) * tube * (0.85 + 0.15 * sin(city_clock * 1.5 + seed)) * mix(0.25, 5.0, city_night);
		}
	} else if (face.y > 0.5) {
		// Плоская кровля: гравий по битуму, стыки полотен и потёки.
		vec2 uv = local.xz * 0.22 + seed;
		float sheet = hash(vec2(floor(local.x / 4.0), seed));
		vec3 tone = mix(vec3(0.13, 0.13, 0.135), vec3(0.33, 0.32, 0.3), hash(vec2(seed, 4.0)));
		ALBEDO = tone * grain(gravel_diff, uv) * mix(0.88, 1.08, sheet);
		ALBEDO *= mix(0.75, 1.0, smoothstep(0.0, 2.5, min(box_size.x * 0.5 - abs(local.x), box_size.z * 0.5 - abs(local.z))));
		NORMAL_MAP = texture(gravel_nor, uv).rgb;
		NORMAL_MAP_DEPTH = 0.7;
		ROUGHNESS = 0.95;
	} else if (style == 2) {
		// Склад: профлист, ворота и узкие окна под крышей.
		vec2 uv = vec2(along, -local.y) * 0.3;
		vec3 color = wall * grain(metal_diff, uv);
		vec2 cell = vec2(fract(along / 7.0), local.y);
		float gate = step(0.14, cell.x) * step(cell.x, 0.72) * step(cell.y, 4.2) * step(0.45, hash(vec2(floor(along / 7.0), seed)));
		float slats = 0.75 + 0.25 * smoothstep(0.1, 0.35, abs(fract(local.y * 2.5) - 0.5));
		color = mix(color, vec3(0.32, 0.33, 0.34) * slats, gate);
		float window = step(0.12, cell.x) * step(cell.x, 0.88) * step(box_size.y - 2.6, local.y) * step(local.y, box_size.y - 1.5);
		window *= step(0.05, abs(fract(along / 1.4) - 0.5));
		ALBEDO = mix(color, vec3(0.05, 0.06, 0.07), window);
		NORMAL_MAP = mix(texture(metal_nor, uv).rgb, vec3(0.5, 0.5, 1.0), max(window, gate));
		ROUGHNESS = mix(0.6, 0.1, window);
		METALLIC = 0.2;
		glow = vec3(1.0, 0.72, 0.4) * window * step(hash(vec2(floor(along / 7.0), seed + 2.0)), info.z) * city_night * 1.3;
		ALBEDO *= mix(0.6, 1.0, smoothstep(0.0, 1.8, local.y));
	} else {
		int layer = pick_layer(style, hash(vec2(seed, 1.0)));
		vec4 grid = GRID[layer];
		float bottom = style == 3 ? SHOP_HEIGHT : 0.0;
		float height = box_size.y - bottom;
		// Целое число этажей и окон, чтобы углы и крыша не резали рамы.
		vec2 count = max(vec2(1.0), round(vec2(width / (FLOOR_HEIGHT * grid.y / grid.x), height / FLOOR_HEIGHT)));
		vec2 at = vec2((along / width + 0.5) * count.x, (local.y - bottom) / height * count.y);
		vec2 cell = floor(at);
		float side_seed = floor(seed) + (side ? 13.0 : 0.0) + (face.x + face.z > 0.0 ? 5.0 : 0.0);
		vec2 shift = floor(vec2(hash(vec2(side_seed, 2.0)), hash(vec2(side_seed, 3.0))) * grid.xy);
		vec3 uv = vec3(grid.z + (at.x + shift.x) / grid.x, grid.w - (at.y + shift.y) / grid.y, float(layer));
		vec3 photo = texture(facade_color, uv).rgb;
		vec3 surface = texture(facade_surface, uv).rgb;
		float glass = surface.b;
		vec2 px = fwidth(at);
		float far = smoothstep(0.4, 1.2, max(px.x, px.y));

		// Потёки сверху и грязь у земли, чтобы стены не были стерильными.
		float dirt = grain(plaster_diff, vec2(along, local.y * 0.25) * 0.09 + seed).r;
		vec3 stone = wall * photo * 1.45 * mix(0.8, 1.05, clamp(dirt, 0.0, 1.2));
		stone *= mix(0.7, 1.0, smoothstep(0.0, 2.5, local.y));
		vec3 pane = photo * (style == 0 ? mix(vec3(1.0), wall * 2.4, 0.6) : vec3(0.8));
		ALBEDO = mix(stone, pane, glass);
		NORMAL_MAP = texture(facade_normal, uv).rgb;
		NORMAL_MAP_DEPTH = 1.0;
		ROUGHNESS = mix(max(surface.r, 0.55), 0.09, glass);
		METALLIC = glass * (style == 0 ? 0.75 : 0.35);

		// У каждого окна свой порог, поэтому вечером они загораются по одному.
		float share = info.z * (style == 0 || style == 4 ? 0.55 : 0.8) * smoothstep(0.15, 1.0, city_night);
		float on = mix(step(hash(cell + side_seed), share), share, far);
		float power = mix(0.5 + 1.1 * hash(cell + side_seed + 9.0), 1.0, far);
		vec3 warm = mix(vec3(1.0, 0.72, 0.42), vec3(0.85, 0.92, 1.0), mix(step(0.7, hash(cell * 1.7 + side_seed)), 0.3, far));
		glow = texture(facade_light, uv).rgb * warm * on * power * (layer < 3 ? 0.8 : (layer == 8 ? 0.75 : 2.2));

		if (style == 3 && local.y < SHOP_HEIGHT) {
			// Витрина: за стеклом фото интерьера, рамы, цоколь и вывеска магазина.
			float shops = max(1.0, round(width / 6.0));
			float shop_x = (along / width + 0.5) * shops;
			float id = hash(vec2(floor(shop_x), side_seed));
			vec2 f = vec2(fract(shop_x), local.y);
			float pier = 1.0 - step(0.04, min(f.x, 1.0 - f.x));
			float frame = step(abs(fract(f.x * 4.0) - 0.5), 0.47) * step(abs(f.y - 2.45), 9.0) * step(0.05, abs(f.y - 2.45));
			float open = (1.0 - pier) * step(0.45, f.y) * step(f.y, 3.15);
			float banner = (1.0 - pier) * step(3.3, f.y) * step(f.y, 4.0);
			vec3 inside = texture(facade_light, vec3(0.1163 + (floor(id * 4.0) + f.x) * 0.25, 0.125 * (floor(id * 31.0) - f.y / 3.3), 5.0)).rgb;
			vec3 brand = mix(vec3(0.75), hue(id), 0.75) * (0.25 + 0.6 * hash(vec2(id, 7.0)));
			vec3 base = wall * 0.75 * grain(plaster_diff, vec2(along, local.y) * 0.25);
			ALBEDO = mix(base, vec3(0.04), open);
			ALBEDO = mix(ALBEDO, brand * 0.6, banner);
			ALBEDO = mix(ALBEDO, vec3(0.06), open * (1.0 - frame));
			NORMAL_MAP = vec3(0.5, 0.5, 1.0);
			ROUGHNESS = mix(0.8, 0.07, open * frame);
			METALLIC = 0.0;
			glow = inside * open * frame * mix(0.35, 2.6, city_night) + brand * banner * mix(0.0, 1.5, city_night);
		}
	}
	// Отсвет уличных фонарей на нижних этажах.
	glow += ALBEDO * vec3(1.0, 0.62, 0.32) * exp(-local.y / 7.0) * 0.55 * city_night * (1.0 - abs(face.y));
	EMISSION = glow;
}
