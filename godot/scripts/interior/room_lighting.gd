class_name RoomLighting
extends RefCounted
## Свет квартиры. Комната: карта света (небо, солнце, отражения) плюс прямой свет ламп.
## Подвижная мебель и персонажи: те же лампы, солнце из окон и ровная подсветка.

const SKY := Color("c4d8ec")
const EXPOSURE := 1.3
const SHADER := preload("res://shaders/lightmapped.gdshader")
const LAYER_DYNAMIC := 1
## Комната на своём слое: солнце и свет у персонажей для неё уже в карте или не нужны.
const LAYER_ROOM := 2
## Ватты точечной лампы Blender → light_energy при затухании 1/d².
const WATTS_TO_ENERGY := 1.0 / (4.0 * PI * PI)
const LAMP_RANGE := 9.0
## Солнце и окна из setup_world() и WINDOWS в tools/blender/interior_home.py.
const SUN_ENERGY := 1.3
const SUN_COLOR := Color("ffe2bd")
const SUN_ROTATION := Vector3(46.0, 0.0, 205.0)
const WINDOW_CENTERS: Array[Vector3] = [Vector3(2.85, 1.7, -5.6), Vector3(4.75, 1.7, -5.6)]


static func apply_lightmap(mesh: MeshInstance3D, lightmap: Texture2D, scale: float) -> void:
	mesh.layers = LAYER_ROOM
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	for index in mesh.get_surface_override_material_count():
		var source := mesh.get_active_material(index) as BaseMaterial3D
		if source != null:
			mesh.set_surface_override_material(index, _lightmapped(source, lightmap, scale))


static func _lightmapped(
	source: BaseMaterial3D, lightmap: Texture2D, scale: float
) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("albedo_color", source.albedo_color)
	material.set_shader_parameter("albedo_map", source.albedo_texture)
	material.set_shader_parameter("roughness", source.roughness)
	material.set_shader_parameter("roughness_map", source.roughness_texture)
	material.set_shader_parameter("metallic", source.metallic)
	material.set_shader_parameter("metallic_map", source.metallic_texture)
	material.set_shader_parameter("uv_scale", Vector2(source.uv1_scale.x, source.uv1_scale.y))
	material.set_shader_parameter("uv_offset", Vector2(source.uv1_offset.x, source.uv1_offset.y))
	material.set_shader_parameter("lightmap", lightmap)
	material.set_shader_parameter("light_scale", scale)
	if source.normal_enabled:
		material.set_shader_parameter("normal_map", source.normal_texture)
		material.set_shader_parameter("normal_depth", source.normal_scale)
	if source.emission_enabled:
		var glow := source.emission.srgb_to_linear() * source.emission_energy_multiplier
		material.set_shader_parameter("glow", Vector3(glow.r, glow.g, glow.b))
	return material


static func make_unlit(mesh: MeshInstance3D) -> void:
	for index in mesh.get_surface_override_material_count():
		var material := mesh.get_active_material(index).duplicate() as StandardMaterial3D
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.set_surface_override_material(index, material)


## Плафон стоит вокруг лампы и закрыл бы весь её свет своей тенью. true, если это плафон.
static func skip_lamp_shadow(mesh: MeshInstance3D) -> bool:
	for index in mesh.get_surface_override_material_count():
		var material := mesh.get_active_material(index) as BaseMaterial3D
		if material != null and material.emission_enabled:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			return true
	return false


## Лампа становится дочерней к своей точке, поэтому едет вместе с тумбой.
static func add_lamp(anchor: Node3D, watts: float, color: Color) -> void:
	var lamp := OmniLight3D.new()
	lamp.light_color = color
	lamp.light_energy = watts * WATTS_TO_ENERGY
	lamp.omni_range = LAMP_RANGE
	lamp.omni_attenuation = 2.0
	lamp.light_specular = 0.4
	lamp.shadow_enabled = true
	lamp.shadow_blur = 1.6
	anchor.add_child(lamp)


static func add_environment(parent: Node3D) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = EXPOSURE
	environment.glow_enabled = true
	environment.glow_hdr_threshold = 1.0
	environment.glow_intensity = 0.45
	environment.ssao_enabled = true
	environment.ssao_radius = 0.6
	environment.ssao_intensity = 1.6
	environment.ssao_light_affect = 0.35
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.03
	environment.adjustment_saturation = 1.0
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("fff1dd")
	environment.ambient_light_energy = 0.4
	var world := WorldEnvironment.new()
	world.environment = environment
	parent.add_child(world)
	_add_daylight(parent)


static func _add_daylight(parent: Node3D) -> void:
	var sun := DirectionalLight3D.new()
	sun.light_color = SUN_COLOR
	sun.light_energy = SUN_ENERGY
	sun.light_cull_mask = LAYER_DYNAMIC
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 14.0
	parent.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, _sun_direction())
	for center in WINDOW_CENTERS:
		var window := SpotLight3D.new()
		window.light_color = SKY
		window.light_energy = 1.6
		window.light_specular = 0.2
		window.light_cull_mask = LAYER_DYNAMIC
		window.spot_range = 5.5
		window.spot_angle = 75.0
		window.position = center
		window.rotation.y = PI
		parent.add_child(window)


## Направление лучей: ось −Z солнца в Blender (Euler XYZ), переведённая в оси Godot.
static func _sun_direction() -> Vector3:
	var tilt := deg_to_rad(SUN_ROTATION.x)
	var turn := deg_to_rad(SUN_ROTATION.z)
	var ray := Vector3(0, sin(tilt), -cos(tilt)).rotated(Vector3.BACK, turn)
	return Vector3(ray.x, ray.z, -ray.y)
