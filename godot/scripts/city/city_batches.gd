class_name CityBatches
extends RefCounted
## Копит одинаковые модели и ставит их одним вызовом отрисовки на участок карты.

const CHUNK := 400.0

## имя → {mesh, range, shadow, chunks: {Vector2i → [Transform3D, Color, Color] подряд}}
## Коробки домов по участкам карты: по ним камера ищет ракурс без препятствий.
var house_boxes: Dictionary[Vector2i, Array] = {}
var _kinds: Dictionary[String, Dictionary] = {}


## visible_to — с какого расстояния модель уже не рисуется (0 — видна всегда).
func define(kind: String, mesh: Mesh, visible_to := 0.0, shadow := true) -> void:
	_kinds[kind] = {mesh = mesh, visible_to = visible_to, shadow = shadow, chunks = {}}


func add(
	kind: String, place: Transform3D, color := Color.WHITE, custom := Color(0, 0, 0, 0)
) -> void:
	var chunks: Dictionary = _kinds[kind].chunks
	var key := Vector2i((Vector2(place.origin.x, place.origin.z) / CHUNK).floor())
	if not chunks.has(key):
		chunks[key] = []
	(chunks[key] as Array).append([place, color, custom])


## Коробка-дом с основанием в base.
func add_house(base: Vector3, size: Vector3, wall: Color, look: Color) -> void:
	var key := Vector2i((Vector2(base.x, base.z) / CHUNK).floor())
	var corner := base - Vector3(size.x / 2, 0, size.z / 2)
	(house_boxes.get_or_add(key, []) as Array).append(AABB(corner, size))
	add("house", Transform3D(Basis.from_scale(size), base), wall, look)


func add_scaled(kind: String, base: Vector3, size: Vector3, color: Color, turn := 0.0) -> void:
	add(kind, Transform3D(Basis(Vector3.UP, turn) * Basis.from_scale(size), base), color)


func build(parent: Node3D) -> void:
	for kind in _kinds:
		var data := _kinds[kind]
		for key: Vector2i in data.chunks:
			var node := multimesh(data.mesh, data.chunks[key])
			node.name = "%s_%d_%d" % [kind, key.x, key.y]
			if data.visible_to > 0.0:
				node.visibility_range_end = data.visible_to
				node.visibility_range_end_margin = data.visible_to * 0.1
			if not data.shadow:
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(node)


## items — массивы [Transform3D, Color, Color(custom)].
static func multimesh(mesh: Mesh, items: Array) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.use_custom_data = true
	multi.mesh = mesh
	multi.instance_count = items.size()
	for i in items.size():
		multi.set_instance_transform(i, items[i][0])
		multi.set_instance_color(i, (items[i][1] as Color).srgb_to_linear())
		multi.set_instance_custom_data(i, items[i][2])
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	return node
