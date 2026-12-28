extends TestSuite


func test_spec_is_consistent() -> void:
	var spec := Appearance.spec()
	check(int(spec.age.min) >= Escort.MIN_AGE, "герою не меньше %d" % Escort.MIN_AGE)
	var ids := {}
	for slider: Dictionary in spec.sliders:
		check(not ids.has(slider.id), "повтор параметра %s" % slider.id)
		ids[slider.id] = true
		check(slider.kind in Appearance.SLIDER_KINDS, "вид ползунка %s" % slider.id)
		var inside: bool = slider.min <= slider.default and slider.default <= slider.max
		check(inside, "пределы %s" % slider.id)
	for choice: Dictionary in spec.choices:
		check(not ids.has(choice.id), "повтор параметра %s" % choice.id)
		ids[choice.id] = true
		check(not choice.options.is_empty(), "варианты %s" % choice.id)
	var state := GameState.new()
	for story: Dictionary in spec.backstories:
		for key: String in story.start:
			check(key in state, "предыстория %s: нет поля %s" % [story.id, key])


func test_every_option_has_files() -> void:
	for choice: Dictionary in Appearance.spec().choices:
		for index in choice.options.size():
			var hero := Appearance.defaults()
			hero.values[choice.id] = index
			for path in Appearance.files(Appearance.look(hero)):
				check(ResourceLoader.exists(path), "%s #%d: %s" % [choice.id, index, path])


func test_normalized_clamps_and_fills() -> void:
	var raw := {name = "   ", age = 5, backstory = "nobody", values = {height = 9.0, hair = 99}}
	var hero := Appearance.normalized(raw)
	var defaults := Appearance.defaults()
	check_eq(hero.name, defaults.name, "пустое имя")
	check_eq(hero.age, int(Appearance.spec().age.min), "возраст")
	check_eq(hero.backstory, defaults.backstory, "предыстория")
	check_eq(hero.values.height, 2.0, "рост")
	check_eq(hero.values.hair, _choice("hair").options.size() - 1, "причёска")
	check_eq(hero.values.legs, defaults.values.legs, "недостающее значение")


func test_random_stays_in_bounds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var base := Appearance.defaults()
	base.name = "Гоша"
	for attempt in 20:
		var hero := Appearance.randomized(rng, base)
		check_eq(hero.name, "Гоша", "имя остаётся")
		check_eq(Appearance.normalized(hero), hero, "случайная внешность в пределах")


func test_backstory_sets_start() -> void:
	var hero := Appearance.defaults()
	hero.backstory = "golden"
	var state := GameState.create(1, hero)
	var start: Dictionary = Appearance.backstory("golden").start
	check_eq(state.money, int(start.money), "деньги")
	check_eq(state.status, int(start.status), "понты")
	check_eq(state.heat, int(start.heat), "жар")
	check_eq(state.events[-1].text, Appearance.backstory("golden").intro, "первая запись")


func test_appearance_survives_save() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var hero := Appearance.randomized(rng, Appearance.defaults())
	hero.name = "Артур"
	var state := GameState.create(2, hero)
	var data: Variant = JSON.parse_string(JSON.stringify(state.to_dict()))
	var loaded := GameState.from_dict(data)
	check_eq(loaded.appearance, state.appearance, "внешность после загрузки")


func test_old_save_gets_default_look() -> void:
	var data := GameState.create(2).to_dict()
	data.erase("appearance")
	check_eq(GameState.from_dict(data).appearance, Appearance.defaults(), "внешность по умолчанию")


func test_undressed_look_skips_clothing() -> void:
	var hero := Appearance.defaults()
	var dressed := Appearance.look(hero)
	var undressed := Appearance.look(hero, false)
	var spec := Appearance.spec()
	check_eq(undressed.model, spec.dir + spec.undressed_body, "тело в белье")
	check(dressed.model != undressed.model, "в одежде другое тело")
	check(ResourceLoader.exists(undressed.model), "файл тела в белье")
	hero.values.outfit = _choice("outfit").options.size() - 1
	var last: Dictionary = _choice("outfit").options[hero.values.outfit]
	check_eq(Appearance.look(hero).model, spec.dir + last.body, "одежда меняет тело")
	check_eq(Appearance.look(hero, false).model, undressed.model, "без одежды тело то же")


func test_look_applies_sliders() -> void:
	var hero := Appearance.defaults()
	hero.values.height = 1.9
	hero.values.legs = 1.1
	hero.values.head = 1.05
	var look := Appearance.look(hero)
	check(is_equal_approx(look.height, 1.9), "рост")
	check(is_equal_approx(look.bone_offsets.calf_l, 1.1), "длина ног")
	check(is_equal_approx(look.motion_scale, 1.1), "таз поднимается с ногами")
	check(is_equal_approx(look.bone_scales.head, 1.05), "голова")


func _choice(id: String) -> Dictionary:
	for choice: Dictionary in Appearance.spec().choices:
		if choice.id == id:
			return choice
	return {}
