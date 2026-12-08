class_name MinimapView
extends Control
## Map image in the hollow of the minimap: terrain, own and seen units as dots in
## team colour (size = footprint), white frame = what the camera shows right now. Cells the
## own team cannot see right now are darkened (original Access_UpdateMinimapFogOfWar).
## Left click (without zoom also dragging): the camera jumps there.
## Zoom (map option "zoom"): half the map around the camera, twice as large.

const ZOOM_FACTOR := 2.0
const VIEW_COLOR := Color(1, 1, 1, 0.9)
const MIN_DOT := 4.0                    # smallest dot size in pixels
const FOG_COLOR := Color(0, 0, 0, 0.5)  # cells not seen
## Own satellite (not in the original): a bright bar runs from top to bottom over the minimap
const SCAN_PERIOD := 4.0                # seconds per pass
const SCAN_PERIOD_LOW := 6.5            # last turn: slower and flickering
const SCAN_HEIGHT := 0.16               # height of the tail (share of the minimap)
const SCAN_COLOR := Color(0.82, 0.95, 0.85, 0.30)
const SCAN_STRIPES := 12
const SCAN_AFTER_LAUNCH := 3.0          # the scan starts this many seconds after the launch animation

## Right click (original): the selection should drive there, plan = with Shift, only show the path
signal move_ordered(cell: Vector2i, plan: bool)

var _terrain: Texture2D
var _map_px := Vector2.ZERO             # map size in world pixels
var _match: MatchState
var _camera: GameCamera
var _team := 0
var _fog: ImageTexture                  # one pixel per cell: transparent = seen
var _fog_dirty := true
var _scan_from := 0.0                   # scan only from this time on (seconds since program start)


func setup(terrain: Texture2D, match_state: MatchState, camera: GameCamera, team: int) -> void:
	_terrain = terrain
	_match = match_state
	_map_px = match_state.map.pixel_size()
	_camera = camera
	_team = team
	_match.visibility.coverage_changed.connect(func(t: int): _fog_dirty = _fog_dirty or t == _team)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST     # map pixels sharp as in the original


func _process(_delta: float) -> void:
	if _terrain and is_visible_in_tree():
		if _fog_dirty:
			_update_fog()
		queue_redraw()                  # units and camera keep moving


## Rebuild the fog image: white with alpha, tinted when drawing (FOG_COLOR).
func _update_fog() -> void:
	_fog_dirty = false
	var seen := _match.visibility.coverage_bytes(_team)
	var alpha := PackedByteArray()
	alpha.resize(seen.size() * 2)
	for i in seen.size():
		alpha[i * 2] = 255
		alpha[i * 2 + 1] = 255 - seen[i]
	var image := Image.create_from_data(_match.map.size.x, _match.map.size.y, false, Image.FORMAT_LA8, alpha)
	if _fog and Vector2i(_fog.get_size()) == _match.map.size:
		_fog.update(image)
	else:
		_fog = ImageTexture.create_from_image(image)


## Which part of the map (world coordinates) is currently on the minimap.
func _source() -> Rect2:
	if not MapOptions.is_on("zoom"):
		return Rect2(Vector2.ZERO, _map_px)
	var part := _map_px / ZOOM_FACTOR
	var center := _camera.get_visible_world_rect().get_center()
	return Rect2((center - part / 2).clamp(Vector2.ZERO, _map_px - part), part)


## Where to draw on the minimap: largest square, centred in the hollow.
func _target() -> Rect2:
	var side := minf(size.x, size.y)
	return Rect2((size - Vector2(side, side)) / 2, Vector2(side, side))


func _map_rect(world: Rect2, src: Rect2, dst: Rect2) -> Rect2:
	var factor := dst.size / src.size
	return Rect2(dst.position + (world.position - src.position) * factor, world.size * factor)


func _draw() -> void:
	if _terrain == null:
		return
	var src := _source()
	var dst := _target()

	# terrain: the map's minimap image has one pixel per cell
	var tex_scale := _terrain.get_size() / _map_px
	draw_texture_rect_region(_terrain, dst, Rect2(src.position * tex_scale, src.size * tex_scale))

	# darken cells not seen
	if _fog:
		var cell_px := float(_match.map.cell_size)
		draw_texture_rect_region(_fog, dst, Rect2(src.position / cell_px, src.size / cell_px), FOG_COLOR)

	# units: own and enemies in sight
	for unit in _match.units:
		if not _match.sees(_team, unit):
			continue
		var world := _match.map.cell_rect(unit.cell, unit.data.size)
		var dot := _map_rect(world, src, dst)
		dot = Rect2(dot.get_center() - dot.size.max(Vector2.ONE * MIN_DOT) / 2, dot.size.max(Vector2.ONE * MIN_DOT))
		if dst.intersects(dot):
			draw_rect(dot.intersection(dst), Game.team_color(unit.team))

	# seen enemy buildings in the fog (game aid): darker
	if Settings.seen_buildings:
		var memory := _match.visibility.remembered(_team)
		for uid: int in memory:
			var entry: Dictionary = memory[uid]
			var world := _match.map.cell_rect(entry.cell, UnitDatabase.get_unit(entry.id).size)
			var dot := _map_rect(world, src, dst)
			dot = Rect2(dot.get_center() - dot.size.max(Vector2.ONE * MIN_DOT) / 2, dot.size.max(Vector2.ONE * MIN_DOT))
			if dst.intersects(dot):
				draw_rect(dot.intersection(dst), Game.team_color(entry.team).darkened(0.45))

	_draw_scan(dst)

	# camera view
	var view := _map_rect(_camera.get_visible_world_rect(), src, dst).intersection(dst)
	draw_rect(view, VIEW_COLOR, false, 2.0)


## Rocket launches: hold the scan back until release_scan arrives.
func hold_scan() -> void:
	_scan_from = INF


## Launch animation over: the scan starts SCAN_AFTER_LAUNCH seconds later (the bar starts at the top).
func release_scan() -> void:
	_scan_from = Time.get_ticks_msec() / 1000.0 + SCAN_AFTER_LAUNCH


## Scan bar while the own satellite is up: a bright edge in front, behind it a tail
## that fades out upwards. Also runs during the pause (the HUD keeps running).
func _draw_scan(dst: Rect2) -> void:
	var turns: int = _match.teams[_team].satellite_turns if _team < _match.teams.size() else 0
	if turns <= 0:
		return
	var low := turns == 1
	var t := Time.get_ticks_msec() / 1000.0
	if t < _scan_from:
		return
	t -= _scan_from                             # start at the top after the launch
	var period := SCAN_PERIOD_LOW if low else SCAN_PERIOD
	var tail := dst.size.y * SCAN_HEIGHT
	var front := dst.position.y + fmod(t, period) / period * (dst.size.y + tail)   # runs all the way out
	var strength := 1.0
	if low:                                     # fuel almost gone: restless flickering
		strength = 0.55 + 0.45 * absf(sin(t * 9.0) * sin(t * 2.3))
	var step := tail / SCAN_STRIPES
	for i in SCAN_STRIPES:
		var top := front - (i + 1) * step
		var stripe := Rect2(dst.position.x, top, dst.size.x, step).intersection(dst)
		if stripe.size.y > 0:
			var color := SCAN_COLOR
			color.a *= strength * pow(1.0 - float(i) / SCAN_STRIPES, 1.6)
			draw_rect(stripe, color)
	var edge := Rect2(dst.position.x, front - 2.0, dst.size.x, 2.0).intersection(dst)
	if edge.size.y > 0:
		draw_rect(edge, Color(1, 1, 1, 0.55 * strength))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed \
			and _terrain != null and _target().has_point(event.position):
		var at: Vector2 = _source().position + (event.position - _target().position) / _target().size * _source().size
		move_ordered.emit(Vector2i(at / float(_match.map.cell_size)), event.shift_pressed)
		accept_event()
		return
	var click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	# drag only without zoom – with zoom the view moves along with the camera
	var drag: bool = event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT \
			and not MapOptions.is_on("zoom")
	if not (click or drag) or _terrain == null:
		return
	var dst := _target()
	if not dst.has_point(event.position):
		return
	var src := _source()
	_camera.center_on(src.position + (event.position - dst.position) / dst.size * src.size)
	accept_event()
