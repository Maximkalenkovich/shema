class_name Appearance
extends RefCounted
## Внешность и предыстория героя по описанию из content/character.json.
## В сохранении: {name, age, backstory, values: {id параметра: значение}}.
## У ползунка значение — число в его пределах, у выбора — номер варианта.
##
## Виды ползунков (поле kind):
##   height — рост в метрах;
##   offset — множитель смещения костей bones от родителя (длина, ширина);
##   scale  — равномерный масштаб костей bones вместе с дочерними.
## Вариант выбора может заменить модель тела (body), добавить части (parts),
## заменить текстуры (textures) и окрасить материалы (tints).
## Выборы с clothing — одежда: без неё тело берётся из undressed_body (в белье).

const MAX_NAME_LENGTH := 20
const SLIDER_KINDS: Array[String] = ["height", "offset", "scale"]


static func spec() -> Dictionary:
	return Content.get_instance().character


static func defaults() -> Dictionary:
	var data := spec()
	var values := {}
	for slider: Dictionary in data.sliders:
		values[slider.id] = float(slider.default)
	for choice: Dictionary in data.choices:
		values[choice.id] = int(choice.get("default", 0))
	return {
		name = str(data.name),
		age = int(data.age.default),
		backstory = str(data.backstories[0].id),
		values = values,
	}


## Значения из сохранения или редактора: недостающие — по умолчанию, лишние отбрасываются.
static func normalized(raw: Dictionary) -> Dictionary:
	var data := spec()
	var result := defaults()
	var hero_name := str(raw.get("name", "")).strip_edges().left(MAX_NAME_LENGTH)
	if hero_name != "":
		result.name = hero_name
	result.age = clampi(int(raw.get("age", result.age)), int(data.age.min), int(data.age.max))
	if not backstory(str(raw.get("backstory", ""))).is_empty():
		result.backstory = str(raw.backstory)
	var values: Dictionary = raw.get("values", {})
	for slider: Dictionary in data.sliders:
		if values.has(slider.id):
			result.values[slider.id] = _snapped(slider, float(values[slider.id]))
	for choice: Dictionary in data.choices:
		if values.has(choice.id):
			var last: int = choice.options.size() - 1
			result.values[choice.id] = clampi(int(values[choice.id]), 0, last)
	return result


## Случайная внешность; имя, возраст и предыстория остаются от base.
static func randomized(rng: RandomNumberGenerator, base: Dictionary) -> Dictionary:
	var result := normalized(base)
	for slider: Dictionary in spec().sliders:
		result.values[slider.id] = _snapped(slider, rng.randf_range(slider.min, slider.max))
	for choice: Dictionary in spec().choices:
		result.values[choice.id] = rng.randi_range(0, choice.options.size() - 1)
	return result


## По шагу ползунка: JSON сохранения теряет последние знаки дробей.
static func _snapped(slider: Dictionary, value: float) -> float:
	return clampf(snappedf(value, slider.step), slider.min, slider.max)


static func backstory(id: String) -> Dictionary:
	for item: Dictionary in spec().backstories:
		if item.id == id:
			return item
	return {}


## Стартовые показатели и первая запись в ленте по предыстории.
static func start(state: GameState) -> void:
	var story := backstory(state.appearance.backstory)
	var values: Dictionary = story.start
	for key: String in values:
		if typeof(state.get(key)) == TYPE_INT:
			state.set(key, int(values[key]))
		else:
			state.set(key, float(values[key]))
	state.clamp_stats()
	state.add_event("info", str(story.intro))


## Внешность для Actor в формате DateScene.make_actor. Без одежды (dressed = false)
## выборы с clothing пропускаются, а тело берётся из undressed_body.
static func look(appearance: Dictionary, dressed := true) -> Dictionary:
	var data := spec()
	var values: Dictionary = normalized(appearance).values
	var body: String = data.body if dressed else data.undressed_body
	var raw := {body = body, parts = [], textures = {}, tints = {}}
	for choice: Dictionary in data.choices:
		if not dressed and choice.get("clothing", false):
			continue
		var option: Dictionary = choice.options[values[choice.id]]
		raw.body = option.get("body", raw.body)
		raw.parts.append_array(option.get("parts", []))
		raw.textures.merge(option.get("textures", {}), true)
		raw.tints.merge(option.get("tints", {}), true)
	var result := resolve(data.dir, raw)
	var offsets: Dictionary[String, float] = {}
	var scales: Dictionary[String, float] = {}
	result.motion_scale = 1.0
	for slider: Dictionary in data.sliders:
		var value: float = values[slider.id]
		match slider.kind:
			"height":
				result.height = value
			"offset":
				for bone: String in slider.bones:
					offsets[bone] = offsets.get(bone, 1.0) * value
				if slider.get("motion", false):
					result.motion_scale *= value
			"scale":
				for bone: String in slider.bones:
					scales[bone] = scales.get(bone, 1.0) * value
	result.bone_offsets = offsets
	result.bone_scales = scales
	return result


## Описание из JSON с короткими именами файлов → полные пути и цвета:
## {model, parts, textures, tints}.
static func resolve(dir: String, raw: Dictionary) -> Dictionary:
	var parts: Array[String] = []
	for part: String in raw.get("parts", []):
		parts.append(dir + part)
	var textures: Dictionary[String, String] = {}
	var raw_textures: Dictionary = raw.get("textures", {})
	for material: String in raw_textures:
		textures[material] = dir + raw_textures[material]
	var tints: Dictionary[String, Color] = {}
	var raw_tints: Dictionary = raw.get("tints", {})
	for material: String in raw_tints:
		tints[material] = Color(raw_tints[material])
	return {model = dir + raw.body, parts = parts, textures = textures, tints = tints}


## Все файлы внешности: модель, части и текстуры.
static func files(resolved: Dictionary) -> Array[String]:
	var result: Array[String] = [resolved.model]
	result.append_array(resolved.parts)
	result.append_array(resolved.textures.values())
	return result
