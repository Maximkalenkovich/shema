class_name CityCars
extends RefCounted
## Кузова машин: сечения вдоль длины, сглаженные нормали. Нос к +Z, длина около 4,5 м.
## UV.x — часть для cars.gdshader.

const PAINT := 0
const GLASS := 1
const RUBBER := 2
const HEAD := 3
const TAIL := 4
const ALLOY := 5

## Станции кузова: [z, половина ширины, высота капота или пояса].
const SEDAN_BODY := [
	[-2.24, 0.70, 0.74],
	[-2.12, 0.84, 0.91],
	[-1.6, 0.90, 0.96],
	[-0.7, 0.92, 0.95],
	[0.75, 0.92, 0.93],
	[1.35, 0.91, 0.87],
	[1.9, 0.87, 0.78],
	[2.16, 0.78, 0.68],
	[2.26, 0.66, 0.56],
]
const VAN_BODY := [
	[-2.24, 0.80, 0.86],
	[-2.16, 0.90, 1.0],
	[-1.4, 0.94, 1.04],
	[-0.4, 0.95, 1.04],
	[0.8, 0.95, 1.02],
	[1.4, 0.94, 0.99],
	[1.95, 0.91, 0.92],
	[2.18, 0.82, 0.8],
	[2.27, 0.72, 0.62],
]
## Станции салона: [z, половина ширины у пояса, высота крыши].
const SEDAN_CABIN := [
	[-1.72, 0.78, 0.95],
	[-1.05, 0.81, 1.36],
	[-0.4, 0.82, 1.44],
	[0.2, 0.82, 1.42],
	[1.08, 0.80, 0.92],
]
const VAN_CABIN := [
	[-2.16, 0.84, 1.03],
	[-1.95, 0.86, 1.66],
	[-0.8, 0.87, 1.76],
	[0.25, 0.87, 1.73],
	[1.12, 0.85, 1.0],
]


static func car(tall := false) -> ArrayMesh:
	var maker := MeshMaker.new()
	var body: Array = VAN_BODY if tall else SEDAN_BODY
	var cabin: Array = VAN_CABIN if tall else SEDAN_CABIN
	var rings: Array = []
	for station: Array in body:
		rings.append(_body_ring(station[0], station[1], station[2], 0.36 if tall else 0.26))
	_loft(maker, rings, func(_i: int, _j: int) -> int: return PAINT)
	_cap(maker, rings[0], Vector3.FORWARD)
	_cap(maker, rings[-1], Vector3.BACK)
	rings.clear()
	for station: Array in cabin:
		rings.append(_cabin_ring(station[0], station[1], 0.9, station[2]))
	var roof := func(i: int, j: int) -> int:
		return PAINT if j >= 2 and j <= 5 and i in [1, 2] else GLASS
	_loft(maker, rings, roof)
	_pillars(maker, cabin)
	for z: float in [-1.42, 1.4]:
		for side: float in [-1.0, 1.0]:
			_wheel(maker, Vector3(side * (0.93 if tall else 0.9), 0.34, z), side)
	_details(maker, body)
	return maker.build(CityMeshes.material("cars"))


## Для дальних планов: тот же силуэт из двух коробок.
static func simple(tall := false) -> ArrayMesh:
	var maker := MeshMaker.new()
	var top := 1.74 if tall else 1.42
	maker.paint(Color.WHITE, Vector2(PAINT, 0))
	maker.box(Vector3(0, 0.6, 0), Vector3(1.84, 0.7, 4.5), 0.94)
	maker.box(Vector3(0, top, -0.4), Vector3(1.36, 0.05, 1.5))
	maker.paint(Color.WHITE, Vector2(GLASS, 0))
	maker.box(Vector3(0, (0.9 + top) / 2, -0.35), Vector3(1.66, top - 0.9, 2.7), 0.8)
	for side: float in [-1.0, 1.0]:
		maker.paint(Color.WHITE, Vector2(HEAD, 0))
		maker.box(Vector3(side * 0.6, 0.68, 2.2), Vector3(0.4, 0.18, 0.1))
		maker.paint(Color.WHITE, Vector2(TAIL, 0))
		maker.box(Vector3(side * 0.6, 0.76, -2.2), Vector3(0.4, 0.16, 0.1))
	return maker.build(CityMeshes.material("cars"))


## Сечение от левого порога через верх к правому.
static func _body_ring(z: float, w: float, top: float, low: float) -> Array[Vector3]:
	var half := [
		Vector2(w * 0.88, low),
		Vector2(w, low + 0.2),
		Vector2(w * 0.985, top - 0.14),
		Vector2(w * 0.9, top - 0.02),
		Vector2(w * 0.5, top + 0.02)
	]
	return _mirror(half, z)


static func _cabin_ring(z: float, w: float, belt: float, roof: float) -> Array[Vector3]:
	var rise := maxf(roof - belt, 0.02)
	var half := [
		Vector2(w, belt),
		Vector2(w * 0.93, belt + rise * 0.55),
		Vector2(w * 0.8, belt + rise * 0.92),
		Vector2(w * 0.45, belt + rise)
	]
	return _mirror(half, z)


static func _mirror(half: Array, z: float) -> Array[Vector3]:
	var ring: Array[Vector3] = []
	for point: Vector2 in half:
		ring.append(Vector3(-point.x, point.y, z))
	for i in range(half.size() - 1, -1, -1):
		ring.append(Vector3(half[i].x, half[i].y, z))
	return ring


## Натягивает оболочку на сечения; part_of(станция, полоса) выбирает материал.
static func _loft(maker: MeshMaker, rings: Array, part_of: Callable) -> void:
	var normals: Array = []
	for i in rings.size():
		var line: Array[Vector3] = []
		for j in rings[i].size():
			var along: Vector3 = rings[mini(i + 1, rings.size() - 1)][j] - rings[maxi(i - 1, 0)][j]
			var across: Vector3 = (
				rings[i][mini(j + 1, rings[i].size() - 1)] - rings[i][maxi(j - 1, 0)]
			)
			line.append(along.cross(across).normalized())
		normals.append(line)
	for i in rings.size() - 1:
		for j in rings[i].size() - 1:
			maker.paint(Color.WHITE, Vector2(part_of.call(i, j), 0))
			var points: Array[Vector3] = [
				rings[i][j], rings[i][j + 1], rings[i + 1][j + 1], rings[i + 1][j]
			]
			maker.patch(
				points, [normals[i][j], normals[i][j + 1], normals[i + 1][j + 1], normals[i + 1][j]]
			)


static func _cap(maker: MeshMaker, ring: Array, normal: Vector3) -> void:
	maker.paint(Color.WHITE, Vector2(PAINT, 0))
	for i in ring.size() / 2 - 1:
		var j := ring.size() - 1 - i
		maker.quad(ring[i], ring[i + 1], ring[j - 1], ring[j], normal)


## Стойки поверх стекла: без них салон выглядит аквариумом.
static func _pillars(maker: MeshMaker, cabin: Array) -> void:
	maker.paint(Color.WHITE, Vector2(PAINT, 0))
	for side: float in [-1.0, 1.0]:
		for pair: Array in [[0, 1], [4, 3]]:
			var low: Array = cabin[pair[0]]
			var high: Array = cabin[pair[1]]
			maker.beam(
				Vector3(side * low[1] * 0.97, 0.92, low[0]),
				Vector3(side * high[1] * 0.81, high[2] - 0.05, high[0]),
				0.08
			)
		var middle: Array = cabin[2]
		var roof := Vector3(side * middle[1] * 0.81, middle[2] - 0.06, middle[0] + 0.1)
		maker.beam(Vector3(side * middle[1] * 1.0, 0.9, middle[0] + 0.1), roof, 0.07)


static func _wheel(maker: MeshMaker, center: Vector3, side: float) -> void:
	const SIDES := 12
	var out := Vector3.RIGHT * side
	for i in SIDES:
		var a := TAU * i / SIDES
		var b := TAU * (i + 1) / SIDES
		var from := Vector3(0, sin(a), cos(a))
		var to := Vector3(0, sin(b), cos(b))
		maker.paint(Color.WHITE, Vector2(RUBBER, 0))
		# Тень арки, протектор и боковина шины.
		var arch := center + out * 0.012
		maker.triangle(arch, arch + from * 0.4, arch + to * 0.4, out)
		var face := center + out * 0.03
		maker.quad(
			center - out * 0.2 + from * 0.33,
			center - out * 0.2 + to * 0.33,
			face + to * 0.33,
			face + from * 0.33,
			(from + to).normalized()
		)
		maker.triangle(face, face + from * 0.33, face + to * 0.33, out)
		if i % 2 == 0:
			maker.paint(Color.WHITE, Vector2(ALLOY, 0))
			var rim := face + out * 0.012
			maker.triangle(rim, rim + from * 0.23, rim + to * 0.23, out)


static func _details(maker: MeshMaker, body: Array) -> void:
	var hood: float = body[7][2]
	var trunk: float = body[1][2]
	for side: float in [-1.0, 1.0]:
		maker.paint(Color.WHITE, Vector2(HEAD, 0))
		maker.box(Vector3(side * 0.58, hood - 0.06, 2.16), Vector3(0.34, 0.13, 0.16))
		maker.paint(Color.WHITE, Vector2(TAIL, 0))
		maker.box(Vector3(side * 0.62, trunk - 0.13, -2.16), Vector3(0.36, 0.13, 0.12))
		maker.paint(Color.WHITE, Vector2(PAINT, 0))
		maker.box(Vector3(side * 1.0, 1.0, 0.78), Vector3(0.2, 0.13, 0.1))
	maker.paint(Color.WHITE, Vector2(RUBBER, 0))
	maker.box(Vector3(0, hood - 0.1, 2.24), Vector3(0.74, 0.14, 0.06))
	maker.box(Vector3(0, 0.36, 2.2), Vector3(1.3, 0.14, 0.12))
	maker.box(Vector3(0, 0.38, -2.2), Vector3(1.4, 0.16, 0.1))
	maker.box(Vector3(0, 0.27, 0), Vector3(1.6, 0.12, 4.1))
	maker.paint(Color.WHITE, Vector2(ALLOY, 0))
	maker.box(Vector3(0, 0.55, -2.26), Vector3(0.5, 0.12, 0.03))
