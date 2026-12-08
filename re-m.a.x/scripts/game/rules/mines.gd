class_name Mines
extends RefCounted
## Mines (original UnitInfo::PlaceMine, PickUpMine, Move, Survey_SurveyArea): minelayers lay and
## clear, mine detectors discover enemy mines beside them, whoever drives onto one is hit.
## Where mines lie is kept by the match (MatchState.mine_at).

## Minelayer -> its mine; who discovers enemy mines right beside it (original Survey_SurveyArea)
const MINE_LAYERS := {"mine_layer": "land_mine", "sea_mine_layer": "sea_mine"}
const MINE_DETECTORS := ["surveyor", "mine_layer", "sea_mine_layer", "infiltrator"]

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## "Place" or "Del" in the menu: mode on (2 lay, 1 clear) and right away on the own cell, again: off.
## Returns "" or a reason why it does not work ("empty", "full").
func toggle_laying(unit: UnitState, mode: int) -> String:
	if unit.laying == mode:
		unit.laying = 0
		_m.unit_changed.emit(unit)
		return ""
	if mode == 2 and unit.cargo <= 0:
		return "empty"
	if mode == 1 and unit.cargo >= unit.data.storage:
		return "full"
	unit.laying = mode
	lay_here(unit)
	_m.unit_changed.emit(unit)
	return ""


## Lays or clears on the cell the minelayer stands on. A mine costs 1 raw material, clearing gives it
## back; only own mines can be cleared. Empty or full: the mode ends.
func lay_here(unit: UnitState) -> void:
	var here := _m.mine_at(unit.cell)
	if unit.laying == 2 and here == null and unit.cargo > 0:
		var mine := _m.spawn(MINE_LAYERS[unit.unit_id], unit.team, unit.cell)
		unit.cargo -= 1
		if unit.cargo <= 0:
			unit.laying = 0
		for x in range(-1, 2):                     # surveyors beside it see them at once (original PlaceMine)
			for y in range(-1, 2):
				for other in _m.units_at(unit.cell + Vector2i(x, y)):
					if other.unit_id == "surveyor":
						_m.visibility.reveal(other.team, mine)
	elif unit.laying == 1 and here != null and here.team == unit.team and unit.cargo < unit.data.storage:
		_m.remove(here)
		unit.cargo += 1
		if unit.cargo >= unit.data.storage:
			unit.laying = 0
	_m.unit_changed.emit(unit)


## Surveyor, minelayer and infiltrator discover enemy mines within radius 1.
func spot_mines(unit: UnitState) -> void:
	if unit.unit_id not in MINE_DETECTORS:
		return
	for x in range(-1, 2):
		for y in range(-1, 2):
			var mine := _m.mine_at(unit.cell + Vector2i(x, y))
			if mine and mine.team != unit.team:
				_m.visibility.reveal(unit.team, mine)


## A unit drives onto an enemy mine (not in the air): it explodes and hits it, the move ends.
func check_mine(unit: UnitState) -> void:
	var mine := _m.mine_at(unit.cell)
	if mine == null or mine.team == unit.team or _m.pathfinder.flies(unit):
		return
	unit.path.clear()
	unit.group_speed = 0
	unit.attack_target = null
	var hit := _m.combat.damage(mine, unit)
	_m.destroy(mine)
	_m.mine_exploded.emit(unit.cell)
	unit.hit_points -= hit
	unit.damaged = true
	if unit.hit_points <= 0:
		_m.destroy(unit)
		_m.unit_hit.emit(unit, mine, true)
	else:
		_m.unit_changed.emit(unit)
		_m.unit_hit.emit(unit, mine, false)
