extends TestSuite


func test_courier_shift_pays_and_takes_hours() -> void:
	var state := GameState.create(3)
	state.location = Actions.COURIER_HUB
	var before := state.money
	var start := state.minutes
	check_eq(Actions.apply(state, {type = "courier_shift"}), "", "смена прошла")
	check(state.money > before, "деньги выросли")
	check_eq(state.minutes - start, Actions.COURIER_HOURS * 60, "смена заняла часы")


func test_tired_hero_cannot_work() -> void:
	var state := GameState.create(3)
	state.location = Actions.COURIER_HUB
	state.energy = 10
	check(Actions.apply(state, {type = "courier_shift"}) != "", "нет сил")


func test_failed_action_keeps_state_and_time() -> void:
	var state := GameState.create(3)
	state.money = 100
	var start := state.minutes
	check(Actions.apply(state, {type = "spend", place_id = "car"}) != "", "ошибка покупки")
	check_eq(state.money, 100, "деньги не тронуты")
	check_eq(state.minutes, start, "время не шло")


func test_vip_requires_channel() -> void:
	var state := GameState.create(3)
	check(Actions.apply(state, {type = "sell_vip"}) != "", "без канала VIP нельзя")


func test_vip_sale_brings_money_and_heat_once_a_day() -> void:
	var state := GameState.create(3)
	Actions.apply(state, {type = "create_channel"})
	state.audience = 300
	state.reputation = 50
	var before := state.money
	check_eq(Actions.apply(state, {type = "sell_vip"}), "", "VIP продан")
	check(state.money > before, "деньги выросли")
	check(state.heat > 0, "жар вырос")
	check(state.stats.people_scammed > 0, "есть обманутые")
	check(Actions.apply(state, {type = "sell_vip"}) != "", "второй раз за день нельзя")


func test_travel_moves_hero_and_takes_time() -> void:
	var state := GameState.create(3)
	var start := state.minutes
	var error := Actions.apply(state, {type = "travel", building_id = Actions.COURIER_HUB})
	check_eq(error, "", "поездка удалась")
	check_eq(state.location, Actions.COURIER_HUB, "герой на складе")
	check_eq(state.minutes - start, Actions.DURATIONS.travel, "дорога заняла время")


func test_travel_to_same_place_fails() -> void:
	var state := GameState.create(3)
	check(Actions.apply(state, {type = "travel", building_id = GameState.HOME}) != "", "ошибка")


func test_courier_shift_only_at_hub() -> void:
	var state := GameState.create(3)
	check(Actions.apply(state, {type = "courier_shift"}) != "", "не на складе")


func test_channel_works_from_phone_anywhere() -> void:
	var state := GameState.create(3)
	state.location = Actions.COURIER_HUB
	check_eq(Actions.apply(state, {type = "create_channel"}), "", "канал с телефона")
	state.minutes += Channel.POST_COOLDOWN
	var tip := {type = "post", kind = "honest", text = "ТБ 2.5"}
	check_eq(Actions.apply(state, tip), "", "пост с телефона")
	var fake := {type = "post", kind = "fake", text = "Занос!"}
	check(Actions.apply(state, fake) != "", "спам постами нельзя")


func test_spend_requires_being_at_place() -> void:
	var state := GameState.create(3)
	check(Actions.apply(state, {type = "spend", place_id = "shawarma"}) != "", "не на месте")
	state.location = "shawarma"
	var satiety := state.satiety
	check_eq(Actions.apply(state, {type = "spend", place_id = "shawarma"}), "", "купил шаурму")
	check(state.satiety > satiety, "наелся")


func test_eating_uses_groceries_at_home() -> void:
	var state := GameState.create(3)
	state.satiety = 20
	state.groceries = 1
	check_eq(Actions.apply(state, {type = "eat"}), "", "поел")
	check(state.satiety > 50, "сытость выросла")
	check(Actions.apply(state, {type = "eat"}) != "", "холодильник пуст")
	check_eq(Actions.apply(state, {type = "order_food"}), "", "заказал продукты")
	check_eq(state.groceries, Actions.GROCERIES_PORTIONS, "продукты в холодильнике")
	var away := GameState.create(3)
	away.location = Actions.COURIER_HUB
	check(Actions.apply(away, {type = "eat"}) != "", "не дома")


func test_sleep_restores_energy_at_home() -> void:
	var state := GameState.create(3)
	check(Actions.apply(state, {type = "sleep"}) != "", "бодрый не спит")
	state.energy = 10
	var start := state.minutes
	check_eq(Actions.apply(state, {type = "sleep"}), "", "уснул")
	check(state.energy > 90, "выспался")
	check(state.minutes - start >= 7 * 60, "сон занял часы")


func test_business_is_registered_only_at_okno() -> void:
	var state := GameState.create(3)
	check(Actions.apply(state, {type = "register_business"}) != "", "из дома нельзя")
	state.location = Actions.OKNO
	check_eq(Actions.apply(state, {type = "register_business"}), "", "оформил в МФЦ")
	check(state.business_registered, "ИП есть")


func test_reading_chat_is_free() -> void:
	var state := GameState.create(3)
	var start := state.minutes
	check_eq(Actions.apply(state, {type = "read_chat", chat_id = "mama"}), "", "прочитал")
	check_eq(state.minutes, start, "время не шло")
	check_eq(Messenger.unread_count(state), 1, "остался только Витёк")
