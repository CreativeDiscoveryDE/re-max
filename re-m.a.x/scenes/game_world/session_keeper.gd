class_name SessionKeeper
extends Node
## Saving, loading and leaving: save game from match, AI memory and view (camera, selection,
## groups, camera marks), autosave at the start of your own turn, loading restarts the game world.
## When leaving (menu, closing the window) ask first, unless saved by hand just now.

## For this long after saving by hand the state counts as saved (no question when leaving)
const RECENT_SAVE_MSEC := 60_000

var _saved_at_msec := -1               # last saved or loaded by hand (Time.get_ticks_msec), -1 = never
var _asking_leave := false             # question "End the game?" is open

@onready var _world: GameWorld = get_parent()


## Save game: the state of the match (MatchState) plus what you see (camera, selection).
func _game_dict() -> Dictionary:
	var ai := {}
	for team: int in _world.turn_flow.computers:
		ai[str(team)] = _world.turn_flow.computers[team].to_dict()
	return {
		"match": _world.match_state.to_dict(),
		"ai": ai,                                  # memory of the computers (goals, plans, random numbers)
		"view": {
			"camera": [_world.camera.position.x, _world.camera.position.y],
			"zoom": _world.camera.zoom.x,
			"selected": _world.units.selected.uid if _world.units.selected else -1,
			"groups": _world.units.group_store.to_dict(),
			"camera_marks": _world.keys.camera_marks.map(func(m: Variant) -> Variant: return [m.x, m.y] if m != null else null),
		},
	}


func save_game(slot: int, description: String) -> void:
	var error := SaveGames.save_game(slot, description, _game_dict())
	if error == OK:
		_saved_at_msec = Time.get_ticks_msec()
		Announcer.say(&"saved")                    # original SaveLoadMenu: V_F013 "Game saved"
	_world.hud.get_save_load_dialog().close()
	_world.hud.get_game_menu().close()
	_world.hud.get_console().add_message(tr("MSG_GAME_SAVED") if error == OK else tr("MSG_SAVE_FAILED"))


## Loading: restart the game world, it then begins with the save game (Game.pending_load).
func load_game(slot: int) -> void:
	var game := SaveGames.load_game(slot)
	if game.is_empty():
		_world.hud.get_console().add_message(tr("MSG_LOAD_FAILED"))
		return
	Game.pending_load = game
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/game_world/game_world.tscn")


## Begin with a loaded save game: take over the state (the display builds itself via the
## signals), then camera, selection, music and timer as when saving.
func start_loaded(game: Dictionary) -> void:
	_saved_at_msec = Time.get_ticks_msec()         # the loaded state is already saved
	_world.match_state.load_state(game.match)
	var by_uid := {}
	for unit in _world.match_state.units:
		by_uid[unit.uid] = unit
	# Saved in the middle of driving out (the autosave at the start of the turn comes while the engineers are
	# still driving out of their finished cell): finish the drive, else the build path would lag a turn behind.
	for unit in _world.match_state.units.duplicate():
		if unit.order == UnitState.Order.EXITING:
			_world.commands.resume_exit(unit)
	var ai: Dictionary = game.get("ai", {})
	for team: String in ai:                        # (old save games without it: the AI starts its plans afresh)
		_world.turn_flow.computer_player(int(team)).load_dict(ai[team], by_uid)
	_world.units.seen_buildings.restore()
	_world.hud.set_turn(_world.match_state.turn)
	_world.resource_overlay.setup(_world.match_state.resources, _world.units.player_team, _world.match_state.map)
	_world.music.start(Game.config.map_id)
	var view: Dictionary = game.get("view", {})
	if not view.is_empty():
		_world.camera.zoom = Vector2.ONE * float(view.zoom)
		_world.camera.position = Vector2(view.camera[0], view.camera[1])
		_world.camera.set_view_rect(_world.hud.get_map_rect())   # limits the camera to the map again
		for unit in _world.match_state.units:
			if unit.uid == int(view.selected):
				_world.units.select(unit)
		_world.units.group_store.from_dict(view.get("groups", {}))
		var marks: Array = view.get("camera_marks", [])
		for i in mini(marks.size(), _world.keys.camera_marks.size()):
			_world.keys.camera_marks[i] = Vector2(marks[i][0], marks[i][1]) if marks[i] != null else null
	if _world.match_state.is_computer(_world.match_state.active_team):
		# Saved in the middle of a computer turn: it continues, only then is it the human's turn
		_world.turn_flow.ending_turn = true
		_world.units.unit_input.orders_locked = true
		await _world.turn_flow.play_computers()
	else:
		_world.turn_flow.start_timer()


## Autosave as in the original: at the start of each own turn quietly into slot 10
## ("Auto. turn 5"). Not after loading – the state already exists.
func autosave() -> void:
	if Settings.autosave:
		SaveGames.save_game(SaveGames.AUTOSAVE_SLOT, tr("SAVE_AUTO_DESCRIPTION") % _world.match_state.turn, _game_dict())


## Main menu / leave game: as in the original ask first ("End the game?"), below it when
## the game was last saved – unless it was saved by hand just now (the autosave does not count,
## it may be a turn old).
func ask_leave(quit_game: bool) -> void:
	if _asking_leave:
		return
	var saved_recently := _saved_at_msec >= 0 and Time.get_ticks_msec() - _saved_at_msec < RECENT_SAVE_MSEC
	var playing := _world.match_state != null and _world.match_state.phase == MatchState.Phase.PLAYING
	if playing and not saved_recently:
		_asking_leave = true
		var sure: bool = await _world.hud.get_confirm_dialog().ask(tr("EXIT_GAME_CONFIRM"), _last_saved_text())
		_asking_leave = false
		if not sure:
			return
	leave(quit_game)


## When the game was last saved (or loaded) by hand – the autosave does not count.
func _last_saved_text() -> String:
	return last_saved_text(Time.get_ticks_msec() - _saved_at_msec if _saved_at_msec >= 0 else -1)


## Text for "saved this many milliseconds ago", -1 = never yet.
func last_saved_text(elapsed_msec: int) -> String:
	if elapsed_msec < 0:
		return tr("EXIT_NEVER_SAVED")
	@warning_ignore("integer_division")
	var minutes := elapsed_msec / 60_000
	if minutes < 2:
		return tr("EXIT_SAVED_ONE_MINUTE")
	if minutes < 60:
		return tr("EXIT_SAVED_MINUTES") % minutes
	@warning_ignore("integer_division")
	return tr("EXIT_SAVED_HOURS") % [minutes / 60, minutes % 60]


## Closing the window (X, Alt+F4): ask first here too – before, the game quit immediately.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		ask_leave(true)


func _enter_tree() -> void:
	get_tree().set_auto_accept_quit(false)


func _exit_tree() -> void:
	get_tree().set_auto_accept_quit(true)


func leave(quit_game: bool) -> void:
	get_tree().paused = false
	if quit_game:
		get_tree().quit()
	else:
		get_tree().change_scene_to_file("res://scenes/main_menu/start.tscn")
