class_name AiBuilder
extends RefCounted
## Building and supplying of the AI (level K3): decides for constructors, engineers and factories what comes next –
## carried out as for the human (ComputerTurn: build choice, construction site, driving out, transfer).
##
##   Constructor   builds the first missing entry of its character's build plan. Buildings stand right at the network
##                 of the station (whatever touches belongs together), mines on the best resources the team
##                 has already found. If the stock is short: reload at the network.
##   Engineer      first builds generators as long as the next factory would otherwise have no power (until the power plant stands),
##                 connects buildings away from the network with connectors, one cell per turn, builds storage
##                 when the network is almost full, and turrets by the character, spread along the edge of the network
##                 (connected, so they reload by themselves).
##   Factory       first builds more builders by level (BUILDERS_WANTED) and a surveyor, then combat
##                 units by the character until the troop reaches the level's limit; as long as
##                 the network has enough raw material. It takes finished units out onto a free neighbour cell.
##   Truck         a supply truck and a repair unit (from SUPPORT_FROM combat units from the light
##                 vehicle plant) serve whatever needs ammo or hits near the base; empty: reload at the network.
##   Switching     switched-off mines go on as long as the storage is not almost full – if power is
##                 missing, the power plant first. The economy distributes the mining itself (raw material first,
##                 fuel as the power plants need it).
##
## Recomputed every turn from what stands – so the plan does not need to be in the save game, and whatever was destroyed
## is made up for by itself.

const CONSTRUCTOR := "constructor"
const ENGINEER := "engineer"
const CONNECTOR := "connector"
const LIGHT_PLANT := "light_vehicle_plant"
const HEAVY_PLANT := "heavy_vehicle_plant"
const SURVEYOR := "surveyor"
## Build plan per character: [building, this many should stand] in order
const BUILD_ORDERS := {
	ComputerPlayer.Strategy.SCOUT: [[LIGHT_PLANT, 1], [HEAVY_PLANT, 1], ["power_station", 1], [Economy.MINE, 2], [Economy.MINE, 3]],
	ComputerPlayer.Strategy.DEFENDER: [[LIGHT_PLANT, 1], [HEAVY_PLANT, 1], ["power_station", 1], [Economy.MINE, 2], [Economy.MINE, 3]],
	ComputerPlayer.Strategy.BUILDER: [[Economy.MINE, 2], [LIGHT_PLANT, 1], [HEAVY_PLANT, 1], ["power_station", 1], [Economy.MINE, 3], [Economy.MINE, 4]],
	ComputerPlayer.Strategy.STORMER: [[HEAVY_PLANT, 1], [LIGHT_PLANT, 1], [Economy.MINE, 2], ["power_station", 1]],
}
## What the factories build is rolled by AiWeights from the known enemies and the character (as in the original).
## If the team lacks it, it first builds the factory for it: factory -> units
const ESSENTIAL := {HEAVY_PLANT: [CONSTRUCTOR], LIGHT_PLANT: [ENGINEER, SURVEYOR]}
## This many constructors or engineers the AI wants: low levels, from BUILDERS_MORE_FROM
const BUILDERS_WANTED := [2, 3]
const BUILDERS_MORE_FROM := 2
## Generators (including the first): at most this many, then the power plant must come
const MAX_GENERATORS := 3
## This many turns the constructor waits for a construction site before it takes the next entry of the build plan
const SITE_PATIENCE := 5
## Turrets per character, in order
const TURRETS := {
	ComputerPlayer.Strategy.SCOUT: ["gun_turret", "anti_aircraft"],
	ComputerPlayer.Strategy.DEFENDER: ["gun_turret", "anti_aircraft", "gun_turret", "artillery_turret", "gun_turret",
			"missile_turret", "anti_aircraft", "artillery_turret"],
	ComputerPlayer.Strategy.BUILDER: ["gun_turret", "anti_aircraft", "gun_turret", "artillery_turret"],
	ComputerPlayer.Strategy.STORMER: ["gun_turret"],
}
## From which difficulty a turret appears (original: beginner none, artillery and missiles from average)
const TURRET_LEVEL := {"gun_turret": 1, "anti_aircraft": 1, "artillery_turret": 2, "missile_turret": 2}
## Gold from this difficulty (beginner and easy buy nothing in the game): radio tower, mine on gold
const GOLD_FROM := AiUpgrades.IN_GAME_FROM
const GOLD_EXTRA_MINES := 2                # this many mines beyond the build plan for gold
const PLATFORM_SEARCH_EVERY := 5           # coastal spot for a mine: this many turns of pause if there is none
const STATION := "power_station"
const MAX_STATIONS := 2                    # this many power plants for the radio tower
## Aircraft from this difficulty: mixed into every character (no pure air AI)
const AIR_FROM := 2
const AIR_PLANT := "air_unit_plant"
const AIR_SHARE := 0.25                    # this share of the troop's safety limit may be aircraft
const PLANES_PER_PAD := 2                  # one landing pad per this many aircraft
## Ships mixed in like aircraft, only on maps with enough water at the base
const SHIPYARD := "shipyard"
const DOCK := "dock"
## Workshops (original TaskManageBuildings): one each as soon as a matching factory stands – factories -> workshop
const SHOPS := [[[LIGHT_PLANT, HEAVY_PLANT], "depot"], [[AIR_PLANT], "hangar"], [[SHIPYARD], DOCK], [[TRAINING_HALL], "barracks"]]
const GROUND_SHOPS := ["depot", "barracks", DOCK]   # workshops that need free exits like factories
const UPGRADE_FROM := 3                    # from this difficulty (expert) the AI upgrades in workshops
const SEA_MIN_CELLS := 150                 # the water must be this large for ships to be of use
const SEA_SHARE := 0.25                    # this share of the troop's safety limit may be ships
## Research from this difficulty: dormitory (workers) and research centre after the build plan, before aircraft and ships
const RESEARCH_FROM := 2
const RESEARCH_MORE_FROM := 3              # two centres from here
const HABITAT := "habitat"
const RESEARCH_CENTER := ResearchRules.RESEARCH_CENTER
## Infiltrators from this difficulty, only for characters that work in secret
const INFILTRATOR_FROM := 2
const INFILTRATOR_STRATEGIES := [ComputerPlayer.Strategy.SCOUT, ComputerPlayer.Strategy.BUILDER]
const TRAINING_HALL := "training_hall"
const FACTORY_EXITS := 3                   # this many neighbour cells of every factory stay without buildings
const INFILTRATOR := "infiltrator"
## Transporters from this difficulty when the enemy cannot be reached by land (beginner stays on its island)
const TRANSPORT_FROM := 1
const AIR_TRANSPORT := "air_transport"
const SEA_TRANSPORT := "sea_transport"
const SUPPLY := "supply_truck"
const REPAIR := "repair_unit"
const SUPPORT_FROM := 4                    # from this many combat units on the trucks come
const TRUCK_RANGE := 25                    # trucks serve only this close to the station
const TRUCK_RESERVE := 10                  # a truck reloads when it has less
## From here a unit needs help (also: withdraws from the attack, ComputerPlayer)
const LOW_AMMO := 0.5
const LOW_HITS := 0.7
const PRODUCE_RESERVE := 30                # mine on gold / stopped factory: only from this much raw material in the network
## A factory builds as long as its network has more than this much raw material and fuel – without a fixed limit
## (original TaskAttackReserve::AddUnit: material > 10 and fuel > 10).
const FACTORY_MIN := 10
## Deviation from the original: at most this many combat units, so that the AI's turns do not take too long.
const ARMY_SAFETY_CAP := 80
const GROW_PATIENCE := 10                  # growing: a wish may wait this many turns for its building
const FAST_PRODUCE_FROM := 2               # from this difficulty (average) …
const FAST_PRODUCE_RAW := 100              # … and more than this much raw material in the network: the factory builds at ×2
## Build-up reserve (original TaskManager_NeedToReserveRawMaterials): per constructor or engineer this
## much raw material, plus a base amount.
const RESERVE_CONSTRUCTOR := 30
const RESERVE_ENGINEER := 15
const RESERVE_BASE := 10
const SITE_SEARCH := 10                    # construction site: at most this far from the station
const MINE_SEARCH := 18                    # mine: at most this far
const MIN_DEPOSIT := 8                     # mine: the ground must yield at least this much (known)
const DISTANCE_PENALTY := 0.5              # mine: worth this much less per cell of distance (connectors cost)
## The engineer builds storage when the network is almost full: kind -> [building, at most this many]
const STORES := {"raw": ["storage_unit", 3], "fuel": ["fuel_tank", 1]}
const STORE_FULL := 0.8                    # from this fill level
const ENGINEER_RESERVE := 8                # the engineer reloads when it has less
const RELOAD_TRIES := 8                    # check this many cells next to the network
## Fuel: if the storage falls below FUEL_LOW, the network mines FUEL_EXTRA more until FUEL_BUFFER is in storage
const FUEL_LOW := 5
const FUEL_BUFFER := 20
const FUEL_EXTRA := 2
const NEIGHBORS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

var _match: MatchState
var _team := 0
var _build_order: Array
var _production: Dictionary               # factories the AI uses -> true
var _strategy: ComputerPlayer.Strategy
var _pot := {}                             # weight pool of this turn ({} = not computed yet)
var _turrets: Array = []                   # turrets by character and difficulty (growing appends more)
## Growing: buildings rolled in addition to the build list, each [building, wanted count, turn of the roll].
## Not saved – after loading the AI simply rolls again.
var _growth: Array = []
var _grow_rng: RandomNumberGenerator
var _grow_blocked := {}                    # factory -> turn in which its wish expired (then not for 3 × GROW_PATIENCE)
var _plans := {}                           # UnitState (constructor) -> [building, construction site]
var _done := {}                            # UnitState -> true: nothing more this turn
var _moved := {}                           # UnitState -> true: has already moved this turn
var _reloaded := {}                        # UnitState -> true: has already reloaded this turn
var _site_wait := {}                       # building without construction site -> turn since which the constructor has been waiting for it
var _heading := {}                         # engineer -> building to whose construction site it drives this turn
var _switched := {}                        # UnitState -> true: switching was already tried this turn
var _served := {}                          # [truck, unit] -> true: already served this turn
var _platform_site := Construction.NO_SITE  # mine at the coast: the engineer lays platforms for it
var _platform_search_turn := 0             # do not look for a coastal spot again before this
var _sea_cells := {}                       # water at the base that ships drive on ({} = no ships)
var _fuel_refill := false                  # filling up the fuel storage right now (after loading: arises anew)
var _no_land := false                      # no land route to the enemy? applies to this many landing sites:
var _no_land_sites := -1
var _home_land := {}                       # land on which the station stands
var _land_regions: Array[Dictionary] = []  # all land areas of the map, the largest first ([] = not computed yet)
var _all_builders: Array[UnitState] = []  # builders of the team, anew per step (for _can_place)
var _reach := {}                         # builder -> [cell, reachable cells], anew per turn (see _can_reach)
var _gold_known := -1                      # gold known near the station? checked once per turn (-1 = not yet)


func _init(match_state: MatchState, team: int, strategy: ComputerPlayer.Strategy) -> void:
	_match = match_state
	_team = team
	_build_order = BUILD_ORDERS[strategy]
	_strategy = strategy
	_production = {LIGHT_PLANT: true, HEAVY_PLANT: true}
	var level := match_state.config.computer_level
	if level >= RESEARCH_FROM:
		_build_order = _build_order + [[HABITAT, 1], [RESEARCH_CENTER, 1]]
		if level >= RESEARCH_MORE_FROM:
			_build_order = _build_order + [[RESEARCH_CENTER, 2]]
	if level >= INFILTRATOR_FROM and strategy in INFILTRATOR_STRATEGIES:
		_build_order = _build_order + [[TRAINING_HALL, 1]]
		_production[TRAINING_HALL] = true
	# also on low levels when the enemy cannot be reached by land (island map)
	if match_state.config.computer_level >= AIR_FROM or _no_land_route():
		_build_order = _build_order + [[STATION, 2], [AIR_PLANT, 1]]
		_production[AIR_PLANT] = true
		_sea_cells = _home_sea()
		if not _sea_cells.is_empty():
			_build_order = _build_order + [[STATION, 3], [SHIPYARD, 1]]
			_production[SHIPYARD] = true
	for turret: String in TURRETS[strategy]:
		if match_state.config.computer_level >= TURRET_LEVEL[turret]:
			_turrets.append(turret)
	_grow_rng = RandomNumberGenerator.new()
	_grow_rng.seed = hash([match_state.config.match_seed, team, "grow"])


## What the build plan knows across turns, for the save game (see ComputerPlayer.to_dict).
func to_dict() -> Dictionary:
	var plans := {}
	for unit: UnitState in _plans:
		plans[str(unit.uid)] = [_plans[unit][0], SaveCodec.vec(_plans[unit][1])]
	return {
		"grow_rng": str(_grow_rng.state),
		"turrets": _turrets.duplicate(),
		"growth": _growth.duplicate(true),
		"grow_blocked": _grow_blocked.duplicate(),
		"plans": plans,
		"site_wait": _site_wait.duplicate(),
		"platform_site": SaveCodec.vec(_platform_site),
		"platform_search_turn": _platform_search_turn,
		"fuel_refill": _fuel_refill,
	}


func load_dict(d: Dictionary, by_uid: Dictionary) -> void:
	if d.is_empty():
		return
	_grow_rng.state = int(d.grow_rng)
	_turrets.assign(d.get("turrets", _turrets))
	_growth.clear()
	for entry: Array in d.get("growth", []):
		_growth.append([entry[0], int(entry[1]), int(entry[2])])
	for unit_id: String in d.get("grow_blocked", {}):
		_grow_blocked[unit_id] = int(d.grow_blocked[unit_id])
	for uid: String in d.get("plans", {}):
		if by_uid.has(int(uid)):
			var plan: Array = d.plans[uid]
			_plans[by_uid[int(uid)]] = [plan[0], SaveCodec.to_vec(plan[1])]
	for unit_id: String in d.get("site_wait", {}):
		_site_wait[unit_id] = int(d.site_wait[unit_id])
	_platform_site = SaveCodec.to_vec(d.get("platform_site", SaveCodec.vec(Construction.NO_SITE)))
	_platform_search_turn = int(d.get("platform_search_turn", 0))
	_fuel_refill = bool(d.get("fuel_refill", false))


func has_sea() -> bool:
	return not _sea_cells.is_empty()


func begin_turn() -> void:
	_done.clear()
	_moved.clear()
	_reloaded.clear()
	_switched.clear()
	_heading.clear()
	_served.clear()
	_reach.clear()
	_gold_known = -1
	_pot = {}
	_grow()


## The build choice did not work: forget the plan, do not ask again this turn.
func failed(unit: UnitState) -> void:
	_plans.erase(unit)
	_done[unit] = true


## Next build step – {} = nothing left:
##   {"kind": "build", "unit": …, "unit_id": …, "site": …}   build choice and construction site
##   {"kind": "exit", "unit": …, "cell": …}                  out of the finished construction site
##   {"kind": "move", "unit": …, "cell": …}                  drive to the construction site or network
##   {"kind": "reload", "unit": …, "target": …, "amount": …}  fetch raw material from the network
##   {"kind": "switch_on", "unit": …}                        switch a building on
##   {"kind": "produce", "unit": factory, "unit_id": …, "rate": 1|2}  factory order
##   {"kind": "allocate", "unit": mine, "resource": …, "amount": …}  set mining in the network ("raw": raw material onto it first)
##   {"kind": "shop", "unit": workshop, "target": …, "upgrade": bool}  reload, repair, upgrade if needed
##   {"kind": "unload", "unit": workshop, "target": …, "cell": …}  finished unit out
##   {"kind": "service", "unit": truck, "target": …}         reload or repair
##   {"kind": "research", "unit": centre, "counts": […]}     set research centres per topic
##   {"kind": "switch_off", "unit": …}                       switch a building off
func next_action() -> Dictionary:
	_all_builders = _builders()
	var dock := _shop_action()
	if not dock.is_empty():
		return dock
	var fuel := _fuel_action()
	if not fuel.is_empty():
		return fuel
	var gold := _gold_action()
	if not gold.is_empty():
		return gold
	var switch := _switch_action()
	if not switch.is_empty():
		return switch
	var research := _research_action()
	if not research.is_empty():
		return research
	for unit in _builders() + _factories() + _trucks():
		if _done.has(unit):
			continue
		var action := _action_of(unit)
		if action.is_empty():
			_done[unit] = true
		else:
			return action
	return {}


## State as lines for the console (/ai): per builder what it does or plans.
func describe() -> Array[String]:
	var lines: Array[String] = []
	var group := _main_group()
	if not _turrets.is_empty():
		lines.append("  turrets: %s" % ", ".join(_turrets))
	lines.append("  build order: %s" % ", ".join(_build_order.map(func(e: Array) -> String: return "%s %d" % e)))
	if not _growth.is_empty():
		lines.append("  growth: %s" % ", ".join(_growth.map(func(e: Array) -> String: return "%s %d" % [e[0], e[1]])))
	lines.append("  main complex: %d buildings, raw %d/%d, fuel %d/%d, mining raw %d fuel %d gold %d" % [group.size(),
			Economy.stored(group, "raw"), Economy.capacity(group, "raw"), Economy.stored(group, "fuel"), Economy.capacity(group, "fuel"),
			_mining(group, "raw_mining"), _mining(group, "fuel_mining"), _mining(group, "gold_mining")])
	for unit in _builders():
		lines.append("  %s %s  raw %d: %s" % [unit.display_name(), "(%d,%d)" % [unit.cell.x, unit.cell.y], unit.cargo, _status(unit)])
	for unit in _trucks():
		var patient := nearest_patient(unit)
		lines.append("  %s (%d,%d)  raw %d: %s" % [unit.display_name(), unit.cell.x, unit.cell.y, unit.cargo,
				"helps %s (%d,%d)" % [patient.display_name(), patient.cell.x, patient.cell.y] if patient else "waits"])
	for unit in _factories():
		var text := "%s" % unit.build_unit if unit.build_unit != "" else "idle"
		if unit.order == UnitState.Order.BUILDING:
			text += ", %d turns left%s" % [unit.build_time, "" if unit.powered else ", OFF"]
		elif unit.order == UnitState.Order.BUILD_DONE:
			text += " finished, wants to exit"
		lines.append("  %s (%d,%d): %s" % [unit.unit_id, unit.cell.x, unit.cell.y, text])
	return lines


func _status(unit: UnitState) -> String:
	match unit.order:
		UnitState.Order.BUILDING:
			return "builds %s at %s, %d turns left" % [unit.build_unit, unit.build_site, Construction.remaining_turns(unit)]
		UnitState.Order.BUILD_DONE:
			return "finished %s, wants to exit" % unit.build_unit
		UnitState.Order.EXITING:
			return "leaving site"
	if _plans.has(unit):
		return "plans %s at %s" % _plans[unit]
	if unit.unit_id == ENGINEER:
		var way := _connector_way()
		if not way.is_empty():
			return "connects: next %s" % way[0]
		var wish := _store_needed()
		if wish == "":
			wish = _next_turret()
		return "wants %s" % wish if wish != "" else "idle (nothing to do)"
	var missing := _missing()
	if missing.is_empty():
		return "idle (build order done)"
	if not _enough_raw(unit, missing[0]):
		return "needs raw for %s" % missing[0]
	return "no site for %s" % ", ".join(missing)


func _mining(group: Array, field: String) -> int:
	var total := 0
	for unit: UnitState in group:
		if unit.unit_id == Economy.MINE and unit.powered:
			total += unit.get(field)
	return total


## Fuel buffer: the economy only mines what the power plants use right now. If the storage is almost empty,
## a little more until there is a supply again; then back, and the freed part goes to raw material again.
func _fuel_action() -> Dictionary:
	var group := _main_group()
	var mine: UnitState = null
	for unit: UnitState in group:
		if unit.unit_id == Economy.MINE and unit.powered and not _switched.has(unit):
			mine = unit
			break
	if mine == null:
		return {}
	var info := Economy.allocation(_match.resources, group)
	var used: int = info.usage.fuel
	if used <= 0:
		_fuel_refill = false
		return {}
	var stored: int = info.stored.fuel
	var capacity := Economy.capacity(group, "fuel")
	if capacity <= 0 or stored >= mini(FUEL_BUFFER, capacity):
		_fuel_refill = false
	elif stored < FUEL_LOW:
		_fuel_refill = true
	var mined: int = info.mining.fuel
	var wanted := used + FUEL_EXTRA
	if _fuel_refill and mined < wanted and info.deposit.fuel > mined:
		var extra := mini(wanted, info.deposit.fuel) - mined
		var raw_taken := maxi(0, extra - info.free)        # at the mine the output is limited: take from the raw material
		if raw_taken <= info.mining.raw:
			_switched[mine] = true
			return {"kind": "allocate", "unit": mine, "resource": "fuel", "amount": mined + extra, "raw": info.mining.raw - raw_taken,
					"why": "fuel store low (%d)" % stored}
	if not _fuel_refill and mined > used:
		_switched[mine] = true
		return {"kind": "allocate", "unit": mine, "resource": "fuel", "amount": used, "why": "fuel store filled (%d)" % stored}
	if not _fuel_refill and info.free > 0 and info.reachable.raw > info.mining.raw:
		_switched[mine] = true
		return {"kind": "allocate", "unit": mine, "resource": "raw", "amount": info.reachable.raw, "why": "free mining capacity"}
	return {}


## Gold: raise mining far enough for the refinery to run, then switch the refinery on. Raw material comes first.
func _gold_action() -> Dictionary:
	if _match.config.computer_level < GOLD_FROM:
		return {}
	var group := _main_group()
	var refinery: UnitState = null
	var mine: UnitState = null
	for unit: UnitState in group:
		if unit.unit_id == Economy.REFINERY:
			refinery = unit
		elif unit.unit_id == Economy.MINE and unit.powered and mine == null:
			mine = unit
	var idle := _idle_gold_mine(group)
	if idle:                                       # mine on gold is not running yet: needs power
		var switch_on := idle
		if _spare_power(group) < Economy.MINE_POWER:
			switch_on = _idle_plant(group)
			if switch_on == null:
				return {}
		_switched[switch_on] = true
		return {"kind": "switch_on", "unit": switch_on, "why": "gold needed"}
	if refinery == null or mine == null or _switched.has(refinery):
		return {}
	var gold := _mining(group, "gold_mining")
	if gold < Economy.REFINERY_GOLD and not _switched.has(mine) \
			and Economy.stored(group, "raw") >= PRODUCE_RESERVE \
			and Economy.allocation(_match.resources, group).reachable.gold > gold:
		_switched[mine] = true
		return {"kind": "allocate", "unit": mine, "resource": "gold", "amount": Economy.REFINERY_GOLD, "why": "refinery needs gold"}
	if not refinery.powered and gold >= Economy.REFINERY_GOLD:
		if _spare_power(group) < 1:
			var plant := _idle_plant(group)
			if plant == null:
				return {}
			_switched[plant] = true
			return {"kind": "switch_on", "unit": plant, "why": "refinery needs power"}
		_switched[refinery] = true
		return {"kind": "switch_on", "unit": refinery, "why": "gold to refine"}
	return {}


## Switch a mine on when raw material is needed; if the power is short, a power plant first.
func _switch_action() -> Dictionary:
	for unit in _factories():                      # factory stopped by the economy back on
		if unit.order == UnitState.Order.BUILDING and not unit.powered and not _switched.has(unit) \
				and Economy.stored(Economy.complex_of(_match, unit), "raw") >= PRODUCE_RESERVE:
			_switched[unit] = true
			return {"kind": "switch_on", "unit": unit, "why": "factory stopped"}
	var group := _main_group()
	var capacity := Economy.capacity(group, "raw")
	if capacity > 0 and Economy.stored(group, "raw") >= capacity * STORE_FULL:
		return {}
	var mine: UnitState = null
	var plant: UnitState = null
	var power := 0
	for unit: UnitState in group:
		if unit.powered:
			power += Economy.power_rate(unit.unit_id)
		elif not _switched.has(unit):
			if unit.unit_id == Economy.MINE and mine == null:
				mine = unit
			elif Economy.PLANTS.has(unit.unit_id) and plant == null:
				plant = unit
	if mine == null:
		return {}
	var target := mine if power >= Economy.MINE_POWER or plant == null else plant
	_switched[target] = true
	return {"kind": "switch_on", "unit": target, "why": "raw needed"}


## Switch the research centre on (if power is missing, a power plant first) and set all centres to the best topic.
func _research_action() -> Dictionary:
	var labs: Array[UnitState] = []
	for unit: UnitState in _main_group():
		if unit.unit_id == RESEARCH_CENTER:
			labs.append(unit)
	var running := 0
	var best := _best_research_topic()
	var wrong: UnitState = null
	for lab in labs:
		if lab.powered:
			running += 1
			if lab.research_topic != best:
				wrong = lab
	if wrong and not _switched.has(wrong):
		_switched[wrong] = true
		var counts := []
		counts.resize(Research.TOPICS.size())
		counts.fill(0)
		counts[best] = running
		return {"kind": "research", "unit": wrong, "counts": counts, "why": "fastest topic: %s" % Research.TOPICS[best][0]}
	var starved := _factories().any(func(f: UnitState) -> bool: return f.order == UnitState.Order.BUILDING and not f.powered)
	for lab in labs:
		if starved:                                    # factories come first
			if lab.powered and not _switched.has(lab):
				_switched[lab] = true
				return {"kind": "switch_off", "unit": lab, "why": "factory needs the power"}
			continue
		if lab.powered or _switched.has(lab):
			continue
		var group := _main_group()
		if Economy._worker_balance(group) < 1:         # the dormitory first
			return {}
		var target := lab
		if _spare_power(group) < 1:
			target = _idle_plant(group)
			if target == null or _switched.has(target):
				return {}
		_switched[target] = true
		return {"kind": "switch_on", "unit": target, "why": "research"}
	return {}


## Original AiPlayer::DetermineResearchProjects: the topic whose level finishes fastest, range counts
## twice as fast, speed half as fast, shots less depending on the level; never cost.
func _best_research_topic() -> int:
	var team := _match.teams[_team]
	var best := 0
	var best_turns := INF
	for topic in Research.COST:
		var left: int = team.research_left[topic] if team.research_left[topic] > 0 \
				else Research.turns_for_level(topic, team.research_levels[topic])
		var turns := float(left)
		match Research.TOPICS[topic][0]:
			"weapon.range":
				turns /= 2.0
			"weapon.shots":
				turns *= 5 - team.research_levels[topic] % 5
			"movement.points":
				turns *= 2.0
		if turns < best_turns:
			best = topic
			best_turns = turns
	return best


func _factories() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit in _match.units:
		if unit.team == _team and _production.has(unit.unit_id) and unit.disabled_turns == 0:
			result.append(unit)
	return result


func _trucks() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit in _match.units:
		if unit.team == _team and unit.unit_id in [SUPPLY, REPAIR] and unit.disabled_turns == 0:
			result.append(unit)
	return result


func _builders() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit in _match.units:
		if unit.team == _team and unit.unit_id in [CONSTRUCTOR, ENGINEER] and unit.disabled_turns == 0:
			result.append(unit)
	return result


func _action_of(unit: UnitState) -> Dictionary:
	if _production.has(unit.unit_id):
		return _factory_action(unit)
	if unit.unit_id in [SUPPLY, REPAIR]:
		return _truck_action(unit)
	match unit.order:
		UnitState.Order.BUILD_DONE:
			var cell := _exit_cell(unit)
			return {"kind": "exit", "unit": unit, "cell": cell, "why": "building finished"} if cell.x >= 0 else {}
		UnitState.Order.NONE:
			return _constructor_action(unit) if unit.unit_id == CONSTRUCTOR else _engineer_action(unit)
	return {}                                      # building right now or driving out


## Truck: reload when it is almost empty; if it stands next to one in need, serve; else drive there.
func _truck_action(truck: UnitState) -> Dictionary:
	if truck.cargo < TRUCK_RESERVE:
		var reload := _reload_action(truck, truck.data.storage - truck.cargo)
		if not reload.is_empty():
			return reload
		if truck.cargo <= 0:
			return {}
	for unit in _match.units:
		if unit.team == _team and not _served.has([truck, unit]) and _serves(truck, unit) \
				and (_match.logistics.can_reload(truck, unit) or _match.logistics.can_repair(truck, unit)):
			_served[[truck, unit]] = true
			return {"kind": "service", "unit": truck, "target": unit, "why": "needs help"}
	if _moved.has(truck) or truck.moves_left <= 0:
		return {}
	_moved[truck] = true
	var patient := nearest_patient(truck)
	if patient == null:
		return {}
	var path := _match.pathfinder.find_path_into_range(truck, patient.cell, 1)
	return {"kind": "move", "unit": truck, "cell": path[-1], "why": "to %s" % patient.display_name()} if not path.is_empty() else {}


## Does this unit need what this truck can do? (mobile units; buildings supply themselves in the network)
func _serves(truck: UnitState, unit: UnitState) -> bool:
	if not unit.data.is_mobile() or unit == truck:
		return false
	if _match.pathfinder.flies(unit) and not unit.landed:
		return false                               # the truck serves aircraft only on the ground
	if truck.unit_id == SUPPLY:
		return unit.data.weapon != null and unit.ammo < unit.data.weapon.ammo * LOW_AMMO
	return unit.hit_points < unit.data.hit_points * LOW_HITS


func nearest_patient(truck: UnitState) -> UnitState:
	var best: UnitState = null
	var best_distance := 1 << 30
	var center := _center()
	for unit in _match.units:
		if unit.team != _team or not _serves(truck, unit) or (unit.cell - center).length() > TRUCK_RANGE:
			continue
		var distance := (unit.cell - truck.cell).length_squared()
		if distance < best_distance:
			best = unit
			best_distance = distance
	return best


func _factory_action(factory: UnitState) -> Dictionary:
	if factory.order == UnitState.Order.BUILD_DONE:
		var cell := _factory_exit_cell(factory)
		return {"kind": "exit", "unit": factory, "cell": cell, "why": "unit finished"} if cell.x >= 0 else {}
	if factory.order != UnitState.Order.NONE:
		return {}
	var group := Economy.complex_of(_match, factory)
	if Economy.stored(group, "raw") <= FACTORY_MIN or Economy.stored(group, "fuel") <= FACTORY_MIN:
		return {}
	var unit_id := _next_product(factory)
	if unit_id == "":
		return {}
	# original TaskCreateUnit: from "average" at speed ×2 if the network has more than 100 raw material
	var rate := 2 if _match.config.computer_level >= FAST_PRODUCE_FROM and Economy.stored(group, "raw") > FAST_PRODUCE_RAW else 1
	return {"kind": "produce", "unit": factory, "unit_id": unit_id, "rate": rate, "why": "production"}


## What this factory builds next: whatever is missing for the build-up first, then rolled from the weight pool
## (original TaskAttackReserve::AddUnit) – as long as no build-up reserve is needed (until ARMY_SAFETY_CAP). What other
## factories are building right now counts too. "" = nothing.
func _next_product(factory: UnitState) -> String:
	var counts := {}
	for unit in _match.units:
		if unit.team == _team:
			counts[unit.unit_id] = counts.get(unit.unit_id, 0) + 1
			if Construction.is_factory(unit.unit_id) and unit.build_unit != "":
				counts[unit.build_unit] = counts.get(unit.build_unit, 0) + 1
	for unit_id: String in ESSENTIAL.get(factory.unit_id, []):
		if counts.get(unit_id, 0) < _builders_wanted(unit_id):
			return unit_id
	if factory.unit_id in [AIR_PLANT, SHIPYARD] and uses_transports() and _army_count() >= SUPPORT_FROM \
			and counts.get(AIR_TRANSPORT, 0) + counts.get(SEA_TRANSPORT, 0) == 0:
		return AIR_TRANSPORT if factory.unit_id == AIR_PLANT else SEA_TRANSPORT
	if factory.unit_id == LIGHT_PLANT and _army_count() >= SUPPORT_FROM:
		for unit_id: String in [SUPPLY, REPAIR]:
			if counts.get(unit_id, 0) == 0:
				return unit_id
	var army := 0
	for unit_id: String in counts:
		if _is_combat(unit_id):
			army += counts[unit_id]
	if army >= ARMY_SAFETY_CAP or _need_raw_reserve():
		return ""
	if factory.unit_id in [AIR_PLANT, SHIPYARD]:
		var own := 0
		for unit_id: String in counts:
			if _is_combat(unit_id) and UnitDatabase.get_unit(unit_id).built_by == factory.unit_id:
				own += counts[unit_id]
		if own >= maxi(2, int(ARMY_SAFETY_CAP * (AIR_SHARE if factory.unit_id == AIR_PLANT else SEA_SHARE))):
			return ""
	var infiltrators_full: bool = counts.get(INFILTRATOR, 0) >= (2 if _match.config.computer_level > INFILTRATOR_FROM else 1)
	return AiWeights.roll(_weight_pot(), _grow_rng, func(unit_id: String) -> bool:
		return unit_id in _buildable_ids(factory.unit_id) and not (unit_id == INFILTRATOR and infiltrators_full))


## Weight pool of this turn (original AiPlayer::GetWeightTable(INVALID_ID)): by all enemies the AI
## knows (without alien wrecks), and its character.
func _weight_pot() -> Dictionary:
	if _pot.is_empty():
		var enemies: Array = []
		for unit in _match.units:
			if unit.team != _team and unit.team != _match.alien_team and _match.visibility.knows(_team, unit):
				enemies.append(unit.unit_id)
		_pot = AiWeights.pot(enemies, _match.config.computer_level, _strategy)
	return _pot


## Combat unit from the weight tables (moves, counts towards the troop)?
func _is_combat(unit_id: String) -> bool:
	return AiWeights.units().has(unit_id) and UnitDatabase.get_unit(unit_id).is_mobile()


static var _buildable := {}

## What this factory or this builder can build (IDs).
static func _buildable_ids(builder_id: String) -> Array:
	if not _buildable.has(builder_id):
		_buildable[builder_id] = Construction.buildable(builder_id).map(func(d: UnitData) -> String: return d.id)
	return _buildable[builder_id]


## Growing, once per turn (original TaskAttackReserve::AddUnit): if the build list is done and no
## raw material must be kept back (or a storage is full), the AI rolls a combat unit from its patterns –
## the constructor builds another factory for it, the engineer another turret. If the power does not suffice for
## the factory, a power plant comes first. If no spot is found for a long time, the wish is forgotten.
## Rolled as in the original by the sighted enemies (weight tables, AiWeights).
func _grow() -> void:
	var kept: Array = []
	for entry: Array in _growth:
		if _count_of(entry[0]) >= entry[1]:
			continue                               # stands
		if _match.turn - entry[2] >= GROW_PATIENCE:
			_grow_blocked[entry[0]] = _match.turn  # no spot or similar: do not roll for a while
			continue
		kept.append(entry)
	_growth = kept
	if _need_raw_reserve() or _army_count() >= ARMY_SAFETY_CAP:
		return
	var missing := _missing()
	if missing.is_empty() or missing.all(func(id: String) -> bool: return _growth.any(func(e: Array) -> bool: return e[0] == id)):
		# one wish per free constructor (original: every idle constructor rolls)
		var pending := 0
		for entry: Array in _growth:
			pending += maxi(0, entry[1] - _count_of(entry[0]))
		if pending < _idle_constructors():
			var factory := _roll_factory()
			if factory != "":
				var wish := factory if _planned_power() >= Economy.CONSUMERS.get(factory, 0) else STATION
				_growth.append([wish, _count_of(wish) + _pending_of(wish) + 1, _match.turn])
	if _next_turret() == "":                       # engineer: turret from the pool (original TaskAttackReserve)
		var turret := AiWeights.roll(_weight_pot(), _grow_rng, func(unit_id: String) -> bool:
			return TURRET_LEVEL.has(unit_id) and unit_id in _buildable_ids(ENGINEER))
		if turret != "":
			_turrets.append(turret)


## Constructors without a construction site and without a plan.
func _idle_constructors() -> int:
	var count := 0
	for unit in _builders():
		if unit.unit_id == CONSTRUCTOR and not unit.at_site() and not _plans.has(unit):
			count += 1
	return count


## This many of this kind are still pending as wishes.
func _pending_of(unit_id: String) -> int:
	var count := 0
	for entry: Array in _growth:
		if entry[0] == unit_id:
			count = maxi(count, entry[1] - _count_of(unit_id))
	return count


## Factory for a rolled unit (original TaskAttackReserve::AddUnit, constructor): from the weight pool
## a mobile unit whose factory the AI already has and uses (not the training hall – infiltrators are
## limited). "" = none.
func _roll_factory() -> String:
	var unit_id := AiWeights.roll(_weight_pot(), _grow_rng, func(id: String) -> bool:
		var factory := UnitDatabase.get_unit(id).built_by
		return _is_combat(id) and _production.has(factory) and factory != TRAINING_HALL and _count_of(factory) > 0 \
				and id in _buildable_ids(factory) \
				and _match.turn - int(_grow_blocked.get(factory, -GROW_PATIENCE * 3)) >= GROW_PATIENCE * 3)
	return UnitDatabase.get_unit(unit_id).built_by if unit_id != "" else ""


## Power that would be left when everything runs: all power plants against all consumers, also construction sites
## and wanted buildings not started yet.
func _planned_power() -> int:
	var power := 0
	for unit in _match.units:
		if unit.team != _team:
			continue
		if not unit.data.is_mobile():
			power += Economy.power_rate(unit.unit_id)
		if unit.at_site():
			power += Economy.power_rate(unit.build_unit)
	for entry: Array in _growth:
		power -= Economy.CONSUMERS.get(entry[0], 0) * maxi(0, entry[1] - _count_of(entry[0]))
	return power


## This many of it the team has, also under construction.
func _count_of(unit_id: String) -> int:
	var count := 0
	for unit in _match.units:
		if unit.team == _team and (unit.unit_id == unit_id or (unit.at_site() and unit.build_unit == unit_id)):
			count += 1
	return count


## Must raw material be kept back for the build-up? As in the original: raw material in builders and storages against
## 30 per constructor, 15 per engineer and a base of 10; never if a storage is full.
## (The original also subtracts the running consumption of the buildings – not here.)
func _need_raw_reserve() -> bool:
	var raw := -RESERVE_BASE
	for unit in _match.units:
		if unit.team != _team or unit.data.cargo_type != "raw":
			continue
		raw += unit.cargo
		if unit.unit_id == CONSTRUCTOR:
			raw -= RESERVE_CONSTRUCTOR
		elif unit.unit_id == ENGINEER:
			raw -= RESERVE_ENGINEER
		elif not unit.data.is_mobile() and unit.data.storage > 0 and unit.cargo >= unit.data.storage:
			return false
	return raw < 0


func _builders_wanted(unit_id: String) -> int:
	if unit_id == SURVEYOR:
		return 1
	return BUILDERS_WANTED[1 if _match.config.computer_level >= BUILDERS_MORE_FROM else 0]


func _army_count() -> int:
	var count := 0
	for unit in _match.units:
		if unit.team == _team and unit.data.is_mobile() and unit.data.weapon:
			count += 1
	return count


## Free neighbour cell of the factory for the finished unit, as close to the station as possible.
## Can the finished unit of this factory drive out now?
func factory_can_exit(factory: UnitState) -> bool:
	return _factory_exit_cell(factory).x >= 0


func _factory_exit_cell(factory: UnitState) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := 1 << 30
	var center := _center()
	for c in factory.occupied_cells():
		for y in range(-1, 2):
			for x in range(-1, 2):
				var n := c + Vector2i(x, y)
				if _match.builders.can_exit(factory, n) and (n - center).length_squared() < best_distance:
					best = n
					best_distance = (n - center).length_squared()
	return best


func _constructor_action(unit: UnitState) -> Dictionary:
	var plan: Array = _plans.get(unit, [])
	if plan.is_empty() or not _can_place(plan[0], plan[1], unit) or not _enough_raw(unit, plan[0]):
		_plans.erase(unit)
		plan = []
		for unit_id in _missing(unit):
			if not _enough_raw(unit, unit_id):
				return _reload_action(unit, _raw_for(unit, unit_id))
			var site := _find_site(unit, unit_id)
			if site != Construction.NO_SITE:
				_site_wait.erase(unit_id)
				plan = [unit_id, site]
				_plans[unit] = plan
				break
			# briefly occupied (e.g. in turn 1 by the landed units): wait instead of bringing later things forward
			if unit_id != Economy.MINE and _match.turn < int(_site_wait.get_or_add(unit_id, _match.turn)) + SITE_PATIENCE:
				return {}
		if plan.is_empty():
			return {}
	var size := UnitDatabase.get_unit(plan[0]).size
	if Rect2i(plan[1], Vector2i(size, size)).has_point(unit.cell):
		_plans.erase(unit)
		# original TaskCreateBuilding: from "average" ×2 for mines and when the constructor is almost full
		# and no raw material must be kept back
		var fast: bool = _match.config.computer_level >= FAST_PRODUCE_FROM and (plan[0] == Economy.MINE \
				or (unit.cargo >= unit.data.storage - 2 and not _need_raw_reserve()))
		return {"kind": "build", "unit": unit, "unit_id": plan[0], "site": plan[1], "rate": 2 if fast else 1, "why": "build order"}
	if _moved.has(unit) or unit.moves_left <= 0:
		return {}
	_moved[unit] = true
	var target := _site_entry(unit, plan[1], size)
	if target.x < 0:
		_plans.erase(unit)
		return {}
	return {"kind": "move", "unit": unit, "cell": target, "why": "to site for %s" % plan[0]}


## Engineer: first connect buildings away from the network (the next cell of the connection: drive there, build),
## then storage when the network is almost full. If it lacks raw material, it reloads.
func _engineer_action(unit: UnitState) -> Dictionary:
	if unit.cargo < ENGINEER_RESERVE:
		var reload := _reload_action(unit, unit.data.storage - unit.cargo)
		if not reload.is_empty():
			return reload
	if unit.cargo < Construction.raw_per_turn(ENGINEER, 1):
		return {}
	if _generator_wanted(unit):
		if not _enough_raw(unit, Economy.GENERATOR):
			return _reload_action(unit, _raw_for(unit, Economy.GENERATOR))
		var site := _store_site(unit, Economy.GENERATOR)
		if site.x >= 0:
			return _small_build(unit, Economy.GENERATOR, site, "next factory needs power")
	var way := _connector_way(unit)
	if not way.is_empty() and not _other_heading(unit, CONNECTOR):
		var connect := _small_build(unit, CONNECTOR, way[0], "connect building")
		if not connect.is_empty():                 # not reachable: better do something else than stand around
			return connect
	var platform := _platform_action(unit)
	if not platform.is_empty():
		return platform
	if _pads_wanted():
		if not _enough_raw(unit, Construction.LANDING_PAD):
			return _reload_action(unit, _raw_for(unit, Construction.LANDING_PAD))
		var pad := _turret_site(unit, Construction.LANDING_PAD)
		if pad.x >= 0:
			return _small_build(unit, Construction.LANDING_PAD, pad, "planes need a pad")
	var store := _store_needed()
	if store != "" and _enough_raw(unit, store) and not _other_heading(unit, store):
		var cell := _store_site(unit, store)
		if cell.x >= 0:
			return _small_build(unit, store, cell, "complex nearly full")
	var turret := _next_turret()
	if turret != "" and not _other_heading(unit, turret):
		if not _enough_raw(unit, turret):
			return _reload_action(unit, _raw_for(unit, turret))
		var cell := _turret_site(unit, turret)
		if cell.x >= 0:
			return _small_build(unit, turret, cell, "defense")
	return {}


## Engineer: if a mine is missing and the ground lies only at the coast or in the water, it lays
## platforms there and clears the cell for the constructor.
func _platform_action(unit: UnitState) -> Dictionary:
	if _platform_site == Construction.NO_SITE:
		if _match.turn < _platform_search_turn or Economy.MINE not in _missing(unit) \
				or _find_mine_site(unit) != Construction.NO_SITE:
			return {}
		_platform_site = _find_coast_site(unit)
		if _platform_site == Construction.NO_SITE:
			_platform_search_turn = _match.turn + PLATFORM_SEARCH_EVERY   # the search costs time: not every turn
			return {}
	var rect := Rect2i(_platform_site, Vector2i(2, 2))
	for y in 2:
		for x in 2:
			var c := _platform_site + Vector2i(x, y)
			if _can_place(Construction.WATER_PLATFORM, c, unit):
				return _small_build(unit, Construction.WATER_PLATFORM, c, "platform for mine")
	if not rect.has_point(unit.cell) or _moved.has(unit) or unit.moves_left <= 0:
		if not rect.has_point(unit.cell):
			_platform_site = Construction.NO_SITE      # done: the constructor now finds the spot by itself
		return {}
	for y in range(rect.position.y - 1, rect.end.y + 1):
		for x in range(rect.position.x - 1, rect.end.x + 1):
			var c := Vector2i(x, y)
			if not rect.has_point(c) and _match.pathfinder.can_enter(unit, c):
				_moved[unit] = true
				return {"kind": "move", "unit": unit, "cell": c, "why": "clears site for mine"}
	return {}


## Best mine spot with coast or water: every cell is free and land or allows a platform.
func _find_coast_site(unit: UnitState) -> Vector2i:
	var gold_allowed := _match.config.computer_level >= GOLD_FROM
	var site := _best_coast_site(unit, gold_allowed and _plan_mines_done())
	if site == Construction.NO_SITE and gold_allowed and not _plan_mines_done():
		site = _best_coast_site(unit, true)
	return site


func _best_coast_site(unit: UnitState, gold_wanted: bool) -> Vector2i:
	var center := _center()
	var scored: Array[Array] = []
	for y in range(center.y - MINE_SEARCH, center.y + MINE_SEARCH + 1):
		for x in range(center.x - MINE_SEARCH, center.x + MINE_SEARCH + 1):
			var site := Vector2i(x, y)
			var value := _deposit_value(site, gold_wanted)
			if value >= MIN_DEPOSIT and _coast_site_free(site, unit):
				scored.append([value - (site - center).length() * DISTANCE_PENALTY, site])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for i in mini(RELOAD_TRIES, scored.size()):
		if _site_entry(unit, scored[i][1], 2).x >= 0:
			return scored[i][1]
	return Construction.NO_SITE


func _coast_site_free(site: Vector2i, unit: UnitState) -> bool:
	for y in 2:
		for x in 2:
			var c := site + Vector2i(x, y)
			if not _match.map.has_cell(c) or _match.map.get_terrain(c) == MapData.Terrain.BLOCKED \
					or _match.rubble_at(c) or _match.pad_at(c) or _match.mine_at(c):
				return false
			var other := _match.blocker(unit, c)
			if other and other != unit:
				return false
	return true


## Are landing pads missing for the aircraft (or those from the air unit plant)? At least one as soon as it stands.
func _pads_wanted() -> bool:
	if not _production.has(AIR_PLANT):
		return false
	var planes := 0
	var pads := 0
	var plant := false
	for unit in _match.units:
		if unit.team != _team:
			continue
		if unit.unit_id == AIR_PLANT:
			plant = true
		elif unit.unit_id == Construction.LANDING_PAD or (unit.at_site() and unit.build_unit == Construction.LANDING_PAD):
			pads += 1
		elif unit.data.built_by == AIR_PLANT and _is_combat(unit.unit_id):
			planes += 1
	return plant and pads < maxi(1, ceili(planes / float(PLANES_PER_PAD)))


## Next turret of the list that is still missing: of each kind as many as appear in the list up to there.
func _next_turret() -> String:
	var counts := {}
	for unit in _match.units:
		if unit.team == _team:
			counts[unit.unit_id] = counts.get(unit.unit_id, 0) + 1
			if unit.at_site():
				counts[unit.build_unit] = counts.get(unit.build_unit, 0) + 1
	var wanted := {}
	for turret: String in _turrets:
		wanted[turret] = wanted.get(turret, 0) + 1
		if counts.get(turret, 0) < wanted[turret]:
			return turret
	return ""


## Cell for a turret: at the network (not on a connector), far from the station and from the
## other turrets – so they spread all around. (-1,-1) = none.
func _turret_site(unit: UnitState, unit_id: String) -> Vector2i:
	var main := _main_cells()
	var center := _center()
	var others: Array[Vector2i] = []
	for other in _match.units:
		if other.team == _team and other.unit_id in TURRET_LEVEL:
			others.append(other.cell)
	var scored: Array[Array] = []
	var seen := {}
	for c: Vector2i in main:
		for d in NEIGHBORS:
			var n: Vector2i = c + d
			if seen.has(n) or main.has(n):
				continue
			seen[n] = true
			if not _can_place(unit_id, n, unit) or _match.connector_at(n) or not _has_way_out(n, 1, unit):
				continue
			var spread := 8.0                      # no other turret: no matter how far
			for o in others:
				spread = minf(spread, (n - o).length())
			scored.append([(n - center).length() + spread * 2.0, n])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for i in mini(RELOAD_TRIES, scored.size()):
		if scored[i][1] == unit.cell or can_reach(unit, scored[i][1]):
			return scored[i][1]
	return Vector2i(-1, -1)


## One-cell building of the engineer: standing there = build, else drive there.
func _small_build(unit: UnitState, unit_id: String, cell: Vector2i, why: String) -> Dictionary:
	if unit.cell == cell:
		return {"kind": "build", "unit": unit, "unit_id": unit_id, "site": cell, "why": why}
	if _moved.has(unit) or unit.moves_left <= 0 or not can_reach(unit, cell):
		return {}
	_moved[unit] = true
	_heading[unit] = unit_id
	return {"kind": "move", "unit": unit, "cell": cell, "why": "to site for %s" % unit_id}


## Is another engineer already setting off to build exactly that?
func _other_heading(asker: UnitState, unit_id: String) -> bool:
	for unit: UnitState in _heading:
		if unit != asker and _heading[unit] == unit_id:
			return true
	return false


## Would the next consumer have no power? As long as no power plant stands or is being built, the engineer builds
## a generator: it is done in 4 instead of 12 turns and does not block the constructor.
func _generator_wanted(asker: UnitState) -> bool:
	var counts := {}
	var demand := 0
	for unit in _match.units:
		if unit.team != _team:
			continue
		counts[unit.unit_id] = counts.get(unit.unit_id, 0) + 1
		demand += Economy.CONSUMERS.get(unit.unit_id, 0)
		if unit.at_site():
			counts[unit.build_unit] = counts.get(unit.build_unit, 0) + 1
			demand += Economy.CONSUMERS.get(unit.build_unit, 0)
	var generators: int = counts.get(Economy.GENERATOR, 0)
	if counts.get(STATION, 0) > 0 or generators >= MAX_GENERATORS or _other_heading(asker, Economy.GENERATOR):
		return false
	var missing := _missing()
	if not missing.is_empty():
		demand += Economy.CONSUMERS.get(missing[0], 0)
	return generators < demand


## Reload: if it stands at the network, fetch raw material; else drive there. {} = nothing to fetch or already done.
func _reload_action(unit: UnitState, wanted: int) -> Dictionary:
	var group := _main_group()
	var have := Economy.stored(group, "raw")
	if have <= 0 or _reloaded.has(unit) or group.is_empty():
		return {}
	for building: UnitState in group:
		if _match.logistics.is_transfer_target(unit, building):
			_reloaded[unit] = true
			# better fill up: the network would otherwise just overflow
			var amount := mini(maxi(wanted, unit.data.storage - unit.cargo), have)
			return {"kind": "reload", "unit": unit, "target": building, "amount": amount, "why": "needs raw"}
	if _moved.has(unit) or unit.moves_left <= 0:
		return {}
	_moved[unit] = true
	var cell := _cell_beside(unit, group)
	return {"kind": "move", "unit": unit, "cell": cell, "why": "to complex for raw"} if cell.x >= 0 else {}


## Next reachable cell beside the network.
func _cell_beside(unit: UnitState, group: Array) -> Vector2i:
	var cells: Array[Vector2i] = []
	for building: UnitState in group:
		if building.data.connector:
			continue
		for c in building.occupied_cells():
			for d in NEIGHBORS:
				if _match.pathfinder.can_enter(unit, c + d):
					cells.append(c + d)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - unit.cell).length_squared() < (b - unit.cell).length_squared())
	for i in mini(RELOAD_TRIES, cells.size()):
		if can_reach(unit, cells[i]):
			return cells[i]
	return Vector2i(-1, -1)


## Entries of the build plan still missing (whatever stands, is being built or another builder plans counts).
func _missing(asker: UnitState = null) -> Array[String]:
	var result: Array[String] = []
	var counts := {}
	for unit in _match.units:
		if unit.team == _team:
			counts[unit.unit_id] = counts.get(unit.unit_id, 0) + 1
			if unit.at_site():
				counts[unit.build_unit] = counts.get(unit.build_unit, 0) + 1
	for builder: UnitState in _plans:
		if builder != asker and builder in _match.units:
			counts[_plans[builder][0]] = counts.get(_plans[builder][0], 0) + 1
	for entry: Array in _build_order + _growth:
		if counts.get(entry[0], 0) < entry[1] and entry[0] not in result:
			result.append(entry[0])
	if uses_transports():                          # no land route: air unit plant and shipyard (transporters) before research and training
		var later := result.filter(func(id: String) -> bool: return id in [HABITAT, RESEARCH_CENTER, TRAINING_HALL])
		result = result.filter(func(id: String) -> bool: return id not in later) as Array[String]
		result.append_array(later)
	# mine by need (original UpdateMiningNeeds) when the mines of the build list stand
	if Economy.MINE not in result and _plan_mines_done() and _mining_shortage() != "":
		result.append(Economy.MINE)
	# workshop (depot, hangar, dock, barracks) as soon as a matching factory stands
	for shop: Array in SHOPS:
		if shop[0].any(func(f: String) -> bool: return counts.get(f, 0) > 0) and counts.get(shop[1], 0) < 1 \
				and shop[1] not in result:
			result.append(shop[1])
	# gold after the build plan: first the mine, then the radio tower, then power for it
	if _match.config.computer_level >= GOLD_FROM and _knows_gold():
		if _needs_gold_mine():
			if Economy.MINE not in result and counts.get(Economy.MINE, 0) < _planned_mines() + GOLD_EXTRA_MINES:
				result.append(Economy.MINE)
		elif counts.get(Economy.REFINERY, 0) < 1:
			result.append(Economy.REFINERY)
		elif _refinery_lacks_power() and counts.get(STATION, 0) < MAX_STATIONS and STATION not in result:
			result.append(STATION)
	return result


## Is the radio tower pending because no power is left in the network and no power plant is off any more?
func _refinery_lacks_power() -> bool:
	var group := _main_group()
	var off := group.any(func(u: UnitState) -> bool: return u.unit_id == Economy.REFINERY and not u.powered)
	off = off or _idle_gold_mine(group) != null
	return off and _spare_power(group) < Economy.MINE_POWER and _idle_plant(group) == null


## Power left in the network.
func _spare_power(group: Array) -> int:
	var power := 0
	for unit: UnitState in group:
		if unit.powered:
			power += Economy.power_rate(unit.unit_id)
	return power


## Mine on gold that is still off – as long as mining does not suffice for the refinery.
func _idle_gold_mine(group: Array) -> UnitState:
	if Economy.allocation(_match.resources, group).reachable.gold >= Economy.REFINERY_GOLD:
		return null
	for unit: UnitState in group:
		if unit.unit_id == Economy.MINE and not unit.powered and not _switched.has(unit) \
				and Economy.deposits(_match.resources, unit).gold > 0:
			return unit
	return null


func _idle_plant(group: Array) -> UnitState:
	for unit: UnitState in group:
		if Economy.PLANTS.has(unit.unit_id) and not unit.powered and not _switched.has(unit):
			return unit
	return null


## Has the team found gold within reach of the station?
func _knows_gold() -> bool:
	if _gold_known < 0:
		_gold_known = 0
		var center := _center()
		for y in range(center.y - MINE_SEARCH, center.y + MINE_SEARCH + 1):
			for x in range(center.x - MINE_SEARCH, center.x + MINE_SEARCH + 1):
				var c := Vector2i(x, y)
				if _match.resources.has_cell(c) and _match.resources.is_explored(_team, c) \
						and _match.resources.get_type(c) == ResourceMap.Type.GOLD:
					_gold_known = 1
					return true
	return _gold_known == 1


## Does the network not mine enough gold for the refinery, not even by reallocating?
func _needs_gold_mine() -> bool:
	var gold := 0
	for unit in _match.units:
		if unit.team == _team and unit.unit_id == Economy.MINE:
			gold += Economy.deposits(_match.resources, unit).gold
	return gold < Economy.REFINERY_GOLD


func _planned_mines() -> int:
	for i in range(_build_order.size() - 1, -1, -1):
		if _build_order[i][0] == Economy.MINE:
			return _build_order[i][1]
	return 0


func _raw_for(unit: UnitState, unit_id: String) -> int:
	return Construction.raw_per_turn(unit.unit_id, 1) * _match.build_turns(_team, unit_id)


func _enough_raw(unit: UnitState, unit_id: String) -> bool:
	return unit.cargo >= _raw_for(unit, unit_id)


## Network of the station (without a station: the largest).
func _main_group() -> Array:
	var best: Array = []
	for group in Economy.complexes(_match, _team):
		if group.any(func(u: UnitState) -> bool: return u.unit_id == Economy.MINE and u.cell == _center()):
			return group
		if group.size() > best.size():
			best = group
	return best


## Cells of the main network.
func _main_cells() -> Dictionary:
	var cells := {}
	for unit: UnitState in _main_group():
		for c in unit.occupied_cells():
			cells[c] = true
	return cells


func _find_site(builder: UnitState, unit_id: String) -> Vector2i:
	if unit_id in [SHIPYARD, DOCK]:
		return _find_water_site(builder, unit_id)
	return _find_mine_site(builder) if unit_id == Economy.MINE else _find_building_site(builder, unit_id)


## Shipyard and dock: next spot on the water of the base; the engineer then connects them to the network.
func _find_water_site(builder: UnitState, unit_id: String) -> Vector2i:
	var center := _center()
	var size := UnitDatabase.get_unit(unit_id).size
	var candidates: Array[Vector2i] = []
	for y in range(center.y - MINE_SEARCH, center.y + MINE_SEARCH + 1):
		for x in range(center.x - MINE_SEARCH, center.x + MINE_SEARCH + 1):
			var site := Vector2i(x, y)
			if _sea_cells.has(site) and _can_place(unit_id, site, builder) \
					and _has_way_out(site, size, builder):
				candidates.append(site)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - center).length_squared() < (b - center).length_squared())
	for i in mini(RELOAD_TRIES, candidates.size()):
		if _site_entry(builder, candidates[i], size).x >= 0:
			return candidates[i]
	return Construction.NO_SITE


## Largest water within reach of the base (at least SEA_MIN_CELLS cells), else {}.
func _home_sea() -> Dictionary:
	var center := _center()
	var best := {}
	var seen := {}
	for y in range(center.y - MINE_SEARCH, center.y + MINE_SEARCH + 1):
		for x in range(center.x - MINE_SEARCH, center.x + MINE_SEARCH + 1):
			var c := Vector2i(x, y)
			if seen.has(c) or _match.map.get_terrain(c) != MapData.Terrain.WATER:
				continue
			var region := flood(_match.map, c, [MapData.Terrain.WATER])
			seen.merge(region)
			if region.size() > best.size():
				best = region
	return best if best.size() >= SEA_MIN_CELLS else {}


## Does the map have enough water for ships anywhere? (purchase: the landing site is not fixed yet then)
static func map_has_sea(map: MapData) -> bool:
	var seen := {}
	for y in map.size.y:
		for x in map.size.x:
			var c := Vector2i(x, y)
			if seen.has(c) or map.get_terrain(c) != MapData.Terrain.WATER:
				continue
			var region := flood(map, c, [MapData.Terrain.WATER])
			if region.size() >= SEA_MIN_CELLS:
				return true
			seen.merge(region)
	return false


## Connected cells of these terrain kinds from start: {cell: true}.
static func flood(map: MapData, start: Vector2i, terrains: Array) -> Dictionary:
	var cells := {start: true}
	var todo: Array[Vector2i] = [start]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for d in NEIGHBORS:
			var n: Vector2i = c + d
			if not cells.has(n) and map.has_cell(n) and map.get_terrain(n) in terrains:
				cells[n] = true
				todo.append(n)
	return cells


## Does this team build and use transporters?
func uses_transports() -> bool:
	if _no_land_sites != _match.landing_sites.size():
		_no_land_sites = _match.landing_sites.size()
		_no_land = _no_land_route()
	return _no_land and _match.config.computer_level >= TRANSPORT_FROM


## Land on which the station stands.
func home_land() -> Dictionary:
	if _home_land.is_empty():
		_home_land = flood(_match.map, _center(), [MapData.Terrain.LAND])
	return _home_land


## All land areas of the map, the largest first.
func land_regions() -> Array[Dictionary]:
	if _land_regions.is_empty():
		var seen := {}
		for y in _match.map.size.y:
			for x in _match.map.size.x:
				var cell := Vector2i(x, y)
				if not seen.has(cell) and _match.map.get_terrain(cell) == MapData.Terrain.LAND:
					var region := flood(_match.map, cell, [MapData.Terrain.LAND])
					seen.merge(region)
					_land_regions.append(region)
		_land_regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.size() > b.size())
	return _land_regions


## Can land units reach no other landing site? Then aircraft and ships must step in.
func _no_land_route() -> bool:
	var region := flood(_match.map, _center(), [MapData.Terrain.LAND])
	for team: int in _match.landing_sites:
		if team != _team and region.has(_match.landing_sites[team]):
			return false
	return _match.landing_sites.size() > 1


## Workshop (depot, hangar, dock, barracks): reload, repair and from expert upgrade, then the
## unit out again. If the workshop can do nothing more (no raw material in the network), also out.
func _shop_action() -> Dictionary:
	for shop in _match.units:
		if shop.team != _team or not _match.workshop.is_shop(shop) or shop.loaded.is_empty() or _done.has(shop):
			continue
		for unit: UnitState in shop.loaded:
			var upgrade := upgrades(unit) and _match.workshop.can_shop_upgrade(shop, unit)
			if not _served.has([shop, unit]) and (upgrade or _match.workshop.can_shop_reload(shop, unit) or _match.workshop.can_shop_repair(shop, unit)):
				_served[[shop, unit]] = true
				return {"kind": "shop", "unit": shop, "target": unit, "upgrade": upgrade, "why": "needs service"}
			var fine := unit.hit_points >= unit.data.hit_points and (unit.data.weapon == null or unit.ammo >= unit.data.weapon.ammo) \
					and not upgrades(unit)
			if fine or _match.workshop.shop_raw(shop) <= 0:
				var cells := _match.logistics.unload_cells(shop, unit)
				if not cells.is_empty():
					return {"kind": "unload", "unit": shop, "target": unit, "cell": cells[0], "why": "ready" if fine else "no raw material"}
		_done[shop] = true
	return {}


## Is upgrading this unit worth it (original AiPlayer::ShouldUpgradeUnit, from expert)? The team's current model
## must be clearly better: more range or shots, hits, attack or speed +30 %,
## armour or sight +20 %. Constructors, engineers, bulldozers and minelayers never, alien units never.
func upgrades(unit: UnitState) -> bool:
	if _match.config.computer_level < UPGRADE_FROM or not unit.data.is_mobile() \
			or unit.unit_id in [CONSTRUCTOR, ENGINEER, "bulldozer", "mine_layer", "sea_mine_layer"] \
			or unit.unit_id.begins_with("alien_") or unit.mark >= _match.teams[unit.team].get_mark(unit.unit_id):
		return false
	var old := unit.data
	var new := _match.teams[unit.team].get_stats(unit.unit_id)
	if old.weapon and new.weapon and (old.weapon.range < new.weapon.range or old.weapon.shots < new.weapon.shots
			or old.weapon.attack * 13 < new.weapon.attack * 10):
		return true
	return old.hit_points * 13 < new.hit_points * 10 or old.armor * 12 < new.armor * 10 \
			or old.movement.points * 13 < new.movement.points * 10 or old.scan * 12 < new.scan * 10


## Construction site right at the network, close to the station: free, reachable, and a cell stays free for driving out.
func _find_building_site(builder: UnitState, unit_id: String) -> Vector2i:
	var main := _main_cells()
	var size := UnitDatabase.get_unit(unit_id).size
	var center := _center()
	var blocking := _blocking_cells(builder)
	var candidates: Array[Vector2i] = []
	for y in range(center.y - SITE_SEARCH, center.y + SITE_SEARCH + 1):
		for x in range(center.x - SITE_SEARCH, center.x + SITE_SEARCH + 1):
			var site := Vector2i(x, y)
			if _spaced_site(site, size, main, blocking) and _can_place(unit_id, site, builder) \
					and _has_way_out(site, size, builder):
				candidates.append(site)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - center).length_squared() < (b - center).length_squared())
	for site in candidates:
		if _site_entry(builder, site, size).x >= 0:
			return site
	return Construction.NO_SITE


## Mine: the best spot by what the team has already found – raw material counts most,
## distance to the station reduces (connectors cost). No cheating: only explored cells count.
func _find_mine_site(builder: UnitState) -> Vector2i:
	var gold_allowed := _match.config.computer_level >= GOLD_FROM
	var short := _mining_shortage() if _plan_mines_done() else ""
	if short in ["raw", "fuel"]:                   # mine by need: where this kind exists
		var found := _best_mine_site(builder, false, short == "fuel")
		if found != Construction.NO_SITE:
			return found
	var site := _best_mine_site(builder, gold_allowed and _plan_mines_done())
	if site == Construction.NO_SITE and gold_allowed and not _plan_mines_done():
		site = _best_mine_site(builder, true)      # no raw material within reach any more: then gold
	return site


func _best_mine_site(builder: UnitState, gold_wanted: bool, fuel_wanted := false) -> Vector2i:
	var center := _center()
	var scored: Array[Array] = []
	for y in range(center.y - MINE_SEARCH, center.y + MINE_SEARCH + 1):
		for x in range(center.x - MINE_SEARCH, center.x + MINE_SEARCH + 1):
			var site := Vector2i(x, y)
			var value := _deposit_value(site, gold_wanted, fuel_wanted)
			if value < MIN_DEPOSIT or not _can_place(Economy.MINE, site, builder) \
					or not _has_way_out(site, 2, builder):
				continue
			scored.append([value - (site - center).length() * DISTANCE_PENALTY, site])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for i in mini(RELOAD_TRIES, scored.size()):
		if _site_entry(builder, scored[i][1], 2).x >= 0:
			return scored[i][1]
	return Construction.NO_SITE


## Are all mines of the build plan already there (then the next one is for gold)?
func _plan_mines_done() -> bool:
	var mines := 0
	for unit in _match.units:
		if unit.team == _team and (unit.unit_id == Economy.MINE or (unit.at_site() and unit.build_unit == Economy.MINE)):
			mines += 1
	return mines >= _planned_mines()


## Is mining missing? As in the original (TaskManageBuildings::UpdateMiningNeeds): need per kind against what
## the mines (also those under construction) could mine at most – 16 per mine, fuel first, then
## raw material, then gold. Returns the first kind that does not suffice, else "".
##   raw material: (cargo of the builders − 40 per constructor − 20 per engineer − 50) / 10, minus the usage
##                 of all factories at ×1 (also those under construction), plus storage / 10
##   fuel:         −5, minus all power plants, plus storage / 10
##   gold:         (from GOLD_FROM) minus the radio tower (planned and existing), plus storage / 20
func _mining_shortage() -> String:
	var raw := 0
	var fuel := -5
	var gold := -Economy.REFINERY_GOLD if _match.config.computer_level >= GOLD_FROM else 0
	var mines: Array[Vector2i] = []
	for unit in _match.units:
		if unit.team != _team:
			continue
		if unit.unit_id == CONSTRUCTOR:
			raw += unit.cargo - 40
		elif unit.unit_id == ENGINEER:
			raw += unit.cargo - 20
		var kind := unit.unit_id
		if unit.at_site():
			kind = unit.build_unit
			if kind == Economy.MINE:
				mines.append(unit.build_site)
		elif unit.data.is_mobile():
			continue
		elif kind == Economy.MINE:
			mines.append(unit.cell)
		if Construction.is_factory(kind):
			raw -= Construction.raw_per_turn(kind, 1) * 10   # ×10, because the cargo part is divided by 10 below
		if Economy.PLANTS.has(kind):
			fuel -= Economy.PLANTS[kind][0]
		if kind == Economy.REFINERY and _match.config.computer_level >= GOLD_FROM:
			gold -= Economy.REFINERY_GOLD
		if not unit.at_site():
			match unit.data.cargo_type:
				"raw": raw += unit.cargo
				"fuel": fuel += unit.cargo / 10
				"gold": gold += unit.cargo / 20
	raw = (raw - 50) / 10
	for builder: UnitState in _plans:              # planned mines already count
		if builder in _match.units and _plans[builder][0] == Economy.MINE:
			mines.append(_plans[builder][1])
	for cell in mines:
		var deposits := _site_deposits(cell)
		var limit := Economy.MINE_OUTPUT
		for kind: String in ["fuel", "raw", "gold"]:
			var need := -(fuel if kind == "fuel" else (raw if kind == "raw" else gold))
			if need <= 0:
				continue
			var cover := mini(mini(need, limit), deposits[kind])
			limit -= cover
			match kind:
				"fuel": fuel += cover
				"raw": raw += cover
				"gold": gold += cover
	return "fuel" if fuel < 0 else ("raw" if raw < 0 else ("gold" if gold < 0 else ""))


## What the ground under a mine (top left corner) yields at most – per kind.
func _site_deposits(cell: Vector2i) -> Dictionary:
	var result := {"raw": 0, "fuel": 0, "gold": 0}
	for y in 2:
		for x in 2:
			var c := cell + Vector2i(x, y)
			if not _match.resources.has_cell(c):
				continue
			match _match.resources.get_type(c):
				ResourceMap.Type.RAW: result.raw += _match.resources.get_amount(c)
				ResourceMap.Type.FUEL: result.fuel += _match.resources.get_amount(c)
				ResourceMap.Type.GOLD: result.gold += _match.resources.get_amount(c)
	for key: String in result:
		result[key] = mini(result[key], ResourceMap.MAX_AMOUNT)
	return result


## What the ground under a 2×2 spot yields by the team's knowledge; raw material twice, for the gold mine
## only gold counts.
func _deposit_value(site: Vector2i, gold_wanted := false, fuel_wanted := false) -> int:
	var value := 0
	for y in 2:
		for x in 2:
			var c := site + Vector2i(x, y)
			if _match.resources.has_cell(c) and _match.resources.is_explored(_team, c):
				var amount := _match.resources.get_amount(c)
				var type := _match.resources.get_type(c)
				if gold_wanted:
					value += amount if type == ResourceMap.Type.GOLD else 0
				elif fuel_wanted:
					value += amount if type == ResourceMap.Type.FUEL else 0
				else:
					value += amount * 2 if type == ResourceMap.Type.RAW else amount
	return value


## Storage the network needs: one kind is almost full (or has no storage at all) and there are not too many yet.
func _store_needed() -> String:
	var group := _main_group()
	for kind: String in STORES:
		var unit_id: String = STORES[kind][0]
		var count := 0
		for unit in _match.units:
			if unit.team == _team and (unit.unit_id == unit_id or (unit.build_unit == unit_id and unit.at_site())):
				count += 1
		if count >= STORES[kind][1]:
			continue
		var capacity := Economy.capacity(group, kind)
		var mined := _mining(group, kind + "_mining")
		if capacity == 0 and mined > 0:
			return unit_id
		if capacity > 0 and Economy.stored(group, kind) >= capacity * STORE_FULL:
			return unit_id
	return ""


## Cell for a storage: right at the network, closest to the engineer, with a way out.
func _store_site(unit: UnitState, unit_id: String) -> Vector2i:
	var main := _main_cells()
	var candidates: Array[Vector2i] = []
	var seen := {}
	for c: Vector2i in main:
		for d in NEIGHBORS:
			var n: Vector2i = c + d
			if not seen.has(n) and not main.has(n):
				seen[n] = true
				if _can_place(unit_id, n, unit) and _has_way_out(n, 1, unit):
					candidates.append(n)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - unit.cell).length_squared() < (b - unit.cell).length_squared())
	for i in mini(RELOAD_TRIES, candidates.size()):
		if candidates[i] == unit.cell or can_reach(unit, candidates[i]):
			return candidates[i]
	return Vector2i(-1, -1)


func _center() -> Vector2i:
	return _match.landing_sites.get(_team, Vector2i.ZERO)


## Cells next to which no new building may stand side by side: own buildings (without connectors and
## ground cover) and the construction sites other constructors plan right now.
func _blocking_cells(builder: UnitState) -> Dictionary:
	var cells := {}
	for unit: UnitState in _match.units:
		if unit.team != _team or unit.data.is_mobile() or unit.data.connector or unit.data.ground_cover:
			continue
		for c in unit.occupied_cells():
			cells[c] = true
	for other: UnitState in _plans:
		var plan: Array = _plans[other]
		if other == builder or plan.is_empty():
			continue
		var size := UnitDatabase.get_unit(plan[0]).size
		for y in size:
			for x in size:
				cells[plan[1] + Vector2i(x, y)] = true
	return cells


## Construction site as in the original (TaskManageBuildings.MarkBuildingAreas): one cell of space at the side to every
## building – the lane for connectors and vehicles –, diagonally it may touch. It is connected
## via a connector of the network right beside it or via a free lane to a building of the
## network (an engineer lays that afterwards, see _connector_way).
func _spaced_site(site: Vector2i, size: int, main: Dictionary, blocking: Dictionary) -> bool:
	var rect := Rect2i(site, Vector2i(size, size))
	var linked := false
	for y in size:
		for x in size:
			var c := site + Vector2i(x, y)
			for d in NEIGHBORS:
				var n: Vector2i = c + d
				if rect.has_point(n):
					continue
				if blocking.has(n):
					return false                       # beside a building at the side: no lane
				if linked:
					continue
				if main.has(n):
					linked = true                      # connector of the network right beside it
				elif main.has(n + d) and _gap_ok(n):
					linked = true                      # one lane further on stands the network
	return linked


## A connector can lie in the lane later (terrain; vehicles there drive away).
func _gap_ok(cell: Vector2i) -> bool:
	return _match.map.has_cell(cell) and _match.map.get_terrain(cell) != MapData.Terrain.BLOCKED \
			and not _match.rubble_at(cell) and not _match.pad_at(cell) and not _match.mine_at(cell)


func _has_way_out(site: Vector2i, size: int, builder: UnitState) -> bool:
	var rect := Rect2i(site, Vector2i(size, size))
	for y in range(site.y - 1, site.y + size + 1):
		for x in range(site.x - 1, site.x + size + 1):
			var c := Vector2i(x, y)
			if not rect.has_point(c) and _match.pathfinder.can_enter(builder, c):
				return true
	return false


## Cell of the construction site that the builder reaches (the nearest); (-1,-1) = none.
func _site_entry(builder: UnitState, site: Vector2i, size: int) -> Vector2i:
	var cells: Array[Vector2i] = []
	for y in size:
		for x in size:
			cells.append(site + Vector2i(x, y))
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - builder.cell).length_squared() < (b - builder.cell).length_squared())
	for c in cells:
		if c == builder.cell or can_reach(builder, c):
			return c
	return Vector2i(-1, -1)


## Construction site valid (Construction.can_place) and does not wall in another own builder: whoever stands next to
## the spot keeps a free neighbour cell. Otherwise it would be stuck for the rest of the match.
func _can_place(unit_id: String, site: Vector2i, builder: UnitState) -> bool:
	if not Construction.can_place(_match, unit_id, site, builder):
		return false
	var data := UnitDatabase.get_unit(unit_id)
	var size := data.size
	var rect := Rect2i(site, Vector2i(size, size))
	if not _keeps_exits(unit_id, data, rect):
		return false
	var near := rect.grow(1)
	for other in _all_builders:
		if other == builder or not near.has_point(other.cell) or rect.has_point(other.cell):
			continue
		var free := false
		for y in range(-1, 2):
			for x in range(-1, 2):
				var c := other.cell + Vector2i(x, y)
				if c != other.cell and not rect.has_point(c) and _match.pathfinder.can_enter(other, c):
					free = true
		if not free:
			return false
	return true


## Factory exits: after every building each own factory (and workshop) keeps at least FACTORY_EXITS neighbour cells
## without buildings on which a finished unit can come out – otherwise it builds nothing any more (original:
## TaskActivate has the exit cleared; buildings do not clear away by themselves).
func _keeps_exits(unit_id: String, data: UnitData, rect: Rect2i) -> bool:
	if data.ground_cover or data.connector or data.is_mobile():
		return true                                # is driven over
	var factories := _with_exits()
	if (Construction.is_factory(unit_id) or unit_id in GROUND_SHOPS) and unit_id != AIR_PLANT:
		var probe := UnitState.new(unit_id, _match.teams[_team].get_stats(unit_id), _team, rect.position)
		factories.append(probe)                    # the new factory itself also needs exits
	for factory in factories:
		if factory.unit_id == AIR_PLANT:
			continue
		var cells := factory.occupied_cells()
		var area := Rect2i(factory.cell, Vector2i(factory.data.size, factory.data.size))
		if not area.grow(1).intersects(rect):
			continue
		var free := 0
		for c in _ring(cells):
			if not rect.has_point(c) and _exit_possible(factory, c):
				free += 1
		if free < FACTORY_EXITS:
			return false
	return true


## Neighbour cells (also diagonal) of an area.
static func _ring(cells: Array[Vector2i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for c in cells:
		for y in range(-1, 2):
			for x in range(-1, 2):
				var n := c + Vector2i(x, y)
				if n not in cells and n not in result:
					result.append(n)
	return result


## Buildings that need exits: factories and workshops you drive into (depot, barracks, dock).
func _with_exits() -> Array[UnitState]:
	var result := _factories()
	for unit in _match.units:
		if unit.team == _team and unit.unit_id in GROUND_SHOPS and not unit.at_site():
			result.append(unit)
	return result


## Can a finished unit come out of the factory here (as far as buildings go)? Terrain matching
## (shipyard: water, else land) and no building on it; vehicles do not count, they drive away.
func _exit_possible(factory: UnitState, cell: Vector2i) -> bool:
	if not _match.map.has_cell(cell):
		return false
	var terrain := _match.pathfinder.terrain_at(cell)
	if terrain == MapData.Terrain.BLOCKED:
		return false
	if factory.unit_id in [SHIPYARD, DOCK]:
		if terrain == MapData.Terrain.LAND:
			return false
	elif terrain == MapData.Terrain.WATER:
		return false
	var other := _match.unit_at(cell)
	return other == null or other.data.is_mobile()


## Cells that should stay free: neighbour cells of the own factories (without the air unit plant – aircraft
## take off above the factory) on which a finished unit can come out. cell -> factory.
func factory_exits() -> Dictionary:
	var result := {}
	for factory in _with_exits():
		if factory.unit_id == AIR_PLANT:
			continue
		for c in _ring(factory.occupied_cells()):
			if _exit_possible(factory, c):
				result[c] = factory
	return result


## Is there a path to this cell? The pathfinding blocks the whole map anew on every call and
## is therefore expensive; check first whether the cell lies in the area the unit reaches at all
## (filled once per turn and position). So walled-in or cut-off builders do not search
## dozens of paths that all fail. Cell like the path: 8 neighbours, cells by can_plan.
func can_reach(unit: UnitState, cell: Vector2i) -> bool:
	var entry: Array = _reach.get(unit, [])
	if entry.is_empty() or entry[0] != unit.cell:
		entry = [unit.cell, _reachable(unit)]
		_reach[unit] = entry
	return entry[1].has(cell) and not _match.pathfinder.find_path(unit, cell).is_empty()


func _reachable(unit: UnitState) -> Dictionary:
	var cells := {unit.cell: true}
	var todo: Array[Vector2i] = [unit.cell]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for y in range(-1, 2):
			for x in range(-1, 2):
				var n := c + Vector2i(x, y)
				if not cells.has(n) and _match.pathfinder.can_plan(unit, n):
					cells[n] = true
					todo.append(n)
	return cells


## Free cell next to the finished construction site, as close to the station as possible; (-1,-1) = none.
func _exit_cell(builder: UnitState) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := 1 << 30
	var center := _center()
	var cells := Construction.site_cells(builder)
	for site_cell in cells:
		for y in range(-1, 2):
			for x in range(-1, 2):
				var c := site_cell + Vector2i(x, y)
				if c not in cells and _match.builders.can_exit(builder, c) and (c - center).length_squared() < best_distance:
					best = c
					best_distance = (c - center).length_squared()
	return best


## Cells for connectors from the network to the next building away from it (shortest way over cells on which
## a connector can go and an engineer can drive) – empty when everything is connected.
func _connector_way(asker: UnitState = null) -> Array[Vector2i]:
	var main := _main_cells()
	var goals := {}
	for group in Economy.complexes(_match, _team):
		for unit: UnitState in group:
			if not unit.data.connector and not main.has(unit.cell):
				for c in unit.occupied_cells():
					goals[c] = true
	if goals.is_empty() or main.is_empty():
		return [] as Array[Vector2i]
	var engineer: UnitState = asker              # cells as seen by the one asking (its own is free)
	if engineer == null:
		for unit in _builders():
			if unit.unit_id == ENGINEER:
				engineer = unit
				break
	if engineer == null:
		return [] as Array[Vector2i]
	# breadth-first search from the network; a cell next to a building away from it is the target
	var from := {}
	var todo: Array[Vector2i] = []
	for c: Vector2i in main:
		for d in NEIGHBORS:
			var n: Vector2i = c + d
			if not main.has(n) and not from.has(n) and _connectable(n, engineer):
				from[n] = n
				todo.append(n)
	var index := 0
	while index < todo.size():
		var c := todo[index]
		index += 1
		for d in NEIGHBORS:
			if goals.has(c + d):
				var way: Array[Vector2i] = [c]
				while from[way[0]] != way[0]:
					way.push_front(from[way[0]])
				return way
		for d in NEIGHBORS:
			var n: Vector2i = c + d
			if not main.has(n) and not from.has(n) and _connectable(n, engineer):
				from[n] = c
				todo.append(n)
	return [] as Array[Vector2i]


func _connectable(cell: Vector2i, engineer: UnitState) -> bool:
	return _can_place(CONNECTOR, cell, engineer) and (cell == engineer.cell or _match.pathfinder.can_enter(engineer, cell))
