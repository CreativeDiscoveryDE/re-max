class_name UnitLayer
extends Node2D
## Display of all units of the match: one Unit node per UnitState, sight (show and hide),
## change of team, connector pieces, bridges and the selection (lead unit and group).
## Which units exist and where they stand is known by MatchState. The other tasks have their own
## child nodes (in game_world.tscn), reachable via the fields below:
##   unit_input      clicks, frame, mouse pointer, target modes (transfer, unloading, construction site)
##   actions         play commands with animation (shot, return fire, loading/unloading …)
##   overlay         draw above the units (selection, path, circles, markers)
##   site_view       construction sites (cones, tape, slab, signs)
##   seen_buildings  remembered enemy buildings in the fog
##   group_store     saved groups (CTRL+digit)

## The selection changed (null = none)
signal selection_changed(unit: UnitState)
## Group recalled twice quickly: the camera should go to it (map point)
signal focus_requested(point: Vector2)

const UNIT_SCENE := preload("res://scenes/units/unit.tscn")
const GROUND_Z := 1                                 # drawing layer of vehicles and ships
const BRIDGE_UP_Z := 2                              # raised bridge: above the ship below
const CONNECTOR_Z := 3                              # connector: above vehicles and bridge, below aircraft
const STEALTH_UNITS := ["submarine", "personnel_carrier", "infiltrator"]
const AIR_Z := 4                                    # drawing layer of the aircraft

## Parts of the unit display (child nodes in game_world.tscn)
@onready var unit_input: UnitInput = $UnitInput
@onready var group_store: SavedGroups = $SavedGroups
@onready var actions: ActionPlayer = $ActionPlayer
@onready var overlay: UnitOverlay = $UnitOverlay
@onready var site_view: SiteView = $SiteView
@onready var seen_buildings: SeenBuildings = $SeenBuildings

## Team of the player at this computer – only its units accept commands
@export var player_team := 0

var selected: UnitState
## Group selected with the frame (original Access_MultiSelect): selected is the lead unit –
## it shows the info panel, the command follows it. Empty if only one is selected.
var group: Array[UnitState] = []
var _platform_layer := Node2D.new()       # water platforms – at the very bottom
var _road_layer := Node2D.new()           # roads – above platforms, below everything else

var _match: MatchState
var _map_view: WorldMap
## For the child nodes: the match and the map
var match_state: MatchState:
	get:
		return _match
var map_view: WorldMap:
	get:
		return _map_view
var _views := {}                          # UnitState -> Unit (node)


## New units in the match get their node automatically – whether landed,
## built or (later) loaded from a save game.
func setup(state: MatchState, world_map: WorldMap) -> void:
	_match = state
	_map_view = world_map
	_match.unit_added.connect(_on_unit_added)
	_match.unit_moved.connect(func(_u, _from, _to): redraw())
	_match.unit_changed.connect(_on_unit_changed)
	_match.unit_removed.connect(_on_unit_removed)
	_match.visibility.spotted.connect(_on_sight_changed)
	_match.visibility.hidden.connect(_on_sight_changed)
	_match.mine_exploded.connect(actions.on_mine_exploded)
	_match.unit_team_changed.connect(_on_unit_team_changed)
	# Drawing layers: children are drawn in their order, the units are added after them.
	# What lies above (path, selection, tape) has a higher z_index.
	add_child(_platform_layer)                 # first = at the very bottom
	add_child(_road_layer)
	move_child(site_view, _road_layer.get_index() + 1)   # construction sites: before the units = drawn below them
	move_child(seen_buildings, site_view.get_index() + 1)   # remembered buildings: above the construction sites, below the units
	_match.visibility.coverage_changed.connect(seen_buildings.on_coverage_changed)
	seen_buildings.update_option()
	overlay.z_index = AIR_Z + 1                # above all units
	MapOptions.changed.connect(func(option: String, _on: bool):
		if option in ["scan", "range"]:
			redraw())


func _on_unit_added(state: UnitState) -> void:
	var unit: Unit = UNIT_SCENE.instantiate()
	if state.data.ground_cover:                # road, platform: into their layer below everything
		(_road_layer if state.unit_id == Construction.ROAD else _platform_layer).add_child(unit)
	else:
		add_child(unit)
	unit.terrain_at = _match.pathfinder.terrain_at
	unit.before_step = _before_step
	unit.setup(state, _match.map)
	unit.move_finished.connect(actions.on_move_finished)
	unit.after_step = actions.react_to
	if state.data.target_class() == "air":
		unit.z_index = GROUND_Z if state.landed else AIR_Z   # aircraft above everything on the ground
	elif state.data.is_mobile():
		unit.z_index = GROUND_Z                    # vehicles above buildings, roads and slabs
	elif state.data.connector:
		unit.z_index = CONNECTOR_Z
	_views[state] = unit
	unit.visible = shown(state)
	site_view.update(state)                        # loaded save game: show the construction site
	_refresh_connections(state)
	_lift_bridge_at(state.cell)                # loaded save game: ship below the bridge


## Does the player see this unit? Enemies only within own sight (fog of war).
func shown(state: UnitState) -> bool:
	return _match.sees(player_team, state)


## An enemy comes into sight or disappears: show or hide it. If the selection or the
## unit under the mouse disappears, it is no longer selected.
func _on_sight_changed(team: int, state: UnitState) -> void:
	if not _views.has(state):
		return
	if team == player_team:
		seen_buildings.update(state)
	if team == player_team:
		_show_unit(state)
	if _match.visibility.stealth_kind(state) != "" or state.unit_id in STEALTH_UNITS:
		_views[state].refresh()                    # discovered/hidden: different image


func _show_unit(state: UnitState) -> void:
	var on := shown(state)
	_views[state].visible = on
	if site_view.nodes.has(state):
		site_view.nodes[state].visible = on
	if on:
		return
	if state == selected:
		select(null)
	elif state in group:
		group.erase(state)
	unit_input.forget(state)
	redraw()


## Show and hide all afresh (console /allvisible).
func refresh_sight() -> void:
	for state: UnitState in _views:
		_show_unit(state)


## Stolen: new team colour; if it belonged to the player and was selected, it no longer is.
func _on_unit_team_changed(state: UnitState) -> void:
	if _views.has(state):
		_views[state].update_team()
		_show_unit(state)
	if state.team != player_team:
		if state == selected:
			select(null)
		group.erase(state)
	redraw()


func _on_unit_removed(state: UnitState) -> void:
	if state == selected:
		select(null)
	elif state in group:
		group.erase(state)
		if group.size() < 2:
			group.clear()
	group_store.forget(state)
	unit_input.forget(state)
	var view: Unit = _views[state]
	# (the view is already hidden here – it was visible if the player has the cell in view)
	var seen := state.team == player_team or _match.visibility.covers(player_team, state.cell)
	if state.hit_points <= 0 and Unit.dies_animated(state.data) and seen:   # also in the middle of a move
		view.die()                                 # infantry: own death frames, no explosion
	else:
		view.dispose()
	_views.erase(state)
	site_view.update(state)
	_refresh_connections(state)
	redraw()


## Before every move step: if a ship drives below a bridge, the bridge rises first (the ship waits);
## once it has left a bridge, the bridge lowers again (original Access + ORDER_STATE_ELEVATE/LOWER).
## Raised it lies above the ship, lowered back on the ground.
func _before_step(state: UnitState, from: Vector2i) -> void:
	if state.data.movement == null or state.data.movement.terrain != MovementData.TerrainType.WATER:
		return
	var left := _match.bridge_at(from)
	if left and _views.has(left):
		_lower_bridge(view_of(left))
	var bridge := _match.bridge_at(state.cell)
	if bridge and _views.has(bridge):
		var view := view_of(bridge)
		view.z_index = BRIDGE_UP_Z
		await view.move_lift(true)


## If a ship stands below a bridge on the cell, the bridge is fully up at once (without animation) –
## e.g. after loading a save game.
func _lift_bridge_at(cell: Vector2i) -> void:
	var bridge := _match.bridge_at(cell)
	if bridge == null or not _views.has(bridge):
		return
	for unit in _match.units_at(cell):
		if unit.data.movement and unit.data.movement.terrain == MovementData.TerrainType.WATER:
			var view := view_of(bridge)
			view.z_index = BRIDGE_UP_Z
			view.set_lift_top()
			return


func _lower_bridge(view: Unit) -> void:
	await view.move_lift(false)
	if view.lift == 0:
		view.z_index = 0


## Reset the connector pieces of the unit and its neighbours (built, destroyed, built over).
func _refresh_connections(state: UnitState) -> void:
	if state.data.is_mobile() or state.data.connector_frame <= 0:
		return
	var seen := {}
	for cell in state.occupied_cells():
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var other := _match.connectable_at(cell + Vector2i(dx, dy), state.team)
				if other and not seen.has(other) and _views.has(other):
					seen[other] = true
					view_of(other).set_connections(_match.connection_mask(other))


func _on_unit_changed(state: UnitState) -> void:
	view_of(state).refresh()
	site_view.update(state, true)
	redraw()
	if state == selected:
		unit_input.update_cursor()


## Node of a unit.
func view_of(state: UnitState) -> Unit:
	return _views.get(state)


func select(state: UnitState) -> void:
	if state != unit_input.transfer_source:
		unit_input.transfer_source = null
	if state != unit_input.unload_carrier:
		unit_input.unload_carrier = null
	if unit_input.site_builder and state != unit_input.site_builder:
		unit_input.end_site(true)
	if selected:
		view_of(selected).set_selected(false)
	selected = state
	group.clear()
	if selected:
		view_of(selected).set_selected(true)
	selection_changed.emit(state)
	if state and state.team == player_team:
		Announcer.unit_status(state)           # "Ammo low", "Surveying" … as in the original
	redraw()
	unit_input.update_cursor()


## Select several units as a group, leader leads (shows the info panel).
func select_group(units: Array[UnitState], leader: UnitState) -> void:
	select(leader)
	if units.size() < 2:
		return
	group = units.duplicate()
	redraw()


## Redraw selection, path and markers (after every change visible there).
func redraw() -> void:
	queue_redraw()
	overlay.queue_redraw()


