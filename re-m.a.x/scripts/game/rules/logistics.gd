class_name Logistics
extends RefCounted
## Logistics: exchange raw material, fuel and gold (original GameManager_TransferCargo, TransferMenu),
## reload and repair from the own cargo (GameManager_ReloadUnit/RepairUnit, UnitInfo::Reload/
## Repair) and load and unload units into transporter, depot, hangar and dock.

## Transporters (the infiltrator only steals them empty)
const TRANSPORTS := ["personnel_carrier", "sea_transport", "air_transport"]
## Who reloads or repairs – raw material from the own cargo (original Popup_InitReloaders/InitRepair)
const RELOADERS := ["supply_truck"]
const REPAIRERS := ["repair_unit"]
## Who loads whom: target kind of the unit, only these (empty = all), not these. Original:
## sea transport any land unit, air transport land units, personnel carrier only
## infantry and infiltrator; depot land units except infantry/infiltrator (those belong in the
## barracks), hangar aircraft, dock ships (amphibious units count as land).
const CARRIERS := {
	"sea_transport": ["land", [], []],
	"air_transport": ["land", [], []],
	"personnel_carrier": ["land", ["infantry", "infiltrator"], []],
	"depot": ["land", [], ["infantry", "infiltrator"]],
	"barracks": ["land", ["infantry", "infiltrator"], []],
	"hangar": ["air", [], []],
	"dock": ["sea", [], []],
}
const CARGO_KINDS := ["raw", "fuel", "gold"]

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## Can the unit give/take raw material, fuel or gold ("x-fer" button)?
func can_transfer(unit: UnitState) -> bool:
	return unit.data.cargo_type in CARGO_KINDS and unit.data.storage > 0 \
			and unit.order != UnitState.Order.CLEARING and not unit.at_site()


## May source exchange with target? Own unit with the same kind of cargo that is not clearing –
## or (vehicle at a building) a building in whose network a storage of this kind stands.
## The target must stand next to the source, for a building next to its network.
func is_transfer_target(source: UnitState, target: UnitState) -> bool:
	if target == source or target.team != source.team \
			or target.order == UnitState.Order.CLEARING or target.at_site():
		return false
	var kind := source.data.cargo_type
	if target.data.cargo_type != kind or target.data.storage == 0:
		if not source.data.is_mobile() or target.data.is_mobile() or _cargo_pool(target, source, kind).is_empty():
			return false
	var near: Array = [source] if source.data.is_mobile() else Economy.complex_of(_m, source)
	for unit: UnitState in near:
		if _m.touching(unit, target):
			return true
	return false


## For the dialog: per side [stock, room] – for buildings the network (all storages of this kind),
## unless both belong to the same network (original TransferMenu_GetUnitCargoInfo).
func transfer_amounts(source: UnitState, target: UnitState) -> Dictionary:
	var kind := source.data.cargo_type
	return {"source": _pool_amounts(_cargo_pool(source, target, kind)),
			"target": _pool_amounts(_cargo_pool(target, source, kind))}


## Carry out the transfer: amount > 0 from source to target, < 0 back. At most what is there and
## fits in. Returns the amount actually moved (with sign).
func transfer(source: UnitState, target: UnitState, amount: int) -> int:
	if source.team != _m.active_team or not is_transfer_target(source, target):
		return 0
	var kind := source.data.cargo_type
	var from := _cargo_pool(source, target, kind)
	var to := _cargo_pool(target, source, kind)
	if amount < 0:
		var swap := from
		from = to
		to = swap
	var have: Array = _pool_amounts(from)
	var room: Array = _pool_amounts(to)
	var moved := mini(absi(amount), mini(have[0], room[1] - room[0]))
	var changed := {}
	var left := moved
	for unit: UnitState in from:                   # take out, storage by storage
		var take := mini(left, unit.cargo)
		if take > 0:
			unit.cargo -= take
			left -= take
			changed[unit] = true
	left = moved
	for unit: UnitState in to:                     # store until the storages are full
		var put := mini(left, unit.data.storage - unit.cargo)
		if put > 0:
			unit.cargo += put
			left -= put
			changed[unit] = true
	for unit: UnitState in changed:
		_m.unit_changed.emit(unit)
	return moved if amount >= 0 else -moved


## Who holds cargo for unit in a transfer with other: a vehicle itself; a building the storages
## of this kind in its network (only itself if other belongs to the same network).
func _cargo_pool(unit: UnitState, other: UnitState, kind: String) -> Array[UnitState]:
	var pool: Array[UnitState] = []
	if unit.data.is_mobile():
		pool.append(unit)
		return pool
	var group := Economy.complex_of(_m, unit)
	if other in group and unit.data.cargo_type == kind:
		pool.append(unit)
		return pool
	for building: UnitState in group:
		if building.data.cargo_type == kind and building.data.storage > 0:
			pool.append(building)
	return pool


func _pool_amounts(pool: Array[UnitState]) -> Array:
	var stock := 0
	var capacity := 0
	for unit in pool:
		stock += unit.cargo
		capacity += unit.data.storage
	return [stock, capacity]


## May source reload target? (ammo not full)
func can_reload(source: UnitState, target: UnitState) -> bool:
	return source.unit_id in RELOADERS and _can_service(source, target) \
			and target.data.weapon != null and target.ammo < target.data.weapon.ammo


## May source repair target? (damaged)
func can_repair(source: UnitState, target: UnitState) -> bool:
	return source.unit_id in REPAIRERS and _can_service(source, target) \
			and target.hit_points < target.data.hit_points


func _can_service(source: UnitState, target: UnitState) -> bool:
	return target != source and target.team == source.team and source.team == _m.active_team \
			and source in _m.units and target in _m.units and _m.touching(source, target) \
			and (not (target.data.is_mobile() and _m.pathfinder.flies(target)) or target.landed) \
			and target.disabled_turns == 0   # aircraft only on the ground, disabled ones not at all (original)


## May carrier load cargo? (room free, own land unit that currently accepts commands)
func can_load(carrier: UnitState, cargo: UnitState) -> bool:
	if not CARRIERS.has(carrier.unit_id) or cargo == carrier or cargo.team != carrier.team \
			or carrier.team != _m.active_team or carrier not in _m.units or cargo not in _m.units:
		return false
	var rule: Array = CARRIERS[carrier.unit_id]
	if carrier.loaded.size() >= carrier.data.storage or not cargo.data.is_mobile() \
			or cargo.data.target_class() != rule[0]:
		return false
	if (not rule[1].is_empty() and cargo.unit_id not in rule[1]) or cargo.unit_id in rule[2]:
		return false
	return cargo.order not in [UnitState.Order.CLEARING, UnitState.Order.BUILDING] and not cargo.at_site()


## Load order for a unit that is not there yet (boards_now = false): it drives there
## (air transport: flies to it); boarding happens after the move (boarding_pair).
## Returns who has to move now, or null (no path).
func order_load(carrier: UnitState, cargo: UnitState) -> UnitState:
	if not can_load(carrier, cargo) or boards_now(carrier, cargo):
		return null
	if air_carrier(carrier):
		if not _m.order_move(carrier, cargo.cell):
			return null
		carrier.boarding = cargo                   # pick up on arrival
		return carrier
	var path := _m.pathfinder.find_path(cargo, carrier.cell) if _m.pathfinder.flies(cargo) \
			else _path_next_to(cargo, carrier)     # hangar: fly onto the building and land
	if path.is_empty():
		return null
	_m.set_path(cargo, path, path.back())
	cargo.attack_target = null
	_m.set_order(cargo, UnitState.Order.NONE)
	cargo.boarding = carrier
	return cargo


## After a move: if the unit wanted to board or pick up and is there now, returns
## [transporter, unit] (loading happens with load_unit, after the animation), else [].
func boarding_pair(unit: UnitState) -> Array[UnitState]:
	var pair: Array[UnitState] = []
	var other := unit.boarding
	if other == null or not unit.path.is_empty():
		return pair                                # still on the way (e.g. continues next turn)
	unit.boarding = null
	# Who loads whom, by can_load – not by who is a transporter: an air transport also
	# flies into the hangar, a sea transport into the dock (for upgrading)
	if can_load(other, unit):
		pair.assign([other, unit])
	else:
		pair.assign([unit, other])
	if not (can_load(pair[0], pair[1]) and boards_now(pair[0], pair[1])):
		pair.clear()
	return pair


## Does the unit stand so that it can board right away? Beside it – for the air transport below it,
## for the hangar above it.
func boards_now(carrier: UnitState, cargo: UnitState) -> bool:
	if air_carrier(carrier):
		return cargo.cell == carrier.cell
	if cargo.data.is_mobile() and _m.pathfinder.flies(cargo):
		return cargo.cell in carrier.occupied_cells()
	return _m.touching(carrier, cargo)


## Air transport: picks up and drops where it stands.
func air_carrier(carrier: UnitState) -> bool:
	return carrier.data.is_mobile() and _m.pathfinder.flies(carrier)


## Path onto a cell right next to the building or transporter, the nearest first.
func _path_next_to(unit: UnitState, building: UnitState) -> Array[Vector2i]:
	var around: Array[Vector2i] = []
	var first := building.cell - Vector2i.ONE
	for y in building.data.size + 2:
		for x in building.data.size + 2:
			var cell := first + Vector2i(x, y)
			if _m.map.has_cell(cell) and cell not in building.occupied_cells():
				around.append(cell)
	around.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - unit.cell).length_squared() < (b - unit.cell).length_squared())
	for cell in around.slice(0, 6):
		var path := _m.pathfinder.find_path(unit, cell)
		if not path.is_empty():
			return path
	return [] as Array[Vector2i]


## Loading: remove from the map and remember in the transporter.
func load_unit(carrier: UnitState, cargo: UnitState) -> void:
	cargo.path.clear()
	cargo.group_speed = 0
	cargo.boarding = null
	_m.remove(cargo)
	carrier.loaded.append(cargo)
	carrier.cargo = carrier.loaded.size()
	_m.unit_changed.emit(carrier)


## May cargo go from carrier onto this cell? (right beside it, or below it for the air transport,
## free, matching terrain)
func can_unload(carrier: UnitState, cargo: UnitState, cell: Vector2i) -> bool:
	if cargo not in carrier.loaded or carrier.team != _m.active_team or not _m.map.has_cell(cell):
		return false
	var probe := UnitState.new(cargo.unit_id, cargo.data, cargo.team, cell)
	var near := cell == carrier.cell if air_carrier(carrier) \
			else _m.touching(carrier, probe) and cell not in carrier.occupied_cells()
	return near and _m.is_free_for(cargo.data, cell) \
			and cargo.data.movement.can_enter(_m.pathfinder.terrain_at(cell, cargo))


## All cells cargo may go out onto from carrier (around the transporter; air transport:
## only the cell below it – it drops where it stands).
func unload_cells(carrier: UnitState, cargo: UnitState) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var first := carrier.cell - Vector2i.ONE
	for y in carrier.data.size + 2:
		for x in carrier.data.size + 2:
			var cell := first + Vector2i(x, y)
			if can_unload(carrier, cargo, cell):
				cells.append(cell)
	return cells


## Unloading (original "Activate"): the unit stands on the cell, with the points it had.
## An aircraft from the hangar appears above the hangar (on the cell closest to the target)
## and has the way to the cell ahead of it (original: client ORDER_MOVE to move_to).
func unload_unit(carrier: UnitState, cargo: UnitState, cell: Vector2i) -> bool:
	if not can_unload(carrier, cargo, cell):
		return false
	var start := cell
	if _m.workshop.is_shop(carrier) and cargo.data.is_mobile() and _m.pathfinder.flies(cargo):
		start = Vector2i(-1, -1)
		for c in carrier.occupied_cells():
			if _m.is_free_for(cargo.data, c) and (start.x < 0 \
					or (c - cell).length_squared() < (start - cell).length_squared()):
				start = c
		if start.x < 0:
			return false                           # above the hangar there is no room
	carrier.loaded.erase(cargo)
	carrier.cargo = carrier.loaded.size()
	cargo.cell = start
	cargo.order = UnitState.Order.NONE
	_m.register(cargo)
	if start != cell:
		_m.order_move(cargo, cell)
	_m.unit_changed.emit(carrier)
	return true


## Reload: 1 raw material, afterwards full ammo. false if the truck is empty.
func reload(source: UnitState, target: UnitState) -> bool:
	if not can_reload(source, target) or source.cargo <= 0:
		return false
	source.cargo -= 1
	target.ammo = target.data.weapon.ammo
	_m.unit_changed.emit(source)
	_m.unit_changed.emit(target)
	return true


## What the full repair costs (original GetTurnsToRepair): build cost · damage / (4 · hits),
## rounded up – so an almost destroyed unit costs a good quarter of its price.
func repair_cost(target: UnitState) -> int:
	return _repair_cost_for(target, target.data.hit_points - target.hit_points)


@warning_ignore("integer_division")
func _repair_cost_for(target: UnitState, hits: int) -> int:
	var full := target.data.hit_points * 4
	return (full + Construction.build_cost(target.data) * hits - 1) / full


## Repair with the raw material from the cargo (original UnitInfo::Repair): if it does not suffice for everything,
## only as many hits as it pays for. Returns the cost, 0 = nothing happened (empty).
@warning_ignore("integer_division")
func repair(source: UnitState, target: UnitState) -> int:
	if not can_repair(source, target) or source.cargo <= 0:
		return 0
	var done := repair_with(target, source.cargo)
	if done[0] <= 0:
		return 0
	target.hit_points += done[0]
	source.cargo -= done[1]
	_m.unit_changed.emit(source)
	_m.unit_changed.emit(target)
	return done[1]


## [hits, cost] of a repair with this much raw material (original UnitInfo::Repair): if it does not suffice
## for everything, only as many hits as it pays for.
@warning_ignore("integer_division")
func repair_with(target: UnitState, materials: int) -> Array[int]:
	var hits := target.data.hit_points - target.hit_points
	var cost := repair_cost(target)
	if cost > materials:
		hits = target.data.hit_points * 4 * materials / Construction.build_cost(target.data)
		cost = _repair_cost_for(target, hits)
	var result: Array[int] = [hits, cost]
	return result
