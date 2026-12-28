class_name Feeds
extends RefCounted
## Чужие каналы в «Голубе»: генерируются из шаблонов content/posts.json и постят сами.
## Канал — {id, name, avatar, topic, audience, bots, subscribed, unread,
## posts: [{minute, text, views, reactions, comments}]}. bots — скрытый процент накрутки.
## Админы каналов сами пишут игроку: предлагают взаимопиар или рекламу со скидкой.

const CHANNELS_PER_TOPIC := 3
const START_POSTS := 3
const POST_CHANCE := 7
const MAX_POSTS := 15
const REACTIONS: PackedStringArray = ["👍", "🔥", "😂", "🤡", "💩"]
const MAX_BOTS := 70
## Рубли за подписчика канала при покупке рекламы.
const AD_PRICE_PER_SUBSCRIBER := 0.25
const AD_MIN_PRICE := 1_000
## Какая доля живых подписчиков канала-площадки придёт по рекламе, если тема совпадает.
const AD_CONVERSION := 0.015
const OFFER_CHANCE := 3
const OFFER_DISCOUNT := 0.6
const OFFER_DIALOGS := ["collab_offer", "ad_offer"]


static func populate(state: GameState) -> void:
	var topics: Dictionary = Content.get_instance().posts.topics
	var used := {}
	for topic_id: String in topics:
		var topic: Dictionary = topics[topic_id]
		for _i in CHANNELS_PER_TOPIC:
			var channel_name := _unique_name(state, topic, used)
			var audience: Array = topic.audience
			var channel := {
				id = "ch%d" % state.next_message_id,
				name = channel_name,
				avatar = state.pick(PackedStringArray(topic.avatars)),
				topic = topic_id,
				audience = state.rng.randi_range(audience[0], audience[1]),
				bots = state.rng.randi_range(0, MAX_BOTS),
				subscribed = false,
				unread = 0,
				posts = [],
			}
			state.next_message_id += 1
			for _post in START_POSTS:
				_publish(state, channel, state.rng.randi_range(0, state.minutes))
			channel.posts.sort_custom(
				func(a: Dictionary, b: Dictionary) -> bool: return a.minute < b.minute
			)
			state.channels.append(channel)


static func find(state: GameState, channel_id: String) -> Dictionary:
	for channel in state.channels:
		if channel.id == channel_id:
			return channel
	return {}


static func search(state: GameState, query: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for channel in state.channels:
		if query == "" or channel.name.findn(query) >= 0:
			found.append(channel)
	return found


static func subscribe(state: GameState, channel_id: String) -> String:
	var channel := find(state, channel_id)
	if channel.is_empty():
		return "Такого канала нет."
	channel.subscribed = not channel.subscribed
	channel.unread = 0
	return ""


static func read(state: GameState, channel_id: String) -> String:
	var channel := find(state, channel_id)
	if channel.is_empty():
		return "Такого канала нет."
	channel.unread = 0
	return ""


static func hourly(state: GameState) -> void:
	for channel in state.channels:
		var drift: float = channel.audience * state.rng.randf_range(-0.002, 0.004)
		channel.audience += Posts.round_random(state, drift)
		if state.chance(POST_CHANCE):
			_publish(state, channel, state.minutes)
	_maybe_offer(state)


static func ad_price(channel: Dictionary) -> int:
	var price := roundi(channel.audience * AD_PRICE_PER_SUBSCRIBER / 500.0) * 500
	return maxi(price, AD_MIN_PRICE)


## Насколько тема канала близка к ставкам: 1 — те же люди, 0.2 — почти мимо.
static func fit(channel: Dictionary) -> float:
	return float(Content.get_instance().posts.topics[channel.topic].fit)


## Подписчиков в час от рекламы. Накрученные каналы приводят меньше, игрок узнаёт это по факту.
static func ad_rate(state: GameState, channel: Dictionary) -> int:
	var live: float = channel.audience * (100 - channel.get("bots", 0)) / 100.0
	var total := live * fit(channel) * AD_CONVERSION * state.rng.randf_range(0.7, 1.3)
	return roundi(total / Channel.AD_HOURS)


## Реклама своего канала в чужом. price < 0 — цена из прайса канала.
static func buy_ad(state: GameState, channel_id: String, price := -1) -> String:
	var channel := find(state, channel_id)
	if channel.is_empty():
		return "Такого канала нет."
	if price < 0:
		price = ad_price(channel)
	var title := "пост в «%s»" % channel.name
	var error := Channel.run_ad(state, title, price, ad_rate(state, channel))
	if error == "":
		_advertise_player(state, channel)
	return error


## Ответ игрока на оффер админа в личке.
static func accept_offer(state: GameState, chat: Dictionary, offer: String) -> String:
	var channel := find(state, chat.get("channel_id", ""))
	if channel.is_empty():
		return "Канал партнёра пропал."
	if offer == "ad":
		return buy_ad(state, channel.id, int(chat.get("price", ad_price(channel))))
	var error := Channel.collab(state, channel.name, channel.audience, fit(channel))
	if error == "":
		_advertise_player(state, channel)
	return error


static func _maybe_offer(state: GameState) -> void:
	if not state.channel_created or not state.chance(OFFER_CHANCE):
		return
	for chat in state.chats:
		if chat.dialog in OFFER_DIALOGS:
			return
	var channel: Dictionary = state.channels[state.rng.randi_range(0, state.channels.size() - 1)]
	var chat := Messenger.stranger_chat(state, "Админ «%s»" % channel.name, channel.avatar)
	chat.channel_id = channel.id
	var audience := "%d тыс. подписчиков" % (channel.audience / 1_000)
	var collab_ready := state.real_audience() >= Channel.COLLAB_MIN_AUDIENCE
	if collab_ready and state.last_collab_day != state.day() and state.chance(50):
		var text := (
			"Привет! Я админ «%s», у нас %s. Давай взаимопиар: я тебя, ты меня. Бесплатно."
			% [channel.name, audience]
		)
		Messenger.start_dialog(state, chat, "collab_offer", text)
		return
	var full := ad_price(channel)
	chat.price = maxi(roundi(full * OFFER_DISCOUNT / 500.0) * 500, AD_MIN_PRICE)
	var offer := (
		"Привет! Продаю рекламу в «%s», у нас %s. Тебе со скидкой: %s вместо %s."
		% [channel.name, audience, Economy.format_rub(chat.price), Economy.format_rub(full)]
	)
	Messenger.start_dialog(state, chat, "ad_offer", offer)


## Рекламный пост про канал игрока в чужой ленте.
static func _advertise_player(state: GameState, channel: Dictionary) -> void:
	var templates := PackedStringArray(Content.get_instance().posts.ads)
	_publish(
		state, channel, state.minutes, state.pick(templates).format({channel = state.channel_name})
	)


static func _unique_name(state: GameState, topic: Dictionary, used: Dictionary) -> String:
	var result := ""
	for _try in 20:
		result = (
			"%s %s"
			% [
				state.pick(PackedStringArray(topic.first)),
				state.pick(PackedStringArray(topic.second))
			]
		)
		if not used.has(result):
			break
	used[result] = true
	return result


static func _publish(state: GameState, channel: Dictionary, minute: int, text := "") -> void:
	var topic: Dictionary = Content.get_instance().posts.topics[channel.topic]
	if text == "":
		text = Posts.fill(state, state.pick(PackedStringArray(topic.posts)))
	var views := int(channel.audience * state.rng.randf_range(0.15, 0.6))
	var post := {
		minute = minute,
		text = text,
		views = views,
		reactions = {},
		comments = state.rng.randi_range(0, views / 200),
	}
	Posts.spread(state, post.reactions, REACTIONS, int(views * state.rng.randf_range(0.01, 0.05)))
	channel.posts.append(post)
	if channel.subscribed:
		channel.unread += 1
	if channel.posts.size() > MAX_POSTS:
		channel.posts = channel.posts.slice(channel.posts.size() - MAX_POSTS)
