extends TestSuite


func test_new_game_starts_with_two_dialogs() -> void:
	var state := GameState.create(1)
	check_eq(state.chats.size(), 2, "Мама и Витёк")
	check_eq(Messenger.unread_count(state), 2, "два непрочитанных")
	check(not Messenger.replies(Messenger.find_chat(state, "mama")).is_empty(), "мама ждёт ответа")


func test_dialog_effects_are_fields() -> void:
	var state := GameState.create(1)
	var numbers := [TYPE_INT, TYPE_FLOAT]
	for dialog_id: String in Content.get_instance().dialogs:
		for answer: Dictionary in Content.get_instance().dialogs[dialog_id].replies:
			for key: String in answer.get("effects", {}):
				var known := state.stats.has(key) or typeof(state.get(key)) in numbers
				check(known, "%s: поле %s есть в GameState" % [dialog_id, key])


func test_reply_applies_effects_and_closes_dialog() -> void:
	var state := GameState.create(1)
	var before := state.money
	check_eq(Actions.apply(state, {type = "reply", chat_id = "mama", index = 1}), "", "ответил")
	var chat := Messenger.find_chat(state, "mama")
	check_eq(state.money, before + 1_000, "мама скинула денег")
	check(Messenger.replies(chat).is_empty(), "вопрос закрыт")
	check_eq(chat.messages.size(), 3, "вопрос, ответ и реакция")
	check(chat.messages[1].mine, "второе сообщение моё")
	check_eq(chat.unread, 0, "прочитано")
	check(
		Actions.apply(state, {type = "reply", chat_id = "mama", index = 0}) != "",
		"второй раз нельзя"
	)


func test_reply_needs_money() -> void:
	var state := GameState.create(1)
	var mama := Messenger.contact_chat(state, "mama")
	Messenger.start_dialog(state, mama, "mama_money")
	state.money = 500
	check(Actions.apply(state, {type = "reply", chat_id = "mama", index = 0}) != "", "нет денег")
	check(not Messenger.replies(mama).is_empty(), "вопрос остался")


func test_fan_vip_follows_vip_rules() -> void:
	var state := GameState.create(1)
	Actions.apply(state, {type = "create_channel", name = "Ставки Деда"})
	var fan := Messenger.stranger_chat(state, "Фанат", "🤑")
	Messenger.start_dialog(state, fan, "fan", "Ты лучший!")
	var sell := {type = "reply", chat_id = fan.id, index = 1}
	state.card_blocked = true
	check(Actions.apply(state, sell) != "", "карта заблокирована")
	state.card_blocked = false
	var money := state.money
	check_eq(Actions.apply(state, sell), "", "продал")
	check_eq(state.money, money + Channel.VIP_PRICE, "выручка по цене VIP")
	check_eq(state.pending_vip, 1, "покупатель пожалуется")
	check_eq(state.last_vip_day, state.day(), "лимит на сегодня израсходован")
	check(Actions.apply(state, {type = "sell_vip"}) != "", "второй продажи сегодня нет")


func test_vip_victims_write_and_can_be_blocked() -> void:
	var state := GameState.create(1)
	state.pending_vip = 2
	Channel.end_of_day(state)
	var victims := state.chats.filter(
		func(chat: Dictionary) -> bool: return chat.dialog == "victim"
	)
	check_eq(victims.size(), 2, "написали две жертвы")
	var victim_id: String = victims[0].id
	var reply := {type = "reply", chat_id = victim_id, index = 2}
	check_eq(Actions.apply(state, reply), "", "заблокировал")
	check(Messenger.find_chat(state, victim_id).is_empty(), "чат пропал")


func test_mama_asks_for_money_every_few_days() -> void:
	var state := GameState.create(1)
	Actions.apply(state, {type = "reply", chat_id = "mama", index = 0})
	state.minutes = (Messenger.MAMA_ASKS_EVERY_DAYS - 1) * GameState.MINUTES_PER_DAY - 30
	World.advance(state, 60)
	check_eq(Messenger.find_chat(state, "mama").dialog, "mama_money", "мама просит денег")


func test_chats_survive_save() -> void:
	var state := GameState.create(1)
	Actions.apply(state, {type = "reply", chat_id = "vitek", index = 1})
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	var chat := Messenger.find_chat(restored, "vitek")
	check_eq(chat.messages.size(), 3, "переписка на месте")
	check_eq(typeof(chat.messages[0].minute), TYPE_INT, "минуты целые")
	check_eq(Messenger.unread_count(restored), 1, "мама всё ещё не прочитана")
