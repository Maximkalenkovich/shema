class_name EventFeed
extends PanelContainer
## Последние события в левом нижнем углу, новые снизу.

const VISIBLE_EVENTS := 6
const MARGIN := 16

var _list := VBoxContainer.new()


func _ready() -> void:
	custom_minimum_size.x = 440
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UI.box(Color(UI.PANEL, 0.88), 10, 12))
	_list.add_theme_constant_override("separation", 4)
	add_child(_list)
	minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	(get_parent() as Control).resized.connect(_fit, CONNECT_DEFERRED)


## Размер сам по себе не уменьшается: после смены ширины экрана лента осталась бы растянутой.
func _fit() -> void:
	reset_size()
	set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT, PRESET_MODE_KEEP_SIZE, MARGIN)


func refresh(state: GameState) -> void:
	UI.clear(_list)
	var recent := state.events.slice(-VISIBLE_EVENTS)
	for event: Dictionary in recent:
		var line := UI.label(
			"%s · %s" % [UI.stamp(event.minute), event.text],
			14,
			UI.EVENT_COLORS.get(event.kind, UI.TEXT)
		)
		line.mouse_filter = MOUSE_FILTER_IGNORE
		_list.add_child(line)
