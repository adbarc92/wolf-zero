class_name ScreenManager
extends CanvasLayer

var _label: Label
var _end_banner: String = ""

## Pure: overlay text for a given state (empty = hidden, e.g. during PLAYING).
static func screen_text(state: int, _lives: int) -> String:
	match state:
		GameState.State.MENU:
			return "WOLF ZERO\n\nNeo Edo\n\n[Enter] Begin    [G] Boss Gauntlet"
		GameState.State.PAUSED:
			return "PAUSED\n\n[Esc] Resume    [R] Restart"
		GameState.State.VICTORY:
			return "VICTORY\n\n[R] Play Again"
		GameState.State.GAME_OVER:
			return "DEFEAT\n\n[R] Retry"
		_:
			return ""


## Pure: injects an end-of-run summary banner (e.g. Gauntlet rank/score) on end screens.
static func screen_text_with_banner(state: int, lives: int, banner: String) -> String:
	var base := screen_text(state, lives)
	if base == "" or banner == "":
		return base
	if state == GameState.State.VICTORY or state == GameState.State.GAME_OVER:
		var lines := base.split("\n\n", false, 1)
		if lines.size() == 2:
			return "%s\n\n%s\n\n%s" % [lines[0], banner, lines[1]]
	return base


func _ready() -> void:
	layer = 200
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 48)
	_label.add_theme_color_override("font_color", Color(0.0, 0.9, 1.0))
	add_child(_label)
	GameState.state_changed.connect(_on_state_changed)
	GameEvents.ui_show_message.connect(_on_show_message)
	_refresh(GameState.current_state)


func _exit_tree() -> void:
	if GameState.state_changed.is_connected(_on_state_changed):
		GameState.state_changed.disconnect(_on_state_changed)
	if GameEvents.ui_show_message.is_connected(_on_show_message):
		GameEvents.ui_show_message.disconnect(_on_show_message)


func _on_show_message(text: String, _duration: float) -> void:
	if text.begins_with("GAUNTLET CLEAR") or text.begins_with("GAUNTLET DEFEAT"):
		_end_banner = text
		if GameState.current_state == GameState.State.VICTORY \
				or GameState.current_state == GameState.State.GAME_OVER:
			_refresh(GameState.current_state)


func _on_state_changed(new_state: int, _old: int) -> void:
	if new_state == GameState.State.MENU or new_state == GameState.State.PLAYING:
		_end_banner = ""
	_refresh(new_state)


func _refresh(state: int) -> void:
	var t := screen_text_with_banner(state, GameState.lives, _end_banner)
	_label.text = t
	_label.visible = t != ""
