shader_type spatial;
render_mode cull_disabled;
// Черепица двускатных крыш. COLOR — оттенок крыши, размеры берутся из матрицы экземпляра.

global uniform float city_night;
uniform sampler2D tiles_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tiles_nor : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec2 place;

void vertex() {
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 v = VERTEX * size;
	bool gable = abs(NORMAL.x) > 0.5;
	place = gable ? vec2(v.z, -v.y) : vec2(v.x, -length(vec2(v.z - sign(v.z) * size.z * 0.5, v.y)));
	TANGENT = gable ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	BINORMAL = normalize(cross(NORMAL, TANGENT));
}

void fragment() {
	vec2 uv = place / 3.2;
	vec3 photo = texture(tiles_diff, uv).rgb;
	vec3 mean = textureLod(tiles_diff, uv, 9.0).rgb;
	float shade = photo.g / max(mean.g, 0.02);
	ALBEDO = COLOR.rgb * shade * mix(0.8, 1.1, fract(sin(dot(floor(uv * vec2(8.0, 8.0)), vec2(12.99, 78.23))) * 43758.5));
	NORMAL_MAP = texture(tiles_nor, uv).rgb;
	NORMAL_MAP_DEPTH = 1.2;
	ROUGHNESS = 0.8;
	EMISSION = ALBEDO * vec3(1.0, 0.62, 0.32) * 0.06 * city_night;
}
