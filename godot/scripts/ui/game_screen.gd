class_name GameScreen
extends VBoxContainer
## Игровой экран: сверху показатели, ниже карта города с панелью места и лентой событий.
## Телефон достаётся по Tab или кнопке в углу. В квартире вместо карты — вид от первого лица.

const TOAST_SECONDS := 3.5
const MARGIN := 16
const PHONE_BUTTON_HEIGHT := 52
const HOME_MODEL := "res://assets/interiors/home.glb"
const HOME_LIGHTMAP := "res://assets/interiors/home_lightmap.png"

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
	_select(Game.state.location)
	Game.running = true


func _exit_tree() -> void:
	Game.running = false


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_TAB:
		_set_phone(not _phone.visible)
		get_viewport().set_input_as_handled()


func _set_phone(open: bool) -> void:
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


func _enter_home() -> void:
	var away := Game.state.location != GameState.HOME
	if away and not Game.act({type = "travel", building_id = GameState.HOME}):
		return
	_set_phone(false)
	_interior = InteriorView.new(HOME_MODEL, HOME_LIGHTMAP)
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


func _show_toast(message: String) -> void:
	_toast_id += 1
	var id := _toast_id
	_toast_text.text = message
	_toast.visible = true
	_toast.reset_size()
	await get_tree().create_timer(TOAST_SECONDS).timeout
	if id == _toast_id:
		_toast.visible = false
