class_name Visibility
extends RefCounted
## Who sees what – as in the original (HeatMap, Access_UpdateMapStatus): for every team a map counts
## per cell how many own units currently have it within their sight range (scan). As in the original the circle
## starts from the unit's top left cell (dx² + dy² <= scan²).
##
## Enemies – also buildings, roads, connectors – are only visible as long as one of their cells is counted;
## afterwards they disappear again (no "last seen"). The terrain can always be seen,
## only the minimap darkens cells not seen.
## The game aid "seen buildings" keeps showing them; for that _memory holds what was last visible.
## The team remembers buildings once discovered (original spotted_by_team): pathfinding plans
## around them even if they are not in sight right now. It plans through unknown enemies.
##
## Stealth as in the original (HeatMap stealth_sea/stealth_land, UnitInfo::SpotByTeam, DrawStealth):
##   submarine, personnel carrier on open water: discovered only in a corvette's scan
##   infiltrator:                               discovered only in the scan of infantry or infiltrator
##   mines:                                     discovered only by surveyor, minelayer, infiltrator right
##                                              beside them (MatchState) – discovered they stay, visible in the scan
## A unit stays discovered as long as it lies in a scan of the team and has not had its turn
## again. Whoever shoots is discovered by every team that has its cell in the scan; whoever drives into it, likewise.

## A team newly sees an enemy or no longer sees it
signal spotted(team: int, unit: UnitState)
signal hidden(team: int, unit: UnitState)
## Cells seen by a team have changed (minimap)
signal coverage_changed(team: int)

const SEA_DETECTORS := ["corvette"]
const LAND_DETECTORS := ["infantry", "infiltrator"]

## Everything visible (console /allvisible, like the espionage in the original)
var all_visible := false
## Per team: satellite in orbit – the whole map is in sight, stealthy units stay hidden
var _sky: Array[bool] = []
## Terrain of a cell (Pathfinder.terrain_at): the personnel carrier only hides on water
var terrain_at: Callable

var _size: Vector2i
var _units_at: Callable                # Vector2i -> Array[UnitState]
var _counts: Array[PackedInt32Array] = []
var _sea_counts: Array[PackedInt32Array] = []    # per team: cells in a corvette's scan
var _land_counts: Array[PackedInt32Array] = []   # per team: cells in the scan of infantry, infiltrator
var _spotted: Array[Dictionary] = []   # per team: stealthy unit -> true (discovered until it had its turn)
var _seen: Array[Dictionary] = []      # per team: UnitState -> true (visible right now)
var _known: Array[Dictionary] = []     # per team: UnitState -> true (discovered before)
var _memory: Array[Dictionary] = []    # per team: uid -> {id, team, cell, frame, turret, facing} (remembered buildings)
var _scans := {}                       # UnitState -> cells it currently counts


func _init(map_size: Vector2i, team_count: int, units_at: Callable) -> void:
	_size = map_size
	_units_at = units_at
	for t in team_count:
		var counts := PackedInt32Array()
		counts.resize(_size.x * _size.y)
		_counts.append(counts)
		_sea_counts.append(counts.duplicate())
		_land_counts.append(counts.duplicate())
		_spotted.append({})
		_seen.append({})
		_known.append({})
		_memory.append({})
		_sky.append(false)


## Does the team see this unit? Own ones always.
func sees(team: int, unit: UnitState) -> bool:
	return unit.team == team or all_visible or _seen[team].has(unit)


## Has the team discovered it before (or does it see it right now)?
func knows(team: int, unit: UnitState) -> bool:
	return sees(team, unit) or _known[team].has(unit)


# --- Remembered buildings -----------------------------------------------------------

## Is this unit remembered? Only buildings; not connectors, roads and mines.
static func remembers(unit: UnitState) -> bool:
	return not unit.data.is_mobile() and not unit.data.connector and not unit.data.ground_cover \
			and unit.unit_id not in Mines.MINE_LAYERS.values()


## Remember a building as it was last seen. frames: see Unit.frames_now.
func remember(team: int, unit: UnitState, frames: Array[int]) -> Dictionary:
	var entry := {"id": unit.unit_id, "team": unit.team, "cell": unit.cell, "frame": frames[0],
			"turret": frames[1], "facing": unit.facing}
	_memory[team][unit.uid] = entry
	return entry


func forget(team: int, uid: int) -> void:
	_memory[team].erase(uid)


func remembered(team: int) -> Dictionary:
	return _memory[team]


## Does the team have one of the cells of a remembered building in sight right now?
func covers_entry(team: int, entry: Dictionary) -> bool:
	var size := UnitDatabase.get_unit(entry.id).size
	for y in size:
		for x in size:
			if covers(team, entry.cell + Vector2i(x, y)):
				return true
	return false


## Enemy buildings the team knows and does not see right now.
func known_units(team: int) -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit: UnitState in _known[team]:
		if unit.team != team and remembers(unit) and not sees(team, unit):
			result.append(unit)
	return result


func memory_to_dict() -> Array:
	var result := []
	for memory in _memory:
		var entries := []
		for uid: int in memory:
			var entry: Dictionary = memory[uid].duplicate()
			entry.uid = uid
			entry.cell = SaveCodec.vec(entry.cell)
			entries.append(entry)
		result.append(entries)
	return result


func memory_from_dict(d: Array) -> void:
	for t in mini(d.size(), _memory.size()):
		_memory[t].clear()
		for entry: Dictionary in d[t]:
			_memory[t][int(entry.uid)] = {"id": entry.id, "team": int(entry.team), "cell": SaveCodec.to_vec(entry.cell),
					"frame": int(entry.frame), "turret": int(entry.turret), "facing": int(entry.facing)}


## Does the team have this cell in sight right now?
func covers(team: int, cell: Vector2i) -> bool:
	if not _in_map(cell):
		return false
	return all_visible or _sky[team] or _counts[team][_index(cell)] > 0


## Satellite on/off: the team has the whole map in sight (stealth still applies). Afterwards every team sees
## exactly what lies in its scan again.
func set_sky(team: int, on: bool) -> void:
	if team < 0 or team >= _sky.size() or _sky[team] == on:
		return
	_sky[team] = on
	var done := {}
	for y in _size.y:
		for x in _size.x:
			for unit: UnitState in _units_at.call(Vector2i(x, y)):
				if unit.team != team and not done.has(unit):
					done[unit] = true
					_set_seen(team, unit, _detected(team, unit))
	coverage_changed.emit(team)


func has_sky(team: int) -> bool:
	return team >= 0 and team < _sky.size() and _sky[team]


## Everything visible on/off (console). The display shows things anew afterwards (UnitLayer.refresh_sight).
func set_all_visible(on: bool) -> void:
	all_visible = on
	for t in _counts.size():
		coverage_changed.emit(t)


## For the minimap: per cell (row by row) 255 if the team sees it right now, else 0.
func coverage_bytes(team: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(_size.x * _size.y)
	if all_visible or _sky[team]:
		bytes.fill(255)
		return bytes
	var counts := _counts[team]
	for i in counts.size():
		if counts[i] > 0:
			bytes[i] = 255
	return bytes


## A unit is new in the match: count its sight and check who sees it.
## Returns the enemies it newly discovers in doing so.
func add_unit(unit: UnitState) -> Array[UnitState]:
	var found := add_scan(unit)
	update_unit(unit)
	return found


## A unit is gone: subtract its sight, nobody sees it any more.
func remove_unit(unit: UnitState) -> void:
	remove_scan(unit)
	for t in _seen.size():
		if _seen[t].erase(unit):
			hidden.emit(t, unit)
		_known[t].erase(unit)
		_spotted[t].erase(unit)


## A unit has moved: count the new sight first, then subtract the old one (so nothing it keeps seeing
## disappears briefly), then check who sees it at the new spot.
## Returns the enemies it newly discovers in doing so.
func move_unit(unit: UnitState, old_cells: Array[Vector2i]) -> Array[UnitState]:
	var cells := _scan_cells(unit)
	var found := _add_cells(unit, cells)
	_remove_cells(unit, old_cells)
	_scans[unit] = cells
	update_unit(unit)
	return found


## Count the unit's sight (remember the cells – exactly these are subtracted, even if scan changes).
func add_scan(unit: UnitState) -> Array[UnitState]:
	var cells := _scan_cells(unit)
	_scans[unit] = cells
	return _add_cells(unit, cells)


func remove_scan(unit: UnitState) -> void:
	if _scans.has(unit):
		_remove_cells(unit, _scans[unit])
		_scans.erase(unit)


## Cells the unit currently counts (for moving, see move_unit).
func scan_of(unit: UnitState) -> Array[Vector2i]:
	return _scans.get(unit, [] as Array[Vector2i])


## Determine a unit's visibility anew for all other teams (after moving or appearing).
func update_unit(unit: UnitState) -> void:
	for t in _seen.size():
		if t != unit.team:
			_set_seen(t, unit, _detected(t, unit))


## Stealthy? "sea" (only corvettes discover), "land" (only infantry, infiltrator), "" = no.
func stealth_kind(unit: UnitState) -> String:
	match unit.unit_id:
		"submarine":
			return "sea"
		"infiltrator":
			return "land"
		"land_mine", "sea_mine":
			return "mine"
		"personnel_carrier":
			return "sea" if terrain_at.is_valid() and terrain_at.call(unit.cell) == MapData.Terrain.WATER else ""
	return ""


## This team has discovered the stealthy unit (drove into it, it fired).
func reveal(team: int, unit: UnitState) -> void:
	if team == unit.team or stealth_kind(unit) == "":
		return
	_spotted[team][unit] = true
	_set_seen(team, unit, true)


## A unit shoots: every team that has its cell in the scan discovers it (original AimAtTarget).
func reveal_shooter(unit: UnitState) -> void:
	for t in _seen.size():
		if t != unit.team and _is_covered(t, unit):
			reveal(t, unit)


## The unit has its turn again: being discovered expires (original UpdateProduction: spotted_by_team).
func clear_spotted(unit: UnitState) -> void:
	if stealth_kind(unit) == "":
		return
	for t in _spotted.size():
		_spotted[t].erase(unit)
	update_unit(unit)


## For save games: per team the uids of the buildings already discovered (the rest follows from the counting).
func known_to_dict() -> Array:
	var result := []
	for t in _known.size():
		result.append(_known[t].keys().map(func(u: UnitState) -> int: return u.uid))
	return result


func known_from_dict(d: Array, by_uid: Dictionary) -> void:
	for t in mini(d.size(), _known.size()):
		for uid in d[t]:
			if by_uid.has(int(uid)):
				_known[t][by_uid[int(uid)]] = true
				if stealth_kind(by_uid[int(uid)]) == "mine":
					_spotted[t][by_uid[int(uid)]] = true   # a discovered mine stays discovered


# --- Internal --------------------------------------------------------------------

## Cells in the sight circle (only units with sight range; circle from the top left cell).
func _scan_cells(unit: UnitState) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var r := unit.data.scan
	if r <= 0 or unit.disabled_turns > 0 or unit.team >= _counts.size():   # (alien wrecks see nothing)          # disabled: sees nothing (original Access_UpdateMapStatus)
		return cells
	for y in range(maxi(0, unit.cell.y - r), mini(_size.y - 1, unit.cell.y + r) + 1):
		for x in range(maxi(0, unit.cell.x - r), mini(_size.x - 1, unit.cell.x + r) + 1):
			var c := Vector2i(x, y)
			if (c - unit.cell).length_squared() <= r * r:
				cells.append(c)
	return cells


func _add_cells(unit: UnitState, cells: Array[Vector2i]) -> Array[UnitState]:
	var found: Array[UnitState] = []
	var t := unit.team
	var changed := false
	var detect := _detector_maps(unit)
	for c in cells:
		var i := _index(c)
		_counts[t][i] += 1
		var newly_detecting := false
		if not detect.is_empty():
			detect[t][i] += 1
			newly_detecting = detect[t][i] == 1
		var newly_covered := _counts[t][i] == 1
		if newly_covered:
			changed = true
		if not newly_covered and not newly_detecting:
			continue
		for other: UnitState in _units_at.call(c):  # cell newly in sight: who stands there?
			if other.team != t and not _seen[t].has(other) and _detected(t, other):
				_set_seen(t, other, true)
				found.append(other)
	if changed:
		coverage_changed.emit(t)
	return found


func _remove_cells(unit: UnitState, cells: Array[Vector2i]) -> void:
	var t := unit.team
	var changed := false
	var detect := _detector_maps(unit)
	for c in cells:
		var i := _index(c)
		if not detect.is_empty():
			detect[t][i] = maxi(0, detect[t][i] - 1)
		_counts[t][i] = maxi(0, _counts[t][i] - 1)
		if _counts[t][i] != 0:
			continue
		changed = true                             # cell out of sight: whoever stood there disappears
		for other: UnitState in _units_at.call(c):
			if other.team != t and _seen[t].has(other) and not _is_covered(t, other):
				_set_seen(t, other, false)
	if changed:
		coverage_changed.emit(t)


## Is one of the unit's cells in sight for the team?
func _is_covered(team: int, unit: UnitState) -> bool:
	if _sky[team]:
		return true
	for c in unit.occupied_cells():
		if _in_map(c) and _counts[team][_index(c)] > 0:
			return true
	return false


## Does the team see it by scan and stealth? Stealthy ones: discovered, or in the scan of a matching detector.
func _detected(team: int, unit: UnitState) -> bool:
	if not _is_covered(team, unit):
		return false
	var kind := stealth_kind(unit)
	if kind == "" or _spotted[team].has(unit):
		return true
	if kind == "mine":
		return false
	var counts := _sea_counts[team] if kind == "sea" else _land_counts[team]
	if counts[_index(unit.cell)] > 0:
		_spotted[team][unit] = true                # discovered: it stays so until it had its turn again
		return true
	return false


## Counting maps of the detectors (per team) the unit belongs to (empty = none).
func _detector_maps(unit: UnitState) -> Array[PackedInt32Array]:
	if unit.unit_id in SEA_DETECTORS:
		return _sea_counts
	if unit.unit_id in LAND_DETECTORS:
		return _land_counts
	return [] as Array[PackedInt32Array]


func _set_seen(team: int, unit: UnitState, on: bool) -> void:
	if on == _seen[team].has(unit):
		return
	if on:
		_seen[team][unit] = true
		if not unit.data.is_mobile():
			_known[team][unit] = true              # buildings stay known (for pathfinding)
		unit.revealed = true
		spotted.emit(team, unit)
	else:
		_seen[team].erase(unit)
		unit.revealed = false
		for t in _seen.size():
			unit.revealed = unit.revealed or _seen[t].has(unit)
		hidden.emit(team, unit)


func _index(cell: Vector2i) -> int:
	return cell.y * _size.x + cell.x


func _in_map(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < _size.x and cell.y < _size.y
