class_name Actions
extends RefCounted
## Действия игрока. Каждое сначала проверяет условия, меняет состояние и занимает игровое время.
## Действие — словарь {type, ...}; apply возвращает текст ошибки или пустую строку.

const COURIER_HUB := "courier"
const OKNO := "okno"
const BUSINESS_FEE := 1_500
const UNBLOCK_FEE := 5_000
const COURIER_HOURS := 4
const COURIER_ENERGY := 10.0
const COURIER_MIN_ENERGY := 25.0
const MEAL_SATIETY := 35.0
const GROCERIES_PRICE := 750
const GROCERIES_PORTIONS := 3
const SLEEP_MAX_ENERGY := 80.0
const SLEEP_MAX_HOURS := 10
## Сколько игровых минут занимает действие. Сон считает время сам.
const DURATIONS := {
	travel = 40,
	courier_shift = COURIER_HOURS * 60,
	eat = 15,
	order_food = 5,
	create_channel = 20,
	post = 30,
	sell_vip = 30,
	buy_ad = 10,
	buy_bots = 10,
	buy_channel_ad = 10,
	register_business = 30,
	unblock_card = 30,
	spend = 60,
}


static func apply(state: GameState, action: Dictionary) -> String:
	if state.ending != "":
		return "Игра окончена. Начни новую."
	var type: String = action.get("type", "")
	var error := _run(state, type, action)
	if error != "":
		return error
	World.advance(state, DURATIONS.get(type, 0))
	state.clamp_stats()
	return ""


static func _run(state: GameState, type: String, action: Dictionary) -> String:
	var handlers := {
		"travel": _travel.bind(action.get("building_id", "")),
		"courier_shift": _courier_shift,
		"sleep": _sleep,
		"eat": _eat,
		"order_food": _order_food,
		"create_channel":
		Channel.create.bind(
			action.get("name", Channel.DEFAULT_NAME), action.get("avatar", Channel.AVATARS[0])
		),
		"post": Posts.publish.bind(action.get("kind", ""), action.get("text", "")),
		"subscribe": Feeds.subscribe.bind(action.get("channel_id", "")),
		"read_channel": Feeds.read.bind(action.get("channel_id", "")),
		"sell_vip": Channel.sell_vip,
		"buy_ad": Channel.buy_ad.bind(action.get("ad_id", "")),
		"buy_bots": Channel.buy_bots,
		"buy_channel_ad": Feeds.buy_ad.bind(action.get("channel_id", "")),
		"register_business": _register_business,
		"unblock_card": _unblock_card,
		"spend": _spend.bind(action.get("place_id", "")),
		"reply": Messenger.reply.bind(action.get("chat_id", ""), int(action.get("index", -1))),
		"read_chat": Messenger.read_chat.bind(action.get("chat_id", "")),
	}
	if not handlers.has(type):
		return "Неизвестное действие: %s." % type
	return handlers[type].call(state)


static func sleep_hours(state: GameState) -> int:
	var hours := ceili((100.0 - state.energy) / World.SLEEP_ENERGY_PER_HOUR)
	return clampi(hours, 1, SLEEP_MAX_HOURS)


static func _travel(state: GameState, building_id: String) -> String:
	if state.location == building_id:
		return "Ты уже здесь."
	var building := Content.get_instance().building(building_id)
	if building.is_empty():
		return "Такого места на карте нет."
	state.location = building.id
	state.add_event("info", "Доехал: %s." % building.name)
	return ""


static func _courier_shift(state: GameState) -> String:
	if state.location != COURIER_HUB:
		return "Смены выдают на складе «Голодного». Доберись туда."
	if state.energy < COURIER_MIN_ENERGY:
		return "Нет сил на смену: сначала выспись."
	var pay := state.rng.randi_range(1_200, 2_200)
	state.money += pay
	state.stats.earned_honest += pay
	state.energy -= COURIER_ENERGY
	state.conscience += 1
	state.add_event(
		"good", "Смена в «Голодном», %d ч: +%s." % [COURIER_HOURS, Economy.format_rub(pay)]
	)
	return ""


static func _sleep(state: GameState) -> String:
	if state.location != GameState.HOME:
		return "Спать можно только дома."
	if state.energy > SLEEP_MAX_ENERGY:
		return "Спать не хочется."
	var hours := sleep_hours(state)
	World.advance(state, hours * 60, true)
	state.add_event("info", "Проспал %d ч. Проснулся в %s." % [hours, state.clock_text()])
	return ""


static func _eat(state: GameState) -> String:
	if state.location != GameState.HOME:
		return "Холодильник дома."
	if state.groceries == 0:
		return "В холодильнике только кетчуп и лёд. Закажи продукты в «Доставке еды» на телефоне."
	state.groceries -= 1
	state.satiety += MEAL_SATIETY
	state.add_event("info", "Поел дома. Осталось порций: %d." % state.groceries)
	return ""


static func _order_food(state: GameState) -> String:
	if state.card_blocked:
		return "Карта заблокирована: доставка не принимает оплату."
	if state.money < GROCERIES_PRICE:
		return "Не хватает денег: нужно %s." % Economy.format_rub(GROCERIES_PRICE)
	state.money -= GROCERIES_PRICE
	state.stats.spent += GROCERIES_PRICE
	state.groceries += GROCERIES_PORTIONS
	state.add_event(
		"info", "Курьер привёз продукты: +%d порции в холодильник." % GROCERIES_PORTIONS
	)
	return ""


static func _register_business(state: GameState) -> String:
	if state.business_registered:
		return "ИП уже зарегистрировано."
	if state.location != OKNO:
		return "ИП оформляют в МФЦ «Единое окно». Доберись туда по карте."
	if state.money < BUSINESS_FEE:
		return "Госпошлина %s: не хватает денег." % Economy.format_rub(BUSINESS_FEE)
	state.money -= BUSINESS_FEE
	state.stats.spent += BUSINESS_FEE
	state.business_registered = true
	state.add_event(
		"good", "МФЦ «Единое окно»: ИП зарегистрировано. Доход через ИП меньше пугает банк."
	)
	return ""


static func _unblock_card(state: GameState) -> String:
	if not state.card_blocked:
		return "Карта и так работает."
	if not state.business_registered:
		return "«Копилка» требует документы о доходе. Сначала зарегистрируй ИП в «Едином окне»."
	if state.money < UNBLOCK_FEE:
		return (
			"Юрист берёт %s за разблокировку: не хватает денег." % Economy.format_rub(UNBLOCK_FEE)
		)
	state.money -= UNBLOCK_FEE
	state.stats.spent += UNBLOCK_FEE
	state.card_blocked = false
	state.add_event("good", "Юрист отнёс документы, «Копилка» разблокировала карту.")
	return ""


static func _spend(state: GameState, place_id: String) -> String:
	var content := Content.get_instance()
	var place := content.place(place_id)
	if place.is_empty():
		return "Такого места нет."
	var here: Dictionary = content.building(state.location)
	if here.is_empty() or place_id not in here.places:
		return "%s не здесь. Доберись туда по карте." % place.name
	if place.once and place_id in state.owned:
		return "Уже куплено."
	if state.money < place.price:
		return "Не хватает денег: нужно %s." % Economy.format_rub(place.price)
	state.money -= place.price
	state.stats.spent += place.price
	state.health += place.health
	state.satiety += place.satiety
	state.energy += place.energy
	state.status += place.status
	state.heat += place.heat
	if place.once:
		state.owned.append(place_id)
	state.add_event("info", "%s: −%s." % [place.name, Economy.format_rub(place.price)])
	return ""
