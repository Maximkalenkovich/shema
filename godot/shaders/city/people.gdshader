shader_type spatial;
render_mode skip_vertex_transform;
// Прохожие идут по прямоугольнику вокруг квартала, путь и походку считает видеокарта.
// Матрица экземпляра несёт данные: столбцы — цвет верха, цвет низа, (рост, порядок, 0 день / 1 ночь),
// начало координат — центр маршрута. INSTANCE_CUSTOM: фаза 0..1, скорость м/с (0 — стоит),
// половина ширины и глубины маршрута. UV.x — часть тела, UV.y — чем окрашена.

global uniform float city_night;
global uniform float city_clock;
global uniform float city_crowd_day;
global uniform float city_crowd_night;

varying vec3 tint;

float hash(float n) {
	return fract(sin(n * 91.345) * 4375.85);
}

vec3 turn_x(vec3 v, float pivot, float angle) {
	v.y -= pivot;
	float c = cos(angle);
	float s = sin(angle);
	return vec3(v.x, v.y * c - v.z * s + pivot, v.y * s + v.z * c);
}

void vertex() {
	vec3 body = MODEL_MATRIX[2].xyz;
	vec3 center = MODEL_MATRIX[3].xyz;
	float phase = INSTANCE_CUSTOM.x;
	float speed = INSTANCE_CUSTOM.y;
	vec2 half_size = INSTANCE_CUSTOM.zw;
	float crowd = body.z > 0.5 ? city_crowd_night : city_crowd_day;
	float shown = step(body.y, crowd);

	vec2 place;
	vec2 heading;
	float swing = 0.0;
	float bob;
	if (speed == 0.0) {
		// Стоит: ждёт, болтает или пританцовывает у клуба.
		place = half_size;
		heading = vec2(cos(phase * TAU), sin(phase * TAU));
		bob = abs(sin(city_clock * (1.0 + 4.0 * body.z) + phase * 40.0)) * (0.015 + 0.07 * body.z);
		swing = body.z * 0.5 * sin(city_clock * 5.0 + phase * 40.0);
	} else {
		float around = 4.0 * (half_size.x + half_size.y);
		float way = phase * around + city_clock * speed;
		float s = mod(way, around);
		float a = 2.0 * half_size.x;
		float b = 2.0 * half_size.y;
		if (s < a) {
			place = vec2(-half_size.x + s, -half_size.y);
			heading = vec2(1.0, 0.0);
		} else if (s < a + b) {
			place = vec2(half_size.x, -half_size.y + s - a);
			heading = vec2(0.0, 1.0);
		} else if (s < 2.0 * a + b) {
			place = vec2(half_size.x - (s - a - b), half_size.y);
			heading = vec2(-1.0, 0.0);
		} else {
			place = vec2(-half_size.x, half_size.y - (s - 2.0 * a - b));
			heading = vec2(0.0, -1.0);
		}
		heading *= sign(speed);
		float stride = mod(way, 1.5 * 64.0) / 1.5 * TAU * sign(speed);
		swing = sin(stride) * 0.55;
		bob = abs(cos(stride)) * 0.04;
	}

	int part = int(UV.x + 0.5);
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	float angle = 0.0;
	if (part == 1) { angle = swing; }
	if (part == 2) { angle = -swing; }
	if (part == 3) { angle = -swing * 0.8; }
	if (part == 4) { angle = swing * 0.8; }
	float pivot = part < 3 ? 0.9 : 1.42;
	v = turn_x(v, pivot, angle);
	n = turn_x(n, 0.0, angle);
	v.y += bob;
	v *= body.x * shown;

	vec3 forward = vec3(heading.x, 0.0, heading.y);
	vec3 right = vec3(heading.y, 0.0, -heading.x);
	vec3 world = center + vec3(place.x, 0.0, place.y) + right * v.x + vec3(0.0, v.y, 0.0) + forward * v.z;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * (right * n.x + vec3(0.0, n.y, 0.0) + forward * n.z));

	int paint = int(UV.y + 0.5);
	float person = hash(phase * 37.0 + body.y);
	vec3 skin = mix(vec3(0.85, 0.6, 0.46), vec3(0.32, 0.19, 0.12), person * person);
	vec3 hair = mix(vec3(0.05, 0.035, 0.03), vec3(0.6, 0.42, 0.2), step(0.75, hash(person * 11.0)));
	tint = skin;
	if (paint == 1) { tint = MODEL_MATRIX[0].xyz; }
	if (paint == 2) { tint = MODEL_MATRIX[1].xyz; }
	if (paint == 3) { tint = hair; }
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = 0.85;
	EMISSION = tint * vec3(1.0, 0.68, 0.42) * 0.28 * city_night;
}
