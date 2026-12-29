shader_type spatial;
render_mode cull_disabled;
// Листва из карточек с фото листьев. Нормали смотрят от центра кроны, поэтому свет мягкий.
// COLOR.r — затенение внутри кроны, UV2.x — сила качания на ветру.

global uniform float city_night;
global uniform float city_clock;
uniform sampler2D leaf : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 tint = vec3(1.0);

varying flat vec3 tone;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float own = fract(sin(dot(origin.xz, vec2(12.99, 78.23))) * 43758.5);
	tone = tint * mix(vec3(0.8, 0.95, 0.75), vec3(1.2, 1.1, 0.85), own);
	float sway = sin(city_clock * 1.3 + origin.x * 0.05 + origin.z * 0.07) + 0.4 * sin(city_clock * 3.1 + origin.x + VERTEX.y);
	VERTEX.x += sway * UV2.x * 0.2;
	VERTEX.z += sway * UV2.x * 0.1;
}

void fragment() {
	vec4 photo = texture(leaf, UV);
	// Мипы съедают мелкие листья вдали: компенсируем порогом.
	float lod = textureQueryLod(leaf, UV).x;
	ALPHA = photo.a * (1.0 + max(lod, 0.0) * 0.3);
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ALBEDO = photo.rgb * tone * COLOR.r;
	ROUGHNESS = 0.7;
	SPECULAR = 0.25;
	BACKLIGHT = photo.rgb * 0.35 * COLOR.r;
	EMISSION = ALBEDO * vec3(1.0, 0.66, 0.36) * 0.12 * city_night;
}
