class_name ChannelControls
extends RefCounted
## Продвижение и монетизация канала: с телефона откуда угодно или с ноутбука дома.
## Посты пишутся в ленте канала в «Голубе».


static func add_to(parent: Control, state: GameState) -> void:
	if not state.channel_created:
		parent.add_child(
			UI.label("Канала пока нет. Создай его в «Голубе» на телефоне (Tab).", 15, UI.MUTED)
		)
		return
	parent.add_child(UI.rows(_summary(state)))
	_add_promotion(parent, state)
	parent.add_child(UI.label("Монетизация", 16, UI.ACCENT))
	var sold_today := state.last_vip_day == state.day()
	var vip_hint := "Деньги сразу, жертвы напишут завтра"
	if state.card_blocked:
		vip_hint = "Карта заблокирована"
	elif sold_today:
		vip_hint = "Сегодня уже продавал, покупатели ждут результатов"
	parent.add_child(
		UI.action(
			"Продать VIP-прогнозы по %s" % Economy.format_rub(Channel.VIP_PRICE),
			vip_hint,
			{type = "sell_vip"},
			not state.card_blocked and not sold_today,
			true
		)
	)


static func _summary(state: GameState) -> Array:
	var rows := [["Подписчики", state.audience]]
	if state.bots > 0:
		rows.append(["из них боты", state.bots])
	rows.append(["За сегодня", "%+d" % state.audience_today])
	rows.append(["Доверие", state.reputation])
	if state.hype >= 1:
		rows.append(["Хайп", roundi(state.hype)])
	if state.ad_hours_left > 0:
		rows.append(["Реклама", "ещё %d ч" % state.ad_hours_left])
	if state.minutes - state.last_post_minute > Channel.FRESH_MINUTES:
		rows.append(["Канал", "без постов больше суток"])
	return rows


static func _add_promotion(parent: Control, state: GameState) -> void:
	parent.add_child(UI.label("Продвижение", 16, UI.ACCENT))
	for ad in Channel.ADS:
		var hint := "≈%d–%d подписчиков в час, %d ч" % [ad.rate[0], ad.rate[1], Channel.AD_HOURS]
		if state.ad_hours_left > 0:
			hint = "Реклама уже крутится"
		parent.add_child(
			UI.action(
				"%s — %s" % [ad.name, Economy.format_rub(ad.price)],
				hint,
				{type = "buy_ad", ad_id = ad.id},
				state.ad_hours_left == 0
			)
		)
	parent.add_child(
		UI.action(
			"Накрутить %d ботов — %s" % [Channel.BOTS_PACK, Economy.format_rub(Channel.BOTS_PRICE)],
			"Цифра растёт, доверие падает, «Голубь» может вычистить",
			{type = "buy_bots"},
			true,
			true
		)
	)
	(
		parent
		. add_child(
			(
				UI
				. label(
					(
						"📢 Рекламу можно купить в любом канале: найди его через поиск в «Голубе».\n"
						+ (
							"🤝 Админы сами пишут в личку со взаимопиаром, когда у тебя от %d живых подписчиков."
							% Channel.COLLAB_MIN_AUDIENCE
						)
					),
					13,
					UI.MUTED
				)
			)
		)
	)
