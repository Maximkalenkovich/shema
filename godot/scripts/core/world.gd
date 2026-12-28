class_name World
extends RefCounted
## Живой мир: время идёт само, голод и усталость копятся, канал живёт по часам.

const SATIETY_PER_HOUR := 4.0
const ENERGY_PER_HOUR := 6.0
const SLEEP_SATIETY_PER_HOUR := 2.0
const SLEEP_ENERGY_PER_HOUR := 12.5
const EXHAUSTION_HEALTH_PER_HOUR := 3.0
const RECOVERY_HEALTH_PER_HOUR := 0.5
const WELL := 50.0
const LOW := 20.0
const HOSPITAL_BILL := 15_000


## Проматывает время на minutes игровых минут; во сне бодрость растёт.
static func advance(state: GameState, minutes: int, sleeping := false) -> void:
	var left := minutes
	while left > 0:
		var step := mini(left, 60 - state.minutes % 60)
		_spend_needs(state, step / 60.0, sleeping)
		state.minutes += step
		left -= step
		if state.minutes % 60 == 0:
			_on_hour(state)
		state.clamp_stats()


static func _spend_needs(state: GameState, hours: float, sleeping: bool) -> void:
	var satiety_before := state.satiety
	var energy_before := state.energy
	if sleeping:
		state.satiety -= SLEEP_SATIETY_PER_HOUR * hours
		state.energy += SLEEP_ENERGY_PER_HOUR * hours
	else:
		state.satiety -= SATIETY_PER_HOUR * hours
		state.energy -= ENERGY_PER_HOUR * hours
	state.clamp_stats()
	for need: float in [state.satiety, state.energy]:
		if need <= 0:
			state.health -= EXHAUSTION_HEALTH_PER_HOUR * hours
	if state.satiety >= WELL and state.energy >= WELL:
		state.health += RECOVERY_HEALTH_PER_HOUR * hours
	if satiety_before >= LOW and state.satiety < LOW:
		state.add_event("warning", "Живот урчит. Пора поесть.")
	if energy_before >= LOW and state.energy < LOW:
		state.add_event("warning", "Глаза слипаются. Пора спать.")


static func _on_hour(state: GameState) -> void:
	Channel.hourly(state)
	Posts.hourly(state)
	Feeds.hourly(state)
	if state.minutes % GameState.MINUTES_PER_DAY == 0:
		Economy.end_of_day(state)
	if state.health <= 0:
		_hospital(state)


static func _hospital(state: GameState) -> void:
	state.money -= HOSPITAL_BILL
	state.stats.spent += HOSPITAL_BILL
	state.health = 40
	state.satiety = 60
	state.energy = 60
	state.add_event(
		"bad",
		"Упал без сил, скорая увезла в больницу. Счёт: %s." % Economy.format_rub(HOSPITAL_BILL)
	)
