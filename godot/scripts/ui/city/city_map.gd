class_name CityMap
extends Control
## Карта города поверх живого 3D-города (CityView): подписи районов и зданий, управление камерой.
## Левая кнопка — тащить, правая — поворачивать, колесо — масштаб, клик — выбрать здание.

signal building_selected(id: String)

const ZOOM_STEP := 1.18
const DRAG_THRESHOLD := 5.0
const TURN_SPEED := 0.006
const TURN_STEP := PI / 4
const BUILDING_DISTANCE := 230.0
const DISTRICT_DISTANCE := 620.0
const INTRO_DISTANCE := 1150.0
## Подписи районов видны издалека, зданий — поближе (расстояние камеры, м).
const DISTRICT_LABELS_FROM := 300.0
const LABEL_LIFT := 14.0
const KIND_COLORS := {
	home = UI.GOOD, work = UI.WARNING, venue = Color("c792ea"), landmark = Color("7fb2ff")
}

var selected := ""
var _city := CityView.new()
var _state: GameState
var _hovered := ""
var _press_position := Vector2.ZERO
var _grabbed := Vector3.ZERO
var _pressed := false
var _dragging := false
var _turning := false
var _labels := Control.new()
var _hint: Label


func _ready() -> void:
	clip_contents = true
	_labels.mouse_filter = MOUSE_FILTER_IGNORE
	_labels.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_labels)
	add_child(_zoom_controls())
	visibility_changed.connect(_sync_city)
	_sync_city()
	if _state != null:
		_fly_in()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_city) and not _city.is_inside_tree():
		_city.free()


func _process(_delta: float) -> void:
	if _city.is_inside_tree():
		_city.running = not Game.paused
		if _state != null:
			_city.set_minutes(_state.minutes)
		_place_labels()


func refresh(state: GameState) -> void:
	var first := _state == null
	_state = state
	_city.set_minutes(state.minutes)
	_rebuild_labels()
	_update_markers()
	if first and is_node_ready():
		_fly_in()


func center_on(id: String) -> void:
	if _city.layout.buildings.has(id):
		var box: AABB = _city.layout.buildings[id].box
		_city.focus = box.get_center() * Vector3(1, 0, 1)
		_city.distance = maxf(BUILDING_DISTANCE, box.size.y * 2.4)


func city() -> CityView:
	return _city


## Город есть в сцене, только пока видна карта: в квартире он не тратит видеокарту.
func _sync_city() -> void:
	var shown := is_visible_in_tree()
	if shown and _city.get_parent() == null:
		add_child(_city)
		_city.camera().make_current()
	elif not shown and _city.get_parent() != null:
		remove_child(_city)


func _fly_in() -> void:
	_city.jump_to(_city.layout.center(), INTRO_DISTANCE)
	center_on(_state.location)
	_city.distance = CityView.START_DISTANCE


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		_on_mouse_button(button)
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		_on_mouse_motion(motion)


func _on_mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				_zoom_at(1 / ZOOM_STEP, event.position)
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				_zoom_at(ZOOM_STEP, event.position)
		MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
			_turning = event.pressed
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				_pressed = true
				_press_position = event.position
				_grabbed = _city.ground_point(_to_screen(event.position))
				return
			if _pressed and not _dragging:
				var id := _building_at(event.position)
				if id != "":
					building_selected.emit(id)
			_pressed = false
			_dragging = false


func _on_mouse_motion(event: InputEventMouseMotion) -> void:
	if _turning:
		_city.yaw -= event.relative.x * TURN_SPEED
		return
	if _pressed:
		if not _dragging and event.position.distance_to(_press_position) >= DRAG_THRESHOLD:
			_dragging = true
		if _dragging:
			_drag(event)
			return
	var hovered := _building_at(event.position)
	if hovered != _hovered:
		_hovered = hovered
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if hovered != "" else CURSOR_ARROW
		_update_markers()


## Сдвиг в метрах на пиксель считается у точки, за которую схватились.
func _drag(event: InputEventMouseMotion) -> void:
	var camera := _city.camera()
	var away := camera.global_position.distance_to(_grabbed)
	away = minf(away, _city.distance * 2.0)
	var meters := 2.0 * away * tan(deg_to_rad(camera.fov / 2)) / get_viewport_rect().size.y
	var forward := Vector3.FORWARD.rotated(Vector3.UP, _city.yaw)
	var right := Vector3.RIGHT.rotated(Vector3.UP, _city.yaw)
	var steep := maxf(camera.global_basis.z.y, 0.35)
	var shift := -right * event.relative.x + forward * event.relative.y / steep
	_city.focus = _city.clamp_focus(_city.focus + shift * meters)


func _building_at(point: Vector2) -> String:
	if not _city.is_inside_tree():
		return ""
	var screen := _to_screen(point)
	var camera := _city.camera()
	return _city.layout.pick(camera.project_ray_origin(screen), camera.project_ray_normal(screen))


func _to_screen(point: Vector2) -> Vector2:
	return get_global_transform() * point


func _to_local(screen: Vector2) -> Vector2:
	return get_global_transform().affine_inverse() * screen


## Приближает к точке под курсором, а не к центру экрана.
func _zoom_at(factor: float, point: Vector2) -> void:
	var target := clampf(_city.distance * factor, CityView.MIN_DISTANCE, CityView.MAX_DISTANCE)
	if factor < 1.0:
		var under := _city.ground_point(_to_screen(point))
		var share := 1.0 - target / _city.distance
		var shift := (under - _city.focus).limit_length(_city.distance)
		_city.focus = _city.clamp_focus(_city.focus + shift * share)
	_city.distance = target


func _update_markers() -> void:
	var colors: Dictionary[String, Color] = {}
	if _state != null and _city.layout.buildings.has(_state.location):
		colors[_state.location] = UI.GOOD
	if _hovered != "":
		colors[_hovered] = Color.WHITE
	if _city.layout.buildings.has(selected):
		colors[selected] = UI.ACCENT
	_city.set_markers(colors, _state.location if _state != null else "")


func _rebuild_labels() -> void:
	UI.clear(_labels)
	for district: Dictionary in _city.layout.districts:
		_add_district_label(district.name, _city.layout.district_anchor(district))
	var hills: Array = _city.layout.hills.anchor
	_add_district_label(_city.layout.hills.name, Vector3(hills[0], hills[1], hills[2]))
	for building in Content.get_instance().buildings:
		if _city.layout.buildings.has(building.id):
			_labels.add_child(_building_label(building))
	if _city.is_inside_tree():
		_place_labels()


func _add_district_label(title: String, at: Vector3) -> void:
	var label := Button.new()
	label.text = title.to_upper()
	# Тёмная подложка: без неё название теряется среди ночных огней.
	for state_name in ["normal", "hover", "pressed"]:
		label.add_theme_stylebox_override(state_name, UI.box(Color(UI.BG, 0.6), 8, 6))
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_hover_color", UI.ACCENT)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.65))
	label.pressed.connect(_show_district.bind(at))
	label.set_meta("anchor", at + Vector3.UP * 30.0)
	label.set_meta("district", true)
	_labels.add_child(label)


func _show_district(at: Vector3) -> void:
	_city.focus = _city.clamp_focus(at * Vector3(1, 0, 1))
	_city.distance = DISTRICT_DISTANCE


func _building_label(building: Dictionary) -> Button:
	var here: bool = _state != null and building.id == _state.location
	var color: Color = KIND_COLORS.get(building.kind, UI.TEXT)
	var label := Button.new()
	label.text = "%s %s%s" % [building.icon, building.name, "  · ты здесь" if here else ""]
	label.add_theme_font_size_override("font_size", 14)
	var style := UI.box(Color(UI.BG, 0.85), 14, 6)
	style.border_color = UI.ACCENT if building.id == selected else color
	style.set_border_width_all(2)
	for state_name in ["normal", "hover", "pressed"]:
		label.add_theme_stylebox_override(state_name, style)
	label.add_theme_color_override("font_hover_color", UI.ACCENT)
	label.pressed.connect(building_selected.emit.bind(building.id))
	var box: AABB = _city.layout.buildings[building.id].box
	var top := Vector3(box.get_center().x, box.end.y + LABEL_LIFT, box.get_center().z)
	label.set_meta("anchor", top)
	return label


func _place_labels() -> void:
	var camera := _city.camera()
	for label: Button in _labels.get_children():
		var anchor: Vector3 = label.get_meta("anchor")
		var is_district := label.has_meta("district")
		var in_front := not camera.is_position_behind(anchor)
		label.visible = in_front and (not is_district or _city.distance > DISTRICT_LABELS_FROM)
		if not label.visible:
			continue
		label.size = label.get_combined_minimum_size()
		var align := Vector2(0.5, 0.5) if is_district else Vector2(0.5, 1.0)
		var at := _to_local(camera.unproject_position(anchor))
		label.position = (at - label.size * align).round()


func _zoom_controls() -> VBoxContainer:
	var controls := VBoxContainer.new()
	for item: Array in [
		["+", "Приблизить", _zoom_at_center.bind(1 / ZOOM_STEP / ZOOM_STEP)],
		["−", "Отдалить", _zoom_at_center.bind(ZOOM_STEP * ZOOM_STEP)],
		["⟲", "Повернуть (или правая кнопка мыши)", func() -> void: _city.yaw += TURN_STEP],
		["◎", "Показать героя", func() -> void: center_on(_state.location)],
	]:
		var button := UI.button(item[0], item[2])
		button.tooltip_text = item[1]
		button.custom_minimum_size = Vector2(40, 40)
		controls.add_child(button)
	controls.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT, PRESET_MODE_MINSIZE, 16)
	return controls


func _zoom_at_center(factor: float) -> void:
	_zoom_at(factor, size / 2)
