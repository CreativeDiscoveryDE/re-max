class_name ViewExecutor
extends TurnExecutor
## Commands of the computer turn in the game: via the display, with animation. What the player sees runs
## animated, everything in the fog at once (Unit.drive, UnitLayer.shoot). Counterpart without a picture: RulesExecutor.

const FRAME_MS := 12                   # if the AI computes for a long stretch, draw a frame first

var _world: GameWorld
var _units: UnitLayer
var _match: MatchState
var _frame := -1
var _frame_start := 0


func _init(world: GameWorld) -> void:
	_world = world
	_units = world.units
	_match = world.match_state


## Many steps without animation (e.g. in the fog) would otherwise run in one frame – it would stand still.
func tick() -> void:
	if Engine.get_process_frames() != _frame:
		_frame = Engine.get_process_frames()
		_frame_start = Time.get_ticks_msec()
	elif Time.get_ticks_msec() - _frame_start > FRAME_MS:
		await _world.get_tree().process_frame
		_frame = Engine.get_process_frames()
		_frame_start = Time.get_ticks_msec()


func has_time() -> bool:
	return _world.turn_flow.computer_time_left() > 0.0


func drive(unit: UnitState) -> void:
	var view := _units.view_of(unit)
	if view:
		await view.drive(_match)
	while _units.actions.is_loading():             # wait for boarding on arrival
		await _world.get_tree().process_frame


func drive_group(units: Array[UnitState]) -> void:
	var views: Array[Unit] = []
	for unit in units:
		var view := _units.view_of(unit)
		if view:
			view.drive(_match)                     # all at the same time
			views.append(view)
	while views.any(func(v) -> bool: return is_instance_valid(v) and v.is_moving):   # v untyped: a freed view would otherwise give a type error
		await _world.get_tree().process_frame


func shoot(attacker: UnitState, target: UnitState) -> bool:
	return await _units.actions.shoot(attacker, target)


func react_to(trigger: UnitState) -> void:
	await _units.actions.react_to(trigger)


func load_into(carrier: UnitState, cargo: UnitState) -> void:
	await _units.actions.load_into(carrier, cargo)


func unload(carrier: UnitState, cargo: UnitState, cell: Vector2i) -> void:
	await _units.actions.unload_from(carrier, cargo, cell)


func exit_site(unit: UnitState, cell: Vector2i) -> void:
	await _world.commands.exit_site(unit, cell)


func drive_auto(team: int) -> void:
	await _units.actions.drive_auto(team)
