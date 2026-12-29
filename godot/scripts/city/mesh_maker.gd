class_name MeshMaker
extends RefCounted
## Собирает меш из коробок, цилиндров и граней. Цвет хранится в вершинах, UV — метки для
## шейдеров города (см. solid.gdshader, people.gdshader, cars.gdshader).

var mark := Vector2.ZERO
var color := Color.WHITE
## Сила качания на ветру для следующих граней.
var sway := 0.0
## Цилиндры с плавными нормалями: силуэт гранёный, а свет круглый.
var smooth := false
## Сплющивание цилиндров по Z.
var squash := 1.0
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _marks := PackedVector2Array()
var _sways := PackedVector2Array()


func paint(new_color: Color, new_mark := Vector2.ZERO) -> MeshMaker:
	color = new_color
	mark = new_mark
	return self


## Плоская грань; порядок обхода подбирается по нормали.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	triangle(a, b, c, normal)
	triangle(a, c, d, normal)


func triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	# В Godot лицевая сторона обходится по часовой стрелке.
	var points := [a, c, b] if (b - a).cross(c - a).dot(normal) > 0 else [a, b, c]
	for point: Vector3 in points:
		_points.append(point)
		_normals.append(normal)
		_colors.append(color.srgb_to_linear())
		_marks.append(mark)
		_sways.append(Vector2(sway, 0))


## top — во сколько раз верх уже низа.
func box(center: Vector3, size: Vector3, top := 1.0) -> void:
	var h := size / 2
	var low: Array[Vector3] = []
	var high: Array[Vector3] = []
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		low.append(center + Vector3(corner.x * h.x, -h.y, corner.y * h.z))
		high.append(center + Vector3(corner.x * h.x * top, h.y, corner.y * h.z * top))
	quad(high[0], high[1], high[2], high[3], Vector3.UP)
	quad(low[0], low[1], low[2], low[3], Vector3.DOWN)
	for i in 4:
		var j := (i + 1) % 4
		var side := (low[i] + low[j]) / 2 - (low[0] + low[2]) / 2
		quad(low[i], low[j], high[j], high[i], side.normalized())


func cylinder(base: Vector3, height: float, radius: float, top_radius := -1.0, sides := 8) -> void:
	var upper := radius if top_radius < 0 else top_radius
	var tip := base + Vector3.UP * height
	for i in sides:
		var a := TAU * i / sides
		var b := TAU * (i + 1) / sides
		var from := Vector3(cos(a), 0, sin(a) * squash)
		var to := Vector3(cos(b), 0, sin(b) * squash)
		var normal := (from + to).normalized()
		var points: Array[Vector3] = [
			base + from * radius, base + to * radius, tip + to * upper, tip + from * upper
		]
		if smooth:
			var one := from.normalized()
			var two := to.normalized()
			patch(points, [one, two, two, one])
		else:
			quad(points[0], points[1], points[2], points[3], normal)
		if upper > 0.01:
			triangle(tip, tip + from * upper, tip + to * upper, Vector3.UP)


## Четырёхугольник со своими нормалями и, если нужно, координатами текстуры в углах.
func patch(points: Array[Vector3], normals: Array, uvs: Array = []) -> void:
	var facing: Vector3 = normals[0] + normals[1] + normals[2] + normals[3]
	var straight := (points[2] - points[0]).cross(points[3] - points[1]).dot(facing) < 0
	for i: int in [0, 1, 2, 0, 2, 3] if straight else [0, 2, 1, 0, 3, 2]:
		_points.append(points[i])
		_normals.append(normals[i])
		_colors.append(color.srgb_to_linear())
		_marks.append(mark if uvs.is_empty() else uvs[i])
		_sways.append(Vector2(sway, 0))


## Пояс вокруг единичной коробки: profile — точки (вынос, высота) в метрах от уровня level.
## Метры лежат в UV.y и UV2.x, настоящий размер ставит facade.gdshader.
func belt(part: float, level: float, profile: Array[Vector2]) -> void:
	var corners: Array[Vector3] = [
		Vector3(-0.5, level, -0.5),
		Vector3(0.5, level, -0.5),
		Vector3(0.5, level, 0.5),
		Vector3(-0.5, level, 0.5),
	]
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		var out := ((a + b) / 2 - Vector3(0, level, 0)).normalized()
		for j in profile.size() - 1:
			var low := profile[j]
			var high := profile[j + 1]
			var rise := high - low
			var normal := (out * rise.y - Vector3.UP * rise.x).normalized()
			# Порядок обхода считаем на доме со стороной 10 м: в единичной коробке грани нулевые.
			var real: Array[Vector3] = []
			for spot: Array in [[a, low], [b, low], [b, high], [a, high]]:
				var corner: Vector3 = spot[0]
				var shift: Vector2 = spot[1]
				var away := Vector3(signf(corner.x), 0, signf(corner.z)) * shift.x
				real.append(corner * 10 + away + Vector3.UP * shift.y)
			var turn := (real[2] - real[0]).cross(real[3] - real[1]).dot(normal) < 0
			for k: int in [0, 1, 2, 0, 2, 3] if turn else [0, 2, 1, 0, 3, 2]:
				var shift := low if k < 2 else high
				_points.append(a if k == 0 or k == 3 else b)
				_normals.append(normal)
				_colors.append(Color.WHITE)
				_marks.append(Vector2(part, shift.x))
				_sways.append(Vector2(shift.y, 0))


## Балка между двумя точками.
func beam(from: Vector3, to: Vector3, width: float) -> void:
	var along := (to - from).normalized()
	var helper := Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT
	var right := along.cross(helper).normalized() * width / 2
	var up := right.cross(along).normalized() * width / 2
	var ring: Array[Vector3] = [right + up, right - up, -right - up, -right + up]
	for i in 4:
		var a := ring[i]
		var b := ring[(i + 1) % 4]
		quad(from + a, from + b, to + b, to + a, (a + b).normalized())


## Меш из накопленных граней; mesh — готовый меш, к которому добавить поверхность.
func build(material: Material, mesh: ArrayMesh = null) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_TEX_UV] = _marks
	arrays[Mesh.ARRAY_TEX_UV2] = _sways
	if mesh == null:
		mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	return mesh
