class_name Satellite
extends RefCounted
## Satellite (not in the original, option GameConfig.rockets): the launch pad builds a rocket; launched,
## the satellite shows the team the whole map for a few turns.

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## Can the launch pad launch a rocket now? It stands ready on the ramp.
func can_launch(pad: UnitState) -> bool:
	return pad.unit_id == Construction.LAUNCH_PAD and pad.team == _m.active_team and pad in _m.units \
			and pad.order == UnitState.Order.BUILD_DONE and pad.build_unit == Construction.ROCKET \
			and pad.disabled_turns == 0


## Launch a rocket: the satellite gives the team the whole map in sight for as many turns as a rocket has
## build time (a new launch starts over). Afterwards the launch pad keeps building like a factory.
## reveal = false: the sight only comes with reveal_satellite (the display shows the launch first).
func launch_rocket(pad: UnitState, reveal := true) -> bool:
	if not can_launch(pad):
		return false
	_m.teams[pad.team].satellite_turns = UnitDatabase.get_unit(Construction.ROCKET).turns_to_build
	if reveal:
		_m.visibility.set_sky(pad.team, true)
	_m.factories.next_in_queue(pad, Construction.ROCKET)
	_m.satellite_launched.emit(pad.team)
	return true


## The satellite is up: whole map in sight (after launch_rocket(pad, false)). If it no longer lasts, nothing.
func reveal_satellite(team: int) -> void:
	if _m.teams[team].satellite_turns > 0 and not _m.visibility.has_sky(team):
		_m.visibility.set_sky(team, true)


## At the start of every own turn: the satellite uses up one turn of fuel.
func tick(team: int) -> void:
	var t := _m.teams[team]
	if t.satellite_turns <= 0:
		return
	t.satellite_turns -= 1
	if t.satellite_turns == 1:
		_m.satellite_low.emit(team)
	elif t.satellite_turns == 0:
		_m.visibility.set_sky(team, false)
		_m.satellite_ended.emit(team)
