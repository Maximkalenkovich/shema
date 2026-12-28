class_name Channel
extends RefCounted
## Канал каппера в «Голубе». Подписчики приходят и уходят сами каждый час:
## от доверия, свежих постов, хайпа и рекламы. Посты и продвижение только подталкивают.

const DEFAULT_NAME := "Прогнозы от Бати"
const NAME_MIN := 3
const NAME_MAX := 32
const AVATARS: PackedStringArray = ["📣", "⚽", "🔥", "💰", "🎯", "🦅", "🐺", "👑"]
const VIP_PRICE := 2_000
const VIP_MIN_AUDIENCE := 30
const START_AUDIENCE := 15
## Пост не чаще раза в час, иначе это спам.
const POST_COOLDOWN := 60
## Канал без постов дольше суток считается мёртвым, и люди отписываются.
const FRESH_MINUTES := 24 * 60
const ORGANIC_PER_HOUR := 0.004
const CHURN_PER_HOUR := 0.004
const LOW_TRUST := 15
const HYPE_TO_SUBSCRIBERS := 0.25
const HYPE_DECAY := 0.8
const BOTS_PACK := 500
const BOTS_PRICE := 1_000
const BOTS_PURGE_CHANCE := 25
const COLLAB_MIN_AUDIENCE := 100
## Партнёр по взаимопиару делится не больше чем COLLAB_REACH твоих аудиторий.
const COLLAB_REACH := 3
const COLLAB_SHARE := 0.05
const AD_HOURS := 24
const ADS: Array[Dictionary] = [
	{
		id = "small",
		name = "Пост в канале «Ставки без мам»",
		price = 3_000,
		rate = [2, 5],
	},
	{
		id = "big",
		name = "Посев в десяти пабликах",
		price = 15_000,
		rate = [12, 25],
	},
]
const _NO_CHANNEL := "Сначала создай канал в «Голубе»."
const _CARD_BLOCKED := "Карта заблокирована. Зарегистрируй ИП и разблокируй счёт в «Копилке»."


static func create(state: GameState, channel_name := DEFAULT_NAME, avatar := "📣") -> String:
	if state.channel_created:
		return "Канал уже создан."
	var clean := channel_name.strip_edges()
	if clean.length() < NAME_MIN:
		return "Название слишком короткое: минимум %d символа." % NAME_MIN
	if clean.length() > NAME_MAX:
		return "Название слишком длинное: максимум %d символа." % NAME_MAX
	state.channel_created = true
	state.channel_name = clean
	state.channel_avatar = avatar
	state.audience = START_AUDIENCE
	# Новый канал свежий, но первый пост можно выложить сразу.
	state.last_post_minute = state.minutes - POST_COOLDOWN
	state.add_event(
		"good",
		"Канал «%s» создан. Первые %d подписчиков — друзья и боты." % [clean, START_AUDIENCE]
	)
	return ""


static func minutes_to_next_post(state: GameState) -> int:
	return maxi(state.last_post_minute + POST_COOLDOWN - state.minutes, 0)


## Механика поста: хайп, доверие, жар. Текст и реакции хранит Posts.
static func post(state: GameState, kind: String) -> String:
	var error := _check_post(state)
	if error != "":
		return error
	state.last_post_minute = state.minutes
	match kind:
		"honest":
			_honest(state)
		"fake":
			_fake(state)
		_:
			state.hype += 6 + state.real_audience() * 0.05
			state.add_event("info", "Мем опубликован. Подписчики смеются и репостят.")
			_maybe_viral(state, 10)
	return ""


static func _honest(state: GameState) -> void:
	state.hype += 4 + state.real_audience() * 0.03
	state.conscience += 1
	if state.chance(55):
		state.reputation += 3
		state.add_event("good", "Честный прогноз зашёл. Доверие растёт, подписчики подтянутся.")
	else:
		state.reputation -= 2
		state.add_event("info", "Прогноз не зашёл, ты честно это признал.")
	_maybe_viral(state, 5)


static func _fake(state: GameState) -> void:
	state.hype += 20 + state.real_audience() * 0.12 + state.status * 2
	state.reputation += 4
	state.fake_posts += 1
	state.conscience -= 3
	state.heat += 1
	state.add_event("good", "Скрин фейкового заноса пошёл по репостам.")
	if state.chance(60):
		var content := Content.get_instance()
		var chat := Messenger.stranger_chat(state, state.pick(content.victim_names), "🤑")
		Messenger.start_dialog(state, chat, "fan", state.pick(content.fans))
	_maybe_viral(state, 15)


static func buy_ad(state: GameState, ad_id: String) -> String:
	var ad := ad_by_id(ad_id)
	if ad.is_empty():
		return "Такой рекламы нет."
	return run_ad(state, ad.name, ad.price, state.rng.randi_range(ad.rate[0], ad.rate[1]))


## Оплачивает рекламу на сутки: rate подписчиков в час, игрок его заранее не видит.
static func run_ad(state: GameState, title: String, price: int, rate: int) -> String:
	if not state.channel_created:
		return _NO_CHANNEL
	if state.ad_hours_left > 0:
		return "Реклама уже крутится, осталось %d ч." % state.ad_hours_left
	if state.card_blocked:
		return _CARD_BLOCKED
	var error := Economy.pay(state, price)
	if error != "":
		return error
	state.ad_hours_left = AD_HOURS
	state.ad_rate = rate
	state.add_event("info", "Реклама оплачена: %s. Подписчики пойдут в течение суток." % title)
	return ""


static func buy_bots(state: GameState) -> String:
	if not state.channel_created:
		return _NO_CHANNEL
	if state.card_blocked:
		return _CARD_BLOCKED
	var error := Economy.pay(state, BOTS_PRICE)
	if error != "":
		return error
	state.bots += BOTS_PACK
	state.audience += BOTS_PACK
	state.reputation -= 2
	state.add_event(
		"info", "+%d ботов. Цифра красивая, но боты не платят и не комментируют." % BOTS_PACK
	)
	return ""


## Взаимопиар с каналом-партнёром: охват партнёра ограничен твоим, fit — близость темы.
static func collab(
	state: GameState, partner_name: String, partner_audience: int, fit: float
) -> String:
	if not state.channel_created:
		return _NO_CHANNEL
	if state.real_audience() < COLLAB_MIN_AUDIENCE:
		return "Для взаимопиара нужно хотя бы %d живых подписчиков." % COLLAB_MIN_AUDIENCE
	if state.last_collab_day == state.day():
		return "Сегодня взаимопиар уже был. Партнёры ждут до завтра."
	state.last_collab_day = state.day()
	var reach := mini(partner_audience, state.real_audience() * COLLAB_REACH)
	state.hype += reach * COLLAB_SHARE * fit
	state.add_event("good", "Взаимопиар с «%s»: аудитории перемешались." % partner_name)
	return ""


static func sell_vip(state: GameState) -> String:
	var error := _vip_error(state)
	if error != "":
		return error
	if state.real_audience() < VIP_MIN_AUDIENCE:
		return "Для VIP нужно хотя бы %d живых подписчиков." % VIP_MIN_AUDIENCE
	var percent := clampi(state.reputation / 10, 1, 10)
	var buyers := state.real_audience() * percent / 100
	if buyers == 0:
		return "Никто не покупает: слишком мало доверия."
	var income := _sell_vip(state, buyers)
	state.audience -= buyers / 3
	state.add_event("good", "Продано %d VIP-подписок: +%s." % [buyers, Economy.format_rub(income)])
	return ""


## Фанат сам просит VIP в личке: один покупатель, но правила и последствия те же.
static func sell_vip_to_fan(state: GameState) -> String:
	var error := _vip_error(state)
	if error != "":
		return error
	var income := _sell_vip(state, 1)
	state.add_event("good", "Фанат купил VIP: +%s." % Economy.format_rub(income))
	return ""


static func _vip_error(state: GameState) -> String:
	if not state.channel_created:
		return _NO_CHANNEL
	if state.card_blocked:
		return _CARD_BLOCKED
	if state.last_vip_day == state.day():
		return "VIP сегодня уже продавал. Покупатели ждут результатов."
	return ""


## Деньги, жар и будущие жалобы покупателей (_vip_fallout); возвращает выручку.
static func _sell_vip(state: GameState, buyers: int) -> int:
	var income := buyers * VIP_PRICE
	state.last_vip_day = state.day()
	state.money += income
	state.stats.earned_scam += income
	state.stats.people_scammed += buyers
	state.pending_vip += buyers
	state.suspicious_today += Heat.suspicious_part(state, income)
	state.heat += buyers / 10 + 1
	state.conscience -= 5
	return income


static func ad_by_id(ad_id: String) -> Dictionary:
	for ad in ADS:
		if ad.id == ad_id:
			return ad
	return {}


## Каждый час: органика, отписки, хайп от постов и реклама.
static func hourly(state: GameState) -> void:
	if not state.channel_created:
		return
	var real := state.real_audience()
	var growth := 0.0
	if state.minutes - state.last_post_minute <= FRESH_MINUTES:
		growth += real * ORGANIC_PER_HOUR * state.reputation / 50.0
	else:
		growth -= real * CHURN_PER_HOUR
	if state.reputation < LOW_TRUST:
		growth -= real * CHURN_PER_HOUR
	growth += state.hype * HYPE_TO_SUBSCRIBERS
	state.hype = state.hype * HYPE_DECAY if state.hype >= 1 else 0.0
	if state.ad_hours_left > 0:
		growth += state.ad_rate * state.rng.randf_range(0.7, 1.3)
		state.ad_hours_left -= 1
		if state.ad_hours_left == 0:
			state.add_event("info", "Оплаченная реклама закончилась.")
	var change := maxi(state.round_random(growth), -real)
	state.audience += change
	state.audience_today += change


## В полночь: сводка за сутки, чистка ботов и жалобы VIP-покупателей.
static func end_of_day(state: GameState) -> void:
	if state.channel_created:
		state.add_event(
			"good" if state.audience_today >= 0 else "warning",
			"Канал за сутки: %+d подписчиков, всего %d." % [state.audience_today, state.audience]
		)
	state.audience_today = 0
	_purge_bots(state)
	_vip_fallout(state)


static func _check_post(state: GameState) -> String:
	if not state.channel_created:
		return _NO_CHANNEL
	var wait := minutes_to_next_post(state)
	if wait > 0:
		return "Подписчики устают от спама. Следующий пост через %d мин." % wait
	return ""


static func _maybe_viral(state: GameState, percent: int) -> void:
	if not state.chance(percent):
		return
	state.hype += 40 + state.real_audience() * 0.3
	state.add_event("good", "Пост залетел в топ «Голубя»! Ближайшие часы пойдёт поток подписчиков.")


static func _purge_bots(state: GameState) -> void:
	if state.bots == 0 or not state.chance(BOTS_PURGE_CHANCE):
		return
	state.audience -= state.bots
	state.add_event("bad", "«Голубь» вычистил ботов: −%d подписчиков, доверие упало." % state.bots)
	state.bots = 0
	state.reputation -= 10


## В полночь VIP-покупатели узнают, что «железные» прогнозы проиграли.
static func _vip_fallout(state: GameState) -> void:
	var pending := state.pending_vip
	state.pending_vip = 0
	if pending == 0:
		return
	var losses := pending * state.rng.randi_range(2_000, 9_000)
	state.stats.victims_lost += losses
	state.reputation -= pending / 5 + 1
	var content := Content.get_instance()
	for _i in mini(pending, 3):
		var chat := Messenger.stranger_chat(state, state.pick(content.victim_names), "😡")
		Messenger.start_dialog(state, chat, "victim", state.pick(content.complaints))
	state.add_event(
		"warning",
		(
			"%d VIP-подписчиков проиграли на твоих прогнозах: около %s."
			% [pending, Economy.format_rub(losses)]
		)
	)
