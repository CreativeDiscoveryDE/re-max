class_name StartRules
extends RefCounted
## Rules for the start of a match: where may one land, what stands where, where does the computer land.
## Pure rules without display – used by the landing site frame, by MatchState and
## later by the map editor ("does this map have enough landing sites?").

## Starting equipment: mining station on the landing site, generator and vehicles in the ring beside it.
const STATION := "mining_station"
const GENERATOR := "power_generator"
## What every team gets for free (original script max_get_mission_loadout): [type, raw material on board].
## In the purchase menu purchases are added; this cargo cannot be sold.
const LOADOUT := [["constructor", 40], ["engineer", 20], ["surveyor", 0]]
## Buyable in the purchase menu (original CargoMenu), price: 3 × build time in turns
const PURCHASABLE: Array[String] = ["constructor", "engineer", "surveyor", "scout", "scanner", "tank", "assault_gun",
		"rocket_launcher", "missile_crawler", "mine_layer", "repair_unit", "supply_truck", "fuel_truck",
		"mobile_anti_aircraft", "gold_truck"]
const PRICE_PER_TURN := 3                  # original Cargo_GetRawConsumptionRate(LANDPLT, 1)
const CARGO_STEP := 5                      # cargo: 1 credit per 5

## Minimum distance between two landing sites as in the original: 16 cells
const MIN_DISTANCE := 16

## Ring cells around the station (2×2, top left corner = 0,0) in the original's order
## (GameManager_GetStartingPositionPowerGenerator): left going up, top, right going down, bottom.
const RING: Array[Vector2i] = [
	Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, -1),
	Vector2i(2, 0), Vector2i(2, 1), Vector2i(1, 2), Vector2i(0, 2),
	Vector2i(-1, -1), Vector2i(2, -1), Vector2i(2, 2), Vector2i(-1, 2),   # corners last
]


## May one land here? cell = top left cell of the mining station.
## As in the original (GameManager_IsValidStartingPosition, klei1984/max): the 4×4 block
## around the station (station + 1 cell border) must be pure land – no shore, no water,
## no mountain – and must not go beyond the edge of the map.
static func is_valid_landing(map: MapData, cell: Vector2i) -> bool:
	for y in range(cell.y - 1, cell.y + 3):
		for x in range(cell.x - 1, cell.x + 3):
			if not map.is_land(Vector2i(x, y)):       # outside the map = no land
				return false
	return true


## First free land cell in the ring around the station, else in ever wider rings further out
## (many purchased units). is_free: Callable(Vector2i) -> bool.
static func free_ring_cell(map: MapData, station: Vector2i, is_free: Callable) -> Vector2i:
	for offset in RING:
		var c := station + offset
		if map.is_land(c) and is_free.call(c):
			return c
	for distance in range(2, 12):
		for y in range(-distance, distance + 2):
			for x in range(-distance, distance + 2):
				if maxi(maxi(-x, x - 1), maxi(-y, y - 1)) != distance:
					continue                       # only the ring at this distance to the 2×2 station
				var c := station + Vector2i(x, y)
				if map.is_land(c) and is_free.call(c):
					return c
	return station + RING[0]


## Free equipment of this team: with Axis Inc. engineers and constructors without cargo are added
## alternately as long as the budget lasts (original script max_clans_mission_loadout_clan_h: start credit / 3 + 18,
## per unit the purchase price).
@warning_ignore("integer_division")
static func loadout(stats: TeamUnits, credits: int) -> Array:
	var result := LOADOUT.duplicate()
	if stats.clan != Clans.AXIS:
		return result
	var budget := credits / 3 + 18
	var added := true
	while added:
		added = false
		for unit_id: String in ["engineer", "constructor"]:
			var unit_price := price(stats.get_stats(unit_id))
			if budget >= unit_price:
				result.append([unit_id, 0])
				budget -= unit_price
				added = true
	return result


## Price of a unit in the purchase menu.
static func price(data: UnitData) -> int:
	return PRICE_PER_TURN * data.turns_to_build


## Landing site for the computer: among many random valid spots the one that is farthest from all
## other landing sites (but at least MIN_DISTANCE).
## (-1, -1) if none fits.
static func computer_landing(map: MapData, taken: Array[Vector2i], rng: RandomNumberGenerator) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := MIN_DISTANCE * MIN_DISTANCE   # squared, saves the square root
	for attempt in 3000:
		var c := Vector2i(rng.randi_range(1, map.size.x - 3), rng.randi_range(1, map.size.y - 3))
		if not is_valid_landing(map, c):
			continue
		var nearest := 1 << 30
		for other in taken:
			nearest = mini(nearest, (c - other).length_squared())
		if nearest >= best_distance:
			best = c
			best_distance = nearest
	return best
