class_name ResourceAllocator
extends RefCounted
## Distributes the resources as in the original M.A.X.:
##   1. background noise on every cell of the 2×2 grid
##   2. one raw material and one fuel patch at every landing site
##   3. mixed patches (raw material + fuel at the same spot)
##   4. patches per resource in an offset grid
##   5. empty weak 2×2 zones – the patches remain
## Additionally: patches vary slightly in size and shape, mountains stay empty.
##
## Principle and numbers after the reconstructed original code of klei1984/max
## (src/resource_allocator.cpp, MIT licence, Copyright (c) 2021 M.A.X. Port Team),
## the code here is newly and readably written, not bit-exact.

const T := ResourceMap.Type

var _resources: ResourceMap
var _settings: ResourceGenSettings
var _rng: RandomNumberGenerator
var _levels := {}            # type -> ResourceLevel of the chosen level
var _mixed_separation := 0
var _zone_min := 0           # 2×2 zones with less are emptied
var _zone_max := 0           # patches do not raise a zone above this value


## rng: own random stream of the match (MatchState.rng("resources"))
func _init(resources: ResourceMap, settings: ResourceGenSettings, config: GameConfig, rng: RandomNumberGenerator) -> void:
	_resources = resources
	_settings = settings
	_rng = rng
	_levels = {
		T.RAW: settings.raw[config.raw_materials],
		T.FUEL: settings.fuel[config.fuel],
		T.GOLD: settings.gold[config.gold],
	}
	_mixed_separation = settings.mixed_separation[config.raw_materials + config.fuel]
	for level: ResourceLevel in _levels.values():
		_zone_min += level.zone_min
		_zone_max += level.zone_max


## landing_sites: landing sites of all players (one starting patch appears at each)
@warning_ignore("integer_division")
func generate(landing_sites: Array[Vector2i]) -> void:
	# 1. background noise
	for type: T in _levels:
		var level: ResourceLevel = _levels[type]
		for cell in _lattice_cells(type):
			_resources.set_amount(cell, _roll(level.normal_min, level.normal_max))

	# 2. starting patches: raw material 60 %, fuel 40 % of the zone maximum
	for site in landing_sites:
		_add_deposit(T.RAW, site, (_zone_max * 12 + 10) / 20, 100)
		_add_deposit(T.FUEL, site, (_zone_max * 8 + 10) / 20, 100)

	# 3. mixed patches
	for point in _scatter_points(_mixed_separation):
		_add_deposit(T.RAW, point, _rng.randi_range(8, 12), _zone_max)
		_add_deposit(T.FUEL, point, _rng.randi_range(8, 12), _zone_max)

	# 4. patches per resource
	for type: T in _levels:
		var level: ResourceLevel = _levels[type]
		for point in _scatter_points(level.separation):
			_add_deposit(type, point, _roll(level.concentrate_min, level.concentrate_max), _zone_max)

	# 5. empty weak zones, empty mountains
	_remove_weak_zones()
	for y in _resources.size.y:
		for x in _resources.size.x:
			if not _resources.can_hold_deposit(Vector2i(x, y)):
				_resources.set_amount(Vector2i(x, y), 0)


# --- Patches -------------------------------------------------------------------

## Places a patch: "strength" in the middle, dropping quickly outwards.
## Cells keep their value if it is already higher.
func _add_deposit(type: T, center: Vector2i, strength: int, zone_limit: int) -> void:
	center = _snap_to_lattice(type, center)
	strength = _limit_by_zones(center, strength, zone_limit)
	if strength <= 0:
		return

	# shape variation: spread ± a little, slightly oval in x or y direction
	var level: ResourceLevel = _levels[type]
	var variation := _settings.diffusion_variation
	var diffusion := maxi(1, level.diffusion + _rng.randi_range(-variation, variation))
	var stretch := Vector2.ONE
	stretch[_rng.randi_range(0, 1)] = _rng.randf_range(1.0, _settings.max_stretch)

	# only cells of the same resource within a radius of 4 (= every second cell)
	for dy in range(-4, 5, 2):
		for dx in range(-4, 5, 2):
			var cell := center + Vector2i(dx, dy)
			if not _resources.has_cell(cell):
				continue
			var distance := (Vector2(dx, dy) / stretch).length()
			var falloff := 1.0 + 2.0 * distance / diffusion
			var amount := int(strength / (falloff * falloff))
			if amount > _resources.get_amount(cell):
				_resources.set_amount(cell, amount)


## A patch must not raise any of the four 2×2 zones around its centre above zone_limit.
func _limit_by_zones(center: Vector2i, strength: int, zone_limit: int) -> int:
	var limit := zone_limit + _resources.get_amount(center)
	for offset in [Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 0)]:
		var zone := _zone_sum(center + offset)
		if zone + strength > limit:
			strength = limit - zone
	return maxi(strength, 0)


## Points in an offset grid (every second column shifted by half a row),
## slightly jittered. separation = distance of the points in a column.
@warning_ignore("integer_division")
func _scatter_points(separation: int) -> Array[Vector2i]:
	var points: Array[Vector2i] = []
	var column_step := separation * 4 / 5
	var jitter := separation / 5
	var start := Vector2i(_rng.randi_range(0, column_step), _rng.randi_range(0, separation / 2))
	var shifted := false
	for x in range(start.x, _resources.size.x, column_step):
		var first_y := start.y + (separation / 2 if shifted else 0)
		for y in range(first_y, _resources.size.y, separation):
			points.append(Vector2i(x + _rng.randi_range(-jitter, jitter),
					y + _rng.randi_range(-jitter, jitter)))
		shifted = not shifted
	return points


# --- Zones ---------------------------------------------------------------------

## Sum of a 2×2 zone (top left corner = cell). A mining station
## on this zone would mine exactly this amount.
func _zone_sum(cell: Vector2i) -> int:
	var sum := 0
	for offset in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		sum += _resources.get_amount(cell + offset)
	return sum


## Empties every cell whose four 2×2 zones are all too weak.
## The zones are computed once beforehand so that emptying does not distort them.
func _remove_weak_zones() -> void:
	var size := _resources.size
	var zones := {}
	for y in range(-1, size.y):
		for x in range(-1, size.x):
			zones[Vector2i(x, y)] = _zone_sum(Vector2i(x, y))
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			var strongest := 0
			for offset in [Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 0)]:
				strongest = maxi(strongest, zones[cell + offset])
			if strongest < _zone_min:
				_resources.set_amount(cell, 0)


# --- Helpers -------------------------------------------------------------------

## All cells on which this resource can lie (every second in x and y).
func _lattice_cells(type: T) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var offset := ResourceMap.lattice_offset(type)
	for y in range(offset.y, _resources.size.y, 2):
		for x in range(offset.x, _resources.size.x, 2):
			cells.append(Vector2i(x, y))
	return cells


## Next cell in the grid of this resource.
func _snap_to_lattice(type: T, cell: Vector2i) -> Vector2i:
	var offset := ResourceMap.lattice_offset(type)
	return Vector2i(floori((cell.x + 1 - offset.x) / 2.0) * 2 + offset.x,
			floori((cell.y + 1 - offset.y) / 2.0) * 2 + offset.y)


## Two rolls averaged – values in the middle of the range are more frequent.
@warning_ignore("integer_division")
func _roll(low: int, high: int) -> int:
	return (_rng.randi_range(low, high) + _rng.randi_range(low, high) + 1) / 2
