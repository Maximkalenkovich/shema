class_name Phone
extends PanelContainer
## Телефон героя: достаётся по Tab или кнопке. Главный экран с иконками приложений.

signal closed

const WIDTH := 400
## [id, значок, название].
const APPS := [
	["golub", "🕊️", "Голубь"],
	["food", "🍔", "Доставка еды"],
	["bank", "🐷", "Копилка"],
	["silk", "🌹", "Шёлк"],
]

## Экраны «Голубя», где игрок печатает: их перерисовывают только свои кнопки (force),
## иначе ход времени сбрасывал бы ввод.
const TYPING_SCREENS := ["editor", "create"]

var _app := ""
## Экран «Голубя»: "" — список, "create", "my", "editor", "manage", "comments:<id поста>",
## "feed:<id канала>", иначе id переписки.
var _screen := ""
var _query := ""
var _draft_kind := "honest"
var _draft_text := ""
var _new_name := ""
var _new_avatar: String = Channel.AVATARS[0]
var _back: Button
var _title := UI.tag("", 20, UI.ACCENT)
var _search := LineEdit.new()
var _scroll := ScrollContainer.new()
var _page := VBoxContainer.new()


func _ready() -> void:
	custom_minimum_size.x = WIDTH
	var frame := UI.box(UI.PANEL, 28, 18)
	frame.border_color = Color("0b0c10")
	frame.set_border_width_all(6)
	add_theme_stylebox_override("panel", frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	add_child(column)

	var header := HBoxContainer.new()
	_back = UI.button("‹", _go_back)
	_back.flat = true
	_back.add_theme_font_size_override("font_size", 26)
	_back.tooltip_text = "Назад"
	header.add_child(_back)
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(_title)
	var close := UI.button("×", closed.emit)
	close.flat = true
	close.add_theme_font_size_override("font_size", 26)
	close.tooltip_text = "Убрать телефон (Tab)"
	header.add_child(close)
	column.add_child(header)

	_search.placeholder_text = "🔍 Поиск чатов и каналов"
	_search.clear_button_enabled = true
	_search.add_theme_stylebox_override("normal", UI.box(GolubViews.INCOMING, 16, 8))
	_search.text_changed.connect(_on_search)
	column.add_child(_search)

	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.size_flags_horizontal = SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 10)
	_scroll.add_child(_page)
	column.add_child(_scroll)
	visibility_changed.connect(_on_visibility_changed)


func _on_visibility_changed() -> void:
	if visible:
		refresh(Game.state)


## Спрятанный телефон не перестраивается: его обновит появление на экране.
func refresh(state: GameState, force := false) -> void:
	if not force and not visible:
		return
	if not force and _app == "golub" and _screen in TYPING_SCREENS:
		return
	UI.clear(_page)
	_back.visible = _app != ""
	_search.visible = _app == "golub" and _screen == ""
	match _app:
		"golub":
			_add_golub(state)
		"food":
			_title.text = "🍔 Доставка еды"
			_add_food(state)
		"bank":
			_title.text = "🐷 Копилка"
			_add_bank(state)
		"silk":
			_title.text = "🌹 Шёлк"
			_add_silk(state)
		_:
			_title.text = "📱 Телефон"
			_add_home(state)


func _open(app: String) -> void:
	_app = app
	_screen = ""
	refresh(Game.state, true)


func _show(screen: String) -> void:
	_screen = screen
	refresh(Game.state, true)


func _go_back() -> void:
	if _app != "golub" or _screen == "":
		_open("")
	elif _screen in ["editor", "manage"] or _screen.begins_with("comments:"):
		_show("my")
	else:
		_show("")


func _add_home(state: GameState) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	for app: Array in APPS:
		var tile := VBoxContainer.new()
		tile.size_flags_horizontal = SIZE_EXPAND_FILL
		var icon := UI.button(app[1], _open.bind(app[0]))
		icon.custom_minimum_size = Vector2(96, 96)
		icon.add_theme_font_size_override("font_size", 44)
		tile.add_child(icon)
		var title: String = app[2]
		var unread := Messenger.unread_count(state)
		if app[0] == "golub" and unread > 0:
			title += " (%d)" % unread
		var caption := UI.label(title, 14)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.add_child(caption)
		grid.add_child(tile)
	_page.add_child(grid)


func _add_golub(state: GameState) -> void:
	if _screen == "create" and not state.channel_created:
		_title.text = "✏️ Новый канал"
		var handlers := {name = _set_new_name, avatar = _set_new_avatar, create = _create_channel}
		_page.add_child(GolubViews.create_form(_new_name, _new_avatar, handlers))
		return
	if state.channel_created and _add_my_channel(state):
		return
	if _screen.begins_with("feed:"):
		var channel := Feeds.find(state, _screen.trim_prefix("feed:"))
		if not channel.is_empty():
			_title.text = "%s %s" % [channel.avatar, channel.name]
			_page.add_child(GolubViews.foreign_channel(state, channel))
			_scroll_to_bottom.call_deferred()
			return
	var chat := Messenger.find_chat(state, _screen)
	if not chat.is_empty():
		_title.text = "%s %s" % [chat.avatar, chat.name]
		_page.add_child(GolubViews.chat_view(chat))
		_scroll_to_bottom.call_deferred()
		return
	_screen = ""
	_search.visible = true
	_title.text = "🕊️ Голубь"
	_page.add_child(GolubViews.chat_list(state, _query, _open_chat))


## Экраны своего канала. Возвращает false, если _screen не про него.
func _add_my_channel(state: GameState) -> bool:
	var heading := "%s %s" % [state.channel_avatar, state.channel_name]
	match _screen:
		"my":
			_title.text = heading
			_page.add_child(
				GolubViews.my_channel(
					state, _show_comments, _show.bind("editor"), _show.bind("manage")
				)
			)
			_scroll_to_bottom.call_deferred()
		"manage":
			_title.text = "📈 Продвижение"
			ChannelControls.add_to(_page, state)
		"editor":
			_title.text = "✏️ Новый пост"
			if _draft_text == "":
				_draft_text = Posts.draft(_draft_kind)
			var handlers := {
				kind = _set_draft_kind,
				text = func(text: String) -> void: _draft_text = text,
				regenerate = _regenerate_draft,
				publish = _publish,
			}
			_page.add_child(GolubViews.editor(state, _draft_kind, _draft_text, handlers))
		_:
			if not _screen.begins_with("comments:"):
				return false
			var post := Posts.find(state, int(_screen.trim_prefix("comments:")))
			if post.is_empty():
				return false
			_title.text = "💬 Комментарии"
			_page.add_child(GolubViews.comments(post))
	return true


func _open_chat(screen: String) -> void:
	_screen = screen
	var channel_id := screen.trim_prefix("feed:")
	var channel := Feeds.find(Game.state, channel_id) if screen.begins_with("feed:") else {}
	var chat := Messenger.find_chat(Game.state, screen)
	if not channel.is_empty() and channel.unread > 0:
		Game.act({type = "read_channel", channel_id = channel_id})
	elif not chat.is_empty() and chat.unread > 0:
		Game.act({type = "read_chat", chat_id = screen})
	else:
		refresh(Game.state, true)


func _on_search(text: String) -> void:
	_query = text.strip_edges()
	refresh(Game.state, true)


func _show_comments(post_id: int) -> void:
	_show("comments:%d" % post_id)


func _set_new_name(text: String) -> void:
	_new_name = text


func _set_new_avatar(icon: String) -> void:
	_new_avatar = icon
	refresh(Game.state, true)


func _create_channel() -> void:
	var channel_name := _new_name if _new_name.strip_edges() != "" else Channel.DEFAULT_NAME
	_screen = "my"
	if not Game.act({type = "create_channel", name = channel_name, avatar = _new_avatar}):
		_screen = "create"


func _set_draft_kind(kind: String) -> void:
	_draft_kind = kind
	_draft_text = Posts.draft(kind)
	refresh(Game.state, true)


func _regenerate_draft() -> void:
	_draft_text = Posts.draft(_draft_kind)
	refresh(Game.state, true)


func _publish() -> void:
	_screen = "my"
	if Game.act({type = "post", kind = _draft_kind, text = _draft_text}):
		_draft_text = ""
	else:
		_screen = "editor"


func _scroll_to_bottom() -> void:
	await get_tree().process_frame
	_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func _add_food(state: GameState) -> void:
	_page.add_child(UI.label("Курьер привезёт продукты прямо в холодильник.", 15))
	_page.add_child(
		UI.rows(
			[["В холодильнике", "%d порц." % state.groceries], ["Сытость", roundi(state.satiety)]]
		)
	)
	_page.add_child(
		UI.action(
			"Заказать продукты — %s" % Economy.format_rub(Actions.GROCERIES_PRICE),
			(
				"+%d порции, дома каждая даёт сытость +%d"
				% [Actions.GROCERIES_PORTIONS, Actions.MEAL_SATIETY]
			),
			{type = "order_food"}
		)
	)


func _add_silk(state: GameState) -> void:
	_page.add_child(
		UI.label("Приедет к тебе домой, такси — %s." % Economy.format_rub(Escort.TAXI_FEE), 15)
	)
	if state.location != GameState.HOME:
		_page.add_child(
			UI.label("Ты не дома: звать гостей можно только в квартиру.", 14, UI.WARNING)
		)
	for companion: Dictionary in Content.get_instance().escort.companions:
		_page.add_child(EscortViews.card(state, companion, true))


func _add_bank(state: GameState) -> void:
	_page.add_child(UI.label("Баланс карты", 14, UI.MUTED))
	_page.add_child(
		UI.label(Economy.format_rub(state.money), 34, UI.BAD if state.money < 0 else UI.TEXT)
	)
	_page.add_child(
		UI.label(
			"Карта заблокирована" if state.card_blocked else "Карта активна",
			14,
			UI.BAD if state.card_blocked else UI.GOOD
		)
	)
	if state.card_blocked:
		_page.add_child(
			UI.label("Банк заметил подозрительные переводы от физлиц и требует документы о доходе.")
		)
		_page.add_child(
			UI.action(
				"Разблокировать через юриста — %s" % Economy.format_rub(Actions.UNBLOCK_FEE),
				(
					"ИП есть, документы готовы"
					if state.business_registered
					else "Нужно ИП: оформляют в МФЦ «Единое окно»"
				),
				{type = "unblock_card"},
				state.business_registered
			)
		)
	_page.add_child(UI.label("Выписка за всё время", 16, UI.ACCENT))
	(
		_page
		. add_child(
			(
				UI
				. rows(
					[
						["Честный заработок", Economy.format_rub(state.stats.earned_honest)],
						["Заработок на схемах", Economy.format_rub(state.stats.earned_scam)],
						["Потрачено", Economy.format_rub(state.stats.spent)],
					]
				)
			)
		)
	)
