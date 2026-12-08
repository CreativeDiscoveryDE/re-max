class_name WorldMap
extends TileMapLayer
## Draws a MapData. Original maps consist of tiles (atlas PNG + tile number
## per cell), water is animated by colour cycling.
##
## Only this class knows that a TileMapLayer is at work here – everything else works with
## MapData. For maps from one large image a second way of drawing would be added here later
## (e.g. image blocks as sprites); the rest of the game notices nothing of it.

const PALETTE_SHADER := preload("res://scenes/game_world/map/palette_cycle.gdshader")

## Animate water by colour cycling (needs <map>_index.png and _palette.png)
@export var animate_water := true

## The map shown
var data: MapData


func show_map(map: MapData) -> void:
	data = map
	Unit.water_palette = load(map.file("%s_palette.png"))

	# --- Build the TileSet ---------------------------------------------------
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(map.cell_size, map.cell_size)

	# with animation: index atlas + shader, else the normal colour atlas
	var index_path := map.file("%s_index.png")
	var use_cycling := animate_water and ResourceLoader.exists(index_path)

	var source := TileSetAtlasSource.new()
	source.texture = load(index_path if use_cycling else map.file("%s_tiles.png"))

	if use_cycling:
		var mat := ShaderMaterial.new()
		mat.shader = PALETTE_SHADER
		mat.set_shader_parameter("palette", load(map.file("%s_palette.png")))
		material = mat
	else:
		material = null
	source.texture_region_size = tileset.tile_size
	var source_id := tileset.add_source(source)   # add first, then create the tiles

	for i in map.tile_count:
		source.create_tile(_atlas_coords(i, map.atlas_columns))

	tile_set = tileset

	# --- Fill the map -------------------------------------------------------
	clear()
	for y in map.size.y:
		for x in map.size.x:
			var tile_index := map.tiles[y * map.size.x + x]
			set_cell(Vector2i(x, y), source_id, _atlas_coords(tile_index, map.atlas_columns))


## Cell under the mouse.
func get_hovered_cell() -> Vector2i:
	return data.world_to_cell(get_local_mouse_position())


@warning_ignore("integer_division")
func _atlas_coords(index: int, columns: int) -> Vector2i:
	return Vector2i(index % columns, index / columns)
