class_name CityPlants
extends RefCounted
## Деревья и пальмы: ствол из граней, крона из карточек с фото листьев (foliage.gdshader).

const SEED := 51
const CROWN_CARDS := 74
const FRONDS := 26
const FROND_STEPS := 4


static func tree() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var wood := MeshMaker.new()
	wood.smooth = true
	wood.paint(Color(0.3, 0.24, 0.19))
	wood.cylinder(Vector3.ZERO, 2.2, 0.2, 0.13, 7)
	var middle := Vector3(0, 3.7, 0)
	for i in 5:
		var turn := TAU * i / 5 + 0.4
		var tip := middle + Vector3(cos(turn) * 1.1, 0.2 + 0.3 * (i % 2), sin(turn) * 1.1)
		wood.beam(Vector3(0, 1.9, 0), tip, 0.09)
	var crown := MeshMaker.new()
	crown.sway = 0.6
	for i in CROWN_CARDS:
		# Точки по спирали на сфере: крона густая со всех сторон.
		var height := 1.0 - 2.0 * (i + 0.5) / CROWN_CARDS
		var turn := i * 2.39996
		var flat := sqrt(1.0 - height * height)
		var out := Vector3(cos(turn) * flat, height, sin(turn) * flat)
		var far := rng.randf_range(0.55, 1.0)
		var at := middle + out * Vector3(1.9, 1.6, 1.9) * far
		var shade := lerpf(0.45, 1.0, far) * lerpf(0.7, 1.05, height * 0.5 + 0.5)
		var facing := (out + _any(rng) * 0.7).normalized()
		_leaf_card(crown, at, facing, rng.randf_range(0.75, 1.1), out, shade, rng)
	var mesh := wood.build(CityMeshes.material("solid"))
	return crown.build(CityMeshes.foliage("leaves", Color(0.72, 0.74, 0.58)), mesh)


static func palm() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var wood := MeshMaker.new()
	wood.smooth = true
	# Кольца ствола: каждое чуть расширяется кверху.
	for i in 8:
		var k := i / 8.0
		wood.sway = k * k
		wood.paint(Color(0.36, 0.3, 0.24) if i % 2 == 0 else Color(0.29, 0.24, 0.19))
		var radius := lerpf(0.3, 0.16, sqrt(k))
		wood.cylinder(Vector3(0.35 * k * k, i * 1.23, 0), 1.25, radius, radius * 1.1, 5)
	var top := Vector3(0.35, 9.8, 0)
	var crown := MeshMaker.new()
	for i in FRONDS:
		var k := (i + 0.5) / FRONDS
		# Молодые листья торчат вверх, старые свисают вдоль ствола.
		var rise := lerpf(1.25, -0.75, pow(k, 0.8))
		_frond(crown, top, i * 2.39996, rise, rng.randf_range(2.9, 3.6), lerpf(1.05, 0.6, k))
	var mesh := wood.build(CityMeshes.material("solid"))
	return crown.build(CityMeshes.foliage("frond", Color(0.62, 0.64, 0.5)), mesh)


static func _any(rng: RandomNumberGenerator) -> Vector3:
	return Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))


static func _leaf_card(
	maker: MeshMaker,
	at: Vector3,
	facing: Vector3,
	size: float,
	out: Vector3,
	shade: float,
	rng: RandomNumberGenerator
) -> void:
	var right := facing.cross(Vector3.UP if absf(facing.y) < 0.9 else Vector3.RIGHT).normalized()
	right = right.rotated(facing, rng.randf() * TAU) * size
	var up := right.cross(facing)
	maker.paint(Color(shade, shade, shade).linear_to_srgb())
	var points: Array[Vector3] = [
		at - right - up, at + right - up, at + right + up, at - right + up
	]
	var normals: Array[Vector3] = []
	for point in points:
		normals.append((out + (point - at) * 0.35 + Vector3.UP * 0.25).normalized())
	maker.patch(points, normals, [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])


## Лист дугой от верхушки: две половины сложены домиком вдоль жилки.
static func _frond(
	maker: MeshMaker, top: Vector3, turn: float, rise: float, length: float, shade: float
) -> void:
	var out := Vector3(cos(turn), 0, sin(turn))
	var side := Vector3(-sin(turn), 0, cos(turn)) * 0.5
	var at := top
	maker.paint(Color(shade, shade, shade).linear_to_srgb())
	for i in FROND_STEPS:
		var angle := rise - 0.42 * i
		var next := at + (out * cos(angle) + Vector3.UP * sin(angle)) * length / FROND_STEPS
		var low := float(i) / FROND_STEPS
		var high := float(i + 1) / FROND_STEPS
		var normal := (Vector3.UP * cos(angle) - out * sin(angle)).normalized()
		maker.sway = 1.0 + low
		for half: float in [-1.0, 1.0]:
			var edge := side * half - normal * 0.16
			var lit := (normal + side * half).normalized()
			var points: Array[Vector3] = [at, next, next + edge, at + edge]
			var rim := 0.5 + 0.5 * half
			maker.patch(
				points,
				[lit, lit, lit, lit],
				[
					Vector2(0.5, 1 - low),
					Vector2(0.5, 1 - high),
					Vector2(rim, 1 - high),
					Vector2(rim, 1 - low)
				]
			)
		at = next
