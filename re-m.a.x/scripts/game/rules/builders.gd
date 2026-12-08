class_name Builders
extends RefCounted
## Building with constructor and engineer (original MobileBuildMenu::Build, UnitsManager_BuildNext):
## choice from the build menu, construction site, building over turns with raw material from the cargo, driving out,
## path building (road, platform …) and cancelling. What may be built where: Construction.

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## Does the team already have a rocket launch pad – standing, under construction or chosen (except by except)?
func has_launch_pad(team: int, except: UnitState = null) -> bool:
	for unit in _m.units:
		if unit.team == team and unit != except and (unit.unit_id == Construction.LAUNCH_PAD
				or (unit.build_unit == Construction.LAUNCH_PAD and not Construction.is_factory(unit.unit_id))):
			return true
	return false


## Take over the choice from the build menu. At speed ×1 the stock must suffice for the whole building,
## otherwise nothing (original warning "Not enough material"). Returns whether it worked.
## Part A: only remember – construction site and building over turns come afterwards.
func choose_build(builder: UnitState, unit_id: String, rate: int, path := false) -> bool:
	if builder.team != _m.active_team or UnitDatabase.get_unit(unit_id) not in Construction.buildable(builder.unit_id):
		return false
	if unit_id == Construction.LAUNCH_PAD and has_launch_pad(builder.team, builder):
		return false                               # launch pad only once per team
	var turns := _m.build_turns(builder.team, unit_id)
	rate = mini(rate, Construction.max_rate(builder.unit_id, turns, builder.cargo))
	if rate == 1 and builder.cargo < Construction.raw_per_turn(builder.unit_id, 1) * turns:
		return false
	builder.build_unit = unit_id
	builder.build_rate = rate
	builder.build_path = path
	builder.build_site = Construction.NO_SITE
	builder.build_target = Construction.NO_SITE
	_m.unit_changed.emit(builder)
	return true


## Fix the construction site (click into the tape; engineer: its own cell). Returns the turns until
## completion, -1 = not possible. Part B: only remember – building happens with part C.
func choose_site(builder: UnitState, site: Vector2i) -> int:
	if builder.team != _m.active_team or builder.build_unit == "":
		return -1
	var valid: bool
	if builder.build_path:
		valid = (site.x == builder.cell.x or site.y == builder.cell.y) \
				and Construction.can_place(_m, builder.build_unit, site, builder)
	elif Construction.needs_tape(builder.build_unit, false):
		var size := UnitDatabase.get_unit(builder.build_unit).size
		valid = Rect2i(site, Vector2i(size, size)).has_point(builder.cell) \
				and Construction.can_place(_m, builder.build_unit, site, builder)
	else:
		valid = site == builder.cell and Construction.can_place(_m, builder.build_unit, site, builder)
	if not valid:
		return -1
	builder.build_site = site
	builder.build_target = Construction.NO_SITE
	if builder.build_path:
		# original: remember the target (move_to_grid), the cell it is building on right now gets blocked
		builder.build_target = site
		builder.build_site = builder.cell
	elif UnitDatabase.get_unit(builder.build_unit).size > 1:
		# Original (PositionInTape): diagonally onto the middle, there one more eighth turn –
		# while building it always stands vertical or horizontal
		var inward := Vector2i(1 if builder.cell.x == site.x else -1, 1 if builder.cell.y == site.y else -1)
		builder.facing = (UnitState.DIRECTIONS.find(inward) + 1) % 8
	builder.build_time = _m.build_turns(builder.team, builder.build_unit)
	builder.path.clear()
	builder.attack_target = null
	_m.set_order(builder, UnitState.Order.BUILDING)
	reserve_site(builder)
	_m.unit_changed.emit(builder)
	return Construction.remaining_turns(builder)


## Occupy the construction site: its cells point to the builder – nobody drives onto them, a click
## on them selects it (original: tape and cones lie there as units of their own).
func reserve_site(builder: UnitState) -> void:
	if builder.build_site == Construction.NO_SITE:     # factory: builds inside itself, no construction site
		return
	for c in Construction.site_cells(builder):
		_m.claim_ground(c, builder)


func release_site(builder: UnitState) -> void:
	if builder.build_site == Construction.NO_SITE:
		return
	for c in Construction.site_cells(builder):
		if c != builder.cell:
			_m.free_ground(c, builder)


## A start of turn on the construction site (original UpdateProduction + SpawnNewUnits): subtract raw material
## for the speed – if it does not suffice, slower –, count down the build turns.
## Returns whether the building is done now.
func progress(builder: UnitState) -> bool:
	var rate := mini(builder.build_rate, Construction.max_rate(builder.unit_id, builder.build_time, builder.cargo))
	builder.build_rate = rate
	builder.cargo = maxi(0, builder.cargo - Construction.raw_per_turn(builder.unit_id, rate))
	var done := builder.build_time <= rate
	if done:
		builder.build_time = 0
		_m.set_order(builder, UnitState.Order.BUILD_DONE)
		var go_on := not next_path(builder).is_empty()
		if not go_on:
			builder.build_target = Construction.NO_SITE   # the path ends here: sign, out by hand
		if Construction.is_instant(builder.build_unit):
			# road, platform: active at once, the builder stands on it and stays (original Build)
			var built := _m.spawn(builder.build_unit, builder.team, builder.build_site)
			if built.data.connector_frame > 0:     # connector: networks grow together
				var notes := []
				for other in Economy.rebalance(_m, built, notes):
					if other != built:
						_m.unit_changed.emit(other)
				_m.report_economy(builder.team, notes)
			if not go_on:
				end_path(builder)
	else:
		builder.build_time -= rate
	_m.unit_changed.emit(builder)
	return done


## Engineer's path (original UnitsManager_BuildNext): after a finished cell it goes on towards the
## target – if the target has not been reached yet and the raw material suffices for the whole next building.
## If the next cell is already built on (e.g. a crossing row of platforms), it drives over it
## to the first cell on which it can build again. Returns the way there (last
## cell = new construction site); empty if it does not go on – then it stays put and is driven
## out by hand. Nothing may stand in the way.
func next_path(builder: UnitState) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if builder.order != UnitState.Order.BUILD_DONE or not builder.build_path \
			or builder.build_target == Construction.NO_SITE or builder.build_target == builder.cell:
		return result
	if builder.cargo < Construction.raw_per_turn(builder.unit_id, 1) * _m.build_turns(builder.team, builder.build_unit):
		return result
	var step := (builder.build_target - builder.cell).sign()
	var cell := builder.cell
	while cell != builder.build_target:
		cell += step
		if result.is_empty() and not can_exit(builder, cell):
			return [] as Array[Vector2i]
		if not result.is_empty() and not _m.pathfinder.can_enter(builder, cell):
			return [] as Array[Vector2i]
		result.append(cell)
		if Construction.can_place(_m, builder.build_unit, cell, builder):
			return result
		if not _has_built(cell, builder.build_unit, builder.team):
			return [] as Array[Vector2i]           # not buildable and not already built: end
	return [] as Array[Vector2i]                   # nothing more to build up to the target


## The building is done and it does not go on (single cell, target reached, raw material, cell occupied,
## e.g. a second engineer from the other side): road & co. already stand, so the engineer
## is simply done, without a sign (original ClearBuildListAndPath). Only a building that only when
## driving out, keeps waiting.
func end_path(builder: UnitState) -> void:
	if builder.order != UnitState.Order.BUILD_DONE or builder.build_unit == "" \
			or Construction.is_factory(builder.unit_id):
		return
	builder.build_target = Construction.NO_SITE
	if Construction.is_instant(builder.build_unit):
		release_site(builder)
		builder.build_unit = ""
		builder.build_site = Construction.NO_SITE
		builder.build_path = false
		_m.set_order(builder, UnitState.Order.NONE)
	_m.unit_changed.emit(builder)


## Does an own unit of this kind (road, platform, building) already stand on the cell?
func _has_built(cell: Vector2i, unit_id: String, team: int) -> bool:
	for unit in _m.units_at(cell):
		if unit.unit_id == unit_id and unit.team == team:
			return true
	return false


## May the finished builder drive out onto cell? A free neighbour cell of the construction site
## (also diagonal) that it can drive onto (original GetBuilderUnitCursor / CURSOR_ACTIVATE).
func can_exit(builder: UnitState, cell: Vector2i) -> bool:
	if builder.order != UnitState.Order.BUILD_DONE or builder.team != _m.active_team:
		return false
	if builder.unit_id == Construction.LAUNCH_PAD:
		return false                               # the rocket does not drive out, it is launched
	if Construction.is_factory(builder.unit_id):
		return _m.factories.can_leave(builder, cell)
	var cells := Construction.site_cells(builder)
	if cell in cells:
		return false
	var near := false
	for c in cells:
		if absi(c.x - cell.x) <= 1 and absi(c.y - cell.y) <= 1:
			near = true
	return near and _m.pathfinder.can_enter(builder, cell)


## Begin driving out (original ORDER_ACTIVATE): the builder moves into the cell of the construction site
## closest to cell and has cell as its path – the drive itself (Unit.leave_site) is a
## normal step with points. The construction site stays occupied until finish_exit places the building.
## further: further cells afterwards (path building over things already built).
func exit_build(builder: UnitState, cell: Vector2i, further: Array[Vector2i] = []) -> bool:
	if not can_exit(builder, cell):
		return false
	var inner := builder.cell
	for c in Construction.site_cells(builder):
		if absi(c.x - cell.x) <= 1 and absi(c.y - cell.y) <= 1:
			inner = c
			if c.x == cell.x or c.y == cell.y:
				break                              # straight out rather than diagonally
	var from := builder.cell
	var old_scan := _m.visibility.scan_of(builder)
	builder.cell = inner                           # the cell already belongs to the construction site (_ground points to it)
	_m.visibility.move_unit(builder, old_scan)
	builder.path.assign([cell] + further)
	_m.set_order(builder, UnitState.Order.EXITING)
	if inner != from:
		_m.unit_moved.emit(builder, from, inner)
	_m.unit_changed.emit(builder)
	return true


## The builder has left the construction site: construction site free, the building appears and belongs
## to the network at once. Returns the building (null if the builder was destroyed on the way).
## Path building: once it has arrived at the next cell, the next building starts there at once.
func finish_exit(builder: UnitState) -> UnitState:
	if builder.order != UnitState.Order.EXITING or builder not in _m.units:
		return null
	if builder.cell in Construction.site_cells(builder):   # did not get out: keeps waiting
		builder.path.clear()
		_m.set_order(builder, UnitState.Order.BUILD_DONE)
		end_path(builder)
		_m.unit_changed.emit(builder)
		return null
	release_site(builder)
	var unit_id := builder.build_unit
	var site := builder.build_site
	var go_on := builder.build_path and builder.build_target != Construction.NO_SITE and builder.path.is_empty()
	builder.build_unit = ""
	builder.build_site = Construction.NO_SITE
	builder.path.clear()
	_m.set_order(builder, UnitState.Order.NONE)
	var building: UnitState = null
	if not Construction.is_instant(unit_id):           # road & co. already stand
		building = _m.spawn(unit_id, builder.team, site)
		for c in building.occupied_cells():            # the road below disappears (original BuildingReady)
			for under: UnitState in [_m.road_at(c), _m.connector_at(c)]:
				if under:
					_m.remove(under)
	if go_on and Construction.can_place(_m, unit_id, builder.cell, builder):
		builder.build_unit = unit_id
		builder.build_site = builder.cell
		builder.build_time = _m.build_turns(builder.team, unit_id)
		_m.set_order(builder, UnitState.Order.BUILDING)
		reserve_site(builder)
	else:
		builder.build_path = false
		builder.build_target = Construction.NO_SITE
	_m.unit_changed.emit(builder)
	if building:
		var notes := []
		for other in Economy.rebalance(_m, building, notes):
			if other != building:
				_m.unit_changed.emit(other)
		_m.report_economy(builder.team, notes)
		_m.unit_changed.emit(building)
	return building


## Construction site choice cancelled or STOP while building (original CancelBuilding): the choice expires,
## a running construction is lost – including the raw material used. Tape, cones and slab disappear,
## the constructor moves from the middle back onto its cell.
func cancel_build(builder: UnitState) -> void:
	if builder.order == UnitState.Order.BUILDING:
		release_site(builder)
		builder.build_time = 0
		_m.set_order(builder, UnitState.Order.NONE)
	builder.build_unit = ""
	builder.build_site = Construction.NO_SITE
	builder.build_target = Construction.NO_SITE
	_m.unit_changed.emit(builder)
