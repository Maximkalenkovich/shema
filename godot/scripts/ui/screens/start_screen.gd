class_name StartScreen
extends CenterContainer
## Стартовый экран: новая игра или продолжение сохранения.

## Новая игра начинается с редактора героя.
signal new_game_requested

var _error: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 560
	column.add_theme_constant_override("separation", 18)
	add_child(column)

	var title := UI.label("СХЕМА", 76, UI.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var subtitle := UI.label(
		(
			"Симулятор карьеры в мире казино и скама. "
			+ "Начни с нуля и стань мажором — или останься честным."
		)
	)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(subtitle)

	var start := UI.button("Новая игра", new_game_requested.emit)
	start.custom_minimum_size.y = 48
	column.add_child(start)
	if Game.has_save():
		var resume := UI.button("Продолжить", Game.load_game)
		resume.custom_minimum_size.y = 48
		column.add_child(resume)

	_error = UI.label("", 0, UI.BAD)
	_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_error)
	var disclaimer := UI.label(
		"18+. Все названия и персонажи вымышлены. Игра не использует реальные деньги.", 13, UI.MUTED
	)
	disclaimer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(disclaimer)
	Game.action_failed.connect(_on_failed)


func _on_failed(message: String) -> void:
	_error.text = message
