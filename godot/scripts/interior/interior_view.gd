class_name InteriorView
extends Node3D
## Интерьер из glb, собранного в tools/blender. Вид от первого лица: если передана внешность
## героя, камера стоит в его глазах и, опустив взгляд, видно своё тело. Шея с головой сжаты
## в точку у воротника, а причёска не надета, чтобы камера не смотрела изнутри черепа.
## Свойства объектов приходят в extras: proxy, collider, interact, spawn, lightmapScale.
## Видимое без lightmapScale (двор и дома за окном) рисуется без освещения.

signal target_changed(id: String)
signal interacted(id: String)
signal capture_changed(captured: bool)

const EYE_HEIGHT := 1.62
const PLAYER_RADIUS := 0.28
const WALK_SPEED := 2.4
const RUN_SPEED := 4.2
const MOUSE_SENSITIVITY := 0.0022
const MAX_PITCH := PI / 2 - 0.05
## Ниже взгляд упирается в вырез воротника, где спрятана шея.
const MIN_PITCH := -1.2
const REACH := 2.3
const SKY := Color("c4d8ec")
const EXPOSURE := 1.1
const LAYER_SOLID := 1
const LAYER_INTERACT := 2
const DOOR_ID := "door"
const GUEST_FROM_DOOR := 0.6
const GUEST_DISTANCE := 1.5
const STEP_BACK_STEP := 0.1
const SOFA_PROXY := "proxy_loungeSofa"
const NECK_BONE := "neck_01"
const HIDDEN_NECK := 0.001
## Глаза относительно основания шеи, в метрах.
const EYE_ABOVE_NECK := 0.19
const EYE_FORWARD := 0.08
const MOTIONS := "res://assets/characters/quaternius/UAL1_Standard.glb"
const IDLE := "Idle"
const WALK := "Walk"
const RUN := "Jog_Fwd"

var target := ""
var _model_path: String
var _lightmap_path: String
var _hero_look: Dictionary
var _avatar: Actor
var _motion := ""
var _player := CharacterBody3D.new()
var _pivot := Node3D.new()
var _camera := Camera3D.new()
var _player_shape := CollisionShape3D.new()
var _pitch := 0.0
var _door := Vector3.ZERO
var _proxies: Dictionary[String, AABB] = {}
var _cinematic := false


## hero_look — Appearance.look; без него тела не видно, камера на высоте EYE_HEIGHT.
func _init(model_path: String, lightmap_path: String, hero_look := {}) -> void:
	_model_path = model_path
	_lightmap_path = lightmap_path
	_hero_look = hero_look


func _ready() -> void:
	var model: Node3D = load(_model_path).instantiate()
	add_child(model)
	var lightmap: Texture2D = load(_lightmap_path)
	_add_player()
	for node in model.find_children("*", "", true, false):
		_setup_node(node, lightmap)
	_add_environment()
	if not _hero_look.is_empty():
		_avatar = make_avatar(_hero_look)
		add_child(_avatar)
		_sync_avatar()
		_set_motion(IDLE)
	capture()


## Тело героя для вида из его глаз: без причёски, шея с головой спрятаны.
static func make_avatar(look: Dictionary) -> Actor:
	var avatar := DateScene.make_actor(look, DateScene.HERO_HEIGHT)
	var no_parts: Array[String] = []
	avatar.parts = no_parts
	avatar.bone_scales[NECK_BONE] = HIDDEN_NECK
	return avatar


## Где глаза у тела из make_avatar; Vector3.INF, если у модели нет шеи.
static func eyes_of(avatar: Actor, forward: Vector3) -> Vector3:
	var neck := avatar.bone_global_position(NECK_BONE)
	if neck == Vector3.INF:
		return Vector3.INF
	return neck + Vector3.UP * EYE_ABOVE_NECK + forward * EYE_FORWARD


func _process(_delta: float) -> void:
	_place_eyes()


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


## Гостья заходит в квартиру и встаёт у двери, герой и она поворачиваются друг к другу.
func show_guest(cast: Dictionary) -> Actor:
	var guest := DateScene.make_actor(cast.guest, DateScene.GUEST_HEIGHT)
	guest.play(cast.animations, cast.idle)
	var inward := Vector3(_player.position.x, 0, _player.position.z) - _door
	if inward.length() < 0.01:
		inward = Vector3.BACK
	inward = inward.normalized()
	guest.position = _door + inward * GUEST_FROM_DOOR
	add_child(guest)
	_step_back(guest.position, inward)
	guest.look_at(_player.position, Vector3.UP, true)
	_player.look_at(guest.position, Vector3.UP)
	_pitch = 0.0
	_pivot.rotation.x = 0.0
	_sync_avatar()
	_set_motion(IDLE)
	return guest


## Герой отходит от гостьи, чтобы она была видна целиком, но только на свободное место:
## внутри мебели капсула застревает и герой больше не может ходить.
func _step_back(guest_position: Vector3, inward: Vector3) -> void:
	var current := _player.position.distance_to(guest_position)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _player_shape.shape
	query.collision_mask = LAYER_SOLID
	var space := get_world_3d().direct_space_state
	var distance := GUEST_DISTANCE
	while distance > current:
		var spot := guest_position + inward * distance
		query.transform = Transform3D(Basis(), spot + _player_shape.position)
		if space.intersect_shape(query, 1).is_empty():
			_player.position = spot
			return
		distance -= STEP_BACK_STEP


## Кат-сцена свидания: герой не ходит и не взаимодействует, смотрит камерой сцены.
func start_date(cast: Dictionary) -> DateScene:
	var date := DateScene.new(cast, _proxies.get(SOFA_PROXY, AABB()))
	add_child(date)
	_cinematic = true
	_set_target("")
	if _avatar != null:
		_avatar.visible = false
	return date


func end_date(date: DateScene) -> void:
	date.queue_free()
	_cinematic = false
	if _avatar != null:
		_avatar.visible = true
	_camera.make_current()


## Герой стоит там же, где капсула игрока, и смотрит туда же, куда камера.
func _sync_avatar() -> void:
	if _avatar == null:
		return
	_avatar.position = _player.position
	_avatar.rotation.y = _player.rotation.y + PI


## Глаза следуют за шеей в анимации: при ходьбе и наклонах камера не уходит внутрь тела.
func _place_eyes() -> void:
	var forward := -_player.global_basis.z
	var eyes := eyes_of(_avatar, forward) if _avatar != null else Vector3.INF
	if eyes == Vector3.INF:
		_pivot.position = Vector3.UP * EYE_HEIGHT
	else:
		_pivot.global_position = eyes


func _set_motion(motion: String) -> void:
	if _avatar != null and motion != _motion:
		_motion = motion
		_avatar.play(MOTIONS, motion)


func _unhandled_input(event: InputEvent) -> void:
	if not is_captured():
		var click := event as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			capture()
		return
	if _cinematic:
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		_player.rotate_y(-motion.relative.x * MOUSE_SENSITIVITY)
		_pitch = clampf(_pitch - motion.relative.y * MOUSE_SENSITIVITY, MIN_PITCH, MAX_PITCH)
		_pivot.rotation.x = _pitch
	elif event.is_action_pressed("ui_cancel"):
		release()
	else:
		var key := event as InputEventKey
		if key == null or not key.pressed or key.echo:
			return
		if key.physical_keycode == KEY_E and target != "":
			interacted.emit(target)


func _physics_process(_delta: float) -> void:
	if _cinematic or not is_captured():
		_player.velocity = Vector3.ZERO
		_set_motion(IDLE)
		return
	var input := Vector2(
		_axis([KEY_D, KEY_RIGHT]) - _axis([KEY_A, KEY_LEFT]),
		_axis([KEY_S, KEY_DOWN]) - _axis([KEY_W, KEY_UP])
	)
	var running := Input.is_physical_key_pressed(KEY_SHIFT)
	var speed := RUN_SPEED if running else WALK_SPEED
	var direction := (_player.basis * Vector3(input.x, 0, input.y)).normalized()
	var moving := input != Vector2.ZERO
	_player.velocity = direction * speed if moving else Vector3.ZERO
	_player.move_and_slide()
	_player.position.y = 0.0
	_sync_avatar()
	_set_motion((RUN if running else WALK) if moving else IDLE)
	_update_target()


static func _axis(keys: Array[Key]) -> float:
	for key in keys:
		if Input.is_physical_key_pressed(key):
			return 1.0
	return 0.0


## Луч идёт из глаз по прицелу на длину вытянутой руки.
func _update_target() -> void:
	var from := _camera.global_position
	var query := PhysicsRayQueryParameters3D.create(
		from, from - _camera.global_basis.z * REACH, LAYER_SOLID | LAYER_INTERACT
	)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_set_target("")
	else:
		_set_target(hit.collider.get_meta("interact", ""))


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
	var box := proxy.global_transform * proxy.get_aabb()
	_proxies[String(proxy.name)] = box
	var layers := 0
	if extras.get("collider", false):
		layers |= LAYER_SOLID
	if extras.has("interact"):
		layers |= LAYER_INTERACT
	if layers == 0:
		return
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
	if extras.get("interact", "") == DOOR_ID:
		_door = Vector3(box.get_center().x, 0, box.get_center().z)


func _add_player() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = PLAYER_RADIUS
	shape.height = 1.5
	_player_shape.shape = shape
	_player_shape.position.y = 0.95
	_player.add_child(_player_shape)
	_player.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	_player.collision_layer = 0
	_player.collision_mask = LAYER_SOLID
	_camera.fov = 70
	_camera.near = 0.05
	_pivot.position = Vector3.UP * EYE_HEIGHT
	_player.add_child(_pivot)
	_pivot.add_child(_camera)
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
