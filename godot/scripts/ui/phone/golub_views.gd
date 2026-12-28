class_name GolubViews
extends RefCounted
## Экраны «Голубя» в стиле мессенджера: чаты, каналы, посты, комментарии, редактор.
## open(id) в списке получает: "my" — свой канал, "create" — новый канал,
## "feed:<id>" — чужой канал, иначе id переписки.

const INCOMING := Color("182533")
const OUTGOING := Color("2b5278")
const ACCENT := Color("5288c1")
const ROW_HEIGHT := 64
const AVATAR_SIZE := 44
const KIND_TITLES := {honest = "✅ Прогноз", fake = "🔥 Занос", meme = "😂 Мем"}
const KIND_HINTS := {
	honest = "Честный прогноз: доверие растёт, подписчики подтянутся за несколько часов",
	fake = "Фейковый скрин заноса: большой хайп, жар +1, со временем раскусят",
	meme = "Мем: немного хайпа без риска",
}


static func chat_list(state: GameState, query: String, open: Callable) -> VBoxContainer:
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 2)
	if state.channel_created:
		if _matches(state.channel_name, query):
			var preview := "%d подписчиков" % state.audience
			var time := ""
			if not state.posts.is_empty():
				preview = state.posts[-1].text
				time = _short_time(state, state.posts[-1].minute)
			list.add_child(
				_row(state.channel_avatar, state.channel_name, preview, time, 0, open.bind("my"))
			)
	elif query == "":
		list.add_child(
			UI.choice(
				"✏️ Создать свой канал", "Название и аватарку выбираешь сам", open.bind("create")
			)
		)
	var items: Array = []
	for chat: Dictionary in state.chats:
		if _matches(chat.name, query):
			items.append([Messenger.last_minute(chat), _chat_row(state, chat, open)])
	for channel: Dictionary in state.channels:
		if channel.subscribed and _matches(channel.name, query):
			items.append([_last_post_minute(channel), _channel_row(state, channel, open)])
	items.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for item: Array in items:
		list.add_child(item[1])
	if query == "":
		if not state.channels.any(func(channel: Dictionary) -> bool: return channel.subscribed):
			list.add_child(UI.label("🔍 Найди каналы через поиск сверху.", 14, UI.MUTED))
		return list
	var found := Feeds.search(state, query).filter(
		func(channel: Dictionary) -> bool: return not channel.subscribed
	)
	list.add_child(UI.label("Глобальный поиск", 14, ACCENT))
	if found.is_empty():
		list.add_child(UI.label("Ничего не нашлось.", 14, UI.MUTED))
	for channel: Dictionary in found:
		list.add_child(_channel_row(state, channel, open))
	return list


static func chat_view(chat: Dictionary) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	var shown_day := -1
	for message: Dictionary in chat.messages:
		shown_day = _add_day_divider(column, message.minute, shown_day)
		column.add_child(_bubble(message))
	var options := Messenger.replies(chat)
	if options.is_empty():
		return column
	column.add_child(HSeparator.new())
	for index in options.size():
		var option: Dictionary = options[index]
		var action := {type = "reply", chat_id = chat.id, index = index}
		column.add_child(UI.action(option.text, _consequence(chat, option), action))
	return column


## Лента своего канала: шапка, посты, кнопки нового поста и продвижения.
static func my_channel(
	state: GameState, open_comments: Callable, compose: Callable, manage: Callable
) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var subtitle := "%d подписчиков · доверие %d" % [state.audience, state.reputation]
	column.add_child(_channel_header(state.channel_avatar, state.channel_name, subtitle))
	if state.posts.is_empty():
		column.add_child(UI.label("Постов пока нет. Напиши первый!", 15, UI.MUTED))
	var shown_day := -1
	for post: Dictionary in state.posts:
		shown_day = _add_day_divider(column, post.minute, shown_day)
		column.add_child(post_card(post, open_comments.bind(post.id)))
	var buttons := HBoxContainer.new()
	for item: Array in [["✏️ Новый пост", compose], ["📈 Продвижение", manage]]:
		var button := UI.button(item[0], item[1])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 44
		buttons.add_child(button)
	column.add_child(buttons)
	return column


static func foreign_channel(state: GameState, channel: Dictionary) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var subtitle := "%s подписчиков" % _compact(channel.audience)
	column.add_child(_channel_header(channel.avatar, channel.name, subtitle))
	var shown_day := -1
	for post: Dictionary in channel.posts:
		shown_day = _add_day_divider(column, post.minute, shown_day)
		column.add_child(post_card(post))
	var action := {type = "subscribe", channel_id = channel.id}
	var subscribe := UI.button(
		"Отписаться" if channel.subscribed else "Подписаться", func() -> void: Game.act(action)
	)
	subscribe.custom_minimum_size.y = 44
	if not channel.subscribed:
		subscribe.add_theme_stylebox_override("normal", UI.box(OUTGOING, 8, 10))
	column.add_child(subscribe)
	if state.channel_created:
		column.add_child(_ad_offer(state, channel))
	return column


static func _ad_offer(state: GameState, channel: Dictionary) -> VBoxContainer:
	var fit := Feeds.fit(channel)
	var audience := "Аудитория почти не про ставки"
	if fit >= 0.8:
		audience = "Аудитория в теме"
	elif fit >= 0.5:
		audience = "Аудитория частично в теме"
	var hint := "%s, сутки. Накрученные каналы приводят меньше" % audience
	if state.ad_hours_left > 0:
		hint = "Реклама уже крутится, осталось %d ч" % state.ad_hours_left
	return UI.action(
		"📢 Купить рекламу — %s" % Economy.format_rub(Feeds.ad_price(channel)),
		hint,
		{type = "buy_channel_ad", channel_id = channel.id},
		state.ad_hours_left == 0
	)


## Карточка поста. Без open_comments комментарии показаны только счётчиком.
static func post_card(post: Dictionary, open_comments := Callable()) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI.box(INCOMING, 12, 10))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	card.add_child(column)
	column.add_child(UI.label(post.text, 15))
	var reactions := HFlowContainer.new()
	reactions.add_theme_constant_override("h_separation", 6)
	reactions.add_theme_constant_override("v_separation", 6)
	var emojis: Array = post.reactions.keys()
	emojis.sort_custom(
		func(a: String, b: String) -> bool: return post.reactions[a] > post.reactions[b]
	)
	for emoji: String in emojis.slice(0, 5):
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UI.box(OUTGOING.darkened(0.2), 12, 4))
		chip.add_child(UI.tag("%s %s" % [emoji, _compact(post.reactions[emoji])], 13))
		reactions.add_child(chip)
	if reactions.get_child_count() > 0:
		column.add_child(reactions)
	var footer := HBoxContainer.new()
	var count: int = post.comments.size() if post.comments is Array else post.comments
	var comments_text := "💬 %d" % count
	if open_comments.is_valid():
		var button := UI.button(comments_text + " · комментарии", open_comments)
		button.flat = true
		button.add_theme_color_override("font_color", ACCENT.lightened(0.3))
		footer.add_child(button)
	else:
		footer.add_child(UI.tag(comments_text, 13, UI.MUTED))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var stamp := "👁 %s · %s" % [_compact(post.views), _clock(post.minute)]
	footer.add_child(UI.tag(stamp, 12, UI.MUTED))
	column.add_child(footer)
	return card


static func comments(post: Dictionary) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.add_child(post_card(post))
	column.add_child(UI.label("Комментарии", 15, ACCENT))
	if post.comments.is_empty():
		column.add_child(UI.label("Пока никто не прокомментировал.", 14, UI.MUTED))
	for comment: Dictionary in post.comments:
		column.add_child(_comment(comment))
	return column


## Редактор поста: тип, текст с черновиком из шаблона и публикация.
## handlers: kind(id), text(text), regenerate(), publish().
static func editor(
	state: GameState, kind: String, text: String, handlers: Dictionary
) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var kinds := HBoxContainer.new()
	for id: String in Posts.KINDS:
		var button := UI.button(KIND_TITLES[id], handlers.kind.bind(id))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if id == kind:
			button.add_theme_stylebox_override("normal", UI.box(OUTGOING, 8, 8))
		kinds.add_child(button)
	column.add_child(kinds)
	column.add_child(UI.label(KIND_HINTS[kind], 13, UI.MUTED))
	var input := TextEdit.new()
	input.text = text
	input.custom_minimum_size.y = 220
	input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	input.add_theme_stylebox_override("normal", UI.box(INCOMING, 10, 10))
	input.add_theme_stylebox_override("focus", UI.box(INCOMING.lightened(0.05), 10, 10))
	input.text_changed.connect(func() -> void: handlers.text.call(input.text))
	column.add_child(input)
	var wait := Channel.minutes_to_next_post(state)
	if wait > 0:
		column.add_child(
			UI.label("Следующий пост — через %d мин, иначе спам." % wait, 13, UI.WARNING)
		)
	var buttons := HBoxContainer.new()
	var again := UI.button("🎲 Другой текст", handlers.regenerate)
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(again)
	var publish := UI.button("Опубликовать", handlers.publish)
	publish.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	publish.add_theme_stylebox_override("normal", UI.box(OUTGOING, 8, 10))
	buttons.add_child(publish)
	column.add_child(buttons)
	return column


## Создание канала. handlers: name(text), avatar(icon), create().
static func create_form(channel_name: String, icon: String, handlers: Dictionary) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.add_child(UI.label("Название канала", 14, UI.MUTED))
	var input := LineEdit.new()
	input.text = channel_name
	input.placeholder_text = Channel.DEFAULT_NAME
	input.max_length = Channel.NAME_MAX
	input.add_theme_stylebox_override("normal", UI.box(INCOMING, 10, 10))
	input.text_changed.connect(handlers.name)
	column.add_child(input)
	column.add_child(UI.label("Аватарка", 14, UI.MUTED))
	var icons := GridContainer.new()
	icons.columns = 4
	for option in Channel.AVATARS:
		var button := UI.button(option, handlers.avatar.bind(option))
		button.custom_minimum_size = Vector2(72, 64)
		button.add_theme_font_size_override("font_size", 28)
		if option == icon:
			button.add_theme_stylebox_override("normal", UI.box(OUTGOING, 8, 8))
		icons.add_child(button)
	column.add_child(icons)
	column.add_child(
		UI.label(
			"Каналов с прогнозами тысячи. Кто-то честно разбирает матчи, кто-то рисует заносы.",
			14,
			UI.MUTED
		)
	)
	var create := UI.button("Создать канал · бесплатно, 20 минут", handlers.create)
	create.custom_minimum_size.y = 44
	create.add_theme_stylebox_override("normal", UI.box(OUTGOING, 8, 10))
	column.add_child(create)
	return column


static func avatar(icon: String, size := AVATAR_SIZE) -> PanelContainer:
	var circle := PanelContainer.new()
	circle.custom_minimum_size = Vector2(size, size)
	circle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	circle.add_theme_stylebox_override("panel", UI.box(ACCENT.darkened(0.5), size / 2, 0))
	var label := UI.tag(icon, size / 2)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	circle.add_child(label)
	return circle


static func _channel_header(icon: String, title: String, subtitle: String) -> HBoxContainer:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	header.add_child(avatar(icon, 56))
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_child(UI.label(title, 18))
	texts.add_child(UI.tag(subtitle, 13, UI.MUTED))
	header.add_child(texts)
	return header


static func _comment(comment: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(avatar(comment.name.left(1).to_upper(), 32))
	var bubble := PanelContainer.new()
	bubble.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bubble.add_theme_stylebox_override("panel", UI.box(INCOMING, 12, 8))
	var texts := VBoxContainer.new()
	texts.add_theme_constant_override("separation", 2)
	var head := HBoxContainer.new()
	var author := UI.tag(comment.name, 13, ACCENT.lightened(0.3))
	author.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(author)
	head.add_child(UI.tag(_clock(comment.minute), 11, UI.MUTED))
	texts.add_child(head)
	texts.add_child(UI.label(comment.text, 14))
	bubble.add_child(texts)
	row.add_child(bubble)
	return row


static func _chat_row(state: GameState, chat: Dictionary, open: Callable) -> Button:
	var preview := ""
	var time := ""
	if not chat.messages.is_empty():
		var last: Dictionary = chat.messages[-1]
		preview = ("Вы: " if last.mine else "") + last.text
		time = _short_time(state, last.minute)
	return _row(chat.avatar, chat.name, preview, time, chat.unread, open.bind(chat.id))


static func _channel_row(state: GameState, channel: Dictionary, open: Callable) -> Button:
	var preview := "%s подписчиков" % _compact(channel.audience)
	var time := ""
	if not channel.posts.is_empty():
		preview = channel.posts[-1].text
		time = _short_time(state, channel.posts[-1].minute)
	return _row(
		channel.avatar,
		"📢 " + channel.name,
		preview,
		time,
		channel.unread,
		open.bind("feed:" + channel.id)
	)


static func _row(
	icon: String, title: String, preview: String, time: String, unread: int, on_open: Callable
) -> Button:
	var row := Button.new()
	row.custom_minimum_size.y = ROW_HEIGHT
	row.add_theme_stylebox_override("normal", UI.box(Color.TRANSPARENT, 10, 0))
	row.add_theme_stylebox_override("hover", UI.box(INCOMING, 10, 0))
	row.add_theme_stylebox_override("pressed", UI.box(OUTGOING, 10, 0))
	row.pressed.connect(on_open)
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 10)
	row.add_child(line)
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 8
	line.offset_top = 4
	line.offset_right = -8
	line.offset_bottom = -4
	line.add_child(avatar(icon))
	var texts := VBoxContainer.new()
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_child(texts)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(_clipped(title, 16, UI.TEXT))
	head.add_child(UI.tag(time, 12, UI.MUTED))
	texts.add_child(head)
	var foot := HBoxContainer.new()
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(_clipped(preview.replace("\n", " "), 14, UI.MUTED))
	if unread > 0:
		var badge := PanelContainer.new()
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_theme_stylebox_override("panel", UI.box(ACCENT, 10, 4))
		badge.add_child(UI.tag(str(unread), 12, Color.WHITE))
		foot.add_child(badge)
	texts.add_child(foot)
	return row


## Подпись в одну строку, длинный текст обрезается многоточием.
static func _clipped(text: String, size: int, color: Color) -> Label:
	var label := UI.tag(text, size, color)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label


static func _bubble(message: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 0.25
	var bubble := PanelContainer.new()
	bubble.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bubble.add_theme_stylebox_override(
		"panel", UI.box(OUTGOING if message.mine else INCOMING, 12, 10)
	)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 2)
	content.add_child(UI.label(message.text, 15))
	var time := UI.tag(_clock(message.minute), 11, UI.MUTED)
	time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	content.add_child(time)
	bubble.add_child(content)
	if message.mine:
		row.add_child(spacer)
		row.add_child(bubble)
	else:
		row.add_child(bubble)
		row.add_child(spacer)
	return row


## Подпись «День N» перед первой записью нового дня. Возвращает показанный день.
static func _add_day_divider(column: Control, minute: int, shown_day: int) -> int:
	var day := minute / GameState.MINUTES_PER_DAY + 1
	if day != shown_day:
		var divider := UI.tag("День %d" % day, 12, UI.MUTED)
		divider.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(divider)
	return day


## Подсказка к варианту ответа: что он стоит игроку.
static func _consequence(chat: Dictionary, option: Dictionary) -> String:
	if option.get("block", false):
		return "Собеседник пропадёт из списка"
	match option.get("offer", ""):
		"ad":
			return "−%s, реклама на сутки" % Economy.format_rub(chat.get("price", 0))
		"collab":
			return "Бесплатно, раз в день: хайп от их аудитории"
	if option.get("sell_vip", false):
		return "+%s, VIP раз в день, завтра пожалуется" % Economy.format_rub(Channel.VIP_PRICE)
	var money := int(option.get("effects", {}).get("money", 0))
	if money > 0:
		return "+" + Economy.format_rub(money)
	if money < 0:
		return Economy.format_rub(money)
	return ""


static func _matches(text: String, query: String) -> bool:
	return query == "" or text.findn(query) >= 0


static func _last_post_minute(channel: Dictionary) -> int:
	return 0 if channel.posts.is_empty() else channel.posts[-1].minute


## 950 → «950», 12 400 → «12.4K», 1 500 000 → «1.5M».
static func _compact(value: int) -> String:
	if value < 1_000:
		return str(value)
	if value < 1_000_000:
		return "%.1fK" % (value / 1_000.0)
	return "%.1fM" % (value / 1_000_000.0)


static func _short_time(state: GameState, minute: int) -> String:
	if minute / GameState.MINUTES_PER_DAY == state.minutes / GameState.MINUTES_PER_DAY:
		return _clock(minute)
	return "день %d" % (minute / GameState.MINUTES_PER_DAY + 1)


static func _clock(minute: int) -> String:
	var in_day := minute % GameState.MINUTES_PER_DAY
	return "%02d:%02d" % [in_day / 60, in_day % 60]
