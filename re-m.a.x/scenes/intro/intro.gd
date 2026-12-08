class_name Intro
extends Control
## Start as in the original: first the intro (MAXINT.MVE, 432×320), then the M.A.X. logo with the menu music,
## then the main menu. As in 1996 the video keeps its size relative to the screen (4.5×), centred on
## black, interlaced. Any key or a click skips. The video is read directly from the
## original installation (MvePlayer, OriginalFiles); without it or with the intro switched off
## (settings, display) it goes straight on.
## The logo is shown by the main menu (Game.show_logo), so that its music already plays with it.

const MOVIE := "MAXINT.MVE"
const MENU := "res://scenes/main_menu/start.tscn"

var _done := false
var _replay := false                   # started via "Introduction": afterwards to the menu without the logo


func _ready() -> void:
	if OriginalPack.needs_setup:               # the setup dialog takes over (original files are missing)
		return
	_replay = Game.replay_intro
	Game.replay_intro = false
	var path := OriginalFiles.find(MOVIE)
	if (not Settings.intro and not _replay) or path.is_empty() or not %Video.play(path):
		_to_menu.call_deferred()
		return
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	%Video.finished.connect(_to_menu)


func _to_menu() -> void:
	if _done:
		return
	_done = true
	%Video.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.show_logo = not _replay
	get_tree().change_scene_to_file(MENU)


func _input(event: InputEvent) -> void:
	if (event is InputEventKey and event.pressed and not event.echo) \
			or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		_to_menu()
