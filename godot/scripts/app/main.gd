extends Control
## Корень игры: стартовый экран, редактор героя, затем игровой экран.

var _screen: Control


func _ready() -> void:
	get_window().theme = UI.build_theme()
	mouse_filter = MOUSE_FILTER_IGNORE
	RenderingServer.set_default_clear_color(UI.BG)
	Game.state_changed.connect(_on_state_changed)
	_show_start()


func _show_start() -> void:
	var start := StartScreen.new()
	start.new_game_requested.connect(_show_creator)
	_show(start)


func _show_creator() -> void:
	var creator := CharacterCreator.new()
	creator.closed.connect(_show_start)
	_show(creator)


func _on_state_changed(_state: GameState) -> void:
	if not _screen is GameScreen:
		_show(GameScreen.new())


func _show(screen: Control) -> void:
	if _screen != null:
		_screen.queue_free()
	_screen = screen
	add_child(screen)
