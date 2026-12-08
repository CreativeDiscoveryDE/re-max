class_name TurnFlow
extends Node
## Flow of the turns: end turn (auto moves, balancing), let the computers play one after the other
## (ComputerTurn with ViewExecutor, end-turn time), announce a change of lead, check the end of the game and the
## player's turn clock (announcement at 20 s, at 0 the turn ends by itself).

## Computer turn: at least this many seconds (original, also with "None"), then a short pause
const COMPUTER_TIME_MIN := 45
const COMPUTER_PAUSE := 0.4

var ending_turn := false               # end of turn running (auto moves, computers)
var computers := {}                    # team -> ComputerPlayer (keeps its exploration goal across turns)
var _time_left := -1.0                 # remaining time of the turn in seconds, negative = no timer
var _time_warned := false              # "20 seconds left" already announced
var _computer_time_left := -1.0        # remaining time of the running computer turn in seconds, -1 = none running
var _leader := -1                      # leading team before the turn (announcement on change), -1 = unknown

@onready var _world: GameWorld = get_parent()


## End turn (turn-based): first the own units with auto survey move at the same time
## with their remaining points (so they have full points in the next turn to get out of the way).
## Then the computer teams move – still without AI, so done at once –, then us again:
## refill points, started paths continue, timer anew.
func end_turn() -> void:
	if _world.match_state.phase != MatchState.Phase.PLAYING or ending_turn:
		return
	ending_turn = true
	_world.units.unit_input.orders_locked = true
	Announcer.clear_jumps()                  # from now on F1 collects the messages until the next end of turn
	_world.hud.get_unit_menu().close()
	_world.hud.get_top_bar().show_turn_of(Game.config.players[_world.units.player_team].color, false)
	await get_tree().process_frame           # button and sound at once, before computing
	await _world.units.actions.drive_auto(_world.units.player_team, Settings.paths_at_turn_end)
	_leader = _leading_team()
	_world.match_state.end_team_turn()
	if game_over():
		return
	await play_computers()


## Team with the most points (original EvaluateWinner: on a tie the first), -1 without a points victory.
func _leading_team() -> int:
	if _world.match_state.config.victory_by_turns:
		return -1
	var best := -1
	for team in _world.match_state.playing_teams():
		if best < 0 or _world.match_state.teams[team].points > _world.match_state.teams[best].points:
			best = team
	return best


## The computer teams play their turn, then it is the human's turn again.
func play_computers() -> void:
	while _world.match_state.is_computer(_world.match_state.active_team):
		var team := _world.match_state.active_team
		_world.hud.get_top_bar().show_turn_of(Game.config.players[team].color, false)
		await _computer_turn(team)
		_world.match_state.end_team_turn()
		if game_over():
			return
	_world.hud.get_top_bar().show_turn_of(Color.WHITE, true)
	_world.session.autosave()
	Announcer.say(&"your_turn")
	var new_leader := _leading_team()
	if new_leader >= 0 and _leader >= 0 and new_leader != _leader:
		Announcer.say(StringName("team_lead_%d" % new_leader))   # original AnnounceWinner: new lead
	_announce_short_ammo()
	_world.units.actions.continue_paths(_world.units.player_team)
	start_timer()
	_world.units.unit_input.orders_locked = false
	ending_turn = false


## A computer's turn: ComputerTurn carries out the AI's actions, the display plays them back
## (ViewExecutor) – what the player sees is animated, everything in the fog at once (Unit.drive).
func _computer_turn(team: int) -> void:
	_computer_time_left = maxi(_world.match_state.config.end_turn_time, COMPUTER_TIME_MIN)
	_world.hud.get_top_bar().set_time_left(_computer_time_left)
	await ComputerTurn.new(_world.match_state, computer_player(team), ViewExecutor.new(_world)).play(team)
	_computer_time_left = -1.0
	await get_tree().create_timer(COMPUTER_PAUSE, false).timeout


## Remaining time of the running computer turn in seconds (end-turn time), -1 = none running.
func computer_time_left() -> float:
	return _computer_time_left


## AI of a computer team (created once, keeps e.g. its exploration goal across turns).
func computer_player(team: int) -> ComputerPlayer:
	if not computers.has(team):
		computers[team] = ComputerPlayer.new(_world.match_state, team)
	return computers[team]   # it stands still during the pause


## Check the end of the game (original menu_check_end_game_conditions, after every turn): if it is over,
## remember the result for the final screen and switch there. The winner is whoever is ahead.
func game_over() -> bool:
	var result := Victory.evaluate(_world.match_state)
	if not result.over:
		return false
	var teams := []
	for team in _world.match_state.playing_teams():
		var player: PlayerSetup = _world.match_state.config.players[team]
		teams.append({"name": player.player_name, "color": player.color, "points": _world.match_state.teams[team].points,
				"rank": result.rank[team], "stats": _world.match_state.teams[team].stats.duplicate()})
	Game.end_result = {"won": result.rank.get(_world.units.player_team, 0) == 1, "teams": teams}
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/end_screen/end_screen.tscn")
	return true


## Time per turn (seconds, 0 = off) – e.g. via console /timer 60. Applies at once.
func set_turn_time(seconds: int) -> void:
	_world.match_state.config.turn_time = maxi(0, seconds)
	start_timer()


func start_timer() -> void:
	var limit := _world.match_state.config.turn_time
	_time_left = limit if limit > 0 else -1.0
	_time_warned = false
	_world.hud.get_top_bar().set_time_left(_time_left)


## The timer only runs in your own turn and not during the pause (then the whole game stands still).
## Below 20 s red, at 20 s an announcement, at 0 the turn ends by itself – as in the original.
func _process(delta: float) -> void:
	if _computer_time_left >= 0.0:                 # computer turn: the end-turn time of the options visibly runs down
		_computer_time_left = maxf(0.0, _computer_time_left - delta)
		_world.hud.get_top_bar().set_time_left(_computer_time_left, _computer_time_left <= 20.0)
	if _time_left < 0 or ending_turn or _world.match_state == null or _world.match_state.phase != MatchState.Phase.PLAYING:
		return
	_time_left = maxf(0.0, _time_left - delta)
	if not _time_warned and _time_left <= 20.0 and _world.match_state.config.turn_time > 20:
		_time_warned = true
		Announcer.say(&"time_20")
	_world.hud.get_top_bar().set_time_left(_time_left, _time_left <= 20.0)
	if _time_left <= 0.0:
		UiSounds.play("menu")                      # like pressing "End Turn"
		end_turn()


## Start of turn: if the selected unit's ammo no longer suffices for all shots,
## the original says "Ammo low" (UnitInfo::UpdateProduction).
func _announce_short_ammo() -> void:
	var unit := _world.units.selected
	if unit and unit.team == _world.units.player_team and unit.data.weapon and unit.ammo < unit.data.weapon.shots:
		Announcer.say(&"ammo_short", unit.cell, [unit.display_name()])
