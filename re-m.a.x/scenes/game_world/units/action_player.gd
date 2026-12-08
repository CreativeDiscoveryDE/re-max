class_name ActionPlayer
extends Node2D
## Play commands with animation – MatchState makes the rules, here things are shown and awaited:
## shot (aim, fire, rocket, explosion, death frames), return fire, attack mode after the move
## and at the start of a turn, arrival (land, board), loading and unloading, moves at the end of a turn, blowing up.
## The same for player and computer (ViewExecutor).

const SHOT_PAUSE := 0.25                            # pause after the explosion until the next shot
var _loading := 0                          # this many boardings are running right now

@onready var _layer: UnitLayer = get_parent()
var _match: MatchState:
	get:
		return _layer.match_state


## Mine explodes: only visible if the player has the cell in the scan.
func on_mine_exploded(cell: Vector2i) -> void:
	if _match.visibility.covers(_layer.player_team, cell):
		Explosion.spawn(self, Explosion.LAND, _match.map.cell_center(cell, 1), UnitDatabase.get_default_sound("explode"))


func on_move_finished(view: Unit) -> void:
	if _match.can_land(view.state):                # arrived above the own pad: land
		_match.land_aircraft(view.state)
		await view.land(true)
		_layer.redraw()
		_layer.unit_input.update_cursor()
		return
	var pair := _match.logistics.boarding_pair(view.state)   # wanted to board or pick up: there now?
	if not pair.is_empty():
		_load(pair[0], pair[1])
	_layer.redraw()
	_layer.unit_input.update_cursor()
	fire_if_ready(view.state)


## Work through attack mode (after the approach and at the start of a turn): all shots
## one after the other while the target stands and is in range.
## approach: if the target is out of range, move close again – ONLY at the start of a turn.
## Not after a move: if the unit has no points left, drive() ends at once, emits
## move_finished, and that would call drive() here again – an endless loop.
func fire_if_ready(state: UnitState, approach := false) -> void:
	var target := state.attack_target
	if target == null:
		return
	if not _match.combat.in_range(state, target):
		if not approach:
			return
		if _match.combat.order_attack(state, target) and not state.path.is_empty():
			_layer.view_of(state).drive(_match)
		return
	while state.attack_target == target and _match.combat.can_fire_at(state, target):
		if not await shoot(state, target):
			break


## Return fire (turn-based as in the original): every enemy that may hit the unit, has it in
## range, still has shots and is doing nothing else right now fires one shot –
## one after the other. Triggered after every step (Unit.after_step) and after every shot – also after
## a return shot (original: every shooter goes onto the reaction list), so e.g. a
## turret answers the infantry that just shot at the engineer. It ends by itself: every
## answer costs a shot, and whoever is moving or shooting right now does not react.
func react_to(trigger: UnitState) -> void:
	for state in _match.combat.reactors(trigger):
		if trigger not in _match.units:
			return                                 # already destroyed
		var view := _layer.view_of(state)
		if view and not view.is_moving and not view.is_firing:
			if state.team == _layer.player_team and state != _layer.selected and not _on_screen(view):
				# as in the original: only if you cannot see it
				Announcer.say(&"unit_firing", state.cell, [state.display_name(), trigger.display_name()])
			await shoot(state, trigger)


## Is the node in view right now?
func _on_screen(view: Node2D) -> bool:
	return get_viewport().get_visible_rect().has_point(view.get_global_transform_with_canvas().origin)


## One shot with animation: first aim and fire (display), then the rules
## (MatchState.fire), then the explosion at the target – large if it is destroyed, then the
## target's return fire (provoke). Only returns when everything has played (plus a short
## pause), so that several shots can be seen one by one as in the original. Returns whether a shot was fired.
func shoot(attacker: UnitState, target: UnitState, provoke := true) -> bool:
	var view := _layer.view_of(attacker)
	if view.is_firing or view.is_moving or not _match.combat.can_fire_at(attacker, target):
		return false
	view.is_firing = true                          # until the explosion is over: no new commands
	await view.play_fire(attacker.direction_to(target.cell))
	if not _match.combat.can_fire_at(attacker, target):
		view.refresh()                             # target gone meanwhile: reset the firing image
		view.is_firing = false
		return false
	var at := _layer.view_of(target).position
	var projectile := attacker.data.weapon.projectile
	if not view.visible and not _layer.view_of(target).visible:   # combat in the fog: only the rules, show nothing
		_match.combat.fire(attacker, target)
		_layer.redraw()
		if provoke and attacker in _match.units:
			await react_to(attacker)
		if is_instance_valid(view):
			view.is_firing = false
		return true
	if projectile != "":                           # rocket/torpedo: the hit only on impact
		await Missile.launch(self, projectile, view.position, at).arrived
		if not _match.combat.can_fire_at(attacker, target):
			view.refresh()
			view.is_firing = false
			return false
	var target_data := target.data
	var destroyed := _match.combat.fire(attacker, target)
	for other in _match.last_blast:                # area damage: everyone also hit explodes
		var gone := other not in _match.units
		if gone and Unit.dies_animated(other.data):
			continue                               # infantry dies with its own frames
		Explosion.spawn(self, Explosion.LAND if gone else Explosion.HIT,
				_match.map.cell_center(other.cell, other.data.size), null)
	var kind := "explode" if destroyed else "hit"
	var sound := target_data.get_sound(kind)
	if sound == null:
		sound = UnitDatabase.get_default_sound(kind)
	if not _match.visibility.covers(_layer.player_team, target.cell):
		sound = null                               # impact in the fog: only seen by whoever is looking
	if destroyed and Unit.dies_animated(target_data):
		_layer.redraw()                                  # infantry: death frames (Unit.die) instead of an explosion
		_layer.unit_input.update_cursor()
		await get_tree().create_timer(Unit.DEATH_FRAMES * Unit.DEATH_FRAME_TIME).timeout
	else:
		var boom := Explosion.spawn(self, Explosion.LAND if destroyed else Explosion.HIT, at, sound)
		_layer.redraw()
		_layer.unit_input.update_cursor()
		await boom.finished
	await get_tree().create_timer(SHOT_PAUSE).timeout
	if provoke and attacker in _match.units:
		await react_to(attacker)
	if is_instance_valid(view):
		view.is_firing = false
	_layer.unit_input.update_cursor()
	return true


## "Attack" button: shot at a cell with animation (MatchState.fire_at_cell). If a
## hidden enemy stands there, it is detected and hit; otherwise the shot hits nothing.
func shoot_cell(attacker: UnitState, cell: Vector2i) -> void:
	var view := _layer.view_of(attacker)
	if view.is_firing or view.is_moving or not _match.combat.can_fire_at_cell(attacker, cell):
		return
	view.is_firing = true
	await view.play_fire(attacker.direction_to(cell))
	if not _match.combat.can_fire_at_cell(attacker, cell):
		view.refresh()
		view.is_firing = false
		return
	var at := _match.map.cell_center(cell, 1)
	var projectile := attacker.data.weapon.projectile
	if projectile != "" and view.visible:          # rocket/torpedo: the hit only on impact
		await Missile.launch(self, projectile, view.position, at).arrived
	var result := _match.combat.fire_at_cell(attacker, cell)
	var target: UnitState = result.target
	var destroyed: bool = result.destroyed
	for other in _match.last_blast:                # area damage: everyone also hit explodes
		var gone := other not in _match.units
		if gone and Unit.dies_animated(other.data):
			continue
		Explosion.spawn(self, Explosion.LAND if gone else Explosion.HIT,
				_match.map.cell_center(other.cell, other.data.size), null)
	var kind := "explode" if destroyed else "hit"
	var sound: UnitSound = target.data.get_sound(kind) if target else null
	if sound == null:
		sound = UnitDatabase.get_default_sound(kind)
	if not _match.visibility.covers(_layer.player_team, cell):
		sound = null                               # impact in the fog: only seen by whoever is looking
	_layer.redraw()
	_layer.unit_input.update_cursor()
	if destroyed and Unit.dies_animated(target.data):
		await get_tree().create_timer(Unit.DEATH_FRAMES * Unit.DEATH_FRAME_TIME).timeout
	else:
		await Explosion.spawn(self, Explosion.LAND if destroyed else Explosion.HIT, at, sound).finished
	await get_tree().create_timer(SHOT_PAUSE).timeout
	if attacker in _match.units:
		await react_to(attacker)
	if is_instance_valid(view):
		view.is_firing = false
	_layer.unit_input.update_cursor()


## After the end of the turn: continue started paths. Units with auto survey
## not – they only move at the end of the turn (drive_auto). With the game aid "Paths at end of turn"
## the rest stays put as well: the unit still has all its options this turn.
func continue_paths(team: int) -> void:
	for state: UnitState in _match.units:
		if state.team != team:
			continue
		if not state.path.is_empty() and state.order != UnitState.Order.AUTO_SURVEY:
			if not Settings.paths_at_turn_end:
				_layer.view_of(state).drive(_match)
		elif state.path.is_empty():
			fire_if_ready(state, true)            # attack mode: all shots of the new turn
	_layer.redraw()


## At the end of a turn: all units of the team with auto survey plan and set off at the same time,
## with with_paths also all with a started path (game aid "Paths at end of turn").
## Only returns when all have arrived and fired their shots.
func drive_auto(team: int, with_paths := false) -> void:
	var driving: Array[Unit] = []
	for state: UnitState in _match.units:
		if state.team != team:
			continue
		if state.order == UnitState.Order.AUTO_SURVEY:
			_match.auto_survey.plan(state)
		elif not with_paths:
			continue
		if not state.path.is_empty():
			var view := _layer.view_of(state)
			view.drive(_match)                      # without await: all start at once
			driving.append(view)
	_layer.redraw()
	while driving.any(func(view) -> bool: return is_instance_valid(view) and (view.is_moving or view.is_firing)):
		await get_tree().process_frame


## Loading: if the unit already stands next to it (air transport: below it), it boards at once;
## otherwise it drives there or the air transport flies to it (MatchState.order_load) – boarding
## happens after the move (_on_move_finished).
func board(carrier: UnitState, cargo: UnitState) -> void:
	if _match.logistics.boards_now(carrier, cargo):
		_load(carrier, cargo)
		return
	var mover := _match.logistics.order_load(carrier, cargo)
	if mover:
		_layer.view_of(mover).drive(_match)
	else:
		Announcer.say(&"no_path")
	_layer.redraw()
	_layer.unit_input.update_cursor()


## For the computer: board or leave, done only after the animation.
func load_into(carrier: UnitState, cargo: UnitState) -> void:
	await _load(carrier, cargo)


## Is a boarding running right now (also the one after a move, boarding_pair)?
func is_loading() -> bool:
	return _loading > 0


func unload_from(carrier: UnitState, cargo: UnitState, cell: Vector2i) -> void:
	await _unload(carrier, cargo, cell)


## Boarding with animation as in the original: the air transport lands first, the unit shrinks
## (sound "shrink"), then it is inside; the air transport takes off again.
func _load(carrier: UnitState, cargo: UnitState) -> void:
	_loading += 1
	var air := _match.logistics.air_carrier(carrier)
	var carrier_view := _layer.view_of(carrier)
	if air:
		await carrier_view.land(true)
	var cargo_view := _layer.view_of(cargo)
	if cargo_view:
		cargo_view.is_moving = true                # no commands while shrinking
		if not air:                                # slides in meanwhile (aircraft: over the hangar)
			var slide := cargo_view.create_tween()
			slide.tween_property(cargo_view, "position", carrier_view.position,
					Unit.GROW_STEP_TIME * Unit.GROW_STEPS.size())
		await cargo_view.shrink(cargo.team == _layer.player_team)
		cargo_view.is_moving = false
	if _match.logistics.can_load(carrier, cargo):
		_match.logistics.load_unit(carrier, cargo)
	if air and is_instance_valid(carrier_view):
		await carrier_view.land(false)
	_loading -= 1
	_layer.redraw()
	_layer.unit_input.update_cursor()


## "Activate all": every loaded unit onto the next free cell beside it (air transport: only
## one fits below it).
func unload_all(carrier: UnitState) -> void:
	for cargo in carrier.loaded.duplicate():
		var cells := _match.logistics.unload_cells(carrier, cargo)
		if not cells.is_empty():
			await _unload(carrier, cargo, cells[0])


## Unloading with animation as in the original: the air transport lands, the unit appears and
## grows (UnitsManager_ScaleUnit EXPAND, sound "expand"), then it takes off again. An
## aircraft from the hangar grows above the hangar and then flies to the chosen cell.
func _unload(carrier: UnitState, cargo: UnitState, cell: Vector2i) -> void:
	var air := _match.logistics.air_carrier(carrier)
	var carrier_view := _layer.view_of(carrier)
	if air:
		await carrier_view.land(true)
	if _match.logistics.unload_unit(carrier, cargo, cell):
		var view := _layer.view_of(cargo)
		if view:
			await view.grow(cargo.team == _layer.player_team)
			if not cargo.path.is_empty():          # aircraft from the hangar flies to its spot
				view.drive(_match)
	if air and is_instance_valid(carrier_view):
		await carrier_view.land(false)
	_layer.redraw()
	_layer.unit_input.update_cursor()


## Blow up a building ("Del" button, original ORDER_EXPLODE): like the last hit – explosion with
## sound, scrap, counted as a lost building; neighbours take no damage.
func self_destruct(unit: UnitState) -> void:
	var sound := unit.data.get_sound("explode")
	if sound == null:
		sound = UnitDatabase.get_default_sound("explode")
	var at := _match.map.cell_center(unit.cell, unit.data.size)
	_match.destroy(unit)
	var boom := Explosion.spawn(self, Explosion.LAND, at, sound)
	_layer.redraw()
	_layer.unit_input.update_cursor()
	await boom.finished


## Carry out reloading or repairing, with the truck's sound and an announcement as in the original
## (V_M085 "Unit reloaded with ammo", V_M210 "Unit repaired").
func service(source: UnitState, target: UnitState, action: UnitActions.Id) -> void:
	var done := _match.logistics.reload(source, target) if action == UnitActions.Id.RELOAD \
			else _match.logistics.repair(source, target) > 0
	if not done:
		UiSounds.play("cancel")
		Announcer.notice(tr("MSG_NO_RAW_RELOAD" if action == UnitActions.Id.RELOAD else "MSG_NO_RAW_REPAIR"))
		return
	_layer.view_of(source).play_sound(source.data.get_sound("power_on"))
	Announcer.say(&"reloaded" if action == UnitActions.Id.RELOAD else &"repaired", target.cell)
