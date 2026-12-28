extends TestSuite


func test_formats_rubles_with_spaces() -> void:
	check_eq(_plain(Economy.format_rub(0)), "0 ₽", "ноль")
	check_eq(_plain(Economy.format_rub(1_500)), "1 500 ₽", "тысячи")
	check_eq(_plain(Economy.format_rub(1_000_000)), "1 000 000 ₽", "миллион")
	check_eq(_plain(Economy.format_rub(-20_000)), "-20 000 ₽", "долг")
	check(not Economy.format_rub(1_500).contains(" "), "сумма не переносится")


func _plain(text: String) -> String:
	return text.replace(Economy.NBSP, " ")


func test_rent_is_charged_weekly() -> void:
	var state := GameState.create(1)
	state.minutes = 7 * GameState.MINUTES_PER_DAY - 30
	var before := state.money
	World.advance(state, 60)
	check_eq(state.day(), 8, "восьмой день")
	check_eq(state.money, before - Economy.RENT, "аренда списана")
	check_eq(state.stats.spent, Economy.RENT, "аренда в тратах")


func test_game_never_ends_by_itself() -> void:
	var state := GameState.create(1)
	state.money = 2_000_000
	state.heat = 100
	World.advance(state, 40 * GameState.MINUTES_PER_DAY)
	check(state.day() > 30, "время идёт дальше 30 дней")
	var travel := {type = "travel", building_id = Actions.COURIER_HUB}
	check_eq(Actions.apply(state, travel), "", "действия работают")
