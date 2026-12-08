class_name SelfDestructDialog
extends Control
## Self-destruct as in the original (UnitsManager_SelfDestructMenu, SelfDestructActiveMenu):
## frame SELFDSTR with "Arm" and "Cancel". "Arm" (or Enter) locks itself, the cover
## opens in 6 frames (SLFDOPN1–6, each 1/48 s), below it lies the red button (SLFDOK):
## a click or Enter blows up, Esc or "Cancel" do not.
##
## Usage:
##   if await self_destruct_dialog.ask(): …blow up…

signal answered(ok: bool)

const COVER := [preload("res://scenes/self_destruct_dialog/img/SLFDOPN1.png"),
		preload("res://scenes/self_destruct_dialog/img/SLFDOPN2.png"),
		preload("res://scenes/self_destruct_dialog/img/SLFDOPN3.png"),
		preload("res://scenes/self_destruct_dialog/img/SLFDOPN4.png"),
		preload("res://scenes/self_destruct_dialog/img/SLFDOPN5.png"),
		preload("res://scenes/self_destruct_dialog/img/SLFDOPN6.png")]
const COVER_FRAME_TIME := 1.0 / 48.0      # original TIMER_FPS_TO_MS(48) per frame

var _armed := false
var _opening := false


func _ready() -> void:
	hide()
	%Arm.set_meta("ui_sound", "menu")              # original: MBUTT0 / NCANC0 / NDONE0
	%Cancel.set_meta("ui_sound", "cancel")
	%Fire.set_meta("ui_sound", "done")
	%Arm.pressed.connect(_arm)
	%Cancel.pressed.connect(_answer.bind(false))
	%Fire.pressed.connect(func() -> void:
		if _armed:                                 # only after arming
			_answer(true))


## Show the dialog and wait: true = blow up.
func ask() -> bool:
	_armed = false
	_opening = false
	%Arm.disabled = false
	%Cover.texture = null
	%Cover.show()
	%Fire.hide()
	show()
	%Arm.grab_focus()
	return await answered


## Arm: open the cover, then show the red button.
func _arm() -> void:
	if _armed or _opening:
		return
	_opening = true
	%Arm.disabled = true
	for frame: Texture2D in COVER:
		%Cover.texture = frame
		await get_tree().create_timer(COVER_FRAME_TIME).timeout
		if not visible:
			return                                 # cancelled on the way
	%Cover.hide()
	%Fire.show()
	%Fire.grab_focus()
	_opening = false
	_armed = true


func _answer(ok: bool) -> void:
	if not visible:
		return
	hide()
	answered.emit(ok)


## Enter: first arm, then blow up; Esc: cancel.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		UiSounds.play("cancel")
		_answer(false)
	elif event.is_action_pressed("ui_accept"):
		if _armed:
			UiSounds.play("done")
			_answer(true)
		elif not _opening:
			UiSounds.play("menu")
			_arm()
	else:
		return
	get_viewport().set_input_as_handled()
