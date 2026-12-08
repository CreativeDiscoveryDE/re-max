class_name AutoSurvey
extends RefCounted
## Auto survey: the surveyor drives a spiral anticlockwise around its starting point, lanes as far
## apart as it can see; it skips places already surveyed.

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## Plans this turn's path for a unit with auto survey: along a spiral
## anticlockwise around the starting point, lanes as far apart as the unit sees
## (survey 1 = 3×3 cells -> distance 3). Spiral points whose surroundings are already
## surveyed or that the unit cannot enter are skipped; A* drives around
## obstacles. Only as far as the points reach is planned.
## If the spiral is larger than the map, the order ends.
func plan(unit: UnitState) -> void:
	var spacing := unit.data.survey * 2 + 1
	var spiral := _spiral(unit.auto_origin, spacing, maxi(_m.map.size.x, _m.map.size.y) * 2 + spacing)
	var from := unit.cell
	var cost := 0
	var path: Array[Vector2i] = []
	var i := unit.auto_index
	var reach := _reachable(unit)
	while i < spiral.size() and cost < unit.moves_left:
		var target := spiral[i]
		i += 1
		if target == from or not reach.has(target) or not _needs_survey(unit, target) \
				or not _m.pathfinder.can_enter(unit, target):
			continue
		var leg: Array[Vector2i] = []
		var d := (target - from).abs()
		if maxi(d.x, d.y) == 1:                        # neighbour cell: no A* needed
			leg.append(target)
		else:
			leg = _m.pathfinder.find_path(unit, target, from)
		if leg.is_empty():
			continue                                   # not reachable – next point
		for c in leg:
			cost += _m.pathfinder.step_cost(unit, from, c)
			from = c
		path.append_array(leg)
		unit.auto_index = i - 1                        # continue checking here next time
	_m.set_path(unit, path, from)
	if path.is_empty() and i >= spiral.size():
		_m.set_order(unit, UnitState.Order.NONE)         # everything reachable has been surveyed
		_m.unit_changed.emit(unit)


## Cells the unit can reach from its spot (by its knowledge). Without this
## preselection every unsurveyed spiral point beyond water or mountains started a
## vain path search across the whole map – on large maps many seconds at a stretch.
func _reachable(unit: UnitState) -> Dictionary:
	var cells := {unit.cell: true}
	var todo: Array[Vector2i] = [unit.cell]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for y in range(-1, 2):
			for x in range(-1, 2):
				var n := c + Vector2i(x, y)
				if not cells.has(n) and _m.pathfinder.can_plan(unit, n):
					cells[n] = true
					todo.append(n)
	return cells


## Is there still something unsurveyed around this cell (survey range)?
func _needs_survey(unit: UnitState, cell: Vector2i) -> bool:
	var r := unit.data.survey
	for y in range(cell.y - r, cell.y + r + 1):
		for x in range(cell.x - r, cell.x + r + 1):
			var c := Vector2i(x, y)
			if _m.map.has_cell(c) and not _m.resources.is_explored(unit.team, c):
				return true
	return false


## Cells of an angular spiral anticlockwise: up, left, down, right, with growing
## legs (1, 1, 2, 2, 3, 3 … times spacing). Ends when a leg gets longer than
## max_leg. Cells outside the map stay in (they are skipped while planning).
@warning_ignore("integer_division")
static func _spiral(origin: Vector2i, spacing: int, max_leg: int) -> Array[Vector2i]:
	const TURN_LEFT: Array[Vector2i] = [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 0)]
	var cells: Array[Vector2i] = []
	var c := origin
	var leg := 0
	while true:
		var length := (leg / 2 + 1) * spacing
		if length > max_leg:
			break
		var dir := TURN_LEFT[leg % 4]
		for _i in length:
			c += dir
			cells.append(c)
		leg += 1
	return cells
