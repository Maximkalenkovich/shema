class_name Escort
extends RefCounted
## Эскорт: вызов домой через приложение «Шёлк» или вечер в агентстве над клубом «Неон».
## Всё за кадром, в ленте только итог. Анкеты — в content/escort.json.

const MIN_AGE := 21
const MINUTES := 180
const TAXI_FEE := 2_000
const HEALTH_COST := 4
const ENERGY_COST := 15
## Дома гостья остаётся наедине с телефоном и картой, в агентстве на входе охрана.
const ROBBERY_CHANCE := 12.0
const ROBBERY_MIN := 5_000
const ROBBERY_MAX := 20_000
const BLACKMAIL_CHANCE := 15.0
const BLACKMAIL_DIALOG := "blackmail"
const BLACKMAIL_NAME := "Неизвестный"
const BLACKMAIL_AVATAR := "📸"
const FADE_TEXT := "Три часа спустя…"


static func price(companion: Dictionary, at_home: bool) -> int:
	return int(companion.price) + (TAXI_FEE if at_home else 0)


static func call_home(state: GameState, companion_id: String) -> String:
	if state.location != GameState.HOME:
		return "Позвать в гости можно только домой. Доберись до квартиры."
	return _date(state, companion_id, true)


static func visit(state: GameState, companion_id: String) -> String:
	var content := Content.get_instance()
	var agency: Dictionary = content.escort
	if state.location != agency.building:
		var building: Dictionary = content.building(agency.building)
		return "%s принимает на месте: %s, второй этаж." % [agency.name, building.name]
	return _date(state, companion_id, false)


static func _date(state: GameState, companion_id: String, at_home: bool) -> String:
	var content := Content.get_instance()
	var companion := content.companion(companion_id)
	if companion.is_empty():
		return "Такой анкеты нет."
	if state.card_blocked:
		return "Агентство берёт только переводом, а карта заблокирована."
	var cost := price(companion, at_home)
	var error := Economy.pay(state, cost)
	if error != "":
		return error
	state.status += companion.status
	state.health -= HEALTH_COST
	state.energy -= ENERGY_COST
	var night := state.pick(content.escort.nights).format({name = companion.name})
	state.add_event("info", "%s −%s." % [night, Economy.format_rub(cost)])
	if at_home and state.chance(ROBBERY_CHANCE):
		_rob(state, companion)
	if state.chance(BLACKMAIL_CHANCE):
		_blackmail(state)
	return ""


static func _rob(state: GameState, companion: Dictionary) -> void:
	var loss := mini(state.money, state.rng.randi_range(ROBBERY_MIN, ROBBERY_MAX))
	if loss <= 0:
		return
	state.money -= loss
	state.add_event(
		"bad",
		(
			"%s ушла, пока ты был в душе. С карты пропало %s."
			% [companion.name, Economy.format_rub(loss)]
		)
	)


static func _blackmail(state: GameState) -> void:
	var chat := Messenger.stranger_chat(state, BLACKMAIL_NAME, BLACKMAIL_AVATAR)
	Messenger.start_dialog(state, chat, BLACKMAIL_DIALOG)
	state.add_event("warning", "В «Голубе» пишет незнакомец. С фотографиями.")
