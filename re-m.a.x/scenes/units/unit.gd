class_name Unit
extends Node2D
## Display of ONE unit: sprite, shadow, concrete slab, move animation and sounds.
## The state (cell, points, hits …) is in "state" (UnitState) and is only changed via
## MatchState – this node shows it.
##
## Sounds: engine while standing only as long as the unit is selected; driving sound for
## every moving unit, "halt" at the end. On water the water variant
## (shore counts as land). More modern than the original: quieter the further the unit
## is from the centre of the view (settings on the nodes Engine/Effect in unit.tscn).

signal move_finished(unit: Unit)

const SHADER := preload("res://scenes/units/team_color.gdshader")
## Game palette (from FRAMEPIC): contains the glowing colours 9–30 that the map palettes lack
const GAME_PALETTE := preload("res://assets/units/game_palette.png")
const DISABLED_TINT := Color(0.55, 0.55, 0.6)   # disabled unit: looks dead
## Palette of the map shown (WorldMap sets it): water colours of submarine, personnel carrier …
static var water_palette: Texture2D
const FRAME_SIZE := 64
const GROUP_BADGE := preload("res://scenes/units/group_badge.tscn")
const STEP_TIME := 0.15          # seconds per cell
const GROUP_WAIT := 2.0          # group: wait at most this long for a member in the way
const GROUP_WAIT_STEP := 0.1
const TURN_TIME := 0.06          # seconds per eighth turn while aiming
const FIRE_TIME := 0.15          # this long the firing image (muzzle flash) is visible
## Aircraft: the shadow falls offset on the ground – so you see that they fly
const AIR_SHADOW_OFFSET := Vector2(24, 28)
## Hovering/rocking as in the original (UnitInfo::ShakeAir / ShakeWater), one tick = BOB_TICK s
const BOB_TICK := 0.06
const BUILD_FRAME_TIME := 0.12         # constructor: build animation (original: every second tick)
const SLIDE_TIME := 0.35               # move into the construction site / drive out of it
## Growing (original UnitsManager_ScaleUnit, EXPAND): 1/16 → 1/8 → 1/4 → 1/2 → full, one tick each
const GROW_STEPS: Array[float] = [0.0625, 0.125, 0.25, 0.5, 1.0]
const GROW_STEP_TIME := 0.08
const LIFT_STEP_TIME := 0.08           # bridge: per frame while raising/lowering
## Aircraft: in 8 sections of 8 ticks each up to 2 pixels in one direction and back
const AIR_BOB := [1, 1, 2, 2, 1, 1, 0, 0]
## Continuous animation (radar) and spinning dish (scanner): one frame per tick
const IDLE_FRAME_TIME := 0.06
## Flak when firing (original firing_recoil_frames): this many ticks alternating between the rest and the
## second firing image – flak position 15, else (mobile flak, escort boat) 6
const RECOIL_FRAME_TIME := 0.05
const DEATH_FRAMES := 8                # infantry/infiltrator: death frames per direction (original frame 168 + 8 per quarter)
const DEATH_FRAME_TIME := 0.085        # original: every second tick
const DEATH_CELL := 256                # cell size of the death frame sheets (tools/infantry_death.py)

var state: UnitState
var is_moving := false
var is_firing := false                 # shot running (set by UnitLayer.shoot until the explosion is over)
## Awaited after every step (return fire), Callable(UnitState). Set by UnitLayer.
var after_step: Callable
## Terrain of a cell with platform/bridge (Pathfinder.terrain_at), Callable(Vector2i, UnitState).
## Set by UnitLayer.
var terrain_at: Callable
## Awaited before every move step, Callable(UnitState, Vector2i from) – e.g. a bridge rises
## before a ship drives below it. Set by UnitLayer.
var before_step: Callable
## Bridge: how far raised (0 = down, 4 = fully up = frame in the sprite sheet)
var lift := 0

var _bob_kind := ""                    # "air", "water" or "" (no hovering)
var _bob_tick := 0                     # counter like "moved" in the original
var _bob_time := 0.0
var _bob := Vector2.ZERO               # current offset of the image
var _was_powered := true               # building: on/off state shown last (for the sound)
var _dispose_pending := false          # destroyed, but drive() is still running – delete afterwards
var _dying := false                     # plays the death frames (also in the middle of a move) – drive() stops
var is_selected := false
var _badge: Label                       # digit of the group (set_group_badge)

var _map: MapData
var _engine_sound: UnitSound           # what is currently playing on "Engine"
var _build_frame := 0                  # current frame of the build animation
var _build_time := 0.0
var _entering := false                 # constructor is moving diagonally into the construction site right now
var _connections: Array[Sprite2D] = []   # connector pieces (image + shadow per piece), created when needed
var _idle_frame := 0                   # continuous animation or dish: current frame
var _idle_time := 0.0

@onready var sprite: Sprite2D = $Sprite
@onready var _turret: Sprite2D = $Turret               # row "turret" (tank, gun turret) or "spin" (scanner)
@onready var _shadow: Sprite2D = $Shadow
@onready var _slab: Sprite2D = $Slab
@onready var _engine: AudioStreamPlayer2D = $Engine     # standing/moving, looped
@onready var _effect: AudioStreamPlayer2D = $Effect     # one-off sounds (halt …)


func setup(unit_state: UnitState, map: MapData) -> void:
	state = unit_state
	_map = map
	var data := state.data

	# sprite grid: cells of 64 px per cell (2×2 buildings: 128 px), or sprite_cell.
	# vehicles: 8 directions per row, what the rows mean is in sprite_rows.
	# buildings: off/on (mining station: one pair per clan).
	var cell_px := data.sprite_cell if data.sprite_cell > 0 else FRAME_SIZE * data.size
	_set_frames(sprite, load(data.sprite_path()), cell_px)
	var mat := team_material(data, state.team)
	sprite.material = mat

	# turret: the same sheet, own row, own direction – lies above the vehicle or building.
	# scanner and AWAC: instead of the turret the dish that spins all the time (original SPINNING_TURRET).
	if data.sprite_row("turret") >= 0 or data.sprite_row("spin") >= 0:
		_set_frames(_turret, sprite.texture, cell_px)
		_turret.material = mat
		_turret.show()

	# shadow: own grid with larger cells (shadows stick out beyond the unit)
	if ResourceLoader.exists(data.sprite_path("_shadow")):
		_set_frames(_shadow, load(data.sprite_path("_shadow")), data.shadow_cell if data.shadow_cell > 0 else cell_px + FRAME_SIZE)
		_shadow.show()
		if data.target_class() == "air":
			_shadow.position = AIR_SHADOW_OFFSET
			_shadow.z_as_relative = false          # the shadow lies on the ground, not at flight height
			_shadow.z_index = 0

	if state.unit_id == Construction.LAUNCH_PAD:
		_setup_pad_lights()

	# concrete slab below buildings – random variant, but fixed per cell
	if data.slab != "":
		var slab_px := FRAME_SIZE * (2 if data.slab == "large" else 1)
		_set_frames(_slab, load("res://assets/units/slabs/%s_slab.png" % data.slab), slab_px)
		_slab.frame = absi(hash(state.cell)) % (_slab.hframes * _slab.vframes)
		_slab.show()

	position = rest_position()
	if data.target_class() == "air":
		_bob_kind = "air"
		if state.landed:
			_shadow.position = Vector2.ZERO
	elif data.target_class() == "sea":
		_bob_kind = "water"
	_bob_tick = randi() % 256                  # not all in step
	_was_powered = state.powered               # (loaded, switched-off building: no switch-off sound)
	_update_frame(state.cell)
	_play_engine.call_deferred(_standing_sound())   # e.g. a loaded bulldozer that is clearing right now
	visibility_changed.connect(func() -> void:      # out of the fog: continuous sound on, into the fog: off
		if not visible:
			_effect.stop()
			_play_engine("")
		elif not is_moving:
			_play_engine(_standing_sound()))


## Material for this type's sprite sheet: team colour and glowing, cycling colours.
## Also for images outside the map (build menu) that are cut from the same sheet.
static func team_material(data: UnitData, team: int) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("team_mask", load(data.sprite_path("_team")))
	mat.set_shader_parameter("team_color", Game.team_color(team))
	if ResourceLoader.exists(data.sprite_path("_cycle")):
		mat.set_shader_parameter("use_cycle", true)
		mat.set_shader_parameter("cycle_mask", load(data.sprite_path("_cycle")))
		mat.set_shader_parameter("palette", GAME_PALETTE)
	if water_palette and ResourceLoader.exists(data.sprite_path("_water")):
		mat.set_shader_parameter("use_water", true)
		mat.set_shader_parameter("water_mask", load(data.sprite_path("_water")))
		mat.set_shader_parameter("water_palette", water_palette)
	return mat


## First image from a type's sprite sheet as an icon (build and factory menu): a fixed square
## around the centre – one map cell, larger only if the image sticks out. So the sizes of the
## units match each other (original: the whole cell scaled down). With a turret: turret_icon the same size above it.
## The connector alone is only a tiny hub – it is shown as a cross: hub plus its four arms.
static func sheet_icon(data: UnitData) -> Texture2D:
	var texture: Texture2D = load(data.sprite_path())
	var cell := data.sprite_cell if data.sprite_cell > 0 else FRAME_SIZE * data.size
	if data.connector:
		return _cross_icon(texture, cell, data.connector_frame)
	var row := maxi(data.sprite_row("body"), 0)    # land image (personnel carrier: row 1)
	return _icon_atlas(texture, Vector2(cell / 2.0, row * cell + cell / 2.0), _icon_side(data, texture, cell))


## Turret (frame 0 of the row "turret", for the scanner the dish "spin") matching sheet_icon;
## null without a turret.
static func turret_icon(data: UnitData) -> AtlasTexture:
	var row := _top_row(data)
	if row < 0:
		return null
	var texture: Texture2D = load(data.sprite_path())
	var cell := data.sprite_cell if data.sprite_cell > 0 else FRAME_SIZE * data.size
	var center := Vector2(cell / 2.0, row * cell + cell / 2.0) - _turret_offset(data)
	return _icon_atlas(texture, center, _icon_side(data, texture, cell))


## Row lying above the hull: turret or dish, -1 = none.
static func _top_row(data: UnitData) -> int:
	return data.sprite_row("turret") if data.sprite_row("turret") >= 0 else data.sprite_row("spin")


static func _turret_offset(data: UnitData) -> Vector2:
	return data.turret_offsets[0] if data.turret_offsets.size() == 8 else Vector2.ZERO


## Side length of the icon: one map cell per size, more only if hull or turret stick out.
static func _icon_side(data: UnitData, texture: Texture2D, cell: int) -> int:
	var image := texture.get_image()
	var parts := [[maxi(data.sprite_row("body"), 0), Vector2.ZERO]]   # [row, offset]
	if _top_row(data) >= 0:
		parts.append([_top_row(data), _turret_offset(data)])
	var half := FRAME_SIZE * data.size / 2.0
	for part: Array in parts:
		var region := Rect2i(0, part[0] * cell, mini(cell, image.get_width()), mini(cell, image.get_height() - part[0] * cell))
		var used := image.get_region(region).get_used_rect()
		if not used.has_area():
			continue
		var rect := Rect2(Vector2(used.position) - Vector2(cell, cell) / 2.0 + part[1], used.size)
		half = maxf(half, maxf(maxf(-rect.position.x, rect.end.x), maxf(-rect.position.y, rect.end.y)))
	return ceili(half * 2.0)


static func _icon_atlas(texture: Texture2D, center: Vector2, side: int) -> AtlasTexture:
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = Rect2(center - Vector2(side, side) / 2.0, Vector2(side, side))
	return atlas


## Hub (frame 0) and the four arms (from first) on top of each other, cropped.
@warning_ignore("integer_division")
static func _cross_icon(texture: Texture2D, cell: int, first: int) -> ImageTexture:
	var sheet := texture.get_image()
	var columns := sheet.get_width() / cell
	var image := Image.create_empty(cell, cell, false, Image.FORMAT_RGBA8)
	for frame: int in [0, first, first + 1, first + 2, first + 3]:
		var at := Vector2i(frame % columns, frame / columns) * cell
		image.blend_rect(sheet, Rect2i(at, Vector2i(cell, cell)), Vector2i.ZERO)
	var used := image.get_used_rect()
	return ImageTexture.create_from_image(image.get_region(used) if used.has_area() else image)


## The image the unit shows right now as a texture of its own (e.g. transfer dialog) – cropped to the
## used area, otherwise a vehicle looks tiny in the large sprite cell.
## The team colour is added via sprite.material.
func icon() -> AtlasTexture:
	var atlas := AtlasTexture.new()
	atlas.atlas = sprite.texture
	var cell := Vector2i(sprite.texture.get_width() / sprite.hframes, sprite.texture.get_height() / sprite.vframes)
	var region := Rect2i(Vector2i(sprite.frame % sprite.hframes, sprite.frame / sprite.hframes) * cell, cell)
	var used := sprite.texture.get_image().get_region(region).get_used_rect()
	if used.has_area():
		region = Rect2i(region.position + used.position, used.size)
	atlas.region = region
	return atlas


## Centre of the unit in world coordinates (for 2×2 between the four cells).
func center() -> Vector2:
	return _map.cell_center(state.cell, state.data.size)


## Where the unit stands: the centre – only an aircraft on a straight line stands on its
## point of the line (as in the original it does not fly from cell centre to cell centre).
func rest_position() -> Vector2:
	if state.on_flight_line():
		return _map.point_center(state.flight_point(state.cell))
	if on_large_site():
		return _map.cell_center(large_site(), 2)   # constructor/bulldozer moves into the middle
	return center()


## Stands in a 2×2 construction site: constructor while building, bulldozer while clearing a large
## heap (original: both via ORDER_AWAIT_TAPE_POSITIONING).
func on_large_site() -> bool:
	if state.order == UnitState.Order.CLEARING:
		return state.clear_size > 1
	return state.order in [UnitState.Order.BUILDING, UnitState.Order.BUILD_DONE] \
			and state.build_site != Construction.NO_SITE and not state.build_path \
			and UnitDatabase.get_unit(state.build_unit).size > 1


## Top left corner of the 2×2 construction site (only meaningful if on_large_site()).
func large_site() -> Vector2i:
	return state.clear_site if state.order == UnitState.Order.CLEARING else state.build_site


## After a jump without a move: glide there briefly, without driving sound (as in the original).
## The constructor moves diagonally into the construction site and only straightens up there.
func slide_to_rest() -> void:
	if is_moving:
		return
	_entering = on_large_site()
	_update_frame(state.cell)
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(self, "position", rest_position(), SLIDE_TIME)
	tween.tween_callback(func():
		_entering = false
		_update_frame(state.cell))


## Out of the finished construction site (original PositionInTape LEAVE + ActivateEngineer):
## the constructor turns eighth by eighth towards its cell of the construction site and moves silently from the
## middle there; then it turns to the target and drives the one step quite normally – with
## driving sound, halt and points. The engineer sets off at once.
func leave_site(match_state: MatchState) -> void:
	is_moving = true
	var facing := state.facing
	if not position.is_equal_approx(rest_position()):
		facing = await _turn_to(facing, UnitState.direction_of(rest_position() - position))
		var tween := create_tween()
		tween.tween_property(self, "position", rest_position(), SLIDE_TIME)
		await tween.finished
	if not state.path.is_empty():
		state.facing = await _turn_to(facing, UnitState.DIRECTIONS.find(state.path[0] - state.cell))
	is_moving = false
	await drive(match_state)


## Turn eighth by eighth from facing to direction (only the image); returns the new direction.
func _turn_to(facing: int, direction: int) -> int:
	if not visible:                                # in the fog (computer turn): without animation
		return direction
	while facing != direction:
		facing = posmod(facing + (1 if posmod(direction - facing, 8) <= 4 else -1), 8)
		sprite.frame = _ground_row(_on_water()) * 8 + facing
		if _shadow.visible:
			_shadow.frame = mini(sprite.frame, _shadow.hframes * _shadow.vframes - 1)
		await get_tree().create_timer(TURN_TIME * 2).timeout
	return facing


## Show connector pieces to the neighbours (original UnitInfo::RenderWithConnectors): per set
## bit in mask the frame connector_frame + bit from its own sprite sheet, with a shadow.
func set_connections(mask: int) -> void:
	var first := state.data.connector_frame
	if first <= 0:
		return
	var count := 8 if state.data.size > 1 else 4
	if _connections.is_empty():
		for i in count:
			var shadow := Sprite2D.new()
			if _shadow.visible:
				shadow.texture = _shadow.texture
				shadow.hframes = _shadow.hframes
				shadow.vframes = _shadow.vframes
				shadow.frame = mini(first + i, shadow.hframes * shadow.vframes - 1)
				shadow.modulate = _shadow.modulate
			var piece := Sprite2D.new()
			piece.texture = sprite.texture
			piece.hframes = sprite.hframes
			piece.vframes = sprite.vframes
			piece.frame = first + i
			piece.material = sprite.material
			add_child(shadow)
			move_child(shadow, _shadow.get_index() + 1)    # shadow with the shadows
			add_child(piece)
			_connections.append(shadow)
			_connections.append(piece)
	for i in count:
		var on := mask & (1 << i) != 0
		_connections[i * 2].visible = on and _shadow.visible
		_connections[i * 2 + 1].visible = on


## Show the bridge fully up at once.
func set_lift_top() -> void:
	lift = sprite.hframes * sprite.vframes - 1
	_update_frame(state.cell)


## Raise (up) or lower the bridge, frame by frame as in the original (ORDER_STATE_ELEVATE / LOWER).
func move_lift(up: bool) -> void:
	var top := sprite.hframes * sprite.vframes - 1
	while (up and lift < top) or (not up and lift > 0):
		lift += 1 if up else -1
		_update_frame(state.cell)
		await get_tree().create_timer(LIFT_STEP_TIME).timeout


## Grow as in the original (new building when the builder drives out): image and shadow
## to full size in 4 steps, with the sound "expand" – only for own units.
func grow(with_sound: bool) -> void:
	if with_sound:
		play_sound(UnitDatabase.get_default_sound("expand"))
	for factor in GROW_STEPS:
		sprite.scale = Vector2.ONE * factor
		_shadow.scale = sprite.scale
		_turret.scale = sprite.scale
		for piece in _connections:
			piece.scale = sprite.scale
		await get_tree().create_timer(GROW_STEP_TIME).timeout


## Shrink as in the original (boarding: UnitsManager_ScaleUnit SHRINK) – the reverse of grow,
## with the sound "shrink". Afterwards the unit can no longer be seen.
func shrink(with_sound: bool) -> void:
	if with_sound:
		play_sound(UnitDatabase.get_default_sound("shrink"))
	for i in range(GROW_STEPS.size() - 2, -2, -1):
		var factor := GROW_STEPS[i] if i >= 0 else 0.0
		sprite.scale = Vector2.ONE * factor
		_shadow.scale = sprite.scale
		_turret.scale = sprite.scale
		await get_tree().create_timer(GROW_STEP_TIME).timeout


## Team changed (stolen): new team colour.
func update_team() -> void:
	var mat := team_material(state.data, state.team)
	sprite.material = mat
	if _turret.visible:
		_turret.material = mat


## Aircraft lands (original UnitInfo::Land: 8 ticks, the shadow moves below the aircraft, sound
## "land") or takes off again (Take: 4 ticks, sound "take_off"). Meanwhile it does not hover.
func land(down: bool) -> void:
	z_index = UnitLayer.GROUND_Z if down else UnitLayer.AIR_Z
	if not visible:                                # in the fog: without animation
		_set_bob(Vector2.ZERO)
		_shadow.position = Vector2.ZERO if down else AIR_SHADOW_OFFSET
		return
	is_moving = true                               # no hovering, no commands
	_set_bob(Vector2.ZERO)
	_play_effect("land" if down else "take_off")
	var tween := create_tween()
	tween.tween_property(_shadow, "position", Vector2.ZERO if down else AIR_SHADOW_OFFSET,
			BOB_TICK * (8 if down else 4))
	await tween.finished
	is_moving = false


## The unit is destroyed: remove the node. If it is moving right now, drive() is still waiting for the
## return fire – only then make it invisible and delete it once drive() is done
## (otherwise drive() would continue on a deleted object after the wait).
## Dying with its own frames instead of an explosion (original UnitsManager_StartExplosion: COMMANDO,
## INFANTRY): death sound, 8 frames in one of 4 directions (facing / 2), then gone.
func die() -> void:
	_dying = true
	is_moving = false
	_engine.stop()
	position = rest_position()                 # fell in the middle of a step: onto the cell
	show()
	set_group_badge(0)
	_turret.hide()
	var sound := state.data.get_sound("explode")
	play_sound(sound if sound else UnitDatabase.get_default_sound("explode"))
	var row := state.data.sprite_row("death") + mini(state.facing / 2, state.data.sprite_row_count("death") - 1)
	var first := row * 8                           # first frame of the direction in the sheet shown
	if ResourceLoader.exists(state.data.sprite_path("_death")):
		# own sheet with 256 cells: flying parts do not fit into the normal cells
		_set_frames(sprite, load(state.data.sprite_path("_death")), DEATH_CELL)
		var mat := sprite.material as ShaderMaterial
		if mat:
			mat.set_shader_parameter("team_mask", load(state.data.sprite_path("_death_team")))
			var cycle := state.data.sprite_path("_death_cycle")
			mat.set_shader_parameter("use_cycle", ResourceLoader.exists(cycle))
			if ResourceLoader.exists(cycle):
				mat.set_shader_parameter("cycle_mask", load(cycle))
		first = (row - state.data.sprite_row("death")) * 8
	for step in DEATH_FRAMES:
		sprite.frame = first + step
		if _shadow.visible:                        # the shadow sheet has the original order
			_shadow.frame = mini(row * 8 + step, _shadow.hframes * _shadow.vframes - 1)
		await get_tree().create_timer(DEATH_FRAME_TIME).timeout
		if not is_instance_valid(self):
			return
	queue_free()


## Does the unit have its own death frames (then no explosion)?
static func dies_animated(data: UnitData) -> bool:
	return data.sprite_row("death") >= 0


func dispose() -> void:
	if is_moving:
		hide()
		_engine.stop()
		_dispose_pending = true
	else:
		queue_free()


## Choose the image anew if the state changed without a move (e.g. building on/off).
## Hovering (aircraft) and rocking (ship) while standing, as in the original:
##   aircraft: the image moves up to 2 pixels in one of the 8 directions and back, the shadow in the
##             opposite direction – looks like changing height.
##   ship:     only on pure water, slowly, 1 pixel; the shadow stays put.
@warning_ignore("integer_division")
func _process(delta: float) -> void:
	if state and _animates():
		_idle_time += delta
		if _idle_time >= IDLE_FRAME_TIME:
			_idle_time -= IDLE_FRAME_TIME
			_idle_frame += 1
			_update_frame(state.cell)
	if state and state.order == UnitState.Order.BUILDING and not _entering:
		_build_time += delta
		if _build_time >= BUILD_FRAME_TIME:
			_build_time -= BUILD_FRAME_TIME
			_build_frame += 1
			_update_frame(state.cell)
	if _pad_lights and _pad_lights[1].visible:
		_blink_pad_lights(delta)
	if _bob_kind == "" or is_moving or state.landed:
		return
	_bob_time += delta
	if _bob_time < BOB_TICK:
		return
	_bob_time -= BOB_TICK
	_bob_tick = (_bob_tick + 1) % 256
	var offset := Vector2.ZERO
	var shadow_base := AIR_SHADOW_OFFSET if _bob_kind == "air" else Vector2.ZERO
	if _bob_kind == "air":
		var step := _bob_tick % 64
		offset = Vector2(UnitState.DIRECTIONS[step / 8]) * AIR_BOB[step % 8]
		_shadow.position = shadow_base - offset
	elif _terrain(state.cell) == MapData.Terrain.WATER:
		offset = Vector2(UnitState.DIRECTIONS[_bob_tick / 64]) * (1 if _bob_tick % 64 < 32 else 0)
	_set_bob(offset)


## Is a continuous animation running (radar) or a dish spinning (scanner)?
func _animates() -> bool:
	return state.data.idle_frames > 0 or state.data.sprite_row("spin") >= 0


func _set_bob(offset: Vector2) -> void:
	_bob = offset
	sprite.position = offset
	_update_turret_position()


func _update_turret_position() -> void:
	if _turret.visible and state.data.turret_offsets.size() == 8:
		_turret.position = state.data.turret_offsets[state.facing] + _bob
	else:
		_turret.position = _bob


func refresh() -> void:
	_update_frame(state.cell)
	if not is_moving and state.order != UnitState.Order.EXITING \
			and not position.is_equal_approx(rest_position()):
		slide_to_rest()                            # e.g. constructor moves into the construction site
	if not state.data.is_mobile() and state.powered != _was_powered:
		_was_powered = state.powered
		if is_selected:                            # original: only the selected building (else you hear the enemy switching)
			_play_power_sound(state.powered)       # building on/off
	if not is_moving:
		_play_engine(_standing_sound())


## Building on/off. If it goes off again right after switching on (raw material, power … missing), the
## start-up still plays briefly, then the switch-off – you hear both as in the original.
const POWER_FAIL_DELAY := 1.2
var _power_on_at := -10.0


func _play_power_sound(on: bool) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if on:
		_power_on_at = now
		_play_effect("power_on")
		return
	var wait := POWER_FAIL_DELAY - (now - _power_on_at)
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
		if state.powered or not is_inside_tree():
			return
	_play_effect("power_off")


## Sound while standing, only as long as the unit is selected (original StartClearing/MASTR17):
## while building and clearing the work sound, else vehicles the engine, buildings their working sound (when on).
func _standing_sound() -> String:
	if state.order in [UnitState.Order.BUILDING, UnitState.Order.CLEARING]:
		if not state.data.is_mobile() and not state.powered:
			return ""                              # a stopped factory does not work
		return "building" if is_selected else ""   # original: only when selected (MASTR17)
	if not is_selected:
		return ""
	if not state.data.is_mobile():
		# disabled (also alien wrecks): the original plays the idle sound, silence for buildings
		return "building" if state.powered and state.disabled_turns == 0 else ""
	return "idle"


## Selection on/off: while standing the engine sound then plays.
## Digit of the group (CTRL+1–9) at the bottom right of the cell, 0 = none. Look in group_badge.tscn
## (position for a 1×1 cell; larger units move it into their corner).
func set_group_badge(group: int) -> void:
	if _badge == null:
		if group == 0:
			return
		_badge = GROUP_BADGE.instantiate()
		_badge.position += Vector2.ONE * (FRAME_SIZE / 2.0) * (state.data.size - 1)
		add_child(_badge)
	_badge.text = str(group)
	_badge.visible = group != 0


func set_selected(on: bool) -> void:
	is_selected = on
	if not is_moving:
		_play_engine(_standing_sound())


## Drives the remembered path as far as the points reach: MatchState does one
## step at a time (rules), here it is played back. The rest of the path stays in
## state.path and is continued next turn.
func drive(match_state: MatchState) -> void:
	if is_moving:
		return
	if state.landed and not state.path.is_empty():   # on the pad: take off first
		match_state.take_off(state)
		await land(false)
	is_moving = true
	_set_bob(Vector2.ZERO)                         # no hovering while moving
	if _bob_kind == "air":
		_shadow.position = AIR_SHADOW_OFFSET
	var drove := false
	var from := state.cell
	var waited := 0.0
	while true:
		if not match_state.step(state):
			# group: a member stands in the way and moves on soon – wait briefly, not forever
			# (two that want to swap places would otherwise never get anywhere)
			if not match_state.waits_in_group(state):
				break
			if waited >= GROUP_WAIT:
				match_state.stop_path(state)
				break
			await get_tree().create_timer(GROUP_WAIT_STEP).timeout
			waited += GROUP_WAIT_STEP
			continue
		waited = 0.0
		if before_step.is_valid():
			await before_step.call(state, from)
		_update_frame(from)                        # switch land/water only on arrival
		drove = true
		if not visible:                            # in the fog (computer turn): without animation and sound
			position = rest_position()
			from = state.cell
			_update_frame(state.cell)
			if after_step.is_valid():
				await after_step.call(state)
			if _dying:
				return                             # death frames are running, they delete afterwards
			if _dispose_pending:
				queue_free()
				return
			continue
		_play_engine("drive")                      # only switches when needed (e.g. land -> water)
		# original Paths_CalculateStep: twice as fast on the road, half as fast in expensive water
		var cost := match_state.pathfinder.cell_cost(state, state.cell)
		var step_time := STEP_TIME * (2.0 if cost > Pathfinder.STRAIGHT else (0.5 if cost < Pathfinder.STRAIGHT else 1.0))
		var tween := create_tween()
		tween.tween_property(self, "position", rest_position(), step_time)
		var walk := state.data.sprite_row_count("walk")
		if walk > 0:                               # infantry: walking frames during the step (original frame + 8)
			tween.parallel().tween_method(_show_row.bind(state.data.sprite_row("walk"), state.facing), 0, walk - 1, step_time)
		await tween.finished
		from = state.cell
		_update_frame(state.cell)
		if after_step.is_valid():
			await after_step.call(state)           # enemies may react, the move waits
		if _dying:
			return                                 # fell in return fire: death frames are running
		if _dispose_pending:
			queue_free()                           # destroyed in return fire
			return
	is_moving = false
	if drove and visible:
		_play_effect("stop")
		_play_engine(_standing_sound())
	move_finished.emit(self)


## Aim and fire – only the display, the rules are done afterwards by Combat.fire():
## turret (tank) or vehicle turns eighth by eighth towards the direction, then briefly the
## firing image with muzzle flash and the shot sound.
func play_fire(direction: int) -> void:
	if not visible:                                # in the fog: only align, show nothing
		_show_aim(direction, false)
		return
	var turret := _turret.visible
	var current := state.turret_facing if turret else state.facing
	while current != direction:
		current = posmod(current + (1 if posmod(direction - current, 8) <= 4 else -1), 8)
		_show_aim(current, false)
		await get_tree().create_timer(TURN_TIME).timeout
	_show_aim(current, true)
	_play_effect("fire")
	var fire := state.data.sprite_row_count("fire")
	if fire > 1 and not turret:                    # infantry: shot as a frame sequence (original frame 104 + 8 …)
		var tween := create_tween()
		tween.tween_method(_show_row.bind(state.data.sprite_row("fire"), current), 0, fire - 1, FIRE_TIME * fire / 2.0)
		await tween.finished
		_show_aim(current, false)
	elif turret and state.data.sprite_row("turret_fire2") >= 0:
		# flak (original ProgressFire): the turret alternates between the rest and the second firing image
		var row2 := state.data.sprite_row("turret_fire2")
		for i in range(1, 15 if not state.data.is_mobile() else 6):
			await get_tree().create_timer(RECOIL_FRAME_TIME).timeout
			_turret.frame = (state.data.sprite_row("turret") if i % 2 == 1 else row2) * 8 + current
		await get_tree().create_timer(RECOIL_FRAME_TIME).timeout
		_show_aim(current, false)
	else:
		await get_tree().create_timer(FIRE_TIME).timeout


## Image while aiming: turret row or vehicle row, the firing row when shooting.
func _show_aim(direction: int, firing: bool) -> void:
	var data := state.data
	if _turret.visible:
		var row := data.sprite_row("turret_fire" if firing else "turret")
		_turret.frame = row * 8 + direction
	else:
		var row := _ground_row(_on_water())
		if firing:
			row = data.sprite_row("fire_water") if _on_water() and data.sprite_row("fire_water") >= 0 \
					else data.sprite_row("fire")
		sprite.frame = maxi(row, 0) * 8 + direction
		if _shadow.visible:
			_shadow.frame = mini(sprite.frame, _shadow.hframes * _shadow.vframes - 1)


## Frame step of a sequence from row first in the facing direction (walking, shooting).
func _show_row(step: int, first: int, direction: int) -> void:
	sprite.frame = (first + step) * 8 + direction
	if _shadow.visible:
		_shadow.frame = mini(sprite.frame, _shadow.hframes * _shadow.vframes - 1)


## Image matching facing and ground under "ground" (shore counts as land).
func _update_frame(ground: Vector2i) -> void:
	var data := state.data
	# disabled: darker (not the aliens' wrecks – they simply stand there abandoned)
	sprite.modulate = DISABLED_TINT if state.disabled_turns > 0 and state.team < Game.config.players.size() else Color.WHITE
	_turret.modulate = sprite.modulate
	if not data.is_mobile():
		var frame := (state.clan - 1) * data.frames_per_clan if data.frames_per_clan > 0 else 0
		if state.powered and (Economy.power_rate(state.unit_id) != 0 or Economy.WORKERS.has(state.unit_id)) \
				and sprite.hframes * sprite.vframes > frame + 1:
			frame += 1                         # "on" image – buildings you switch, and the housing
		frame += lift                          # bridge: raised image
		if state.unit_id == Construction.LAUNCH_PAD:   # launch pad: image with rocket while it stands ready
			frame = 1 if state.order == UnitState.Order.BUILD_DONE else 0
			_update_pad_lights(frame)
		if data.variants > 0:
			frame = absi(hash(state.cell)) % data.variants   # concrete block: view fixed per cell
		elif data.idle_frames > 0:
			frame = _idle_frame % data.idle_frames           # radar: turns all the time
		sprite.frame = frame
		if _turret.visible:
			_turret.frame = data.sprite_row("turret") * 8 + state.turret_facing
	else:
		var on_water := _terrain(ground) == MapData.Terrain.WATER
		var row := _ground_row(on_water)
		if state.order == UnitState.Order.CLEARING and data.sprite_row("work") >= 0:
			row = data.sprite_row("work")          # bulldozer at work (original: frame + 8)
		elif state.order == UnitState.Order.BUILDING and data.sprite_row("build") >= 0 and not _entering:
			row = _build_row(on_water)
		if row >= sprite.vframes:
			row = 0                                # the sheet does not have the row (yet)
		var facing := posmod(state.facing - 1, 8) if _entering else state.facing   # diagonally in
		sprite.frame = row * 8 + facing
		if _turret.visible and data.sprite_row("spin") >= 0:
			_turret.frame = data.sprite_row("spin") * 8 + _idle_frame % data.spin_frame_count()
		elif _turret.visible:
			_turret.frame = data.sprite_row("turret") * 8 + state.turret_facing
			_update_turret_position()
	if _shadow.visible:
		_shadow.frame = mini(sprite.frame, _shadow.hframes * _shadow.vframes - 1)


## Row while standing and moving: on land "body", on water "water" (if it exists).
## Usually "body" is the first row – for the personnel carrier, though, the water image (original
## SetSpriteFrameForTerrain: CLNTRANS submerged = frame 0, on land = frame 8).
func _ground_row(on_water: bool) -> int:
	var data := state.data
	if on_water and not state.revealed and data.sprite_row("water") >= 0:
		return data.sprite_row("water")            # submarine, transporter: discovered = surfaced (original frame + 8)
	if state.revealed and data.sprite_row("hidden") >= 0:
		return data.sprite_row("hidden")           # infiltrator caught (original DrawBustedCommando)
	return maxi(data.sprite_row("body"), 0)


## Row while building (original: frame + 16): the constructor runs through its build rows (+8 in turn),
## the engineer has one row on land and one on water.
func _build_row(on_water: bool) -> int:
	var data := state.data
	if on_water and data.sprite_row("build_water") >= 0:
		return data.sprite_row("build_water")
	return data.sprite_row("build") + _build_frame % maxi(data.sprite_row_count("build"), 1)


## Assign an image grid to a sprite: cells of cell_px × cell_px.
## What is visible right now, for the memory of a building: [frame, turret frame or -1].
func frames_now() -> Array[int]:
	return [sprite.frame, _turret.frame if _turret.visible else -1]


## Frames for a building in the fog: always "off" (no fire, radar in rest position) – what is
## going on there cannot be seen. The turret keeps its last direction.
func inactive_frames() -> Array[int]:
	var data := state.data
	if data.is_mobile():
		return frames_now()
	var frame := (state.clan - 1) * data.frames_per_clan if data.frames_per_clan > 0 else 0
	frame += lift
	if data.variants > 0:
		frame = absi(hash(state.cell)) % data.variants
	elif data.idle_frames > 0 or state.unit_id == Construction.LAUNCH_PAD:
		frame = 0
	return [frame, _turret.frame if _turret.visible else -1]


func _set_frames(target: Sprite2D, texture: Texture2D, cell_px: int) -> void:
	target.texture = texture
	target.hframes = maxi(1, int(texture.get_width() / float(cell_px)))
	target.vframes = maxi(1, int(texture.get_height() / float(cell_px)))


## Terrain below the unit as vehicles experience it (water platform = land). Set by UnitLayer;
## without it (preview or similar) the map applies.
func _terrain(cell: Vector2i) -> MapData.Terrain:
	return terrain_at.call(cell, state) if terrain_at.is_valid() else _map.get_terrain(cell)


func _on_water() -> bool:
	return _terrain(state.cell) == MapData.Terrain.WATER


## Starts a looping sound ("idle"/"drive") or stops with "".
## If the same one is already playing, nothing happens – otherwise it would restart on every cell.
func _play_engine(kind: String) -> void:
	var sound: UnitSound = null
	if kind != "" and visible:                     # silent in the fog
		sound = state.data.get_sound(kind, _on_water())
	if sound == _engine_sound and _engine.playing:
		return
	_engine_sound = sound
	_engine.stop()
	if sound and sound.get_stream():
		_engine.stream = sound.get_stream()
		_engine.volume_db = sound.volume_db()
		_engine.play()


# --- Lights of the launch pad (not in the original) -----------------------------------------------
# In the sheet the lights are dark; above them lie yellow lights and round lamps as layers of their own.
# Empty launch pad: lights on, lamps red; while it builds (switched on) the yellow ones slowly fade in
# and out, the red ones blink. Rocket ready for launch: the lamps blink green (instead of a sign),
# the windows are shown by the image with the rocket itself.
const PAD_LIGHT_PERIOD := 2.4                  # seconds per fade in and out of the yellow lights
const PAD_BEACON_PERIOD := 1.1                 # seconds per blink of the lamps
const PAD_BEACON_ON := 0.35                    # of which this long on
const PAD_RED := Color(1.0, 0.2, 0.15)
const PAD_GREEN := Color(0.25, 1.0, 0.3)

var _pad_lights: Array[Sprite2D] = []          # [yellow, lamps]
var _pad_blink := 0.0


func _setup_pad_lights() -> void:
	for layer in ["_lights", "_beacons"]:
		var light := Sprite2D.new()
		light.texture = load(state.data.sprite_path(layer))
		sprite.add_child(light)
		_pad_lights.append(light)


func _update_pad_lights(frame: int) -> void:
	if _pad_lights.is_empty():
		return
	var ready := state.order == UnitState.Order.BUILD_DONE
	_pad_lights[0].visible = frame == 0
	_pad_lights[1].visible = true
	_pad_lights[1].modulate = PAD_GREEN if ready else PAD_RED
	if not _pad_blinking():
		for light in _pad_lights:
			light.modulate.a = 1.0


func _pad_blinking() -> bool:
	if state.order == UnitState.Order.BUILD_DONE:
		return true
	return state.order == UnitState.Order.BUILDING and state.powered and state.disabled_turns == 0


func _blink_pad_lights(delta: float) -> void:
	if not _pad_blinking():
		return
	_pad_blink += delta
	if state.order == UnitState.Order.BUILDING:
		_pad_lights[0].modulate.a = 0.55 + 0.45 * cos(_pad_blink * TAU / PAD_LIGHT_PERIOD)
	_pad_lights[1].modulate.a = 1.0 if fmod(_pad_blink, PAD_BEACON_PERIOD) < PAD_BEACON_ON else 0.0


## Launch of the satellite rocket (not in the original): ignition with smoke, then the rocket rises – seen from
## above it comes closer (gets larger), pulls away upwards and fades. The launch pad image already shows
## the empty ramp then. In the fog without animation.
const LAUNCH_ROCKET := preload("res://assets/effects/rocket_launch.png")
const LAUNCH_SMOKE := preload("res://assets/effects/rocket_smoke.png")
const LAUNCH_OFFSET := Vector2(0, -7.6)        # rocket on the ramp (centre against the centre of the launch pad)
const LAUNCH_SCALE := 0.22                     # as large as in the launch pad image
const LAUNCH_IGNITION := 1.0                   # seconds of ignition before it lifts off
const LAUNCH_RISE := 2.6                       # seconds of ascent


func play_launch() -> void:
	if not visible:
		return
	var rocket := Sprite2D.new()
	rocket.texture = LAUNCH_ROCKET
	rocket.scale = Vector2.ONE * LAUNCH_SCALE
	rocket.position = LAUNCH_OFFSET
	rocket.z_as_relative = false
	rocket.z_index = UnitLayer.AIR_Z + 2
	add_child(rocket)
	_launch_sound("mislfire.wav", 85)
	var smoking := true
	_launch_smoke(rocket, func() -> bool: return smoking)
	var shake := create_tween()                    # ignition: the rocket trembles on the ramp
	for i in int(LAUNCH_IGNITION / 0.05):
		shake.tween_property(rocket, "position", LAUNCH_OFFSET + Vector2(randf_range(-0.6, 0.6), randf_range(-0.4, 0.4)), 0.05)
	await shake.finished
	_launch_sound("fight1.wav", 75)
	var rise := create_tween().set_parallel()
	rise.tween_property(rocket, "position", LAUNCH_OFFSET + Vector2(0, -150), LAUNCH_RISE) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	rise.tween_property(rocket, "scale", Vector2.ONE * LAUNCH_SCALE * 3.5, LAUNCH_RISE) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	rise.tween_property(rocket, "modulate:a", 0.0, LAUNCH_RISE * 0.5).set_delay(LAUNCH_RISE * 0.5)
	get_tree().create_timer(LAUNCH_RISE * 0.6).timeout.connect(func() -> void: smoking = false)
	await rise.finished
	rocket.queue_free()


## Puffs of smoke below the rocket while smoking() holds (original rocket smoke, larger).
func _launch_smoke(rocket: Sprite2D, smoking: Callable) -> void:
	while smoking.call() and is_instance_valid(rocket):
		var puff := Sprite2D.new()
		puff.texture = LAUNCH_SMOKE
		puff.hframes = maxi(1, LAUNCH_SMOKE.get_width() / LAUNCH_SMOKE.get_height())
		puff.scale = Vector2.ONE * randf_range(0.5, 0.9)
		puff.position = rocket.position + Vector2(randf_range(-6, 6), 10 * rocket.scale.y / LAUNCH_SCALE + randf_range(-2, 4))
		puff.z_as_relative = false
		puff.z_index = UnitLayer.AIR_Z + 1
		add_child(puff)
		var tween := puff.create_tween()
		for f in range(1, puff.hframes):
			tween.tween_property(puff, "frame", f, 0.0).set_delay(0.12)
		tween.parallel().tween_property(puff, "scale", puff.scale * 1.8, 0.6)
		tween.tween_callback(puff.queue_free)
		await get_tree().create_timer(0.08).timeout


func _launch_sound(file: String, volume: int) -> void:
	var sound := UnitSound.new()
	sound.file = file
	sound.volume = volume
	var stream := sound.get_stream()
	if stream == null:
		return
	var player := AudioStreamPlayer2D.new()
	player.stream = stream
	player.volume_db = sound.volume_db()
	player.bus = &"SFX"
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)


## One-off sound (e.g. halt).
func _play_effect(kind: String) -> void:
	play_sound(state.data.get_sound(kind, _on_water()))


func play_sound(sound: UnitSound) -> void:
	if sound and sound.get_stream() and visible:   # silent in the fog – otherwise the sound gives the enemy away
		_effect.stream = sound.get_stream()
		_effect.volume_db = sound.volume_db()
		_effect.play()
