shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, shadows_disabled, depth_draw_never, fog_disabled;
// Рамка вокруг здания: светящиеся рёбра и бегущая вверх полоса. Меш — куб 1×1×1.

global uniform float city_clock;
uniform vec4 tint : source_color = vec4(1.0);
varying vec3 local;
varying vec3 box_size;

void vertex() {
	box_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	local = VERTEX;
}

void fragment() {
	vec3 edge = (0.5 - abs(local)) * box_size;
	// Два ближайших расстояния: одно всегда ноль (сама грань), второе — до ребра.
	float near = min(max(edge.x, edge.y), min(max(edge.y, edge.z), max(edge.x, edge.z)));
	float px = fwidth(near);
	float line = 1.0 - smoothstep(px * 1.5, px * 2.5 + 0.2, near);
	float sweep = smoothstep(0.94, 1.0, 1.0 - abs(fract(city_clock * 0.3) - (local.y + 0.5)));
	ALBEDO = tint.rgb * (1.0 + line * 1.5);
	ALPHA = clamp(line * 0.95 + sweep * 0.25 + 0.07, 0.0, 1.0) * tint.a;
}
