class_name CitySky
extends Node3D
## День и ночь по игровым часам: солнце, луна, цвета неба и дымки, сила ночных огней.

const SUNRISE := 6.0
const SUNSET := 20.0
const NOON_ANGLE := 58.0
const MIDNIGHT_ANGLE := -32.0
## Луна светит с юго-запада, чтобы фасады к камере не проваливались в черноту.
const MOON_ANGLES := Vector2(-48.0, -35.0)
## Луна на небе видна с камеры, которая смотрит на север.
const MOON_IN_SKY := Vector3(0.35, 0.3, -0.89)

## Высота солнца в градусах → [верх неба, горизонт, солнце, сила солнца, рассеянный свет, сила].
const KEYS := [
	[-12.0, "#04060f", "#151a30", "#9fb4e8", 0.12, "#3b4a78", 0.34],
	[-4.0, "#101a3e", "#5b3f63", "#9fb4e8", 0.12, "#54507e", 0.42],
	[1.0, "#2c437f", "#e8794a", "#ff8a4a", 0.6, "#7f7ba6", 0.6],
	[9.0, "#4a78b8", "#f5b377", "#ffbd80", 1.35, "#9aa3bd", 0.6],
	[24.0, "#3f7fd0", "#c3d5e2", "#ffe3bd", 1.6, "#a9bdd6", 0.62],
	[60.0, "#2f72cc", "#b9d3e8", "#fff3df", 1.75, "#aac3e0", 0.65],
]

var night := 0.0
var _light := DirectionalLight3D.new()
var _environment := Environment.new()
var _sky_material := ShaderMaterial.new()


func _ready() -> void:
	_sky_material.shader = load(CityMeshes.SHADERS + "sky.gdshader")
	_sky_material.set_shader_parameter("moon_direction", MOON_IN_SKY.normalized())
	var sky := Sky.new()
	sky.sky_material = _sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	_environment.tonemap_exposure = 0.92
	_environment.adjustment_enabled = true
	_environment.adjustment_saturation = 1.04
	_environment.adjustment_contrast = 1.04
	_environment.ssao_enabled = true
	_environment.ssao_radius = 2.5
	_environment.ssao_intensity = 2.2
	_environment.ssao_light_affect = 0.25
	_environment.glow_enabled = true
	_environment.glow_intensity = 0.6
	_environment.glow_bloom = 0.03
	_environment.glow_hdr_threshold = 1.0
	_environment.fog_enabled = true
	_environment.fog_sky_affect = 0.0
	_environment.fog_aerial_perspective = 0.35
	var world := WorldEnvironment.new()
	world.environment = _environment
	add_child(world)
	_light.shadow_enabled = true
	_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_light.directional_shadow_blend_splits = true
	_light.shadow_bias = 0.08
	_light.shadow_normal_bias = 1.5
	add_child(_light)


## Высота солнца над горизонтом в градусах.
static func sun_angle(hour: float) -> float:
	if hour >= SUNRISE and hour <= SUNSET:
		return NOON_ANGLE * sin(PI * (hour - SUNRISE) / (SUNSET - SUNRISE))
	var dark := fposmod(hour - SUNSET, 24.0) / (24.0 - SUNSET + SUNRISE)
	return MIDNIGHT_ANGLE * sin(PI * dark)


## 0 днём, 1 в темноте: огни загораются на закате.
static func night_factor(hour: float) -> float:
	return 1.0 - smoothstep(-5.0, 9.0, sun_angle(hour))


func update(hour: float, view_distance: float) -> void:
	var angle := sun_angle(hour)
	night = night_factor(hour)
	var colors := _colors(angle)
	# Солнце идёт с востока через юг на запад.
	var way := clampf((hour - SUNRISE) / (SUNSET - SUNRISE), 0.0, 1.0)
	var azimuth := lerpf(PI / 2, -PI / 2, way)
	var height := deg_to_rad(angle)
	var to_sun := Vector3(
		sin(azimuth) * cos(height), sin(height), cos(azimuth) * cos(height) + 0.25
	)
	to_sun = to_sun.normalized()
	if angle > -1.0:
		_light.look_at_from_position(Vector3.ZERO, -to_sun.max(Vector3(-1, 0.05, -1)))
	else:
		_light.rotation_degrees = Vector3(MOON_ANGLES.x, MOON_ANGLES.y, 0)
	_light.light_color = colors[2]
	# В сумерках источник меняется с солнца на луну: в этот миг свет приглушён.
	_light.light_energy = colors[3] * (0.25 + 0.75 * smoothstep(0.0, 3.0, absf(angle + 1.0)))
	_light.directional_shadow_max_distance = clampf(view_distance * 2.4, 250.0, 2600.0)
	_sky_material.set_shader_parameter("top_color", colors[0])
	_sky_material.set_shader_parameter("horizon_color", colors[1])
	_sky_material.set_shader_parameter("sun_color", colors[2])
	_sky_material.set_shader_parameter("sun_direction", to_sun)
	_sky_material.set_shader_parameter("night", night)
	_environment.ambient_light_color = colors[4]
	_environment.ambient_light_energy = colors[5]
	# Издалека дымка реже, иначе общий план города тонет в молоке.
	_environment.fog_density = minf(0.00022, 0.09 / view_distance)
	_environment.fog_light_color = (colors[1] as Color).lerp(colors[4], 0.4)
	_environment.fog_light_energy = lerpf(0.8, 0.55, night)
	_environment.fog_sun_scatter = 0.06 * (1.0 - night)


static func _colors(angle: float) -> Array:
	var next := 1
	while next < KEYS.size() - 1 and angle > KEYS[next][0]:
		next += 1
	var a: Array = KEYS[next - 1]
	var b: Array = KEYS[next]
	var t := clampf((angle - a[0]) / (b[0] - a[0]), 0.0, 1.0)
	return [
		Color(String(a[1])).lerp(Color(String(b[1])), t),
		Color(String(a[2])).lerp(Color(String(b[2])), t),
		Color(String(a[3])).lerp(Color(String(b[3])), t),
		lerpf(a[4], b[4], t),
		Color(String(a[5])).lerp(Color(String(b[5])), t),
		lerpf(a[6], b[6], t),
	]
