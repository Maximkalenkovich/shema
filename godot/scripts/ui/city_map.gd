class_name CityMap
extends Control
## Карта города: перетаскивание мышью, масштаб колесом, клик по зданию.
## Картинку и контуры зданий генерирует tools/blender/city.py.

signal building_selected(id: String)

const IMAGE := preload("res://assets/city/city.jpg")
const HOTSPOTS_PATH := "res://assets/city/hotspots.json"
const MAX_SCALE := 1.6
const START_ZOOM := 1.2
const ZOOM_STEP := 1.2
const DRAG_THRESHOLD := 5.0
## Место под панель здания слева: герой не должен прятаться под ней.
const PANEL_WIDTH := 400.0
const SLOT_TINTS := {
	morning = Color(1.0, 0.85, 0.7, 0.08),
	day = Color(0, 0, 0, 0),
	evening = Color(1.0, 0.45, 0.15, 0.16),
	night = Color(0.04, 0.07, 0.25, 0.45),
}
const KIND_COLORS := {
	home = UI.GOOD, work = UI.WARNING, venue = Color("c792ea"), landmark = Color("7fb2ff")
}

var selected := ""
var _world_size := Vector2(IMAGE.get_size())
var _polygons := {}
var _anchors := {}
var _districts := {}
var _view_scale := 1.0
var _offset := Vector2.ZERO
var _has_view := false
var _state: GameState
var _hovered := ""
var _press_position := Vector2.ZERO
var _press_offset := Vector2.ZERO
var _pressed := false
var _dragging := false
var _labels := Control.new()


func _ready() -> void:
	clip_contents = true
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(HOTSPOTS_PATH))
	_world_size = Vector2(layout.width, layout.height)
	for id: String in layout.buildings:
		var points := PackedVector2Array()
		for point: Array in layout.buildings[id].polygon:
			points.append(Vector2(point[0], point[1]))
		_polygons[id] = points
		var anchor: Array = layout.buildings[id].anchor
		_anchors[id] = Vector2(anchor[0], anchor[1])
	for id: String in layout.districts:
		var district: Dictionary = layout.districts[id]
		_districts[district.name] = Vector2(district.anchor[0], district.anchor[1])
	_labels.mouse_filter = MOUSE_FILTER_IGNORE
	_labels.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_labels)
	add_child(_zoom_controls())
	resized.connect(_on_resized)


func refresh(state: GameState) -> void:
	_state = state
	_rebuild_labels()
	queue_redraw()


func center_on(id: String) -> void:
	var target: Vector2 = _anchors.get(id, _world_size / 2)
	var shift := PANEL_WIDTH / 2 if size.x > PANEL_WIDTH * 2 else 0.0
	_offset = size / 2 + Vector2(shift, 0) - target * _view_scale
	_apply_view()


func _draw() -> void:
	draw_set_transform(_offset, 0, Vector2.ONE * _view_scale)
	draw_texture(IMAGE, Vector2.ZERO)
	if _state != null:
		draw_rect(
			Rect2(Vector2.ZERO, _world_size), SLOT_TINTS.get(_state.slot(), Color.TRANSPARENT)
		)
	for id: String in _polygons:
		var color := Color.TRANSPARENT
		if id == selected:
			color = UI.ACCENT
		elif id == _hovered:
			color = Color.WHITE
		elif _state != null and id == _state.location:
			color = UI.GOOD
		if color.a == 0:
			continue
		var points: PackedVector2Array = _polygons[id]
		draw_colored_polygon(points, Color(color, 0.22))
		var outline := points.duplicate()
		outline.append(points[0])
		draw_polyline(outline, color, 3.0 / _view_scale, true)
	draw_set_transform(Vector2.ZERO)


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		_on_mouse_button(button)
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		_on_mouse_motion(motion)


func _on_mouse_button(event: InputEventMouseButton) -> void:
	if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom_at(ZOOM_STEP, event.position)
	elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom_at(1 / ZOOM_STEP, event.position)
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed = true
			_press_position = event.position
			_press_offset = _offset
		else:
			if _pressed and not _dragging:
				var id := _building_at(event.position)
				if id != "":
					building_selected.emit(id)
			_pressed = false
			_dragging = false


func _on_mouse_motion(event: InputEventMouseMotion) -> void:
	if _pressed:
		var delta := event.position - _press_position
		if not _dragging and delta.length() >= DRAG_THRESHOLD:
			_dragging = true
		if _dragging:
			_offset = _press_offset + delta
			_apply_view()
			return
	var hovered := _building_at(event.position)
	if hovered != _hovered:
		_hovered = hovered
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if hovered != "" else CURSOR_ARROW
		queue_redraw()


func _building_at(screen_position: Vector2) -> String:
	var point := (screen_position - _offset) / _view_scale
	for id: String in _polygons:
		if Geometry2D.is_point_in_polygon(point, _polygons[id]):
			return id
	return ""


func _on_resized() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	if _has_view:
		_apply_view()
		return
	_has_view = true
	_view_scale = _min_scale() * START_ZOOM
	center_on(_state.location if _state != null else GameState.HOME)


func _min_scale() -> float:
	return maxf(size.x / _world_size.x, size.y / _world_size.y)


func _zoom_at(factor: float, point: Vector2) -> void:
	var new_scale := clampf(_view_scale * factor, _min_scale(), MAX_SCALE)
	_offset = point - (point - _offset) * (new_scale / _view_scale)
	_view_scale = new_scale
	_apply_view()


func _apply_view() -> void:
	_view_scale = clampf(_view_scale, _min_scale(), MAX_SCALE)
	var content := _world_size * _view_scale
	_offset = Vector2(
		_clamp_axis(_offset.x, content.x, size.x), _clamp_axis(_offset.y, content.y, size.y)
	)
	_place_labels()
	queue_redraw()


static func _clamp_axis(offset: float, content: float, frame: float) -> float:
	if content <= frame:
		return (frame - content) / 2
	return clampf(offset, frame - content, 0)


func _rebuild_labels() -> void:
	UI.clear(_labels)
	for district: String in _districts:
		var label := UI.tag(district.to_upper(), 15, Color(1, 1, 1, 0.75))
		label.add_theme_constant_override("outline_size", 6)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		label.set_meta("anchor", _districts[district])
		label.set_meta("align", Vector2(0.5, 0.5))
		_labels.add_child(label)
	for building in Content.get_instance().buildings:
		if _anchors.has(building.id):
			_labels.add_child(_building_label(building))
	_place_labels()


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
	label.set_meta("anchor", _anchors[building.id])
	label.set_meta("align", Vector2(0.5, 1.0))
	return label


func _place_labels() -> void:
	for label: Control in _labels.get_children():
		label.size = label.get_combined_minimum_size()
		var anchor: Vector2 = label.get_meta("anchor")
		var align: Vector2 = label.get_meta("align")
		label.position = (_offset + anchor * _view_scale - label.size * align).round()


func _zoom_controls() -> VBoxContainer:
	var controls := VBoxContainer.new()
	for item: Array in [
		["+", "Приблизить", _zoom_at_center.bind(ZOOM_STEP)],
		["−", "Отдалить", _zoom_at_center.bind(1 / ZOOM_STEP)],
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
