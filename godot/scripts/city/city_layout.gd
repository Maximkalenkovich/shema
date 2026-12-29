class_name CityLayout
extends RefCounted
## План города из content/city_layout.json: сетка кварталов, районы, участки ключевых зданий.
## Единица — метр, X на восток, Z на юг. Перекрёсток (0, 0) в начале координат.
## Размеры улиц повторены в shaders/city/ground.gdshader.

const PATH := "res://content/city_layout.json"
const PITCH := Vector2(84, 64)
const ROAD_HALF := 8.0
const WALK_EDGE := 12.0
## Середина тротуара от оси дороги: по ней ходят люди и стоят фонари.
const WALK_CENTER := 10.2
const LOT := 20.0
const LOTS := Vector2i(3, 2)
const COAST_X := -120.0

var cols: int
var rows: int
var districts: Array
var hills: Dictionary
var parks: Dictionary[Vector2i, bool] = {}
## id → {block: Vector2i, box: AABB, color: Color, style: int, lots: Rect2i}
var buildings: Dictionary[String, Dictionary] = {}
## id → [надпись, цвет неона]
var signs: Dictionary
var ads: Array


func _init() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	cols = int(data.cols)
	rows = int(data.rows)
	districts = data.districts
	hills = data.hills
	signs = data.signs
	ads = data.ads
	for park: Array in data.parks:
		parks[Vector2i(int(park[0]), int(park[1]))] = true
	for id: String in data.buildings:
		buildings[id] = _parse_building(data.buildings[id])


func size() -> Vector2:
	return Vector2(cols, rows) * PITCH


func center() -> Vector3:
	return Vector3(size().x / 2, 0, size().y / 2)


func block_center(block: Vector2i) -> Vector3:
	return Vector3((block.x + 0.5) * PITCH.x, 0, (block.y + 0.5) * PITCH.y)


## Центр прямоугольника из участков квартала.
func lots_center(block: Vector2i, lots: Rect2i) -> Vector3:
	var middle := Vector2(lots.position) + Vector2(lots.size) / 2 - Vector2(LOTS) / 2
	return block_center(block) + Vector3(middle.x, 0, middle.y) * LOT


## Первый район в списке, которому принадлежит квартал: список идёт от частного к общему.
func district_at(block: Vector2i) -> Dictionary:
	for district: Dictionary in districts:
		var inside_cols: bool = block.x >= district.cols[0] and block.x <= district.cols[1]
		if inside_cols and block.y >= district.rows[0] and block.y <= district.rows[1]:
			return district
	return districts[-1]


func district_anchor(district: Dictionary) -> Vector3:
	var x: float = (district.cols[0] + district.cols[1] + 1) / 2.0 * PITCH.x
	var z: float = (district.rows[0] + district.rows[1] + 1) / 2.0 * PITCH.y
	return Vector3(x, 0, z)


## Занятые ключевыми зданиями участки: Vector3i(квартал x, квартал y, номер участка).
func taken_lots() -> Dictionary[Vector3i, bool]:
	var taken: Dictionary[Vector3i, bool] = {}
	for building: Dictionary in buildings.values():
		var lots: Rect2i = building.lots
		for x in range(lots.position.x, lots.end.x):
			for y in range(lots.position.y, lots.end.y):
				taken[Vector3i(building.block.x, building.block.y, y * LOTS.x + x)] = true
	return taken


## Здание под лучом камеры или пустая строка.
func pick(from: Vector3, direction: Vector3) -> String:
	var best := ""
	var best_distance := INF
	for id in buildings:
		var box: AABB = buildings[id].box
		var hit: Variant = box.grow(1.5).intersects_ray(from, direction)
		if hit != null and from.distance_to(hit) < best_distance:
			best_distance = from.distance_to(hit)
			best = id
	return best


func _parse_building(data: Dictionary) -> Dictionary:
	var block := Vector2i(int(data.block[0]), int(data.block[1]))
	var lots := Rect2i(int(data.lots[0]), int(data.lots[1]), int(data.lots[2]), int(data.lots[3]))
	var extent := Vector3(data.size[0], data.size[1], data.size[2])
	var corner := lots_center(block, lots) - Vector3(extent.x / 2, 0, extent.z / 2)
	return {
		block = block,
		lots = lots,
		box = AABB(corner, extent),
		color = Color(String(data.color)),
		style = int(data.style),
	}
