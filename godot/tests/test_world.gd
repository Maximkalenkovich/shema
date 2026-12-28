extends TestSuite


func test_clock_rolls_over_midnight() -> void:
	var state := GameState.create(1)
	state.minutes = GameState.MINUTES_PER_DAY - 10
	check_eq(state.clock_text(), "23:50", "вечер первого дня")
	check_eq(state.slot(), "night", "ночь")
	World.advance(state, 20)
	check_eq(state.day(), 2, "новый день")
	check_eq(state.clock_text(), "00:10", "после полуночи")


func test_needs_drop_over_time() -> void:
	var state := GameState.create(1)
	var satiety := state.satiety
	var energy := state.energy
	World.advance(state, 5 * 60)
	check(state.satiety < satiety, "проголодался")
	check(state.energy < energy, "устал")


func test_starving_hurts_health() -> void:
	var state := GameState.create(1)
	state.satiety = 0
	var before := state.health
	World.advance(state, 3 * 60)
	check(state.health < before, "голод бьёт по здоровью")


func test_exhaustion_ends_in_hospital() -> void:
	var state := GameState.create(1)
	state.satiety = 0
	state.energy = 0
	state.health = 2
	var before := state.money
	World.advance(state, 60)
	check_eq(state.money, before - World.HOSPITAL_BILL, "счёт из больницы")
	check(state.health > 0, "выписали живым")


func test_fresh_channel_grows_by_itself() -> void:
	var state := _channel(1_000, 60)
	state.last_post_minute = state.minutes
	World.advance(state, 10 * 60)
	check(state.audience > 1_000, "органика без кликов")


func test_dead_channel_loses_subscribers() -> void:
	var state := _channel(1_000, 50)
	state.last_post_minute = state.minutes - Channel.FRESH_MINUTES - 60
	World.advance(state, 10 * 60)
	check(state.audience < 1_000, "без постов отписываются")


func test_hype_turns_into_subscribers_over_hours() -> void:
	var state := _channel(100, 0)
	state.hype = 100
	World.advance(state, 60)
	var after_hour := state.audience
	World.advance(state, 5 * 60)
	check(after_hour > 100, "первый час принёс подписчиков")
	check(state.audience > after_hour, "хайп продолжает приводить людей")


func test_ad_brings_subscribers_for_a_day() -> void:
	var state := _channel(100, 0)
	state.money = 10_000
	check_eq(Actions.apply(state, {type = "buy_ad", ad_id = "small"}), "", "реклама куплена")
	check(
		Actions.apply(state, {type = "buy_ad", ad_id = "small"}) != "", "вторая параллельно нельзя"
	)
	World.advance(state, 25 * 60)
	check_eq(state.ad_hours_left, 0, "реклама закончилась")
	check(state.audience > 120, "реклама привела людей")


func test_bots_do_not_buy_vip() -> void:
	var state := _channel(10, 50)
	state.money = 5_000
	check_eq(Actions.apply(state, {type = "buy_bots"}), "", "боты куплены")
	check_eq(state.audience, 10 + Channel.BOTS_PACK, "цифра выросла")
	check(Actions.apply(state, {type = "sell_vip"}) != "", "живых слишком мало для VIP")


func _channel(audience: int, reputation: int) -> GameState:
	var state := GameState.create(7)
	Actions.apply(state, {type = "create_channel"})
	state.audience = audience
	state.reputation = reputation
	return state
