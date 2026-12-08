class_name Economy
extends RefCounted
## Economy as in the original (GameManager_ManageEconomy, ProductionManager, Cargo_*):
## buildings lying right next to each other form a network (original: complex, connected
## via UnitsManager_UpdateConnectors). At the start of every team turn each network is settled:
##
##   mine         mines up to 16 per turn, split into raw material / fuel / gold,
##                per kind at most what lies in the ground below (deposits never run dry).
##                needs 1 power.
##   power plant  the generator burns 2 fuel for 1 power, the large power station 6 for 6 –
##                even if the power is not needed.
##   workers      the housing provides 3, training hall, research centre and eco-sphere
##                need 1 each (original Cargo_GetLifeConsumptionRate).
##
## Whatever is left goes into the network's storages (mine, later storage/tank/vault)
## until they are full – the rest is lost. Every building is switched on its own; only when
## power or fuel are missing does balance() step in.
## Rules only, no display – MatchState calls this and reports changed units.
##
## Not yet: what research centre, radio tower (gold → credit) and eco-sphere do –
## that comes with research, upgrades and victory points.

const MINE_OUTPUT := 16                # mine: output per turn, all kinds together
const MINE_POWER := 1                  # power need of a mine
const GENERATOR_FUEL := 2              # power plant: fuel per turn ...
const GENERATOR_POWER := 1             # ... for this much power
const MINE := "mining_station"
const GENERATOR := "power_generator"
const STATION := "power_station"
## Power plants: [fuel, power] per turn (original Cargo_GetFuel/PowerConsumptionRate).
const PLANTS := {STATION: [6, 6], GENERATOR: [GENERATOR_FUEL, GENERATOR_POWER]}
## Gold refinery: turns 5 gold in the network into 5 credit per turn (original Cargo_GetGoldConsumptionRate,
## UnitInfo::UpdateProduction)
const REFINERY := "comm_tower"
const REFINERY_GOLD := 5
## Satellite rocket (not in the original): while building, the launch pad also takes fuel and gold per turn
## (raw material like a factory, Construction.BUILDER_RAW) – 10 turns: 40 raw material, 60 fuel, 20 gold.
const ROCKET_FUEL := 12
const ROCKET_GOLD := 5
## Workers: + provides, − needs (original Cargo_GetLifeConsumptionRate)
const WORKERS := {"habitat": 3, "training_hall": -1, "research_center": -1, "eco_sphere": -1}
## Are off after building (original); only the power plant of the landing is on.
const STARTS_OFF: Array[String] = [GENERATOR, STATION, "light_vehicle_plant", "heavy_vehicle_plant",
		"air_unit_plant", "shipyard", "training_hall", "research_center", "eco_sphere", "comm_tower", "launch_pad"]


## Raw material a factory uses this turn: only while it is on and building
## (3 per turn at ×1, 12 at ×2, 36 at ×4 – original Cargo_GetRawConsumptionRate).
static func factory_raw(unit: UnitState) -> int:
	if not unit.powered or unit.order != UnitState.Order.BUILDING or not Construction.is_factory(unit.unit_id):
		return 0
	return Construction.raw_per_turn(unit.unit_id, Construction.factory_rate(unit))


## Fuel or gold the launch pad uses for the rocket this turn (only when on and building).
static func rocket_fuel(unit: UnitState) -> int:
	return ROCKET_FUEL if _builds_rocket(unit) else 0


static func rocket_gold(unit: UnitState) -> int:
	return ROCKET_GOLD if _builds_rocket(unit) else 0


static func _builds_rocket(unit: UnitState) -> bool:
	return unit.unit_id == Construction.LAUNCH_PAD and unit.powered and unit.order == UnitState.Order.BUILDING


## All networks of a team: groups of buildings that touch along an edge.
static func complexes(match_state: MatchState, team: int) -> Array[Array]:
	var at := {}                                   # cell -> building
	for unit in match_state.units:
		if unit.team == team and not unit.data.is_mobile() and unit.data.connector_frame > 0:
			for c in unit.occupied_cells():
				at[c] = unit                       # only those with connector pieces (buildings, connectors)
	var result: Array[Array] = []
	var seen := {}
	for unit: UnitState in at.values():
		if seen.has(unit):
			continue
		var group: Array[UnitState] = []
		var todo: Array[UnitState] = [unit]
		seen[unit] = true
		while not todo.is_empty():
			var current: UnitState = todo.pop_back()
			group.append(current)
			for c in current.occupied_cells():
				for d: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
					var other: UnitState = at.get(c + d)
					if other and not seen.has(other):
						seen[other] = true
						todo.append(other)
		result.append(group)
	return result


## Network a building belongs to.
static func complex_of(match_state: MatchState, building: UnitState) -> Array:
	for group in complexes(match_state, building.team):
		if building in group:
			return group
	return []


## What lies below a mine: {"raw", "fuel", "gold"} – at most 16 per kind
## (original Survey_GetTotalResourcesInArea over the 2×2 cells).
static func deposits(resources: ResourceMap, mine: UnitState) -> Dictionary:
	var result := {"raw": 0, "fuel": 0, "gold": 0}
	for c in mine.occupied_cells():
		match resources.get_type(c):
			ResourceMap.Type.RAW: result.raw += resources.get_amount(c)
			ResourceMap.Type.FUEL: result.fuel += resources.get_amount(c)
			ResourceMap.Type.GOLD: result.gold += resources.get_amount(c)
	for key in result:
		result[key] = mini(result[key], ResourceMap.MAX_AMOUNT)
	return result


## Initial split of a new mine as in the original (UnitsManager_SetInitialMining):
## first fuel for a power plant, then raw material, then the remaining fuel, then gold.
static func set_initial_mining(resources: ResourceMap, mine: UnitState) -> void:
	var found := deposits(resources, mine)
	mine.fuel_mining = mini(GENERATOR_FUEL, found.fuel)
	var free := MINE_OUTPUT - mine.fuel_mining
	mine.raw_mining = mini(found.raw, free)
	free -= mine.raw_mining
	var more_fuel := mini(found.fuel - mine.fuel_mining, free)
	mine.fuel_mining += more_fuel
	free -= more_fuel
	mine.gold_mining = mini(found.gold, free)


# --- Allocation (original AllocMenu: GetCargoMining, AllocMenu_Optimize, ReduceProduction) ---

const KINDS: Array[String] = ["raw", "fuel", "gold"]


## Everything the allocation menu shows for a network, per kind (raw/fuel/gold):
##   mining    – output of all switched-on mines
##   deposit   – what the ground below them yields (limit of the output)
##   reachable – highest output reachable by reallocating (rest of the bar: tape)
##   usage     – consumption per turn of the switched-on buildings (fuel of the power plants, raw material
##               of the factories, gold of the refineries)
##   stored / storage – stock and storage space in the network
## plus "free": unused mining capacity (16 per mine).
static func allocation(resources: ResourceMap, group: Array) -> Dictionary:
	var result := {"mining": {}, "deposit": {}, "reachable": {}, "usage": {}, "stored": {}, "storage": {}, "free": 0}
	var slots := _mine_slots(resources, group)
	for kind in KINDS:
		result.mining[kind] = 0
		result.deposit[kind] = 0
		result.usage[kind] = 0
		result.stored[kind] = stored(group, kind)
		result.storage[kind] = 0
	for slot: Dictionary in slots:
		for kind in KINDS:
			result.mining[kind] += slot[kind]
			result.deposit[kind] += slot.deposit[kind]
		result.free += MINE_OUTPUT - (slot.raw + slot.fuel + slot.gold)
	for unit: UnitState in group:
		if unit.data.cargo_type in KINDS:
			result.storage[unit.data.cargo_type] += unit.data.storage
		if PLANTS.has(unit.unit_id) and unit.powered:
			result.usage.fuel += PLANTS[unit.unit_id][0]
		elif unit.unit_id == REFINERY and unit.powered:
			result.usage.gold += REFINERY_GOLD
		result.usage.raw += factory_raw(unit)
		result.usage.fuel += rocket_fuel(unit)
		result.usage.gold += rocket_gold(unit)
	for kind in KINDS:
		var trial := _mine_slots(resources, group)
		result.reachable[kind] = result.mining[kind] + _increase(trial, kind, 1 << 16)
	return result


## Set the output of one kind in the network to target (as far as reachable, see _increase);
## less: take back mine by mine. Returns the changed mines.
static func set_mining(resources: ResourceMap, group: Array, kind: String, target: int) -> Array[UnitState]:
	var slots := _mine_slots(resources, group)
	var current := 0
	for slot: Dictionary in slots:
		current += slot[kind]
	if target > current:
		_increase(slots, kind, target - current)
	elif target < current:
		_decrease(slots, kind, current - target)
	var changed: Array[UnitState] = []
	for slot: Dictionary in slots:
		var mine: UnitState = slot.unit
		if mine.raw_mining != slot.raw or mine.fuel_mining != slot.fuel or mine.gold_mining != slot.gold:
			mine.raw_mining = slot.raw
			mine.fuel_mining = slot.fuel
			mine.gold_mining = slot.gold
			changed.append(mine)
	return changed


## Switched-on mines as a working copy: {unit, raw, fuel, gold, deposit}.
static func _mine_slots(resources: ResourceMap, group: Array) -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	for unit: UnitState in group:
		if unit.unit_id == MINE and unit.powered:
			slots.append({"unit": unit, "raw": unit.raw_mining, "fuel": unit.fuel_mining,
					"gold": unit.gold_mining, "deposit": deposits(resources, unit)})
	return slots


## Mine up to amount more of kind (original AllocMenu_Optimize + Allocator::Optimize). Returns
## how much it became. Per mine first the free capacity (up to 16), then take back another kind
## there – but only as much as can be mined again elsewhere in the network
## (recursive, locked prevents cycles). So the other kinds stay the same in total:
## more is only possible where capacity is still free in the network (else tape in the menu).
static func _increase(slots: Array[Dictionary], kind: String, amount: int, locked: Array = []) -> int:
	if locked.is_empty():
		locked = [kind]
	var added := 0
	for slot: Dictionary in slots:
		var room: int = mini(slot.deposit[kind] - slot[kind], amount - added)
		if room <= 0:
			continue
		var take := mini(room, MINE_OUTPUT - (slot.raw + slot.fuel + slot.gold))
		if take > 0:
			slot[kind] += take
			room -= take
			added += take
		for other in KINDS:                    # make room: mine another kind elsewhere
			if other in locked or room <= 0 or slot[other] <= 0:
				continue
			var moved := _increase(slots, other, mini(room, slot[other]), locked + [other])
			slot[other] -= moved
			slot[kind] += moved
			room -= moved
			added += moved
		if added >= amount:
			break
	return added


## Mine amount less of kind, mine by mine (original AllocMenu_ReduceProduction).
static func _decrease(slots: Array[Dictionary], kind: String, amount: int) -> void:
	for slot: Dictionary in slots:
		var take := mini(amount, slot[kind])
		slot[kind] -= take
		amount -= take
		if amount <= 0:
			return


## Stock of one kind in the network.
static func stored(group: Array, kind: String) -> int:
	var total := 0
	for unit: UnitState in group:
		if unit.data.cargo_type == kind:
			total += unit.cargo
	return total


## Balance power and fuel (original ProductionManager_OptimizeProduction, for
## mines and power plants). Every building is switched on and off on its own; it only steps
## in when something is missing in the network:
##   power missing    → switch on a switched-off power plant if the fuel suffices for it
##                      (if necessary reallocate mining to fuel), then check again
##   fuel missing     → reallocate to fuel, else switch a power plant off
##   nothing works    → switch a consumer off (order CONSUMERS)
## keep is the building the player just switched (original: selected_unit): one switched
## off is not switched on again, a switched-on consumer is the first to go off again
## on a shortage. Returns changed units.
##
## notes gets what was switched along the way – only if something really was missing (original:
## show_messages), the display makes the text from it:
##   [MORE_ON, "power", unit_id, unit]   "More power needed, power plant switched on."
##   [MORE_OFF, "fuel", unit_id, unit]   "More fuel needed, power plant switched off."
##   [CANT_ON, "power", unit_id, unit]   "Cannot switch on mine, power needed." (keep)
##   [MINING, "fuel", 4, true]     "Fuel mining increased to 4." (false = reduced)
static func balance(resources: ResourceMap, group: Array, keep: UnitState = null, notes: Array = []) -> Array[UnitState]:
	var before := {}
	for unit: UnitState in group:
		before[unit] = [unit.powered, unit.raw_mining, unit.fuel_mining, unit.gold_mining]
	var mined_before := _mined(group, keep)
	var mines := _of_type(group, MINE, keep)
	var generators := _of_type(group, STATION, keep) + _of_type(group, GENERATOR, keep)   # economical ones first
	var short := false
	for i in group.size() * 4:                       # safeguard against endless loops
		if _raw_balance(group) < 0:                  # raw material missing: switch a building factory off
			var factory := _next_factory(group, keep)
			if factory:
				short = true
				_switch_off(factory, "raw", keep, notes)
				continue
		if _worker_balance(group) < 0:               # workers missing: switch off one that needs them
			var worker := _next_worker_user(group, keep)
			if worker:
				short = true
				_switch_off(worker, "workers", keep, notes)
				continue
		var pad := _rocket_builder(group, keep)
		if pad and (_gold_balance(group) < 0 or _fuel_balance(resources, group, mines) < 0):
			short = true                             # rocket: gold or fuel missing – launch pad off
			_switch_off(pad, "gold" if _gold_balance(group) < 0 else "fuel", keep, notes)
			continue
		if _gold_balance(group) < 0:                 # gold missing: switch a refinery off
			var refinery: UnitState = null
			for unit: UnitState in _of_type(group, REFINERY, keep):
				if unit.powered:
					refinery = unit
			if refinery:
				short = true
				_switch_off(refinery, "gold", keep, notes)
				continue
		var fuel := _fuel_balance(resources, group, mines)
		if fuel < 0:
			short = true
			var running := generators.filter(func(u: UnitState) -> bool: return u.powered)
			if running.is_empty():
				break                                    # cannot happen: mining is never negative
			_switch_off(running.front(), "fuel", keep, notes)
			continue
		if _power_balance(group) >= 0:
			break
		short = true
		var spare: Array = generators.filter(func(u: UnitState) -> bool: return not u.powered and u != keep)
		if not spare.is_empty():
			var plant: UnitState = spare.front()
			plant.powered = true
			if _fuel_balance(resources, group, mines) >= 0:
				notes.append([MORE_ON, "power", plant.unit_id, plant])
				continue
			plant.powered = false                        # fuel does not suffice
			notes.append([CANT_ON, "fuel", plant.unit_id, plant])
		var consumer := _next_consumer(group, keep)
		if consumer == null:
			break
		_switch_off(consumer, "power", keep, notes)
	if not short:
		notes.clear()
		return _changed(group, before)
	var mined_after := _mined(group, keep)
	for kind: String in mined_after:
		if mined_after[kind] != mined_before[kind]:
			notes.append([MINING, kind, mined_after[kind], mined_after[kind] > mined_before[kind]])
	return _changed(group, before)


## Notes: building switched on / switched off / could not be switched on / mining.
const MORE_ON := "more_on"
const MORE_OFF := "more_off"
const CANT_ON := "cant_on"
const MINING := "mining"
## [FULL, kind, "", storage]: storages of this kind in the network became full this turn (not in the
## original – announcement F061/F057/F066 only when reached, not every turn while they stay full)
const FULL := "full"

## Consumers in the order in which they are switched off on a power shortage, with their need.
## Original: first research, eco-sphere, radio tower, then factories, mines last.
const CONSUMERS := {"research_center": 1, "eco_sphere": 1, "comm_tower": 1, "launch_pad": 4, "light_vehicle_plant": 1,
		"heavy_vehicle_plant": 1, "air_unit_plant": 1, "shipyard": 1, "training_hall": 1, MINE: MINE_POWER}


## Switch a building off and note it (the one switched by the player as "could not be switched on").
static func _switch_off(unit: UnitState, needed: String, keep: UnitState, notes: Array) -> void:
	unit.powered = false
	notes.append([CANT_ON if unit == keep else MORE_OFF, needed, unit.unit_id, unit])


## Next running consumer to switch off (original OptimizeMiningIndustry): if the
## player just switched one on themselves, that one goes off again ("Cannot switch … on");
## else of the first kind in CONSUMERS the one that mines the least fuel – so that it is not
## of all things the mine supplying the power plants that goes off.
static func _next_consumer(group: Array, keep: UnitState) -> UnitState:
	if keep and keep.powered and CONSUMERS.has(keep.unit_id):
		return keep
	for unit_id: String in CONSUMERS:
		var best: UnitState = null
		for unit: UnitState in group:
			if unit.unit_id == unit_id and unit.powered and (best == null or unit.fuel_mining < best.fuel_mining):
				best = unit
		if best:
			return best
	return null


## Output of the running mines per kind – without keep, whose switching the player caused
## themselves (otherwise a failed START would read "Raw material mining reduced").
static func _mined(group: Array, keep: UnitState) -> Dictionary:
	var result := {"raw": 0, "fuel": 0, "gold": 0}
	for unit: UnitState in group:
		if unit.unit_id == MINE and unit.powered and unit != keep:
			result.raw += unit.raw_mining
			result.fuel += unit.fuel_mining
			result.gold += unit.gold_mining
	return result


static func _changed(group: Array, before: Dictionary) -> Array[UnitState]:
	var changed: Array[UnitState] = []
	for unit: UnitState in group:
		if before[unit] != [unit.powered, unit.raw_mining, unit.fuel_mining, unit.gold_mining]:
			changed.append(unit)
	return changed


## Buildings of one kind; keep at the very end (touched last).
static func _of_type(group: Array, unit_id: String, keep: UnitState) -> Array:
	var result := group.filter(func(u: UnitState) -> bool: return u.unit_id == unit_id and u != keep)
	if keep and keep.unit_id == unit_id:
		result.append(keep)
	return result


## Raw material after a turn: storage + mining − consumption of the building factories.
static func _raw_balance(group: Array) -> int:
	var raw := stored(group, "raw")
	for unit: UnitState in group:
		if unit.unit_id == MINE and unit.powered:
			raw += unit.raw_mining
		raw -= factory_raw(unit)
	return raw


## Building factory that goes off on a raw material shortage – the one just switched first.
static func _next_factory(group: Array, keep: UnitState) -> UnitState:
	if keep and factory_raw(keep) > 0:
		return keep
	for unit: UnitState in group:
		if factory_raw(unit) > 0:
			return unit
	return null


## Power in the network: output of the running power plants minus the need of the running consumers.
static func _power_balance(group: Array) -> int:
	var power := 0
	for unit: UnitState in group:
		if unit.powered:
			power += power_rate(unit.unit_id)
	return power


## Launch pad currently building a rocket (on a shortage it goes off before the refineries and power plants).
static func _rocket_builder(group: Array, keep: UnitState) -> UnitState:
	if keep and _builds_rocket(keep):
		return keep
	for unit: UnitState in group:
		if _builds_rocket(unit):
			return unit
	return null


## Gold after a turn: storage + mining − what the running refineries and the launch pad use.
static func _gold_balance(group: Array) -> int:
	var gold := stored(group, "gold")
	for unit: UnitState in group:
		gold -= rocket_gold(unit)
		if unit.powered:
			if unit.unit_id == MINE:
				gold += unit.gold_mining
			elif unit.unit_id == REFINERY:
				gold -= REFINERY_GOLD
	return gold


## Running gold refineries in the network.
static func refineries(group: Array) -> int:
	return group.filter(func(u: UnitState) -> bool: return u.unit_id == REFINERY and u.powered).size()


## Workers in the network: what the housings provide minus what the running consumers need.
static func _worker_balance(group: Array) -> int:
	var workers := 0
	for unit: UnitState in group:
		var rate: int = WORKERS.get(unit.unit_id, 0)
		if rate > 0 or unit.powered:
			workers += rate
	return workers


## Running consumer of workers that goes off on a shortage – the one just switched first,
## else in the order of CONSUMERS (research before eco-sphere before training hall).
static func _next_worker_user(group: Array, keep: UnitState) -> UnitState:
	if keep and keep.powered and WORKERS.get(keep.unit_id, 0) < 0:
		return keep
	for unit_id: String in CONSUMERS:
		if WORKERS.get(unit_id, 0) >= 0:
			continue
		for unit: UnitState in group:
			if unit.unit_id == unit_id and unit.powered:
				return unit
	return null


## Fuel after a turn: storage + mining − consumption. If it is negative, the running
## mines are reallocated to fuel as far as possible.
static func _fuel_balance(resources: ResourceMap, group: Array, mines: Array) -> int:
	var fuel := stored(group, "fuel")
	for unit: UnitState in group:
		fuel -= rocket_fuel(unit)
		if unit.powered:
			if PLANTS.has(unit.unit_id):
				fuel -= PLANTS[unit.unit_id][0]
			elif unit.unit_id == MINE:
				fuel += unit.fuel_mining
	for mine: UnitState in mines:
		if fuel >= 0:
			break
		if mine.powered:
			fuel += _shift_to_fuel(mine, -fuel, deposits(resources, mine).fuel)
	return fuel


## Reallocate mining to fuel (first raw material, then gold, original
## OptimizeCargoProduction) – at most up to the deposit. Returns how much more it is.
static func _shift_to_fuel(mine: UnitState, wanted: int, fuel_found: int) -> int:
	var room := mini(wanted, fuel_found - mine.fuel_mining)
	var moved := 0
	for kind in ["raw_mining", "gold_mining"]:
		var take := mini(room - moved, mine.get(kind))
		if take > 0:
			mine.set(kind, mine.get(kind) - take)
			moved += take
	mine.fuel_mining += moved
	return moved


## One turn: balance, then mine, consume and store. Returns changed units.
static func run_turn(match_state: MatchState, team: int, notes: Array = []) -> Array[UnitState]:
	var changed: Array[UnitState] = []
	for group in complexes(match_state, team):
		var group_notes := []
		changed.append_array(balance(match_state.resources, group, null, group_notes))
		notes.append_array(group_notes)
		match_state.teams[team].credits += refineries(group) * REFINERY_GOLD   # gold becomes credit
		var total := {"raw": stored(group, "raw"), "fuel": stored(group, "fuel"), "gold": stored(group, "gold")}
		var was_full := {}
		for kind: String in total:
			was_full[kind] = total[kind] >= capacity(group, kind)
		for unit: UnitState in group:
			if unit.unit_id == MINE and unit.powered:
				var factor := match_state.mining_factor(team)   # a computer on a high level mines more
				@warning_ignore("integer_division")
				total.raw += unit.raw_mining * factor / 4
				@warning_ignore("integer_division")
				total.fuel += unit.fuel_mining * factor / 4
				@warning_ignore("integer_division")
				total.gold += unit.gold_mining * factor / 4
			elif PLANTS.has(unit.unit_id) and unit.powered:
				total.fuel -= PLANTS[unit.unit_id][0]
			elif unit.unit_id == REFINERY and unit.powered:
				total.gold -= REFINERY_GOLD          # becomes credit
			total.raw -= factory_raw(unit)           # building factories take from the network
			total.fuel -= rocket_fuel(unit)          # launch pad: fuel and gold for the rocket
			total.gold -= rocket_gold(unit)
		for unit: UnitState in group:                # store until the storages are full
			var kind := unit.data.cargo_type
			if kind == "" or not total.has(kind):
				continue
			var amount := mini(total[kind], unit.data.storage)
			if amount != unit.cargo:
				unit.cargo = amount
				if unit not in changed:
					changed.append(unit)
			total[kind] -= amount
		for kind: String in was_full:                # just became full: report once
			var room := capacity(group, kind)
			if room > 0 and not was_full[kind] and stored(group, kind) >= room:
				var store: UnitState = null
				for unit: UnitState in group:
					if unit.data.cargo_type == kind and unit.data.storage > 0 \
							and (store == null or unit.unit_id != MINE):
						store = unit                   # rather a storage than the mine
				notes.append([FULL, kind, "", store])
	return changed


## Room for this kind in the network (all storages together).
static func capacity(group: Array, kind: String) -> int:
	var total := 0
	for unit: UnitState in group:
		if unit.data.cargo_type == kind:
			total += unit.data.storage
	return total


## Balance all networks of a team without mining (on "End Turn").
static func balance_team(match_state: MatchState, team: int, notes: Array = []) -> Array[UnitState]:
	var changed: Array[UnitState] = []
	for group in complexes(match_state, team):
		var group_notes := []
		changed.append_array(balance(match_state.resources, group, null, group_notes))
		notes.append_array(group_notes)
	return changed


## After a command (building on/off): only balance, mining only happens at the start of the turn.
static func rebalance(match_state: MatchState, building: UnitState, notes: Array = []) -> Array[UnitState]:
	return balance(match_state.resources, complex_of(match_state, building), building, notes)


## Power of a building: > 0 produced (power plant), < 0 consumed (mine …), 0 = nothing.
static func power_rate(unit_id: String) -> int:
	if PLANTS.has(unit_id):
		return PLANTS[unit_id][1]
	return -CONSUMERS.get(unit_id, 0)


## For the info panel (original GameManager_DrawInfoDisplayType2): power of the building itself and
## of the network – each [now, possible]:
##   own   this building (produced or consumed)
##   made  output of the running power plants / all power plants
##   used  consumption of the running consumers / all consumers
static func power_info(group: Array, unit: UnitState) -> Dictionary:
	var own_max := absi(power_rate(unit.unit_id))
	var result := {"own": [own_max if unit.powered else 0, own_max], "made": [0, 0], "used": [0, 0]}
	for other: UnitState in group:
		var rate := power_rate(other.unit_id)
		var key := "made" if rate > 0 else "used"
		result[key][1] += absi(rate)
		if other.powered:
			result[key][0] += absi(rate)
	return result


## Like power_info, for workers (original GameManager_DrawInfoDisplayType1): made = what the
## housings provide, used = what the consumers need, each [now, possible].
static func worker_info(group: Array, unit: UnitState) -> Dictionary:
	var own_max := absi(WORKERS.get(unit.unit_id, 0))
	var own_now := own_max if unit.powered else 0
	var result := {"own": [own_now, own_max], "made": [0, 0], "used": [0, 0]}
	for other: UnitState in group:
		var rate: int = WORKERS.get(other.unit_id, 0)
		if rate == 0:
			continue
		var key := "made" if rate > 0 else "used"
		result[key][1] += absi(rate)
		if other.powered:
			result[key][0] += absi(rate)
	return result


## For the display: per kind [stock, storage size, change in the next turn] over the
## given networks together.
static func summary(groups: Array) -> Dictionary:
	var result := {"raw": [0, 0, 0], "fuel": [0, 0, 0], "gold": [0, 0, 0]}
	for group: Array in groups:
		for unit: UnitState in group:
			var kind := unit.data.cargo_type
			if result.has(kind):
				result[kind][0] += unit.cargo
				result[kind][1] += unit.data.storage
			if not unit.powered:
				continue
			if unit.unit_id == MINE:
				result.raw[2] += unit.raw_mining
				result.fuel[2] += unit.fuel_mining
				result.gold[2] += unit.gold_mining
			elif PLANTS.has(unit.unit_id):
				result.fuel[2] -= PLANTS[unit.unit_id][0]
			elif unit.unit_id == REFINERY:
				result.gold[2] -= REFINERY_GOLD
			result.raw[2] -= factory_raw(unit)
	return result
