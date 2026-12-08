class_name Victory
extends RefCounted
## End of the game as in the original (WinLoss_EvaluateStatus, menu_check_end_game_conditions and the
## default victory condition SC_L0002):
##
##   A team is beaten when it lacks all three:
##     attack power      a unit (also a turret) with ammo – submarine and infiltrator do not count
##     production        a factory; if the stock does not suffice (fuel < 8 or raw material < 24), plus a
##                       mine – and power plants with enough power (1, with a mine 2)
##     rebuilding        constructor and engineer and enough raw material (38; with a mine 8; with a power plant 8 less)
##
##   The game ends when no human is in the game any more, only one team (of several) is left,
##   none is left, the set number of turns is reached (victory by turns) or a team
##   has reached the victory points (eco-spheres).
##   Ranking: points, on a tie the worth of all units and buildings (build cost).

const SUBMARINE := "submarine"
const INFILTRATOR := "infiltrator"
const CONSTRUCTOR := "constructor"
const ENGINEER := "engineer"


## Has the team lost?
static func is_beaten(match_state: MatchState, team: int) -> bool:
	return not (_has_attack(match_state, team) or _has_production(match_state, team) \
			or _has_construction(match_state, team))


## State of the game: {"over": bool, "beaten": {team: bool}, "rank": {team: place (1 = first, 0 = beaten)}}
static func evaluate(match_state: MatchState) -> Dictionary:
	var teams := match_state.playing_teams()
	var beaten := {}
	var in_play: Array[int] = []
	var humans_in_play := 0
	var humans := 0
	for team in teams:
		beaten[team] = is_beaten(match_state, team)
		if not match_state.is_computer(team):
			humans += 1
		if not beaten[team]:
			in_play.append(team)
			if not match_state.is_computer(team):
				humans_in_play += 1
	in_play.sort_custom(func(a: int, b: int) -> bool:
		var pa := match_state.teams[a].points
		var pb := match_state.teams[b].points
		if pa != pb:
			return pa > pb
		return worth(match_state, a) > worth(match_state, b))
	var rank := {}
	for team in teams:
		rank[team] = in_play.find(team) + 1        # beaten: 0
	var config := match_state.config
	var over := (humans > 0 and humans_in_play == 0) or (in_play.size() == 1 and teams.size() > 1) \
			or in_play.is_empty()
	if config.victory_by_turns:
		over = over or match_state.turn >= config.victory_value
	else:
		for team in teams:
			over = over or match_state.teams[team].points >= config.victory_value
	return {"over": over, "beaten": beaten, "rank": rank}


## Worth of all units and buildings of a team (original WinLoss_GetTotalWorthOfAssets).
static func worth(match_state: MatchState, team: int) -> int:
	var total := 0
	for unit in match_state.units:
		if unit.team == team:
			total += Construction.build_cost(unit.data)
	return total


static func _has_attack(match_state: MatchState, team: int) -> bool:
	for unit in match_state.units:
		if unit.team == team and unit.data.weapon and unit.ammo > 0 \
				and unit.unit_id not in [SUBMARINE, INFILTRATOR]:
			return true
	return false


static func _has_production(match_state: MatchState, team: int) -> bool:
	var units := match_state.units.filter(func(u: UnitState) -> bool: return u.team == team)
	if not units.any(func(u: UnitState) -> bool: return Construction.is_factory(u.unit_id) \
			and u.unit_id != Construction.LAUNCH_PAD):   # the launch pad builds no troops
		return false
	var demand := 1
	if _stored(units, "fuel") < 8 or _stored(units, "raw") < 24:
		if not units.any(func(u: UnitState) -> bool: return u.unit_id == Economy.MINE):
			return false
		demand = 2
	var power := 0
	for unit: UnitState in units:
		power += maxi(0, Economy.power_rate(unit.unit_id))
	return power >= demand


static func _has_construction(match_state: MatchState, team: int) -> bool:
	var units := match_state.units.filter(func(u: UnitState) -> bool: return u.team == team)
	if not units.any(func(u: UnitState) -> bool: return u.unit_id == CONSTRUCTOR) \
			or not units.any(func(u: UnitState) -> bool: return u.unit_id == ENGINEER):
		return false
	var needed := 38
	if units.any(func(u: UnitState) -> bool: return u.unit_id == Economy.MINE):
		needed = 8
	if units.any(func(u: UnitState) -> bool: return Economy.power_rate(u.unit_id) > 0):
		needed -= 8
	return needed <= 0 or needed <= _stored(units, "raw")


## Stock of one kind in all units and buildings of the team (original HasMaterials).
static func _stored(units: Array, kind: String) -> int:
	var total := 0
	for unit: UnitState in units:
		if unit.data.cargo_type == kind:
			total += unit.cargo
	return total
