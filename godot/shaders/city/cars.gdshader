shader_type spatial;
render_mode skip_vertex_transform;
// UV.x: 0 кузов, 1 стекло, 2 резина, 3 фары, 4 задние фонари, 5 диски.

#include "traffic.gdshaderinc"

varying flat float part;
varying flat vec3 paint;
varying float braking;

void vertex() {
	part = UV.x;
	paint = MODEL_MATRIX[0].xyz;
	float stop;
	drive(MODEL_MATRIX, INSTANCE_CUSTOM, VIEW_MATRIX, VERTEX, NORMAL, stop);
	braking = stop;
}

void fragment() {
	int kind = int(part + 0.5);
	ALBEDO = paint;
	ROUGHNESS = 0.38;
	METALLIC = 0.2;
	CLEARCOAT = kind == 0 ? 0.6 : 0.0;
	CLEARCOAT_ROUGHNESS = 0.08;
	if (kind == 1) { ALBEDO = vec3(0.03, 0.04, 0.05); ROUGHNESS = 0.05; METALLIC = 0.2; }
	if (kind == 2) { ALBEDO = vec3(0.03); ROUGHNESS = 0.9; METALLIC = 0.0; }
	if (kind == 5) { ALBEDO = vec3(0.55, 0.56, 0.58); ROUGHNESS = 0.3; METALLIC = 0.8; }
	vec3 glow = paint * vec3(1.0, 0.65, 0.4) * 0.12 * city_night;
	if (kind == 3) { ALBEDO = vec3(0.9); glow = vec3(1.0, 0.93, 0.78) * mix(0.1, 9.0, city_night); }
	if (kind == 4) { ALBEDO = vec3(0.5, 0.02, 0.02); glow = vec3(1.0, 0.04, 0.02) * (0.1 + 3.5 * city_night + 2.5 * min(braking, 1.0)); }
	EMISSION = glow;
}
