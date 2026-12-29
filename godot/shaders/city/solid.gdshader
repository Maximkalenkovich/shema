shader_type spatial;
render_mode cull_disabled;
// Простые предметы с цветом в вершинах (деревья, фонари, краны, пирс).
// UV.x: 0 — обычный, 1 — горит ночью, 2 — неон (горит всегда), 3 — светофор, 4 — бегущие огни,
// 5 — мигающий красный маяк. UV.y — сила свечения, у светофора: 0/1 красный/зелёный для оси X,
// 2/3 для оси Z. UV2.x — насколько вершину качает ветер.

global uniform float city_night;
global uniform float city_clock;
// Совпадает с CityTraffic.CYCLE и traffic.gdshader.
const float CYCLE = 28.0;

uniform sampler2D plaster_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying flat vec2 kind;
varying vec3 world;
varying vec3 facing;

void vertex() {
	kind = UV;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float sway = sin(city_clock * 1.3 + origin.x * 0.05 + origin.z * 0.07) + 0.4 * sin(city_clock * 3.1 + origin.x);
	VERTEX.x += sway * UV2.x * 0.22;
	VERTEX.z += sway * UV2.x * 0.1;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = abs(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec2 uv = facing.y > max(facing.x, facing.z) ? world.xz : (facing.x > facing.z ? world.zy : world.xy);
	float wear = texture(plaster_diff, uv * 0.23).g / max(textureLod(plaster_diff, uv, 9.0).g, 0.02);
	wear *= texture(plaster_diff, uv * 0.031).g / max(textureLod(plaster_diff, uv, 9.0).g, 0.02);
	ALBEDO = COLOR.rgb * (kind.x < 0.5 ? mix(1.0, clamp(wear, 0.4, 1.4), 0.55) : 1.0);
	ROUGHNESS = 0.75;
	SPECULAR = 0.35;
	if (kind.x > 0.5 && kind.x < 1.5) {
		ROUGHNESS = 0.12;
		if (COLOR.b > COLOR.r) {
			// Вода в бассейне: рябь и солнечная сетка на дне.
			vec2 w = world.xz * 2.2;
			float ripple = sin(w.x + sin(w.y * 1.3 + city_clock)) * sin(w.y + sin(w.x * 1.1 - city_clock * 0.8));
			ALBEDO *= 0.9 + 0.25 * pow(1.0 - abs(ripple), 4.0);
			ROUGHNESS = 0.04;
			SPECULAR = 0.6;
		} else {
			// Выключенный плафон днём серый, а не жёлтый.
			ALBEDO = mix(vec3(0.5), COLOR.rgb, city_night);
		}
	}
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	int mode = int(kind.x + 0.5);
	vec3 glow = vec3(0.0);
	if (mode == 1) {
		glow = COLOR.rgb * kind.y * city_night;
	} else if (mode == 2) {
		glow = COLOR.rgb * kind.y * mix(0.3, 1.0, city_night);
	} else if (mode == 3) {
		int lamp = int(kind.y + 0.5);
		float phase = fract(city_clock / CYCLE);
		bool green_x = phase < 0.46;
		bool green_z = phase > 0.5 && phase < 0.96;
		bool green = lamp < 2 ? green_x : green_z;
		bool lit = (lamp == 1 || lamp == 3) == green;
		glow = COLOR.rgb * (lit ? 5.0 : 0.04);
	} else if (mode == 4) {
		float run = fract(kind.y * 6.0 - city_clock * 0.35);
		vec3 rainbow = clamp(abs(fract(kind.y + city_clock * 0.08 + vec3(0.0, 0.667, 0.333)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
		glow = rainbow * (0.6 + 4.0 * smoothstep(0.4, 1.0, run)) * mix(0.15, 1.0, city_night);
	} else if (mode == 5) {
		glow = vec3(1.0, 0.05, 0.02) * step(0.6, fract(city_clock * 0.5 + kind.y)) * mix(1.0, 9.0, city_night);
	}
	EMISSION = glow;
}
