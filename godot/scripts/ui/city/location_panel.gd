class_name LocationPanel
extends PanelContainer
## Карточка выбранного здания: описание, дорога туда и действия на месте.

signal closed
signal enter_home

const COMING_SOON: PackedStringArray = ["Регистрация ООО", "Лицензия МФО", "Подставной директор"]
const KIND_LABELS := {home = "Дом", work = "Работа", venue = "Заведение", landmark = "Ориентир"}

var building_id := ""
var _body := VBoxContainer.new()


func _ready() -> void:
	custom_minimum_size.x = 400
	_body.add_theme_constant_override("separation", 10)
	add_child(_body)
	minimum_size_changed.connect(reset_size, CONNECT_DEFERRED)


func refresh(state: GameState) -> void:
	visible = building_id != ""
	UI.clear(_body)
	if building_id == "":
		return
	var content := Content.get_instance()
	var building := content.building(building_id)
	var here := state.location == building_id
	_body.add_child(_header(building, here))
	_body.add_child(UI.label(building.description, 15, UI.MUTED))
	if building.kind == "home":
		var hint := "Вид от первого лица"
		if not here:
			hint = "Сначала дорога домой: %d мин" % Actions.DURATIONS.travel
		_body.add_child(UI.choice("🚪 Зайти в квартиру", hint, enter_home.emit))
		return
	var places: Array[Dictionary] = []
	for place_id in building.places:
		places.append(content.place(place_id))
	if not here:
		if not places.is_empty():
			var names := places.map(
				func(place: Dictionary) -> String:
					return "%s — %s" % [place.name, Economy.format_rub(place.price)]
			)
			if building.id == content.escort.building:
				names.append(content.escort.name)
			_body.add_child(UI.label("Здесь: " + ", ".join(names), 14, UI.MUTED))
		_body.add_child(
			UI.action(
				"Поехать сюда",
				"Дорога займёт %d мин" % Actions.DURATIONS.travel,
				{type = "travel", building_id = building_id}
			)
		)
		return
	match building.kind:
		"work":
			var tired := state.energy < Actions.COURIER_MIN_ENERGY
			_body.add_child(
				UI.action(
					"Взять смену курьером",
					(
						"Нет сил: сначала выспись"
						if tired
						else "%d ч, 1 200–2 200 ₽, сильно устанешь" % Actions.COURIER_HOURS
					),
					{type = "courier_shift"},
					not tired
				)
			)
		"venue":
			for place in places:
				_body.add_child(_place_card(state, place))
			if building.id == content.escort.building:
				_add_agency(state)
		_:
			if building.id == Actions.OKNO:
				_add_okno_services(state)
			else:
				_body.add_child(UI.label("Все услуги — в приложении на телефоне.", 14, UI.MUTED))


func _add_okno_services(state: GameState) -> void:
	if state.business_registered:
		_body.add_child(_service("Индивидуальный предприниматель", "Зарегистрировано", UI.GOOD))
	else:
		_body.add_child(
			UI.action(
				"Зарегистрировать ИП — %s" % Economy.format_rub(Actions.BUSINESS_FEE),
				"Банк меньше подозревает переводы на ИП",
				{type = "register_business"}
			)
		)
	for service in COMING_SOON:
		_body.add_child(_service(service, "Скоро", UI.MUTED))


func _add_agency(state: GameState) -> void:
	var agency: Dictionary = Content.get_instance().escort
	_body.add_child(UI.label("%s · второй этаж" % agency.name, 18, UI.ACCENT))
	for companion: Dictionary in agency.companions:
		_body.add_child(EscortViews.card(state, companion, false))


static func _service(title: String, badge: String, color: Color) -> PanelContainer:
	var card := UI.card()
	var row := HBoxContainer.new()
	var name_label := UI.label(title)
	name_label.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(name_label)
	row.add_child(UI.tag(badge, 13, color))
	card.add_child(row)
	return card


func _header(building: Dictionary, here: bool) -> HBoxContainer:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	header.add_child(UI.tag(building.icon, 30))
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	titles.add_child(UI.label(building.name, 22))
	titles.add_child(
		UI.label(
			"Ты здесь" if here else KIND_LABELS.get(building.kind, ""),
			13,
			UI.GOOD if here else UI.MUTED
		)
	)
	header.add_child(titles)
	var close := UI.button("×", closed.emit)
	close.flat = true
	close.add_theme_font_size_override("font_size", 24)
	close.size_flags_vertical = SIZE_SHRINK_BEGIN
	header.add_child(close)
	return header


func _place_card(state: GameState, place: Dictionary) -> PanelContainer:
	var card := UI.card()
	var column := VBoxContainer.new()
	card.add_child(column)
	var head := HBoxContainer.new()
	var name_label := UI.label(place.name)
	name_label.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(name_label)
	head.add_child(UI.tag(Economy.format_rub(place.price), 0, UI.ACCENT))
	column.add_child(head)
	column.add_child(UI.label(place.description, 14, UI.MUTED))
	var owned: bool = place.once and place.id in state.owned
	var footer := HBoxContainer.new()
	var effects := UI.label(_effects(place), 13, UI.MUTED)
	effects.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(effects)
	footer.add_child(
		UI.button(
			"Куплено" if owned else "Купить",
			func() -> void: Game.act({type = "spend", place_id = place.id}),
			not owned and state.money >= place.price
		)
	)
	column.add_child(footer)
	return card


static func _effects(place: Dictionary) -> String:
	var parts: PackedStringArray = []
	if place.satiety != 0:
		parts.append("сытость %+d" % place.satiety)
	if place.energy != 0:
		parts.append("бодрость %+d" % place.energy)
	if place.health != 0:
		parts.append("здоровье %+d" % place.health)
	if place.status != 0:
		parts.append("понты +%d" % place.status)
	if place.heat != 0:
		parts.append("жар +%d" % place.heat)
	return ", ".join(parts)
