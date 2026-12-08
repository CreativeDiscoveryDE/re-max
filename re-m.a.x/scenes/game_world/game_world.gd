class_name GameWorld
extends Node2D
## Puts a match together: MatchState (data and rules) and its display
## (map, units, overlays, camera, HUD). Here things are only connected and shown –
## what happens in the game is decided by MatchState. The game world itself does the setup, the
## landing, the pause and the resource bars; the rest lives in its own child nodes:
##   turn_flow  turns, computer, turn clock, end of game
##   session    saving, loading, leaving
##   commands   commands from the unit menu and dialogs, driving out
##   news       messages about events of the match
##   keys       keys of the game world, camera marks

@onready var map: WorldMap = $WorldMap
@onready var grid: MapGrid = $Grid
@onready var camera: GameCamera = $Camera
@onready var hud: GameHUD = $HUD
@onready var resource_overlay: ResourceOverlay = $ResourceOverlay
@onready var units: UnitLayer = $Units
@onready var landing_selector: LandingSelector = $LandingSelector
@onready var music: GameMusic = $Music

## Parts of the game world (child nodes in game_world.tscn)
@onready var keys: GameKeys = $GameKeys
@onready var news: MatchAnnouncer = $MatchAnnouncer
@onready var commands: UnitCommands = $UnitCommands
@onready var session: SessionKeeper = $SessionKeeper
@onready var turn_flow: TurnFlow = $TurnFlow

## Numbers for the resource distribution (Poor/Medium/Rich)
@export var resource_settings: ResourceGenSettings

## Duration of the camera flight to the landing site, then the HUD slides in
const LANDING_FLIGHT_TIME := 2.0

var match_state: MatchState
var _user_paused := false              # pause button at the top
var _menu_open := false                # game menu (or save/load) open
var _timer_open := false               # turn clock dialog open (game stands still)
var _resource_bars_queued := false     # resource bars at the top: recalculation already triggered
## Console commands (debug only). Must be kept here: a RefCounted only lives as long as
## something refers to it – the Callables in the console alone do not keep it alive.
var _debug_commands: DebugCommands


func _ready() -> void:
	Announcer.clear_jumps()
	# Load a save game? Then its settings apply, and the landing is skipped.
	var loaded: Dictionary = Game.pending_load
	Game.pending_load = {}
	if not loaded.is_empty():
		Game.config = GameConfig.from_dict(loaded.match.config)
	var map_data := MapData.load_map(Game.config.map_id)
	if map_data == null:
		return
	match_state = MatchState.new(Game.config, map_data)
	match_state.halt_on_enemy = Settings.halt_on_enemy
	units.player_team = Game.config.human_team()
	map.show_map(map_data)
	grid.setup(map_data)
	camera.setup(map_data.pixel_size())

	units.setup(match_state, map)
	units.selection_changed.connect(_on_selection_changed)
	units.unit_input.hover_changed.connect(func(unit: UnitState): hud.get_unit_info().set_hovered(unit))
	units.unit_input.hover_cell_changed.connect(_on_hover_cell)
	units.focus_requested.connect(camera.center_on)
	$Rubble.setup(match_state)

	# Announcements: show messages at the bottom right and keep them in the history (console)
	Announcer.message.connect(hud.get_console().add_message)
	news.setup()
	for changed: Signal in [match_state.unit_added, match_state.unit_changed, match_state.unit_removed]:
		changed.connect(func(_unit: UnitState): _queue_resource_bars())
	match_state.team_turn_started.connect(func(_team: int): _queue_resource_bars())
	hud.get_unit_info().is_moving = func(unit: UnitState) -> bool: return units.view_of(unit).is_moving
	hud.get_unit_info().team_credits = func(team: int) -> int: return match_state.teams[team].credits
	hud.get_unit_info().team_satellite = func(team: int) -> int: return match_state.teams[team].satellite_turns
	hud.get_unit_info().team_score = func(team: int) -> Array:
		var goal := match_state.config.victory_value if not match_state.config.victory_by_turns else 0
		for t in match_state.playing_teams():      # original: without a points goal the best score
			goal = maxi(goal, match_state.teams[t].points)
		return [match_state.teams[team].points, goal]
	hud.get_unit_info().own_complex = func(unit: UnitState) -> Array:
		return Economy.complex_of(match_state, unit) if unit.team == units.player_team else []

	# unit menu
	var unit_menu := hud.get_unit_menu()
	units.unit_input.menu_requested.connect(func(unit: UnitState): unit_menu.open(unit, units.view_of(unit), match_state))
	unit_menu.action_chosen.connect(commands.on_action_chosen)
	unit_menu.closed_by_click.connect(units.unit_input.note_menu_closed)
	units.unit_input.info_requested.connect(hud.get_unit_info().info_requested.emit)
	units.unit_input.transfer_requested.connect(commands.on_transfer_requested)
	units.unit_input.site_clicked.connect(commands.on_site_clicked)
	units.unit_input.site_cancelled.connect(match_state.builders.cancel_build)
	units.unit_input.exit_requested.connect(commands.on_exit_requested)
	hud.get_allocate_menu().closed.connect(match_state.finish_allocation)

	# console (^) with debug commands – only in debug mode (start parameter -- --debug)
	if Debug.enabled:
		_debug_commands = DebugCommands.new(self, match_state, units, map, resource_overlay)
		_debug_commands.register_all(hud.get_console())

	# minimap: terrain image of the map, own units, camera
	var terrain: Texture2D = load(map_data.file("%s_minimap.png"))
	hud.get_minimap().map_view.setup(terrain, match_state, camera, units.player_team)
	hud.get_minimap().map_view.move_ordered.connect(units.unit_input.minimap_command)
	hud.get_coordinates().setup(map, hud.get_map_rect)

	# pause and game menu
	var top := hud.get_top_bar()
	top.pause_toggled.connect(_set_user_paused)
	top.play_pressed.connect(_set_user_paused.bind(false))
	top.menu_toggled.connect(func(_open: bool): hud.get_game_menu().toggle())
	top.timer_pressed.connect(_open_timer_dialog)
	hud.pause_key_pressed.connect(func():
		if match_state.phase == MatchState.Phase.PLAYING and not _menu_open and not _timer_open:
			_set_user_paused(not _user_paused))
	var menu := hud.get_game_menu()
	menu.opened.connect(_set_menu_open.bind(true))
	menu.closed.connect(_set_menu_open.bind(false))
	menu.closed.connect(func():                    # settings changed?
		match_state.halt_on_enemy = Settings.halt_on_enemy
		units.seen_buildings.update_option())
	menu.save_requested.connect(func(): hud.get_save_load_dialog().open(SaveLoadDialog.Mode.SAVE))
	menu.load_requested.connect(func(): hud.get_save_load_dialog().open(SaveLoadDialog.Mode.LOAD))
	hud.get_save_load_dialog().save_chosen.connect(session.save_game)
	hud.get_save_load_dialog().load_chosen.connect(session.load_game)
	menu.main_menu_requested.connect(session.ask_leave.bind(false))
	menu.quit_requested.connect(session.ask_leave.bind(true))

	# turns
	hud.end_turn_requested.connect(turn_flow.end_turn)
	match_state.turn_started.connect(hud.set_turn)
	hud.set_turn(match_state.turn)

	# the camera should know where inside the frame the map is visible
	hud.map_area_changed.connect(camera.set_view_rect)
	await get_tree().process_frame      # wait until the HUD layout has been computed
	camera.set_view_rect(hud.get_map_rect())

	if not loaded.is_empty():
		session.start_loaded(loaded)
		return

	# The match starts with choosing the landing site: whole map, frame under the mouse.
	# Of the HUD only the frame; no game menu (saving makes no sense here), Esc goes back.
	camera.show_whole_map()
	hud.hide_controls()
	hud.get_game_menu().locked = true
	hud.show_center_hint(tr("HUD_CHOOSE_LANDING"))
	music.start(Game.config.map_id)
	Announcer.say(&"choose_landing")
	landing_selector.landed.connect(_on_landed)
	landing_selector.start(map)


func _set_user_paused(on: bool) -> void:
	_user_paused = on
	_apply_pause()


func _set_menu_open(on: bool) -> void:
	_menu_open = on
	_apply_pause()


## Click on the turn time: set the turn clocks during the match (in the original only before the start).
## The game stands still meanwhile. A new turn time applies at once and with full time in your own turn, in the
## computer's turn from your next own turn; the end-of-turn time from the next computer turn.
## The values apply to this match (they are in the save game), the default for new games stays.
func _open_timer_dialog() -> void:
	var dialog := hud.get_timer_dialog()
	if match_state == null or match_state.phase != MatchState.Phase.PLAYING or _menu_open or dialog.visible:
		return
	var config := match_state.config
	_timer_open = true
	_apply_pause()
	var chosen: Array = await dialog.ask(config.turn_time, config.end_turn_time)
	_timer_open = false
	_apply_pause()
	if chosen.is_empty():
		return
	config.end_turn_time = chosen[1]
	if chosen[0] != config.turn_time:
		config.turn_time = chosen[0]
		if not turn_flow.ending_turn:
			turn_flow.start_timer()


## The game stands still while the pause button is pressed or the menu is open.
## The pause button shows that; after the menu, whatever the player had chosen applies again.
func _apply_pause() -> void:
	var paused := _user_paused or _menu_open or _timer_open
	get_tree().paused = paused
	var top := hud.get_top_bar()
	top.show_paused(paused)
	top.show_menu_open(_menu_open)
	hud.show_paused(_user_paused)                # only the pause button, not an open menu or turn clock


## Mouse over scrap (without a unit on it): show its content in the name bar.
func _on_hover_cell(cell: Vector2i) -> void:
	var pile := match_state.rubble_at(cell)
	var note := ""
	if pile and match_state.unit_at(cell) == null:
		note = tr("RUBBLE_INFO") % pile.amount
	hud.get_unit_info().set_note(note)


## Selection: show the info panel; if an own surveyor is selected, the resources are visible.
func _on_selection_changed(unit: UnitState) -> void:
	if hud.get_unit_menu().unit != unit:
		hud.get_unit_menu().close()
	hud.get_unit_info().show_selected(unit)
	resource_overlay.set_survey_mode(unit != null and unit.team == units.player_team and unit.data.survey > 0)
	_queue_resource_bars()
	if unit and unit.team == units.player_team:
		commands.show_build_status(unit)


## Recalculate the resource bars at the top once per frame, no matter how many changes arrive.
func _queue_resource_bars() -> void:
	if not _resource_bars_queued:
		_resource_bars_queued = true
		_update_resource_bars.call_deferred()


## If an own building is selected, the bars show its network, otherwise all own
## networks together.
func _update_resource_bars() -> void:
	_resource_bars_queued = false
	var unit := units.selected
	var groups: Array
	if unit and unit.team == units.player_team and not unit.data.is_mobile():
		groups = [Economy.complex_of(match_state, unit)]
	else:
		groups = Economy.complexes(match_state, units.player_team)
	var totals := Economy.summary(groups)
	for kind: String in totals:
		var values: Array = totals[kind]
		hud.get_top_bar().get_resource_display(kind).set_values(values[0], values[1], values[2])


## Landed: MatchState sets everything up and distributes the resources, here we zoom in.
## Once the camera has arrived, the bar and displays slide in.
func _on_landed(cell: Vector2i) -> void:
	hud.show_center_hint("")
	match_state.land(units.player_team, cell, resource_settings)
	resource_overlay.setup(match_state.resources, units.player_team, match_state.map)
	turn_flow.start_timer()
	camera.fly_to(match_state.map.cell_center(cell, 2), 2.0, LANDING_FLIGHT_TIME)
	await get_tree().create_timer(LANDING_FLIGHT_TIME).timeout
	await hud.slide_in_controls()
	hud.get_game_menu().locked = false
	session.autosave()                                    # first turn, camera already at the landing site
