extends Node
## Автозагрузка Game: текущая партия, ход времени, действия и сохранения.

## Каждая игровая минута; интерфейс обновляет часы и шкалы.
signal clock_ticked(state: GameState)
## Действие или новый игровой час: интерфейс перестраивается целиком.
signal state_changed(state: GameState)
signal action_failed(message: String)
signal paused_changed(paused: bool)

const SAVE_PATH := "user://save.json"
const MINUTES_PER_SECOND := 1.0

var state: GameState
## Время идёт только на игровом экране и не на паузе.
var running := false
var paused := false:
	set(value):
		if paused != value:
			paused = value
			paused_changed.emit(value)
var _carry := 0.0


func _process(delta: float) -> void:
	if state == null or not running or paused or state.ending != "":
		return
	_carry += delta * MINUTES_PER_SECOND
	var whole := int(_carry)
	if whole == 0:
		return
	_carry -= whole
	var hour_before := state.minutes / 60
	World.advance(state, whole)
	if state.minutes / 60 != hour_before:
		_save()
		state_changed.emit(state)
	else:
		clock_ticked.emit(state)


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func new_game() -> void:
	state = GameState.create(Time.get_ticks_usec() ^ int(Time.get_unix_time_from_system()))
	paused = false
	_save()
	state_changed.emit(state)


func load_game() -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not data is Dictionary:
		action_failed.emit("Сохранение не найдено или повреждено.")
		return false
	state = GameState.from_dict(data)
	paused = false
	state_changed.emit(state)
	return true


## Выполняет действие; при ошибке состояние не меняется, а приходит action_failed.
func act(action: Dictionary) -> bool:
	var error := Actions.apply(state, action)
	if error != "":
		action_failed.emit(error)
		return false
	_save()
	state_changed.emit(state)
	return true


func _save() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		action_failed.emit("Не удалось сохранить игру.")
		return
	file.store_string(JSON.stringify(state.to_dict(), "\t"))
