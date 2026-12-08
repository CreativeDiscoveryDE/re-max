class_name MapGrid
extends Node2D
## Grid around the map cells. On/off via the map option "grid" (key G or minimap).

## Line colour (semi-transparent so the map shows through)
@export var line_color := Color(0, 0, 0, 0.35)

var _cells := Vector2i.ZERO
var _tile_size := Vector2.ZERO


func _ready() -> void:
	visible = MapOptions.is_on("grid")
	MapOptions.changed.connect(_on_option_changed)


func _on_option_changed(option: String, on: bool) -> void:
	if option == "grid":
		visible = on


## Call after the map has been loaded.
func setup(map: MapData) -> void:
	_cells = map.size
	_tile_size = Vector2.ONE * map.cell_size
	queue_redraw()


func _draw() -> void:
	var size := Vector2(_cells) * _tile_size
	var lines := PackedVector2Array()
	for x in _cells.x + 1:
		lines.append(Vector2(x * _tile_size.x, 0))
		lines.append(Vector2(x * _tile_size.x, size.y))
	for y in _cells.y + 1:
		lines.append(Vector2(0, y * _tile_size.y))
		lines.append(Vector2(size.x, y * _tile_size.y))
	# width -1 = always 1 screen pixel, no matter how far zoomed
	draw_multiline(lines, line_color, -1)
