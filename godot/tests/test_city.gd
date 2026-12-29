extends TestSuite
## План города и расписание его жизни: проверки без окна и видеокарты.


func test_every_building_has_a_place() -> void:
	var layout := CityLayout.new()
	for building in Content.get_instance().buildings:
		check(layout.buildings.has(building.id), "нет в плане: %s" % building.id)
		check(layout.signs.has(building.id), "нет вывески: %s" % building.id)


func test_buildings_fit_their_lots() -> void:
	var layout := CityLayout.new()
	var lots_total := 0
	for id in layout.buildings:
		var building := layout.buildings[id]
		var lots: Rect2i = building.lots
		var box: AABB = building.box
		lots_total += lots.get_area()
		check(
			Rect2i(Vector2i.ZERO, CityLayout.LOTS).encloses(lots), "%s: участок вне квартала" % id
		)
		check(not layout.parks.has(building.block), "%s стоит в парке" % id)
		check(box.size.x <= lots.size.x * CityLayout.LOT, "%s шире участка" % id)
		check(box.size.z <= lots.size.y * CityLayout.LOT, "%s глубже участка" % id)
	check_eq(layout.taken_lots().size(), lots_total, "здания не делят участки")


func test_click_from_above_picks_building() -> void:
	var layout := CityLayout.new()
	for id in layout.buildings:
		var above: Vector3 = layout.buildings[id].box.get_center() + Vector3.UP * 900
		check_eq(layout.pick(above, Vector3.DOWN), id, "клик по крыше")
	check_eq(layout.pick(Vector3(0, 900, 0), Vector3.DOWN), "", "на перекрёстке пусто")


func test_queue_keeps_crossing_clear() -> void:
	for pitch: float in [CityLayout.PITCH.x, CityLayout.PITCH.y]:
		var slots := CityTraffic.queue_slots(pitch)
		check(not slots.is_empty(), "очередь есть")
		check(slots[0] > CityLayout.WALK_EDGE, "первая машина до зебры")
		check(slots[-1] <= pitch - CityLayout.WALK_EDGE, "хвост не на перекрёстке")


func test_lights_follow_the_sun() -> void:
	check_eq(CitySky.night_factor(13.0), 0.0, "днём огни погашены")
	check_eq(CitySky.night_factor(0.0), 1.0, "в полночь горят")
	check(CitySky.night_factor(20.0) > 0.3, "на закате загораются")
	check(absf(CitySky.sun_angle(23.99) - CitySky.sun_angle(0.0)) < 0.5, "полночь без скачка")


func test_crowds_follow_the_clock() -> void:
	check(CityTraffic.day_crowd(13.0) > 0.9, "днём людно")
	check(CityTraffic.day_crowd(4.0) < 0.1, "в четыре утра пусто")
	check(CityTraffic.night_crowd(23.0) > 0.9, "ночью гуляют")
	check(CityTraffic.night_crowd(12.0) < 0.1, "днём ночных гуляк нет")
	check(CityTraffic.traffic(4.0) < CityTraffic.traffic(12.0), "ночью машин меньше")
