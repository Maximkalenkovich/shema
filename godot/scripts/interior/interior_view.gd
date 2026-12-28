class_name InteriorView
extends Node3D
## Интерьер от первого лица из glb, собранного в tools/blender.
## Свойства объектов приходят в extras: proxy, collider, interact, spawn, unlit, lightmapScale.

signal target_changed(id: String)
signal interacted(id: String)
signal capture_changed(captured: bool)

const EYE_HEIGHT := 1.62
const PLAYER_RADIUS := 0.28
const WALK_SPEED := 2.4
const RUN_SPEED := 4.2
const MOUSE_SENSITIVITY := 0.0022
const MAX_PITCH := PI / 2 - 0.05
const REACH := 2.3
const SKY := Color("c4d8ec")
const EXPOSURE := 1.1
const LAYER_SOLID := 1
const LAYER_INTERACT := 2

var target := ""
var _model_path: String
var _lightmap_path: String
var _player := CharacterBody3D.new()
var _camera := Camera3D.new()
var _pitch := 0.0


func _init(model_path: String, lightmap_path: String) -> void:
	_model_path = model_path
	_lightmap_path = lightmap_path


func _ready() -> void:
	var model: Node3D = load(_model_path).instantiate()
	add_child(model)
	var lightmap: Texture2D = load(_lightmap_path)
	_add_player()
	for node in model.find_children("*", "", true, false):
		_setup_node(node, lightmap)
	_add_environment()
	capture()


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		release()


func is_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func capture() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	capture_changed.emit(true)


func release() -> void:
	if not is_captured():
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_target("")
	capture_changed.emit(false)


func _unhandled_input(event: InputEvent) -> void:
	if not is_captured():
		var click := event as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			capture()
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		_player.rotate_y(-motion.relative.x * MOUSE_SENSITIVITY)
		_pitch = clampf(_pitch - motion.relative.y * MOUSE_SENSITIVITY, -MAX_PITCH, MAX_PITCH)
		_camera.rotation.x = _pitch
	elif event.is_action_pressed("ui_cancel"):
		release()
	else:
		var key := event as InputEventKey
		if key != null and key.pressed and not key.echo and key.physical_keycode == KEY_E:
			if target != "":
				interacted.emit(target)


func _physics_process(_delta: float) -> void:
	if not is_captured():
		_player.velocity = Vector3.ZERO
		return
	var input := Vector2(
		_axis([KEY_D, KEY_RIGHT]) - _axis([KEY_A, KEY_LEFT]),
		_axis([KEY_S, KEY_DOWN]) - _axis([KEY_W, KEY_UP])
	)
	var speed := RUN_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else WALK_SPEED
	var direction := _player.basis * Vector3(input.x, 0, input.y)
	_player.velocity = direction.normalized() * speed if input != Vector2.ZERO else Vector3.ZERO
	_player.move_and_slide()
	_player.position.y = 0.0
	_update_target()


static func _axis(keys: Array[Key]) -> float:
	for key in keys:
		if Input.is_physical_key_pressed(key):
			return 1.0
	return 0.0


func _update_target() -> void:
	var from := _camera.global_position
	var query := PhysicsRayQueryParameters3D.create(
		from, from - _camera.global_basis.z * REACH, LAYER_SOLID | LAYER_INTERACT
	)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	_set_target(hit.collider.get_meta("interact", "") if not hit.is_empty() else "")


func _set_target(id: String) -> void:
	if id != target:
		target = id
		target_changed.emit(id)


func _setup_node(node: Node, lightmap: Texture2D) -> void:
	var extras: Dictionary = node.get_meta("extras", {})
	var mesh := node as MeshInstance3D
	if extras.get("proxy", false):
		_add_proxy_body(mesh, extras)
	elif extras.get("spawn", false):
		var spawn := node as Node3D
		_player.position = Vector3(spawn.global_position.x, 0, spawn.global_position.z)
		_player.rotation.y = spawn.global_rotation.y
	elif mesh != null and extras.has("lightmapScale"):
		_apply_lightmap(mesh, lightmap, extras.lightmapScale)
	elif mesh != null:
		_make_unlit(mesh)


## Свет запечён в Blender (прямой и отражённый). Освещённость умножается на цвет материала,
## поэтому материалы без освещения в движке выглядят как рендер Cycles.
static func _apply_lightmap(mesh: MeshInstance3D, lightmap: Texture2D, scale: float) -> void:
	for index in mesh.get_surface_override_material_count():
		var material := mesh.get_active_material(index).duplicate() as StandardMaterial3D
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if material.emission_enabled:
			material.albedo_color = _boost(material.emission, material.emission_energy_multiplier)
		else:
			material.albedo_color = _boost(material.albedo_color, scale)
			material.detail_enabled = true
			material.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
			material.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
			material.detail_albedo = lightmap
		mesh.set_surface_override_material(index, material)


static func _make_unlit(mesh: MeshInstance3D) -> void:
	for index in mesh.get_surface_override_material_count():
		var material := mesh.get_active_material(index).duplicate() as StandardMaterial3D
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.set_surface_override_material(index, material)


## Цвет материала задан в sRGB: усиление считается в линейном пространстве.
static func _boost(color: Color, factor: float) -> Color:
	var linear := color.srgb_to_linear()
	var boosted := Color(linear.r * factor, linear.g * factor, linear.b * factor, color.a)
	return boosted.linear_to_srgb()


func _add_proxy_body(proxy: MeshInstance3D, extras: Dictionary) -> void:
	proxy.visible = false
	var layers := 0
	if extras.get("collider", false):
		layers |= LAYER_SOLID
	if extras.has("interact"):
		layers |= LAYER_INTERACT
	if layers == 0:
		return
	var box := proxy.global_transform * proxy.get_aabb()
	var shape := BoxShape3D.new()
	shape.size = box.size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.collision_layer = layers
	body.collision_mask = 0
	body.position = box.get_center()
	body.set_meta("interact", extras.get("interact", ""))
	body.add_child(collision)
	add_child(body)


func _add_player() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = PLAYER_RADIUS
	shape.height = 1.5
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = 0.95
	_player.add_child(collision)
	_player.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	_player.collision_layer = 0
	_player.collision_mask = LAYER_SOLID
	_camera.position.y = EYE_HEIGHT
	_camera.fov = 70
	_camera.near = 0.05
	_player.add_child(_camera)
	add_child(_player)
	_camera.make_current()


func _add_environment() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = EXPOSURE
	environment.glow_enabled = true
	environment.glow_hdr_threshold = 1.0
	environment.glow_intensity = 0.4
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
