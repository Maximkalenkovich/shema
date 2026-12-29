class_name CityScenery
extends Node3D
## Окрестности: земля, океан, пляж с пирсом и колесом обозрения, холмы с виллами и буквами,
## эстакады, порт, прожекторы, вертолёт и самолёт.

const SEED := 90210
const PIER_CENTER := Vector3(-185, 2.6, 352)
const PIER_LENGTH := 210.0
const WHEEL_RADIUS := 24.0
const HILLS_Z := -40.0
const HILLS_DEPTH := 1500.0
const HILLS_STEP := 24.0
const SIGN_TEXT := "СХЕМАВУД"
const SIGN_POSITION := Vector3(700, 0, -420)
const WATER_Y := -1.6

var _layout: CityLayout
var _batches: CityBatches
var _rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()
var _wheel := Node3D.new()
var _searchlights: Array[Node3D] = []
var _helicopter := Node3D.new()
var _plane := Node3D.new()


func _init(layout: CityLayout, batches: CityBatches) -> void:
	_layout = layout
	_batches = batches
	_rng.seed = SEED
	_noise.seed = SEED
	_noise.frequency = 0.0032
	_noise.fractal_octaves = 4


func build() -> void:
	_ground()
	_hills()
	_villas()
	_hill_road()
	_letters()
	_beach()
	_pier()
	_ferris_wheel()
	_highways()
	_port()
	_flyers()
	for spot: Vector3 in [Vector3(-18, 0, 12), Vector3(18, 0, 12), Vector3(0, 0, -12)]:
		_searchlight(_layout.buildings["club"].box.get_center() * Vector3(1, 0, 1) + spot)


## clock — секунды города: на паузе всё замирает вместе с людьми и машинами.
func animate(clock: float) -> void:
	_wheel.rotation.z = clock * 0.05
	for i in _searchlights.size():
		var turn := clock * (0.16 + i * 0.05) + i * 2.1
		_searchlights[i].rotation = Vector3(0.45 * sin(turn), 0, 0.5 * cos(turn * 0.8))
	var circle := clock * 0.055
	var middle := _layout.center()
	_helicopter.position = Vector3(
		middle.x + cos(circle) * 420, 190 + 14 * sin(clock * 0.3), middle.z + sin(circle) * 260
	)
	_helicopter.rotation.y = -circle + PI
	var flight := fposmod(clock * 55.0, 6400.0)
	_plane.position = Vector3(4200 - flight, 330 + flight * 0.05, 1250)


## Высота холмов; у города плавно спускается до нуля.
func hill_height(x: float, z: float) -> float:
	var away := HILLS_Z - z
	if away <= 0:
		return 0.0
	var ridge := 0.5 + 0.5 * _noise.get_noise_2d(x, z)
	var rise := smoothstep(0.0, 520.0, away)
	var coast := smoothstep(-160.0, 260.0, x)
	return rise * (70.0 + 250.0 * ridge) * (0.25 + 0.75 * coast) + ridge * minf(away * 0.12, 9.0)


func _mesh_node(mesh: Mesh, at := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	add_child(node)
	return node


func _ground() -> void:
	var size := _layout.size()
	var map := Image.create(_layout.cols, _layout.rows, false, Image.FORMAT_RGB8)
	for x in _layout.cols:
		for y in _layout.rows:
			map.set_pixel(x, y, Color(String(_layout.district_at(Vector2i(x, y)).ground)))
	var material := CityMeshes.material("ground")
	material.set_shader_parameter("blocks", ImageTexture.create_from_image(map))
	var land := PlaneMesh.new()
	land.size = Vector2(4000 - CityLayout.COAST_X, size.y + 60 + 2200)
	land.material = material
	var middle_x := (4000 + CityLayout.COAST_X) / 2
	var node := _mesh_node(land, Vector3(middle_x, 0, (size.y + 60 - 2200) / 2))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Обрыв у южного берега и под песком.
	_batches.add_scaled(
		"block",
		Vector3(middle_x, -8, size.y + 60),
		Vector3(land.size.x, 8, 2),
		Color(0.42, 0.4, 0.37)
	)
	var sea := PlaneMesh.new()
	sea.size = Vector2(12000, 12000)
	sea.material = CityMeshes.material("water")
	var water := _mesh_node(sea, Vector3(0, WATER_Y, 1000))
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _hills() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(0)
	var from := CityLayout.COAST_X
	var columns := int((3600.0 - from) / HILLS_STEP)
	var lines := int(HILLS_DEPTH / HILLS_STEP)
	for row in lines + 1:
		for column in columns + 1:
			var x := from + column * HILLS_STEP
			var z := HILLS_Z - row * HILLS_STEP
			tool.set_uv(Vector2(column, row))
			tool.add_vertex(Vector3(x, hill_height(x, z) - 0.4, z))
	for row in lines:
		for column in columns:
			var a := row * (columns + 1) + column
			var b := a + columns + 1
			for index: int in [a, b, a + 1, a + 1, b, b + 1]:
				tool.add_index(index)
	tool.generate_normals()
	var mesh := tool.commit()
	mesh.surface_set_material(0, CityMeshes.material("hills"))
	_mesh_node(mesh)
	for i in 900:
		var x := _rng.randf_range(from + 60, 2400)
		var z := HILLS_Z - pow(_rng.randf(), 1.5) * 900 - 10
		var turn := Basis(Vector3.UP, _rng.randf() * TAU)
		var scale := Basis.from_scale(Vector3.ONE * _rng.randf_range(1.0, 2.4))
		_batches.add("tree", Transform3D(turn * scale, Vector3(x, hill_height(x, z) - 0.6, z)))


func _villas() -> void:
	for i in 210:
		var x := _rng.randf_range(80, 1700)
		var z := HILLS_Z - _rng.randf_range(35, 430)
		if absf(x - SIGN_POSITION.x) < 210 and z < -300:
			continue
		var y := hill_height(x, z)
		var size := Vector3(
			_rng.randf_range(12, 24), _rng.randf_range(4, 9), _rng.randf_range(9, 14)
		)
		var wall := Color(0.93, 0.91, 0.86).darkened(_rng.randf() * 0.2)
		var look := Color(_rng.randf(), CityBuilder.RIBBON, 0.75, 0.0)
		# Терраса уходит в склон, чтобы дом не висел над ним.
		_batches.add_scaled(
			"block",
			Vector3(x, y - 9, z + 4),
			Vector3(size.x + 8, 10, size.z + 14),
			Color(0.6, 0.55, 0.48)
		)
		_batches.add_house(Vector3(x, y + 1, z), size, wall, look)
		if _rng.randf() < 0.6:
			var pool := Vector3(x, y + 0.95, z + size.z / 2 + 4)
			_batches.add_scaled("pool", pool, Vector3(9, 1, 4), Color.WHITE)
		var palm := Transform3D(Basis(), Vector3(x + size.x / 2 + 2, y + 1, z + 5))
		_batches.add("palm", palm)


## Серпантин: цепочка фонарей вдоль линии одной высоты.
func _hill_road() -> void:
	for level: float in [38.0, 92.0]:
		var x := 60.0
		var previous := Vector3.INF
		while x < 1750:
			var z := HILLS_Z
			while hill_height(x, z) < level and z > -900:
				z -= 6.0
			var at := Vector3(x, hill_height(x, z) + 0.4, z)
			if previous != Vector3.INF and previous.distance_to(at) < 60:
				_road_piece(previous, at)
			_batches.add("lamp", Transform3D(Basis(Vector3.UP, 0.0), at))
			previous = at
			x += 26.0


func _road_piece(from: Vector3, to: Vector3) -> void:
	var middle := (from + to) / 2
	var basis := (
		Basis.looking_at(to - from) * Basis.from_scale(Vector3(8, 0.5, from.distance_to(to) + 2))
	)
	_batches.add("block", Transform3D(basis, middle - Vector3.UP * 0.2), Color(0.2, 0.2, 0.21))


func _letters() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.95, 0.95, 0.92)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.95, 0.85)
	material.emission_energy_multiplier = 0.0
	material.resource_name = "letters"
	var step := 50.0
	var from := SIGN_POSITION.x - (SIGN_TEXT.length() - 1) / 2.0 * step
	# Буквы идут почти ровной строкой: низины закрывают опоры.
	var line := 0.0
	for i in SIGN_TEXT.length():
		line = maxf(line, hill_height(from + i * step, SIGN_POSITION.z))
	for i in SIGN_TEXT.length():
		var text := TextMesh.new()
		text.text = SIGN_TEXT[i]
		text.font_size = 64
		text.pixel_size = 0.9
		text.depth = 3.0
		text.material = material
		var x := from + i * step
		var z := SIGN_POSITION.z + _rng.randf_range(-5, 5)
		var node := _mesh_node(text, Vector3(x, lerpf(hill_height(x, z), line, 0.8) + 27.0, z))
		node.rotation.y = _rng.randf_range(-0.06, 0.06)
		node.add_to_group("city_letters")
		for side: float in [-9.0, 9.0]:
			var post := Vector3(x + side, hill_height(x + side, z) - 2, z - 1.5)
			var tall := node.position.y - post.y
			_batches.add_scaled("block", post, Vector3(0.9, tall, 0.9), Color(0.5, 0.5, 0.5))


func _beach() -> void:
	var length := _layout.size().y
	for i in int(length / 16.0):
		for x: float in [-17.0, -31.0]:
			var at := Vector3(x + _rng.randf_range(-0.6, 0.6), 0, i * 16.0 + 8.0)
			var scale := Basis.from_scale(Vector3.ONE * _rng.randf_range(1.1, 1.6))
			_batches.add("palm", Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * scale, at))
	for i in int(length / 32.0):
		_batches.add(
			"lamp", Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(-21.6, 0, i * 32.0 + 16.0))
		)
	for i in 150:
		var at := Vector3(_rng.randf_range(-98, -38), 0, _rng.randf_range(20, length - 20))
		var color := Color.from_hsv(_rng.randf(), 0.7, 0.9)
		_batches.add_scaled("block", at, Vector3(0.08, 2.1, 0.08), Color(0.9, 0.9, 0.88))
		_batches.add_scaled("drum", at + Vector3.UP * 2.0, Vector3(2.8, 0.25, 2.8), color)
		var towel := Color.from_hsv(_rng.randf(), 0.5, 0.95)
		_batches.add_scaled("block", at + Vector3(1.6, 0, 0.6), Vector3(0.9, 0.08, 1.9), towel)


func _pier() -> void:
	var maker := MeshMaker.new()
	maker.paint(Color(0.45, 0.35, 0.26))
	maker.box(Vector3(0, -0.4, 0), Vector3(PIER_LENGTH, 0.8, 20))
	maker.box(Vector3(-PIER_LENGTH / 2 - 26, -0.4, 0), Vector3(60, 0.8, 66))
	maker.paint(Color(0.3, 0.24, 0.19))
	for i in 27:
		for z: float in [-8.5, 0.0, 8.5]:
			maker.box(Vector3(-PIER_LENGTH / 2 + i * 8.0, -4, z), Vector3(0.6, 7.4, 0.6))
	for i in 53:
		for z: float in [-9.8, 9.8]:
			var x := -PIER_LENGTH / 2 + i * 4.0
			maker.paint(Color(0.85, 0.83, 0.78))
			maker.box(Vector3(x, 0.55, z), Vector3(0.12, 1.1, 0.12))
			maker.paint(Color.WHITE, Vector2(CityMeshes.CHASE, i / 53.0))
			maker.box(Vector3(x, 1.2, z), Vector3.ONE * 0.34)
	_mesh_node(maker.build(CityMeshes.material("solid")), PIER_CENTER)
	for i in 6:
		var at := PIER_CENTER + Vector3(-70 + i * 24, 0, -6.2)
		var hue := _rng.randf_range(0.02, 1.0)
		_batches.add_house(
			at,
			Vector3(9, 4.6, 5),
			Color.from_hsv(hue, 0.4, 0.9),
			Color(hue, CityBuilder.SHOPS, 0.8, hue)
		)


func _ferris_wheel() -> void:
	var hub := PIER_CENTER + Vector3(-PIER_LENGTH / 2 - 26, WHEEL_RADIUS + 5, 0)
	var stand := MeshMaker.new()
	stand.paint(Color(0.85, 0.85, 0.88))
	for z: float in [-4.0, 4.0]:
		for x: float in [-11.0, 11.0]:
			stand.beam(Vector3(0, 0, z), Vector3(x, -WHEEL_RADIUS - 5, z * 1.6), 0.9)
	stand.beam(Vector3(0, 0, -4.4), Vector3(0, 0, 4.4), 1.4)
	_mesh_node(stand.build(CityMeshes.material("solid")), hub)
	var maker := MeshMaker.new()
	var spokes := 20
	for i in spokes:
		var a := TAU * i / spokes
		var b := TAU * (i + 1) / spokes
		var from := Vector3(cos(a), sin(a), 0) * WHEEL_RADIUS
		var to := Vector3(cos(b), sin(b), 0) * WHEEL_RADIUS
		for z: float in [-1.8, 1.8]:
			var shift := Vector3(0, 0, z)
			maker.paint(Color.WHITE, Vector2(CityMeshes.CHASE, float(i) / spokes))
			maker.beam(from + shift, to + shift, 0.5)
			maker.beam(shift, from + shift, 0.22)
		maker.paint(Color.from_hsv(float(i) / spokes, 0.65, 0.95), Vector2(CityMeshes.NIGHT, 0.7))
		maker.box(from * 1.02, Vector3(2.4, 2.4, 2.4))
	_wheel.position = hub
	var node := MeshInstance3D.new()
	node.mesh = maker.build(CityMeshes.material("solid"))
	_wheel.add_child(node)
	add_child(_wheel)


## Полотно повторяет подъём из drive() в traffic.gdshaderinc.
func _highways() -> void:
	var size := _layout.size()
	var z := 3 * CityLayout.PITCH.y
	var x := 12 * CityLayout.PITCH.x
	var east := func(way: float) -> Vector3:
		var rise := smoothstep(-10.0, 170.0, way)
		return Vector3(way, CityTraffic.HIGHWAY_X_HEIGHT * rise, z)
	var north := func(way: float) -> Vector3:
		var rise := 1.0 - smoothstep(720.0, 900.0, way)
		return Vector3(x, CityTraffic.HIGHWAY_Z_HEIGHT * rise, way)
	_deck(east, CityTraffic.HIGHWAY_START, CityTraffic.HIGHWAY_EAST, Vector3.BACK, 84.0)
	_deck(north, CityTraffic.HIGHWAY_NORTH, size.y + 4.0, Vector3.RIGHT, 64.0)


func _deck(path: Callable, from: float, to: float, across: Vector3, pillar_step: float) -> void:
	var maker := MeshMaker.new()
	var way := from
	while way < to:
		var a: Vector3 = path.call(way)
		var b: Vector3 = path.call(minf(way + 12.0, to))
		var lift := Vector3.UP * 0.35
		maker.paint(Color(0.17, 0.17, 0.185))
		maker.quad(
			a + lift - across * 11,
			a + lift + across * 11,
			b + lift + across * 11,
			b + lift - across * 11,
			Vector3.UP
		)
		maker.paint(Color(0.62, 0.6, 0.57))
		var down := Vector3.DOWN * 0.9
		maker.quad(
			a + down - across * 11,
			a + down + across * 11,
			b + down + across * 11,
			b + down - across * 11,
			Vector3.DOWN
		)
		for side: float in [-11.0, -0.0, 11.0]:
			maker.beam(a + lift + across * side, b + lift + across * side, 0.9)
		maker.paint(Color(0.8, 0.8, 0.78))
		for side: float in [-7.5, -4.1, 4.1, 7.5]:
			var lane := across * side + lift + Vector3.UP * 0.04
			var half := a.lerp(b, 0.45)
			maker.quad(
				a + lane - across * 0.09,
				a + lane + across * 0.09,
				half + lane + across * 0.09,
				half + lane - across * 0.09,
				Vector3.UP
			)
		way += 12.0
	var pillar := from + pillar_step / 2
	while pillar < to:
		var top: Vector3 = path.call(pillar)
		if top.y > 3.0:
			maker.paint(Color(0.6, 0.58, 0.55))
			maker.box(Vector3(top.x, top.y / 2 - 0.5, top.z), Vector3(1.6, top.y, 1.6))
			maker.box(top + Vector3.DOWN * 1.3, Vector3(1.6, 0.9, 1.6) + across.abs() * 15)
		if top.y > 1.0:
			for side: float in [-10.6, 10.6]:
				var turn := atan2(-across.x * side, -across.z * side)
				_batches.add("lamp", Transform3D(Basis(Vector3.UP, turn), top + across * side))
		pillar += pillar_step / 2
	_mesh_node(maker.build(CityMeshes.material("solid")))


func _port() -> void:
	var shore := _layout.size().y + 60
	for i in 4:
		var at := Vector3(1000 + i * 130, 0, shore - 16)
		var maker := MeshMaker.new()
		maker.paint(Color(0.85, 0.36, 0.14))
		for x: float in [-9.0, 9.0]:
			for z: float in [-9.0, 9.0]:
				maker.beam(Vector3(x, 0, z), Vector3(x * 0.9, 34, z * 0.8), 1.3)
		maker.box(Vector3(0, 35, 16), Vector3(4, 2.4, 72))
		maker.box(Vector3(0, 35, 0), Vector3(20, 2, 18))
		maker.beam(Vector3(0, 52, 0), Vector3(0, 36, 48), 0.6)
		maker.beam(Vector3(0, 36, 0), Vector3(0, 52, 0), 1.2)
		maker.paint(Color(0.6, 0.1, 0.1), Vector2(CityMeshes.BEACON, i * 0.23))
		maker.box(Vector3(0, 53, 0), Vector3.ONE * 1.6)
		maker.paint(Color(1.0, 0.85, 0.6), Vector2(CityMeshes.NIGHT, 7.0))
		maker.box(Vector3(0, 33.2, 40), Vector3(2.5, 0.4, 2.5))
		_mesh_node(maker.build(CityMeshes.material("solid")), at)
	for i in 2:
		_ship(Vector3(1070 + i * 260, WATER_Y, shore + 34))


func _ship(at: Vector3) -> void:
	var maker := MeshMaker.new()
	maker.paint(Color(0.14, 0.2, 0.32))
	maker.box(Vector3(0, 4, 0), Vector3(170, 9, 26))
	maker.paint(Color(0.55, 0.14, 0.1))
	maker.box(Vector3(0, 0, 0), Vector3(168, 2, 25))
	maker.paint(Color(0.9, 0.9, 0.86))
	maker.box(Vector3(70, 17, 0), Vector3(16, 18, 22))
	maker.paint(Color(1.0, 0.8, 0.5), Vector2(CityMeshes.NIGHT, 3.0))
	maker.box(Vector3(61.8, 22, 0), Vector3(0.4, 1.6, 18))
	_mesh_node(maker.build(CityMeshes.material("solid")), at)
	for column in 9:
		for row in 7:
			for level in _rng.randi_range(1, 4):
				var paints := CityBuilder.CONTAINERS
				_batches.add_scaled(
					"block",
					at + Vector3(-72 + column * 13.5, 8.5 + level * 2.6 - 2.6, -9 + row * 3.0),
					Vector3(12.2, 2.55, 2.5),
					Color(String(paints[_rng.randi() % paints.size()]))
				)


static func beam_material(tint: Color, power: float, always := 0.0) -> ShaderMaterial:
	var material := CityMeshes.material("beam").duplicate() as ShaderMaterial
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("power", power)
	material.set_shader_parameter("always", always)
	return material


func _searchlight(at: Vector3) -> void:
	var pivot := Node3D.new()
	pivot.position = at + Vector3.UP * 20
	var node := MeshInstance3D.new()
	node.mesh = CityMeshes.light_cone(320.0, 16.0)
	node.material_override = beam_material(Color(0.9, 0.7, 1.0), 0.35)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(node)
	add_child(pivot)
	_searchlights.append(pivot)


func _flyers() -> void:
	var maker := MeshMaker.new()
	maker.paint(Color(0.1, 0.12, 0.16))
	maker.box(Vector3.ZERO, Vector3(2.4, 2.4, 6), 0.8)
	maker.beam(Vector3(0, 0.3, -3), Vector3(0, 0.8, -9), 0.5)
	maker.box(Vector3(0, 1.8, 0), Vector3(12, 0.1, 0.5))
	maker.paint(Color.RED, Vector2(CityMeshes.BEACON, 0.1))
	maker.box(Vector3(0, -1.3, 0), Vector3.ONE * 0.6)
	_helicopter.add_child(_flyer_mesh(maker))
	var cone := MeshInstance3D.new()
	cone.mesh = CityMeshes.light_cone(195.0, 17.0, 0.4)
	cone.material_override = beam_material(Color(0.8, 0.9, 1.0), 0.3)
	cone.rotation = Vector3(PI - 0.25, 0, 0)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_helicopter.add_child(cone)
	add_child(_helicopter)

	maker = MeshMaker.new()
	maker.paint(Color(0.92, 0.93, 0.95))
	maker.box(Vector3.ZERO, Vector3(38, 4, 4))
	maker.box(Vector3(2, -0.5, 0), Vector3(6, 0.6, 36))
	maker.box(Vector3(16, 4, 0), Vector3(5, 7, 0.6))
	maker.paint(Color.RED, Vector2(CityMeshes.BEACON, 0.5))
	maker.box(Vector3(0, -2.4, 0), Vector3.ONE * 1.4)
	maker.paint(Color(1, 1, 0.9), Vector2(CityMeshes.NIGHT, 14.0))
	maker.box(Vector3(-19, -1, 0), Vector3(0.6, 1, 2))
	_plane.add_child(_flyer_mesh(maker))
	add_child(_plane)


func _flyer_mesh(maker: MeshMaker) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = maker.build(CityMeshes.material("solid"))
	return node
