class_name EndingScreen
extends CenterContainer
## Финал: какая концовка и во что обошлась карьера другим людям.

const ENDINGS := {
	millionaire =
	[
		"Первый миллион",
		"Ты поднял первый миллион. Мама спрашивает, откуда деньги. Ты отвечаешь: «Бизнес».",
	],
	bankrupt =
	[
		"Банкрот",
		"Долги выросли быстрее аудитории. Хозяин комнаты выставил твои вещи за дверь.",
	],
	prison = ["Тюрьма", "«Киберотдел» пришёл в шесть утра. Канал закрыт, счета арестованы."],
	nobody = ["Обычный чел", "30 дней прошли. Ты всё ещё в съёмной комнате и ездишь курьером."],
}


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var state := Game.state
	var ending: Array = ENDINGS.get(state.ending, ENDINGS.nobody)
	var stats := state.stats
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 560
	column.add_theme_constant_override("separation", 16)
	add_child(column)

	var title := UI.label(ending[0], 56, UI.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var text := UI.label(ending[1])
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(text)

	var table := UI.card()
	(
		table
		. add_child(
			(
				UI
				. rows(
					[
						["Итоговый баланс", Economy.format_rub(state.money)],
						["Честный заработок", Economy.format_rub(stats.earned_honest)],
						["Заработок на схемах", Economy.format_rub(stats.earned_scam)],
						["Потрачено", Economy.format_rub(stats.spent)],
						["Обмануто людей", stats.people_scammed],
						["Они потеряли на ставках", Economy.format_rub(stats.victims_lost)],
					]
				)
			)
		)
	)
	column.add_child(table)
	if stats.people_scammed == 0:
		var note := UI.label("Ты никого не обманул. Это тоже результат.", 0, UI.GOOD)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(note)

	var restart := UI.button("Новая игра", Game.new_game)
	restart.custom_minimum_size.y = 48
	column.add_child(restart)
