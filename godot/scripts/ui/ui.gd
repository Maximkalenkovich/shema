class_name UI
extends RefCounted
## Общие цвета, тема и конструкторы элементов интерфейса.

const BG := Color("12141a")
const PANEL := Color("1c1f28")
const PANEL_LIGHT := Color("282c38")
const ACCENT := Color("f5c542")
const TEXT := Color("e9e9ef")
const MUTED := Color("8e93a4")
const GOOD := Color("5fd38d")
const BAD := Color("ff6b6b")
const WARNING := Color("ffb347")
const SLOT_NAMES := {morning = "Утро", day = "День", evening = "Вечер", night = "Ночь"}
const EVENT_COLORS := {info = TEXT, good = GOOD, bad = BAD, warning = WARNING}


## «День 3, 14:05» для ленты событий и чатов.
static func stamp(minute: int) -> String:
	var in_day := minute % GameState.MINUTES_PER_DAY
	return "День %d, %02d:%02d" % [minute / GameState.MINUTES_PER_DAY + 1, in_day / 60, in_day % 60]


static func build_theme() -> Theme:
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = ["Segoe UI", "Roboto", "Noto Sans", "Arial"]
	theme.default_font = font
	theme.default_font_size = 17
	theme.set_color("font_color", "Label", TEXT)
	theme.set_stylebox("panel", "PanelContainer", box(PANEL, 12, 16))
	theme.set_stylebox("normal", "Button", box(PANEL_LIGHT, 8, 10))
	theme.set_stylebox("hover", "Button", box(PANEL_LIGHT.lightened(0.12), 8, 10))
	theme.set_stylebox("pressed", "Button", box(ACCENT.darkened(0.45), 8, 10))
	theme.set_stylebox("disabled", "Button", box(PANEL_LIGHT.darkened(0.35), 8, 10))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_disabled_color", "Button", MUTED)
	theme.set_stylebox("panel", "TabContainer", box(PANEL, 0, 12))
	theme.set_stylebox("tab_selected", "TabContainer", box(PANEL_LIGHT, 6, 8))
	theme.set_stylebox("tab_unselected", "TabContainer", box(PANEL, 6, 8))
	theme.set_stylebox("tab_hovered", "TabContainer", box(PANEL_LIGHT.lightened(0.08), 6, 8))
	theme.set_stylebox("tooltip", "TooltipPanel", box(PANEL_LIGHT, 6, 8))
	return theme


static func box(color: Color, radius := 8, padding := 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(padding)
	return style


static func label(text: String, size := 0, color := TEXT) -> Label:
	var node := Label.new()
	node.text = text
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if size > 0:
		node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", color)
	return node


## Подпись в одну строку: в HBoxContainer подпись с переносом сжимается до нуля.
static func tag(text: String, size := 0, color := TEXT) -> Label:
	var node := label(text, size, color)
	node.autowrap_mode = TextServer.AUTOWRAP_OFF
	return node


static func button(text: String, on_pressed: Callable, enabled := true) -> Button:
	var node := Button.new()
	node.text = text
	node.disabled = not enabled
	node.pressed.connect(on_pressed)
	return node


## Кнопка игрового действия с подсказкой о последствиях под ней.
static func action(
	title: String, hint: String, game_action: Dictionary, enabled := true, danger := false
) -> VBoxContainer:
	return choice(title, hint, func() -> void: Game.act(game_action), enabled, danger)


## Широкая кнопка с подсказкой под ней.
static func choice(
	title: String, hint: String, on_pressed: Callable, enabled := true, danger := false
) -> VBoxContainer:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var node := button(title, on_pressed, enabled)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if danger:
		node.add_theme_color_override("font_color", WARNING)
		node.add_theme_color_override("font_hover_color", WARNING.lightened(0.3))
	row.add_child(node)
	if hint != "":
		row.add_child(label(hint, 13, MUTED))
	return row


static func card(color := PANEL_LIGHT) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", box(color, 8, 10))
	return node


static func rows(pairs: Array) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	for pair: Array in pairs:
		grid.add_child(tag(pair[0], 0, MUTED))
		var value := tag(str(pair[1]))
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(value)
	return grid


static func clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
