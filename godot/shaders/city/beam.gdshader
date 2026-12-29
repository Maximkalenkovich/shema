shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, shadows_disabled, depth_draw_never, fog_disabled;
// Луч прожектора или столб выделения: яркий у основания, тает к концу. UV.y: 1 у основания.

global uniform float city_night;
uniform vec3 tint : source_color = vec3(1.0);
uniform float power = 0.5;
// 0 — луч виден только ночью, 1 — всегда.
uniform float always = 0.0;

void fragment() {
	float rim = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.5);
	ALBEDO = tint * power * rim * pow(clamp(UV.y, 0.0, 1.0), 1.8) * max(city_night, always);
}
