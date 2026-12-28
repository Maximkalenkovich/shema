class_name EscortViews
extends RefCounted
## Анкеты агентства «Шёлк»: в приложении на телефоне — вызов домой, в самом агентстве — визит.


static func card(state: GameState, companion: Dictionary, at_home: bool) -> PanelContainer:
	var cost := Escort.price(companion, at_home)
	var where: String = GameState.HOME if at_home else Content.get_instance().escort.building
	var node := UI.card()
	var column := VBoxContainer.new()
	node.add_child(column)
	var head := HBoxContainer.new()
	var name_label := UI.label("%s, %d" % [companion.name, companion.age])
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	head.add_child(UI.tag(Economy.format_rub(cost), 0, UI.ACCENT))
	column.add_child(head)
	column.add_child(UI.label(companion.description, 14, UI.MUTED))
	var footer := HBoxContainer.new()
	var hint := UI.label(_hint(companion, at_home), 13, UI.MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint)
	var action := {
		type = "call_escort" if at_home else "visit_escort", companion_id = companion.id
	}
	footer.add_child(
		UI.button(
			"Позвать" if at_home else "Провести вечер",
			func() -> void: _choose(action, at_home),
			state.location == where and state.money >= cost and not state.card_blocked
		)
	)
	column.add_child(footer)
	return node


static func _choose(action: Dictionary, at_home: bool) -> void:
	if at_home:
		Game.invite_guest(action)
	else:
		Game.act_off_screen(action, Escort.FADE_TEXT)


static func _hint(companion: Dictionary, at_home: bool) -> String:
	return (
		"%d ч, понты +%d, здоровье −%d, бодрость −%d. Риск: %s"
		% [
			Escort.MINUTES / 60,
			companion.status,
			Escort.HEALTH_COST,
			Escort.ENERGY_COST,
			"кража, компромат" if at_home else "компромат",
		]
	)
