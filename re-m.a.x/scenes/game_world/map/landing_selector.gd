class_name LandingSelector
extends Node2D
## Choose the landing site: under the mouse a frame the size of the mining station (2×2) shows
## whether the spot fits (green) or not (red). Click on a valid spot -> "landed".
## The rule itself is in StartRules.is_valid_landing.

signal landed(cell: Vector2i)

const VALID := Color(0.2, 1.0, 0.2)
const INVALID := Color(1.0, 0.2, 0.2)

var _map_view: WorldMap
var _hover := Vector2i(-1, -1)
var _active := false


func start(map_view: WorldMap) -> void:
	_map_view = map_view
	_active = true
	show()
	queue_redraw()


func stop() -> void:
	_active = false
	hide()


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventMouseMotion:
		var cell := _map_view.get_hovered_cell()
		if cell != _hover:
			_hover = cell
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()     # do not pass the click on to units
		var cell := _map_view.get_hovered_cell()
		if StartRules.is_valid_landing(_map_view.data, cell):
			stop()
			landed.emit(cell)


func _draw() -> void:
	if not _active or _map_view == null:
		return
	var map := _map_view.data
	var rect := map.cell_rect(_hover, 2)
	var color := VALID if StartRules.is_valid_landing(map, _hover) else INVALID
	draw_rect(rect, Color(color, 0.25))
	# width -1 = always 1 screen pixel; doubled to be clearer when zoomed far out
	draw_rect(rect, color, false, -1)
	draw_rect(rect.grow(-map.cell_size * 0.08), color, false, -1)
