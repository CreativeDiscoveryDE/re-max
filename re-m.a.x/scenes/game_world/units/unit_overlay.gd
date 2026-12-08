class_name UnitOverlay
extends Node2D
## What is drawn above the units: selection corners (lead unit, group), selection frame while
## dragging, remaining path of the selected unit (triangles, green where a turn ends, original), circles of the
## map options SCAN/RANGE and the blinking cells for driving out or unloading.

const SELECTION_COLOR := Color(1, 1, 1, 0.9)
const GROUP_COLOR := Color(1, 1, 1, 0.55)           # further units of the group
const DRAG_COLOR := Color(1, 1, 0)                  # selection frame (original COLOR_YELLOW)
const PATH_COLOR := Color(0.25, 0.35, 1.0)          # the path continues
const TURN_END_COLOR := Color(0.2, 0.9, 0.2)        # a turn ends here
const ARROW_SIZE := 13.0                            # half the length of the triangle in pixels
## Map options SCAN and RANGE: circles around the selected unit (original GameManager_DrawCircle)
const SCAN_COLOR := Color(1, 1, 0)                  # sight range (COLOR_YELLOW)
const RANGE_COLOR := Color(1, 0, 0)                 # range (COLOR_RED)
const RANGE_AIR_COLOR := Color(1, 0.65, 0)          # range, also hits aircraft (COLOR_CHROME_YELLOW)
const CIRCLE_WIDTH := 2.0
## Exit cells of a finished builder (original BLDMRK1–5, the next frame every 3 ticks)
const BUILD_MARKS := preload("res://assets/ui/tapes/build_marks.png")
const BUILD_MARK_FRAMES := 5
const BUILD_MARK_TIME := 0.18
var _mark_frame := 0
var _mark_time := 0.0

@onready var _layer: UnitLayer = get_parent()
var _match: MatchState:
	get:
		return _layer.match_state


## Finished builder selected: on every cell around the construction site (for the factory around it)
## onto which it or the new unit can drive out, the blinking marker (original DrawMap_RenderBuildMarker).
func _draw_build_marks() -> void:
	var cells := _layer.selected.occupied_cells() if Construction.is_factory(_layer.selected.unit_id) \
			else Construction.site_cells(_layer.selected)
	var first := cells[0] - Vector2i.ONE
	var last := cells[-1] + Vector2i.ONE
	var frame_w := BUILD_MARKS.get_width() / BUILD_MARK_FRAMES
	var source := Rect2(_mark_frame * frame_w, 0, frame_w, BUILD_MARKS.get_height())
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			if _layer.unit_input.can_exit_to(cell):
				draw_texture_rect_region(BUILD_MARKS, _match.map.cell_rect(cell, 1), source)


## Unloading: blinking marker on every cell the unit may go out onto.
func _draw_unload_marks() -> void:
	var frame_w := BUILD_MARKS.get_width() / BUILD_MARK_FRAMES
	var source := Rect2(_mark_frame * frame_w, 0, frame_w, BUILD_MARKS.get_height())
	for cell in _match.logistics.unload_cells(_layer.unit_input.unload_carrier, _layer.unit_input.unload_unit):
		draw_texture_rect_region(BUILD_MARKS, _match.map.cell_rect(cell, 1), source)


func _process(delta: float) -> void:
	if not _layer.unit_input.waits_for_exit() and _layer.unit_input.unload_carrier == null:
		return
	_mark_time += delta
	if _mark_time >= BUILD_MARK_TIME:
		_mark_time -= BUILD_MARK_TIME
		_mark_frame = (_mark_frame + 1) % BUILD_MARK_FRAMES
		queue_redraw()


## Remaining path of the selected unit. If the points do not suffice for the next
## step, a turn ends there (green) – after that it continues with full points.
func _draw() -> void:
	if _layer.unit_input.waits_for_exit():
		_draw_build_marks()                        # above everything, as in the original
	elif _layer.unit_input.unload_carrier:
		_draw_unload_marks()
	_draw_selection()
	if not _layer.selected:
		return
	_draw_circles(_layer.selected)
	var cells: Array[Vector2i] = [_layer.selected.cell]
	if _builds_path(_layer.selected):
		cells.append_array(_straight_cells(_layer.selected.cell, _layer.selected.build_target))
	else:
		cells.append_array(_layer.selected.path)
	if cells.size() < 2:
		return
	var points := _layer.selected.drive_moves()
	for i in cells.size():
		var is_last := i == cells.size() - 1
		var turn_end := is_last                     # the move ends at the target
		if not is_last:
			var cost := _match.pathfinder.step_cost(_layer.selected, cells[i], cells[i + 1])
			if cost > points:
				turn_end = true
				points = _layer.selected.turn_moves()
			points -= cost
		if i == 0 and not turn_end:
			continue                                # own cell only if it stops here
		var color := TURN_END_COLOR if turn_end else PATH_COLOR
		if _layer.selected.flight_to != UnitState.NO_FLIGHT:
			# straight flight as in the original: arrows on the line, all in the direction of flight
			_draw_arrow(_match.map.point_center(_layer.selected.flight_point(cells[i])),
					Vector2(_layer.selected.flight_to - _layer.selected.flight_from).normalized(), color)
			continue
		var direction := (cells[i] - cells[i - 1]) if is_last else (cells[i + 1] - cells[i])
		_draw_arrow(_match.map.cell_center(cells[i]), Vector2(direction).normalized(), color)


## Map options SCAN (yellow, sight) and RANGE (red, range) around the selected unit –
## in a group only around the lead unit. Centre as in the original: centre of the unit.
func _draw_circles(unit: UnitState) -> void:
	var center := _match.map.cell_center(unit.cell, unit.data.size)
	var cell_px := float(_match.map.cell_size)
	if MapOptions.is_on("range") and unit.data.weapon and unit.data.weapon.range > 0:
		var color := RANGE_AIR_COLOR if "air" in unit.data.weapon.targets else RANGE_COLOR
		draw_arc(center, unit.data.weapon.range * cell_px, 0, TAU, 128, color, CIRCLE_WIDTH)
	if MapOptions.is_on("scan") and unit.data.scan > 0:
		draw_arc(center, unit.data.scan * cell_px + 1, 0, TAU, 128, SCAN_COLOR, CIRCLE_WIDTH)


## Selection frame above the units (else it would lie below construction site and slab). A constructor
## in its construction site gets the frame of the whole construction site (2×2).
func _draw_selection() -> void:
	if _layer.unit_input.dragging:
		draw_rect(Rect2(_layer.unit_input.drag_from, Vector2.ZERO).expand(_layer.unit_input.drag_to), DRAG_COLOR, false, 2.0)
	for unit in _layer.group:
		if unit != _layer.selected:
			_draw_unit_corners(unit, GROUP_COLOR)
	if _layer.selected:
		_draw_unit_corners(_layer.selected, SELECTION_COLOR)


func _draw_unit_corners(unit: UnitState, color: Color) -> void:
	var view := _layer.view_of(unit)
	if view == null:
		return
	var rect := _match.map.cell_rect(unit.cell, unit.data.size)
	if view.on_large_site():
		rect = _match.map.cell_rect(view.large_site(), 2)
	else:
		rect.position += view.rest_position() - view.center()   # aircraft between the cells
	_draw_corners(rect, color)


## Engineer builds a path (road …): its way to the target is shown like a move path.
func _builds_path(state: UnitState) -> bool:
	return state.order == UnitState.Order.BUILDING and state.build_path \
			and state.build_target != Construction.NO_SITE and state.build_target != state.cell


## Cells on a straight line (row or column) from from to to, without from.
func _straight_cells(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var step := (to - from).sign()
	var c := from
	while c != to:
		c += step
		cells.append(c)
	return cells


## Outline triangle with its tip in the direction of travel.
func _draw_arrow(center: Vector2, direction: Vector2, color: Color) -> void:
	var side := direction.orthogonal()
	var tip := center + direction * ARROW_SIZE
	var back := center - direction * ARROW_SIZE * 0.6
	var outline := PackedVector2Array([tip, back + side * ARROW_SIZE * 0.8,
			back - side * ARROW_SIZE * 0.8, tip])
	draw_polyline(outline, Color(0, 0, 0, 0.6), 5.0)     # dark outline
	draw_polyline(outline, color, 2.5)


## Selection frame as in the original: only the four corners.
func _draw_corners(rect: Rect2, color: Color) -> void:
	var l := rect.size.x * 0.25
	for corner in [rect.position, Vector2(rect.end.x, rect.position.y),
			Vector2(rect.position.x, rect.end.y), rect.end]:
		var dir := Vector2(signf(rect.get_center().x - corner.x), signf(rect.get_center().y - corner.y))
		draw_line(corner, corner + Vector2(dir.x * l, 0), color, 3.0)
		draw_line(corner, corner + Vector2(0, dir.y * l), color, 3.0)
