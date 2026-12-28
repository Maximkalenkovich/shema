extends TestSuite


func test_content_parses() -> void:
	var content := Content.get_instance()
	check(not content.places.is_empty(), "места")
	check(not content.buildings.is_empty(), "здания")
	check(not content.victim_names.is_empty(), "имена")
	check(not content.complaints.is_empty(), "жалобы")
	check(not content.fans.is_empty(), "фанаты")


func test_key_buildings_exist() -> void:
	var content := Content.get_instance()
	check(not content.building(GameState.HOME).is_empty(), "дом")
	check(not content.building(Actions.COURIER_HUB).is_empty(), "склад")
	for building in content.buildings:
		check(building.kind in Content.BUILDING_KINDS, "тип здания %s" % building.id)


func test_every_place_has_a_building() -> void:
	var content := Content.get_instance()
	for place in content.places:
		var found := content.buildings.any(
			func(building: Dictionary) -> bool: return place.id in building.places
		)
		check(found, "место %s не привязано к зданию" % place.id)
	for building in content.buildings:
		for place_id in building.places:
			check(
				not content.place(place_id).is_empty(),
				"у %s нет места %s" % [building.id, place_id]
			)


func test_same_seed_same_game() -> void:
	var a := GameState.create(42)
	var b := GameState.create(42)
	for i in 100:
		check_eq(a.rng.randi_range(0, 1000), b.rng.randi_range(0, 1000), "шаг %d" % i)


func test_save_round_trip_keeps_everything() -> void:
	var state := GameState.create(5)
	Actions.apply(state, {type = "create_channel"})
	state.owned.append("watch")
	state.stats.spent = 777
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	check_eq(JSON.stringify(restored.to_dict()), JSON.stringify(state.to_dict()), "то же состояние")
	check_eq(restored.rng.randi(), state.rng.randi(), "та же случайность")
