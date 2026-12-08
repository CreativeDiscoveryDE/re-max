class_name Construction
extends RefCounted
## Building rules as in the original (BuildMenu_*, Cargo_GetRawConsumptionRate, UnitInfo::GetTurnsToBuild):
## who builds what, how many turns it takes and how much raw material it costs.
## Rules only, no display – used by the build menu and later by building itself.
##
## Build speed ×1 / ×2 / ×4: faster advances 2 or 4 build turns per turn, but costs
## disproportionately more raw material (constructor/engineer: 2 / 8 / 24 per turn).

const RATES: Array[int] = [1, 2, 4]
## Raw material per turn = factor per speed × base consumption of the builder
const RATE_FACTOR := {1: 1, 2: 4, 4: 12}
const BUILDER_RAW := {"constructor": 2, "engineer": 2, "light_vehicle_plant": 3, "heavy_vehicle_plant": 3,
		"air_unit_plant": 3, "shipyard": 3, "training_hall": 1,   # original Cargo_GetRawConsumptionRate
		"launch_pad": 8}                           # satellite rocket: plus fuel and gold (Economy)
## Factories (build units, raw material from the network, build list). The rocket launch pad builds like a factory,
## but the finished rocket does not drive out, it is launched (MatchState.launch_rocket).
const FACTORIES: Array[String] = ["light_vehicle_plant", "heavy_vehicle_plant", "air_unit_plant", "shipyard",
		"training_hall", "launch_pad"]
## Rocket launch pad and satellite rocket (not in the original): only with the option GameConfig.rockets,
## launch pad only once per team, rocket only at speed ×1.
const LAUNCH_PAD := "launch_pad"
const ROCKET := "satellite_rocket"
const ROCKET_UNITS: Array[String] = [LAUNCH_PAD, ROCKET]
## Order of the build lists as in the original (build menus or max_builder_capability_list).
## The rocket launch pad (not in the original) is at the end.
const BUILD_ORDER := {
	"constructor": ["mining_station", "power_station", "light_vehicle_plant", "heavy_vehicle_plant",
			"air_unit_plant", "shipyard", "comm_tower", "depot", "hangar", "dock", "habitat", "research_center",
			"eco_sphere", "training_hall", "barracks", "launch_pad"],
	"engineer": ["storage_unit", "fuel_tank", "gold_vault", "power_generator", "connector", "radar",
			"gun_turret", "anti_aircraft", "artillery_turret", "missile_turret", "landing_pad", "bridge",
			"water_platform", "concrete_block", "road"],
	"light_vehicle_plant": ["scout", "surveyor", "engineer", "repair_unit", "supply_truck", "fuel_truck",
			"gold_truck", "mobile_anti_aircraft", "mine_layer", "bulldozer", "personnel_carrier"],
	"heavy_vehicle_plant": ["constructor", "scanner", "tank", "assault_gun", "rocket_launcher", "missile_crawler"],
	"air_unit_plant": ["fighter", "ground_attack_plane", "air_transport", "awac"],
	"shipyard": ["escort", "corvette", "gunboat", "submarine", "sea_transport", "missile_cruiser",
			"sea_mine_layer", "cargo_ship"],
	"training_hall": ["infiltrator", "infantry"],
}


static func is_factory(unit_id: String) -> bool:
	return unit_id in FACTORIES


## Does this type exist in this match? Launch pad and rocket only with the option.
static func enabled(unit_id: String) -> bool:
	return unit_id not in ROCKET_UNITS or (Game.config != null and Game.config.rockets)


## Speed at which a factory builds this turn: the chosen one, at most as much as build turns
## are left (original BuildMenu_GetMaxPossibleBuildRate – factories are only limited by the remaining time).
static func factory_rate(factory: UnitState) -> int:
	return mini(factory.build_rate, max_rate(factory.unit_id, factory.build_time, 32767))


## Buildings this builder can build – only those already built in (with a sprite), in the
## original's order (BUILD_ORDER, unknown ones after). With team_units the values of this team
## (upgrades, research), else the blueprint.
static func buildable(builder_id: String, team_units: TeamUnits = null) -> Array[UnitData]:
	var ids: Array[String] = []
	for id: String in UnitDatabase.get_ids():
		var data := UnitDatabase.get_unit(id)
		if data.built_by == builder_id and ResourceLoader.exists(data.sprite_path()) and enabled(id):
			ids.append(id)
	var order: Array = BUILD_ORDER.get(builder_id, [])
	var rank := func(id: String) -> int: return order.find(id) if id in order else order.size()
	ids.sort_custom(func(a: String, b: String) -> bool:
		return rank.call(a) < rank.call(b) if rank.call(a) != rank.call(b) else ids.find(a) < ids.find(b))
	var result: Array[UnitData] = []
	for id in ids:
		result.append(team_units.get_stats(id) if team_units else UnitDatabase.get_unit(id))
	return result


## List by the name in the chosen language ("A–Z" button in the build menus).
static func sorted_by_name(items: Array[UnitData]) -> Array[UnitData]:
	var result := items.duplicate()
	result.sort_custom(func(a: UnitData, b: UnitData) -> bool:
		return TranslationServer.translate(a.name_key).naturalnocasecmp_to(TranslationServer.translate(b.name_key)) < 0)
	return result


static func can_build(builder: UnitState) -> bool:
	return not buildable(builder.unit_id).is_empty()


## What a unit regularly costs (speed ×1, original UnitInfo::GetNormalRateBuildCost):
## buildings 2 raw material per build turn (constructor/engineer), infantry/infiltrator 1 (training
## hall), all others 3 (factory). At least 1.
static func build_cost(data: UnitData) -> int:
	var per_turn := 3
	if data.id == ROCKET:                          # rocket: what the launch pad uses per turn
		per_turn = BUILDER_RAW[LAUNCH_PAD]
	elif not data.is_mobile():
		per_turn = BUILDER_RAW["constructor"]
	elif data.id in ["infantry", "infiltrator"]:
		per_turn = 1
	return maxi(1, per_turn * data.turns_to_build)


## Raw material per turn when building at this speed.
static func raw_per_turn(builder_id: String, rate: int) -> int:
	return RATE_FACTOR.get(rate, rate) * BUILDER_RAW.get(builder_id, 0)


## Fastest speed the stock can pay for over build_time build turns
## (original BuildMenu_GetMaxPossibleBuildRate).
static func max_rate(builder_id: String, build_time: int, storage: int) -> int:
	if build_time <= 1 or builder_id in ["training_hall", LAUNCH_PAD]:   # original: training hall only ×1
		return 1
	var rate := 4 if build_time > 2 else 2
	var data := UnitDatabase.get_unit(builder_id)
	if data.movement == null:                          # factories: only limited by the build turns
		return rate
	var cost_1 := raw_per_turn(builder_id, 1)
	var cost_2 := raw_per_turn(builder_id, 2)
	var cost_4 := raw_per_turn(builder_id, 4)
	var turns_1 := build_time
	var turns_2 := 0
	var turns_4 := 0
	var change_2 := cost_2 - cost_1 * 2
	var cost := turns_1 * cost_1 + change_2
	while cost <= storage and turns_1 >= 2:
		turns_2 += 1
		turns_1 -= 2
		cost += change_2
	var change_4 := cost_4 - cost_2 * 2
	cost = turns_1 * cost_1 + turns_2 * cost_2 + change_4
	while cost <= storage:
		if turns_2 >= 2:
			turns_4 += 1
			turns_2 -= 2
			cost += change_4
		else:
			if turns_2 > 0 and turns_1 == 1 and cost - 2 - 1 + 4 <= storage:
				turns_4 += 1
			break
	return 4 if turns_4 > 0 else (2 if turns_2 > 0 else 1)


## Turns and raw material for a building at this speed: [turns, cost]. If the stock does not
## suffice for the full speed, building gets slower turn by turn (original GetTurnsToBuild).
## turns: build turns if not the whole build time (factory: the rest of the unit currently being built).
static func turns_and_cost(builder: UnitState, unit_id: String, rate: int, turns := -1) -> Array[int]:
	if turns < 0:
		turns = UnitDatabase.get_unit(unit_id).turns_to_build
	var storage := builder.cargo if builder.data.movement else 32767
	var real_turns := 0
	var cost := 0
	while turns > 0:
		rate = mini(rate, max_rate(builder.unit_id, turns, storage))
		var raw := raw_per_turn(builder.unit_id, rate)
		cost += raw
		storage -= raw
		real_turns += 1
		turns -= rate
	return [real_turns, cost]


# --- Construction site (original UnitsManager_IssueBuildOrder, Access_IsAccessible) -------------------

const NO_SITE := Vector2i(-1, -1)
const WATER_PLATFORM := "water_platform"
const ROAD := "road"
const CONNECTOR := "connector"
const BRIDGE := "bridge"
const LANDING_PAD := "landing_pad"


## May the building stand with its top left corner on cell? (original Access_IsAccessible)
## Every cell: on the map, no scrap, no vehicle and no other building (the builder's
## cell counts as free). Plus per kind:
##   water platform – only on water or shore, not on another platform or road
##   bridge         – likewise; a connector may lie on it, nothing else (no building, no
##                    road – the cell stays water)
##   road           – on pure land or an own platform (shore only with a platform), not on
##                    a road (a connector may lie there)
##   landing pad    – on pure land, nothing below it; afterwards nothing else builds there, vehicles
##                    drive over it
##   connector      – everywhere except on mountains, also on water without a platform (ships drive
##                    over it); not on a connector, a road may lie there
##   otherwise      – pure land (no shore, no water, no mountain) or an own water platform;
##                    road and own connector may lie below it (they disappear when the
##                    building is done), a foreign connector may not
static func can_place(match_state: MatchState, unit_id: String, cell: Vector2i, builder: UnitState) -> bool:
	var data := UnitDatabase.get_unit(unit_id)
	for y in data.size:
		for x in data.size:
			var c := cell + Vector2i(x, y)
			if not match_state.map.has_cell(c) or match_state.rubble_at(c):
				return false
			var other := match_state.blocker(builder, c)
			if other and other != builder:
				return false
			if match_state.pad_at(c) or match_state.mine_at(c):   # nothing is built on a pad or a mine
				return false
			var own_platform := match_state.platform_at(c)
			var platform := own_platform != null and own_platform.team == builder.team
			var terrain := match_state.map.get_terrain(c)
			match unit_id:
				WATER_PLATFORM, BRIDGE:
					# Water or shore, nothing else on the ground. A connector does not get in the way – it lies
					# above (original Access_IsAccessible: CNCT_4W never blocks WTRPLTFM, BRIDGE, ROAD)
					if match_state.cover_at(c) or (terrain != MapData.Terrain.WATER and terrain != MapData.Terrain.SHORE):
						return false
				ROAD:
					if match_state.road_at(c) or (not platform and terrain != MapData.Terrain.LAND):
						return false
				LANDING_PAD:
					if terrain != MapData.Terrain.LAND or match_state.cover_at(c) or match_state.connector_at(c):
						return false
				CONNECTOR:
					if match_state.connector_at(c) or terrain == MapData.Terrain.BLOCKED:
						return false
				_:
					if data.build_on == "water":   # shipyard: only open water (original land_type WATER)
						if terrain != MapData.Terrain.WATER or match_state.cover_at(c):
							return false
					elif terrain != MapData.Terrain.LAND and not platform:
						return false
					var link := match_state.connector_at(c)
					if link and link.team != builder.team:
						return false
	return true


## Done and active at once – without a sign and driving out; the builder stays standing on it
## (original UnitInfo::Build: ROAD, BRIDGE, WTRPLTFM, CNCT_4W).
static func is_instant(unit_id: String) -> bool:
	var data := UnitDatabase.get_unit(unit_id)
	return (data.ground_cover or data.connector) and unit_id != LANDING_PAD   # the pad is built normally


## With tape? Large buildings (2×2) and the engineer's path; small ones the engineer builds
## where it stands (original: BUILDING flag or "Path").
static func needs_tape(unit_id: String, path: bool) -> bool:
	return path or UnitDatabase.get_unit(unit_id).size > 1


## First possible position of the tape: the 2×2 area always includes the builder, tried in the
## original's order. NO_SITE = no room anywhere.
static func first_site(match_state: MatchState, builder: UnitState) -> Vector2i:
	if UnitDatabase.get_unit(builder.build_unit).size == 1:
		return builder.cell if can_place(match_state, builder.build_unit, builder.cell, builder) else NO_SITE
	var c := builder.cell
	for site: Vector2i in [c, c + Vector2i(0, -1), c + Vector2i(-1, -1), c + Vector2i(-1, 0)]:
		if can_place(match_state, builder.build_unit, site, builder):
			return site
	return NO_SITE


## Where the tape wants to go when the mouse is at mouse (original GetUnitActionCursor):
## large building – left/right or above/below the builder, at the same height it stays put;
## path – the cell under the mouse, but only in the engineer's row or column (else NO_SITE).
static func site_toward(builder: UnitState, tape: Vector2i, mouse: Vector2i) -> Vector2i:
	if builder.build_path:
		return mouse if mouse.x == builder.cell.x or mouse.y == builder.cell.y else NO_SITE
	var u := builder.cell
	var x := u.x - 1 if mouse.x < u.x else (u.x if mouse.x > u.x else tape.x)
	var y := u.y - 1 if mouse.y < u.y else (u.y if mouse.y > u.y else tape.y)
	return Vector2i(x, y)


## Build turns a running construction still needs (original GetTurnsToBuild with build_time).
static func remaining_turns(builder: UnitState) -> int:
	var turns := builder.build_time
	var storage := builder.cargo
	var rate := builder.build_rate
	var real_turns := 0
	while turns > 0:
		rate = mini(rate, max_rate(builder.unit_id, turns, storage))
		storage -= raw_per_turn(builder.unit_id, rate)
		real_turns += 1
		turns -= rate
	return real_turns


## Cells of the construction site (the whole building; for the path only the engineer's cell).
static func site_cells(builder: UnitState) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var size := 1 if builder.build_path else UnitDatabase.get_unit(builder.build_unit).size
	for y in size:
		for x in size:
			cells.append(builder.build_site + Vector2i(x, y))
	return cells


## Is the mouse inside the tape?
static func in_tape(builder: UnitState, tape: Vector2i, mouse: Vector2i) -> bool:
	var size := 1 if builder.build_path else UnitDatabase.get_unit(builder.build_unit).size
	return Rect2i(tape, Vector2i(size, size)).has_point(mouse)
