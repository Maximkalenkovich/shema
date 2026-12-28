extends Control
## Корень игры: стартовый экран, город с телефоном или финал.

var _screen: Control


func _ready() -> void:
	get_window().theme = UI.build_theme()
	mouse_filter = MOUSE_FILTER_IGNORE
	RenderingServer.set_default_clear_color(UI.BG)
	Game.state_changed.connect(_on_state_changed)
	_show(StartScreen.new())


func _on_state_changed(state: GameState) -> void:
	if state.ending != "":
		if not _screen is EndingScreen:
			_show(EndingScreen.new())
	elif not _screen is GameScreen:
		_show(GameScreen.new())


func _show(screen: Control) -> void:
	if _screen != null:
		_screen.queue_free()
	_screen = screen
	add_child(screen)
