extends TestSuite

const RICH := 1_000_000
## 30 вечеров по 3 часа укладываются в неделю: аренда не спишется и не исказит баланс.
const DATES := 30


func test_all_companions_are_adults() -> void:
	var companions: Array = Content.get_instance().escort.companions
	check(not companions.is_empty(), "анкеты есть")
	for companion: Dictionary in companions:
		check(companion.age >= Escort.MIN_AGE, "%s старше %d" % [companion.name, Escort.MIN_AGE])


func test_unknown_guest_has_no_date() -> void:
	check(DateScene.cast_for("nobody").is_empty(), "без внешности в date_cast.json сцены нет")


func test_date_cast_is_complete() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DateScene.CAST_PATH))
	var ids: Array = Content.get_instance().escort.companions.map(
		func(companion: Dictionary) -> String: return companion.id
	)
	for id: String in data.people:
		check(id in ids, "%s есть в анкетах" % id)
		var cast := DateScene.cast_for(id)
		check(not cast.is_empty(), "файлы свидания %s" % id)
		if not cast.is_empty():
			check(cast.hero_undressed.model != cast.hero.model, "герой на диване в белье")
			check(cast.guest_undressed.model != cast.guest.model, "%s на диване в белье" % id)
			for stage in DateScene.STAGES:
				check(not cast.lines.get(stage, []).is_empty(), "реплики %s: %s" % [id, stage])
			if data.people[id].has("illustration"):
				var art: Dictionary = cast.illustration
				check(not art.is_empty(), "реплика и оба слоя финала %s" % id)
				if not art.is_empty():
					var portrait := load(art.portrait) as Texture2D
					var top := load(art.top) as Texture2D
					check_eq(top.get_size(), portrait.get_size(), "совмещение слоёв %s" % id)


func test_call_home_charges_taxi_and_takes_time() -> void:
	var state := _rich_state()
	var companion := _first_companion()
	var start := state.minutes
	var status := state.status
	check_eq(Actions.apply(state, _call(companion)), "", "позвал домой")
	check_eq(state.stats.spent, companion.price + Escort.TAXI_FEE, "оплата с такси")
	check_eq(state.minutes - start, Escort.MINUTES, "вечер занял время")
	check_eq(state.status - status, companion.status, "понты выросли")


func test_call_only_from_home() -> void:
	var state := _rich_state()
	state.location = Actions.COURIER_HUB
	check(Actions.apply(state, _call(_first_companion())) != "", "не дома")
	check_eq(state.money, RICH, "деньги не тронуты")


func test_visit_only_at_agency_and_without_taxi() -> void:
	var state := _rich_state()
	var companion := _first_companion()
	check(Actions.apply(state, _visit(companion)) != "", "из дома в агентство нельзя")
	state.location = Content.get_instance().escort.building
	check_eq(Actions.apply(state, _visit(companion)), "", "вечер в агентстве")
	check_eq(state.stats.spent, companion.price, "без такси")


func test_blocked_card_or_no_money_refuses() -> void:
	var state := _rich_state()
	state.card_blocked = true
	check(Actions.apply(state, _call(_first_companion())) != "", "карта заблокирована")
	state.card_blocked = false
	state.money = 100
	check(Actions.apply(state, _call(_first_companion())) != "", "нет денег")
	check_eq(state.money, 100, "деньги не тронуты")


func test_agency_never_robs() -> void:
	var state := _rich_state()
	state.location = Content.get_instance().escort.building
	for _date in DATES:
		_rest(state)
		Actions.apply(state, _visit(_first_companion()))
	check_eq(RICH - state.money, state.stats.spent, "ушли только деньги за вечера")


func test_home_calls_bring_robbery_and_blackmail() -> void:
	var state := _rich_state()
	for _date in DATES:
		_rest(state)
		Actions.apply(state, _call(_first_companion()))
	check(RICH - state.money > state.stats.spent, "дома иногда пропадают деньги")
	var blackmail := _blackmail_chat(state)
	check(not blackmail.is_empty(), "пришёл шантаж")
	if blackmail.is_empty():
		return
	var before := state.money
	check_eq(Messenger.reply(state, blackmail.id, 0), "", "заплатил")
	check(state.money < before, "откупился")


func _rich_state() -> GameState:
	var state := GameState.create(5)
	state.money = RICH
	return state


func _first_companion() -> Dictionary:
	return Content.get_instance().escort.companions[0]


func _call(companion: Dictionary) -> Dictionary:
	return {type = "call_escort", companion_id = companion.id}


func _visit(companion: Dictionary) -> Dictionary:
	return {type = "visit_escort", companion_id = companion.id}


## Без отдыха герой за 30 вечеров угодит в больницу, а счёт за неё исказит баланс.
func _rest(state: GameState) -> void:
	state.health = 80
	state.satiety = 80
	state.energy = 80


func _blackmail_chat(state: GameState) -> Dictionary:
	for chat: Dictionary in state.chats:
		if chat.dialog == Escort.BLACKMAIL_DIALOG:
			return chat
	return {}
