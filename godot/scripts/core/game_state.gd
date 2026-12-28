class_name GameState
extends RefCounted
## Состояние партии. Меняется только через Actions и World, сохраняется в JSON.

const HOME := "home"
const MINUTES_PER_DAY := 1_440
const START_MINUTE := 8 * 60
const MAX_EVENTS := 40

## Игровые минуты с полуночи первого дня.
var minutes := START_MINUTE
var location := HOME
var money := 3_000
var heat := 0
var reputation := 10
var health := 80.0
var satiety := 70.0
var energy := 85.0
var groceries := 2
var status := 0
var conscience := 0
var audience := 0
var bots := 0
var hype := 0.0
var audience_today := 0
var last_post_minute := -MINUTES_PER_DAY
var ad_hours_left := 0
var ad_rate := 0
var last_collab_day := 0
var last_vip_day := 0
var channel_created := false
var channel_name := ""
var channel_avatar := "📣"
## Посты своего канала, формат описан в Posts.
var posts: Array[Dictionary] = []
## Чужие каналы, формат описан в Feeds.
var channels: Array[Dictionary] = []
var business_registered := false
var card_blocked := false
var fake_posts := 0
var pending_vip := 0
var suspicious_today := 0
var owned: PackedStringArray = []
## Элементы: {minute, kind (info/good/bad/warning), text}.
var events: Array[Dictionary] = []
## Переписки в «Голубе», формат чата описан в Messenger.
var chats: Array[Dictionary] = []
var stats := {earned_honest = 0, earned_scam = 0, people_scammed = 0, victims_lost = 0, spent = 0}
## Пустая строка или id концовки. Пока игра бесконечная.
var ending := ""
var rng := RandomNumberGenerator.new()
var next_message_id := 1


static func create(seed_value: int) -> GameState:
	var state := GameState.new()
	state.rng.seed = seed_value
	Messenger.start_dialog(state, Messenger.contact_chat(state, "mama"), "mama_intro")
	Messenger.start_dialog(state, Messenger.contact_chat(state, "vitek"), "vitek_intro")
	Feeds.populate(state)
	state.add_event("info", "Съёмная комната, 3 000 ₽ на карте и большие планы.")
	return state


func day() -> int:
	return minutes / MINUTES_PER_DAY + 1


func hour() -> int:
	return minutes % MINUTES_PER_DAY / 60


func clock_text() -> String:
	return "%02d:%02d" % [hour(), minutes % 60]


## morning / day / evening / night — для подсветки карты и подписи времени суток.
func slot() -> String:
	var current := hour()
	if current >= 6 and current < 12:
		return "morning"
	if current >= 12 and current < 18:
		return "day"
	if current >= 18 and current < 23:
		return "evening"
	return "night"


## Живые подписчики: боты VIP не покупают.
func real_audience() -> int:
	return maxi(audience - bots, 0)


func add_event(kind: String, text: String) -> void:
	events.append({minute = minutes, kind = kind, text = text})
	if events.size() > MAX_EVENTS:
		events = events.slice(events.size() - MAX_EVENTS)


func clamp_stats() -> void:
	heat = clampi(heat, 0, 100)
	reputation = clampi(reputation, 0, 100)
	health = clampf(health, 0, 100)
	satiety = clampf(satiety, 0, 100)
	energy = clampf(energy, 0, 100)
	status = maxi(status, 0)
	conscience = clampi(conscience, -100, 100)
	bots = maxi(bots, 0)
	audience = maxi(audience, bots)


func chance(percent: float) -> bool:
	return rng.randf() * 100.0 < percent


func pick(items: PackedStringArray) -> String:
	return items[rng.randi_range(0, items.size() - 1)]


func to_dict() -> Dictionary:
	var data := {}
	for key in _saved_fields():
		data[key] = get(key)
	data.rng_seed = str(rng.seed)
	data.rng_state = str(rng.state)
	return data


static func from_dict(data: Dictionary) -> GameState:
	var state := GameState.new()
	for key in state._saved_fields():
		if not data.has(key):
			continue
		var value: Variant = data[key]
		match typeof(state.get(key)):
			TYPE_INT:
				state.set(key, int(value))
			TYPE_FLOAT:
				state.set(key, float(value))
			TYPE_BOOL:
				state.set(key, bool(value))
			TYPE_STRING:
				state.set(key, str(value))
			TYPE_PACKED_STRING_ARRAY:
				state.set(key, PackedStringArray(value))
			TYPE_DICTIONARY:
				for stat: String in state.stats:
					state.stats[stat] = int(value.get(stat, 0))
			TYPE_ARRAY:
				var items: Array[Dictionary] = []
				for item: Dictionary in value:
					items.append(_normalized(item))
				state.set(key, items)
	if not data.has("minutes") and data.has("day"):
		state.minutes = _day_start(data.day)
	if not data.has("chats") and data.has("messages"):
		Messenger.import_legacy(state, data.messages.map(_normalized))
	if state.channel_created and state.channel_name == "":
		state.channel_name = Channel.DEFAULT_NAME
	if state.channels.is_empty():
		Feeds.populate(state)
	state.rng.seed = int(data.get("rng_seed", "1"))
	state.rng.state = int(data.get("rng_state", str(state.rng.state)))
	return state


## JSON возвращает числа как float; старые сохранения хранили день вместо минуты.
static func _normalized(item: Dictionary) -> Dictionary:
	var result: Dictionary = _integers(item.duplicate(true))
	if result.has("day"):
		result.minute = _day_start(result.day)
		result.erase("day")
	return result


## Внутри списков все числа целые: минуты, просмотры, счётчики.
static func _integers(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			return int(value)
		TYPE_DICTIONARY:
			for key: Variant in value:
				value[key] = _integers(value[key])
		TYPE_ARRAY:
			for index in value.size():
				value[index] = _integers(value[index])
	return value


static func _day_start(day_number: Variant) -> int:
	return (int(day_number) - 1) * MINUTES_PER_DAY + START_MINUTE


func _saved_fields() -> PackedStringArray:
	return [
		"minutes",
		"location",
		"money",
		"heat",
		"reputation",
		"health",
		"satiety",
		"energy",
		"groceries",
		"status",
		"conscience",
		"audience",
		"bots",
		"hype",
		"audience_today",
		"last_post_minute",
		"ad_hours_left",
		"ad_rate",
		"last_collab_day",
		"last_vip_day",
		"channel_created",
		"channel_name",
		"channel_avatar",
		"posts",
		"channels",
		"business_registered",
		"card_blocked",
		"fake_posts",
		"pending_vip",
		"suspicious_today",
		"owned",
		"events",
		"chats",
		"stats",
		"ending",
		"next_message_id",
	]
