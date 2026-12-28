class_name Hud
extends PanelContainer
## Верхняя полоса: время, пауза и главные показатели героя.

## [поле, значок, подсказка].
const STATS := [
	["money", "💰", "Деньги на карте"],
	["reputation", "⭐", "Доверие аудитории"],
	["audience", "👥", "Подписчики канала"],
	["heat", "🔥", "Жар: внимание полиции"],
	["health", "❤", "Здоровье. Ноль — больница"],
	["satiety", "🍔", "Сытость: ешь дома или в заведениях"],
	["energy", "⚡", "Бодрость: спи дома"],
	["status", "💎", "Понты"],
]

var _clock := UI.tag("", 18, UI.ACCENT)
var _pause: Button
var _values := {}
var _icons := {}


func _ready() -> void:
	add_theme_stylebox_override("panel", UI.box(UI.PANEL, 0, 10))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	add_child(row)
	row.add_child(_clock)
	_pause = UI.button("⏸", func() -> void: Game.paused = not Game.paused)
	_pause.tooltip_text = "Пауза"
	row.add_child(_pause)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(spacer)
	for stat: Array in STATS:
		var value := UI.tag("", 17)
		value.tooltip_text = stat[2]
		value.mouse_filter = MOUSE_FILTER_PASS
		row.add_child(value)
		_values[stat[0]] = value
		_icons[stat[0]] = stat[1]
	Game.clock_ticked.connect(refresh)
	Game.paused_changed.connect(func(_paused: bool) -> void: refresh(Game.state))


func refresh(state: GameState) -> void:
	var paused := " · пауза" if Game.paused else ""
	_clock.text = (
		"%s · День %d · %s · %s%s"
		% [
			state.appearance.name,
			state.day(),
			state.clock_text(),
			UI.SLOT_NAMES[state.slot()],
			paused,
		]
	)
	_pause.text = "▶" if Game.paused else "⏸"
	_show("money", Economy.format_rub(state.money), state.money < 0)
	_show("reputation", str(state.reputation), false)
	_show("audience", str(state.audience), false)
	_show("heat", str(state.heat), state.heat >= 70)
	_show("health", str(roundi(state.health)), state.health < 25)
	_show("satiety", str(roundi(state.satiety)), state.satiety < 20)
	_show("energy", str(roundi(state.energy)), state.energy < 20)
	_show("status", str(state.status), false)


func _show(id: String, text: String, alarm: bool) -> void:
	var value: Label = _values[id]
	value.text = "%s %s" % [_icons[id], text]
	value.add_theme_color_override("font_color", UI.BAD if alarm else UI.TEXT)
