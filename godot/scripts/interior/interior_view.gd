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
const LAYER_SOLID := 1
const LAYER_INTERACT := 2
const DOOR_ID := "door"
const GUEST_FROM_DOOR := 0.6
const GUEST_DISTANCE := 1.5
const STEP_BACK_STEP := 0.1
const SOFA_PROXY := "proxy_loungeSofa"
const BED_PROXY := "proxy_bedSingle"
const NECK_BONE := "neck_01"
const HIDDEN_NECK := 0.001
## Глаза относительно основания шеи, в метрах.
const EYE_ABOVE_NECK := 0.19
const EYE_FORWARD := 0.08
const MOTIONS := "res://assets/characters/quaternius/UAL1_Standard.glb"
const IDLE := "Idle"
const WALK := "Walk"
const RUN := "Jog_Fwd"
const SIT := "Sitting_Idle"
const HOLD_POS := Vector3(0.22, -0.16, -0.5)
const HOLD_ROT := Vector3(0.18, PI - 0.35, 0.0)
const DROP_DISTANCE := 0.6
const DROP_GAP := 0.01
## Предметы выше этого над мебелью уже не считаются лежащими на ней.
const RIDE_HEIGHT := 0.7
const FLOOR_CLEARANCE := 0.05
const LAPTOP := "laptop"
const MOVABLES := [
	"bedSingle",
	"cabinetBedDrawerTable",
	"desk",
	"chairDesk",
	"loungeSofa",
	"tableCoffee",
	"cabinetTelevision",
]
const LAYOUT_PATH := "user://furniture_layout.json"
const PROPS_KEY := "props"
const ROOM_RECT := Rect2(0.0, -5.7, 7.6, 5.7)
const DOOR_RECT := Rect2(0.45, -0.05, 1.05, 0.4)
const GRAB_MIN := 0.7
const GRAB_MAX := 2.4
const VALID_COLOR := Color(0.2, 0.9, 0.35, 0.25)
const INVALID_COLOR := Color(0.95, 0.2, 0.2, 0.32)

var target := ""
var sitting := false
var carried: RoomProp
var prop_target: RoomProp
var move_target := ""
var held_piece := ""
var held_valid := false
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
var _stand_pos := Vector3.ZERO
var _props: Array[RoomProp] = []
var _riders: Array[RoomProp] = []
var _held_rot := 0.0
var _held_home := Transform3D.IDENTITY
var _piece_roots: Dictionary = {}
var _piece_boxes: Dictionary = {}
var _piece_body_map: Dictionary = {}
var _solid_proxies: Dictionary = {}
var _bounds_mesh := MeshInstance3D.new()
var _bounds_mat := StandardMaterial3D.new()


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
	var nodes := model.find_children("*", "", true, false)
	for node in nodes:
		_setup_node(node, lightmap)
	for node in nodes:
		var extras: Dictionary = node.get_meta("extras", {})
		if extras.has("physics"):
			var prop := RoomProp.new()
			add_child(prop)
			prop.setup(node as Node3D, extras)
			_props.append(prop)
	_add_floor()
	_load_layout()
	_setup_bounds_indicator()
	RoomLighting.add_environment(self)
	if not _hero_look.is_empty():
		_avatar = make_avatar(_hero_look)
		add_child(_avatar)
		# Голова у тела спрятана, поэтому его тень выглядела бы безголовой.
		for part: GeometryInstance3D in _avatar.find_children(
			"*", "GeometryInstance3D", true, false
		):
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	_save_layout()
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
	elif event.is_action_pressed("ui_cancel") and not event.is_echo():
		if held_piece != "":
			_cancel_grab()
		else:
			release()
	else:
		var key := event as InputEventKey
		if key == null or not key.pressed or key.echo:
			return
		if key.physical_keycode == KEY_E:
			if target != "":
				interacted.emit(target)
			elif carried != null and carried.use != "":
				interacted.emit(carried.use)
		elif key.physical_keycode == KEY_F:
			_handle_secondary()
		elif key.physical_keycode == KEY_G:
			_toggle_grab()
		elif key.physical_keycode == KEY_R and held_piece != "":
			_held_rot += PI / 4


func _handle_secondary() -> void:
	if sitting:
		stand_up()
	elif carried != null:
		drop_prop()
	elif prop_target != null and held_piece == "":
		take_prop(prop_target)
	elif target == "bed":
		sit_on_bed()


func sit_on_bed() -> void:
	var bed: AABB = _proxies.get(BED_PROXY, AABB())
	if bed.size == Vector3.ZERO or sitting:
		return
	_stand_pos = _player.position
	sitting = true
	_player.position = Vector3(bed.end.x + 0.05, 0.0, bed.get_center().z)
	_player.rotation.y = -PI / 2
	_sync_avatar()
	_set_motion(SIT)
	target_changed.emit(target)


func stand_up() -> void:
	if not sitting:
		return
	sitting = false
	_player.position = _stand_pos
	_sync_avatar()
	_set_motion(IDLE)
	target_changed.emit(target)


## [F]: взять предмет под прицелом или поставить тот, что в руках.
func take_prop(prop: RoomProp) -> void:
	carried = prop
	prop.set_active(false)
	prop.reparent(_camera)
	prop.position = HOLD_POS - Vector3.UP * prop.size.y / 2
	prop.rotation = HOLD_ROT
	_set_prop_target(null)
	target_changed.emit(target)


## Ставит на поверхность под прицелом, а если её нет — отпускает, и предмет падает.
func drop_prop() -> void:
	var prop := carried
	carried = null
	prop.reparent(self)
	var from := _camera.global_position
	var forward := -_camera.global_basis.z
	var query := PhysicsRayQueryParameters3D.create(
		from, from + forward * REACH, RoomProp.LAYER_SUPPORT | RoomProp.LAYER_PROP
	)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var spot := from + forward * DROP_DISTANCE
	if not hit.is_empty():
		var up: float = (hit.normal as Vector3).y
		var gap := DROP_GAP if up > 0.7 else maxf(prop.size.x, prop.size.z) / 2 + DROP_GAP
		spot = hit.position + (hit.normal as Vector3) * gap
	prop.global_transform = Transform3D(Basis(Vector3.UP, _player.rotation.y + PI), spot)
	prop.set_active(true)
	target_changed.emit(target)


func _physics_process(_delta: float) -> void:
	_return_lost_props()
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
	if sitting:
		if moving:
			stand_up()
		else:
			_player.velocity = Vector3.ZERO
			_set_motion(SIT)
			_update_target()
			return
	_player.velocity = direction * speed if moving else Vector3.ZERO
	_player.move_and_slide()
	_player.position.y = 0.0
	_sync_avatar()
	_set_motion((RUN if running else WALK) if moving else IDLE)
	if held_piece != "":
		_refresh_held()
	_update_target()


static func _axis(keys: Array[Key]) -> float:
	for key in keys:
		if Input.is_physical_key_pressed(key):
			return 1.0
	return 0.0


## Луч идёт из глаз по прицелу на длину вытянутой руки.
func _update_target() -> void:
	var from := _camera.global_position
	var to := from - _camera.global_basis.z * REACH
	var space := get_world_3d().direct_space_state
	# Сначала точные формы: коробка дивана выше сиденья и закрыла бы лежащий на нём предмет.
	var exact := space.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, to, RoomProp.LAYER_SUPPORT | RoomProp.LAYER_PROP)
	)
	var prop: RoomProp = null
	if not exact.is_empty() and carried == null:
		prop = exact.collider as RoomProp
	_set_prop_target(prop)
	if prop != null:
		_set_target(prop.use)
		_set_move_target("")
		return
	var query := PhysicsRayQueryParameters3D.create(from, to, LAYER_SOLID | LAYER_INTERACT)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		_set_target("")
		_set_move_target("")
		return
	_set_target(hit.collider.get_meta("interact", ""))
	_set_move_target(String(hit.collider.get_meta("piece", "")))


func _set_prop_target(prop: RoomProp) -> void:
	if prop != prop_target:
		prop_target = prop
		target_changed.emit(target)


func _set_target(id: String) -> void:
	if id != target:
		target = id
		target_changed.emit(id)


func _set_move_target(piece: String) -> void:
	if piece == held_piece:
		piece = ""
	if piece != move_target:
		move_target = piece
		target_changed.emit(target)


func _setup_node(node: Node, lightmap: Texture2D) -> void:
	var extras: Dictionary = node.get_meta("extras", {})
	var mesh := node as MeshInstance3D
	if mesh == null and node.name in MOVABLES:
		_piece_roots[node.name] = node
	if extras.get("proxy", false):
		_add_proxy_body(mesh, extras)
	elif extras.has("light"):
		RoomLighting.add_lamp(node as Node3D, extras.light, Color(String(extras.color)))
	elif extras.get("spawn", false):
		var spawn := node as Node3D
		_player.position = Vector3(spawn.global_position.x, 0, spawn.global_position.z)
		_player.rotation.y = spawn.global_rotation.y
	elif mesh != null and extras.has("lightmapScale"):
		RoomLighting.apply_lightmap(mesh, lightmap, extras.lightmapScale)
	elif mesh != null and _under_movable(mesh):
		RoomLighting.skip_lamp_shadow(mesh)
		_add_support(mesh)
	elif mesh != null and not _is_prop(mesh) and not RoomLighting.skip_lamp_shadow(mesh):
		RoomLighting.make_unlit(mesh)


func _add_proxy_body(proxy: MeshInstance3D, extras: Dictionary) -> void:
	proxy.visible = false
	var box := proxy.global_transform * proxy.get_aabb()
	_proxies[String(proxy.name)] = box
	var layers := 0
	if extras.get("collider", false):
		layers |= LAYER_SOLID
	if extras.has("interact"):
		layers |= LAYER_INTERACT
	_solid_proxies[proxy.name] = bool(extras.get("collider", false))
	if layers == 0:
		return
	# Подвижная мебель держит предметы точной формой (_add_support), остальное — коробкой.
	if layers & LAYER_SOLID and not extras.has("movable"):
		layers |= RoomProp.LAYER_SUPPORT
	var shape := BoxShape3D.new()
	shape.size = box.size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.collision_layer = layers
	body.collision_mask = 0
	body.position = box.get_center()
	body.set_meta("interact", extras.get("interact", ""))
	body.set_meta("layers", layers)
	body.add_child(collision)
	add_child(body)
	_register_piece_body(proxy, extras, body, box)
	if extras.get("interact", "") == DOOR_ID:
		_door = Vector3(box.get_center().x, 0, box.get_center().z)


## Перестановка мебели: клавиша G берёт предмет под прицелом, G ставит, R поворачивает на 45°.
func _under_movable(node: Node) -> bool:
	var current := node.get_parent()
	while current != null:
		if current.name in MOVABLES:
			return true
		current = current.get_parent()
	return false


static func _is_prop(node: Node) -> bool:
	var current := node
	while current != null:
		if (current.get_meta("extras", {}) as Dictionary).has("physics"):
			return true
		current = current.get_parent()
	return false


## Точная форма мебели только для предметов: ноутбук лежит на столешнице, книга на сиденье.
func _add_support(mesh: MeshInstance3D) -> void:
	var collision := CollisionShape3D.new()
	collision.shape = mesh.mesh.create_trimesh_shape()
	var body := StaticBody3D.new()
	body.collision_layer = RoomProp.LAYER_SUPPORT
	body.collision_mask = 0
	body.add_child(collision)
	mesh.add_child(body)


func _add_floor() -> void:
	var shape := BoxShape3D.new()
	shape.size = Vector3(ROOM_RECT.size.x + 2.0, 1.0, ROOM_RECT.size.y + 2.0)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.collision_layer = RoomProp.LAYER_SUPPORT
	body.collision_mask = 0
	var center := ROOM_RECT.get_center()
	body.position = Vector3(center.x, -0.5, center.y)
	body.add_child(collision)
	add_child(body)


## Что лежит на мебели (и стопкой сверху): едет вместе с ней при перестановке.
func _props_on(piece: String) -> Array[RoomProp]:
	var found: Array[RoomProp] = []
	for local_box: AABB in (_piece_boxes.get(piece, {}) as Dictionary).values():
		var box: AABB = (_piece_roots[piece] as Node3D).global_transform * local_box
		box.size.y += RIDE_HEIGHT
		for prop in _props:
			var point := prop.global_position
			var lying := point.y > FLOOR_CLEARANCE and box.has_point(point + Vector3.UP * 0.02)
			if prop != carried and lying and not found.has(prop):
				found.append(prop)
	return found


func _pick_riders(piece: String) -> void:
	_riders = _props_on(piece)
	for prop in _riders:
		prop.set_active(false)
		prop.reparent(_piece_roots[piece] as Node3D)


func _release_riders() -> void:
	for prop in _riders:
		prop.reparent(self)
		prop.set_active(true)
	_riders = []


## Вылетевший за стены предмет возвращается на своё место.
func _return_lost_props() -> void:
	for prop in _props:
		var point := Vector2(prop.global_position.x, prop.global_position.z)
		if prop.freeze or (prop.global_position.y > -0.5 and ROOM_RECT.grow(0.1).has_point(point)):
			continue
		prop.global_transform = prop.home
		prop.set_active(true)


func _register_piece_body(
	proxy: MeshInstance3D, extras: Dictionary, body: StaticBody3D, box: AABB
) -> void:
	var piece := String(extras.get("movable", ""))
	body.set_meta("piece", piece)
	if piece == "":
		return
	if not _piece_boxes.has(piece):
		_piece_boxes[piece] = {}
		_piece_body_map[piece] = {}
	var root := _piece_roots.get(piece) as Node3D
	if root == null:
		return
	var local: AABB = root.global_transform.affine_inverse() * box
	(_piece_boxes[piece] as Dictionary)[proxy.name] = local
	(_piece_body_map[piece] as Dictionary)[proxy.name] = body


func _toggle_grab() -> void:
	if held_piece != "":
		_place_piece()
	elif move_target != "" and not sitting and carried == null:
		_grab_piece(move_target)


func _grab_piece(piece: String) -> void:
	var root := _piece_roots.get(piece) as Node3D
	if root == null:
		return
	held_piece = piece
	_held_home = root.transform
	_held_rot = root.rotation.y
	_pick_riders(piece)
	_set_piece_layers(piece, 0)
	_refresh_held()
	target_changed.emit(target)


func _cancel_grab() -> void:
	var root := _piece_roots.get(held_piece) as Node3D
	if root != null:
		root.transform = _held_home
	_apply_piece_bodies(held_piece)
	_set_piece_layers(held_piece, -1)
	_release_riders()
	held_piece = ""
	_bounds_mesh.visible = false
	target_changed.emit(target)


func _place_piece() -> void:
	if not held_valid:
		return
	var piece := held_piece
	_apply_piece_bodies(piece)
	_set_piece_layers(piece, -1)
	_release_riders()
	held_piece = ""
	_bounds_mesh.visible = false
	_save_layout()
	target_changed.emit(target)


func _set_piece_layers(piece: String, layers: int) -> void:
	for body in (_piece_body_map.get(piece, {}) as Dictionary).values():
		var static_body := body as StaticBody3D
		var original := int(static_body.get_meta("layers", LAYER_SOLID))
		static_body.collision_layer = original if layers < 0 else layers


func _refresh_held() -> void:
	var root := _piece_roots.get(held_piece) as Node3D
	if root == null:
		return
	var point := _held_floor_point()
	root.position = Vector3(point.x, _held_home.origin.y, point.z)
	root.rotation.y = _held_rot
	var valid := _piece_valid(held_piece, root.global_transform)
	if valid != held_valid:
		held_valid = valid
		target_changed.emit(target)
	_update_bounds_indicator(held_piece, root.global_transform, valid)


func _setup_bounds_indicator() -> void:
	_bounds_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bounds_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bounds_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bounds_mat.no_depth_test = false
	var box := BoxMesh.new()
	box.material = _bounds_mat
	_bounds_mesh.mesh = box
	_bounds_mesh.visible = false
	add_child(_bounds_mesh)


func _update_bounds_indicator(piece: String, transform: Transform3D, valid: bool) -> void:
	var boxes := _piece_boxes.get(piece, {}) as Dictionary
	if boxes.is_empty():
		_bounds_mesh.visible = false
		return
	var merged := AABB()
	var first := true
	for local_box in boxes.values():
		var world: AABB = transform * (local_box as AABB)
		merged = world if first else merged.merge(world)
		first = false
	var box := _bounds_mesh.mesh as BoxMesh
	box.size = merged.size + Vector3(0.03, 0.03, 0.03)
	_bounds_mesh.position = merged.get_center()
	_bounds_mat.albedo_color = VALID_COLOR if valid else INVALID_COLOR
	_bounds_mesh.visible = true


func _held_floor_point() -> Vector3:
	var origin := _camera.global_position
	var dir := -_camera.global_basis.z
	var point := origin + dir * GRAB_MAX
	if dir.y < -0.05:
		point = origin + dir * minf(-origin.y / dir.y, 6.0)
	var flat := Vector3(point.x, 0.0, point.z)
	var player := Vector3(_player.position.x, 0.0, _player.position.z)
	var offset := flat - player
	if offset.length() > 0.001:
		flat = player + offset.normalized() * clampf(offset.length(), GRAB_MIN, GRAB_MAX)
	return flat


func _piece_valid(piece: String, transform: Transform3D) -> bool:
	var boxes := _piece_boxes.get(piece, {}) as Dictionary
	var player_point := Vector3(_player.position.x, 1.0, _player.position.z)
	for local_box in boxes.values():
		var world: AABB = transform * (local_box as AABB)
		if world.has_point(player_point):
			return false
		if not _inside_room(world) or _overlaps_solid(world, boxes):
			return false
		for prop in _props:
			if not prop.freeze and world.intersects(prop.world_box().grow(-RoomProp.MIN_SIDE / 3)):
				return false
	return true


func _inside_room(world: AABB) -> bool:
	return (
		world.position.x >= ROOM_RECT.position.x + 0.02
		and world.position.z >= ROOM_RECT.position.y + 0.02
		and world.end.x <= ROOM_RECT.end.x - 0.02
		and world.end.z <= ROOM_RECT.end.y - 0.02
	)


func _overlaps_solid(world: AABB, own_boxes: Dictionary) -> bool:
	var door_box := AABB(
		Vector3(DOOR_RECT.position.x, 0, DOOR_RECT.position.y),
		Vector3(DOOR_RECT.size.x, 3.0, DOOR_RECT.size.y),
	)
	if world.intersects(door_box.grow(-0.02)):
		return true
	for proxy_name in _proxies.keys():
		if own_boxes.has(proxy_name) or not _solid_proxies.get(proxy_name, false):
			continue
		if world.intersects((_proxies[proxy_name] as AABB).grow(-0.02)):
			return true
	return false


func _apply_piece_bodies(piece: String) -> void:
	var root := _piece_roots.get(piece) as Node3D
	if root == null:
		return
	var boxes := _piece_boxes.get(piece, {}) as Dictionary
	var body_map := _piece_body_map.get(piece, {}) as Dictionary
	for proxy_name in boxes.keys():
		var world: AABB = root.global_transform * (boxes[proxy_name] as AABB)
		_proxies[proxy_name] = world
		var body := body_map.get(proxy_name) as StaticBody3D
		if body == null:
			continue
		var local: AABB = boxes[proxy_name]
		body.global_transform = root.global_transform * Transform3D(Basis(), local.get_center())
		var shape := (body.get_child(0) as CollisionShape3D).shape as BoxShape3D
		shape.size = local.size


## Расстановка пишется в user://, чтобы переживать перезапуск игры.
func _save_layout() -> void:
	var data := {}
	for piece in _piece_roots.keys():
		var root := _piece_roots[piece] as Node3D
		data[piece] = {
			"p": [root.position.x, root.position.y, root.position.z],
			"r": root.rotation.y,
		}
	var props := {}
	for prop in _props:
		if prop != carried and not prop.freeze:
			props[prop.id] = var_to_str(prop.transform)
	data[PROPS_KEY] = props
	var file := FileAccess.open(LAYOUT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data))


func _load_layout() -> void:
	if not FileAccess.file_exists(LAYOUT_PATH):
		return
	var file := FileAccess.open(LAYOUT_PATH, FileAccess.READ)
	if file == null:
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return
	var homes := {}
	for piece in (data as Dictionary).keys():
		var root := _piece_roots.get(piece) as Node3D
		var raw: Variant = (data as Dictionary)[piece]
		var point: Variant = (
			(raw as Dictionary).get("p", []) if typeof(raw) == TYPE_DICTIONARY else []
		)
		if root == null or typeof(point) != TYPE_ARRAY or (point as Array).size() != 3:
			continue
		homes[piece] = root.transform
		var moved := Vector3(float(point[0]), root.position.y, float(point[2]))
		var turn := float((raw as Dictionary).get("r", 0.0))
		_move_piece(piece, Transform3D(Basis(Vector3.UP, turn), moved))
	# Планировка могла измениться после сохранения: что теперь не влезает, встаёт на своё место.
	for piece: String in homes:
		if not _piece_valid(piece, (_piece_roots[piece] as Node3D).global_transform):
			_move_piece(piece, homes[piece])
	var saved: Variant = (data as Dictionary).get(PROPS_KEY, {})
	if typeof(saved) != TYPE_DICTIONARY:
		return
	for prop in _props:
		var place: Variant = str_to_var(String((saved as Dictionary).get(prop.id, "")))
		if typeof(place) == TYPE_TRANSFORM3D:
			prop.global_transform = place


## Ставит мебель вместе с тем, что на ней лежит.
func _move_piece(piece: String, place: Transform3D) -> void:
	_pick_riders(piece)
	(_piece_roots[piece] as Node3D).transform = place
	_apply_piece_bodies(piece)
	_release_riders()


func _add_player() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = PLAYER_RADIUS
	shape.height = 1.5
	_player_shape.shape = shape
	_player_shape.position.y = 0.95
	_player.add_child(_player_shape)
	_player.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	# Герой толкает предметы, но сам об них не спотыкается.
	_player.collision_layer = RoomProp.LAYER_PLAYER
	_player.collision_mask = LAYER_SOLID
	_camera.fov = 70
	_camera.near = 0.05
	_pivot.position = Vector3.UP * EYE_HEIGHT
	_player.add_child(_pivot)
	_pivot.add_child(_camera)
	add_child(_player)
	_camera.make_current()
