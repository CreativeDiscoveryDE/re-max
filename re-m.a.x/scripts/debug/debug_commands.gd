class_name DebugCommands
extends RefCounted
## Commands for the console in debug mode. Commands and messages deliberately in English
## (base language of the game) – so they need no translation. They change the game via MatchState –
## i.e. with the same rules as normal commands, only without the game's restrictions.
##
##   /spawn <NAME> [team]  put a unit on the cell under the mouse (team 1–4, default: own).
##                         NAME as in MAX.RES, e.g. TANK, ARTILLRY (= assault gun), SURVEYOR
##   /units                all units already built in with their name for /spawn
##   /kill                 destroy the selected unit
##   /reveal               show all resources (like F9)
##   /allvisible           see all units, also outside sight range (on/off)
##   /endturn [n]          end n turns
##   /points               selected unit: full movement points
##   /timer <s>            time per turn in seconds, 0 = off
##   /ai [team]            what the computers (or this team 1–4) plan and did in the last turn
##   /rawfull, /fuelfull, /goldfull   all own storages and vehicles of this kind full to the brim
##                         (raw material, fuel, gold) – for quickly testing building and economy

var _world: Node                       # GameWorld (for end_turn)
var _match: MatchState
var _units: UnitLayer
var _map_view: WorldMap
var _overlay: ResourceOverlay


func _init(world: Node, match_state: MatchState, units: UnitLayer, map_view: WorldMap, overlay: ResourceOverlay) -> void:
	_world = world
	_match = match_state
	_units = units
	_map_view = map_view
	_overlay = overlay


func register_all(console: GameConsole) -> void:
	console.register("spawn", _spawn, "spawn <NAME> [team] – place a unit under the mouse (MAX.RES name, e.g. ARTILLRY)", UnitDatabase.get_res_names())
	console.register("units", _list_units, "units – all units already built in, with their spawn name")
	console.register("kill", _kill, "kill – destroy the selected unit")
	console.register("reveal", _reveal, "reveal – show all resources (like F9)")
	console.register("allvisible", _all_visible, "allvisible – see every unit, also out of scan range (on/off)")
	console.register("endturn", _end_turns, "endturn [n] – end n turns")
	console.register("points", _points, "points – refill movement of the selected unit")
	console.register("timer", _timer, "timer <seconds> – time per turn, 0 = off")
	console.register("ai", _ai, "ai [team] – what the computer players plan and did last turn")
	for kind in Logistics.CARGO_KINDS:
		console.register(kind + "full", _fill.bind(kind), "%sfull – fill all own %s storage and carriers" % [kind, kind])


func _spawn(args: PackedStringArray) -> String:
	if args.is_empty():
		return "!spawn <NAME> [team], e.g. spawn TANK 2"
	if _match.phase != MatchState.Phase.PLAYING:
		return "!Land first"
	var unit_id := UnitDatabase.find_by_res_name(args[0])
	if unit_id == "":
		return "!Unknown unit: %s (Tab completes)" % args[0]
	if not ResourceLoader.exists(UnitDatabase.get_unit(unit_id).sprite_path()):
		return "!No graphics for %s yet" % args[0].to_upper()
	var team := _units.player_team
	if args.size() > 1:
		team = clampi(args[1].to_int() - 1, 0, _match.teams.size() - 1)
	var cell := _map_view.get_hovered_cell()
	var data := _match.teams[team].get_stats(unit_id)
	for y in data.size:
		for x in data.size:
			var c := cell + Vector2i(x, y)
			if not _match.is_free_for(data, c) or not _can_stand(data, _match.map.get_terrain(c)) \
					or (not data.is_mobile() and _match.rubble_at(c) != null):
				return "!Cell %s does not fit (occupied or wrong ground)" % c
	var unit := _match.spawn(unit_id, team, cell)
	return "%s for team %d at %s" % [unit.display_name(), team + 1, cell]


## A unit is built in as soon as its sprite sheet lies in the project (as for /spawn).
func _list_units(_args: PackedStringArray) -> String:
	var lines: PackedStringArray = []
	for id in UnitDatabase.get_ids():
		var data := UnitDatabase.get_unit(id)
		if data.res_name != "" and ResourceLoader.exists(data.sprite_path()):
			lines.append("%s – %s" % [data.res_name, tr(data.name_key)])
	lines.sort()
	return "%d units:\n%s" % [lines.size(), "\n".join(lines)]


## May the unit stand there? Vehicles by their terrain, buildings only on land.
func _can_stand(data: UnitData, ground: MapData.Terrain) -> bool:
	if data.is_mobile():
		return data.movement.can_enter(ground)
	return ground == MapData.Terrain.LAND           # (_spawn checks scrap: do not build on it)


func _kill(_args: PackedStringArray) -> String:
	var unit := _units.selected
	if unit == null:
		return "!No unit selected"
	var unit_name := unit.display_name()
	_match.destroy(unit)
	return unit_name + " destroyed"


func _reveal(_args: PackedStringArray) -> String:
	return "All resources visible" if _overlay.toggle_show_all() else "Resources back to normal"


func _all_visible(_args: PackedStringArray) -> String:
	_match.visibility.set_all_visible(not _match.visibility.all_visible)
	_units.refresh_sight()
	return "All units visible" if _match.visibility.all_visible else "Visibility back to normal"


## AI state: per computer team its mode (defend/attack), per unit its plan and what happened in the last
## turn (ComputerPlayer.describe). With a team number only that one.
func _ai(args: PackedStringArray) -> String:
	var teams: Array[int] = []
	if not args.is_empty():
		teams.append(clampi(args[0].to_int() - 1, 0, _match.teams.size() - 1))
	else:
		for team in _match.playing_teams():
			if _match.is_computer(team):
				teams.append(team)
	if teams.is_empty():
		return "!No computer players"
	if _match.phase != MatchState.Phase.PLAYING:
		return "!Land first"
	var parts: Array[String] = []
	for team in teams:
		if not _match.is_computer(team):
			parts.append("!Team %d is not a computer" % (team + 1))
			continue
		parts.append(_world.turn_flow.computer_player(team).describe())
	return "\n".join(parts)


## Keeps running in the background (every turn waits for the auto moves).
func _end_turns(args: PackedStringArray) -> String:
	var count := maxi(1, args[0].to_int()) if not args.is_empty() else 1
	_run_turns(count)
	return "Ending %d turn(s)" % count


func _run_turns(count: int) -> void:
	for i in count:
		await _world.turn_flow.end_turn()


func _timer(args: PackedStringArray) -> String:
	if args.is_empty():
		return "!timer <seconds>, e.g. timer 60 (0 = off)"
	var seconds := maxi(0, args[0].to_int())
	_world.turn_flow.set_turn_time(seconds)
	return "Turn timer off" if seconds == 0 else "Turn timer: %d s" % seconds


## Every own unit with storage of this kind (buildings and vehicles) to its maximum.
func _fill(_args: PackedStringArray, kind: String) -> String:
	var count := 0
	for unit: UnitState in _match.units:
		if unit.team == _units.player_team and unit.data.cargo_type == kind and unit.data.storage > 0:
			unit.cargo = unit.data.storage
			_match.unit_changed.emit(unit)
			count += 1
	return "!No %s storage or carrier" % kind if count == 0 else "%d unit(s) filled with %s" % [count, kind]


func _points(_args: PackedStringArray) -> String:
	var unit := _units.selected
	if unit == null:
		return "!No unit selected"
	unit.moves_left = unit.max_moves()
	_match.unit_changed.emit(unit)
	return "%s: movement refilled" % unit.display_name()
