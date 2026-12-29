shader_type spatial;
render_mode skip_vertex_transform, blend_add, unshaded, cull_disabled, shadows_disabled, depth_draw_never, fog_disabled;
// Пятно света от фар на асфальте.

#include "traffic.gdshaderinc"

void vertex() {
	float stop;
	drive(MODEL_MATRIX, INSTANCE_CUSTOM, VIEW_MATRIX, VERTEX, NORMAL, stop);
}

void fragment() {
	// При MSAA UV у края выходит за 0..1, и pow даёт NaN.
	vec2 p = vec2(UV.x * 2.0 - 1.0, clamp(UV.y, 0.0, 1.0));
	float cone = smoothstep(1.0, 0.1, abs(p.x) / (0.25 + 0.75 * p.y));
	float fade = smoothstep(0.0, 0.12, p.y) * pow(1.0 - p.y, 1.6);
	ALBEDO = vec3(1.0, 0.86, 0.62) * cone * fade * 0.3 * city_night;
}
