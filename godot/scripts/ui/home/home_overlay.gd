class_name HomeOverlay
extends CanvasLayer
## Интерфейс поверх квартиры: прицел, подсказка к предмету, пауза и ноутбук.

signal exit_requested

const PROMPTS := {
	laptop = ["Открыть ноутбук", "канал в «Голубе»"],
	door = ["Выйти на улицу", "к карте города"],
}

var _view: InteriorView
var _root := Control.new()
var _crosshair := Panel.new()
var _prompt := PanelContainer.new()
var _prompt_text := UI.tag("", 17)
var _pause := CenterContainer.new()
var _laptop := PanelContainer.new()
var _laptop_body := VBoxContainer.new()
var _laptop_open := false
var _phone_open := false


func _init(view: InteriorView) -> void:
	_view = view


func _exit_tree() -> void:
	Game.paused = false


func set_phone_open(open: bool) -> void:
	_phone_open = open
	if is_node_ready():
		_update()


func _ready() -> void:
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = get_window().theme
	add_child(_root)

	var dot := UI.box(Color(1, 1, 1, 0.85), 4, 0)
	_crosshair.add_theme_stylebox_override("panel", dot)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_crosshair.offset_left = -4
	_crosshair.offset_top = -4
	_crosshair.offset_right = 4
	_crosshair.offset_bottom = 4
	_root.add_child(_crosshair)

	_prompt.add_theme_stylebox_override("panel", UI.box(Color(UI.BG, 0.85), 10, 12))
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.add_child(_prompt_text)
	_root.add_child(_prompt)
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.offset_bottom = -120

	_pause.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause.add_child(_pause_menu())
	_root.add_child(_pause)

	_laptop.custom_minimum_size.x = 420
	_laptop.position = Vector2(16, 16)
	_laptop_body.add_theme_constant_override("separation", 10)
	_laptop.add_child(_laptop_body)
	_root.add_child(_laptop)

	_view.capture_changed.connect(_on_capture_changed)
	_view.target_changed.connect(_update.unbind(1))
	_view.interacted.connect(_on_interacted)
	Game.state_changed.connect(_update.unbind(1))
	Game.paused_changed.connect(_on_paused_changed)
	_update()


## Паузу можно снять и кнопкой в Hud: тогда меню паузы закрывается, управление возвращается.
func _on_paused_changed(paused: bool) -> void:
	if not paused and _pause.visible:
		_view.capture()


func _update() -> void:
	var captured := _view.is_captured()
	_crosshair.visible = captured
	var prompt := _prompt_for(_view.target)
	_prompt.visible = captured and not prompt.is_empty()
	if _prompt.visible:
		_prompt_text.text = "[E]  %s  ·  %s" % prompt
		_prompt.reset_size()
	_pause.visible = not captured and not _laptop_open and not _phone_open
	Game.paused = _pause.visible
	_laptop.visible = _laptop_open
	if _laptop_open:
		UI.clear(_laptop_body)
		var header := HBoxContainer.new()
		var title := UI.label("💻 Ноутбук: канал в «Голубе»", 20)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(title)
		var close := UI.button("×", _view.capture)
		close.flat = true
		close.add_theme_font_size_override("font_size", 24)
		header.add_child(close)
		_laptop_body.add_child(header)
		ChannelControls.add_to(_laptop_body, Game.state)
		_laptop.reset_size()


static func _prompt_for(id: String) -> Array:
	var state := Game.state
	match id:
		"bed":
			if state.energy > Actions.SLEEP_MAX_ENERGY:
				return ["Кровать", "спать не хочется"]
			return ["Лечь спать", "≈%d ч, бодрость до 100" % Actions.sleep_hours(state)]
		"fridge":
			if state.groceries == 0:
				return ["Холодильник", "пусто: закажи продукты в «Доставке еды» (Tab)"]
			return ["Поесть", "сытость +%d, порций: %d" % [Actions.MEAL_SATIETY, state.groceries]]
	return PROMPTS.get(id, [])


func _on_capture_changed(captured: bool) -> void:
	if captured:
		_laptop_open = false
	_update()


func _on_interacted(id: String) -> void:
	match id:
		"bed":
			Game.act({type = "sleep"})
		"fridge":
			Game.act({type = "eat"})
		"laptop":
			_laptop_open = true
			_view.release()
			_update()
		"door":
			exit_requested.emit()


func _pause_menu() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 440
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	column.add_child(UI.label("🏠 Хрущёвка на Окраине", 24, UI.ACCENT))
	for line in [
		"WASD — ходить, Shift — бегом",
		"Мышь — осмотреться",
		"E — действие с предметом в прицеле",
		"Tab — телефон, Esc — пауза",
	]:
		column.add_child(UI.label(line, 15, UI.MUTED))
	var look := UI.button("Осмотреться", _view.capture)
	look.custom_minimum_size.y = 44
	column.add_child(look)
	column.add_child(UI.button("Выйти на улицу", exit_requested.emit))
	return panel
