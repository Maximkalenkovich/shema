class_name Heat
extends RefCounted
## Жар: внимание банка, разоблачения и «Киберотдел».

const DAILY_HEAT_DECAY := 2
const POLICE_WARNING_HEAT := 70
const EXPOSURE_MIN_FAKES := 3


## Сколько из поступления банк считает подозрительным.
static func suspicious_part(state: GameState, income: int) -> int:
	return income / 4 if state.business_registered else income


static func end_of_day(state: GameState) -> void:
	_check_card_block(state)
	_check_exposure(state)
	state.heat -= DAILY_HEAT_DECAY
	if state.heat >= POLICE_WARNING_HEAT:
		state.add_event(
			"warning", "«Киберотдел» запросил данные о твоём канале. Жар: %d." % state.heat
		)


static func _check_card_block(state: GameState) -> void:
	var suspicious := state.suspicious_today
	state.suspicious_today = 0
	if suspicious == 0 or state.card_blocked:
		return
	var percent := 5 if state.business_registered else clampi(suspicious / 2_000, 10, 80)
	if state.chance(percent):
		state.card_blocked = true
		state.add_event("bad", "«Копилка» заблокировала карту: подозрительные переводы от физлиц.")


static func _check_exposure(state: GameState) -> void:
	if state.fake_posts < EXPOSURE_MIN_FAKES:
		return
	if not state.chance(state.fake_posts * 6):
		return
	var lost := state.audience / 3
	state.audience -= lost
	state.reputation -= 25
	state.heat += 10
	state.fake_posts = 0
	state.add_event(
		"bad",
		(
			"Разоблачение: подписчик собрал скрины твоих фейковых заносов. Отписалось %d человек."
			% lost
		)
	)
