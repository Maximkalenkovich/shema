class_name CityTraffic
extends RefCounted
## Жители и машины. Здесь только расставляются маршруты, движение считают шейдеры
## people.gdshader и traffic.gdshaderinc, поэтому тысячи жителей не занимают процессор.

const SEED := 404
## Цикл светофора в секундах, повторён в traffic.gdshaderinc и solid.gdshader.
const CYCLE := 28.0
## Очередь у светофора: первая машина за стоп-линией и шаг между машинами, м.
const QUEUE_START := 16.5
const QUEUE_STEP := 8.5
## Конец очереди не достаёт до предыдущего перекрёстка.
const QUEUE_CLEARANCE := 15.0
## Доля пустых мест в очередях.
const EMPTY_SLOTS := 0.62
const LANES: Array[float] = [2.0, 6.0]

const HIGHWAY_X_HEIGHT := 9.0
const HIGHWAY_Z_HEIGHT := 16.0
const HIGHWAY_LANES: Array[float] = [2.4, 5.8, 9.2]
const HIGHWAY_SPEEDS: Array[float] = [31.0, 27.0, 23.0]
const HIGHWAY_START := -10.0
const HIGHWAY_EAST := 2600.0
const HIGHWAY_NORTH := -260.0

const PEOPLE_SHOWN_TO := 900.0
## Повторы задают частоту: на дорогах больше всего белых, серых и чёрных машин.
const PAINTS: Array[Color] = [
	Color(0.88, 0.88, 0.87),
	Color(0.88, 0.88, 0.87),
	Color(0.82, 0.82, 0.8),
	Color(0.08, 0.08, 0.09),
	Color(0.08, 0.08, 0.09),
	Color(0.13, 0.14, 0.16),
	Color(0.42, 0.44, 0.46),
	Color(0.42, 0.44, 0.46),
	Color(0.6, 0.61, 0.62),
	Color(0.6, 0.61, 0.62),
	Color(0.47, 0.12, 0.11),
	Color(0.15, 0.24, 0.4),
	Color(0.2, 0.28, 0.25),
	Color(0.52, 0.46, 0.37),
	Color(0.82, 0.63, 0.16),
]
const CLOTHES: Array[Color] = [
	Color(0.85, 0.85, 0.82),
	Color(0.1, 0.1, 0.12),
	Color(0.65, 0.15, 0.13),
	Color(0.15, 0.3, 0.55),
	Color(0.9, 0.7, 0.2),
	Color(0.25, 0.5, 0.35),
	Color(0.85, 0.45, 0.6),
	Color(0.45, 0.3, 0.55),
	Color(0.3, 0.75, 0.75),
]
const TROUSERS: Array[Color] = [
	Color(0.12, 0.16, 0.28),
	Color(0.08, 0.08, 0.09),
	Color(0.45, 0.4, 0.32),
	Color(0.25, 0.25, 0.27),
	Color(0.7, 0.68, 0.62),
]
## Пешеходов на квартал: днём и ночью.
const CROWDS := {
	strip = Vector2i(16, 34),
	beach = Vector2i(24, 14),
	towers = Vector2i(26, 8),
	center = Vector2i(22, 12),
	panel = Vector2i(14, 4),
	houses = Vector2i(7, 2),
	industrial = Vector2i(8, 1),
}

var people_count := 0
var car_count := 0
## Кузова: ключ — высокий ли (фургон).
var _near_cars := {false: CityCars.car(false), true: CityCars.car(true)}
var _far_cars := {false: CityCars.simple(false), true: CityCars.simple(true)}
var _light_pool := CityMeshes.headlight_pool()
## [MultiMesh, высокий ли] каждой улицы.
var _bodies: Array[Array] = []
var _detailed := false
var _layout: CityLayout
var _rng := RandomNumberGenerator.new()


func _init(layout: CityLayout) -> void:
	_layout = layout
	_rng.seed = SEED


## Доля дневной толпы на улицах по часу: пик днём, почти никого в четыре утра.
static func day_crowd(hour: float) -> float:
	return clampf(0.04 + smoothstep(5.5, 9.0, hour) * (1.0 - smoothstep(19.0, 23.5, hour)), 0, 1)


## Ночная толпа: клубы и бары с вечера до четырёх утра.
static func night_crowd(hour: float) -> float:
	return clampf(smoothstep(18.0, 22.0, hour) + 1.0 - smoothstep(2.0, 5.0, hour), 0, 1)


static func traffic(hour: float) -> float:
	var awake := smoothstep(4.5, 8.0, hour) * (1.0 - 0.45 * smoothstep(20.0, 24.0, hour))
	var late := 0.55 * (1.0 - smoothstep(0.0, 3.0, hour))
	return clampf(0.22 + maxf(awake, late), 0, 1)


## Места машин за стоп-линией на улице с кварталом длиной pitch.
static func queue_slots(pitch: float) -> Array[float]:
	var slots: Array[float] = []
	var slot := QUEUE_START
	while slot <= pitch - QUEUE_CLEARANCE:
		slots.append(slot)
		slot += QUEUE_STEP
	return slots


func build(root: Node3D) -> void:
	_build_people(root)
	_build_cars(root)


func _build_people(root: Node3D) -> void:
	var chunks: Dictionary[Vector2i, Array] = {}
	for x in _layout.cols:
		for y in _layout.rows:
			var block := Vector2i(x, y)
			var crowd: Vector2i = CROWDS[_layout.district_at(block).style]
			if _layout.parks.has(block):
				crowd += Vector2i(14, 0)
			var items: Array = chunks.get_or_add(block / 4, [])
			for i in crowd.x + crowd.y:
				items.append(_walker(_layout.block_center(block), i >= crowd.x))
	var beach: Array = chunks.get_or_add(Vector2i(-1, 0), [])
	_beach_crowd(beach)
	_dance_floor(chunks[_layout.buildings["club"].block / 4])
	for key in chunks:
		_add_people(root, chunks[key])


func _walker(center: Vector3, at_night: bool) -> Array:
	var inset := CityLayout.WALK_CENTER + _rng.randf_range(-0.9, 1.3)
	var half := CityLayout.PITCH / 2 - Vector2(inset, inset)
	var speed := _rng.randf_range(1.05, 1.75) * (1.0 if _rng.randf() < 0.5 else -1.0)
	return _person(center, half, speed, at_night)


func _person(center: Vector3, half: Vector2, speed: float, at_night: bool) -> Array:
	var top := CLOTHES[_rng.randi() % CLOTHES.size()].srgb_to_linear()
	var bottom := TROUSERS[_rng.randi() % TROUSERS.size()].srgb_to_linear()
	var body := Vector3(_rng.randf_range(0.92, 1.08), _rng.randf(), 1.0 if at_night else 0.0)
	var data := Basis(Vector3(top.r, top.g, top.b), Vector3(bottom.r, bottom.g, bottom.b), body)
	return [Transform3D(data, center), Color.WHITE, Color(_rng.randf(), speed, half.x, half.y)]


## Набережная, пляж и пирс.
func _beach_crowd(items: Array) -> void:
	var length := _layout.rows * CityLayout.PITCH.y
	for i in 260:
		var z := _rng.randf_range(80, length - 80)
		var half := Vector2(_rng.randf_range(1.0, 3.2), _rng.randf_range(30, 75))
		items.append(_person(Vector3(-24, 0, z), half, _rng.randf_range(1.0, 2.6), i % 4 == 0))
	for i in 190:
		var center := Vector3(_rng.randf_range(-100, -36), 0, _rng.randf_range(30, length - 30))
		items.append(_person(center, Vector2.ZERO, 0.0, false))
	var pier := CityScenery.PIER_CENTER
	for i in 90:
		var half := Vector2(_rng.randf_range(50, 95), _rng.randf_range(4, 8))
		items.append(_person(pier, half, _rng.randf_range(0.9, 1.6), i % 2 == 0))


## Очередь и танцы у клуба.
func _dance_floor(items: Array) -> void:
	var box: AABB = _layout.buildings["club"].box
	var front := Vector3(box.get_center().x, 0, box.end.z + 4.5)
	for i in 60:
		var offset := Vector2(_rng.randf_range(-24, 24), _rng.randf_range(-2.5, 2.5))
		items.append(_person(front, offset, 0.0, true))


func _add_people(root: Node3D, items: Array) -> void:
	var low := Vector3(INF, 0, INF)
	var high := Vector3(-INF, 3, -INF)
	for item: Array in items:
		var center: Vector3 = (item[0] as Transform3D).origin
		var custom: Color = item[2]
		var reach := Vector3(absf(custom.b), 0, absf(custom.a))
		low = low.min(center - reach)
		high = high.max(center + reach)
	var node := CityBatches.multimesh(CityMeshes.person(), items)
	node.custom_aabb = AABB(low, high + Vector3.UP * 3 - low)
	node.visibility_range_end = PEOPLE_SHOWN_TO
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(node)
	people_count += items.size()


func _build_cars(root: Node3D) -> void:
	var size := _layout.size()
	for axis in 2:
		var pitch := CityLayout.PITCH.x if axis == 0 else CityLayout.PITCH.y
		var cross := CityLayout.PITCH.y if axis == 0 else CityLayout.PITCH.x
		var blocks := _layout.cols if axis == 0 else _layout.rows
		var streets := _layout.rows if axis == 0 else _layout.cols
		for street in range(streets + 1):
			var cars := []
			var vans := []
			for direction: float in [1.0, -1.0]:
				for lane in LANES:
					# Правостороннее движение: на восток по южной стороне, на юг по западной.
					var side := direction if axis == 0 else -direction
					var data := Vector3(axis, direction, street * cross + side * lane)
					for block in blocks:
						for slot in queue_slots(pitch):
							if _rng.randf() < EMPTY_SLOTS:
								continue
							var custom := Color(block * pitch, blocks * pitch, pitch, slot)
							var extra := Vector3(_rng.randf(), 0, 0)
							var target := vans if _rng.randf() < 0.22 else cars
							target.append(_car(data, extra, custom))
			_add_cars(root, cars, vans, _street_box(axis, street * cross, 0, blocks * pitch, 3))
	var highways := [
		[0, HIGHWAY_START, HIGHWAY_EAST, 3 * CityLayout.PITCH.y],
		[1, HIGHWAY_NORTH, size.y + 4.0, 12 * CityLayout.PITCH.x],
	]
	for road: Array in highways:
		var cars := []
		var vans := []
		_highway(cars, vans, road[0], road[1], road[2], road[3])
		_add_cars(root, cars, vans, _street_box(road[0], road[3], road[1], road[2], 22))


static func _street_box(axis: int, middle: float, from: float, to: float, top: float) -> AABB:
	var low := Vector3(from - 5, -1, middle - 14)
	var size := Vector3(to - from + 10, top + 1, 28)
	if axis == 1:
		low = Vector3(low.z, low.y, low.x)
		size = Vector3(size.z, size.y, size.x)
	return AABB(low, size)


func _add_cars(root: Node3D, cars: Array, vans: Array, box: AABB) -> void:
	for group: Array in [[cars, false], [vans, true]]:
		var tall: bool = group[1]
		if (group[0] as Array).is_empty():
			continue
		for mesh: Mesh in [_far_cars[tall], _light_pool]:
			var node := CityBatches.multimesh(mesh, group[0])
			node.custom_aabb = box
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(node)
			if mesh != _light_pool:
				_bodies.append([node.multimesh, tall])
		car_count += (group[0] as Array).size()


## Подробные кузова нужны, только пока камера близко.
func set_detail(near: bool) -> void:
	if near == _detailed:
		return
	_detailed = near
	for body: Array in _bodies:
		(body[0] as MultiMesh).mesh = (_near_cars if near else _far_cars)[body[1]]


func _car(lane: Vector3, extra: Vector3, custom: Color) -> Array:
	var paint := PAINTS[_rng.randi() % PAINTS.size()].srgb_to_linear()
	var data := Basis(Vector3(paint.r, paint.g, paint.b), lane, extra)
	return [Transform3D(data, Vector3.ZERO), Color.WHITE, custom]


func _highway(cars: Array, vans: Array, axis: int, from: float, to: float, middle: float) -> void:
	var height := HIGHWAY_X_HEIGHT if axis == 0 else HIGHWAY_Z_HEIGHT
	var length := to - from
	for direction: float in [1.0, -1.0]:
		var side := direction if axis == 0 else -direction
		for i in HIGHWAY_LANES.size():
			var data := Vector3(axis, direction, middle + side * HIGHWAY_LANES[i])
			# В полосе одна скорость, поэтому машины никогда не догоняют друг друга.
			var places := int(length / 26.0)
			for place in places:
				if _rng.randf() < 0.25:
					continue
				var shift := (place + _rng.randf_range(0.0, 0.6)) / places
				var extra := Vector3(_rng.randf() * 0.8, HIGHWAY_SPEEDS[i], height + 0.35)
				var target := vans if _rng.randf() < 0.25 else cars
				target.append(_car(data, extra, Color(from, length, 0, shift)))
