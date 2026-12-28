class_name CharacterCreator
extends MarginContainer
## Редактор героя перед новой игрой: имя, возраст, предыстория и внешность с 3D-превью.
## Форма строится по content/character.json: новый ползунок или вариант добавляется
## записью в sliders или choices, виды параметров описаны в Appearance.

signal closed

const MARGIN := 24
const PANEL_WIDTH := 440
const SCROLLBAR_GAP := 16
const TURN_SPEED := 0.01
const CAMERA_POSITION := Vector3(0, 1.1, 3.4)
const CAMERA_TARGET := Vector3(0, 0.95, 0)
const CAMERA_FOV := 40.0
const SUN_ROTATION := Vector3(-35, 30, 0)
const AMBIENT := Color(0.62, 0.62, 0.68)
const PODIUM_RADIUS := 0.6
const PODIUM_HEIGHT := 0.04
const PODIUM_COLOR := Color("282c38")
const SWATCH_SIZE := 16

var _hero := Appearance.defaults()
var _rng := RandomNumberGenerator.new()
var _form := VBoxContainer.new()
var _story: Label
var _pivot := Node3D.new()
var _actor: Actor
## Превью начинается без одежды, чтобы было видно фигуру; в игре герой всегда одет.
var _dressed := false
## Превью пересобирается не чаще раза за кадр, даже если ползунок тянут быстро.
var _dirty := true


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for side: String in ["left", "top", "right", "bottom"]:
		add_theme_constant_override("margin_" + side, MARGIN)
	_rng.randomize()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", MARGIN)
	add_child(row)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = PANEL_WIDTH
	row.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var gap := MarginContainer.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	gap.add_theme_constant_override("margin_right", SCROLLBAR_GAP)
	scroll.add_child(gap)
	_form.add_theme_constant_override("separation", 10)
	gap.add_child(_form)
	row.add_child(_build_preview())
	_build_form()


func _process(_delta: float) -> void:
	if not _dirty:
		return
	_dirty = false
	if _actor != null:
		_actor.queue_free()
	_actor = DateScene.make_actor(Appearance.look(_hero, _dressed), DateScene.HERO_HEIGHT)
	_pivot.add_child(_actor)
	var spec := Appearance.spec()
	_actor.play(spec.preview.file, spec.preview.clip)


func _build_preview() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 12)
	column.add_child(UI.label("Создание персонажа", 32, UI.ACCENT))
	var container := SubViewportContainer.new()
	container.stretch = true
	container.size_flags_vertical = SIZE_EXPAND_FILL
	container.gui_input.connect(_on_preview_input)
	column.add_child(container)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(viewport)
	viewport.add_child(_environment())
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = SUN_ROTATION
	viewport.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = CAMERA_FOV
	camera.transform = Transform3D(
		Basis.looking_at(CAMERA_TARGET - CAMERA_POSITION), CAMERA_POSITION
	)
	viewport.add_child(camera)
	viewport.add_child(_podium())
	viewport.add_child(_pivot)
	column.add_child(UI.label("Зажми левую кнопку мыши и веди, чтобы повернуть.", 13, UI.MUTED))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.add_child(UI.button("Назад", closed.emit))
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	buttons.add_child(spacer)
	var clothes := CheckButton.new()
	clothes.text = "Одежда"
	clothes.button_pressed = _dressed
	clothes.toggled.connect(
		func(pressed: bool) -> void:
			_dressed = pressed
			_dirty = true
	)
	buttons.add_child(clothes)
	buttons.add_child(UI.button("Случайно", _randomize))
	var start := UI.button("Начать игру", _start)
	start.add_theme_color_override("font_color", UI.ACCENT)
	buttons.add_child(start)
	column.add_child(buttons)
	return column


static func _environment() -> WorldEnvironment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = UI.PANEL
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = AMBIENT
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var node := WorldEnvironment.new()
	node.environment = environment
	return node


static func _podium() -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = PODIUM_RADIUS
	mesh.bottom_radius = PODIUM_RADIUS
	mesh.height = PODIUM_HEIGHT
	var material := StandardMaterial3D.new()
	material.albedo_color = PODIUM_COLOR
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position.y = -PODIUM_HEIGHT / 2
	return node


func _build_form() -> void:
	UI.clear(_form)
	var spec := Appearance.spec()
	_form.add_child(UI.label("Герой", 20, UI.ACCENT))
	var name_edit := LineEdit.new()
	name_edit.text = _hero.name
	name_edit.max_length = Appearance.MAX_NAME_LENGTH
	name_edit.placeholder_text = str(spec.name)
	name_edit.text_changed.connect(func(text: String) -> void: _hero.name = text)
	_form.add_child(_field("Имя", name_edit))
	var age := SpinBox.new()
	age.min_value = spec.age.min
	age.max_value = spec.age.max
	age.value = _hero.age
	age.suffix = "лет"
	age.value_changed.connect(func(value: float) -> void: _hero.age = int(value))
	_form.add_child(_field("Возраст", age))
	var stories := OptionButton.new()
	for story: Dictionary in spec.backstories:
		stories.add_item(story.label)
		if story.id == _hero.backstory:
			stories.select(stories.item_count - 1)
	stories.item_selected.connect(_on_backstory)
	_form.add_child(_field("Предыстория", stories))
	_story = UI.label("", 14, UI.MUTED)
	_form.add_child(_story)
	_show_backstory()

	_form.add_child(UI.label("Тело", 20, UI.ACCENT))
	for slider: Dictionary in spec.sliders:
		_form.add_child(_slider(slider))
	_form.add_child(UI.label("Внешность", 20, UI.ACCENT))
	for choice: Dictionary in spec.choices:
		_form.add_child(_field(choice.label, _choice(choice)))


## Подпись, справа от неё необязательное значение, под ними элемент управления.
func _field(title: String, control: Control, value: Label = null) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	var header := HBoxContainer.new()
	var caption := UI.tag(title, 15, UI.MUTED)
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(caption)
	if value != null:
		header.add_child(value)
	column.add_child(header)
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	column.add_child(control)
	return column


func _slider(slider: Dictionary) -> VBoxContainer:
	var value_label := UI.tag("", 15, UI.ACCENT)
	var unit := str(slider.get("unit", ""))
	var show_value := func(value: float) -> void:
		value_label.text = (
			"%.2f %s" % [value, unit] if unit != "" else "%d%%" % roundi(value * 100)
		)
	var control := HSlider.new()
	control.min_value = slider.min
	control.max_value = slider.max
	control.step = slider.step
	control.value = _hero.values[slider.id]
	show_value.call(control.value)
	control.value_changed.connect(
		func(value: float) -> void:
			show_value.call(value)
			_hero.values[slider.id] = value
			_dirty = true
	)
	return _field(slider.label, control, value_label)


func _choice(choice: Dictionary) -> OptionButton:
	var button := OptionButton.new()
	for option: Dictionary in choice.options:
		var tints: Dictionary = option.get("tints", {})
		if tints.is_empty():
			button.add_item(option.label)
		else:
			button.add_icon_item(_swatch(Color(tints.values()[0])), option.label)
	button.select(_hero.values[choice.id])
	button.item_selected.connect(
		func(index: int) -> void:
			_hero.values[choice.id] = index
			_dirty = true
	)
	return button


static func _swatch(color: Color) -> ImageTexture:
	var image := Image.create_empty(SWATCH_SIZE, SWATCH_SIZE, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)


func _on_backstory(index: int) -> void:
	_hero.backstory = Appearance.spec().backstories[index].id
	_show_backstory()


func _show_backstory() -> void:
	var story := Appearance.backstory(_hero.backstory)
	var start: Dictionary = story.start
	_story.text = (
		"%s\nСтарт: %s · понты %d · жар %d"
		% [
			story.description,
			Economy.format_rub(int(start.get("money", 0))),
			int(start.get("status", 0)),
			int(start.get("heat", 0)),
		]
	)


func _on_preview_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null and motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_pivot.rotation.y += motion.relative.x * TURN_SPEED


func _randomize() -> void:
	_hero = Appearance.randomized(_rng, _hero)
	_build_form()
	_dirty = true


func _start() -> void:
	Game.new_game(Appearance.normalized(_hero))
