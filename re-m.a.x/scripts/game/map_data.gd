class_name MapData
extends RefCounted
## The map as pure data: size, terrain per cell, cell size in pixels.
## Everything that has to do with game rules (pathfinding, landing site, resources, units)
## asks here – never the graphics. What the map looks like is decided by WorldMap.
##
## Cell <-> world pixels: the map lies at (0, 0), cell (x, y) covers the square
## from (x, y) * cell_size. This conversion exists only here.
##
## Today every map comes from a converted original WRL (tiles). Later the terrain could
## just as well come from a painted mask (one pixel per cell) –
## then "tiles" stays empty and WorldMap draws one large image instead of tiles.

enum Terrain { LAND, WATER, SHORE, BLOCKED }

const MAPS_DIR := "res://assets/maps/"

var id := ""
var size := Vector2i.ZERO              # in cells, width and height independent
var cell_size := 64                    # pixels per cell
var terrain := PackedByteArray()       # terrain per cell, row by row

## Graphics of the original maps: tile number per cell (index into the atlas)
var tiles := PackedInt32Array()
var tile_count := 0
var atlas_columns := 0


## Loads e.g. load_map("snow_1") from res://assets/maps/snow_1/ – null on error.
static func load_map(map_id: String) -> MapData:
	var map := MapData.new()
	map.id = map_id
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(map.file("%s.json")))
	if not data is Dictionary:
		push_error("Karte '%s' konnte nicht gelesen werden" % map_id)
		return null
	map.size = Vector2i(int(data.width), int(data.height))
	map.cell_size = int(data.tile_size)
	map.tile_count = int(data.tile_count)
	map.atlas_columns = int(data.atlas_columns)
	map.tiles = PackedInt32Array(data.cells)
	# In the original every tile has a terrain type – here it is transferred to the cells
	var tile_terrain: Array = data.terrain
	map.terrain.resize(map.size.x * map.size.y)
	for i in map.tiles.size():
		map.terrain[i] = int(tile_terrain[map.tiles[i]])
	return map


## Path of a file of this map, e.g. file("%s_minimap.png").
func file(pattern: String) -> String:
	return MAPS_DIR + id + "/" + pattern % id


# --- Terrain -------------------------------------------------------------------

func has_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y


## Terrain type of a cell, or BLOCKED outside the map.
func get_terrain(cell: Vector2i) -> Terrain:
	if not has_cell(cell):
		return Terrain.BLOCKED
	return terrain[cell.y * size.x + cell.x] as Terrain


func is_land(cell: Vector2i) -> bool:
	return get_terrain(cell) == Terrain.LAND


# --- Cell <-> world pixels ------------------------------------------------------

## Map size in pixels (for camera and minimap).
func pixel_size() -> Vector2:
	return Vector2(size * cell_size)


## Square of a cell – or of a block of cells × cells cells from "cell" (2×2 building).
func cell_rect(cell: Vector2i, cells := 1) -> Rect2:
	return Rect2(Vector2(cell * cell_size), Vector2.ONE * cell_size * cells)


## Centre of a cell or block.
func cell_center(cell: Vector2i, cells := 1) -> Vector2:
	return cell_rect(cell, cells).get_center()


## Like cell_center, but for cell coordinates with decimals – points between the cells,
## e.g. on an aircraft's straight line.
func point_center(point: Vector2) -> Vector2:
	return (point + Vector2(0.5, 0.5)) * cell_size


## Cell under a point in world pixels (also outside the map, then invalid).
func world_to_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / cell_size).floor())
