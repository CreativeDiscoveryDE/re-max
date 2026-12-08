class_name ResourceOverlay
extends Node2D
## Shows the resources on the map with the original markers
## (circle with a pie slice, number and icon). Explored empty cells: empty ring.
## Visible when R is switched on OR a unit with "survey" (surveyor)
## is selected – as in the original. F9 shows everything (only in debug mode).

## One strip per resource with 17 cells: amount 0 (empty ring) to 16
const MARKS := {
	ResourceMap.Type.RAW: preload("res://assets/survey/raw_marks.png"),
	ResourceMap.Type.FUEL: preload("res://assets/survey/fuel_marks.png"),
	ResourceMap.Type.GOLD: preload("res://assets/survey/gold_marks.png"),
}
const MARK_SIZE := Vector2(64, 64)    # size of a cell in the strip

var _resources: ResourceMap
var _team := 0
var _map: MapData
var _show_all := false         # debug: also show unexplored cells
var _toggled := false          # map option "survey" (key R or minimap)
var _survey_mode := false      # surveyor selected


func _ready() -> void:
	_toggled = MapOptions.is_on("survey")
	MapOptions.changed.connect(_on_option_changed)
	_update_visibility()


func _on_option_changed(option: String, on: bool) -> void:
	if option == "survey":
		_toggled = on
		_update_visibility()


## Set while a unit with "survey" is selected.
func set_survey_mode(on: bool) -> void:
	_survey_mode = on
	_update_visibility()


func _update_visibility() -> void:
	visible = _toggled or _survey_mode


func setup(resources: ResourceMap, team: int, map: MapData) -> void:
	_resources = resources
	_team = team
	_map = map
	_resources.explored_changed.connect(_on_explored_changed)
	queue_redraw()


func _on_explored_changed(team: int) -> void:
	if team == _team:
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_show_all_resources") and Debug.enabled:
		toggle_show_all()
		get_viewport().set_input_as_handled()


## Debug: also show unexplored cells (F9 or console command "reveal"). Returns the new state.
func toggle_show_all() -> bool:
	_show_all = not _show_all
	MapOptions.set_option("survey", true)
	queue_redraw()
	return _show_all


func _draw() -> void:
	if _resources == null:
		return
	for y in _resources.size.y:
		for x in _resources.size.x:
			var cell := Vector2i(x, y)
			var explored := _resources.is_explored(_team, cell)
			if not _show_all and not explored:
				continue
			var type := _resources.get_type(cell)
			if type == ResourceMap.Type.NONE:
				# empty ring only on explored cells (also in debug), never on mountains
				if not explored or not _resources.can_hold_deposit(cell):
					continue
				type = ResourceMap.Type.RAW        # the empty ring is cell 0 in every strip
			# part of the strip: cell number "amount"
			var region := Rect2(Vector2(_resources.get_amount(cell) * MARK_SIZE.x, 0), MARK_SIZE)
			var target := _map.cell_rect(cell)
			draw_texture_rect_region(MARKS[type], target, region)
