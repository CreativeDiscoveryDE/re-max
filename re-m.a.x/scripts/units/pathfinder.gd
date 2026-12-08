class_name Pathfinder
extends AStarGrid2D
## Pathfinding for all mobile units – written once, only reads the
## values of the respective unit (MovementData).
##
## Costs in quarter points so that everything stays an integer:
##   straight 4 (= 1 point), diagonal 6 (= 1.5), air units always 4.
##   Road halves it for land vehicles (2 / 3); land vehicles that may go into the water (engineer,
##   constructor, scout, personnel carrier – not the surveyor) pay three times as much on water
##   (12 / 18), normal on a water platform – original Access_IsAccessible +
##   Paths_CalculateStep.
## A cell is drivable if the terrain fits and no other unit stands there.
## Ground level (road, water platform): a water platform turns the cell into land –
## land vehicles may go onto it, ships no longer. A bridge is land for land vehicles (at half
## cost like a road), for ships the cell stays water – they pass below it.

const STRAIGHT := 4
const DIAGONAL := 6

var _map: MapData
var _blocker: Callable           # (UnitState, Vector2i) -> who stands in the way there, or null
## (team, UnitState) -> does the team know this unit? The pathfinding plans through unknown enemies –
## only while moving does the unit run into them (original Access_IsAccessible: IsVisibleToTeam)
var knows: Callable
var _platform: Callable          # (Vector2i) -> water platform on the cell, or null
var _road: Callable              # (Vector2i) -> road on the cell, or null
var _bridge: Callable            # (Vector2i) -> bridge on the cell, or null
## () -> cells on which something lies that changes the pathfinding: units (ground and air),
## roads, platforms, bridges. All other cells only depend on the terrain.
var special_cells: Callable
var _unit: UnitState             # for whom the search is running right now

## Compute faster (_prepare): blocks and costs per cell as an array (index y * width + x).
## For cells with nothing special they are fixed – computed once per terrain kind (_base_solid,
## _base_cost); only the special cells are redetermined per search with can_plan/cell_cost.
var _base_solid := {}            # key of the terrain rules -> PackedByteArray (1 = blocked)
var _base_cost := {}             # true = amphibious (water 12), false = 4 everywhere -> PackedByteArray
var _solid := PackedByteArray()  # blocks of the running search
var _cost := PackedByteArray()   # straight step costs of the running search
var _applied := PackedByteArray()   # what AStarGrid2D currently knows as blocked


## blocker: function that returns for a unit and a cell who stands there on its level
## (aircraft and ground units do not block each other).
## platform, road: functions that return the water platform or road for a cell (or null).
func _init(map: MapData, blocker: Callable, platform: Callable, road: Callable, bridge: Callable) -> void:
	_map = map
	_blocker = blocker
	_platform = platform
	_road = road
	_bridge = bridge
	region = Rect2i(Vector2i.ZERO, map.size)
	diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	update()
	_applied.resize(map.size.x * map.size.y)    # everything free, as after update()


## Path from the unit to the target, without the starting cell. Empty if there is none.
## from: another starting cell than the unit's (for planning several sections).
## passable: units that are not in the way while searching (group: they set off themselves at once).
func find_path(unit: UnitState, target: Vector2i, from := Vector2i(-1, -1),
		passable: Array[UnitState] = []) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if from == Vector2i(-1, -1):
		from = unit.cell
	if not is_in_boundsv(target) or target == from:
		return result
	if flies(unit):
		var line := _air_line(unit, from, target)
		if not line.is_empty():
			return line
	_prepare(unit, passable)
	_solid[_index(from)] = 0
	if _solid[_index(target)]:
		return result
	# fix for this unit which cells are blocked – only what has changed
	var width := region.size.x
	for i in _solid.size():
		if _solid[i] != _applied[i]:
			@warning_ignore("integer_division")
			set_point_solid(Vector2i(i % width, i / width), _solid[i] == 1)
	_applied = _solid.duplicate()
	result.assign(get_id_path(from, target))
	if not result.is_empty():
		result.pop_front()                        # leave out the starting cell
	return result


## Cheapest path into range of a target (attack): spreads out from the vehicle by cost
## (Dijkstra) and stops at the first cell in the range circle – at equal cost the one
## farthest from the target. Empty if the unit is already in range or there is none.
## Why not A* to the target and cut it off there: approached diagonally the A* path often enters the
## circle late – the unit would drive closer than needed and pay more points.
func find_path_into_range(unit: UnitState, target: Vector2i, attack_range: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var r2 := attack_range * attack_range
	if (target - unit.cell).length_squared() <= r2:
		return result
	if flies(unit):
		# straight towards the target, up to the first cell in the circle
		var line := _air_line(unit, unit.cell, target, attack_range)
		if not line.is_empty():
			return line
	_prepare(unit, [])
	var width := region.size.x
	var height := region.size.y
	var diagonal_steps := not flies(unit)
	var cost := PackedInt32Array()                  # cell -> cheapest known cost
	cost.resize(width * height)
	cost.fill(1 << 30)
	var parent := PackedInt32Array()                # cell -> predecessor on the path
	parent.resize(width * height)
	var buckets := {0: [_index(unit.cell)]}         # cost -> cells (costs are small integers)
	cost[_index(unit.cell)] = 0
	var current := 0
	var max_cost := 4 * DIAGONAL * (region.size.x + region.size.y)
	while current <= max_cost:
		var best := -1
		var best_d2 := -1
		for i: int in buckets.get(current, []):
			if cost[i] != current:
				continue                            # reached more cheaply meanwhile
			@warning_ignore("integer_division")
			var cell := Vector2i(i % width, i / width)
			var d2 := (target - cell).length_squared()
			if d2 <= r2:
				if best < 0 or d2 > best_d2:
					best = i
					best_d2 = d2
				continue
			for d in UnitState.DIRECTIONS:
				var next: Vector2i = cell + d
				if next.x < 0 or next.y < 0 or next.x >= width or next.y >= height:
					continue
				var j := next.y * width + next.x
				if _solid[j] and next != unit.cell:
					continue
				var step := _cost[j]
				if diagonal_steps and d.x != 0 and d.y != 0:
					@warning_ignore("integer_division")
					step = step * 3 / 2
				var c := current + step
				if c < cost[j]:
					cost[j] = c
					parent[j] = i
					buckets.get_or_add(c, []).append(j)
		if best >= 0:
			var start := _index(unit.cell)
			while best != start:
				@warning_ignore("integer_division")
				result.push_front(Vector2i(best % width, best / width))
				best = parent[best]
			return result
		buckets.erase(current)
		if buckets.is_empty():
			break
		current += 1
	return result


## Blocks (_solid) and costs (_cost) for this unit: fixed values per terrain kind, plus the
## special cells (special_cells) with exactly the same rules as can_plan/_passes/cell_cost.
func _prepare(unit: UnitState, passable: Array[UnitState]) -> void:
	_unit = unit
	if not unit.data.is_mobile():                  # buildings do not move
		_solid.resize(_map.terrain.size())
		_solid.fill(1)
		return
	var movement := unit.data.movement
	var key := ""
	for t in [MapData.Terrain.LAND, MapData.Terrain.WATER, MapData.Terrain.SHORE, MapData.Terrain.BLOCKED]:
		key += "1" if movement.can_enter(t) else "0"
	if not _base_solid.has(key):
		var base := PackedByteArray()
		base.resize(_map.terrain.size())
		for i in base.size():
			base[i] = 0 if movement.can_enter(_map.terrain[i] as MapData.Terrain) else 1
		_base_solid[key] = base
	var amphibious := not flies(unit) and movement.terrain != MovementData.TerrainType.WATER \
			and movement.is_amphibious() and unit.unit_id != "surveyor"
	if not _base_cost.has(amphibious):
		var base := PackedByteArray()
		base.resize(_map.terrain.size())
		for i in base.size():
			base[i] = STRAIGHT * 3 if amphibious and _map.terrain[i] == MapData.Terrain.WATER else STRAIGHT
		_base_cost[amphibious] = base
	_solid = _base_solid[key].duplicate()
	_cost = _base_cost[amphibious].duplicate()
	if special_cells.is_valid():
		for cell: Vector2i in special_cells.call():
			var i := _index(cell)
			_solid[i] = 1 if not can_plan(unit, cell) and not _passes(unit, cell, passable) else 0
			_cost[i] = cell_cost(unit, cell)


func _index(cell: Vector2i) -> int:
	return cell.y * region.size.x + cell.x


## Aircraft fly as in the original (AirPath) in a straight line to the target: the cells along
## the line, diagonal and straight steps spread evenly – no kink.
## attack_range ≥ 0: stop at the spot where the line enters the range circle.
## Other aircraft on the way do not matter, they are flown over (MatchState.step). Empty if the
## last cell is occupied – the aircraft has to stop there after all – then a search is made.
func _air_line(unit: UnitState, from: Vector2i, target: Vector2i, attack_range := -1) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell in line_cells(from, target):
		if not is_in_boundsv(cell) or not unit.data.movement.can_enter(terrain_at(cell, unit)):
			return [] as Array[Vector2i]
		result.append(cell)
		if attack_range >= 0 and (target - cell).length_squared() <= attack_range * attack_range:
			break
	if not result.is_empty() and not can_plan(unit, result.back()):
		return [] as Array[Vector2i]
	return result


## The cells of the straight line (without the starting cell) – pure geometry, without blocks:
## step i lies on the point line_point(from, to, i), rounded.
static func line_cells(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for i in range(1, line_steps(from, to) + 1):
		result.append(Vector2i(line_point(from, to, i).round()))
	return result


## Steps of the line: one per cell in the longer direction.
static func line_steps(from: Vector2i, to: Vector2i) -> int:
	var d := (to - from).abs()
	return maxi(d.x, d.y)


## Point after "step" steps on the line, in cell coordinates with decimals.
static func line_point(from: Vector2i, to: Vector2i, step: int) -> Vector2:
	return Vector2(from).lerp(Vector2(to), step / float(line_steps(from, to)))


func flies(unit: UnitState) -> bool:
	return unit.data.movement.terrain == MovementData.TerrainType.AIR


## May the unit go onto this cell?
func can_enter(unit: UnitState, cell: Vector2i) -> bool:
	if not is_in_boundsv(cell) or not unit.data.is_mobile():
		return false
	if not unit.data.movement.can_enter(terrain_at(cell, unit)):
		return false
	var other: UnitState = _blocker.call(unit, cell)
	return other == null or other == unit


## May the unit go onto this cell by its knowledge? Like can_enter, but enemies its team
## does not know are not in the way.
func can_plan(unit: UnitState, cell: Vector2i) -> bool:
	if not is_in_boundsv(cell) or not unit.data.is_mobile():
		return false
	if not unit.data.movement.can_enter(terrain_at(cell, unit)):
		return false
	var other: UnitState = _blocker.call(unit, cell)
	return other == null or other == unit or (knows.is_valid() and not knows.call(unit.team, other))


## Does only a unit from passable stand on the cell, and does the terrain fit?
func _passes(unit: UnitState, cell: Vector2i, passable: Array[UnitState]) -> bool:
	if passable.is_empty() or not unit.data.movement.can_enter(terrain_at(cell, unit)):
		return false
	return _blocker.call(unit, cell) in passable


## Terrain as a unit experiences it (original Access_GetModifiedSurfaceType): on a
## water platform land, on a bridge land – except for ships (unit = null: like a land vehicle).
func terrain_at(cell: Vector2i, unit: UnitState = null) -> MapData.Terrain:
	if _platform.call(cell):
		return MapData.Terrain.LAND
	if _bridge.call(cell) and (unit == null or unit.data.movement == null
			or unit.data.movement.terrain != MovementData.TerrainType.WATER):
		return MapData.Terrain.LAND
	return _map.get_terrain(cell)


## Cost of a step to the neighbour cell in quarter points: what the target cell costs (cell_cost),
## diagonally one and a half times that.
func step_cost(unit: UnitState, from: Vector2i, to: Vector2i) -> int:
	var cost := cell_cost(unit, to)
	var diagonal := from.x != to.x and from.y != to.y and not flies(unit)
	@warning_ignore("integer_division")
	return cost * 3 / 2 if diagonal else cost


## What a straight step onto this cell costs: 4 normally, 2 on the road (land vehicles),
## 12 on water for amphibious land vehicles except the surveyor.
func cell_cost(unit: UnitState, cell: Vector2i) -> int:
	if flies(unit) or unit.data.movement.terrain == MovementData.TerrainType.WATER:
		return STRAIGHT
	if _road.call(cell) or _bridge.call(cell):        # bridge: like road (original: cost 2)
		@warning_ignore("integer_division")
		return STRAIGHT / 2
	if unit.data.movement.is_amphibious() and unit.unit_id != "surveyor" \
			and terrain_at(cell, unit) == MapData.Terrain.WATER:
		return STRAIGHT * 3
	return STRAIGHT


## Cost of a whole path from the unit's starting cell.
func path_cost(unit: UnitState, path: Array[Vector2i]) -> int:
	var total := 0
	var from := unit.cell
	for cell in path:
		total += step_cost(unit, from, cell)
		from = cell
	return total


# --- Called by AStarGrid2D ----------------------------------------------------

func _compute_cost(from_id: Vector2i, to_id: Vector2i) -> float:
	var cost := _cost[to_id.y * region.size.x + to_id.x]   # like step_cost, from _prepare
	if from_id.x != to_id.x and from_id.y != to_id.y and not flies(_unit):
		@warning_ignore("integer_division")
		return cost * 3 / 2
	return cost


## Estimate up to the target: as many diagonals as possible, the rest straight.
func _estimate_cost(from_id: Vector2i, to_id: Vector2i) -> float:
	var d := (to_id - from_id).abs()
	if _unit and flies(_unit):
		return STRAIGHT * maxi(d.x, d.y)
	# never overestimate (else A* does not find the cheapest path): as if there were road everywhere
	@warning_ignore("integer_division")
	return (DIAGONAL * mini(d.x, d.y) + STRAIGHT * absi(d.x - d.y)) / 2
