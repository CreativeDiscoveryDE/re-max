class_name ConfirmDialog
extends Control
## Yes/no question like the original (OKCancelMenu): frame HELPFRAM, buttons "Cancel" and "OK".
## Enter = OK, Esc = Cancel. Also runs while the game is paused (game menu open).
##
##   if await confirm_dialog.ask(tr("EXIT_GAME_CONFIRM")):
##       ...

signal answered(ok: bool)


func _ready() -> void:
	hide()
	%Ok.set_meta("ui_sound", "done")               # original: NDONE0 / NCANC0
	%Cancel.set_meta("ui_sound", "cancel")
	%Ok.pressed.connect(_answer.bind(true))
	%Cancel.pressed.connect(_answer.bind(false))


## Show the question and wait for the answer: true = OK. note: smaller line below (e.g. when
## the game was last saved), "" = none.
func ask(question: String, note := "") -> bool:
	%Question.text = question
	%Note.text = note
	%Note.visible = note != ""
	show()
	%Ok.grab_focus()
	return await answered


func _answer(ok: bool) -> void:
	hide()
	answered.emit(ok)


## Swallow the mouse wheel while the question is open – otherwise the map behind zooms.
func _input(event: InputEvent) -> void:
	if visible and event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		get_viewport().set_input_as_handled()


## Sits at the very back of the HUD and therefore gets the keys before the game menu.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		_answer(false)
	elif event.is_action_pressed("ui_accept"):
		_answer(true)
	else:
		return
	get_viewport().set_input_as_handled()
