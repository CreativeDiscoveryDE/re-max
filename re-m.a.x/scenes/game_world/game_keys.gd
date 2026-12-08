class_name GameKeys
extends Node
## Keys of the game world (original ReadMe, key bindings in KeyBindings): F1 to the next message,
## camera marks F5–F8 (Alt saves), centre unit, end turn, board, Alt+S/L/X and the
## digits for the unit menu. Esc while choosing the landing site: back to the purchase.
## First child node of the game world: gets keys as the game world itself did before – after all
## other nodes (units, HUD).

## Saved camera positions (original F5–F8, Alt saves), null = none
var camera_marks: Array = [null, null, null, null]

@onready var _world: GameWorld = get_parent()


## Game keys: F1 jumps to the next message with a location, the oldest first ("Press F1" in the original),
## the rest are in the ReadMe of the original. Esc while choosing the landing site: back to the previous screen.
func _unhandled_input(event: InputEvent) -> void:
	if _world.match_state and _world.match_state.phase == MatchState.Phase.LANDING and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Game.back_to_purchase = true               # back to the purchase, the selection stays
		_world.session.leave(false)
		return
	if _world.match_state == null or _world.match_state.phase != MatchState.Phase.PLAYING:
		return
	if _game_key(event):
		get_viewport().set_input_as_handled()


func _game_key(event: InputEvent) -> bool:
	if event.is_action_pressed("jump_to_message"):
		var cell := Announcer.next_jump_cell()
		if cell != Announcer.NO_CELL:
			_world.camera.fly_to(_world.match_state.map.cell_center(cell), _world.camera.zoom.x, 0.6)
			return true
	for i in camera_marks.size():
		if event.is_action_pressed("camera_pos_%d" % (i + 1)):
			_camera_mark(i, event is InputEventWithModifiers and event.alt_pressed)
			return true
	if event.is_action_pressed("center_unit") and _world.units.selected:
		_world.camera.center_on(_world.units.view_of(_world.units.selected).position)
		return true
	if _world.hud.is_dialog_open():
		return false
	if event.is_action_pressed("end_turn"):
		UiSounds.play("menu")
		_world.turn_flow.end_turn()
		return true
	if event.is_action_pressed("enter_unit"):
		_key_action(UnitActions.Id.ENTER)
		return true
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	if event.alt_pressed:
		return _alt_key(event.physical_keycode)
	if Settings.controls.digit_menu and not event.ctrl_pressed and _world.units.selected:
		var digit: int = _digit_of(event.physical_keycode)
		if digit >= 0:
			_key_action(UnitActions.for_digit(_world.units.selected, _world.match_state, digit))
			return true
	return false


## Jump to a camera position or (Alt) save it.
func _camera_mark(index: int, store: bool) -> void:
	if store:
		camera_marks[index] = _world.camera.position
		Announcer.notice(tr("MSG_CAMERA_SAVED") % (index + 1))
	elif camera_marks[index] != null:
		_world.camera.fly_to(camera_marks[index], _world.camera.zoom.x, 0.4)


## Alt+S, Alt+L, Alt+X as in the original. Saving and loading sit above the game menu, which pauses.
func _alt_key(key: Key) -> bool:
	match key:
		KEY_S, KEY_L:
			_world.hud.get_game_menu().open()
			_world.hud.get_save_load_dialog().open(SaveLoadDialog.Mode.SAVE if key == KEY_S else SaveLoadDialog.Mode.LOAD)
		KEY_X:
			_world.session.ask_leave(false)
		_:
			return false
	return true


## 0–9 at the top of the keyboard or on the keypad, else -1.
func _digit_of(key: Key) -> int:
	if key >= KEY_0 and key <= KEY_9:
		return key - KEY_0
	if key >= KEY_KP_0 and key <= KEY_KP_9:
		return key - KEY_KP_0
	return -1


## Unit menu command by key – only if the selection would have it in the menu right now.
func _key_action(action: int) -> void:
	var unit := _world.units.selected
	if unit == null or unit.team != _world.units.player_team or _world.units.unit_input.orders_locked \
			or action not in UnitActions.available(unit, _world.match_state):
		return
	UiSounds.play("menu")
	_world.hud.get_unit_menu().close()
	_world.commands.on_action_chosen(unit, action)
