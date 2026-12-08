class_name UnitActions
extends RefCounted
## Commands in the unit menu. Which ones a unit has follows from its components
## and its state – not from a list per type. Carried out via
## MatchState.perform(), so that later the AI can use the same commands as well.
##
## So far: AUTO (survey), STOP, START, SENTRY, DONE (done for this turn),
## CLEAR (bulldozer clears scrap – in the original "Remove"/"Del"), XFER (hand over raw material, fuel,
## gold – only switches the display's transfer mode on, MatchState.transfer carries it out),
## BUILD (open the build menu – constructor, engineer; the choice is remembered by MatchState.choose_build),
## ALLOCATE (allocation menu of the mine – only opens the display, MatchState.allocate changes).
## More come with their abilities: BUILD, ALLOCATE, X-FER, ENTER …

enum Id { AUTO, STOP, START, SENTRY, DONE, CLEAR, XFER, BUILD, ALLOCATE, RELOAD, REPAIR, ACTIVATE, LOAD, BUY_UPGRADE,
		UPGRADE, UPGRADE_ALL, RESEARCH, PLACE_MINE, REMOVE_MINE, DISABLE, STEAL, SELF_DESTRUCT, ENTER, ATTACK,
		LAUNCH }

const LABELS := {
	Id.AUTO: "ACTION_AUTO",
	Id.STOP: "ACTION_STOP",
	Id.START: "ACTION_START",
	Id.SENTRY: "ACTION_SENTRY",
	Id.DONE: "ACTION_DONE",
	Id.CLEAR: "ACTION_CLEAR",
	Id.XFER: "ACTION_XFER",
	Id.BUILD: "ACTION_BUILD",
	Id.ALLOCATE: "ACTION_ALLOCATE",
	Id.RELOAD: "ACTION_RELOAD",
	Id.REPAIR: "ACTION_REPAIR",
	Id.ACTIVATE: "ACTION_ACTIVATE",
	Id.LOAD: "ACTION_LOAD",
	Id.BUY_UPGRADE: "ACTION_BUY_UPGRADE",
	Id.UPGRADE: "ACTION_UPGRADE",
	Id.UPGRADE_ALL: "ACTION_UPGRADE_ALL",
	Id.RESEARCH: "ACTION_RESEARCH",
	Id.PLACE_MINE: "ACTION_PLACE_MINE",
	Id.REMOVE_MINE: "ACTION_REMOVE_MINE",
	Id.DISABLE: "ACTION_DISABLE",
	Id.STEAL: "ACTION_STEAL",
	Id.SELF_DESTRUCT: "ACTION_SELF_DESTRUCT",
	Id.ENTER: "ACTION_ENTER",
	Id.ATTACK: "ACTION_ATTACK",
	Id.LAUNCH: "ACTION_LAUNCH",
}

## Digit per command (original, ReadMe "Advanced Hot Keys"); attack (3) and manual (4) do not exist here
const DIGITS := {
	Id.ACTIVATE: 1, Id.ALLOCATE: 1, Id.AUTO: 1, Id.BUILD: 1, Id.LAUNCH: 1, Id.BUY_UPGRADE: 1, Id.DISABLE: 1, Id.PLACE_MINE: 1,
	Id.RELOAD: 1, Id.REPAIR: 1, Id.RESEARCH: 1, Id.CLEAR: 1,
	Id.LOAD: 2, Id.START: 2, Id.STEAL: 2,
	Id.XFER: 3, Id.ATTACK: 3,
	Id.ENTER: 5, Id.UPGRADE: 5,
	Id.UPGRADE_ALL: 6,
	Id.STOP: 7,
	Id.SENTRY: 8,
	Id.DONE: 9,
	Id.REMOVE_MINE: 0, Id.SELF_DESTRUCT: 0,
}


## Commands this unit can carry out right now – in the order of the menu.
## match_state: for commands that depend on the surroundings (scrap below the bulldozer).
static func available(unit: UnitState, match_state: MatchState) -> Array[Id]:
	var list := _commands(unit, match_state)
	if unit.disabled_turns == 0 and not unit.data.is_mobile() and unit.team == match_state.active_team:
		list.append(Id.SELF_DESTRUCT)                   # original: "Del" for every building, at the very bottom
	return list


static func _commands(unit: UnitState, match_state: MatchState) -> Array[Id]:
	var list: Array[Id] = []
	var data := unit.data
	if unit.disabled_turns > 0:
		return list                                     # disabled: no commands
	if unit.unit_id == Infiltration.INFILTRATOR and unit.shots > 0:
		list.append(Id.DISABLE)                         # original: "Stealth" and "Steal" at the very top
		list.append(Id.STEAL)
	if Construction.is_factory(unit.unit_id):              # factory: menu, stop/continue
		if unit.unit_id == Construction.LAUNCH_PAD and unit.order == UnitState.Order.BUILD_DONE \
				and unit.team == match_state.active_team:
			list.append(Id.LAUNCH)                      # rocket stands on the ramp: launch
		if unit.team == match_state.active_team and unit.order != UnitState.Order.BUILD_DONE:
			list.append(Id.BUILD)
		if unit.order == UnitState.Order.BUILDING:
			list.append(Id.STOP if unit.powered else Id.START)
		_add_upgrade(list, unit, match_state)
		return list
	if unit.order == UnitState.Order.BUILDING:
		list.append(Id.STOP)                            # cancel building (original CancelBuilding)
		return list
	if unit.at_site():
		return list                                     # done: drive out first
	if data.ground_cover or data.connector:
		return list                                     # road, platform, connector: no commands
	if unit.team == match_state.active_team and Construction.can_build(unit):
		list.append(Id.BUILD)
	if unit.unit_id == ResearchRules.RESEARCH_CENTER and unit.powered and unit.team == match_state.active_team:
		list.append(Id.RESEARCH)                        # original: "Research" at the running centre
	if unit.unit_id == Economy.REFINERY and unit.team == match_state.active_team:
		list.append(Id.BUY_UPGRADE)                     # original: "Upgrade" at the gold refinery
	if unit.unit_id == Economy.MINE and unit.powered and unit.team == match_state.active_team:
		list.append(Id.ALLOCATE)                        # original: ALLOCATE at the very top
	if Logistics.CARRIERS.has(unit.unit_id) and unit.team == match_state.active_team:
		list.append(Id.ACTIVATE)                        # original: "Activate" and "Load" at the very top
		list.append(Id.LOAD)
	if unit.unit_id in Logistics.RELOADERS:             # original: "Reload" or "Repair" at the very top
		list.append(Id.RELOAD)
	if unit.unit_id in Logistics.REPAIRERS:
		list.append(Id.REPAIR)
	if unit.unit_id in Mines.MINE_LAYERS:           # original: "Place" and "Del" at the very top
		list.append(Id.PLACE_MINE)
		list.append(Id.REMOVE_MINE)
	if match_state.logistics.can_transfer(unit):
		list.append(Id.XFER)
	if data.weapon != null and unit.team == match_state.active_team:
		list.append(Id.ATTACK)                          # original: "Attack" for every unit with a weapon
	if data.is_mobile():
		if unit.order != UnitState.Order.CLEARING:
			list.append(Id.ENTER)                       # original: "Enter" for every mobile unit
		if data.survey > 0 and unit.order != UnitState.Order.AUTO_SURVEY:
			list.append(Id.AUTO)
		if data.clears_rubble and unit.order != UnitState.Order.CLEARING \
				and match_state.rubble_at(unit.cell) != null:
			list.append(Id.CLEAR)
		if not unit.path.is_empty() or unit.order != UnitState.Order.NONE or unit.attack_target:
			list.append(Id.STOP)
		if unit.order != UnitState.Order.SENTRY:
			list.append(Id.SENTRY)
		if unit.order == UnitState.Order.NONE:
			list.append(Id.DONE)
	elif Economy.power_rate(unit.unit_id) != 0:            # power buildings: on/off
		list.append(Id.STOP if unit.powered else Id.START)  # (in the original storages only have X-FER)
	_add_upgrade(list, unit, match_state)
	return list


## Buildings of an older model: "Upgrade" and "Upgrade all" (original IsUpgradeAvailable).
static func _add_upgrade(list: Array[Id], unit: UnitState, match_state: MatchState) -> void:
	if match_state.workshop.can_upgrade_building(unit):
		list.append(Id.UPGRADE)
		list.append(Id.UPGRADE_ALL)


## Command of the digit for this unit, -1 if it has none.
static func for_digit(unit: UnitState, match_state: MatchState, digit: int) -> int:
	for action in available(unit, match_state):
		if DIGITS.get(action, -1) == digit:
			return action
	return -1


static func label(id: Id) -> String:
	return LABELS[id]
