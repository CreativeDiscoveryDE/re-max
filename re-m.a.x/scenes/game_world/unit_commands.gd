class_name UnitCommands
extends Node
## Player commands via menus and dialogs: actions from the unit menu, build, factory and
## storage menu, construction site click, transfer dialog, launching a rocket, and driving out of the finished
## construction site or factory including the engineer's path building (also for the computer turn: exit_site).

@onready var _world: GameWorld = get_parent()


## Leave a finished construction site or factory, with animation (also for the computer turn).
func exit_site(unit: UnitState, cell: Vector2i) -> void:
	await on_exit_requested(unit, cell)


## Builder selected: what it builds and how much longer, or that it can drive out
## (original GameManager_DrawUnitStatusMessage).
func show_build_status(unit: UnitState) -> void:
	if unit.order == UnitState.Order.BUILDING:
		var building := UnitDatabase.get_unit(unit.build_unit)
		Announcer.notice(tr("MSG_BUILDING") % [tr(building.name_key), Construction.remaining_turns(unit)])
	elif unit.order == UnitState.Order.BUILD_DONE:
		var building := UnitDatabase.get_unit(unit.build_unit)
		Announcer.notice(tr("MSG_BUILD_FINISHED_%d" % unit.data.gender) % [tr(building.name_key), tr(unit.data.name_key)])


## Engineer's build path: from the finished cell to the next one and keep building there, else end of the path.
func continue_path_build(builder: UnitState) -> void:
	var way := _world.match_state.builders.next_path(builder)
	if way.is_empty():
		_world.match_state.builders.end_path(builder)
	else:
		on_exit_requested(builder, way[0], way.slice(1))


## Builder drives out of the finished construction site: the building grows as in the original.
## Only once it is outside do tape and cones disappear and the building grows.
func on_exit_requested(builder: UnitState, cell: Vector2i, further: Array[Vector2i] = []) -> void:
	if Construction.is_factory(builder.unit_id):   # factory: the new unit grows on the cell
		var unit := _world.match_state.factories.factory_exit(builder, cell)
		if unit == null:
			return
		await _world.units.view_of(unit).grow(unit.team == _world.units.player_team)
		if unit.cell != cell and _world.match_state.order_move(unit, cell):   # aircraft: out of the factory
			_world.units.view_of(unit).drive(_world.match_state)
		return
	if not _world.match_state.builders.exit_build(builder, cell, further):
		return
	await _drive_out(builder)


## Builder is driving out: drive the rest of the way, then the building appears.
func _drive_out(builder: UnitState) -> void:
	await _world.units.view_of(builder).leave_site(_world.match_state)
	var building := _world.match_state.builders.finish_exit(builder)
	if building:
		_world.units.view_of(building).grow(building.team == _world.units.player_team)


## Loaded in the middle of driving out: if it still stands in the construction site, driving out starts over
## (the build path looks for its next cell); if it is already outside, it drives the rest and the building appears.
func resume_exit(builder: UnitState) -> void:
	if builder.cell in Construction.site_cells(builder):
		builder.path.clear()
		builder.order = UnitState.Order.BUILD_DONE
		if builder.build_path and builder.team == _world.match_state.active_team:
			continue_path_build(builder)
		else:
			_world.match_state.builders.end_path(builder)
		return
	_drive_out(builder)


## Command from the unit menu: "x-fer" only switches the display's transfer mode,
## everything else is carried out by MatchState.
func on_action_chosen(unit: UnitState, action: UnitActions.Id) -> void:
	if action in [UnitActions.Id.XFER, UnitActions.Id.RELOAD, UnitActions.Id.REPAIR, UnitActions.Id.LOAD,
			UnitActions.Id.ENTER, UnitActions.Id.ATTACK, UnitActions.Id.DISABLE, UnitActions.Id.STEAL]:
		_world.units.unit_input.start_transfer(unit, action)
	elif action in [UnitActions.Id.PLACE_MINE, UnitActions.Id.REMOVE_MINE]:
		var problem := _world.match_state.mines.toggle_laying(unit, 2 if action == UnitActions.Id.PLACE_MINE else 1)
		if problem == "empty":
			Announcer.notice(tr("MSG_MINELAYER_EMPTY"))
		elif problem == "full":
			Announcer.notice(tr("MSG_MINELAYER_FULL"))
	elif action == UnitActions.Id.ACTIVATE:
		_open_storage_menu(unit)
	elif action == UnitActions.Id.SELF_DESTRUCT:
		if await _world.hud.get_self_destruct_dialog().ask() and unit in _world.match_state.units:
			await _world.units.actions.self_destruct(unit)
	elif action == UnitActions.Id.RESEARCH:
		_world.hud.get_research_menu().open(unit.team, _world.match_state)
	elif action == UnitActions.Id.BUY_UPGRADE:
		_world.hud.get_upgrade_menu().open(unit.team, _world.match_state)
	elif action == UnitActions.Id.UPGRADE:
		var cost := _world.match_state.workshop.upgrade_building(unit)
		if cost > 0:
			Announcer.notice(tr("MSG_UNIT_UPGRADED") % [tr(unit.data.name_key), UnitState.roman(unit.mark), cost], [unit.cell])
		else:
			Announcer.notice(tr("MSG_NO_RAW_UPGRADE") % _world.match_state.workshop.shop_upgrade_cost(unit))
	elif action == UnitActions.Id.UPGRADE_ALL:
		var done: Array = _world.match_state.workshop.upgrade_all_buildings(unit)
		var mark := UnitState.roman(_world.match_state.teams[unit.team].get_mark(unit.unit_id))
		if done[0] == 0:
			Announcer.notice(tr("MSG_NO_RAW_UPGRADE") % _world.match_state.workshop.shop_upgrade_cost(unit))
		elif done[0] == 1:
			var last: UnitState = done[2]
			Announcer.notice(tr("MSG_UNIT_UPGRADED") % [tr(unit.data.name_key), mark, done[1]], [last.cell])
		else:
			Announcer.notice(tr("MSG_UNITS_UPGRADED") % [done[0], tr(unit.data.name_key), mark, done[1]])
	elif action == UnitActions.Id.BUILD:
		_open_build_menu(unit)
	elif action == UnitActions.Id.ALLOCATE:
		_world.hud.get_allocate_menu().open(unit, _world.match_state)
	elif action == UnitActions.Id.LAUNCH:
		_launch_rocket(unit)
	else:
		_world.match_state.perform(unit, action)


## Launch a satellite rocket: first the state (the pad is empty then), then the animation.
func _launch_rocket(pad: UnitState) -> void:
	# sight and minimap scan only once the rocket is up: launch animation, then another SCAN_AFTER_LAUNCH
	var minimap := _world.hud.get_minimap().map_view
	minimap.hold_scan()
	if not _world.match_state.satellite.launch_rocket(pad, false):
		minimap.release_scan()
		return
	await _world.units.view_of(pad).play_launch()
	minimap.release_scan()
	await get_tree().create_timer(MinimapView.SCAN_AFTER_LAUNCH).timeout
	if is_instance_valid(_world.match_state):
		_world.match_state.satellite.reveal_satellite(pad.team)


## Build menu: take over the choice (original MobileBuildMenu::Build). If the raw material is short at ×1,
## the original warning appears. Construction site and building over turns follow (part B/C).
func _open_build_menu(builder: UnitState) -> void:
	if Construction.is_factory(builder.unit_id):
		_open_factory_menu(builder)
		return
	var hidden := [Construction.LAUNCH_PAD] if _world.match_state.builders.has_launch_pad(builder.team, builder) else []
	var choice := await _world.hud.get_build_menu().ask(builder, _world.match_state.teams[builder.team], hidden)
	if choice.is_empty():
		return
	if not _world.match_state.builders.choose_build(builder, choice.unit, choice.rate, choice.path):
		Announcer.notice(tr("MSG_BUILD_NO_MATERIAL"))
		return
	var site := Construction.first_site(_world.match_state, builder)
	if site == Construction.NO_SITE:
		_build_site_invalid(builder)
	elif Construction.needs_tape(builder.build_unit, builder.build_path):
		Announcer.say(&"place_tape")
		_world.units.unit_input.start_site(builder, site)
	else:
		on_site_clicked(builder, site)                # small building: the engineer builds where it stands


## Factory menu: take over build list, speed and repeat and report when the first unit
## is done (original FactoryBuildMenu::Build).
## Storage dialog: show the loaded units; "Activate" then lets you choose the cell.
func _open_storage_menu(carrier: UnitState) -> void:
	var menu := _world.hud.get_storage_menu()
	if not menu.activate_requested.is_connected(_world.units.unit_input.start_unload):
		menu.activate_requested.connect(_world.units.unit_input.start_unload)
		menu.activate_all_requested.connect(_world.units.actions.unload_all)
	menu.open(carrier, _world.match_state)


func _open_factory_menu(factory: UnitState) -> void:
	var choice := await _world.hud.get_factory_menu().ask(factory, _world.match_state.teams[factory.team])
	if choice.is_empty():
		return
	var turns := _world.match_state.factories.set_factory_queue(factory, choice.queue, choice.rate, choice.repeat)
	if turns <= 0:
		return
	var data := UnitDatabase.get_unit(factory.build_unit)
	var number := _world.match_state.teams[factory.team].peek_serial(factory.build_unit)
	Announcer.notice(tr("MSG_BUILD_AVAILABLE") % [tr(data.name_key), number, turns], [factory.cell])


## Construction site chosen: remember it and report when the building is done (original "… will be
## available after 6 turns"). Building happens with part C.
func on_site_clicked(builder: UnitState, site: Vector2i) -> void:
	var turns := _world.match_state.builders.choose_site(builder, site)
	if turns < 0:
		_build_site_invalid(builder)
		return
	var data := UnitDatabase.get_unit(builder.build_unit)
	var number := _world.match_state.teams[builder.team].peek_serial(builder.build_unit)
	Announcer.notice(tr("MSG_BUILD_AVAILABLE") % [tr(data.name_key), number, turns], [builder.cell])


func _build_site_invalid(builder: UnitState) -> void:
	Announcer.notice(tr("MSG_BUILD_INVALID_SQUARE") % tr(builder.data.name_key))
	_world.match_state.builders.cancel_build(builder)


## Transfer: dialog with the amounts, then carry out and report (original GameManager_TransferCargo).
func on_transfer_requested(source: UnitState, target: UnitState) -> void:
	var amounts := _world.match_state.logistics.transfer_amounts(source, target)
	var amount := await _world.hud.get_transfer_dialog().ask(source, target, amounts, _world.units.view_of(source), _world.units.view_of(target))
	if amount == 0:
		return
	var moved := _world.match_state.logistics.transfer(source, target, amount)
	if moved != 0:
		Announcer.notice(tr("MSG_XFER_" + source.data.cargo_type.to_upper()) % absi(moved))
		Announcer.say(&"transfer")
