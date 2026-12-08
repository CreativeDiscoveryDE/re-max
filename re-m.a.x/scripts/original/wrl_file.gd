class_name WrlFile
extends RefCounted
## Reads a map file (*.WRL) of the original installation (cf. tools/maxres.py):
##   char[3] "WRL" | int16 version, width, height | uint8 minimap[W·H] | int16 map[W·H]
##   int16 tile count | uint8 tiles[n·64·64] | uint8 palette[768] | uint8 terrain[n]

const TILE := 64

var size := Vector2i.ZERO
var tile_count := 0
var _data := PackedByteArray()
var _tiles_at := 0


func open(path: String) -> bool:
	_data = FileAccess.get_file_as_bytes(path)
	if _data.size() < 9 or not _data.slice(0, 3).get_string_from_ascii() in ["WRL", "DMO"]:
		return false
	size = Vector2i(_data.decode_s16(5), _data.decode_s16(7))
	var cells := size.x * size.y
	var p := 9 + cells * 3
	tile_count = _data.decode_s16(p)
	_tiles_at = p + 2
	return _data.size() >= _tiles_at + tile_count * (TILE * TILE + 1) + 768


func palette() -> PackedByteArray:
	var p := _tiles_at + tile_count * TILE * TILE
	return ResArchive.normalize_palette(_data.slice(p, p + 768))


## Minimap: palette index per cell, row by row.
func minimap() -> PackedByteArray:
	return _data.slice(9, 9 + size.x * size.y)


## Tile number per cell, row by row.
func cells() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(size.x * size.y)
	var p := 9 + size.x * size.y
	for i in out.size():
		out[i] = _data.decode_s16(p + i * 2)
	return out


## Pixels (palette indices, TILE · TILE) of tile i.
func tile(i: int) -> PackedByteArray:
	var p := _tiles_at + i * TILE * TILE
	return _data.slice(p, p + TILE * TILE)


## Terrain type per tile: 0 land, 1 water, 2 shore, 3 blocked.
func terrain() -> PackedByteArray:
	var p := _tiles_at + tile_count * TILE * TILE + 768
	return _data.slice(p, p + tile_count)
