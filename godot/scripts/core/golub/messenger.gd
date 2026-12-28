class_name Messenger
extends RefCounted
## Личные переписки в «Голубе». Контакты пишут сами, игрок отвечает одним из вариантов.
## Чат — {id, name, avatar, messages: [{minute, mine, text}], unread, dialog}.
## Чат с админом канала дополнительно хранит channel_id и price оффера.

const MAMA_ASKS_EVERY_DAYS := 4
const STRANGER_PREFIX := "c"


static func unread_count(state: GameState) -> int:
	var total := 0
	for chat in state.chats:
		total += chat.unread
	return total


static func find_chat(state: GameState, chat_id: String) -> Dictionary:
	for chat in state.chats:
		if chat.id == chat_id:
			return chat
	return {}


## Чат с постоянным контактом из content/dialogs.json, создаётся при первом сообщении.
static func contact_chat(state: GameState, contact_id: String) -> Dictionary:
	var chat := find_chat(state, contact_id)
	if not chat.is_empty():
		return chat
	var contact: Dictionary = Content.get_instance().contacts[contact_id]
	return _new_chat(state, contact_id, contact.name, contact.avatar)


## Новый чат с незнакомцем: жертвой VIP, фанатом.
static func stranger_chat(state: GameState, chat_name: String, avatar: String) -> Dictionary:
	var chat_id := "%s%d" % [STRANGER_PREFIX, state.next_message_id]
	state.next_message_id += 1
	return _new_chat(state, chat_id, chat_name, avatar)


static func say(state: GameState, chat: Dictionary, text: String, mine := false) -> void:
	chat.messages.append({minute = state.minutes, mine = mine, text = text})
	if not mine:
		chat.unread += 1


## Собеседник пишет первую реплику диалога и ждёт ответа. text заменяет реплику из JSON.
static func start_dialog(state: GameState, chat: Dictionary, dialog_id: String, text := "") -> void:
	var dialog: Dictionary = Content.get_instance().dialogs[dialog_id]
	say(state, chat, text if text != "" else str(dialog.text))
	chat.dialog = dialog_id


static func replies(chat: Dictionary) -> Array:
	if chat.dialog == "":
		return []
	return Content.get_instance().dialogs[chat.dialog].replies


static func reply(state: GameState, chat_id: String, index: int) -> String:
	var chat := find_chat(state, chat_id)
	var error := _reply_error(state, chat, index)
	if error != "":
		return error
	var answer: Dictionary = replies(chat)[index]
	var effects: Dictionary = answer.get("effects", {})
	error = _deal(state, chat, answer)
	if error != "":
		return error
	chat.dialog = ""
	say(state, chat, answer.text, true)
	_apply(state, effects)
	if answer.get("block", false):
		state.chats.erase(chat)
		state.add_event("info", "%s в чёрном списке." % chat.name)
		return ""
	if answer.has("answer"):
		say(state, chat, answer.answer)
	chat.unread = 0
	return ""


## Сделка в ответе: оффер админа (offer) или VIP фанату (sell_vip). Если сделка не прошла,
## вопрос остаётся открытым.
static func _deal(state: GameState, chat: Dictionary, answer: Dictionary) -> String:
	if answer.has("offer"):
		return Feeds.accept_offer(state, chat, answer.offer)
	if answer.get("sell_vip", false):
		return Channel.sell_vip_to_fan(state)
	return ""


static func _reply_error(state: GameState, chat: Dictionary, index: int) -> String:
	if chat.is_empty():
		return "Такого чата нет."
	var options := replies(chat)
	if options.is_empty():
		return "Собеседник ничего не спрашивал."
	if index < 0 or index >= options.size():
		return "Такого ответа нет."
	var cost := -int(options[index].get("effects", {}).get("money", 0))
	if cost > 0 and state.money < cost:
		return Economy.NOT_ENOUGH % Economy.format_rub(cost)
	return ""


static func read_chat(state: GameState, chat_id: String) -> String:
	var chat := find_chat(state, chat_id)
	if chat.is_empty():
		return "Такого чата нет."
	chat.unread = 0
	return ""


## В полночь: близкие напоминают о себе.
static func daily(state: GameState) -> void:
	if state.day() % MAMA_ASKS_EVERY_DAYS != 0:
		return
	var mama := contact_chat(state, "mama")
	if mama.dialog == "":
		start_dialog(state, mama, "mama_money")


static func last_minute(chat: Dictionary) -> int:
	if chat.messages.is_empty():
		return 0
	return chat.messages[-1].minute


static func _new_chat(
	state: GameState, chat_id: String, chat_name: String, avatar: String
) -> Dictionary:
	var chat := {
		id = chat_id, name = chat_name, avatar = avatar, messages = [], unread = 0, dialog = ""
	}
	state.chats.append(chat)
	return chat


## Ключи effects — поля GameState или stats; проверяет тест test_dialog_effects_are_fields.
static func _apply(state: GameState, effects: Dictionary) -> void:
	for key: String in effects:
		var value := int(effects[key])
		if key == "money" and value < 0:
			Economy.charge(state, -value)
		elif state.stats.has(key):
			state.stats[key] += value
		else:
			state.set(key, state.get(key) + value)
