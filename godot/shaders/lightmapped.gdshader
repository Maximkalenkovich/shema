shader_type spatial;
// Стены и статичная мебель: небо, солнце и отражённый свет запечены в карту света,
// прямой свет ламп добавляет движок, поэтому подвижные предметы бросают на них тени.
render_mode ambient_light_disabled;

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D roughness_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D metallic_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D lightmap : hint_default_black, filter_linear;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec3 glow = vec3(0.0);
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform float normal_depth = 0.0;
uniform float light_scale = 1.0;

void fragment() {
	vec2 uv = UV * uv_scale + uv_offset;
	vec3 color = texture(albedo_map, uv).rgb * albedo_color.rgb;
	ALBEDO = color;
	ROUGHNESS = roughness * texture(roughness_map, uv).g;
	METALLIC = metallic * texture(metallic_map, uv).b;
	NORMAL_MAP = texture(normal_map, uv).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	// Карта записана с гаммой 2.2 и делителем light_scale (см. bake_lightmap в interior_home.py).
	vec3 baked = pow(texture(lightmap, UV2).rgb, vec3(2.2)) * light_scale;
	EMISSION = color * baked + glow;
}
