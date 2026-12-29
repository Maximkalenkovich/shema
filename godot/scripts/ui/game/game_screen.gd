class_name GameScreen
extends VBoxContainer
## Игровой экран: сверху показатели, ниже карта города с панелью места и лентой событий.
## Телефон достаётся по Tab или кнопке в углу. В квартире вместо карты — 3D-вид с героем.

const TOAST_SECONDS := 3.5
const FADE_SECONDS := 0.8
const FADE_HOLD_SECONDS := 1.6
## Над квартирой от первого лица и всеми панелями.
const FADE_LAYER := 10
const GUEST_SECONDS := 2.5
const CUT_SECONDS := 0.5
const CUT_HOLD_SECONDS := 0.3
const MARGIN := 16
const PHONE_BUTTON_HEIGHT := 52
const HOME_MODEL := "res://assets/interiors/home.glb"
const HOME_LIGHTMAP := "res://assets/interiors/home_lightmap.png"
const LOADING_TEXT := "Поднимаемся на пятый этаж…"

## Квартира остаётся в памяти до конца игры: повторный вход без загрузки.
static var _home_cache: Dictionary[String, Resource] = {}

var _hud := Hud.new()
var _map := CityMap.new()
var _panel := LocationPanel.new()
var _feed := EventFeed.new()
var _phone := Phone.new()
var _phone_button: Button
var _toast := PanelContainer.new()
var _toast_text := UI.tag("", 16, UI.TEXT)
var _toast_id := 0
var _interior: InteriorView
var _overlay: HomeOverlay
var _cinematic := false
var _entering := false


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 0)
	add_child(_hud)
	var area := Control.new()
	area.size_flags_vertical = SIZE_EXPAND_FILL
	area.clip_contents = true
	area.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(area)

	_map.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_map.building_selected.connect(_select)
	area.add_child(_map)

	_panel.closed.connect(_select.bind(""))
	_panel.enter_home.connect(_enter_home)
	area.add_child(_panel)
	_panel.position = Vector2(MARGIN, MARGIN)

	area.add_child(_feed)
	_feed.grow_vertical = GROW_DIRECTION_BEGIN

	_phone.visible = false
	_phone.closed.connect(_set_phone.bind(false))
	area.add_child(_phone)
	_phone.set_anchors_preset(PRESET_RIGHT_WIDE)
	_phone.offset_left = -MARGIN - Phone.WIDTH
	_phone.offset_right = -MARGIN
	_phone.offset_top = MARGIN
	_phone.offset_bottom = -MARGIN * 2 - PHONE_BUTTON_HEIGHT

	_phone_button = UI.button("", func() -> void: _set_phone(not _phone.visible))
	_phone_button.custom_minimum_size = Vector2(240, PHONE_BUTTON_HEIGHT)
	_phone_button.add_theme_font_size_override("font_size", 18)
	area.add_child(_phone_button)
	_phone_button.grow_horizontal = GROW_DIRECTION_BEGIN
	_phone_button.grow_vertical = GROW_DIRECTION_BEGIN
	_phone_button.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT, PRESET_MODE_MINSIZE, MARGIN)

	_toast.add_theme_stylebox_override("panel", UI.box(UI.BAD.darkened(0.55), 10, 14))
	_toast.mouse_filter = MOUSE_FILTER_IGNORE
	_toast.add_child(_toast_text)
	_toast.visible = false
	area.add_child(_toast)
	_toast.set_anchors_preset(PRESET_CENTER_TOP)
	_toast.grow_horizontal = GROW_DIRECTION_BOTH
	_toast.offset_top = MARGIN

	Game.state_changed.connect(_refresh)
	Game.action_failed.connect(_show_toast)
	Game.faded.connect(_play_fade)
	Game.guest_arrived.connect(_meet_guest)
	_select(Game.state.location)
	Game.running = true
	_request_home()


func _exit_tree() -> void:
	Game.running = false


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_TAB:
		_set_phone(not _phone.visible)
	elif key.keycode == Game.CHEAT_KEY:
		Game.cheat_money()
	else:
		return
	get_viewport().set_input_as_handled()


func _set_phone(open: bool) -> void:
	if open and _cinematic:
		return
	_phone.visible = open
	_update_phone_button(Game.state)
	if _interior == null:
		return
	_overlay.set_phone_open(open)
	if open:
		_interior.release()
	else:
		_interior.capture()


func _update_phone_button(state: GameState) -> void:
	if _phone.visible:
		_phone_button.text = "Убрать телефон  ·  Tab"
		return
	var unread := Messenger.unread_count(state)
	var badge := "  (%d)" % unread if unread > 0 else ""
	_phone_button.text = "📱 Телефон%s  ·  Tab" % badge


func _select(id: String) -> void:
	_panel.building_id = id
	_map.selected = id
	_refresh(Game.state)


func _refresh(state: GameState) -> void:
	_hud.refresh(state)
	_map.refresh(state)
	_panel.refresh(state)
	_panel.visible = _panel.visible and _interior == null
	_feed.refresh(state)
	_phone.refresh(state)
	_update_phone_button(state)


func _home_files() -> Array[String]:
	var body: String = Appearance.look(Game.state.appearance).model
	return [HOME_MODEL, HOME_LIGHTMAP, InteriorView.MOTIONS, body]


## Квартира грузится в фоне, пока игрок смотрит на карту города.
func _request_home() -> void:
	for path in _home_files():
		if not _home_cache.has(path):
			ResourceLoader.load_threaded_request(path)


func _home_loaded() -> bool:
	for path in _home_files():
		if _home_cache.has(path):
			continue
		match ResourceLoader.load_threaded_get_status(path):
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				return false
			ResourceLoader.THREAD_LOAD_LOADED:
				_home_cache[path] = ResourceLoader.load_threaded_get(path)
	return true


## Если загрузка ещё идёт, вместо зависшего окна виден экран ожидания.
func _wait_home() -> void:
	if _home_loaded():
		return
	var layer := CanvasLayer.new()
	layer.layer = FADE_LAYER
	add_child(layer)
	var curtain := ColorRect.new()
	curtain.color = Color.BLACK
	layer.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var text := UI.label(LOADING_TEXT, 28)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	curtain.add_child(text)
	text.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	while not _home_loaded():
		await get_tree().process_frame
	layer.queue_free()


func _enter_home() -> void:
	if _entering or _interior != null:
		return
	var away := Game.state.location != GameState.HOME
	if away and not Game.act({type = "travel", building_id = GameState.HOME}):
		return
	_set_phone(false)
	_entering = true
	await _wait_home()
	_entering = false
	var hero := Appearance.look(Game.state.appearance)
	_interior = InteriorView.new(HOME_MODEL, HOME_LIGHTMAP, hero)
	_overlay = HomeOverlay.new(_interior)
	_overlay.exit_requested.connect(_exit_home)
	add_child(_interior)
	add_child(_overlay)
	_map.visible = false
	_panel.visible = false


func _exit_home() -> void:
	_interior.queue_free()
	_overlay.queue_free()
	_interior = null
	_overlay = null
	_map.visible = true
	_refresh(Game.state)


## Если есть модели свидания и герой в квартире, гостья сначала стоит у двери, потом
## стадии DateScene от первого лица, иначе сразу затемнение.
## Всё лишнее убирается, пока экран чёрный.
func _meet_guest(companion_id: String) -> void:
	var cast := DateScene.cast_for(companion_id, Game.state.appearance)
	if _interior == null or cast.is_empty():
		_play_fade(Escort.FADE_TEXT)
		return
	_set_phone(false)
	var interior := _interior
	var guest := interior.show_guest(cast)
	await get_tree().create_timer(GUEST_SECONDS).timeout
	var leave := func() -> void:
		if is_instance_valid(guest):
			guest.queue_free()
	if not is_instance_valid(interior):
		_play_fade(Escort.FADE_TEXT, leave)
		return
	_set_cinematic(true)
	var date := interior.start_date(cast)
	for stage in DateScene.STAGES:
		var begin := func() -> void: date.play(stage)
		if is_instance_valid(guest):
			var standing := guest
			guest = null
			begin = func() -> void:
				if is_instance_valid(standing):
					standing.queue_free()
				date.play(stage)
		_play_fade("", begin, CUT_HOLD_SECONDS, CUT_SECONDS)
		await date.stage_finished
	var finish := func() -> void:
		interior.end_date(date)
		_set_cinematic(false)
	_play_fade(Escort.FADE_TEXT, finish)


func _set_cinematic(on: bool) -> void:
	_cinematic = on
	if _overlay != null:
		_overlay.visible = not on


func _play_fade(
	caption: String,
	on_dark := Callable(),
	hold := FADE_HOLD_SECONDS,
	seconds := FADE_SECONDS,
) -> void:
	var layer := CanvasLayer.new()
	layer.layer = FADE_LAYER
	add_child(layer)
	var curtain := ColorRect.new()
	curtain.color = Color.BLACK
	curtain.modulate.a = 0.0
	layer.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var text := UI.label(caption, 28)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	curtain.add_child(text)
	text.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var tween := create_tween()
	tween.tween_property(curtain, "modulate:a", 1.0, seconds)
	if on_dark.is_valid():
		tween.tween_callback(on_dark)
	tween.tween_interval(hold)
	tween.tween_property(curtain, "modulate:a", 0.0, seconds)
	tween.tween_callback(layer.queue_free)
	await tween.finished


func _show_toast(message: String) -> void:
	_toast_id += 1
	var id := _toast_id
	_toast_text.text = message
	_toast.visible = true
	_toast.reset_size()
	await get_tree().create_timer(TOAST_SECONDS).timeout
	if id == _toast_id:
		_toast.visible = false
