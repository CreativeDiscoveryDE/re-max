class_name ComputerTurn
extends RefCounted
## A computer's turn: ComputerPlayer decides action by action, here it is carried out with the same
## commands as for the human. Whatever takes time (moving, shooting, loading/unloading,
## driving out) is done by the TurnExecutor – animated in the game (ViewExecutor), at once without a picture
## (RulesExecutor). So the same computer turn runs in the game and in tests.

const ACTIONS_MAX := 500               # safeguard: at most this many actions per turn

var _match: MatchState
var _ai: ComputerPlayer
var _do: TurnExecutor


func _init(match_state: MatchState, ai: ComputerPlayer, executor: TurnExecutor) -> void:
	_match = match_state
	_ai = ai
	_do = executor


## Play the whole turn; ends when the AI has nothing left to do, the time is up or the match ends.
func play(team: int) -> void:
	_ai.begin_turn()
	for i in ACTIONS_MAX:
		await _do.tick()
		if _match.phase != MatchState.Phase.PLAYING or not _do.has_time():
			break                                  # time is up: the turn ends even if something more would be possible
		var action := _ai.next_action()
		if action.is_empty():
			break
		if not await _perform(team, action):
			break
	await _do.drive_auto(team)                     # surveyor on auto: spiral at the end of the turn


## Carry out one action and note it in the AI's memory. false = abort the turn.
func _perform(team: int, action: Dictionary) -> bool:
	var unit: UnitState = action.unit
	match action.kind:
		"survey":
			_match.perform(unit, UnitActions.Id.AUTO)
			_ai.note(unit, "survey set to auto – %s" % action.why)
			if unit.order != UnitState.Order.AUTO_SURVEY:
				return false                       # did not work: do not ask again and again
		"build":
			_build(unit, action)
		"produce":
			var queue: Array[String] = [action.unit_id]
			var rate: int = action.get("rate", 1)
			var turns := _match.factories.set_factory_queue(unit, queue, rate, false)
			if turns <= 0 and rate > 1:
				rate = 1
				turns = _match.factories.set_factory_queue(unit, queue, rate, false)
			_ai.note(unit, "produces %s ×%d, %d turns" % [action.unit_id, rate, turns])
			if turns <= 0:
				_ai.builder.failed(unit)
		"service":
			var target: UnitState = action.target
			var helped: bool = _match.logistics.reload(unit, target) if unit.unit_id in Logistics.RELOADERS \
					else _match.logistics.repair(unit, target) > 0
			_ai.note(unit, "%s %s" % ["serves" if helped else "cannot serve", target.display_name()])
		"switch_on":
			_match.perform(unit, UnitActions.Id.START)
			_ai.note(unit, "switched %s – %s" % ["on" if unit.powered else "on failed", action.why])
		"switch_off":
			_match.perform(unit, UnitActions.Id.STOP)
			_ai.note(unit, "switched off – %s" % action.why)
		"board":
			var dock: UnitState = action.target
			if _match.logistics.boards_now(dock, unit):
				await _do.load_into(dock, unit)
			else:
				var mover := _match.logistics.order_load(dock, unit)
				if mover:
					await _do.drive(mover)         # boarding happens on arrival
			_ai.note(unit, "boards %s – %s" % [dock.display_name(), action.why])
		"shop":
			var ship: UnitState = action.target
			var upgraded: bool = action.get("upgrade", false) and _match.workshop.shop_upgrade(unit, ship) > 0
			var reloaded: bool = _match.workshop.can_shop_reload(unit, ship) and _match.workshop.shop_reload(unit, ship)
			var repaired: bool = _match.workshop.can_shop_repair(unit, ship) and _match.workshop.shop_repair(unit, ship) > 0
			_ai.note(unit, "services %s (upgrade %s, reload %s, repair %s)" % [ship.display_name(), upgraded, reloaded, repaired])
		"unload":
			var ship: UnitState = action.target
			await _do.unload(unit, ship, action.cell)
			_ai.note(unit, "lets %s out – %s" % [ship.display_name(), action.why])
		"research":
			_match.research.set_research(team, action.counts)
			_ai.note(unit, "research – %s" % action.why)
		"sabotage":
			var target: UnitState = action.target
			var text := "%s %s" % ["steals" if action.steal else "disables", target.display_name()]
			var worked: bool = _match.infiltration.sabotage(unit, target, action.steal)
			_ai.note(unit, "%s: %s – %s" % [text, worked, action.why])
			if unit in _match.units:
				await _do.react_to(unit)           # failed and detected: enemies may shoot
		"allocate":
			if action.has("raw"):
				_match.allocate(unit, "raw", action.raw)
			_match.allocate(unit, action.resource, action.amount)
			_match.finish_allocation(unit)
			_ai.note(unit, "%s mining set to %d – %s" % [action.resource, action.amount, action.why])
		"reload":
			var moved := _match.logistics.transfer(unit, action.target, -action.amount)
			_ai.note(unit, "reloads %d raw (now %d) – %s" % [absi(moved), unit.cargo, action.why])
		"exit":
			_ai.note(unit, "leaves site to %s – %s" % [action.cell, action.why])
			await _do.exit_site(unit, action.cell)
		"shoot":
			var target: UnitState = action.target
			var text := "fires at %s – %s" % [target.display_name(), action.why]
			if await _do.shoot(unit, target):
				_ai.note(unit, text + (" (destroyed)" if target not in _match.units else ""))
			else:
				_ai.skip(unit)
		"group":
			var members: Array[UnitState] = []
			members.assign(action.members)
			var started := _match.order_group_move(unit, members, action.cell)
			await _do.drive_group(started)
			_ai.note(unit, "leads %d of %d to %s – %s" % [started.size(), members.size(), action.cell, action.why] \
					if not started.is_empty() else "group: no path to %s – %s" % [action.cell, action.why])
		"move":
			var from := unit.cell
			if _match.order_move(unit, action.cell):
				await _do.drive(unit)
				_ai.note(unit, "moves %s -> %s (goal %s) – %s" % [from, unit.cell, action.cell, action.why])
			else:
				_ai.note(unit, "no path to %s – %s" % [action.cell, action.why])
	return true


## Build choice and construction site, like the build menu and the click into the tape for the human.
func _build(unit: UnitState, action: Dictionary) -> void:
	var rate: int = action.get("rate", 1)
	if rate > 1 and not _match.builders.choose_build(unit, action.unit_id, rate):
		rate = 1                                   # stock does not suffice for ×2
	if _match.builders.choose_build(unit, action.unit_id, rate) and _match.builders.choose_site(unit, action.site) >= 0:
		_ai.note(unit, "builds %s at %s – %s" % [action.unit_id, action.site, action.why])
	else:
		_match.builders.cancel_build(unit)
		_ai.builder.failed(unit)
