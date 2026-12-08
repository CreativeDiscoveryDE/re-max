class_name MatchState
extends RefCounted
## A match as pure data: settings, map, resources, teams, units, turn.
## The display (GameWorld, UnitLayer, HUD) listens to the signals and only shows.
##
## The core is here: who stands where, driving and flying, the flow of the turns and the save game.
## The rules of the individual areas are in scripts/game/rules/ and are called directly,
## e.g. match_state.combat.fire(a, b) or match_state.logistics.transfer(...). Signals are always
## sent by the match, also for the areas.
##
## Flow:  LANDING (choose landing site) -> PLAYING -> ENDED

signal unit_added(unit: UnitState)
signal unit_moved(unit: UnitState, from: Vector2i, to: Vector2i)
## A unit is gone (destroyed, later also loaded …)
signal unit_removed(unit: UnitState)
## Scrap has appeared or been cleared
signal rubble_added(rubble: Rubble)
signal rubble_removed(rubble: Rubble)
## A moving unit discovered an enemy and stopped (setting "Halt on enemy contact")
signal enemy_halt(unit: UnitState, enemy: UnitState)
## A team has its first victory point (eco-sphere) – the others hear it (original V_F098 …)
signal team_scoring(team: int)
## Research: a level is done (topic = index in Research.TOPICS, level now level)
signal research_completed(team: int, topic: int, level: int)
## A team's credit changed (gold refinery, upgrade bought)
signal credits_changed(team: int, before: int, after: int)
## A unit was hit (destroyed: and destroyed by it) – the display reports it to the owner
signal unit_hit(unit: UnitState, attacker: UnitState, destroyed: bool)
## Infiltrator made an attempt: ok = succeeded, turns = disabled for this many turns (0 when stealing;
## -1: failed on one already disabled, then it stays undetected)
signal sabotaged(unit: UnitState, target: UnitState, victim_team: int, steal: bool, ok: bool, turns: int)
## A unit now belongs to another team (stolen): update display and selection
signal unit_team_changed(unit: UnitState)
## A mine exploded under a unit
signal mine_exploded(cell: Vector2i)
## State changed without moving (command, on/off …) – redraw the display
signal unit_changed(unit: UnitState)
## A team's buildings finished at the start of the turn (the builders, original ReportNewUnitsMessage)
signal builds_completed(team: int, builders: Array, unit_ids: Array)
## The economy switched because of a shortage (Economy.balance, notes) – the display reports it
signal economy_adjusted(team: int, notes: Array)
signal turn_started(turn: int)
## A team's turn (turn-based: one after the other)
signal team_turn_started(team: int)
signal phase_changed(phase: Phase)
## Satellite: launched, one turn before the end ("almost exhausted"), ended (not in the original)
signal satellite_launched(team: int)
signal satellite_low(team: int)
signal satellite_ended(team: int)

enum Phase { LANDING, PLAYING, ENDED }

## These leave no scrap when destroyed (original UnitsManager_BuildClearing)
const NO_RUBBLE := ["infantry", "infiltrator", "connector", "land_mine", "sea_mine"]
## Raw material per build turn (original Cargo_GetRawConsumptionRate): constructor 2, factories 3
const RAW_PER_TURN_BUILDING := 2
const RAW_PER_TURN_VEHICLE := 3

## Group move: this many cells of leeway around the target (in addition to room for all), per unit
## at most this many path searches
const GROUP_SEARCH := 2
const GROUP_TRIES := 4
## Eco-sphere: brings victory points as long as it runs (original)
const ECO_SPHERE := "eco_sphere"

## Rules by area (scripts/game/rules/), each with a reference back to this match
var combat: Combat
var mines: Mines
var infiltration: Infiltration
var logistics: Logistics
var workshop: Workshop
var builders: Builders
var factories: Factories
var satellite: Satellite
var research: ResearchRules
var derelicts: Derelicts
var auto_survey: AutoSurvey

var config: GameConfig
var map: MapData
var resources: ResourceMap
## Unit values per team (blueprint + upgrades/research/clan), index = team
var teams: Array[TeamUnits] = []
var units: Array[UnitState] = []
var turn := 1
## Whose turn it is. Turn-based as in the original: the teams one after the other, each is refilled
## at the start of ITS turn – that is why the enemy still has shots for return fire in your turn.
var active_team := 0
var phase := Phase.LANDING
var landing_sites := {}                # team -> Vector2i
## Team of the alien wrecks (after the players, original PLAYER_TEAM_ALIEN): never has a turn, counts for no victory
var alien_team := 0
var pathfinder: Pathfinder
## Halt on enemy contact (from the settings, set by GameWorld)
var halt_on_enemy := true
## Hit by the last shot (fire) besides the target – area damage, for the explosions
var last_blast: Array[UnitState] = []
## Who sees what (fog of war)
var visibility: Visibility
## A save game is being loaded: discoveries are no news (no halt, no ping)
var loading := false

## Who stands where – three levels: aircraft only block aircraft, everything else (land, water,
## buildings) only each other. So an aircraft can stand above a tank. Below that the
## ground level (road, water platform): driven over and built over, blocks nobody.
var _ground := {}                      # Vector2i -> UnitState (2×2 building: four entries)
var _cover := {}                       # Vector2i -> UnitState (water platform, later bridge)
var _roads := {}                       # Vector2i -> road (may lie on a platform)
var _connectors := {}                  # Vector2i -> connector (above road/platform, is driven over)
## Scrap lies below everything (own layer, no obstacle when moving)
var rubble: Array[Rubble] = []
var _rubble_at := {}                   # Vector2i -> Rubble (large heap: four entries)
var _rubble_rng: RandomNumberGenerator
var _next_uid := 0                     # unit number assigned last
var _air := {}                         # Vector2i -> UnitState
var _mines := {}                       # Vector2i -> UnitState (mines lie below everything, one per kind)


func _init(game_config: GameConfig, map_data: MapData) -> void:
	config = game_config
	combat = Combat.new(self)
	mines = Mines.new(self)
	infiltration = Infiltration.new(self)
	logistics = Logistics.new(self)
	workshop = Workshop.new(self)
	builders = Builders.new(self)
	factories = Factories.new(self)
	satellite = Satellite.new(self)
	research = ResearchRules.new(self)
	derelicts = Derelicts.new(self)
	auto_survey = AutoSurvey.new(self)
	map = map_data
	resources = ResourceMap.new(map, config.players.size())
	for i in config.players.size():
		teams.append(TeamUnits.new(i))
		teams[i].credits = config.starting_credit
		teams[i].set_clan(config.players[i].clan)
	pathfinder = Pathfinder.new(map, blocker, platform_at, road_at, bridge_at)
	alien_team = config.players.size()
	teams.append(TeamUnits.new(alien_team))
	visibility = Visibility.new(map.size, config.players.size(), units_at)
	pathfinder.knows = visibility.knows
	pathfinder.special_cells = _special_cells
	visibility.terrain_at = pathfinder.terrain_at
	_rubble_rng = rng("rubble")


## Randomness for a purpose ("resources", "ai_landing" …): own stream from the match seed.
## Same seed = same match, and a new purpose does not shift the others.
func rng(purpose: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash("%d:%s" % [config.match_seed, purpose])
	return r


# --- Units ------------------------------------------------------------------------------------


## Creates a unit with the current team values. Power plants are off afterwards, unless
## start_on (landing: the original switches the starting power plant on).
func spawn(unit_id: String, team: int, cell: Vector2i, start_on := false, landed := false) -> UnitState:
	var team_units := teams[team]
	var unit := UnitState.new(unit_id, team_units.get_stats(unit_id), team, cell)
	unit.serial = team_units.next_serial(unit_id)
	unit.mark = team_units.get_mark(unit_id)
	unit.clan = maxi(1, team_units.clan)
	unit.experience = unit.data.agent_adjust        # original: the Von Griffin infiltrator starts experienced
	_next_uid += 1
	unit.uid = _next_uid
	if unit_id == Economy.MINE:
		Economy.set_initial_mining(resources, unit)
	if unit_id in Economy.STARTS_OFF and not start_on:
		unit.powered = false
	unit.landed = landed                           # aircraft appears on the ground (alien wreck)
	register(unit)
	_count_built(unit)
	mines.spot_mines(unit)
	return unit


## Statistics for the end of the game (original UnitsManager_UpdateStats): factories, mines, large buildings
## (2×2) and mobile units.
func _count_built(unit: UnitState) -> void:
	var stats := teams[unit.team].stats
	if unit.data.is_mobile():
		stats.units += 1
		return
	if Construction.is_factory(unit.unit_id):
		stats.factories += 1
	if unit.unit_id == Economy.MINE:
		stats.mines += 1
	if unit.data.size > 1 and not unit.data.ground_cover:
		stats.buildings += 1


## Add a unit to the match (occupy cells, notify the display).
func register(unit: UnitState) -> void:
	units.append(unit)
	for c in unit.occupied_cells():
		_layer(unit.data)[c] = unit
	if unit.landed:
		_ground[unit.cell] = unit                  # a landed aircraft also blocks the ground
	visibility.add_unit(unit)
	unit_added.emit(unit)


## Remove a unit from the match (without scrap – destroying happens with destroy()).
func remove(unit: UnitState) -> void:
	if unit not in units:
		return
	units.erase(unit)
	for other in units:                            # attacks on it are done
		if other.attack_target == unit:
			other.attack_target = null
			other.path.clear()
	for c in unit.occupied_cells():
		if _layer(unit.data).get(c) == unit:       # (if it is flying over another one right now: that one stays)
			_layer(unit.data).erase(c)
	if unit.landed:
		_ground.erase(unit.cell)
	visibility.remove_unit(unit)
	if unit.at_site():
		builders.release_site(unit)                        # the construction site becomes free
	unit_removed.emit(unit)


## A unit is destroyed: remove it from the match and leave scrap, as in the original
## (UnitsManager_BuildClearing): only on pure land, not from aircraft in the air,
## infantry, infiltrator, connectors and mines. 2×2 buildings leave a large heap.
## Content: half the build cost (buildings 2, vehicles 3 raw material per build turn) plus the cargo.
@warning_ignore("integer_division")
func destroy(unit: UnitState) -> void:
	if unit.unit_id == Construction.LANDING_PAD:
		var plane: UnitState = _air.get(unit.cell)
		if plane and plane.landed:                 # original: landed aircraft without a pad are lost
			destroy(plane)
	remove(unit)
	var stats := teams[unit.team].stats
	if unit.data.is_mobile():
		stats.units_lost += 1
	elif unit.data.size > 1:
		stats.buildings_lost += 1
	teams[unit.team].points -= unit.points        # eco-sphere: its points are gone (original)
	if unit.unit_id in NO_RUBBLE or unit.data.target_class() == "air":
		return
	for c in unit.occupied_cells():
		if not map.is_land(c):
			return
	var per_turn := RAW_PER_TURN_VEHICLE if unit.data.is_mobile() else RAW_PER_TURN_BUILDING
	var amount := unit.data.turns_to_build * per_turn / 2 + unit.cargo
	add_rubble(unit.cell, unit.data.size, amount)


## Lay down scrap; whatever lay there already disappears (the new heap covers it).
func add_rubble(cell: Vector2i, size: int, amount: int, variant := -1) -> Rubble:
	var pile := Rubble.new()
	pile.cell = cell
	pile.size = size
	pile.amount = amount
	pile.variant = variant if variant >= 0 else _rubble_rng.randi_range(0, 1 if size == 2 else 4)   # 2 large, 5 small images
	for c in pile.cells():
		if _rubble_at.has(c):
			remove_rubble(_rubble_at[c])
	rubble.append(pile)
	for c in pile.cells():
		_rubble_at[c] = pile
	rubble_added.emit(pile)
	return pile


func remove_rubble(pile: Rubble) -> void:
	rubble.erase(pile)
	for c in pile.cells():
		_rubble_at.erase(c)
	rubble_removed.emit(pile)


## Scrap on this cell, or null.
func rubble_at(cell: Vector2i) -> Rubble:
	return _rubble_at.get(cell)


# --- Who stands where (levels: ground, ground cover, road, connector, air, mines) -----------------


## Unit on a cell – the aircraft first (it is on top), else the one on the ground.
## Road and platform do not count: you do not select them, you drive onto them (cover_at).
func unit_at(cell: Vector2i) -> UnitState:
	return _air.get(cell, _ground.get(cell))


## All units on a cell, from top to bottom (aircraft, ground, road/platform).
func units_at(cell: Vector2i) -> Array[UnitState]:
	var result: Array[UnitState] = []
	for layer in [_air, _ground, _connectors, _cover, _roads, _mines]:
		if layer.has(cell):
			result.append(layer[cell])
	return result


## Who stands in this unit's way on the cell? (only on its level)
func blocker(unit: UnitState, cell: Vector2i) -> UnitState:
	return _layer(unit.data).get(cell)


## Ground free? (landing site, starting equipment)
func is_free(cell: Vector2i) -> bool:
	return not _ground.has(cell)


## Free for a unit of this type (on its level)?
func is_free_for(data: UnitData, cell: Vector2i) -> bool:
	return not _layer(data).has(cell)


func _layer(data: UnitData) -> Dictionary:
	if data.id in Mines.MINE_LAYERS.values():
		return _mines
	if data.connector:
		return _connectors
	if data.ground_cover:
		return _roads if data.id == Construction.ROAD else _cover
	return _air if data.target_class() == "air" else _ground


## Aircraft in the air above this cell, else null.
func air_at(cell: Vector2i) -> UnitState:
	return _air.get(cell)


## Occupy a ground cell for unit (construction site: tape and cones belong to the builder).
func claim_ground(cell: Vector2i, unit: UnitState) -> void:
	_ground[cell] = unit


## Free a ground cell again – only if it still belongs to unit.
func free_ground(cell: Vector2i, unit: UnitState) -> void:
	if _ground.get(cell) == unit:
		_ground.erase(cell)


## Mine on the cell, else null.
func mine_at(cell: Vector2i) -> UnitState:
	return _mines.get(cell)


## Landing pad on the cell, else null.
func pad_at(cell: Vector2i) -> UnitState:
	var cover: UnitState = _cover.get(cell)
	return cover if cover and cover.unit_id == Construction.LANDING_PAD else null


## What lies on the ground level and can be selected: the platform, else the road
## (if both lie there, only the platform can be selected in the original). Else null.
func cover_at(cell: Vector2i) -> UnitState:
	return _cover.get(cell, _roads.get(cell))


## Water platform on the cell, else null.
func platform_at(cell: Vector2i) -> UnitState:
	var cover: UnitState = _cover.get(cell)
	return cover if cover and cover.unit_id == Construction.WATER_PLATFORM else null


## Bridge on the cell, else null.
func bridge_at(cell: Vector2i) -> UnitState:
	var cover: UnitState = _cover.get(cell)
	return cover if cover and cover.unit_id == Construction.BRIDGE else null


## Road on the cell, else null.
func road_at(cell: Vector2i) -> UnitState:
	return _roads.get(cell)


## Connector on the cell, else null.
func connector_at(cell: Vector2i) -> UnitState:
	return _connectors.get(cell)


## What on the cell can belong to the network (building with connector pieces or connector)
## of this team, else null (original Access_GetTeamBuilding).
func connectable_at(cell: Vector2i, team: int) -> UnitState:
	for unit: UnitState in [_ground.get(cell), _connectors.get(cell)]:
		if unit and unit.team == team and unit.data.connector_frame > 0 and not unit.data.is_mobile():
			return unit
	return null


## Which connector pieces the unit shows (original UnitsManager_UpdateConnectors): one bit per
## piece in the order of the sprite frames – 1×1: N, E, S, W; 2×2: N left, E top, S left,
## W top, N right, E bottom, S right, W bottom. Set where something of the team that connects stands next to it.
func connection_mask(unit: UnitState) -> int:
	if unit.data.connector_frame <= 0:
		return 0
	var c := unit.cell
	var sides: Array[Vector2i]
	if unit.data.size > 1:
		sides = [c + Vector2i(0, -1), c + Vector2i(2, 0), c + Vector2i(0, 2), c + Vector2i(-1, 0),
				c + Vector2i(1, -1), c + Vector2i(2, 1), c + Vector2i(1, 2), c + Vector2i(-1, 1)]
	else:
		sides = [c + Vector2i(0, -1), c + Vector2i(1, 0), c + Vector2i(0, 1), c + Vector2i(-1, 0)]
	var mask := 0
	for i in sides.size():
		if connectable_at(sides[i], unit.team):
			mask |= 1 << i
	return mask


## Cells the pathfinding must check one by one (see Pathfinder.special_cells).
func _special_cells() -> Array:
	return _ground.keys() + _air.keys() + _cover.keys() + _roads.keys()


## Do the two stand right next to each other (also diagonally; original GameManager_IsUnitNextToPosition)?
func touching(a: UnitState, b: UnitState) -> bool:
	for ca in a.occupied_cells():
		for cb in b.occupied_cells():
			if absi(ca.x - cb.x) <= 1 and absi(ca.y - cb.y) <= 1:
				return true
	return false


## Does the team see this unit right now? (own ones always)
func sees(team: int, unit: UnitState) -> bool:
	return visibility.sees(team, unit)


# --- Driving and flying (original Paths, Access_UpdateMapStatus) ------------------------------


## Move command: find the path to the target and remember it. false if there is none.
## A move command by hand ends standing orders (auto, sentry …).
func order_move(unit: UnitState, target: Vector2i) -> bool:
	if unit.at_site():
		return false                               # building right now (driving out: exit_build)
	var path := pathfinder.find_path(unit, target)
	if path.is_empty():
		return false
	set_path(unit, path, target)
	unit.boarding = null                           # new move command: no longer board
	unit.attack_target = null
	set_order(unit, UnitState.Order.NONE)
	return true


## Move a group (original Access_GroupAttackOrder, without keeping the formation): to the target
## and onto the next free cells around it – whoever is closer gets the closer cell, so that
## the first do not lock out the others. All move at the speed of the slowest (group_speed) so that
## they stay together. Returns the units that set off – empty if the lead unit cannot
## reach the target.
func order_group_move(leader: UnitState, members: Array[UnitState], target: Vector2i) -> Array[UnitState]:
	var movers: Array[UnitState] = []
	for unit in members:
		if unit in units and unit.team == active_team and unit.data.is_mobile() and not unit.at_site() \
				and unit.order != UnitState.Order.CLEARING:
			movers.append(unit)
	var started: Array[UnitState] = []
	if leader not in movers:
		return started
	if pathfinder.find_path(leader, target, Vector2i(-1, -1), movers).is_empty():
		return started
	var claimed := {}
	movers.sort_custom(func(a: UnitState, b: UnitState) -> bool:
		return (a.cell - target).length_squared() < (b.cell - target).length_squared())
	var around := _cells_around(target, ceili(sqrt(movers.size())) + GROUP_SEARCH)
	for unit in movers:
		var tries := 0
		for cell in around:
			if claimed.has(cell) or not unit.data.movement.can_enter(pathfinder.terrain_at(cell, unit)):
				continue
			if cell == unit.cell:
				claimed[cell] = true                   # already stands close enough
				break
			var other := blocker(unit, cell)
			if other != null and other not in movers:
				continue
			tries += 1
			if tries > GROUP_TRIES:
				break                                  # stops
			var path := pathfinder.find_path(unit, cell, Vector2i(-1, -1), movers)
			if not path.is_empty():
				claimed[cell] = true
				_start_group_member(unit, path, cell, started)
				break
	if started.size() > 1:
		var speed := 1 << 30
		var now := 1 << 30
		for unit in started:
			speed = mini(speed, unit.max_moves())
			now = mini(now, unit.moves_left)
		for unit in started:
			unit.group_speed = speed
			unit.group_moves = now
	return started


func _start_group_member(unit: UnitState, path: Array[Vector2i], goal: Vector2i, started: Array[UnitState]) -> void:
	set_path(unit, path, goal)
	unit.attack_target = null
	set_order(unit, UnitState.Order.NONE)
	started.append(unit)


## Cells around a cell, sorted by distance (the cell itself first), up to radius.
func _cells_around(center: Vector2i, radius: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var cell := center + Vector2i(x, y)
			if map.has_cell(cell):
				cells.append(cell)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - center).length_squared() < (b - center).length_squared())
	return cells


## Does a group member that will move on itself stand in the way? Then the unit waits instead of
## discarding its path.
func waits_in_group(unit: UnitState) -> bool:
	if unit.group_speed == 0 or unit.path.is_empty():
		return false
	var other := blocker(unit, unit.path[0])
	return other != null and other != unit and other.group_speed > 0 and not other.path.is_empty() \
			and pathfinder.step_cost(other, other.cell, other.path[0]) <= other.drive_moves()


## Abort the move (group: waited too long for a member).
func stop_path(unit: UnitState) -> void:
	unit.path.clear()
	unit.group_speed = 0


## Remember the path. If an aircraft flies in a straight line to the target (the pathfinder did not
## have to evade), also the line – for facing and display.
func set_path(unit: UnitState, path: Array[Vector2i], target: Vector2i) -> void:
	unit.path = path
	unit.group_speed = 0                           # an own command releases the group move
	unit.flight_to = UnitState.NO_FLIGHT
	if pathfinder.flies(unit) and path == Pathfinder.line_cells(unit.cell, target).slice(0, path.size()):
		unit.flight_from = unit.cell
		unit.flight_to = target


## One step on the remembered path if the points suffice. Returns false if the
## unit stops (points used up or path blocked – then the path is discarded).
## The display calls this step by step and plays the move in between.
func step(unit: UnitState) -> bool:
	var moved := _step(unit)
	if (not moved or unit.path.is_empty()) and unit in units:
		_settle_flight(unit)
	return moved


func _step(unit: UnitState) -> bool:
	if unit.path.is_empty() or unit not in units:     # no longer there (e.g. destroyed)
		return false
	if unit.landed:
		take_off(unit)
	var next := unit.path[0]
	var cost := pathfinder.step_cost(unit, unit.cell, next)
	if cost > unit.drive_moves():
		return false                               # points do not suffice – keep it
	var over := _overflight_cost(unit)
	if over > 0:
		if over > unit.turn_moves():
			unit.path.clear()                      # even with full points it does not get over it
			return false
		if over > unit.drive_moves():
			return false                           # stops in front of the others and flies on next turn
	elif not pathfinder.can_enter(unit, next):
		var hidden_unit := blocker(unit, next)
		if hidden_unit:
			visibility.reveal(unit.team, hidden_unit)   # drove into a stealthy one: discovered (original Paths)
		if waits_in_group(unit):
			return false                           # member moves on in a moment
		if unit.group_speed > 0:                   # group: around the others, search once more
			var detour := pathfinder.find_path(unit, unit.path.back())
			if not detour.is_empty() and pathfinder.can_enter(unit, detour[0]):
				unit.path = detour
				return _step(unit)
		unit.path.clear()                          # path blocked meanwhile
		return false
	unit.path.pop_front()
	unit.moves_left -= cost
	unit.group_moves -= cost
	if unit.path.is_empty():
		unit.group_speed = 0                       # arrived: alone again
	combat.limit_shots_by_moves(unit)
	if unit.flight_to != UnitState.NO_FLIGHT:      # straight flight: one direction for the whole line
		unit.facing = UnitState.direction_of(Vector2(unit.flight_to - unit.flight_from))
	else:
		unit.facing = UnitState.DIRECTIONS.find(next - unit.cell)
	unit.turret_facing = unit.facing               # while moving the turret looks ahead
	var from := unit.cell
	var old_scan := visibility.scan_of(unit)
	var layer := _layer(unit.data)
	if layer.get(from) == unit:                    # (above another aircraft the cell belongs to that one)
		layer.erase(from)
	unit.cell = next                               # the cell counts as occupied at once
	if not layer.has(next):
		layer[next] = unit
	var found := visibility.move_unit(unit, old_scan)
	survey(unit)
	mines.spot_mines(unit)
	_check_enemy_contact(unit, found)
	unit_moved.emit(unit, from, next)
	mines.check_mine(unit)
	if unit in units and unit.laying != 0:
		mines.lay_here(unit)
	return true


## Cost up to the first free cell of the path if aircraft have to be flown over first (original
## AirPath flies straight through regardless). 0 = the next cell is free or it is no
## aircraft, -1 = no free cell up to the target.
func _overflight_cost(unit: UnitState) -> int:
	if not pathfinder.flies(unit):
		return 0
	var cost := 0
	var from := unit.cell
	for cell in unit.path:
		cost += pathfinder.step_cost(unit, from, cell)
		var other := blocker(unit, cell)
		if other == null or other == unit:
			return cost if from != unit.cell else 0
		from = cell
	return -1


## If an aircraft stops above another one (halt on enemy contact, stop, target occupied meanwhile):
## it moves on to the next free cell, two cannot stand on one cell.
func _settle_flight(unit: UnitState) -> void:
	if not pathfinder.flies(unit) or unit.landed:
		return
	var other := blocker(unit, unit.cell)
	if other == unit:
		return
	if other == null:
		_air[unit.cell] = unit                     # the other one is gone meanwhile
		return
	unit.path.clear()
	var free := _nearest_free_air(unit.cell)
	if free == Construction.NO_SITE:
		return
	var old_scan := visibility.scan_of(unit)
	unit.cell = free
	_air[free] = unit
	visibility.move_unit(unit, old_scan)
	unit_changed.emit(unit)


## The next cell without an aircraft around cell; NO_SITE if the map is full.
func _nearest_free_air(cell: Vector2i) -> Vector2i:
	for radius in range(1, maxi(map.size.x, map.size.y)):
		var best := Construction.NO_SITE
		for x in range(cell.x - radius, cell.x + radius + 1):
			for y in range(cell.y - radius, cell.y + radius + 1):
				var c := Vector2i(x, y)
				if maxi(absi(x - cell.x), absi(y - cell.y)) == radius and map.has_cell(c) and not _air.has(c) \
						and (best == Construction.NO_SITE or Vector2(c - cell).length_squared() < Vector2(best - cell).length_squared()):
					best = c
		if best != Construction.NO_SITE:
			return best
	return Construction.NO_SITE


## Halt on enemy contact as in the original (Access_UpdateMapStatus, setting "enemy_halt"):
## if the unit discovers an enemy while moving that its team did not see yet (found, see
## Visibility), and one could hit the other, it stops (path discarded). The target of an
## attack order does not count – that one is known after all.
func _check_enemy_contact(unit: UnitState, found: Array[UnitState]) -> void:
	if not halt_on_enemy or loading or unit.path.is_empty():
		return
	for enemy in found:
		if enemy == unit.attack_target:
			continue
		if combat.can_target(unit, enemy) or combat.can_target(enemy, unit):
			unit.path.clear()
			unit.group_speed = 0
			enemy_halt.emit(unit, enemy)
			return


## Units with the ability "survey" reveal the resources around them.
func survey(unit: UnitState) -> void:
	var r := unit.data.survey
	if r > 0:
		resources.explore(unit.team, Rect2i(unit.cell - Vector2i(r, r), Vector2i(r, r) * 2 + Vector2i.ONE))


## May the aircraft land here? At the target above an own pad, ground free (original UnitsManager_LoadUnit).
func can_land(unit: UnitState) -> bool:
	if not unit.data.is_mobile() or not pathfinder.flies(unit) or unit.landed or not unit.path.is_empty() \
			or unit.attack_target != null or _ground.has(unit.cell):
		return false
	var pad := pad_at(unit.cell)
	return pad != null and pad.team == unit.team


func land_aircraft(unit: UnitState) -> void:
	unit.landed = true
	_ground[unit.cell] = unit
	unit_changed.emit(unit)


func take_off(unit: UnitState) -> void:
	unit.landed = false
	_ground.erase(unit.cell)
	unit_changed.emit(unit)


# --- Commands from the unit menu ------------------------------------------------------------


## Carry out a command from the unit menu.
func perform(unit: UnitState, action: UnitActions.Id) -> void:
	if unit.team != active_team or action not in UnitActions.available(unit, self):
		return
	match action:
		UnitActions.Id.AUTO:
			unit.path.clear()
			unit.auto_origin = unit.cell
			unit.auto_index = 0
			set_order(unit, UnitState.Order.AUTO_SURVEY)
		UnitActions.Id.STOP:
			if unit.order == UnitState.Order.BUILDING and unit.data.is_mobile():
				builders.cancel_build(unit)
				return
			if unit.data.is_mobile():
				unit.path.clear()
				unit.attack_target = null
				set_order(unit, UnitState.Order.NONE)
			else:
				unit.powered = false
		UnitActions.Id.START:
			# first on (sound 17), if power/fuel do not suffice, off again at once (sound 18) –
			# as in the original, where the player hears both on a failed start
			unit.powered = true
			unit_changed.emit(unit)
		UnitActions.Id.SENTRY:
			unit.path.clear()
			unit.attack_target = null
			set_order(unit, UnitState.Order.SENTRY)
		UnitActions.Id.DONE:
			set_order(unit, UnitState.Order.DONE)
		UnitActions.Id.CLEAR:
			# original: small heap 1 turn, large 4 turns
			unit.path.clear()
			unit.attack_target = null
			unit.clear_turns = 4 if rubble_at(unit.cell).size == 2 else 1
			set_order(unit, UnitState.Order.CLEARING)
			_mark_clear_site(unit)
	if not unit.data.is_mobile():                  # redistribute power and fuel in the network
		var notes := []
		for other in Economy.rebalance(self, unit, notes):
			if other != unit:
				unit_changed.emit(other)
		report_economy(unit.team, notes)
	unit_changed.emit(unit)


func set_order(unit: UnitState, order: UnitState.Order) -> void:
	unit.order = order
	if order != UnitState.Order.CLEARING:
		unit.clear_site = Vector2i(-1, -1)        # tape and cones gone, the bulldozer moves onto its cell
		unit.clear_size = 0


## Clearing bulldozer: remember the heap below it (original StartClearing: tape and cones on
## the heap, for the large one it moves into the middle).
func _mark_clear_site(unit: UnitState) -> void:
	var pile := rubble_at(unit.cell)
	if pile:
		unit.clear_site = pile.cell
		unit.clear_size = pile.size


## Clearing takes turns; once it is done the resources go into the cargo – at most as much
## as fits, the rest is lost (original UnitInfo::SpawnNewUnit for the bulldozer).
func _continue_clearing(unit: UnitState) -> void:
	unit.clear_turns -= 1
	if unit.clear_turns > 0:
		return
	var pile := rubble_at(unit.cell)
	if pile:
		unit.cargo = mini(unit.cargo + pile.amount, unit.data.storage)
		remove_rubble(pile)
	set_order(unit, UnitState.Order.NONE)
	unit_changed.emit(unit)


# --- Allocation (original AllocMenu) ----------------------------------------------------------


## Numbers for the allocation menu of the network this mine belongs to (Economy.allocation).
func allocation(mine: UnitState) -> Dictionary:
	return Economy.allocation(resources, Economy.complex_of(self, mine))


## Set the output of one kind ("raw", "fuel", "gold") in the network of this mine to target –
## only in your own turn, only switched on. Power and fuel are balanced by finish_allocation.
func allocate(mine: UnitState, kind: String, target: int) -> void:
	if mine.team != active_team or mine.unit_id != Economy.MINE or not mine.powered:
		return
	for changed in Economy.set_mining(resources, Economy.complex_of(self, mine), kind, maxi(target, 0)):
		unit_changed.emit(changed)


## Allocation menu closed: balance power and fuel in the network (as when switching).
func finish_allocation(mine: UnitState) -> void:
	var notes := []
	for other in Economy.rebalance(self, mine, notes):
		unit_changed.emit(other)
	report_economy(mine.team, notes)


# --- Start of the match ------------------------------------------------------------------------


## Landing: player on "cell", computer as far away as possible, then distribute the resources.
## As in the original the resources only appear once all landing sites are fixed.
## Afterwards it is the human's turn.
func land(human_team: int, cell: Vector2i, resource_settings: ResourceGenSettings) -> void:
	active_team = human_team
	for player: PlayerSetup in config.players:      # purchase before the game: upgrades and remaining credit
		if player.kind == PlayerSetup.Kind.COMPUTER and player.purchased_units.is_empty():
			ComputerPlayer.purchase(player, config.starting_credit, config.computer_level,
					rng("ai_purchase_%d" % player.team), AiBuilder.map_has_sea(map))
			teams[player.team].set_clan(player.clan)
		for unit_id: String in player.upgrades:
			teams[player.team].apply_upgrade(unit_id, player.upgrades[unit_id])
		if player.credits >= 0:
			teams[player.team].credits = player.credits
	_deploy(human_team, cell)
	var ai_rng := rng("ai_landing")
	for player: PlayerSetup in config.players:
		if player.kind == PlayerSetup.Kind.COMPUTER:
			var taken: Array[Vector2i] = []
			taken.assign(landing_sites.values())
			var site := StartRules.computer_landing(map, taken, ai_rng)
			if site.x >= 0:
				_deploy(player.team, site)

	var sites: Array[Vector2i] = []
	sites.assign(landing_sites.values())
	ResourceAllocator.new(resources, resource_settings, config, rng("resources")).generate(sites)
	derelicts.spawn_all()                             # original: after the resources
	resources.reveal_landing_zone(human_team, cell)
	for unit in units:
		survey(unit)
		if unit.unit_id == Economy.MINE:           # resources are only placed now: split anew
			Economy.set_initial_mining(resources, unit)
	_run_economy(human_team)                       # as in the original: already in the first turn
	_set_phase(Phase.PLAYING)


## Set up the starting equipment: station on the landing site, generator and vehicles in the ring
## beside it – the purchased ones, else the free equipment (computer), with their cargo.
func _deploy(team: int, cell: Vector2i) -> void:
	landing_sites[team] = cell
	spawn(StartRules.STATION, team, cell)
	spawn(StartRules.GENERATOR, team, StartRules.free_ring_cell(map, cell, is_free), true)
	var player: PlayerSetup = config.players[team]
	var loadout := []
	for i in player.purchased_units.size():
		loadout.append([player.purchased_units[i], player.purchased_cargo[i] if i < player.purchased_cargo.size() else 0])
	if loadout.is_empty():
		loadout = StartRules.loadout(teams[team], config.starting_credit)
	for entry: Array in loadout:
		var unit := spawn(entry[0], team, StartRules.free_ring_cell(map, cell, is_free), true)
		unit.cargo = mini(entry[1], unit.data.storage)


# --- Flow: turns and rounds ------------------------------------------------------------------


## Teams that take part, in turn order (ascending).
func playing_teams() -> Array[int]:
	var result: Array[int] = []
	for player: PlayerSetup in config.players:
		if player.kind != PlayerSetup.Kind.NONE:
			result.append(player.team)
	return result


func is_computer(team: int) -> bool:
	return team < config.players.size() and config.players[team].kind == PlayerSetup.Kind.COMPUTER


## Build turns of a type for this team: its values (research "cost" shortens the build time), for the computer
## by difficulty (original BuildMenu_GetTurnsToBuild: beginner × 5/4, master × 4/5, god × 2/3).
@warning_ignore("integer_division")
func build_turns(team: int, unit_id: String) -> int:
	var turns := teams[team].get_stats(unit_id).turns_to_build
	if is_computer(team) and not UnitDatabase.get_unit(unit_id).fixed_turns:
		match config.computer_level:
			0: turns = turns * 5 / 4
			4: turns = (turns * 4 + 2) / 5
			5: turns = (turns * 2 + 1) / 3
	return maxi(1, turns)


## The team's mining in quarters (original Cargo: computer master 5/4, god 6/4).
func mining_factor(team: int) -> int:
	if is_computer(team):
		match config.computer_level:
			4: return 5
			5: return 6
	return 4


## End the active team's turn, the next one moves. If all have moved: new round.
## Started paths are continued afterwards by the display (UnitLayer.continue_paths).
func end_team_turn() -> void:
	if phase != Phase.PLAYING:
		return
	# original GameManager_RefreshOrders: on "End Turn" balance power and fuel,
	# mining only happens at the start of the next own turn
	var notes := []
	for unit in Economy.balance_team(self, active_team, notes):
		unit_changed.emit(unit)
	report_economy(active_team, notes)
	var order := playing_teams()
	var index := order.find(active_team)
	if index == order.size() - 1:
		turn += 1
		turn_started.emit(turn)
	start_team_turn(order[(index + 1) % order.size()])


## Begin a team's turn: its units get new points and shots.
func start_team_turn(team: int) -> void:
	active_team = team
	satellite.tick(team)
	_run_economy(team)
	_score(team)
	research.progress(team)
	_resupply(team)
	var completed := []
	var completed_ids := []                        # what got finished (road & co. are already gone then)
	for unit: UnitState in units.duplicate():      # road & co. appear at once in the process
		if unit.team == team:
			unit.start_turn()
			if unit.data.is_mobile():
				visibility.clear_spotted(unit)
			if unit.disabled_turns > 0:                # disabled: count down the turns, then free again
				unit.disabled_turns -= 1
				if unit.disabled_turns > 0:
					unit.moves_left = 0
					unit.shots = 0
				else:
					visibility.remove_scan(unit)
					visibility.add_scan(unit)
				unit_changed.emit(unit)
			for inside in unit.loaded:
				inside.start_turn()
			if unit.order == UnitState.Order.CLEARING:
				_continue_clearing(unit)
			elif unit.order == UnitState.Order.BUILDING:
				var unit_id := unit.build_unit
				var done := factories.progress(unit) if Construction.is_factory(unit.unit_id) else builders.progress(unit)
				if done:
					completed.append(unit)
					completed_ids.append(unit_id)
	builds_completed.emit(team, completed, completed_ids)   # also when empty: then only "Begin turn N"
	team_turn_started.emit(team)


## Every running eco-sphere brings 1 point per turn (original UnitInfo::UpdateProduction).
func _score(team: int) -> void:
	for unit in units:
		if unit.team == team and unit.unit_id == ECO_SPHERE and unit.powered:
			unit.points += 1
			teams[team].points += 1
			if teams[team].points == 1:
				team_scoring.emit(team)
			unit_changed.emit(unit)


## Buildings in a network supply themselves at the start of the turn (original UnitInfo::Resupply/Regenerate):
## armed ones reload fully for 1 raw material, damaged ones repair themselves with at most 1 raw material
## per turn – only if they have not been hit since the last start of the turn.
func _resupply(team: int) -> void:
	for unit: UnitState in units.duplicate():
		if unit.team != team or unit.data.is_mobile():
			continue
		var changed := false
		if unit.data.weapon and unit.ammo < unit.data.weapon.ammo and workshop.shop_raw(unit) > 0:
			workshop.take_raw(unit, 1)
			unit.ammo = unit.data.weapon.ammo
			changed = true
		if not unit.damaged and unit.hit_points < unit.data.hit_points and workshop.shop_raw(unit) > 0:
			var done := logistics.repair_with(unit, 1)
			if done[0] > 0:
				unit.hit_points += done[0]
				workshop.take_raw(unit, done[1])
				changed = true
		unit.damaged = false
		if changed:
			unit_changed.emit(unit)


## Settle the team's economy (Economy) and report changed buildings.
func _run_economy(team: int) -> void:
	var notes := []
	var credits := teams[team].credits
	for unit in Economy.run_turn(self, team, notes):
		unit_changed.emit(unit)
	report_economy(team, notes)
	if teams[team].credits != credits:
		credits_changed.emit(team, credits, teams[team].credits)


func report_economy(team: int, notes: Array) -> void:
	if not notes.is_empty():
		economy_adjusted.emit(team, notes)


# --- Save game -------------------------------------------------------------------------------


## The whole state of the match for a save game (JSON-friendly).
func to_dict() -> Dictionary:
	var sites := {}
	for team: int in landing_sites:
		sites[str(team)] = SaveCodec.vec(landing_sites[team])
	return {
		"config": config.to_dict(),
		"turn": turn,
		"phase": Phase.keys()[phase],
		"active_team": active_team,
		"landing_sites": sites,
		"next_uid": _next_uid,
		"rubble_rng": str(_rubble_rng.state),         # large number: as text
		"resources": resources.to_dict(),
		"teams": teams.map(func(t: TeamUnits) -> Dictionary: return t.to_dict()),
		"units": units.map(func(u: UnitState) -> Dictionary: return u.to_dict()),
		"rubble": rubble.map(func(r: Rubble) -> Dictionary: return r.to_dict()),
		"known": visibility.known_to_dict(),
		"seen_buildings": visibility.memory_to_dict(),
	}


## Take over a save game. Connect the display first (UnitLayer, RubbleLayer …): units and
## scrap appear here via the same signals as in the game and so get their nodes.
## MatchState must have been created with the save game's config (GameConfig.from_dict).
func load_state(d: Dictionary) -> void:
	turn = int(d.turn)
	phase = Phase.keys().find(d.phase) as Phase
	active_team = int(d.active_team)
	landing_sites.clear()
	for team: String in d.landing_sites:
		landing_sites[int(team)] = SaveCodec.to_vec(d.landing_sites[team])
	_next_uid = int(d.next_uid)
	_rubble_rng.state = int(str(d.rubble_rng))
	resources.load_dict(d.resources)
	for i in mini(teams.size(), d.teams.size()):
		teams[i].load_dict(d.teams[i])
	var by_uid := {}
	loading = true
	for u: Dictionary in d.units:
		var unit := UnitState.new(u.unit_id, teams[int(u.team)].get_stats_for_mark(u.unit_id, int(u.mark)), int(u.team), SaveCodec.to_vec(u.cell))
		unit.load_dict(u)
		if unit.unit_id == Economy.MINE and not u.has("mining"):
			Economy.set_initial_mining(resources, unit)    # save game from before the economy
		by_uid[unit.uid] = unit
		register(unit)
		_load_cargo(unit, u, by_uid)
	for u: Dictionary in d.units:                  # attack targets only once all units are there
		if int(u.attack_target) >= 0:
			by_uid[int(u.uid)].attack_target = by_uid.get(int(u.attack_target))
		if int(u.get("boarding", -1)) >= 0:        # wants to board or pick up
			by_uid[int(u.uid)].boarding = by_uid.get(int(u.boarding))
	visibility.known_from_dict(d.get("known", []), by_uid)
	visibility.memory_from_dict(d.get("seen_buildings", []))
	loading = false
	for r: Dictionary in d.rubble:
		add_rubble(SaveCodec.to_vec(r.cell), int(r.size), int(r.amount), int(r.variant))
	for unit in units:                             # occupy the construction sites again
		if unit.order != UnitState.Order.EXITING:  # in the middle of driving out: game_world finishes the drive
			builders.end_path(unit)                         # older save game with a sign on road & co.
		if unit.at_site():
			builders.reserve_site(unit)
		if unit.order == UnitState.Order.CLEARING:   # the scrap is only placed now: show tape and cones
			_mark_clear_site(unit)
			unit_changed.emit(unit)
	for team in teams.size():                      # satellite in orbit: the whole map again
		if teams[team].satellite_turns > 0:
			visibility.set_sky(team, true)
	phase_changed.emit(phase)


## Loaded units from the save game (not onto the map – they are in the transporter).
func _load_cargo(carrier: UnitState, d: Dictionary, by_uid: Dictionary) -> void:
	for c: Dictionary in d.get("loaded", []):
		var unit := UnitState.new(c.unit_id, teams[int(c.team)].get_stats_for_mark(c.unit_id, int(c.mark)), int(c.team), SaveCodec.to_vec(c.cell))
		unit.load_dict(c)
		by_uid[unit.uid] = unit
		carrier.loaded.append(unit)
		_load_cargo(unit, c, by_uid)


func _set_phase(new_phase: Phase) -> void:
	phase = new_phase
	phase_changed.emit(phase)
