class_name CityMeshes
extends RefCounted
## Модели города, собранные кодом: дома, люди, машины, зелень и уличная мебель.

const SHADERS := "res://shaders/city/"
const TEXTURES := "res://assets/city/textures/"

## Какие текстуры из TEXTURES нужны каждому шейдеру.
const MATERIAL_TEXTURES := {
	ground =
	[
		"asphalt_diff",
		"asphalt_nor",
		"asphalt_rough",
		"sidewalk_diff",
		"sidewalk_nor",
		"sidewalk_rough",
		"sand_diff",
		"sand_nor",
		"hills_diff",
		"hills_nor",
		"concrete_diff",
	],
	hills = ["hills_diff", "hills_nor", "hills_rough"],
	facade =
	[
		"facade_color",
		"facade_normal",
		"facade_surface",
		"facade_light",
		"plaster_diff",
		"plaster_nor",
		"metal_diff",
		"metal_nor",
		"gravel_diff",
		"gravel_nor",
	],
	solid = ["plaster_diff"],
	tiles = ["tiles_diff", "tiles_nor"],
}

## Метки UV.x из solid.gdshader.
const PLAIN := 0.0
const NIGHT := 1.0
const NEON := 2.0
const SIGNAL := 3.0
const CHASE := 4.0
const BEACON := 5.0

static var _materials: Dictionary[String, ShaderMaterial] = {}


static func material(shader_name: String) -> ShaderMaterial:
	if not _materials.has(shader_name):
		var created := ShaderMaterial.new()
		created.shader = load(SHADERS + shader_name + ".gdshader")
		for key: String in MATERIAL_TEXTURES.get(shader_name, []):
			created.set_shader_parameter(key, load("%s%s.jpg" % [TEXTURES, key]))
		_materials[shader_name] = created
	return _materials[shader_name]


## Листва с фото leaf_name (leaves или frond).
static func foliage(leaf_name: String, tint: Color) -> ShaderMaterial:
	if not _materials.has(leaf_name):
		var created := ShaderMaterial.new()
		created.shader = load(SHADERS + "foliage.gdshader")
		created.set_shader_parameter("leaf", load("%s%s.png" % [TEXTURES, leaf_name]))
		created.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		_materials[leaf_name] = created
	return _materials[leaf_name]


## Коробка 1×1×1 с парапетом и карнизом, основание на земле.
## Настоящие размеры дом получает из матрицы экземпляра.
static func house_box() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.box(Vector3(0, 0.5, 0), Vector3.ONE)
	var parapet: Array[Vector2] = [
		Vector2(0, -0.5),
		Vector2(0.25, -0.35),
		Vector2(0.25, 0.9),
		Vector2(-0.2, 0.9),
		Vector2(-0.2, 0)
	]
	maker.belt(1.0, 1.0, parapet)
	var cornice: Array[Vector2] = [
		Vector2(0, 4.1), Vector2(0.4, 4.2), Vector2(0.4, 4.6), Vector2(0, 4.75)
	]
	maker.belt(2.0, 0.0, cornice)
	return maker.build(material("facade"))


## Двускатная крыша 1×1×1, конёк вдоль X.
static func roof() -> ArrayMesh:
	var maker := MeshMaker.new()
	var a := Vector3(-0.5, 0, -0.5)
	var b := Vector3(0.5, 0, -0.5)
	var c := Vector3(0.5, 0, 0.5)
	var d := Vector3(-0.5, 0, 0.5)
	var left := Vector3(-0.5, 1, 0)
	var right := Vector3(0.5, 1, 0)
	maker.quad(a, b, right, left, Vector3(0, 0.6, -0.8))
	maker.quad(d, c, right, left, Vector3(0, 0.6, 0.8))
	maker.triangle(a, d, left, Vector3.LEFT)
	maker.triangle(b, c, right, Vector3.RIGHT)
	return maker.build(material("tiles"))


static func drum() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.smooth = true
	maker.cylinder(Vector3.ZERO, 1.0, 0.5, 0.5, 24)
	return maker.build(material("solid"))


static func block() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.box(Vector3(0, 0.5, 0), Vector3.ONE)
	return maker.build(material("solid"))


static func pool() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.16, 0.52, 0.6), Vector2(NIGHT, 2.4))
	maker.box(Vector3(0, 0.1, 0), Vector3(1, 0.2, 1))
	return maker.build(material("solid"))


static func beacon() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.4, 0.42, 0.45))
	maker.cylinder(Vector3.ZERO, 14.0, 0.5, 0.15, 5)
	maker.paint(Color(0.6, 0.1, 0.1), Vector2(BEACON, 0.3))
	maker.box(Vector3(0, 14.4, 0), Vector3.ONE * 1.3)
	return maker.build(material("solid"))


## Морской контейнер 1×1×1 с рёбрами на длинных стенках (вдоль X).
static func container() -> ArrayMesh:
	const RIBS := 22
	var maker := MeshMaker.new()
	maker.box(Vector3(0, 0.5, 0), Vector3(1, 0.98, 0.94))
	for i in RIBS:
		var x := (i + 0.5) / RIBS - 0.5
		maker.box(Vector3(x, 0.5, 0), Vector3(0.5 / RIBS, 0.9, 1.0))
	for z: float in [-0.48, 0.48]:
		for y: float in [0.03, 0.97]:
			maker.box(Vector3(0, y, z), Vector3(1.0, 0.06, 0.05))
	return maker.build(material("solid"))


## Кондиционер на крыше: корпус с решётками, вентилятор и опоры.
static func hvac() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.62, 0.63, 0.62))
	maker.box(Vector3(0, 0.95, 0), Vector3(2.4, 1.4, 1.7))
	maker.paint(Color(0.2, 0.21, 0.22))
	for i in 5:
		for z: float in [-0.86, 0.86]:
			maker.box(Vector3(0, 0.5 + i * 0.22, z), Vector3(2.0, 0.1, 0.03))
	maker.box(Vector3(0, 0.13, 0), Vector3(2.1, 0.26, 1.3))
	maker.smooth = true
	for x: float in [-0.58, 0.58]:
		maker.paint(Color(0.5, 0.51, 0.51))
		maker.cylinder(Vector3(x, 1.65, 0), 0.22, 0.5, 0.46, 12)
		maker.paint(Color(0.1, 0.1, 0.11))
		maker.cylinder(Vector3(x, 1.7, 0), 0.18, 0.38, 0.38, 12)
	return maker.build(material("solid"))


## Выход на крышу с дверью и трубами.
static func roof_exit() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.66, 0.64, 0.6))
	maker.box(Vector3(0, 1.35, 0), Vector3(3.0, 2.7, 3.4))
	maker.paint(Color(0.45, 0.45, 0.45))
	maker.box(Vector3(0, 2.78, 0), Vector3(3.4, 0.16, 3.8))
	maker.paint(Color(0.24, 0.27, 0.3))
	maker.box(Vector3(0, 1.05, 1.71), Vector3(1.0, 2.1, 0.06))
	maker.smooth = true
	maker.paint(Color(0.5, 0.5, 0.5))
	for i in 3:
		maker.cylinder(Vector3(2.3 + i * 0.6, 0, -0.8), 1.1 + i * 0.3, 0.13, 0.13, 8)
	return maker.build(material("solid"))


## Водяной бак на ножках с конической крышкой.
static func water_tank() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.2, 0.2, 0.21))
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			maker.box(Vector3(x, 1.1, z), Vector3(0.16, 2.2, 0.16))
	maker.box(Vector3(0, 2.2, 0), Vector3(2.8, 0.16, 2.8))
	maker.smooth = true
	maker.paint(Color(0.4, 0.29, 0.2))
	maker.cylinder(Vector3(0, 2.28, 0), 2.6, 1.4, 1.35, 14)
	maker.paint(Color(0.25, 0.22, 0.2))
	maker.cylinder(Vector3(0, 4.88, 0), 0.9, 1.5, 0.05, 14)
	return maker.build(material("solid"))


## Балкон у стены: плита, экран и стойки остекления, наружу по +Z.
static func balcony() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.62, 0.6, 0.57))
	maker.box(Vector3(0, 0.08, 0.6), Vector3(3.1, 0.16, 1.2))
	maker.paint(Color.WHITE)
	maker.box(Vector3(0, 0.62, 1.16), Vector3(3.1, 0.95, 0.07))
	for x: float in [-1.51, 1.51]:
		maker.box(Vector3(x, 0.62, 0.6), Vector3(0.07, 0.95, 1.15))
	maker.paint(Color(0.85, 0.85, 0.83))
	maker.box(Vector3(0, 1.13, 1.16), Vector3(3.2, 0.07, 0.14))
	return maker.build(material("solid"))


## Маркиза над витриной: наклонный тент с полосами, наружу по +Z.
static func awning() -> ArrayMesh:
	const STRIPES := 8
	var maker := MeshMaker.new()
	for i in STRIPES:
		var a := -2.4 + 4.8 * i / STRIPES
		var b := a + 4.8 / STRIPES
		maker.paint(Color.WHITE if i % 2 == 0 else Color(0.42, 0.42, 0.42))
		var normal := Vector3(0, 1, 0.55).normalized()
		maker.quad(
			Vector3(a, 0.75, 0),
			Vector3(b, 0.75, 0),
			Vector3(b, 0.1, 1.5),
			Vector3(a, 0.1, 1.5),
			normal
		)
		maker.quad(
			Vector3(a, 0.1, 1.5),
			Vector3(b, 0.1, 1.5),
			Vector3(b, -0.18, 1.5),
			Vector3(a, -0.18, 1.5),
			Vector3.BACK
		)
	return maker.build(material("solid"))


## Фонарь, плафон вынесен к дороге по +Z.
static func lamp() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.2, 0.22, 0.24))
	maker.cylinder(Vector3.ZERO, 7.2, 0.12, 0.07, 5)
	maker.beam(Vector3(0, 7.2, 0), Vector3(0, 7.5, 2.2), 0.12)
	maker.paint(Color(1.0, 0.72, 0.4), Vector2(NIGHT, 9.0))
	maker.box(Vector3(0, 7.42, 2.4), Vector3(0.36, 0.14, 0.9))
	return maker.build(material("solid"))


## Светофор на углу: секции для обеих улиц, цвета считает solid.gdshader.
static func signal_post() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.12, 0.13, 0.14))
	maker.cylinder(Vector3.ZERO, 5.2, 0.1, 0.08, 5)
	maker.box(Vector3(0, 4.7, 0), Vector3(0.5, 1.2, 0.5))
	for side: Array in [[Vector3.RIGHT, 0.0], [Vector3.BACK, 2.0]]:
		var out: Vector3 = side[0]
		for flip in [-1.0, 1.0]:
			var at: Vector3 = Vector3(0, 4.7, 0) + out * flip * 0.27
			maker.paint(Color(1.0, 0.06, 0.03), Vector2(SIGNAL, side[1]))
			maker.box(at + Vector3.UP * 0.3, Vector3.ONE * 0.34)
			maker.paint(Color(0.05, 1.0, 0.35), Vector2(SIGNAL, side[1] + 1.0))
			maker.box(at - Vector3.UP * 0.3, Vector3.ONE * 0.34)
	return maker.build(material("solid"))


## Человек ростом около 1,8 (масштаб даёт шейдер): UV.x — часть тела, UV.y — чем окрашена.
static func person() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.smooth = true
	for leg in 2:
		var x := -0.095 if leg == 0 else 0.095
		maker.paint(Color.WHITE, Vector2(1 + leg, 2))
		maker.cylinder(Vector3(x, 0.06, 0), 0.42, 0.055, 0.075, 6)
		maker.cylinder(Vector3(x, 0.48, 0), 0.44, 0.075, 0.1, 6)
		maker.paint(Color.WHITE, Vector2(1 + leg, 3))
		maker.box(Vector3(x, 0.045, 0.045), Vector3(0.1, 0.09, 0.27), 0.85)
	maker.squash = 0.62
	maker.paint(Color.WHITE, Vector2(0, 2))
	maker.cylinder(Vector3(0, 0.84, 0), 0.14, 0.18, 0.165, 8)
	maker.paint(Color.WHITE, Vector2(0, 1))
	maker.cylinder(Vector3(0, 0.95, 0), 0.3, 0.165, 0.2, 8)
	maker.cylinder(Vector3(0, 1.25, 0), 0.17, 0.2, 0.19, 8)
	maker.cylinder(Vector3(0, 1.42, 0), 0.07, 0.19, 0.07, 8)
	maker.squash = 1.0
	for arm in 2:
		var x := -0.24 if arm == 0 else 0.24
		maker.paint(Color.WHITE, Vector2(3 + arm, 1))
		maker.cylinder(Vector3(x, 1.12, 0), 0.32, 0.045, 0.06, 6)
		maker.paint(Color.WHITE, Vector2(3 + arm, 0))
		maker.cylinder(Vector3(x, 0.8, 0.01), 0.33, 0.032, 0.043, 6)
	maker.paint(Color.WHITE, Vector2(0, 0))
	maker.cylinder(Vector3(0, 1.46, 0), 0.08, 0.05, 0.05, 6)
	maker.cylinder(Vector3(0, 1.52, 0.01), 0.09, 0.06, 0.095, 8)
	maker.cylinder(Vector3(0, 1.61, 0.01), 0.07, 0.095, 0.1, 8)
	maker.paint(Color.WHITE, Vector2(0, 3))
	maker.cylinder(Vector3(0, 1.66, -0.008), 0.07, 0.112, 0.105, 8)
	maker.cylinder(Vector3(0, 1.73, -0.008), 0.05, 0.105, 0.05, 8)
	return maker.build(material("people"))


static func headlight_pool() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[
			Vector3(-2.6, 0.09, 2.2),
			Vector3(2.6, 0.09, 2.2),
			Vector3(2.6, 0.09, 15),
			Vector3(-2.6, 0.09, 15),
		]
	)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(
		[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material("headlights"))
	return mesh


## Билборд 12×5 м на двух ногах, экран на обе стороны (по Z).
static func billboard() -> ArrayMesh:
	var maker := MeshMaker.new()
	maker.paint(Color(0.16, 0.17, 0.19))
	maker.cylinder(Vector3(-3, 0, 0), 5.0, 0.2, 0.2, 5)
	maker.cylinder(Vector3(3, 0, 0), 5.0, 0.2, 0.2, 5)
	# Цвет щита приходит из экземпляра.
	maker.paint(Color.WHITE, Vector2(NIGHT, 1.1))
	maker.box(Vector3(0, 7.2, 0), Vector3(12.6, 5.4, 0.5))
	for i in 24:
		var x := -6.2 + 12.4 * i / 23.0
		maker.paint(Color.WHITE, Vector2(CHASE, i / 24.0))
		maker.box(Vector3(x, 9.95, 0), Vector3(0.3, 0.2, 0.7))
		maker.box(Vector3(x, 4.45, 0), Vector3(0.3, 0.2, 0.7))
	return maker.build(material("solid"))


## Конус луча вдоль +Y: UV.y = 1 у основания.
static func light_cone(length: float, radius: float, base_radius := 0.6) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var marks := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24
		var b := TAU * (i + 1) / 24
		var from := Vector3(cos(a), 0, sin(a))
		var to := Vector3(cos(b), 0, sin(b))
		var top := Vector3.UP * length
		for corner: Array in [
			[from * base_radius, from, 1.0],
			[to * base_radius, to, 1.0],
			[top + to * radius, to, 0.0],
			[from * base_radius, from, 1.0],
			[top + to * radius, to, 0.0],
			[top + from * radius, from, 0.0],
		]:
			points.append(corner[0])
			normals.append(corner[1])
			marks.append(Vector2(0, corner[2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = marks
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
