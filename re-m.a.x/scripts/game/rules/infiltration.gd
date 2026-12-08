class_name Infiltration
extends RefCounted
## Infiltrator (original UnitsManager_AttemptStealthAction, DisableUnit, CaptureUnit): disable or take over
## buildings and vehicles, with a chance of success by experience.

const INFILTRATOR := "infiltrator"
## What an infiltrator can disable or steal (original ELECTRONIC_UNIT), by MAX.RES names
const ELECTRONIC := ["COMMTWR", "POWERSTN", "POWGEN", "RADAR", "SHIPYARD", "LIGHTPLT", "LANDPLT", "AIRPLT", "RESEARCH",
		"GREENHSE", "TRAINHAL", "GUNTURRT", "ANTIAIR", "ARTYTRRT", "ANTIMSSL", "MININGST", "MASTER", "CONSTRCT", "SCOUT",
		"TANK", "ARTILLRY", "ROCKTLCH", "MISSLLCH", "SP_FLAK", "MINELAYR", "SURVEYOR", "SCANNER", "SPLYTRCK", "GOLDTRCK",
		"ENGINEER", "BULLDOZR", "REPAIR", "FUELTRCK", "CLNTRANS", "FASTBOAT", "CORVETTE", "BATTLSHP", "SUBMARNE", "SEATRANS",
		"ALNTANK", "ALNASGUN", "ALNPLANE", "JUGGRNT",
		"MSSLBOAT", "SEAMNLYR", "CARGOSHP", "FIGHTER", "BOMBER", "AIRTRANS", "AWAC", "JUGGRNT", "ALNTANK", "ALNASGUN", "ALNPLANE"]

var _rng: RandomNumberGenerator      # success of the actions (own random stream, only on the first attempt)
var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## May the infiltrator disable or steal the target? Right beside it, visible, electronics, not in
## the air; steal only vehicles (transporters only when empty), disable only what is not disabled yet.
func can_sabotage(unit: UnitState, target: UnitState, steal: bool) -> bool:
	if unit.unit_id != INFILTRATOR or unit.team != _m.active_team or unit.shots <= 0 or unit not in _m.units or target not in _m.units \
			or target.team == unit.team or target.hit_points <= 0 or target.data.res_name not in ELECTRONIC:
		return false
	if not _m.sees(unit.team, target) or not _m.touching(unit, target) or not _m.combat.can_hit(unit, target):
		return false
	if target.data.is_mobile() and _m.pathfinder.flies(target) and not target.landed:
		return false
	if steal:
		return target.data.is_mobile() and not (target.unit_id in Logistics.TRANSPORTS and not target.loaded.is_empty())
	return target.disabled_turns == 0


## Chance of success in percent (original GetStealthChancePercentage): stealing only a quarter, at most 90.
@warning_ignore("integer_division")
func sabotage_chance(unit: UnitState, target: UnitState, steal: bool) -> int:
	var turns := maxi(1, _m.teams[target.team].get_stats(target.unit_id).turns_to_build)
	var chance := (_experience_level(unit) * 12 * 8 + 640) / turns
	if steal:
		chance /= 4
	return mini(chance, 90)


## Original UnitInfo::GetExperience: square root of experience × 10, minus 2.
func _experience_level(unit: UnitState) -> int:
	return maxi(0, int(sqrt(unit.experience * 10.0) - 2.0))


## Carry out the attempt: costs the turn's action. If it succeeds: target stolen or disabled, experience +1
## (not on those already disabled). If it fails on an active one, the infiltrator is detected.
func sabotage(unit: UnitState, target: UnitState, steal: bool) -> bool:
	if not can_sabotage(unit, target, steal):
		return false
	var chance := sabotage_chance(unit, target, steal)
	var victim_team := target.team
	var was_disabled := target.disabled_turns > 0
	unit.shots -= 1
	if _rng == null:
		_rng = _m.rng("sabotage")
	var ok := _rng.randi_range(0, 100) <= chance
	var turns := 0
	if ok:
		if target.disabled_turns == 0:
			unit.experience += 1
		if steal:
			_capture(target, unit.team)
		else:
			turns = _disable(target, unit)
	elif target.disabled_turns == 0:
		_m.visibility.reveal(target.team, unit)
	_m.unit_changed.emit(unit)
	_m.sabotaged.emit(unit, target, victim_team, steal, ok, -1 if was_disabled and not ok else turns)
	return ok


## Disable: duration as in original DisableUnit; building stops, buildings go off, scan and move end.
@warning_ignore("integer_division")
func _disable(target: UnitState, unit: UnitState) -> int:
	var turns_to_build := maxi(1, target.data.turns_to_build)
	var level := _experience_level(unit) + 8
	var turns := 1
	if target.data.is_mobile():
		var speed := target.data.movement.points
		var left: int = target.moves_left / Pathfinder.STRAIGHT
		turns = (speed * level - turns_to_build * left) / (turns_to_build * speed)
	else:
		turns = level / turns_to_build
	turns = maxi(1, turns)
	_interrupt(target)
	if not target.data.is_mobile() and target.powered and Economy.power_rate(target.unit_id) != 0:
		target.powered = false
		var notes := []
		for other in Economy.rebalance(_m, target, notes):
			_m.unit_changed.emit(other)
		_m.report_economy(target.team, notes)
	target.disabled_turns = turns
	target.moves_left = 0
	target.shots = 0
	_m.visibility.remove_scan(target)
	_m.visibility.add_scan(target)
	_m.unit_changed.emit(target)
	return turns


## Steal: belongs to the infiltrator's team at once, disabling ends (original ChangeTeam).
func _capture(target: UnitState, team: int) -> void:
	_interrupt(target)
	target.disabled_turns = 0
	_m.visibility.remove_unit(target)
	target.team = team
	target.clan = maxi(1, _m.teams[team].clan)
	_m.visibility.add_unit(target)
	_m.unit_team_changed.emit(target)
	_m.unit_changed.emit(target)


## Abort running orders (move, attack, building, clearing, mines).
func _interrupt(target: UnitState) -> void:
	target.path.clear()
	target.group_speed = 0
	target.attack_target = null
	target.boarding = null
	target.laying = 0
	if target.at_site():
		_m.builders.cancel_build(target)
	elif target.data.is_mobile():
		_m.set_order(target, UnitState.Order.NONE)
