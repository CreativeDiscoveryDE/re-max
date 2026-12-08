class_name GameCamera
extends Camera2D
## Camera for the game map: keys, screen edge, mouse wheel zoom, dragging.
## Knows the map window in the HUD and keeps the map inside it.

@export var max_zoom := 4.0
@export var zoom_step := 1.15          # factor per mouse wheel notch
## Edge scrolling (pixels at the 4K base resolution; at 1080p it is half). Left/right wide
## enough to hit it reliably – about the width of the HUD frame. Top/bottom narrow, otherwise
## it scrolls when reaching for the bar or the buttons at the bottom.
@export var edge_margin := 80
@export var edge_margin_y := 24
## Hysteresis: once scrolling has started it continues until the mouse moves this far inwards.
## So small jitter at the border does not keep switching it on and off.
@export var edge_release := 200
@export var edge_release_y := 60
## If the mouse briefly slips out of the window (e.g. onto a second monitor), it keeps scrolling
## this long – if it comes straight back, nothing is noticed.
@export var edge_grace := 0.3
@export var min_speed := 800.0         # pixels/sec at scroll speed 0 …
@export var max_speed := 4000.0        # … and at 1 (Settings.scroll_speed)

var min_zoom := 0.3                    # computed from map and window size

var _bounds := Rect2()                 # map area in world coordinates
var _view := Rect2()                   # map window in screen coordinates
var _dragging := false
var _edge := Vector2.ZERO              # current edge scrolling direction (-1, 0, 1 per axis)
var _mouse_inside := true              # mouse inside the window? (window notifications)
var _left_at := 0                      # when (ms) the mouse left the window


## Called by game_world.gd after the map has been loaded.
func setup(map_pixel_size: Vector2, start_zoom := 2.0) -> void:
	_bounds = Rect2(Vector2.ZERO, map_pixel_size)
	# Switch off the built-in limits – _clamp_position() does the limiting,
	# because the HUD covers part of the screen.
	limit_left = -10000000
	limit_top = -10000000
	limit_right = 10000000
	limit_bottom = 10000000
	zoom = Vector2.ONE * start_zoom
	position = _bounds.get_center()
	_update_min_zoom()


## Set the visible map window (from the HUD).
func set_view_rect(rect: Rect2) -> void:
	_view = rect
	_update_min_zoom()
	_clamp_position()


func _process(delta: float) -> void:
	var direction := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	if get_viewport().gui_get_focus_owner() is LineEdit:
		direction = Vector2.ZERO                # do not scroll while typing (console, save game)

	if Settings.edge_scroll and not _dragging:
		direction += _edge_direction()

	if direction != Vector2.ZERO:
		var speed := lerpf(min_speed, max_speed, Settings.scroll_speed)
		# divide by zoom → always the same speed on screen
		position += direction.limit_length(1.0) * speed * delta / zoom.x
		_clamp_position()


func _unhandled_input(event: InputEvent) -> void:
	# + and - as characters are fixed (original: -, +), wherever they sit in the keyboard layout
	var typed: int = event.unicode if event is InputEventKey and event.pressed and not event.echo else 0
	if event.is_action_pressed("camera_zoom_in") or typed in ["+".unicode_at(0), "=".unicode_at(0)]:
		_zoom_at_mouse(zoom_step)
	elif event.is_action_pressed("camera_zoom_out") or typed == "-".unicode_at(0):
		_zoom_at_mouse(1.0 / zoom_step)
	elif event.is_action_pressed("camera_drag"):
		_dragging = true
	elif event.is_action_released("camera_drag"):
		_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		position -= event.relative / zoom.x
		_clamp_position()


## Zoom out fully: the whole map in the map window (choosing the landing site).
func show_whole_map() -> void:
	zoom = Vector2.ONE * min_zoom
	center_on(_bounds.get_center())


## Move smoothly to a point while zooming to target_zoom.
func fly_to(world_point: Vector2, target_zoom: float, time := 1.2) -> void:
	var start_zoom := zoom.x
	var start_point := get_visible_world_rect().get_center()
	target_zoom = clampf(target_zoom, min_zoom, max_zoom)
	var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_method(func(t: float):
		zoom = Vector2.ONE * lerpf(start_zoom, target_zoom, t)
		center_on(start_point.lerp(world_point, t)), 0.0, 1.0, time)


## Which part of the map is currently visible in the map window (world coordinates) – for the minimap.
func get_visible_world_rect() -> Rect2:
	var view := _get_view()
	var screen_center := get_viewport().get_visible_rect().size / 2
	var top_left := position + (view.position - screen_center) / zoom.x
	return Rect2(top_left, view.size / zoom.x)


## Move the camera so that this map point lies in the middle of the map window.
func center_on(world_point: Vector2) -> void:
	var view := _get_view()
	var screen_center := get_viewport().get_visible_rect().size / 2
	position = world_point - (view.get_center() - screen_center) / zoom.x
	_clamp_position()


## Visible map window – without HUD information the whole screen.
func _get_view() -> Rect2:
	if _view.has_area():
		return _view
	return Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)


## Widest zoom = the whole map fits into the map window.
func _update_min_zoom() -> void:
	if not _bounds.has_area():
		return
	var view := _get_view()
	min_zoom = minf(view.size.x / _bounds.size.x, view.size.y / _bounds.size.y)
	zoom = Vector2.ONE * clampf(zoom.x, min_zoom, max_zoom)
	##print("min_zoom: ", min_zoom, "  map area: ", view, "  map: ", _bounds)


## Direction when the mouse is at the screen edge.
## Direction for edge scrolling, with hysteresis and run-on (see edge_margin/release/grace).
func _edge_direction() -> Vector2:
	if not _mouse_inside:
		# the mouse slipped out of the window: keep going in the old direction briefly, then stop
		if Time.get_ticks_msec() - _left_at > edge_grace * 1000:
			_edge = Vector2.ZERO
		return _edge
	var viewport := get_viewport()
	if _over_button(viewport.gui_get_hovered_control()):
		_edge = Vector2.ZERO                   # buttons at the edge (bar, minimap) stay clickable
		return _edge
	var mouse := viewport.get_mouse_position()
	var size := viewport.get_visible_rect().size
	_edge.x = _edge_axis(_edge.x, mouse.x, size.x, edge_margin, edge_release)
	_edge.y = _edge_axis(_edge.y, mouse.y, size.y, edge_margin_y, edge_release_y)
	return _edge


## Is the mouse over something usable? (button, text on it, input field, history)
func _over_button(control: Control) -> bool:
	return control != null and (control is BaseButton or control.get_parent() is BaseButton
			or control is LineEdit or control is RichTextLabel)


## One axis: starts within margin of the edge, ends only beyond release.
func _edge_axis(current: float, pos: float, length: float, margin: float, release: float) -> float:
	if pos < margin or (current < 0 and pos < release):
		return -1.0
	if pos > length - margin or (current > 0 and pos > length - release):
		return 1.0
	return 0.0


## The mouse leaves/enters the window – the mouse position alone does not tell that reliably
## (outside, Godot usually gets no more motion and only knows the last position).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_inside = false
		_left_at = Time.get_ticks_msec()
	elif what == NOTIFICATION_WM_MOUSE_ENTER:
		_mouse_inside = true


## Zooms so that the point under the mouse stays in the same place.
func _zoom_at_mouse(factor: float) -> void:
	var new_zoom := clampf(zoom.x * factor, min_zoom, max_zoom)
	var viewport := get_viewport()
	var offset_from_center := viewport.get_mouse_position() - viewport.get_visible_rect().size / 2
	var world_point := position + offset_from_center / zoom.x
	zoom = Vector2.ONE * new_zoom
	position = world_point - offset_from_center / new_zoom
	_clamp_position()
	##print("Zoom now: ", zoom.x, "  (limit: ", min_zoom, ")")


## Keeps the camera so that nothing beside the map is ever visible in the map window.
## If the map is smaller than the window, it is kept centred in it.
func _clamp_position() -> void:
	if not _bounds.has_area():
		return
	var view := _get_view()
	var screen_center := get_viewport().get_visible_rect().size / 2
	# screen point s shows the world position: position + (s - screen_center) / zoom
	var min_pos := _bounds.position - (view.position - screen_center) / zoom.x
	var max_pos := _bounds.end - (view.end - screen_center) / zoom.x
	var centered := _bounds.get_center() - (view.get_center() - screen_center) / zoom.x
	position.x = centered.x if min_pos.x > max_pos.x else clampf(position.x, min_pos.x, max_pos.x)
	position.y = centered.y if min_pos.y > max_pos.y else clampf(position.y, min_pos.y, max_pos.y)
