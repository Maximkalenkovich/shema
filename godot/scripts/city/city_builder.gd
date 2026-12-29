class_name CityBuilder
extends RefCounted
## Застройка кварталов по районам, ключевые здания, фонари, светофоры и вывески.

const SEED := 1977
## Стили facade.gdshader.
const GLASS := 0.0
const FLATS := 1.0
const SHED := 2.0
const SHOPS := 3.0
const RIBBON := 4.0
## Высота этажа, повторена в facade.gdshader.
const FLOOR_HEIGHT := 3.4

const WALLS := {
	towers = ["#5f7a8f", "#7b8c99", "#3f5566", "#92a3a8", "#6b6f86", "#8a7f74"],
	strip = ["#6b3b52", "#3d4a72", "#8a4b3a", "#4b3a66", "#2f5a63", "#7a5a34"],
	center = ["#c9a27e", "#b98a6c", "#d8c6a4", "#a9b0a6", "#c4b3a8", "#8f7564"],
	beach = ["#f0c9b0", "#b9dcd6", "#f2e2b4", "#e8b7bd", "#c3d4ea", "#f4efe4"],
	panel = ["#cfc4ae", "#bfae96", "#c9ccc6", "#d6bfa5", "#b4b8b0"],
	industrial = ["#8d8f8c", "#a08c74", "#77858c", "#9c9a86", "#84705f"],
	houses = ["#e6d3b5", "#d9b79a", "#cfd8cf", "#e8e0d2", "#d7c0b0", "#b9c9d3"],
}
const ROOFS := ["#9a5f48", "#86503e", "#66564e", "#77675a", "#a0725a"]
const CONTAINERS := ["#8a3b2a", "#2c5470", "#a07a35", "#3c6149", "#6d6f72", "#7a4a35"]

var _layout: CityLayout
var _batches: CityBatches
var _root: Node3D
var _rng := RandomNumberGenerator.new()
var _taken: Dictionary[Vector3i, bool]


func _init(layout: CityLayout, batches: CityBatches, root: Node3D) -> void:
	_layout = layout
	_batches = batches
	_root = root
	_rng.seed = SEED
	_taken = layout.taken_lots()
	batches.define("house", CityMeshes.house_box())
	batches.define("roof", CityMeshes.roof(), 1800.0)
	batches.define("drum", CityMeshes.drum())
	batches.define("block", CityMeshes.block())
	batches.define("pool", CityMeshes.pool(), 1500.0, false)
	batches.define("beacon", CityMeshes.beacon())
	batches.define("palm", CityPlants.palm(), 1500.0)
	batches.define("tree", CityPlants.tree(), 1500.0)
	batches.define("container", CityMeshes.container(), 2200.0)
	batches.define("hvac", CityMeshes.hvac(), 900.0)
	batches.define("exit", CityMeshes.roof_exit(), 1400.0)
	batches.define("tank", CityMeshes.water_tank(), 1400.0)
	batches.define("balcony", CityMeshes.balcony(), 900.0)
	batches.define("awning", CityMeshes.awning(), 700.0)
	batches.define("lamp", CityMeshes.lamp(), 2200.0, false)
	batches.define("signal", CityMeshes.signal_post(), 700.0, false)
	batches.define("billboard", CityMeshes.billboard(), 2200.0)


func build() -> void:
	for x in _layout.cols:
		for y in _layout.rows:
			var block := Vector2i(x, y)
			if _layout.parks.has(block):
				_park(block)
			else:
				_block(block)
	for id in _layout.buildings:
		_key_building(id)
	_streets()


func _block(block: Vector2i) -> void:
	var style: String = _layout.district_at(block).style
	match style:
		"towers":
			_towers(block)
		"panel":
			_panels(block)
		"industrial":
			_industrial(block)
		"houses":
			_houses(block)
		_:
			_mixed(block, style)


func _wall(style: String) -> Color:
	var options: Array = WALLS[style]
	var color := Color(String(options[_rng.randi() % options.size()]))
	return color.lightened(_rng.randf() * 0.12).darkened(_rng.randf() * 0.12)


func _look(style: float, lit: float, neon := 0.0) -> Color:
	return Color(_rng.randf(), style, lit, neon)


func _is_free(block: Vector2i, lots: Rect2i) -> bool:
	for x in range(lots.position.x, lots.end.x):
		for y in range(lots.position.y, lots.end.y):
			if _taken.has(Vector3i(block.x, block.y, y * CityLayout.LOTS.x + x)):
				return false
	return true


## Башни растут к центру района: от 40 м на краю до 250 м в середине.
func _towers(block: Vector2i) -> void:
	if not _is_free(block, Rect2i(0, 0, 3, 2)):
		return
	var middle := Vector2(8.6, 5.4)
	var near := clampf(1.0 - Vector2(block).distance_to(middle) / 4.2, 0.0, 1.0)
	var center := _layout.block_center(block)
	var podium := _rng.randf_range(9, 16)
	_batches.add_house(center, Vector3(58, podium, 38), _wall("center"), _look(SHOPS, 0.6))
	var count := 1 if near > 0.55 else 2
	for i in count:
		var height := lerpf(38, 215, near * near) * _rng.randf_range(0.8, 1.25)
		var side := _rng.randf_range(24, 31) if count == 1 else _rng.randf_range(18, 24)
		var offset := 0.0 if count == 1 else (i - 0.5) * 29.0
		_tower(center + Vector3(offset, podium, 0), side, height)
	_line_of_trees(block)


func _tower(base: Vector3, side: float, height: float) -> void:
	var wall := _wall("towers")
	var look := _look([GLASS, GLASS, RIBBON, FLATS][_rng.randi() % 4], _rng.randf_range(0.4, 0.75))
	if height > 110 and _rng.randf() < 0.6:
		look.a = _rng.randf_range(0.05, 1.0)
	var steps := 1 + int(height / 75.0)
	var y := 0.0
	var width := side
	for i in steps:
		var part := height / steps
		_batches.add_house(base + Vector3.UP * y, Vector3(width, part, width * 0.95), wall, look)
		y += part
		width *= 0.82
	_rooftop(base + Vector3.UP * y, width / 0.82)
	if height > 120:
		_batches.add(
			"beacon", Transform3D(Basis.from_scale(Vector3.ONE * 1.6), base + Vector3.UP * y)
		)


## Техника на крыше: выход, кондиционеры, иногда водяной бак.
func _rooftop(at: Vector3, width: float) -> void:
	var spots: Array[Vector2] = [
		Vector2(-0.25, -0.22), Vector2(0.25, -0.2), Vector2(-0.22, 0.24), Vector2(0.24, 0.22)
	]
	for i in spots.size():
		if width < 7.0 and i > 1:
			return
		var kind := "hvac"
		if i == 0:
			kind = "exit"
		elif i == 3:
			kind = "tank" if _rng.randf() < 0.35 else "hvac"
		if i > 0 and _rng.randf() < 0.3:
			continue
		var place := at + Vector3(spots[i].x, 0, spots[i].y) * width
		var turn := Basis(Vector3.UP, (_rng.randi() % 4) * PI / 2)
		_batches.add(kind, Transform3D(turn, place), Color.WHITE.darkened(_rng.randf() * 0.25))


## Стрип, центр и пляж: плотные дома разной высоты, на стрипе с неоном и рекламой.
func _mixed(block: Vector2i, style: String) -> void:
	var heights: Vector2 = {
		strip = Vector2(9, 30), center = Vector2(13, 46), beach = Vector2(6, 15)
	}[style]
	var x := 0
	while x < 3:
		var wide := 2 if x < 2 and _rng.randf() < 0.3 else 1
		for y in 2:
			var lots := Rect2i(x, y, wide, 1)
			if not _is_free(block, lots):
				continue
			var base := _layout.lots_center(block, lots)
			if _rng.randf() < 0.07:
				_parking_lot(base)
				continue
			_mixed_house(base, style, wide, _rng.randf_range(heights.x, heights.y))
		x += wide
	if style == "beach":
		_line_of_palms(block, 4)
	elif style == "strip":
		_line_of_palms(block, 3)
	else:
		_line_of_trees(block)


func _mixed_house(base: Vector3, style: String, wide: int, height: float) -> void:
	var size := Vector3(20 * wide - _rng.randf_range(1.0, 4.0), height, _rng.randf_range(15, 19))
	var neon := _rng.randf_range(0.02, 1.0) if style == "strip" and _rng.randf() < 0.75 else 0.0
	if style == "beach" and _rng.randf() < 0.25:
		neon = _rng.randf_range(0.02, 1.0)
	var kind: float = SHOPS if _rng.randf() < 0.65 else [FLATS, RIBBON][_rng.randi() % 2]
	_batches.add_house(base, size, _wall(style), _look(kind, _rng.randf_range(0.35, 0.7), neon))
	if kind == SHOPS:
		_awnings(base, size)
	if height > 24 and _rng.randf() < 0.5:
		var upper := Vector3(size.x * 0.7, height * 0.3, size.z * 0.7)
		_batches.add_house(base + Vector3.UP * height, upper, _wall(style), _look(FLATS, 0.5, neon))
	else:
		_rooftop(base + Vector3.UP * height, minf(size.x, size.z))
		if style == "strip" and _rng.randf() < 0.45:
			_billboard(base + Vector3.UP * height)


func _billboard(at: Vector3) -> void:
	var hue := _rng.randf()
	_batches.add("billboard", Transform3D(Basis(), at), Color.from_hsv(hue, 0.95, 0.55))
	var text: String = _layout.ads[_rng.randi() % _layout.ads.size()]
	var color := Color.from_hsv(fposmod(hue + 0.45, 1.0), 0.2, 1.0)
	for side: float in [-1.0, 1.0]:
		var label := sign_label(text, color, 1.35, 900.0)
		label.width = 900
		label.position = at + Vector3(0, 7.2, side * 0.3)
		label.rotation.y = 0.0 if side > 0 else PI
		_root.add_child(label)


func _parking_lot(base: Vector3) -> void:
	_batches.add_scaled("block", base, Vector3(18, 0.06, 18), Color(0.16, 0.16, 0.18))
	for i in 5:
		var at := base + Vector3(-7.2 + i * 3.6, 0.05, _rng.randf_range(-6, 6))
		_batches.add_scaled("block", at, Vector3(1.9, 1.35, 4.4), _car_color())


func _car_color() -> Color:
	return CityTraffic.PAINTS[_rng.randi() % CityTraffic.PAINTS.size()]


## Окраина: панельные пластины вдоль улиц и зелёный двор между ними.
func _panels(block: Vector2i) -> void:
	for row in 2:
		if not _is_free(block, Rect2i(0, row, 3, 1)):
			continue
		if _rng.randf() < 0.22:
			_yard(block, row)
			continue
		var base := _layout.lots_center(block, Rect2i(0, row, 3, 1))
		var floors: int = [5, 5, 9, 9, 12][_rng.randi() % 5]
		var width := 57.0 if floors < 12 else 30.0
		var z := -4.0 if row == 0 else 4.0
		_batches.add_house(
			base + Vector3(0, 0, z),
			Vector3(width, floors * 3.1 + 1.2, 11.5),
			_wall("panel"),
			_look(FLATS, _rng.randf_range(0.45, 0.65))
		)
		_rooftop(base + Vector3(0, floors * 3.1 + 1.2, z), 11.0)
		_balconies(base + Vector3(0, 0, z), Vector3(width, floors * 3.1 + 1.2, 11.5))
	for i in 5:
		var spot := Vector3(_rng.randf_range(-26, 26), 0, _rng.randf_range(-6, 6))
		if _taken.keys().any(func(k: Vector3i) -> bool: return Vector2i(k.x, k.y) == block):
			spot.z = _rng.randf_range(-8, -4)
		_plant("tree", _layout.block_center(block) + spot, _rng.randf_range(1.3, 2.0))


func _yard(block: Vector2i, row: int) -> void:
	var base := _layout.lots_center(block, Rect2i(0, row, 3, 1))
	for i in 9:
		_plant(
			"tree",
			base + Vector3(_rng.randf_range(-27, 27), 0, _rng.randf_range(-8, 8)),
			_rng.randf_range(1.2, 2.2)
		)


func _industrial(block: Vector2i) -> void:
	if not _is_free(block, Rect2i(0, 0, 3, 2)):
		return
	var center := _layout.block_center(block)
	if _rng.randf() < 0.3:
		_containers(center)
		return
	var height := _rng.randf_range(8, 16)
	_batches.add_house(
		center + Vector3(-9, 0, 0), Vector3(38, height, 36), _wall("industrial"), _look(SHED, 0.5)
	)
	if _rng.randf() < 0.5:
		for z: float in [-10.0, 8.0]:
			var size := Vector3(14, _rng.randf_range(9, 17), 14)
			_batches.add_scaled("drum", center + Vector3(21, 0, z), size, Color(0.5, 0.5, 0.48))
	else:
		_batches.add_scaled(
			"drum", center + Vector3(22, 0, -8), Vector3(4, 46, 4), Color(0.44, 0.3, 0.25)
		)
		_batches.add(
			"beacon", Transform3D(Basis.from_scale(Vector3.ONE * 0.3), center + Vector3(22, 46, -8))
		)
		_containers(center + Vector3(22, 0, 9), 2)


func _containers(center: Vector3, count := 9) -> void:
	for i in count:
		var column := i % 3
		var row := i / 3
		for level in _rng.randi_range(1, 4):
			var at := center + Vector3((column - 1) * 14.0, level * 2.6, (row - 1) * 11.0)
			if count < 3:
				at = center + Vector3(0, level * 2.6, i * 4.0)
			var paint := Color(String(CONTAINERS[_rng.randi() % CONTAINERS.size()]))
			_batches.add_scaled("container", at, Vector3(12.2, 2.55, 2.5), paint)


## Ист-Сайд: одноэтажная Америка с двускатными крышами, бассейнами и пальмами.
func _houses(block: Vector2i) -> void:
	for x in 3:
		for y in 2:
			if not _is_free(block, Rect2i(x, y, 1, 1)):
				continue
			var base := _layout.lots_center(block, Rect2i(x, y, 1, 1))
			base.z += -3.0 if y == 0 else 3.0
			var size := Vector3(
				_rng.randf_range(11, 15),
				3.4 if _rng.randf() < 0.7 else 6.4,
				_rng.randf_range(8, 11)
			)
			_batches.add_house(base, size, _wall("houses"), _look(FLATS, 0.65))
			_batches.add_scaled(
				"roof",
				base + Vector3.UP * size.y,
				Vector3(size.x + 1.4, _rng.randf_range(1.8, 3.0), size.z + 1.4),
				Color(String(ROOFS[_rng.randi() % ROOFS.size()]))
			)
			var inward := 1.0 if y == 0 else -1.0
			if _rng.randf() < 0.45:
				var at := base + Vector3(_rng.randf_range(-3, 3), 0, inward * 9.0)
				_batches.add_scaled("pool", at, Vector3(6, 1, 3.4), Color.WHITE)
			var kind := "palm" if _rng.randf() < 0.55 else "tree"
			var spot := base + Vector3(8.4, 0, inward * _rng.randf_range(4, 9))
			_plant(kind, spot, _rng.randf_range(0.8, 1.1) if kind == "palm" else 1.4)


func _park(block: Vector2i) -> void:
	var center := _layout.block_center(block)
	var grass := Vector3(CityLayout.PITCH.x - 24, 0.08, CityLayout.PITCH.y - 24)
	_batches.add_scaled("block", center, grass, Color(0.26, 0.42, 0.17))
	_batches.add_scaled("block", center, Vector3(grass.x, 0.12, 3), Color(0.7, 0.63, 0.5))
	_batches.add_scaled("block", center, Vector3(3, 0.12, grass.z), Color(0.7, 0.63, 0.5))
	_batches.add_scaled("drum", center, Vector3(13, 0.5, 13), Color(0.6, 0.58, 0.54))
	_batches.add_scaled("pool", center + Vector3.UP * 0.35, Vector3(7.6, 1, 7.6), Color.WHITE)
	for i in 34:
		var spot := Vector3(_rng.randf_range(-28, 28), 0, _rng.randf_range(-18, 18))
		if absf(spot.x) < 3 or absf(spot.z) < 3 or spot.length() < 9:
			continue
		_plant("tree" if _rng.randf() < 0.75 else "palm", center + spot, _rng.randf_range(0.9, 1.7))


func _plant(kind: String, at: Vector3, scale: float) -> void:
	var turn := Basis(Vector3.UP, _rng.randf() * TAU) * Basis.from_scale(Vector3.ONE * scale)
	_batches.add(kind, Transform3D(turn, at))


func _line_of_palms(block: Vector2i, count: int) -> void:
	var center := _layout.block_center(block)
	for i in count:
		var x := (i + 0.5) / count * 60.0 - 30.0
		for side: float in [-1.0, 1.0]:
			_plant("palm", center + Vector3(x, 0, side * 21.4), _rng.randf_range(0.95, 1.35))


## Деревья вдоль тротуаров деловых кварталов.
func _line_of_trees(block: Vector2i) -> void:
	var center := _layout.block_center(block)
	for i in 5:
		for side: float in [-1.0, 1.0]:
			_plant(
				"tree",
				center + Vector3(i * 13.0 - 26.0, 0, side * 21.6),
				_rng.randf_range(0.8, 1.15)
			)


## Балконы столбцами по обеим длинным стенам, на высоте этажей facade.gdshader.
func _balconies(base: Vector3, size: Vector3) -> void:
	var floors := maxi(1, roundi(size.y / FLOOR_HEIGHT))
	var paint := _wall("panel").darkened(_rng.randf_range(0.0, 0.35))
	var columns := int(size.x / 10.2)
	for column in columns:
		var x := (column + 0.5) / columns * size.x - size.x / 2
		for level in range(1, floors):
			for side: float in [-1.0, 1.0]:
				var at := base + Vector3(x, level * size.y / floors, side * size.z / 2)
				var turn := Basis(Vector3.UP, 0.0 if side > 0 else PI)
				_batches.add("balcony", Transform3D(turn, at), paint)


## Маркизы над частью витрин, на улицу и во двор.
func _awnings(base: Vector3, size: Vector3) -> void:
	var shops := maxi(1, roundi(size.x / 6.0))
	for i in shops:
		for side: float in [-1.0, 1.0]:
			if _rng.randf() < 0.5:
				continue
			var x := (i + 0.5) / shops * size.x - size.x / 2
			var at := base + Vector3(x, 2.75, side * size.z / 2)
			var turn := Basis(Vector3.UP, 0.0 if side > 0 else PI)
			var paint := Color.from_hsv(_rng.randf(), 0.6, 0.6)
			_batches.add("awning", Transform3D(turn, at), paint)


## Ключевое здание: корпус, особая деталь и неоновая вывеска на юг и на север.
func _key_building(id: String) -> void:
	var data := _layout.buildings[id]
	var box: AABB = data.box
	var base := Vector3(box.get_center().x, 0, box.get_center().z)
	var sign_data: Array = _layout.signs[id]
	var neon := Color(String(sign_data[1]))
	var look := Color(0.37, data.style, 0.7, 0.0)
	if data.style != FLATS:
		look.a = maxf(neon.h, 0.02)
	match id:
		"bank":
			_batches.add_house(base, Vector3(box.size.x, 150, box.size.z), data.color, look)
			var upper := Vector3(box.size.x * 0.78, 55, box.size.z * 0.78)
			_batches.add_house(base + Vector3.UP * 150, upper, data.color, look)
			var top := Transform3D(Basis.from_scale(Vector3.ONE * 2.0), base + Vector3.UP * 205)
			_batches.add("beacon", top)
		"mall":
			_batches.add_house(base, box.size, data.color, look)
			_batches.add_scaled(
				"drum", base + Vector3.UP * box.size.y, Vector3(22, 7, 22), Color(0.7, 0.85, 0.95)
			)
		"courier":
			_batches.add_house(base, box.size, data.color, look)
			for i in 6:
				var at := base + Vector3(-20 + i * 8, 0, box.size.z / 2 + 3)
				_batches.add_scaled("block", at, Vector3(2.2, 2.6, 5), Color(0.95, 0.55, 0.15))
		"autosalon":
			_batches.add_house(base, box.size, data.color, look)
			for i in 9:
				var at := base + Vector3(-18 + i * 4.5, 0, box.size.z / 2 + 4)
				_batches.add_scaled("block", at, Vector3(1.9, 1.3, 4.4), _car_color())
		"restaurant":
			_batches.add_house(base, Vector3(box.size.x, 6, box.size.z), data.color, look)
			var upper := Vector3(box.size.x * 0.75, 6, box.size.z * 0.7)
			_batches.add_house(base + Vector3.UP * 6, upper, data.color, look)
		_:
			_batches.add_house(base, box.size, data.color, look)
	_key_signs(box, String(sign_data[0]), neon)


func _key_signs(box: AABB, text: String, neon: Color) -> void:
	var height := clampf(box.size.x * 1.25 / maxf(text.length(), 4.0), 3.0, 14.0)
	var y := box.end.y + height * 0.55
	var middle := box.get_center()
	for side: float in [-1.0, 1.0]:
		var label := sign_label(text, neon, height, 0.0)
		label.position = Vector3(middle.x, y, middle.z + side * 0.4)
		label.rotation.y = 0.0 if side > 0 else PI
		_root.add_child(label)
	var lamp := OmniLight3D.new()
	lamp.light_color = neon
	lamp.omni_range = 46.0
	lamp.position = Vector3(middle.x, minf(box.size.y * 0.5, 14.0), box.end.z + 9.0)
	lamp.add_to_group("city_neon")
	_root.add_child(lamp)


## Светящаяся надпись высотой height метров; яркость меняет CityView по группе city_signs.
static func sign_label(text: String, color: Color, height: float, visible_to: float) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.outline_size = 14
	label.pixel_size = height / 96.0
	label.modulate = color
	label.outline_modulate = color.darkened(0.75)
	label.double_sided = false
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	label.visibility_range_end = visible_to
	label.set_meta("color", color)
	label.add_to_group("city_signs")
	return label


## Фонари стоят там же, где ground.gdshader рисует пятна света.
func _streets() -> void:
	var size := _layout.size()
	var edge := CityLayout.ROAD_HALF + 1.4
	for x in _layout.cols + 1:
		for i in int(size.y / 32.0):
			for side: float in [-1.0, 1.0]:
				var at := Vector3(x * CityLayout.PITCH.x + side * edge, 0, i * 32.0 + 16.0)
				_batches.add("lamp", Transform3D(Basis(Vector3.UP, -side * PI / 2), at))
	for y in _layout.rows + 1:
		for i in int(size.x / 28.0):
			for side: float in [-1.0, 1.0]:
				var at := Vector3(i * 28.0 + 14.0, 0, y * CityLayout.PITCH.y + side * edge)
				var turn := PI if side > 0 else 0.0
				_batches.add("lamp", Transform3D(Basis(Vector3.UP, turn), at))
	for x in range(1, _layout.cols):
		for y in range(1, _layout.rows):
			var crossing := Vector3(x * CityLayout.PITCH.x, 0, y * CityLayout.PITCH.y)
			for corner: Vector3 in [Vector3(-9, 0, -9), Vector3(9, 0, 9)]:
				_batches.add("signal", Transform3D(Basis(), crossing + corner))
