class_name Posts
extends RefCounted
## Посты своего канала: черновики из шаблонов, публикация, живые просмотры, реакции и комментарии.
## Пост — {id, minute, kind, text, views, share, reactions: {эмодзи: число},
## comments: [{minute, name, text, good}]}. share — сколько процентов живых подписчиков его увидят.

const KINDS: PackedStringArray = ["honest", "fake", "meme"]
const MAX_TEXT := 600
const ACTIVE_MINUTES := 48 * 60
const VIEW_SPEED := 0.35
const REACTION_RATE := {honest = 0.06, fake = 0.1, meme = 0.12}
const COMMENT_RATE := 0.006
const MAX_COMMENTS := 40
const MAX_POSTS := 60


## Черновики берут свой генератор: перебор текстов в редакторе не должен сдвигать
## сохраняемый state.rng и менять исходы действий.
static var _draft_rng := RandomNumberGenerator.new()


static func draft(kind: String) -> String:
	var templates := PackedStringArray(Content.get_instance().posts.drafts[kind])
	return fill(_draft_rng, _pick(_draft_rng, templates))


## Подставляет в шаблон вымышленные команды, коэффициенты, суммы, монеты и районы.
static func fill(rng: RandomNumberGenerator, template: String) -> String:
	var data: Dictionary = Content.get_instance().posts
	var teams := PackedStringArray(data.teams)
	var home := _pick(rng, teams)
	var away := home
	while away == home:
		away = _pick(rng, teams)
	return (
		template
		. format(
			{
				home = home,
				away = away,
				odds = "%.2f" % rng.randf_range(1.6, 7.5),
				amount = Economy.format_rub(rng.randi_range(20, 400) * 1_000),
				percent = rng.randi_range(12, 340),
				coin = _pick(rng, PackedStringArray(data.coins)),
				district = _pick(rng, PackedStringArray(data.districts)),
			}
		)
	)


static func _pick(rng: RandomNumberGenerator, items: PackedStringArray) -> String:
	return items[rng.randi_range(0, items.size() - 1)]


static func publish(state: GameState, kind: String, text: String) -> String:
	if kind not in KINDS:
		return "Такого типа поста нет."
	var body := text.strip_edges()
	if body == "":
		return "Пост пустой."
	if body.length() > MAX_TEXT:
		return "Слишком длинно: максимум %d символов." % MAX_TEXT
	var error := Channel.post(state, kind)
	if error != "":
		return error
	(
		state
		. posts
		. append(
			{
				id = state.next_message_id,
				minute = state.minutes,
				kind = kind,
				text = body,
				views = 0,
				share = state.rng.randi_range(50, 90),
				reactions = {},
				comments = [],
			}
		)
	)
	state.next_message_id += 1
	if state.posts.size() > MAX_POSTS:
		state.posts = state.posts.slice(state.posts.size() - MAX_POSTS)
	return ""


static func find(state: GameState, post_id: int) -> Dictionary:
	for post in state.posts:
		if post.id == post_id:
			return post
	return {}


## Каждый час свежие посты набирают просмотры, а с ними реакции и комментарии.
static func hourly(state: GameState) -> void:
	for post in state.posts:
		if state.minutes - post.minute > ACTIVE_MINUTES:
			continue
		var target: int = state.real_audience() * post.share / 100 + state.bots / 20
		var fresh := maxi(state.round_random((target - post.views) * VIEW_SPEED), 0)
		if fresh == 0:
			continue
		post.views += fresh
		var mood := _mood(state, post.kind)
		var reacted := state.round_random(fresh * REACTION_RATE[post.kind])
		var good := state.round_random(reacted * mood)
		var pool: Dictionary = Content.get_instance().posts.reactions[post.kind]
		spread(state, post.reactions, PackedStringArray(pool.good), good)
		spread(state, post.reactions, PackedStringArray(pool.bad), reacted - good)
		_add_comments(state, post, state.round_random(fresh * COMMENT_RATE), mood)


## Раскидывает count реакций по эмодзи со случайными весами.
static func spread(
	state: GameState, reactions: Dictionary, emojis: PackedStringArray, count: int
) -> void:
	if count <= 0 or emojis.is_empty():
		return
	var weights: Array[float] = []
	var total := 0.0
	for _emoji in emojis:
		var weight := state.rng.randf_range(0.2, 1.0)
		weights.append(weight)
		total += weight
	var left := count
	for index in emojis.size():
		var part := left if index == emojis.size() - 1 else int(count * weights[index] / total)
		part = mini(part, left)
		if part > 0:
			reactions[emojis[index]] = int(reactions.get(emojis[index], 0)) + part
		left -= part


## Доля добрых реакций: фейки со временем раскусывают, честным верят по доверию.
static func _mood(state: GameState, kind: String) -> float:
	match kind:
		"honest":
			return clampf(0.55 + state.reputation / 250.0, 0.3, 0.95)
		"fake":
			return clampf(0.85 - state.fake_posts * 0.08 - state.heat / 200.0, 0.2, 0.95)
	return 0.85


static func _add_comments(state: GameState, post: Dictionary, count: int, mood: float) -> void:
	var data: Dictionary = Content.get_instance().posts
	var pool: Dictionary = data.comments[post.kind]
	var added: Array[Dictionary] = []
	for _i in mini(count, MAX_COMMENTS - post.comments.size()):
		var good := state.rng.randf() < mood
		var minute := maxi(state.minutes - state.rng.randi_range(0, 59), post.minute)
		var comment := {
			minute = minute,
			name = state.pick(PackedStringArray(data.commenters)),
			text = state.pick(PackedStringArray(pool.good if good else pool.bad)),
			good = good,
		}
		added.append(comment)
	added.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.minute < b.minute)
	post.comments.append_array(added)
