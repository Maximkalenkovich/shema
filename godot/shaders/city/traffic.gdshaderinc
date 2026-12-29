// Движение машин считает видеокарта. На улицах машина за один зелёный сигнал проезжает ровно
// квартал и встаёт на то же место в очереди, поэтому потоки X и Z никогда не пересекаются.
// Матрица экземпляра несёт данные: столбцы — цвет, (ось 0 X / 1 Z, направление ±1, координата полосы),
// (порядок появления, скорость эстакады или 0, высота), начало координат не используется.
// INSTANCE_CUSTOM: начало пути, длина пути, шаг квартала, место в очереди (метры за стоп-линией);
// на эстакаде w — сдвиг 0..1.

global uniform float city_night;
global uniform float city_clock;
global uniform float city_traffic;
// Совпадает с CityTraffic.CYCLE и solid.gdshader.
const float CYCLE = 28.0;
const float GREEN_DRIVE = 9.0;
// Съезды эстакад: у пляжа по X и у южного берега по Z.
uniform vec2 ramp_x = vec2(-10.0, 170.0);
uniform vec2 ramp_z = vec2(900.0, 720.0);

// Возвращает точку и нормаль в пространстве камеры, braking — горят ли стоп-сигналы.
void drive(mat4 model, vec4 custom, mat4 view, inout vec3 vertex, inout vec3 normal, out float braking) {
	vec3 lane = model[1].xyz;
	vec3 extra = model[2].xyz;
	float start = custom.x;
	float total = custom.y;
	float step_length = custom.z;
	float slot = custom.w;
	float way;
	braking = 0.0;
	if (extra.y > 0.0) {
		way = mod(slot * total + city_clock * extra.y, total);
	} else {
		float t = city_clock / CYCLE - lane.x * 0.5;
		float cycle = floor(t);
		float delay = slot * 0.045;
		float p = clamp((fract(t) * CYCLE - 0.6 - delay) / GREEN_DRIVE, 0.0, 1.0);
		braking = step(p, 0.0) + smoothstep(0.55, 0.8, p);
		p = p * p * (3.0 - 2.0 * p);
		way = mod(step_length * (1.0 + mod(cycle, 4096.0) + p) - slot + start, total);
	}
	float along = lane.y > 0.0 ? way : total - way;
	along += extra.y > 0.0 ? start : 0.0;
	float height = 0.0;
	if (extra.y > 0.0) {
		vec2 ramp = lane.x < 0.5 ? ramp_x : ramp_z;
		height = extra.z * smoothstep(0.0, 1.0, (along - ramp.x) / (ramp.y - ramp.x));
	}
	// У краёв карты машина плавно появляется и исчезает.
	float edge = min(way, total - way);
	float size = smoothstep(0.0, 14.0, edge) * step(extra.x, city_traffic);

	vec3 forward = lane.x < 0.5 ? vec3(lane.y, 0.0, 0.0) : vec3(0.0, 0.0, lane.y);
	vec3 right = vec3(forward.z, 0.0, -forward.x);
	vec3 base = lane.x < 0.5 ? vec3(along, height, lane.z) : vec3(lane.z, height, along);
	vec3 v = vertex * size;
	vec3 world = base + right * v.x + vec3(0.0, v.y, 0.0) + forward * v.z;
	vertex = (view * vec4(world, 1.0)).xyz;
	normal = normalize(mat3(view) * (right * normal.x + vec3(0.0, normal.y, 0.0) + forward * normal.z));
}
