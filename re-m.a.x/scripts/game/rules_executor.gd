class_name RulesExecutor
extends TurnExecutor
## Carry out commands without display – at once, only by the rules (tests, AI against AI without a picture).
## Keeps to the same flow as the display (UnitLayer: shoot, react_to, _on_move_finished,
## _fire_if_ready; Unit.drive), only without waiting:
##   - return fire after every move step and every shot (Combat.reactors), one after the other
##   - whoever is moving or shooting right now does not react (display: is_moving / is_firing)
##   - after arrival: land, board, keep firing in attack mode
##   - groups move in turn step by step (display: at the same time); whoever waits for a member
##     that cannot get on any more gives up (display: after GROUP_WAIT seconds)

var _m: MatchState
var _busy := {}                        # UnitState -> true: is moving or shooting right now


func _init(match_state: MatchState) -> void:
	_m = match_state


func drive(unit: UnitState) -> void:
	if unit not in _m.units:
		return
	if unit.landed and not unit.path.is_empty():
		_m.take_off(unit)
	_busy[unit] = true
	while unit in _m.units and _m.step(unit):
		react_to(unit)
	if _m.waits_in_group(unit):
		_m.stop_path(unit)                       # on its own: the member in the way no longer moves
	_busy.erase(unit)
	if unit in _m.units:
		_arrive(unit)


func drive_group(units: Array[UnitState]) -> void:
	var moving: Array[UnitState] = units.filter(func(u: UnitState) -> bool: return u in _m.units)
	for unit in moving:
		if unit.landed and not unit.path.is_empty():
			_m.take_off(unit)
		_busy[unit] = true
	var progressed := true
	while progressed:
		progressed = false
		for unit in moving:
			if unit in _m.units and _m.step(unit):
				progressed = true
				react_to(unit)
	for unit in moving:
		if unit in _m.units and _m.waits_in_group(unit):
			_m.stop_path(unit)
		_busy.erase(unit)
	for unit in moving:
		if unit in _m.units:
			_arrive(unit)


func shoot(attacker: UnitState, target: UnitState) -> bool:
	return _shoot(attacker, target, true)


func _shoot(attacker: UnitState, target: UnitState, provoke: bool) -> bool:
	if _busy.has(attacker) or not _m.combat.can_fire_at(attacker, target):
		return false
	_busy[attacker] = true
	_m.combat.fire(attacker, target)
	if provoke and attacker in _m.units:
		react_to(attacker)
	_busy.erase(attacker)
	return true


func react_to(trigger: UnitState) -> void:
	for unit in _m.combat.reactors(trigger):
		if trigger not in _m.units:
			return                                 # already destroyed
		if not _busy.has(unit):
			_shoot(unit, trigger, true)


func load_into(carrier: UnitState, cargo: UnitState) -> void:
	if _m.logistics.can_load(carrier, cargo):
		_m.logistics.load_unit(carrier, cargo)


func unload(carrier: UnitState, cargo: UnitState, cell: Vector2i) -> void:
	if _m.logistics.unload_unit(carrier, cargo, cell) and not cargo.path.is_empty():
		drive(cargo)                               # aircraft from the hangar flies to its spot


func exit_site(unit: UnitState, cell: Vector2i) -> void:
	if Construction.is_factory(unit.unit_id):
		var built := _m.factories.factory_exit(unit, cell)
		if built and built.cell != cell and _m.order_move(built, cell):
			drive(built)                           # aircraft: out of the factory
		return
	if not _m.builders.exit_build(unit, cell):
		return
	drive(unit)
	_m.builders.finish_exit(unit)


func drive_auto(team: int) -> void:
	for unit: UnitState in _m.units.duplicate():
		if unit.team == team and unit in _m.units and unit.order == UnitState.Order.AUTO_SURVEY:
			_m.auto_survey.plan(unit)
			if not unit.path.is_empty():
				drive(unit)


## After the move (display: UnitLayer._on_move_finished): land above the own pad, else
## board or pick up, then in attack mode all shots at the target.
func _arrive(unit: UnitState) -> void:
	if _m.can_land(unit):
		_m.land_aircraft(unit)
		return
	var pair := _m.logistics.boarding_pair(unit)
	if not pair.is_empty():
		load_into(pair[0], pair[1])
	var target := unit.attack_target
	if target == null or not _m.combat.in_range(unit, target):
		return
	while unit.attack_target == target and _m.combat.can_fire_at(unit, target):
		if not shoot(unit, target):
			break
