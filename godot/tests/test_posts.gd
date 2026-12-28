extends TestSuite


func test_channel_name_is_validated() -> void:
	var state := GameState.create(5)
	check(Actions.apply(state, {type = "create_channel", name = "ab"}) != "", "слишком коротко")
	var action := {type = "create_channel", name = "  Ставки Деда  ", avatar = "🐺"}
	check_eq(Actions.apply(state, action), "", "канал создан")
	check_eq(state.channel_name, "Ставки Деда", "название без пробелов по краям")
	check_eq(state.channel_avatar, "🐺", "своя аватарка")


func test_drafts_are_filled() -> void:
	var state := GameState.create(5)
	var rng_state := state.rng.state
	for kind in Posts.KINDS:
		var text := Posts.draft(kind)
		check(text != "" and not text.contains("{"), "черновик %s заполнен" % kind)
	check_eq(state.rng.state, rng_state, "черновики не сдвигают генератор партии")


func test_post_gathers_views_reactions_and_comments() -> void:
	var state := _channel()
	var action := {type = "post", kind = "fake", text = "Занос 500к!"}
	check_eq(Actions.apply(state, action), "", "пост опубликован")
	check_eq(state.posts.size(), 1, "пост в ленте")
	for _hour in 24:
		World.advance(state, 60)
	var post: Dictionary = state.posts[0]
	check(post.views > 0, "просмотры идут")
	check(not post.reactions.is_empty(), "реакции ставят")
	check(not post.comments.is_empty(), "комментируют")
	check(post.views <= state.audience, "просмотров не больше подписчиков")


func test_empty_post_is_rejected() -> void:
	var state := _channel()
	check(Actions.apply(state, {type = "post", kind = "honest", text = "   "}) != "", "пусто")
	check(Actions.apply(state, {type = "post", kind = "spam", text = "текст"}) != "", "нет типа")
	check(state.posts.is_empty(), "ничего не опубликовано")


func test_channels_are_generated_and_searchable() -> void:
	var state := GameState.create(5)
	check(state.channels.size() >= 10, "каналов много")
	var first: Dictionary = state.channels[0]
	check(not first.posts.is_empty(), "у каналов есть посты")
	var query: String = first.name.substr(0, 4).to_upper()
	check(Feeds.search(state, query).has(first), "поиск без учёта регистра")
	check(Feeds.search(state, "zzzzqqq").is_empty(), "мусор не находится")


func test_subscribed_channels_bring_unread() -> void:
	var state := GameState.create(5)
	for channel in state.channels:
		check_eq(
			Actions.apply(state, {type = "subscribe", channel_id = channel.id}), "", "подписка"
		)
	check(state.channels[0].subscribed, "подписан")
	for _hour in 24:
		World.advance(state, 60)
	var noisy: Dictionary = {}
	for channel in state.channels:
		if channel.unread > 0:
			noisy = channel
	check(not noisy.is_empty(), "подписки присылают посты")
	Actions.apply(state, {type = "read_channel", channel_id = noisy.get("id", "")})
	check_eq(noisy.get("unread", 0), 0, "прочитано")


func test_posts_and_channels_survive_save() -> void:
	var state := _channel()
	Actions.apply(state, {type = "post", kind = "meme", text = "Мем"})
	for _hour in 6:
		World.advance(state, 60)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	check_eq(restored.channel_name, "Ставки Деда", "название сохранилось")
	check_eq(restored.posts.size(), 1, "пост сохранился")
	check_eq(typeof(restored.posts[0].views), TYPE_INT, "просмотры целые")
	check_eq(restored.channels.size(), state.channels.size(), "каналы сохранились")
	check_eq(restored.channels[0].name, state.channels[0].name, "те же каналы")


func test_ad_in_foreign_channel() -> void:
	var state := _channel()
	state.money = 100_000
	var channel: Dictionary = state.channels[0]
	channel.audience = 20_000
	channel.bots = 0
	var price := Feeds.ad_price(channel)
	var action := {type = "buy_channel_ad", channel_id = channel.id}
	check_eq(Actions.apply(state, action), "", "реклама куплена")
	check_eq(state.money, 100_000 - price, "оплачено по прайсу")
	check_eq(state.ad_hours_left, Channel.AD_HOURS, "крутится сутки")
	check(state.ad_rate > 0, "живой канал приводит подписчиков")
	check(channel.posts[-1].text.contains("Ставки Деда"), "рекламный пост в их ленте")
	check(Actions.apply(state, action) != "", "две рекламы разом нельзя")


func test_bot_channel_brings_nobody() -> void:
	var state := _channel()
	var channel: Dictionary = state.channels[0]
	channel.bots = 100
	check_eq(Feeds.ad_rate(state, channel), 0, "боты не подписываются")


func test_admin_offer_arrives_once_and_works() -> void:
	var state := _channel()
	state.money = 100_000
	var chat := _wait_offer(state)
	check(not chat.is_empty(), "админ написал")
	if chat.is_empty():
		return
	var chats := state.chats.size()
	for _i in 300:
		Feeds._maybe_offer(state)
	check_eq(state.chats.size(), chats, "пока не ответил, новых офферов нет")
	var hype := state.hype
	var dialog: String = chat.dialog
	check_eq(Actions.apply(state, {type = "reply", chat_id = chat.id, index = 0}), "", "согласился")
	if dialog == "ad_offer":
		check_eq(state.ad_hours_left, Channel.AD_HOURS, "реклама по скидке")
	else:
		check(state.hype > hype, "взаимопиар дал хайп")
	var partner := Feeds.find(state, chat.channel_id)
	check(partner.posts[-1].text.contains("Ставки Деда"), "партнёр запостил нас")


func _wait_offer(state: GameState) -> Dictionary:
	for _i in 1_000:
		Feeds._maybe_offer(state)
		for chat in state.chats:
			if chat.dialog in Feeds.OFFER_DIALOGS:
				return chat
	return {}


func _channel() -> GameState:
	var state := GameState.create(5)
	Actions.apply(state, {type = "create_channel", name = "Ставки Деда"})
	state.audience = 2_000
	state.reputation = 30
	return state
