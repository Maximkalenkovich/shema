class_name Economy
extends RefCounted
## Деньги: оплата, обязательные платежи, аренда и полуночные расчёты всех систем.
## Все траты идут через pay или charge, иначе статистика «Потрачено» врёт.

const RENT := 7_000
const RENT_PERIOD_DAYS := 7
const NBSP := "\u00a0"
const NOT_ENOUGH := "Не хватает денег: нужно %s."


## Покупка: без денег не проходит. refusal — текст отказа, %s заменяется ценой.
static func pay(state: GameState, price: int, refusal := NOT_ENOUGH) -> String:
	if state.money < price:
		return refusal % format_rub(price)
	charge(state, price)
	return ""


## Обязательный платёж (аренда, больница, долги): списывается даже в минус.
static func charge(state: GameState, amount: int) -> void:
	state.money -= amount
	state.stats.spent += amount


## Пробелы неразрывные, чтобы сумма не переносилась посреди числа.
static func format_rub(amount: int) -> String:
	var digits := str(absi(amount))
	var grouped := ""
	for index in digits.length():
		if index > 0 and (digits.length() - index) % 3 == 0:
			grouped += NBSP
		grouped += digits[index]
	return "%s%s%s₽" % ["-" if amount < 0 else "", grouped, NBSP]


## Вызывается в полночь, когда наступил новый день.
static func end_of_day(state: GameState) -> void:
	_pay_rent(state)
	Channel.end_of_day(state)
	Heat.end_of_day(state)
	Messenger.daily(state)


static func _pay_rent(state: GameState) -> void:
	if (state.day() - 1) % RENT_PERIOD_DAYS == 0:
		charge(state, RENT)
		state.add_event("warning", "Списана аренда комнаты: %s." % format_rub(RENT))
