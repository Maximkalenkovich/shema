class_name Content
extends RefCounted
## Контент игры из JSON: места, здания на карте, шаблоны сообщений и диалоги.

const CONTENT_DIR := "res://content/"
const BUILDING_KINDS: PackedStringArray = ["home", "work", "venue", "landmark"]

static var _instance: Content

var places: Array[Dictionary] = []
var buildings: Array[Dictionary] = []
var victim_names: PackedStringArray = []
var complaints: PackedStringArray = []
var fans: PackedStringArray = []
## id → {name, avatar}.
var contacts := {}
## id → {text?, replies: [{text, answer?, effects?, block?}]}.
var dialogs := {}
## Шаблоны постов, реакций, комментариев и чужих каналов из content/posts.json.
var posts := {}


static func get_instance() -> Content:
	if _instance == null:
		_instance = Content.new()
		_instance._load()
	return _instance


func building(id: String) -> Dictionary:
	for item in buildings:
		if item.id == id:
			return item
	return {}


func place(id: String) -> Dictionary:
	for item in places:
		if item.id == id:
			return item
	return {}


func _load() -> void:
	for raw: Dictionary in _read("places.json"):
		(
			places
			. append(
				{
					id = str(raw.id),
					name = str(raw.name),
					description = str(raw.description),
					price = int(raw.price),
					health = int(raw.health),
					satiety = int(raw.satiety),
					energy = int(raw.energy),
					status = int(raw.status),
					heat = int(raw.heat),
					once = bool(raw.once),
				}
			)
		)
	for raw: Dictionary in _read("city.json").buildings:
		(
			buildings
			. append(
				{
					id = str(raw.id),
					name = str(raw.name),
					icon = str(raw.icon),
					kind = str(raw.kind),
					description = str(raw.description),
					places = PackedStringArray(raw.get("places", [])),
				}
			)
		)
	var messages: Dictionary = _read("messages.json")
	victim_names = PackedStringArray(messages.victimNames)
	complaints = PackedStringArray(messages.complaints)
	fans = PackedStringArray(messages.fans)
	var talk: Dictionary = _read("dialogs.json")
	contacts = talk.contacts
	dialogs = talk.dialogs
	posts = _read("posts.json")


static func _read(file: String) -> Variant:
	var text := FileAccess.get_file_as_string(CONTENT_DIR + file)
	var data: Variant = JSON.parse_string(text)
	assert(data != null, "content/%s повреждён" % file)
	return data
