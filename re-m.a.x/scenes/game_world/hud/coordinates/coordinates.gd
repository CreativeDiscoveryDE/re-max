class_name CoordinatesDisplay
extends TextureRect
## Display at the bottom right: cell under the mouse pointer, as in the original "007-084" (X-Y).
## Empty when the mouse is not over the map (e.g. over the HUD or outside the map).

var _map: WorldMap
var _map_area: Callable          # returns the visible map area (Rect2, screen)
var _last := Vector2i(-1, -1)

@onready var _label: Label = %CoordLabel


func setup(map: WorldMap, map_area: Callable) -> void:
	_map = map
	_map_area = map_area


func _process(_delta: float) -> void:
	if _map == null:
		return
	var cell := Vector2i(-1, -1)
	var mouse := get_viewport().get_mouse_position()
	var area: Rect2 = _map_area.call()
	var hovered := _map.get_hovered_cell()
	var over_hud := get_viewport().gui_get_hovered_control() != null   # mouse over bar, minimap …
	if not over_hud and area.has_point(mouse) and _map.data.has_cell(hovered):
		cell = hovered
	if cell != _last:
		_last = cell
		_label.text = "%03d-%03d" % [cell.x, cell.y] if cell.x >= 0 else ""
