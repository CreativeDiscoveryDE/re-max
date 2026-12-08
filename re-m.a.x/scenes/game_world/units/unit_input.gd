class_name UnitInput
extends Node2D
## Controlling the units on the map: clicks (selection, command, menu by the control preset,
## Settings.controls / ControlScheme), dragging a frame, mouse pointer depending on what a click would do (Cursors),
## unit and cell under the mouse, and the target modes: transfer/reload/repair, unloading,
## construction site tape. What gets carried out is done by MatchState or the ActionPlayer; selecting
## goes through UnitLayer.select.

## The unit under the mouse pointer changed (null = none)
signal hover_changed(unit: UnitState)
## Open the unit menu for this unit
signal menu_requested(unit: UnitState)
## Right click (original) on the selected unit: info screen
signal info_requested(unit: UnitState)
## Transfer mode: click on a valid target (the game world opens the dialog)
signal transfer_requested(source: UnitState, target: UnitState)
## Construction site mode: click into the tape (cell = top left corner or path end) or cancelled
signal site_clicked(builder: UnitState, cell: Vector2i)
signal site_cancelled(builder: UnitState)
## Finished builder: click on a free neighbour cell of the construction site ("out" marker)
signal exit_requested(builder: UnitState, cell: Vector2i)
## The cell under the mouse changed (e.g. for scrap info)
signal hover_cell_changed(cell: Vector2i)

const DRAG_START := 16.0                            # from this many pixels of dragging it becomes a frame
## Mouse button pressed on the map: the click only on release – if dragged, it is a frame
## (original: with both buttons)
var _pressing := false
var _press_button := MOUSE_BUTTON_NONE
var _press_command := false               # command button (else selection button)
var _press_shift := false                 # Shift when pressing: change the group, only show the path
var _press_closed_menu := false           # this click closed the unit menu
var _menu_closed_frame := -1              # frame in which a click last closed the unit menu
var dragging := false
var _press_cell := Vector2i.ZERO
var _press_screen := Vector2.ZERO
var drag_from := Vector2.ZERO            # map pixels
var drag_to := Vector2.ZERO
## After "End Turn" until your next own turn: selecting and looking yes, commands no
var orders_locked := false:
	set(value):
		orders_locked = value
		if value:
			transfer_source = null
			unload_carrier = null
			if site_builder:
				end_site(true)
## Transfer mode ("x-fer" chosen): this unit gives, else null. Ends with the transfer,
## a right click beside it, Esc or when another unit is selected.
## Reloading and repairing (truck) work the same: transfer_action says which of the three – these
## stay in the mode after the click.
var transfer_source: UnitState
var transfer_action := UnitActions.Id.XFER
## Unloading ("Activate" in the storage dialog): this unit comes out of this transporter onto the clicked
## cell beside it. Ends with the click, Esc or another selection.
var unload_carrier: UnitState:
	set(value):
		unload_carrier = value
		_layer.redraw()                                  # markers on or gone
var unload_unit: UnitState
## Construction site mode (after "Done" in the build menu): this builder chooses the spot, else null.
## The tape follows the mouse by the rules of the original (Construction.site_toward).
var site_builder: UnitState
var _tape_cell := Vector2i(-1, -1)
var _tape := Sprite2D.new()
var _hovered: UnitState
var _hover_cell := Vector2i(-1, -1)

@onready var _layer: UnitLayer = get_parent()
var _match: MatchState:
	get:
		return _layer.match_state


func _ready() -> void:
	_tape.z_index = UnitLayer.AIR_Z + 1        # tape above all units
	_tape.hframes = 2                          # frame 0: barrier tape, frame 1: construction site (part C)
	_tape.hide()
	add_child(_tape)


## A unit disappears (out of sight or destroyed): no longer under the mouse.
func forget(state: UnitState) -> void:
	if state == _hovered:
		_hovered = null
		hover_changed.emit(null)


## Choose the construction site: tape at the first possible spot (cell, checked before) and then let it
## follow the mouse. Ends with the click into the tape, Esc, another selection or "End Turn".
func start_site(builder: UnitState, cell: Vector2i) -> void:
	transfer_source = null
	site_builder = builder
	var large := not builder.build_path and UnitDatabase.get_unit(builder.build_unit).size > 1
	_tape.texture = SiteView.LARGE_TAPE if large else SiteView.SMALL_TAPE
	_move_tape(cell)
	_tape.show()
	update_cursor()


func _move_tape(cell: Vector2i) -> void:
	_tape_cell = cell
	var size := _tape.texture.get_height() / Unit.FRAME_SIZE
	_tape.position = _match.map.cell_center(cell, size)


func end_site(cancelled: bool) -> void:
	var builder := site_builder
	site_builder = null
	_tape.hide()
	update_cursor()
	if cancelled:
		site_cancelled.emit(builder)


## Pull the tape towards the mouse (only onto valid spots) – returns whether the mouse now lies in the tape.
func _follow_tape() -> bool:
	var target := Construction.site_toward(site_builder, _tape_cell, _hover_cell)
	if target != Construction.NO_SITE and target != _tape_cell \
			and Construction.can_place(_match, site_builder.build_unit, target, site_builder):
		_move_tape(target)
	return Construction.in_tape(site_builder, _tape_cell, _hover_cell)


## "x-fer", "Reload" or "Repair" in the unit menu: target mode on, the second time off again
## (as in the original).
func start_transfer(unit: UnitState, action := UnitActions.Id.XFER) -> void:
	transfer_source = null if transfer_source == unit and transfer_action == action else unit
	transfer_action = action
	update_cursor()


func _unhandled_input(event: InputEvent) -> void:
	if _match == null:
		return
	for i in range(1, SavedGroups.GROUP_KEYS + 1):             # freely assignable (KeyBindings); Ctrl saves the group
		if event.is_action_pressed("group_%d" % i):
			_layer.group_store.key_pressed(i, event is InputEventWithModifiers and event.ctrl_pressed)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseMotion:
		_update_hover()
		_update_drag(event)
		return
	if event is InputEventKey and event.keycode == KEY_SHIFT:
		update_cursor()                       # pointer switches to "show path"
		return
	if _pressing and event is InputEventMouseButton and not event.pressed \
			and event.button_index == _press_button:
		_release_select()
		get_viewport().set_input_as_handled()
		return
	if (transfer_source or unload_carrier) and event.is_action_pressed("ui_cancel"):
		transfer_source = null
		unload_carrier = null
		update_cursor()
		get_viewport().set_input_as_handled()
		return
	if site_builder and event.is_action_pressed("ui_cancel"):
		end_site(true)
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventMouseButton and event.pressed):
		return
	var controls := Settings.controls
	var is_command: bool = event.button_index == controls.command_button
	var is_select: bool = event.button_index == controls.select_button
	_press_closed_menu = _menu_closed_frame == Engine.get_process_frames()
	if event.button_index == controls.menu_button:
		_menu_click(_layer.map_view.get_hovered_cell())
		get_viewport().set_input_as_handled()
		return
	if not is_command and not is_select:
		return
	var cell := _layer.map_view.get_hovered_cell()
	get_viewport().set_input_as_handled()
	# modes first – they react to the command click; a selection click selects as usual
	# (another selection ends the mode).
	if is_command:
		if site_builder:                           # construction site: click into the tape, nothing beside it
			if Construction.in_tape(site_builder, _tape_cell, cell):
				var builder := site_builder
				var site := _tape_cell
				end_site(false)
				site_clicked.emit(builder, site)
			return
		if can_exit_to(cell):                     # finished builder: out onto the "out" marker
			exit_requested.emit(_layer.selected, cell)
			return
		if unload_carrier:                         # unloading: click on the cell beside it, else end
			var carrier := unload_carrier
			unload_carrier = null
			update_cursor()
			if _match.logistics.can_unload(carrier, unload_unit, cell):
				_layer.actions.unload_from(carrier, unload_unit, cell)
			return
		if await _mode_click(cell):
			return
	_pressing = true                               # click or frame? Releasing decides
	dragging = false
	_press_button = event.button_index
	_press_command = is_command
	_press_shift = event.shift_pressed
	_press_cell = cell
	_press_screen = event.position
	drag_from = _layer.map_view.get_local_mouse_position()
	drag_to = drag_from


## Click in target mode – true if it was handled here.
func _mode_click(cell: Vector2i) -> bool:
	# Target mode (X-FER, load, reload, repair, steal, disable) stays active after carrying out, as in the
	# original – until the button is pressed again, another unit is selected or there is a right click
	# into empty space. A click without a matching target works as usual (move, select …).
	# Only "Enter" ends with every click (original enter_mode).
	if transfer_source and transfer_action == UnitActions.Id.ATTACK:
		if cell in transfer_source.occupied_cells():
			return false                           # on itself: normal click (menu …)
		if orders_locked:
			return true
		if _match.combat.can_fire_at_cell(transfer_source, cell):
			await _layer.actions.shoot_cell(transfer_source, cell)  # the mode stays (original targeting_mode)
		else:
			transfer_source = null                 # out of range or no shot: the mode ends
		if transfer_source and transfer_source not in _match.units:
			transfer_source = null
		update_cursor()
		return true
	var target := _transfer_target_in(_match.units_at(cell)) if transfer_source else null
	if transfer_source and (target or transfer_action == UnitActions.Id.ENTER):
		var source := transfer_source
		if transfer_action == UnitActions.Id.ENTER or (target and transfer_action == UnitActions.Id.XFER):
			transfer_source = null             # original: normal pointer again after the X transfer
		update_cursor()
		if target and transfer_action == UnitActions.Id.XFER:
			transfer_requested.emit(source, target)
		elif target and transfer_action == UnitActions.Id.LOAD:
			_layer.actions.board(source, target)
		elif target and transfer_action == UnitActions.Id.ENTER:
			_layer.actions.board(target, source)
		elif target and transfer_action in [UnitActions.Id.DISABLE, UnitActions.Id.STEAL]:
			_match.infiltration.sabotage(source, target, transfer_action == UnitActions.Id.STEAL)
			_layer.redraw()
			if source in _match.units:
				await _layer.actions.react_to(source)    # failed and detected: enemies may shoot
		elif target:
			_layer.actions.service(source, target, transfer_action)
		if transfer_source and transfer_source not in _match.units:
			transfer_source = null             # the source is gone (e.g. infiltrator caught)
		update_cursor()
		return true
	return false


## Mouse moved with the button held: from DRAG_START pixels on a frame is dragged.
func _update_drag(event: InputEventMouseMotion) -> void:
	if not _pressing:
		return
	if not (event.button_mask & (1 << (_press_button - 1))):   # the release did not reach us (HUD)
		_release_select()
		return
	if not dragging and event.position.distance_to(_press_screen) > DRAG_START:
		dragging = true
	if dragging:
		drag_to = _layer.map_view.get_local_mouse_position()
		_layer.overlay.queue_redraw()


func _release_select() -> void:
	_pressing = false
	if dragging:
		dragging = false
		_select_in_rect(Rect2(drag_from, Vector2.ZERO).expand(drag_to))
		_layer.overlay.queue_redraw()
	elif _press_command:
		_command_click(_press_cell)
	else:
		_select_click(_press_cell)


## Frame released (original Access_MultiSelect): own mobile units whose cell lies at
## least a quarter inside (16 of 64 pixels), row by row. The one already selected
## stays the lead unit if it is inside, else the first. None in the frame: the selection stays.
func _select_in_rect(rect: Rect2) -> void:
	var size := _match.map.cell_size
	var margin := size / 4.0
	var first := Vector2i(floori((rect.position.x + margin) / size), floori((rect.position.y + margin) / size))
	var last := Vector2i(floori((rect.end.x - margin) / size), floori((rect.end.y - margin) / size))
	var limit := Settings.group_limit
	var found: Array[UnitState] = []
	var cells := Rect2i(first, last - first + Vector2i.ONE)
	if _layer.selected and _layer.selected.team == _layer.player_team and _layer.selected.data.is_mobile() and cells.has_point(_layer.selected.cell):
		found.append(_layer.selected)                     # counts as the first (original: parent)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for unit in _match.units_at(Vector2i(x, y)):
				if unit.team == _layer.player_team and unit.data.is_mobile() and unit not in found \
						and (limit == 0 or found.size() < limit):
					found.append(unit)
	if found.is_empty():
		return
	_layer.select_group(found, found[0])


## Road, platform, connector: lie on the ground and are driven over.
func _is_floor(unit: UnitState) -> bool:
	return unit.data.ground_cover or unit.data.connector


## What can be selected on the cell, from the top: aircraft, ground unit – only when nothing else
## stands there: the connector, else the platform, else the road (original: ground cover last).
func _selectable_at(cell: Vector2i) -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit in _visible_at(cell):
		if not unit.data.ground_cover and not unit.data.connector:
			result.append(unit)
	if result.is_empty():                          # connector before platform before road
		var below := _match.connector_at(cell)
		if below == null or not _layer.shown(below):
			below = _match.cover_at(cell)
		if below and _layer.shown(below):
			result.append(below)
	return result


## What the player sees on the cell (from the top) – enemies out of sight are missing.
func _visible_at(cell: Vector2i) -> Array[UnitState]:
	return _match.units_at(cell).filter(_layer.shown)


## Unit on the cell like MatchState.unit_at, but only what the player sees.
func _visible_unit_at(cell: Vector2i) -> UnitState:
	for unit in _visible_at(cell):
		if not _is_floor(unit):
			return unit
	return null


## Selection click: select the unit on the cell. If an aircraft stands above a ground unit,
## the next click selects the one below, then the top one again. Original layout: select the topmost,
## if it is already selected, the info screen; into empty space only the target mode ends.
func _select_click(cell: Vector2i) -> void:
	var picks := _selectable_at(cell)
	var index := picks.find(_layer.selected)
	var menu_on := Settings.controls.menu_on
	if menu_on == ControlScheme.MenuOn.SELECT_ON_OWN and not picks.is_empty():
		_menu_click(cell)
	elif menu_on == ControlScheme.MenuOn.COMMAND_AGAIN and index == 0:
		info_requested.emit(_layer.selected)
	elif menu_on == ControlScheme.MenuOn.COMMAND_AGAIN and not picks.is_empty():
		_pick(picks[0])
	elif index >= 0 and index < picks.size() - 1:
		_layer.select(picks[index + 1])
	elif not picks.is_empty():
		_layer.select(picks[0])
	elif Settings.controls.select_empty_deselects:
		_layer.select(null)
	else:                                          # original: into empty space only ends target modes
		transfer_source = null
		unload_carrier = null
		if site_builder:
			end_site(true)
		update_cursor()


## Select a unit and, if it is your own, open its menu (context layout, own menu button).
func _menu_click(cell: Vector2i) -> void:
	var picks := _selectable_at(cell)
	if picks.is_empty():
		return
	var pick: UnitState = _layer.selected if _layer.selected in picks else picks[0]
	if pick == _layer.selected and _press_closed_menu:
		return                                 # the same click just closed its menu: menu open/closed
	if pick != _layer.selected:
		_layer.select(pick)
	if pick.team == _layer.player_team and not _is_floor(pick) and not orders_locked:
		menu_requested.emit(pick)


## Select. Original: own buildings open their menu right away (GameManager_UnitSelect).
func _pick(unit: UnitState) -> void:
	_layer.select(unit)
	if Settings.controls.menu_on == ControlScheme.MenuOn.COMMAND_AGAIN and unit.team == _layer.player_team \
			and not unit.data.is_mobile() and not _is_floor(unit) and not orders_locked:
		menu_requested.emit(unit)


## Shift + own unit (original GameManager_UpdateSelection): adds it to the selection's group
## or takes it out again. Adding only if both are mobile and currently accept commands.
func _toggle_group_member(unit: UnitState) -> void:
	var members: Array[UnitState] = []
	if _layer.group.size() > 1:
		members.assign(_layer.group)
	else:
		members.append(_layer.selected)
	if unit in members:
		if members.size() < 2:
			return
		members.erase(unit)
		if unit == _layer.selected:
			_layer.select_group(members, members[0])  # the lead unit leaves: the next one leads
			return
	elif not unit.data.is_mobile() or not _can_command(_layer.selected) or not _can_command(unit) \
			or (Settings.group_limit > 0 and members.size() >= Settings.group_limit):
		return
	else:
		members.append(unit)
	_layer.group.clear()
	if members.size() > 1:
		_layer.group.assign(members)
	_layer.redraw()


## Command click: what the mouse pointer shows – attack an enemy, move there; on an own
## unit menu or selection depending on the layout. With Shift: change the group or only show the path.
func _command_click(cell: Vector2i) -> void:
	var controls := Settings.controls
	var picks := _selectable_at(cell)
	var clicked: UnitState = picks[0] if not picks.is_empty() else null
	var own := clicked != null and clicked.team == _layer.player_team
	var floor := clicked != null and _is_floor(clicked)   # it is driven over – no menu, no selection
	var target := _target_in(_visible_at(cell))
	if _press_shift and own and not floor and _layer.selected and _layer.selected.team == _layer.player_team and not orders_locked:
		_toggle_group_member(clicked)
	elif target:
		_attack(target)                            # an enemy the selection may hit
	elif own and not floor and clicked == _layer.selected and controls.menu_on == ControlScheme.MenuOn.COMMAND_AGAIN:
		# original GameManager_ClickUnit: menu open; if it was open or it has none: the next one on the cell
		if not _press_closed_menu and not orders_locked and not UnitActions.available(_layer.selected, _match).is_empty():
			menu_requested.emit(_layer.selected)
		elif picks.size() > 1:
			_layer.select(picks[1])
	elif own and not floor and controls.menu_on == ControlScheme.MenuOn.COMMAND_ON_OWN:
		if not orders_locked:
			if clicked != _layer.selected:
				_layer.select(clicked)
			menu_requested.emit(clicked)
	elif own and not floor and clicked != _layer.selected and controls.command_selects \
			and not (controls.menu_on == ControlScheme.MenuOn.SELECT_ON_OWN and _layer.selected in picks):
		_pick(clicked)                             # original: hand pointer over an own unit
	elif controls.menu_on == ControlScheme.MenuOn.SELECT_ON_OWN and _layer.selected in picks and picks.size() > 1:
		_layer.select(picks[(picks.find(_layer.selected) + 1) % picks.size()])   # Modern: cycle through the stack
	elif _layer.selected and clicked != null and not own and not floor and _match.blocker(_layer.selected, cell) == clicked:
		if controls.command_selects:
			_layer.select(clicked)                        # an enemy that cannot be hit: only select
	elif _can_command(_layer.selected):
		_move_selected(cell, _press_shift)
	elif controls.command_selects and clicked != null and clicked != _layer.selected:
		_pick(clicked)                             # nothing to command (e.g. building selected): select


## Right click on the minimap (original): the selection moves there, with Shift only show the path.
func minimap_command(cell: Vector2i, plan: bool) -> void:
	if _can_command(_layer.selected) and site_builder == null and transfer_source == null and unload_carrier == null:
		_move_selected(cell, plan)


## Move command for the selection. plan: only show the path (original Shift + click) – the unit
## only moves on the next click without Shift or with the started paths.
func _move_selected(cell: Vector2i, plan := false) -> void:
	if _layer.group.size() > 1:
		_group_move(cell, plan)
	elif _match.order_move(_layer.selected, cell):
		if not plan:
			_layer.view_of(_layer.selected).drive(_match)       # runs in the background (await)
		_layer.redraw()
		update_cursor()
	elif _match.map.has_cell(cell) and cell != _layer.selected.cell and _layer.selected not in _selectable_at(cell):
		# click on the own area (e.g. the constructor's construction site) is no move command: no message
		# target occupied: "Path blocked", else (terrain, unreachable): "No path to the target"
		Announcer.say(&"path_blocked" if _visible_unit_at(cell) else &"no_path")


## Move a group: to the target and onto the cells around it, at the speed of the slowest.
func _group_move(cell: Vector2i, plan := false) -> void:
	var started := _match.order_group_move(_layer.selected, _layer.group, cell)
	if started.is_empty():
		if _match.map.has_cell(cell) and cell != _layer.selected.cell and _layer.selected not in _selectable_at(cell):
			Announcer.say(&"path_blocked" if _visible_unit_at(cell) else &"no_path")
		return
	if not plan:
		for unit in started:
			_layer.view_of(unit).drive(_match)           # all at the same time, in the background
	_layer.redraw()
	update_cursor()


## A click beside the unit menu closed it.
func note_menu_closed() -> void:
	_menu_closed_frame = Engine.get_process_frames()


## Who carries out a command: the group (all that currently accept commands) or the selection –
## also an armed own building (gun turret …), but that can only shoot.
func _commanded() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit in (_layer.group if _layer.group.size() > 1 else [_layer.selected]):
		if _can_command(unit) or _can_fire_from_place(unit):
			result.append(unit)
	return result


## First enemy on the cell (from the top) that the selection – in a group any member – may hit.
## So a tank below an enemy aircraft can still be attacked.
func _target_in(stack: Array[UnitState]) -> UnitState:
	var attackers := _commanded()
	for unit in stack:
		for attacker in attackers:
			if _match.combat.can_target(attacker, unit):
				return unit
	return null


## Click on an enemy: attack order for every unit that may hit it (group: original
## Access_GroupAttackOrder) – in range one shot per click, one after the other; else it moves
## closer individually (without group speed) and shoots on arrival.
func _attack(target: UnitState) -> void:
	var shooters: Array[UnitState] = []
	var ordered := false
	var allowed := false
	for unit in _commanded():
		if not _match.combat.can_target(unit, target):
			continue
		allowed = true
		if not _match.combat.order_attack(unit, target):
			continue
		ordered = true
		if unit.path.is_empty():
			shooters.append(unit)
		else:
			_layer.view_of(unit).drive(_match)
	if allowed and not ordered and _commanded().any(func(u: UnitState) -> bool: return u.data.is_mobile()):
		Announcer.say(&"no_path")                  # target allowed, but no path into range
	_layer.redraw()
	update_cursor()
	for unit in shooters:
		if target not in _match.units:
			break                                  # destroyed: the others keep their shots
		await _layer.actions.shoot(unit, target)


func _update_hover() -> void:
	var cell := _layer.map_view.get_hovered_cell()
	if cell == _hover_cell:
		return
	_hover_cell = cell
	hover_cell_changed.emit(cell)
	var unit := _visible_unit_at(cell)
	if unit != _hovered:
		_hovered = unit
		hover_changed.emit(unit)
	update_cursor()


## Pointer over the map: move target reachable (GO) or not (NO_GO), else the hand.
## Weapons, repairing, refuelling … get their pointers here later.
func update_cursor() -> void:
	var kind := Cursors.Kind.NORMAL
	if site_builder:
		Cursors.set_kind(Cursors.Kind.PLACE if _follow_tape() else Cursors.Kind.NO_GO)
		return
	if waits_for_exit():
		var over_unit := _match.unit_at(_hover_cell) != null
		Cursors.set_kind(Cursors.Kind.ACTIVATE if can_exit_to(_hover_cell)
				else (Cursors.Kind.NORMAL if over_unit else Cursors.Kind.NO_GO))
		return
	if unload_carrier:
		Cursors.set_kind(Cursors.Kind.ACTIVATE if _match.logistics.can_unload(unload_carrier, unload_unit, _hover_cell)
				else Cursors.Kind.NO_GO)
		return
	if transfer_source:
		var stack := _match.units_at(_hover_cell)
		if transfer_action in [UnitActions.Id.DISABLE, UnitActions.Id.STEAL]:
			var steal := transfer_action == UnitActions.Id.STEAL
			var victim := _transfer_target_in(stack)
			if victim:
				Cursors.show_chance(Cursors.Kind.STEAL if steal else Cursors.Kind.DISABLE,
						_match.infiltration.sabotage_chance(transfer_source, victim, steal))
				return
		elif transfer_action == UnitActions.Id.ENTER:
			Cursors.set_kind(Cursors.Kind.GO if _transfer_target_in(stack) else Cursors.Kind.NO_GO)
			return
		elif transfer_action == UnitActions.Id.ATTACK:
			if _hover_cell not in transfer_source.occupied_cells():
				if not _match.combat.can_fire_at_cell(transfer_source, _hover_cell):
					Cursors.set_kind(Cursors.Kind.NO_GO)
					return
				var known := _match.combat.cell_target(transfer_source, _hover_cell)
				if known:                          # visible enemy: pointer with a damage bar
					Cursors.show_attack(known.hit_points, _match.combat.damage(transfer_source, known), known.data.hit_points)
				else:
					Cursors.set_kind(Cursors.Kind.ATTACK)
				return
		else:
			var mode := {UnitActions.Id.XFER: Cursors.Kind.XFER, UnitActions.Id.RELOAD: Cursors.Kind.RELOAD,
					UnitActions.Id.REPAIR: Cursors.Kind.REPAIR, UnitActions.Id.LOAD: Cursors.Kind.LOAD}[transfer_action] as Cursors.Kind
			if _transfer_target_in(stack):
				Cursors.set_kind(mode)
				return
		# no matching target under the pointer: the normal pointer (move, hand …), the mode stays
	var target := _target_in(_visible_at(_hover_cell))
	if target:
		# Enemy: attack pointer with a damage bar – in a group the damage of all that can shoot
		# now –, else "out of range/no shot"
		var total := 0
		for attacker in _commanded():
			if _match.combat.can_fire_at(attacker, target):
				total += _match.combat.damage(attacker, target)
		if total > 0:
			Cursors.show_attack(target.hit_points, total, target.data.hit_points)
			return
		kind = Cursors.Kind.ATTACK_FAR
	elif _can_command(_layer.selected) and _match.map.has_cell(_hover_cell) \
			and not _visibly_blocked(_layer.selected, _hover_cell):
		# free on its own level (as far as known) – an aircraft also flies over ground units
		var reachable := not _match.pathfinder.find_path(_layer.selected, _hover_cell).is_empty()
		kind = Cursors.Kind.NO_GO if not reachable \
				else Cursors.Kind.WAY if Input.is_key_pressed(KEY_SHIFT) else Cursors.Kind.GO
	Cursors.set_kind(kind)


## Does something the unit's team knows about stand there on the unit's level?
func _visibly_blocked(unit: UnitState, cell: Vector2i) -> bool:
	var other := _match.blocker(unit, cell)
	return other != null and _match.visibility.knows(unit.team, other)


## Is an own, finished builder selected that still stands in its construction site?
func waits_for_exit() -> bool:
	return _layer.selected != null and _layer.selected.team == _layer.player_team and not orders_locked \
			and _layer.selected.order == UnitState.Order.BUILD_DONE


func can_exit_to(cell: Vector2i) -> bool:
	return waits_for_exit() and _match.builders.can_exit(_layer.selected, cell)


## First own unit in the stack the transfer source can give to (or reload
## or repair).
func _transfer_target_in(stack: Array[UnitState]) -> UnitState:
	for unit in stack:
		match transfer_action:
			UnitActions.Id.RELOAD:
				if _match.logistics.can_reload(transfer_source, unit):
					return unit
			UnitActions.Id.REPAIR:
				if _match.logistics.can_repair(transfer_source, unit):
					return unit
			UnitActions.Id.LOAD:
				if _match.logistics.can_load(transfer_source, unit):
					return unit
			UnitActions.Id.ENTER:
				if _match.logistics.can_load(unit, transfer_source):
					return unit
			UnitActions.Id.DISABLE, UnitActions.Id.STEAL:
				if _match.infiltration.can_sabotage(transfer_source, unit, transfer_action == UnitActions.Id.STEAL):
					return unit
			_:
				if _match.logistics.is_transfer_target(transfer_source, unit):
					return unit
	return null


## "Activate" in the storage dialog: now choose the cell beside it. The air transport drops right below
## itself (original: it lands where it stands).
func start_unload(carrier: UnitState, cargo: UnitState) -> void:
	if carrier != _layer.selected:
		_layer.select(carrier)
	if _match.logistics.air_carrier(carrier):
		if _match.logistics.can_unload(carrier, cargo, carrier.cell):
			_layer.actions.unload_from(carrier, cargo, carrier.cell)
		return
	transfer_source = null
	unload_carrier = carrier
	unload_unit = cargo
	_layer.redraw()
	update_cursor()


## Own armed building that currently accepts a fire order.
func _can_fire_from_place(unit: UnitState) -> bool:
	return unit != null and unit.team == _layer.player_team and not unit.data.is_mobile() and unit.data.weapon != null \
			and not orders_locked and not _layer.view_of(unit).is_firing


func _can_command(unit: UnitState) -> bool:
	return unit != null and unit.team == _layer.player_team and unit.data.is_mobile() and not orders_locked \
			and unit.order != UnitState.Order.CLEARING \
			and not _layer.view_of(unit).is_moving and not _layer.view_of(unit).is_firing
