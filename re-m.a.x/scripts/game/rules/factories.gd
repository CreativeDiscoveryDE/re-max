class_name Factories
extends RefCounted
## Factories (original FactoryBuildMenu::Build, UpdateProduction, ActivateUnit): build list with speed and
## repeat, building over turns with raw material from the network, taking the finished unit out.

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## Take over a factory's build list (factory menu "Build"): the first entry is built – if it is
## the same as before, its progress continues. Speed 1/2/4, repeat = append finished entries at the end
## again. The factory switches on (if power or raw material is missing, off again at once – message);
## empty list = building ended, factory off. Returns the turns until the first unit, -1 = not possible.
func set_factory_queue(factory: UnitState, queue: Array[String], rate: int, repeat: bool) -> int:
	if factory.team != _m.active_team or not Construction.is_factory(factory.unit_id) \
			or factory.order == UnitState.Order.BUILD_DONE:
		return -1
	var allowed := Construction.buildable(factory.unit_id).map(func(d: UnitData) -> String: return d.id)
	for id in queue:
		if id not in allowed:
			return -1
	if not queue.is_empty():                       # training hall, launch pad: only ×1
		rate = mini(rate, Construction.max_rate(factory.unit_id, _m.build_turns(factory.team, queue[0]), 32767))
	factory.build_queue = queue.duplicate()
	factory.build_repeat = repeat
	factory.build_rate = rate
	if queue.is_empty():
		factory.build_unit = ""
		factory.build_time = 0
		factory.powered = false
		_m.set_order(factory, UnitState.Order.NONE)
	else:
		if factory.build_unit != queue[0] or factory.order != UnitState.Order.BUILDING:
			factory.build_time = _m.build_turns(factory.team, queue[0])
		factory.build_unit = queue[0]
		factory.powered = true
		_m.set_order(factory, UnitState.Order.BUILDING)
		_m.unit_changed.emit(factory)                 # like switching on: first on, if something is missing, off again at once
	var notes := []
	for other in Economy.rebalance(_m, factory, notes):
		if other != factory:
			_m.unit_changed.emit(other)
	_m.report_economy(factory.team, notes)
	_m.unit_changed.emit(factory)
	if queue.is_empty():
		return 0
	@warning_ignore("integer_division")
	return (factory.build_time + factory.build_rate - 1) / factory.build_rate


## A start of turn in the factory: if it runs (on), building advances by the speed – the raw material
## has already been subtracted by the economy. Stopped (off), the progress stands still.
func progress(factory: UnitState) -> bool:
	if not factory.powered:
		return false
	var rate := Construction.factory_rate(factory)
	var done := factory.build_time <= rate
	factory.build_time = 0 if done else factory.build_time - rate
	if done:
		_m.set_order(factory, UnitState.Order.BUILD_DONE)
	_m.unit_changed.emit(factory)
	return done


## May the factory's finished unit go onto cell? A neighbour cell (also diagonal) it may go onto.
func can_leave(factory: UnitState, cell: Vector2i) -> bool:
	var cells := factory.occupied_cells()
	if cell in cells:
		return false
	var near := false
	for c in cells:
		if absi(c.x - cell.x) <= 1 and absi(c.y - cell.y) <= 1:
			near = true
	if not near:
		return false
	var probe := UnitState.new(factory.build_unit, _m.teams[factory.team].get_stats(factory.build_unit), factory.team, cell)
	if probe.data.target_class() == "air" and _air_start(factory, cell) == Construction.NO_SITE:
		return false                               # aircraft: above the factory there is no room to take off
	return _m.pathfinder.can_enter(probe, cell)


## Cell of the factory above which a new aircraft takes off: the free one closest to cell.
func _air_start(factory: UnitState, cell: Vector2i) -> Vector2i:
	var best := Construction.NO_SITE
	for c in factory.occupied_cells():
		if _m.air_at(c) == null and (best == Construction.NO_SITE \
				or Vector2(c - cell).length_squared() < Vector2(best - cell).length_squared()):
			best = c
	return best


## Take the finished unit out of the factory onto cell (original ActivateUnit): it appears there, the
## factory builds the next entry of the build list (with "Repeat" the finished one moves to the end);
## if the list is empty, it switches off. An aircraft appears above the factory and only then flies
## to cell (the display does that with order_move). As in the original new units have full
## movement points and shots right away. Returns the new unit (null = not possible).
func factory_exit(factory: UnitState, cell: Vector2i) -> UnitState:
	if not _m.builders.can_exit(factory, cell):
		return null
	var unit_id := factory.build_unit
	var air := UnitDatabase.get_unit(unit_id).target_class() == "air"
	var start := _air_start(factory, cell) if air else cell
	var unit := _m.spawn(unit_id, factory.team, start)
	unit.start_turn()
	if air:
		unit.facing = UnitState.direction_of(Vector2(cell - start))
	else:
		unit.facing = UnitState.direction_of(Vector2(cell - factory.cell) - Vector2(0.5, 0.5) * (factory.data.size - 1))
	next_in_queue(factory, unit_id)
	_m.unit_changed.emit(unit)
	return unit


## Take the finished entry from the build list (with "Repeat" append it again) and begin the next
## one; empty list: factory off.
func next_in_queue(factory: UnitState, unit_id: String) -> void:
	if not factory.build_queue.is_empty():
		factory.build_queue.pop_front()
	if factory.build_repeat:
		factory.build_queue.append(unit_id)
	if factory.build_queue.is_empty():
		factory.build_unit = ""
		factory.powered = false
		_m.set_order(factory, UnitState.Order.NONE)
	else:
		factory.build_unit = factory.build_queue[0]
		factory.build_time = _m.build_turns(factory.team, factory.build_unit)
		_m.set_order(factory, UnitState.Order.BUILDING)
	var notes := []
	for other in Economy.rebalance(_m, factory, notes):
		if other != factory:
			_m.unit_changed.emit(other)
	_m.report_economy(factory.team, notes)
	_m.unit_changed.emit(factory)
