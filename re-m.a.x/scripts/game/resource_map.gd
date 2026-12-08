class_name ResourceMap
extends RefCounted
## Resources of the map: amount 0–16 per cell. Which resource can lie on a cell
## is set by a fixed 2×2 grid (as in the original):
##
##     x even         x odd
##     raw material   gold         ← y even
##     –              fuel         ← y odd
##
## so a mining station (2×2) always stands on one cell of each resource.
## The amounts are created by the ResourceAllocator.
## Which cells a player already knows is stored per team in "explored".

## New cells were explored (e.g. so that the overlay redraws)
signal explored_changed(team: int)

enum Type { NONE, RAW, FUEL, GOLD }

const MAX_AMOUNT := 16
const LANDING_AREA := 8        # starting area that is seen at once (8 × 8 cells)

var size: Vector2i

var _map: MapData
var _amount := PackedByteArray()
var _explored: Array[PackedByteArray] = []    # one array per team, 1 = explored


func _init(map: MapData, team_count := 4) -> void:
	_map = map
	size = map.size
	_amount.resize(size.x * size.y)            # resize fills with 0
	for i in team_count:
		var explored := PackedByteArray()
		explored.resize(size.x * size.y)
		_explored.append(explored)


## Which resource can lie on this cell (NONE = never anything).
static func lattice_type(cell: Vector2i) -> Type:
	match [posmod(cell.x, 2), posmod(cell.y, 2)]:
		[0, 0]: return Type.RAW
		[1, 0]: return Type.GOLD
		[1, 1]: return Type.FUEL
	return Type.NONE


## Position of a resource in the 2×2 grid, e.g. gold = (1, 0).
static func lattice_offset(type: Type) -> Vector2i:
	match type:
		Type.GOLD: return Vector2i(1, 0)
		Type.FUEL: return Vector2i(1, 1)
	return Vector2i(0, 0)


# --- Queries -----------------------------------------------------------------

## Resource on the cell, or NONE if nothing lies there (yet).
func get_type(cell: Vector2i) -> Type:
	return lattice_type(cell) if get_amount(cell) > 0 else Type.NONE


func get_amount(cell: Vector2i) -> int:
	return _amount[_index(cell)] if has_cell(cell) else 0


func is_explored(team: int, cell: Vector2i) -> bool:
	return has_cell(cell) and _explored[team][_index(cell)] == 1


## Can anything lie here at all? (mountains always stay empty)
func can_hold_deposit(cell: Vector2i) -> bool:
	return _map.get_terrain(cell) != MapData.Terrain.BLOCKED


func has_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y


# --- Changing -----------------------------------------------------------------

## Sets the amount. Cells without a resource in the grid always stay 0.
func set_amount(cell: Vector2i, amount: int) -> void:
	if not has_cell(cell) or lattice_type(cell) == Type.NONE:
		return
	_amount[_index(cell)] = clampi(amount, 0, MAX_AMOUNT)


## Reveals a rectangle for a team (starting area, later surveyor).
func explore(team: int, rect: Rect2i) -> void:
	rect = rect.intersection(Rect2i(Vector2i.ZERO, size))
	var changed := false
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := _index(Vector2i(x, y))
			if _explored[team][i] == 0:
				_explored[team][i] = 1
				changed = true
	if changed:
		explored_changed.emit(team)


## Reveals the starting area (8 × 8 cells) around the landing site.
@warning_ignore("integer_division")
func reveal_landing_zone(team: int, landing: Vector2i) -> void:
	var half := LANDING_AREA / 2
	explore(team, Rect2i(landing - Vector2i(half - 1, half - 1), Vector2i(LANDING_AREA, LANDING_AREA)))


func _index(cell: Vector2i) -> int:
	return cell.y * size.x + cell.x


## For save games: amounts and "explored" per team, compactly as Base64.
func to_dict() -> Dictionary:
	return {"amount": Marshalls.raw_to_base64(_amount),
			"explored": _explored.map(func(e: PackedByteArray) -> String: return Marshalls.raw_to_base64(e))}


func load_dict(d: Dictionary) -> void:
	_amount = Marshalls.base64_to_raw(d.amount)
	for i in mini(_explored.size(), d.explored.size()):
		_explored[i] = Marshalls.base64_to_raw(d.explored[i])
		explored_changed.emit(i)

