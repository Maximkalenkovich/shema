class_name CityView
extends Node3D
## Живой 3D-город: собирает районы, двигает камеру карты и крутит сутки.
## Время задаёт set_minutes: при перемотке (сон, работа) сутки пролетают на глазах.

const MIN_DISTANCE := 45.0
const MAX_DISTANCE := 1500.0
const START_DISTANCE := 520.0
const FOV := 42.0
## Наклон камеры в градусах вблизи и издалека.
const NEAR_PITCH := 24.0
const FAR_PITCH := 43.0
## Круче камера не поднимается, даже если дома всё ещё закрывают точку обзора.
const STEEP_PITCH := 76.0
const PITCH_STEP := 6.0
## Дальше этого расстояния дома точку обзора не закрывают.
const CLEAR_VIEW_WITHIN := 450.0
const CAMERA_SPEED := 7.0
## Дальше машины рисуются упрощённо.
const CAR_DETAIL_WITHIN := 240.0
const MINUTES_PER_DAY := 1440.0
## За сколько секунд сцена догоняет скачок времени.
const CATCH_UP := 1.6
const NEON_ENERGY := 5.0

var layout := CityLayout.new()
## Город живёт, пока игра не на паузе.
var running := true
var traffic: CityTraffic
var focus := Vector3.ZERO
var distance := START_DISTANCE
var yaw := 0.0
var _shown_focus := Vector3.ZERO
var _shown_distance := START_DISTANCE
var _shown_yaw := 0.0
var _pitch := FAR_PITCH
var _pitch_for := Vector4.INF
var _best_pitch := FAR_PITCH
var _houses: Dictionary[Vector2i, Array] = {}
var _camera := Camera3D.new()
var _sky := CitySky.new()
var _scenery: CityScenery
var _markers: Dictionary[String, MeshInstance3D] = {}
var _beam := MeshInstance3D.new()
var _minutes := -1.0
var _target_minutes := 480.0
var _clock := 0.0
var _neon: Array[Node] = []
var _signs: Array[Node] = []
var _letters: StandardMaterial3D
var _applied_night := -1.0


func _ready() -> void:
	var batches := CityBatches.new()
	CityBuilder.new(layout, batches, self).build()
	_scenery = CityScenery.new(layout, batches)
	add_child(_scenery)
	_scenery.build()
	batches.build(self)
	_houses = batches.house_boxes
	traffic = CityTraffic.new(layout)
	traffic.build(self)
	add_child(_sky)
	_camera.fov = FOV
	_camera.near = 1.0
	_camera.far = 7000.0
	add_child(_camera)
	_beam.mesh = CityMeshes.light_cone(260.0, 3.0, 3.0)
	_beam.material_override = CityScenery.beam_material(UI.GOOD, 0.8, 1.0)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)
	for node in find_children("*", "", true, false):
		if node.is_in_group("city_neon"):
			_neon.append(node)
		elif node.is_in_group("city_signs"):
			_signs.append(node)
		elif node.is_in_group("city_letters"):
			_letters = ((node as MeshInstance3D).mesh as TextMesh).material as StandardMaterial3D
	_apply_time()
	_place_camera()


func _enter_tree() -> void:
	if is_node_ready():
		_camera.make_current()


func _process(delta: float) -> void:
	var blend := 1.0 - exp(-CAMERA_SPEED * delta)
	_shown_focus = _shown_focus.lerp(focus, blend)
	_shown_distance = lerpf(_shown_distance, distance, blend)
	_shown_yaw = lerp_angle(_shown_yaw, yaw, blend)
	_pitch = lerpf(_pitch, _target_pitch(), 1.0 - exp(-4.0 * delta))
	_place_camera()
	if running:
		_clock += delta
	_minutes = lerpf(_minutes, _target_minutes, 1.0 - exp(-delta * 3.0 / CATCH_UP))
	_apply_time()
	_scenery.animate(_clock)
	traffic.set_detail(_shown_distance < CAR_DETAIL_WITHIN)


## Полное игровое время в минутах; первый вызов ставит его сразу, дальше сцена догоняет.
func set_minutes(minutes: float) -> void:
	_target_minutes = minutes
	# После долгого отсутствия проматываем не больше суток, а в новой партии начинаем заново.
	if _minutes < 0.0 or minutes < _minutes:
		_minutes = minutes
	_minutes = maxf(_minutes, minutes - MINUTES_PER_DAY)


func camera() -> Camera3D:
	return _camera


func jump_to(point: Vector3, new_distance: float) -> void:
	focus = point
	distance = new_distance
	_shown_focus = focus
	_shown_distance = distance
	_pitch = _target_pitch()
	_place_camera()


## Подсветка зданий: id → цвет рамки. here — где стоит герой, над ним столб света.
func set_markers(colors: Dictionary[String, Color], here: String) -> void:
	for id in _markers:
		_markers[id].visible = colors.has(id)
	for id in colors:
		if not _markers.has(id):
			_markers[id] = _marker(id)
		var material := _markers[id].material_override as ShaderMaterial
		material.set_shader_parameter("tint", colors[id])
		_markers[id].visible = true
	_beam.visible = layout.buildings.has(here)
	if _beam.visible:
		var box: AABB = layout.buildings[here].box
		_beam.position = Vector3(box.get_center().x, box.end.y, box.get_center().z)


## Точка на земле под курсором; если луч уходит в небо — точка на краю обзора.
func ground_point(screen: Vector2) -> Vector3:
	var from := _camera.project_ray_origin(screen)
	var ray := _camera.project_ray_normal(screen)
	var reach := MAX_DISTANCE * 3
	if ray.y < -0.02:
		reach = minf(-from.y / ray.y, reach)
	return (from + ray * reach) * Vector3(1, 0, 1)


func clamp_focus(point: Vector3) -> Vector3:
	var size := layout.size()
	return Vector3(clampf(point.x, -200, size.x + 60), 0, clampf(point.z, -260, size.y + 60))


func _marker(id: String) -> MeshInstance3D:
	var box: AABB = layout.buildings[id].box.grow(1.2)
	var node := MeshInstance3D.new()
	var cube := BoxMesh.new()
	node.mesh = cube
	node.position = box.get_center()
	node.scale = box.size
	node.material_override = CityMeshes.material("selection").duplicate()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _place_camera() -> void:
	var far := inverse_lerp(MIN_DISTANCE, MAX_DISTANCE, _shown_distance)
	var back := _back(_pitch, _shown_yaw)
	var look := _shown_focus + Vector3.UP * lerpf(4.0, 20.0, far)
	_camera.look_at_from_position(look + back * _shown_distance, look)


static func _back(pitch: float, turn: float) -> Vector3:
	var angle := deg_to_rad(pitch)
	return Vector3(0, sin(angle), cos(angle)).rotated(Vector3.UP, turn)


## Самый пологий наклон, при котором дома не закрывают точку, куда смотрит камера.
func _target_pitch() -> float:
	var key := Vector4(focus.x, focus.z, distance, yaw)
	if key.distance_to(_pitch_for) < 0.05:
		return _best_pitch
	_pitch_for = key
	var far := clampf(inverse_lerp(MIN_DISTANCE, MAX_DISTANCE, distance), 0.0, 1.0)
	_best_pitch = lerpf(NEAR_PITCH, FAR_PITCH, pow(far, 0.6))
	if distance > CLEAR_VIEW_WITHIN:
		return _best_pitch
	var look := focus + Vector3.UP * 4.0
	var chunk := Vector2i((Vector2(focus.x, focus.z) / CityBatches.CHUNK).floor())
	var near: Array = []
	for x in range(-1, 2):
		for y in range(-1, 2):
			near.append_array(_houses.get(chunk + Vector2i(x, y), []))
	near = near.filter(func(box: AABB) -> bool: return not box.has_point(look))
	while _best_pitch < STEEP_PITCH:
		var eye := look + _back(_best_pitch, yaw) * distance
		if not near.any(
			func(box: AABB) -> bool: return box.grow(1.5).intersects_segment(eye, look) != null
		):
			break
		_best_pitch += PITCH_STEP
	return _best_pitch


func _apply_time() -> void:
	var hour := fposmod(maxf(_minutes, 0.0), MINUTES_PER_DAY) / 60.0
	_sky.update(hour, _shown_distance)
	RenderingServer.global_shader_parameter_set("city_clock", _clock)
	RenderingServer.global_shader_parameter_set("city_night", _sky.night)
	RenderingServer.global_shader_parameter_set("city_crowd_day", CityTraffic.day_crowd(hour))
	RenderingServer.global_shader_parameter_set("city_crowd_night", CityTraffic.night_crowd(hour))
	RenderingServer.global_shader_parameter_set("city_traffic", CityTraffic.traffic(hour))
	if absf(_sky.night - _applied_night) < 0.01:
		return
	_applied_night = _sky.night
	for lamp: OmniLight3D in _neon:
		lamp.light_energy = NEON_ENERGY * _sky.night
		lamp.visible = _sky.night > 0.02
	for label: Label3D in _signs:
		var color: Color = label.get_meta("color")
		var power := lerpf(0.9, 1.7, _sky.night)
		label.modulate = Color(color.r * power, color.g * power, color.b * power)
	if _letters != null:
		_letters.emission_energy_multiplier = 0.9 * _sky.night
