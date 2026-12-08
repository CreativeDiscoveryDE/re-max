extends Control
## Top bar: resources on the left, menu/pause/continue in the middle, end turn/counter/time on the right.
## The three parts hang on their anchors (left, middle, right) and so stay
## in place, no matter how wide the screen is.

signal end_turn_pressed
signal menu_toggled(open: bool)
signal pause_toggled(paused: bool)     # pause switch pressed/released
signal play_pressed                    # continue button: end the pause
signal timer_pressed                   # click on the turn time: dialog to set it

@onready var _turn_label: Label = %TurnCounterLabel
@onready var _timer_label: Label = %TurnTimer
@onready var _timer_settings: LabelSettings = _timer_label.label_settings
@onready var _timer_warning_settings: LabelSettings = _make_warning_settings()
@onready var _end_turn_label_settings: LabelSettings = %EndTurnButton.get_node("EndTurnButtonLabel").label_settings


func _ready() -> void:
	%EndTurnButton.pressed.connect(end_turn_pressed.emit)
	%MenuButton.toggled.connect(menu_toggled.emit)
	%PauseButton.toggled.connect(pause_toggled.emit)   # pause = switch, shows the state
	%PlayButton.pressed.connect(play_pressed.emit)     # continue = push button
	_timer_label.gui_input.connect(_on_timer_input)
	set_turn(1)
	set_time_left(-1)


func _on_timer_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		UiSounds.play("menu")
		timer_pressed.emit()


## Update the display without emitting signals again (e.g. when the menu pauses).
func show_paused(paused: bool) -> void:
	%PauseButton.set_pressed_no_signal(paused)


func show_menu_open(open: bool) -> void:
	%MenuButton.set_pressed_no_signal(open)


## Whose turn is it? In your own turn "End Turn" is normal. When others are moving, the button stays
## pressed (as in the original once the turn has ended) and the label shows the colour
## of the team currently moving.
func show_turn_of(team_color: Color, mine: bool) -> void:
	var button: TextureButton = %EndTurnButton
	button.texture_disabled = button.texture_pressed     # locked = looks pressed
	button.disabled = not mine
	var label: Label = %EndTurnButton.get_node("EndTurnButtonLabel")
	if mine:
		label.label_settings = _end_turn_label_settings
	else:
		var colored := _end_turn_label_settings.duplicate() as LabelSettings
		colored.font_color = team_color
		label.label_settings = colored


func set_turn(turn: int) -> void:
	_turn_label.text = str(turn)


## Remaining time of the turn in seconds; negative = no time limit ("--:--").
## warning: show in red (as in the original below 20 seconds).
@warning_ignore("integer_division")
func set_time_left(seconds: float, warning := false) -> void:
	# LabelSettings take precedence over theme colours – hence a red copy instead of an override
	_timer_label.label_settings = _timer_warning_settings if warning else _timer_settings
	if seconds < 0:
		_timer_label.text = "--:--"
	else:
		var s := int(ceil(seconds))
		_timer_label.text = "%d:%02d" % [s / 60, s % 60]


func _make_warning_settings() -> LabelSettings:
	var settings := _timer_label.label_settings.duplicate() as LabelSettings
	settings.font_color = Color(1.0, 0.25, 0.2)
	return settings


## Resource display by kind: "raw", "fuel" or "gold".
func get_resource_display(kind: String) -> ResourceDisplay:
	match kind:
		"raw": return %Raw
		"fuel": return %Fuel
		"gold": return %Gold
	return null
