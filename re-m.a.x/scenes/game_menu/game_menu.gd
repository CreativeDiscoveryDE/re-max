class_name GameMenu
extends Control
## Game menu during a match (background PREFSPIC). Open/close with the menu button
## at the top or Esc. While it is open the game is paused (game_world takes care of that).
## The menu itself decides nothing – it only reports what was chosen.

signal opened
signal closed
signal save_requested
signal load_requested
signal main_menu_requested
signal quit_requested

@onready var _settings: Control = %SettingsMenu


## Locked: Esc does not open the menu (landing site choice – saving makes no sense there)
var locked := false

func _ready() -> void:
	hide()
	# click per button as in the original (FCANC, FSAVE, FLOAD, FQUIT …) – connected in the HUD
	%Resume.set_meta("ui_sound", "cancel")
	%Save.set_meta("ui_sound", "done")
	%Load.set_meta("ui_sound", "done")
	%Quit.set_meta("ui_sound", "quit")
	%Resume.pressed.connect(close)
	%Save.pressed.connect(save_requested.emit)
	%Load.pressed.connect(load_requested.emit)
	%Settings.pressed.connect(_settings.open)
	%MainMenu.pressed.connect(main_menu_requested.emit)
	%Quit.pressed.connect(quit_requested.emit)


func open() -> void:
	if visible:
		return
	show()
	%Resume.grab_focus()
	opened.emit()


func close() -> void:
	if not visible:
		return
	_settings.hide()
	hide()
	closed.emit()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


## Esc opens/closes the menu – if the settings menu is open, Esc only closes that.
## (The settings menu sits further back in the tree and gets Esc first.)
func _unhandled_input(event: InputEvent) -> void:
	if locked:
		return                                     # e.g. landing site choice: Esc belongs to the game world
	if event.is_action_pressed("ui_cancel") and not _settings.visible:
		toggle()
		get_viewport().set_input_as_handled()
