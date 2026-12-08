class_name Derelicts
extends RefCounted
## Alien wrecks (original GameManager_PopulateMapWithAlienUnits): buildings and vehicles of the aliens,
## disabled forever until an infiltrator steals them – distributed at the start of the match.

const ALIEN_BUILDINGS := ["shield_generator", "support_plant", "recreation_center"]
const ALIEN_UNITS := ["alien_tank", "alien_assault_gun", "alien_attack_plane"]
const ALIEN_SEA := "alien_gunboat"
## Wrecks are disabled forever (original ORDER_DISABLE, without counting down) until an infiltrator steals them
const DERELICT := 1 << 20
## Per setting "Alien" (none, rare, frequent): [distance of the spots, build time value of the vehicles per spot]
const DERELICT_SETTINGS := [[0, 0], [65, 20], [50, 30]]
const DIRECTIONS4: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## Distribute alien wrecks as in the original (GameManager_PopulateMapWithAlienUnits): spots in an
## offset grid, each spot shifted a little.
@warning_ignore("integer_division")
func spawn_all() -> void:
	var setting: Array = DERELICT_SETTINGS[clampi(_m.config.alien_derelicts, 0, DERELICT_SETTINGS.size() - 1)]
	var sep: int = setting[0]
	var value: int = setting[1]
	if value <= 0:
		return
	var r := _m.rng("aliens")
	var start := Vector2i(r.randi_range(0, sep * 4 / 5), r.randi_range(0, sep / 2))
	var shifted := false
	var x := start.x
	while x < _m.map.size.x:
		var y := (sep / 2 + start.y) if shifted else start.y
		while y < _m.map.size.y:
			var spot := Vector2i(x + r.randi_range(-sep / 5, sep / 5), y + r.randi_range(-sep / 5, sep / 5))
			_spawn_derelict(spot, value, r)
			y += sep
		shifted = not shifted
		x += sep * 4 / 5


## One spot (original GameManager_SpawnAlienDerelicts): large slab with one of the three buildings,
## bridge pieces on the water right beside it, alien vehicles around it until the value is used up.
func _spawn_derelict(point: Vector2i, value: int, r: RandomNumberGenerator) -> void:
	point = _derelict_spot(point)
	if point.x < 0:
		return
	_derelict(ALIEN_BUILDINGS[r.randi_range(0, ALIEN_BUILDINGS.size() - 1)], point)
	var pos := point + Vector2i(-1, 2)
	for d in DIRECTIONS4:
		for i in 3:
			pos += d
			if _m.map.has_cell(pos) and _m.map.get_terrain(pos) in [MapData.Terrain.WATER, MapData.Terrain.SHORE] \
					and _m.units_at(pos).is_empty():
				_m.spawn(Construction.BRIDGE, _m.alien_team, pos)
	var stats := _m.teams[_m.alien_team]
	var cost := stats.get_stats("alien_tank").turns_to_build
	var offset := 2
	while value >= cost and offset > 0:
		var land_cells: Array[Vector2i] = []
		var water_cells: Array[Vector2i] = []
		pos = point + Vector2i(-offset, offset + 1)
		for d in DIRECTIONS4:
			for i in 2 * offset + 1:
				pos += d
				if not _m.map.has_cell(pos) or _m.unit_at(pos) != null:
					continue
				var terrain := _m.map.get_terrain(pos)
				if _m.bridge_at(pos) != null or terrain == MapData.Terrain.LAND:
					land_cells.append(pos)             # (bridge counts as land, original GetModifiedSurfaceType)
				elif terrain == MapData.Terrain.WATER:
					water_cells.append(pos)
		while value >= cost and land_cells.size() + water_cells.size() > 0:
			var unit_id := ALIEN_SEA
			var cell: Vector2i
			if r.randi_range(1, land_cells.size() + water_cells.size()) <= water_cells.size():
				cell = water_cells.pop_at(r.randi_range(0, water_cells.size() - 1))
			else:
				cell = land_cells.pop_at(r.randi_range(0, land_cells.size() - 1))
				unit_id = ALIEN_UNITS[r.randi_range(0, ALIEN_UNITS.size() - 1)]
				while stats.get_stats(unit_id).turns_to_build > value:
					unit_id = ALIEN_UNITS[r.randi_range(0, ALIEN_UNITS.size() - 1)]
			var unit := _derelict(unit_id, cell)
			value -= unit.data.turns_to_build
		offset -= 1


## Set up a wreck: alien team, disabled; aircraft stand on the ground (only so can they be stolen).
func _derelict(unit_id: String, cell: Vector2i) -> UnitState:
	var data := UnitDatabase.get_unit(unit_id)
	var unit := _m.spawn(unit_id, _m.alien_team, cell, false, data.is_mobile() and data.target_class() == "air")
	unit.disabled_turns = DERELICT
	return unit


## Look for a spot for a wreck (original GameManager_FindSpot): in a spiral around the point, 2×2 cells
## walkable, at least 16 cells from every landing site. Additionally here: not on water, nothing there.
func _derelict_spot(point: Vector2i) -> Vector2i:
	var p := point
	for ring in range(2, 2 * maxi(_m.map.size.x, _m.map.size.y), 2):
		p += Vector2i(-1, 1)
		for d in DIRECTIONS4:
			for i in ring:
				p += d
				if p.x < 1 or p.y < 1 or p.x + 3 >= _m.map.size.x or p.y + 3 >= _m.map.size.y:
					continue
				var ok := true
				for site: Vector2i in _m.landing_sites.values():
					if (site - p).length_squared() < 256:
						ok = false
				for c: Vector2i in [p, p + Vector2i(1, 0), p + Vector2i(0, 1), p + Vector2i(1, 1)]:
					if not ok or _m.map.get_terrain(c) != MapData.Terrain.LAND or not _m.units_at(c).is_empty():
						ok = false
				if ok:
					return p
	return Vector2i(-1, -1)
