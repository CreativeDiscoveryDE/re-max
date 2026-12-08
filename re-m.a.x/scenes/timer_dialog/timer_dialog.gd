class_name TimerDialog
extends Control
## Set the turn clocks during the match (click on the time in the top bar): the same
## levels as in the options menu, frame HELPFRAM like ConfirmDialog. Enter = OK, Esc = Cancel.
##
##   var chosen: Array = await timer_dialog.ask(turn_time, end_turn_time)
##   [] = Cancel, else [turn time, end-of-turn time]

signal answered(chosen: Array)

var _turn_time := 0
var _end_turn_time := 0
var _selector := StyleBoxFlat.new()


func _ready() -> void:
	hide()
	_selector.draw_center = false
	_selector.set_border_width_all(5)
	_selector.border_color = Color.WHITE
	%Ok.set_meta("ui_sound", "done")               # original: NDONE0 / NCANC0
	%Cancel.set_meta("ui_sound", "cancel")
	%Ok.pressed.connect(_answer.bind(true))
	%Cancel.pressed.connect(_answer.bind(false))
	for label: Label in %Timer.get_children():
		label.gui_input.connect(_on_option_input.bind(OptionsMenu.TIMERS[label.get_index()], true))
	for label: Label in %EndTurnTime.get_children():
		label.gui_input.connect(_on_option_input.bind(OptionsMenu.END_TURNS[label.get_index()], false))


## Show the dialog and wait: [] = Cancel, else [turn time, end-of-turn time] in seconds.
func ask(turn_time: int, end_turn_time: int) -> Array:
	_turn_time = turn_time
	_end_turn_time = end_turn_time
	_refresh()
	show()
	%Ok.grab_focus()
	return await answered


func _refresh() -> void:
	_mark(%Timer, _step_at_most(OptionsMenu.TIMERS, _turn_time))
	_mark(%EndTurnTime, _step_at_most(OptionsMenu.END_TURNS, _end_turn_time))


## White frame around the chosen level as in the options menu.
func _mark(group: Control, index: int) -> void:
	for label: Label in group.get_children():
		label.add_theme_stylebox_override("normal", _selector if label.get_index() == index else StyleBoxEmpty.new())


## The largest level the value reaches (as in the options menu).
func _step_at_most(steps: Array, value: int) -> int:
	for i in range(steps.size() - 1, 0, -1):
		if value >= steps[i]:
			return i
	return 0


func _on_option_input(event: InputEvent, seconds: int, is_turn_time: bool) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	UiSounds.play("select")                        # original KCARG0
	if is_turn_time:
		_turn_time = seconds
	else:
		_end_turn_time = seconds
	_refresh()


func _answer(ok: bool) -> void:
	hide()
	answered.emit([_turn_time, _end_turn_time] if ok else [])


## Swallow the mouse wheel while the dialog is open – otherwise the map behind zooms.
func _input(event: InputEvent) -> void:
	if visible and event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		UiSounds.play("cancel")
		_answer(false)
	elif event.is_action_pressed("ui_accept"):
		UiSounds.play("done")
		_answer(true)
	else:
		return
	get_viewport().set_input_as_handled()
