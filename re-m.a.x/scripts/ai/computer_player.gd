class_name ComputerPlayer
extends RefCounted
## AI of a computer player (purchase, combat; building and factories: AiBuilder). It only decides – carried out via
## the same commands as for the human (ComputerTurn; in the game animated via ViewExecutor).
## No cheating: it only knows what its team sees or has discovered before.
##
## Every computer has a character (like the strategy in the original, AI_STRATEGY_*), chosen at random at the start
## from those of its difficulty and remembered in the PlayerSetup (also in the save game):
##   Explorer     two scouts, the rest defenders; attacks what it found late with a small squad
##   Defender     tanks, flak, missile launchers; stays at home, rarely attacks
##   Builder      more constructors and trucks, few troops; attacks late (building itself: level K2)
##   Stormer      many tanks; attacks early and with a large squad (only on high levels)
##
## For all:
##   Surveying    surveyors drive on "Auto"
##   Shooting     every armed unit (also turrets) fires at visible enemies in range –
##                armed ones first, then those with the fewest hits
##   Scouts       roam the map aimlessly; what they find is remembered by the team (fog of war)
##   Defending    the rest stands on guard spots around the station and attacks enemies nearby
##   Building     constructor and engineer: see AiBuilder
##   Attacking    only from the level's turn and only what is known – with a squad (share of the troop,
##                at least HOME_GUARD stay at home) that stays together: stragglers catch up while
##                the rest waits. Whoever is almost empty or badly hit withdraws to the base.
##
## What it plans and did in the last turn is shown by the console (/ai, describe()).

enum Strategy { SCOUT, DEFENDER, BUILDER, STORMER }
const STRATEGY_NAMES := ["scout", "defender", "builder", "stormer"]

## Purchase per character: first the first list (once), then the second in turn as long as the credit lasts
const PURCHASES := {
	Strategy.SCOUT: [["scout", "scout"], ["tank", "rocket_launcher", "mobile_anti_aircraft", "assault_gun"]],
	Strategy.DEFENDER: [["scout"], ["tank", "mobile_anti_aircraft", "rocket_launcher", "tank", "assault_gun"]],
	Strategy.BUILDER: [["scout", "constructor", "supply_truck"], ["tank", "mobile_anti_aircraft", "tank", "rocket_launcher"]],
	Strategy.STORMER: [["scout"], ["tank", "assault_gun", "rocket_launcher", "tank", "mobile_anti_aircraft", "tank",
			"missile_crawler"]],
}
## Per difficulty (GameConfig.computer_level 0 beginner … 5 god): characters, first attack (turn),
## share of the troop in the attack squad, smallest squad. How much is built is governed by AiBuilder (as in the
## original by raw material and fuel, without a limit per difficulty).
const LEVELS := [
	{"strategies": [Strategy.SCOUT, Strategy.DEFENDER, Strategy.BUILDER], "attack_turn": 30, "share": 0.25, "min_group": 2},
	{"strategies": [Strategy.SCOUT, Strategy.DEFENDER, Strategy.BUILDER], "attack_turn": 20, "share": 0.34, "min_group": 2},
	{"strategies": [Strategy.SCOUT, Strategy.DEFENDER, Strategy.BUILDER], "attack_turn": 15, "share": 0.4, "min_group": 3},
	{"strategies": [Strategy.SCOUT, Strategy.DEFENDER, Strategy.BUILDER, Strategy.STORMER], "attack_turn": 12, "share": 0.5, "min_group": 3},
	{"strategies": [Strategy.SCOUT, Strategy.DEFENDER, Strategy.BUILDER, Strategy.STORMER], "attack_turn": 9, "share": 0.6, "min_group": 3},
	{"strategies": [Strategy.SCOUT, Strategy.DEFENDER, Strategy.BUILDER, Strategy.STORMER], "attack_turn": 7, "share": 0.7, "min_group": 3},
]
## The character shifts that: [turns later (+) or earlier (−), share × factor]
const STRATEGY_TUNING := {
	Strategy.SCOUT: [5, 0.75], Strategy.DEFENDER: [10, 0.5], Strategy.BUILDER: [10, 0.75], Strategy.STORMER: [-3, 1.5],
}
const ROOMY_COAST := 10                    # transporter stop at home: this many free land cells around it (of 24)
const GROUP_MAX_WAIT := 3                  # the head waits at most this many turns for stragglers
const GROUP_SPREAD := 6                    # squad: further than this many cells from the head = straggler
const RETREAT_AMMO := 0.25                 # withdraw below this much ammo …
const RETREAT_HITS := 0.35                 # … or this many hits
const HOME_GUARD := 2                      # this many always stay at home
const MAX_SHARE := 0.8
const MIN_REMAINING := 2                   # smaller than that: the squad breaks up
const SCOUT := "scout"
const SCOUT_TRIES := 8                     # exploration goal not reachable: look for a new one this often
const GUARD_DISTANCE := 3                  # guard spots: ring at this distance around the station …
const CLEAR_RANGE := 5                     # clearing a factory exit: the unit looks this far for a free cell
const CLEAR_TRIES := 4                     # … and checks at most this many cells for a path
const GUARD_SPACING := 2                   # … every second cell (the troop does not stand packed together)
const GUARD_RINGS := 4                     # … this many rings if the inner ones are built over
const GUARD_RING_STEP := 3                 # … the next ring this much further out
const GUARD_ROOM := 4                      # … a guard spot needs this many neighbour cells without buildings
const GUARD_EXIT_GAP := 2                  # … and this much distance to factory and workshop exits
const DEFEND_RANGE := 12                   # defence: attack enemies this close to the station
## Combat vehicles count without those that only hide
const NOT_ARMY := ["submarine", "infiltrator"]
const SHIPS_TO_ATTACK := 2                 # they only attack from this many ships
const SHIP_POST := 3                       # ships at rest stay this close to the shipyard
const BOMBERS_TO_ATTACK := 2               # they only attack from this many bombers, else they protect the base
const AIR_CARGO := 60                      # from AIR_FROM: the first constructor takes this much raw material along (for the air unit plant)

const STEAL_FROM := 3                      # the infiltrator steals from this difficulty, below it only disables
const INFILTRATOR_TARGETS := 4             # it checks this many next targets for a path
const ALIEN_HUNTERS := 2                   # below expert: this many of those at home hunt alien wrecks (after the guards)
const ALIEN_HUNT_RANGE := 40               # … only wrecks this close to the station
const ALIEN_PREFERENCE := 10               # infiltrator: alien wrecks count this many cells closer
const TRANSPORT_MIN := 2                   # it does not set off with fewer than this many
const TRANSPORT_HOME := 12                 # this close to the station a transporter counts as at home: there it loads up
const DROP_DISTANCE := 8                   # it drops the troop this far from the enemy
const DROP_TRIES := 8                      # a ship checks this many drop spots for a path

var strategy := Strategy.DEFENDER
var _slots: Array[Vector2i] = []           # guard spots of this turn (see _guard_slots)
var _slots_turn := -1
var builder: AiBuilder                     # building (constructors, engineers)
var _match: MatchState
var _team := 0
var _level: Dictionary
var _moved := {}                           # UnitState -> true: already has a move order this turn
var _skipped := {}                         # UnitState -> true: the shot failed, not again this turn
var _scout_goals := {}                     # UnitState (scout) -> exploration goal
var _group: Array[UnitState] = []          # attack squad (after loading: forms anew)
var _group_waited := 0                     # the head has been waiting this many turns
var _group_wait_turn := -1
var _drops := {}                           # transporter -> cell for dropping (after loading: searched anew)
var _infiltrator_steps := {}               # infiltrator -> true: already set off this turn
var _transport_steps := {}                 # transporter -> steps this turn (against endless loops)
var _transport_moved := {}                 # transporter -> cell from which it last set off this turn
var _explored := {}                        # land area (index in AiBuilder.land_regions) -> true: a scout was already there
var _rng: RandomNumberGenerator
## What happened in the last or current turn (for /ai, in English like the console): "Tank 2 (30,85): moves …"
var history: Array[String] = []
var history_turn := 0


func _init(match_state: MatchState, team: int) -> void:
	_match = match_state
	_team = team
	_rng = match_state.rng("ai_%d" % team)
	_level = LEVELS[clampi(match_state.config.computer_level, 0, LEVELS.size() - 1)]
	var strategy_name: String = match_state.config.players[team].ai_strategy
	strategy = maxi(0, STRATEGY_NAMES.find(strategy_name)) as Strategy if strategy_name != "" else Strategy.DEFENDER
	builder = AiBuilder.new(match_state, team, strategy)


## Purchase before the game (original: the computer also buys in the CargoMenu): roll the character,
## a matching clan, free equipment and vehicles by the character from the credit; the rest stays credit.
static func purchase(player: PlayerSetup, credits: int, level: int, rng: RandomNumberGenerator, sea := false) -> void:
	player.clear_purchase()
	var choices: Array = LEVELS[clampi(level, 0, LEVELS.size() - 1)].strategies
	var chosen: Strategy = choices[rng.randi_range(0, choices.size() - 1)]
	player.ai_strategy = STRATEGY_NAMES[chosen]
	player.clan = _clan_for(chosen, level, rng, sea)
	var stats := TeamUnits.new(player.team)
	stats.set_clan(player.clan)
	for entry: Array in StartRules.loadout(stats, credits):
		player.purchased_units.append(entry[0])
		player.purchased_cargo.append(entry[1])
	if level >= AiBuilder.AIR_FROM:                # faster to the air unit plant: 1 credit per 5 raw material
		var extra := AIR_CARGO - player.purchased_cargo[0]
		player.purchased_cargo[0] = AIR_CARGO
		@warning_ignore("integer_division")
		credits -= extra / StartRules.CARGO_STEP
	var plan: Array = PURCHASES[chosen]
	for unit_id: String in plan[0]:
		credits = _buy(player, unit_id, credits, stats)
	credits -= AiUpgrades.buy_at_start(player, stats, chosen, level, credits, rng, sea)
	var bought := true
	while bought:
		var before := credits
		for unit_id: String in plan[1]:
			credits = _buy(player, unit_id, credits, stats)
		bought = credits < before
	player.credits = credits


## Clan for the character, based on AiPlayer::SelectTeamClan. The Chosen only if it builds aircraft,
## Crimson Path only if it also builds ships.
static func _clan_for(chosen: Strategy, level: int, rng: RandomNumberGenerator, sea: bool) -> int:
	match chosen:
		Strategy.SCOUT: return 6                       # Sacred Eights
		Strategy.STORMER: return 5                     # Musashi
		Strategy.DEFENDER: return 7 if rng.randi_range(0, 6) > 0 else Clans.AXIS   # 7 Knights
	if rng.randi_range(0, 6) == 0:
		return Clans.AXIS
	var pool := [3, 4, 5]                          # Von Griffin, Ayers Hand, Musashi
	if level >= AiBuilder.AIR_FROM:
		pool.append(1)
		if sea:
			pool.append(2)
	return pool[rng.randi_range(0, pool.size() - 1)]


static func _buy(player: PlayerSetup, unit_id: String, credits: int, stats: TeamUnits) -> int:
	var price := StartRules.price(stats.get_stats(unit_id))
	if price > credits:
		return credits
	player.purchased_units.append(unit_id)
	player.purchased_cargo.append(0)
	return credits - price


## New turn: everyone may move again.
func begin_turn() -> void:
	_moved.clear()
	_skipped.clear()
	_infiltrator_steps.clear()
	_transport_steps.clear()
	_transport_moved.clear()
	history.clear()
	history_turn = _match.turn
	builder.begin_turn()
	var bought := AiUpgrades.buy_in_game(_match, _team, strategy, builder.has_sea())
	if not bought.is_empty():
		history.append("upgrades: %s, credits left %d" % [bought, _match.teams[_team].credits])


# --- Save game ---------------------------------------------------------------------

## What the AI knows across its turns, for the save game (units by their uid). So after
## loading it plays on exactly as without – its random numbers also continue.
func to_dict() -> Dictionary:
	var goals := {}
	for unit: UnitState in _scout_goals:
		goals[str(unit.uid)] = SaveCodec.vec(_scout_goals[unit])
	var drops := {}
	for unit: UnitState in _drops:
		drops[str(unit.uid)] = SaveCodec.vec(_drops[unit])
	return {
		"rng": str(_rng.state),                    # large number: as text
		"scout_goals": goals,
		"group": _group.map(func(u: UnitState) -> int: return u.uid),
		"group_waited": _group_waited,
		"group_wait_turn": _group_wait_turn,
		"drops": drops,
		"explored": _explored.keys(),
		"builder": builder.to_dict(),
	}


func load_dict(d: Dictionary, by_uid: Dictionary) -> void:
	if d.has("rng"):
		_rng.state = int(d.rng)
	for uid: String in d.get("scout_goals", {}):
		if by_uid.has(int(uid)):
			_scout_goals[by_uid[int(uid)]] = SaveCodec.to_vec(d.scout_goals[uid])
	_group.clear()
	for uid in d.get("group", []):
		if by_uid.has(int(uid)):
			_group.append(by_uid[int(uid)])
	_group_waited = int(d.get("group_waited", 0))
	_group_wait_turn = int(d.get("group_wait_turn", -1))
	for uid: String in d.get("drops", {}):
		if by_uid.has(int(uid)):
			_drops[by_uid[int(uid)]] = SaveCodec.to_vec(d.drops[uid])
	for index in d.get("explored", []):
		_explored[int(index)] = true
	builder.load_dict(d.get("builder", {}), by_uid)


## This unit's shot failed (e.g. it is returning fire right now): do not ask again this turn.
func skip(unit: UnitState) -> void:
	_skipped[unit] = true
	note(unit, "shot failed")


## Record for /ai what a unit did.
func note(unit: UnitState, text: String) -> void:
	history.append("%s %s: %s" % [unit.display_name(), _cell_text(unit.cell), text])


## Next step of this turn – {} = done. Ask again afterwards (the situation has changed):
##   {"kind": "survey", "unit": …}                          surveyor on "Auto"
##   {"kind": "shoot", "unit": …, "target": …}              one shot
##   {"kind": "move", "unit": …, "cell": …}                 drive there (as far as the points reach)
##   {"kind": "group", "unit": lead unit, "members": …, "cell": …}   the squad moves together
##   {"kind": "build", …}, {"kind": "exit", …}              building: see AiBuilder
## Every step also has "why" (reason, for /ai).
func next_action() -> Dictionary:
	for unit in _match.units:
		if unit.team == _team and unit.data.survey > 0 and unit.order == UnitState.Order.NONE and unit.path.is_empty():
			return {"kind": "survey", "unit": unit, "why": "find resources"}
	var exits := builder.factory_exits()
	var clear := _clear_exit_action(exits)
	if not clear.is_empty():
		return clear
	var building := builder.next_action()
	if not building.is_empty():
		return building
	var infiltrator := _infiltrator_action()
	if not infiltrator.is_empty():
		return infiltrator
	for unit in _own_armed():
		var target := _best_target(unit)
		if target:
			return {"kind": "shoot", "unit": unit, "target": target, "why": "enemy in range"}
	var air := _air_action()
	if not air.is_empty():
		return air
	var fleet := _fleet_action()
	if not fleet.is_empty():
		return fleet
	var transport := _transport_action()
	if not transport.is_empty():
		return transport
	# attack squad: together to the next known enemy
	var group := _attack_group()
	var straggler := _next_straggler(group)
	if not straggler.is_empty():
		return straggler
	var free: Array[UnitState] = []
	for unit in group:
		if not _moved.has(unit) and unit.moves_left > 0:
			free.append(unit)
	if not free.is_empty():
		var leader := _spearhead(group)
		if leader not in free:
			leader = free[0]
		var target := _attack_target(leader)
		for unit in free:
			_moved[unit] = true
		if target:
			# Shooting only works on what is seen: if the target is invisible right now (known building), move up to
			# sight range – otherwise e.g. a missile launcher (range 7, sight 4) stays standing in front of it
			var reach := leader.data.weapon.range
			if not _match.sees(_team, target):
				reach = mini(reach, leader.data.scan)
			var cell := _path_end(_match.pathfinder.find_path_into_range(leader, target.cell, reach), leader)
			if cell != leader.cell:
				return {"kind": "group", "unit": leader, "members": free, "cell": cell,
						"why": "attack group to %s %s" % [target.display_name(), _cell_text(target.cell)]}
	# scouts and those at home one by one
	var army := _army()
	for i in army.size():
		var unit := army[i]
		if _moved.has(unit) or unit.moves_left <= 0:
			continue
		_moved[unit] = true
		if unit.boarding and unit.boarding.unit_id in [AiBuilder.AIR_TRANSPORT, AiBuilder.SEA_TRANSPORT]:
			if unit.boarding in _match.units and not needs_retreat(unit):
				continue                           # drives to the transporter (see _transport_step), not back as a guard
			unit.boarding = null
		var shop := _shop_for(unit, builder.home_land().has(unit.cell))
		if shop:
			return {"kind": "board", "unit": unit, "target": shop, "why": _shop_reason(unit)}
		var goal := _goal(unit, i)
		if goal[0] != unit.cell:
			return {"kind": "move", "unit": unit, "cell": goal[0], "why": goal[1]}
	return {}


## State of the AI as text (console /ai): character, troop and per unit what it would do now.
func describe() -> String:
	var army := _army()
	var group := _attack_group()
	var lines: Array[String] = []
	lines.append("Team %d: %s, clan %s, level %d, round %d, army %d, attack from round %d with %d%% (min %d), credits %d" % [
			_team + 1, STRATEGY_NAMES[strategy].to_upper(), tr("CLAN_%d" % _match.teams[_team].clan), _match.config.computer_level, _match.turn, army.size(),
			_attack_turn(), roundi(_share() * 100), _level.min_group, _match.teams[_team].credits])
	if not group.is_empty():
		var target := _attack_target(group[0])
		lines.append("  attack group of %d -> %s" % [group.size(),
				"%s %s" % [target.display_name(), _cell_text(target.cell)] if target else "no known target"])
	for i in army.size():
		var unit := army[i]
		var target := _best_target(unit) if unit.shots > 0 and unit.ammo > 0 else null
		var plan: String
		if target:
			plan = "fires at %s %s" % [target.display_name(), _cell_text(target.cell)]
		elif unit in group:
			plan = "in attack group" + (" (catching up)" if _distance(unit.cell, _spearhead(group).cell) > GROUP_SPREAD else "")
		else:
			var goal := _goal(unit, i)
			plan = "stays (%s)" % goal[1] if goal[0] == unit.cell else "wants to %s – %s" % [_cell_text(goal[0]), goal[1]]
		lines.append("  %s %s  moves %.1f, shots %d, ammo %d: %s" % [unit.display_name(), _cell_text(unit.cell),
				unit.moves_left / 4.0, unit.shots, unit.ammo, plan])
	for unit in _match.units:
		if unit.team == _team and unit.data.is_mobile() and _match.pathfinder.flies(unit):
			lines.append("  %s %s  moves %.1f, ammo %d%s" % [unit.display_name(), _cell_text(unit.cell), unit.moves_left / 4.0,
					unit.ammo, ", landed" if unit.landed else ""])
	for unit in _match.units:
		if unit.team == _team and unit.data.survey > 0:
			lines.append("  %s %s: %s" % [unit.display_name(), _cell_text(unit.cell),
					"surveying (auto)" if unit.order == UnitState.Order.AUTO_SURVEY else "idle"])
	lines.append_array(builder.describe())
	lines.append("Last turn (round %d):" % history_turn if not history.is_empty() else "Last turn: nothing done")
	for entry in history:
		lines.append("  " + entry)
	return "\n".join(lines)


func _attack_turn() -> int:
	return _level.attack_turn + STRATEGY_TUNING[strategy][0]


func _share() -> float:
	return minf(MAX_SHARE, _level.share * STRATEGY_TUNING[strategy][1])


## The attack squad: from the attack turn and only when an enemy is known – a share of the
## combat vehicles (without scouts), at least min_group, and HOME_GUARD always stay at home. It stays
## together: whoever has joined stays until it falls or withdraws; new ones only join when
## the squad is near them right now. If it has become too small, the rest return home.
func _attack_group() -> Array[UnitState]:
	_group = _group.filter(func(u: UnitState) -> bool: return u in _match.units and u.team == _team and not needs_retreat(u))
	if _match.turn < _attack_turn() or _known_enemies().is_empty():
		_group.clear()
		return _group
	if builder.uses_transports():                  # no land route: the squad is whoever has already been dropped over there
		_group.clear()
		for unit in _army():
			if unit.unit_id != SCOUT and not needs_retreat(unit) and not builder.home_land().has(unit.cell):
				_group.append(unit)
		return _group
	var fighters: Array[UnitState] = []
	for unit in _army():
		if unit.unit_id != SCOUT and not needs_retreat(unit):
			fighters.append(unit)
	var size := mini(floori(fighters.size() * _share()), fighters.size() - HOME_GUARD)
	if _group.is_empty():
		if size < _level.min_group:
			return _group
		for i in range(fighters.size() - size, fighters.size()):
			_group.append(fighters[i])
		return _group
	if _group.size() < MIN_REMAINING:
		_group.clear()
		return _group
	var spearhead := _spearhead(_group)
	for unit in fighters:
		if _group.size() >= size:
			break
		if unit not in _group and _distance(unit.cell, spearhead.cell) <= GROUP_SPREAD:
			_group.append(unit)
	return _group


## Aircraft one by one, independent of the squad on the ground: whoever needs help lands on a pad (there
## the trucks serve it, then it frees the pad again); AWACs scout; fighters intercept enemies in the air; bombers protect the base and attack from
## the attack turn when there are enough.
func _air_action() -> Dictionary:
	var planes: Array[UnitState] = []
	var bombers := 0
	for unit in _match.units:
		if unit.team == _team and unit.data.is_mobile() and _match.pathfinder.flies(unit) and unit.unit_id != AiBuilder.AIR_TRANSPORT:
			planes.append(unit)
			if unit.unit_id == "ground_attack_plane":
				bombers += 1
	for unit in planes:
		if _moved.has(unit) or unit.moves_left <= 0:
			continue
		_moved[unit] = true
		var hangar := _shop_for(unit, true)
		if hangar:
			return {"kind": "board", "unit": unit, "target": hangar, "why": _shop_reason(unit)}
		var goal := _air_goal(unit, bombers)
		if goal[0] != unit.cell:
			return {"kind": "move", "unit": unit, "cell": goal[0], "why": goal[1]}
	return {}


## Where this aircraft should go: [cell, reason] – its own cell = stay.
func _air_goal(unit: UnitState, bombers: int) -> Array:
	if needs_retreat(unit):
		if unit.landed:
			return [unit.cell, "waits for service"]
		var pad := _free_pad(unit)
		return [pad, "lands for service"] if pad.x >= 0 else [unit.cell, "no free pad"]
	if unit.data.weapon == null:
		return [_scout(unit), "scouting"]
	var station := _station_cell()
	var fighter := unit.unit_id == "fighter"
	var attacking := not fighter and bombers >= BOMBERS_TO_ATTACK and _match.turn >= _attack_turn()
	var target := _nearest(unit, (_known_enemies() if attacking else _visible_enemies()).filter(func(o: UnitState) -> bool:
		return _match.combat.can_target(unit, o) and (fighter or attacking or station.x < 0 or _distance(o.cell, station) <= DEFEND_RANGE)))
	if target:
		return [_path_end(_match.pathfinder.find_path_into_range(unit, target.cell, unit.data.weapon.range), unit),
				"attacks %s %s" % [target.display_name(), _cell_text(target.cell)]]
	return [_guard_cell(unit, unit.uid), "guard post"]     # off the pad: the next one may need it


## Ships one by one: whoever needs help heads for the dock; otherwise they protect the coast and attack from the
## attack turn when there are enough.
func _fleet_action() -> Dictionary:
	var ships: Array[UnitState] = []
	for unit in _match.units:
		if unit.team == _team and unit.data.is_mobile() and unit.data.weapon \
				and unit.data.movement.terrain == MovementData.TerrainType.WATER:
			ships.append(unit)
	for unit in ships:
		if _moved.has(unit) or unit.moves_left <= 0:
			continue
		_moved[unit] = true
		var dock := _shop_for(unit, true)
		if dock:
			return {"kind": "board", "unit": unit, "target": dock, "why": _shop_reason(unit)}
		var goal := _ship_goal(unit, ships.size())
		if goal[0] != unit.cell:
			return {"kind": "move", "unit": unit, "cell": goal[0], "why": goal[1]}
	return {}


## Workshop this unit should drive into now (original TaskRepair/TaskUpgrade), else null: whoever must
## withdraw, and from expert whoever is worth upgrading (upgrade_ok: only those not needed right now).
## Infantry and infiltrator into the barracks, land vehicles into the depot, aircraft into the hangar, ships into the dock –
## the nearest with room and raw material in the network. Land vehicles to repair only if no repair vehicle
## is near and on its way to it (original: the depot if it is less than half as far as a free vehicle).
func _shop_for(unit: UnitState, upgrade_ok: bool) -> UnitState:
	var retreat := needs_retreat(unit)
	if not retreat and not (upgrade_ok and builder.upgrades(unit) and unit not in _group):
		return null
	var best: UnitState = null
	var best_distance := 1 << 30
	for shop in _match.units:
		if shop.team == _team and _match.workshop.is_shop(shop) and not shop.at_site() and _match.workshop.shop_raw(shop) > 0 \
				and (retreat or _match.workshop.shop_raw(shop) >= _match.workshop.shop_upgrade_cost(unit)) \
				and _match.logistics.can_load(shop, unit) and _distance(unit.cell, shop.cell) < best_distance and _can_enter_shop(unit, shop):
			best = shop
			best_distance = _distance(unit.cell, shop.cell)
	if best and retreat and best.unit_id == "depot":
		for truck in _match.units:
			if truck.team == _team and truck.unit_id == AiBuilder.REPAIR and truck.disabled_turns == 0 \
					and _distance(truck.cell, unit.cell) <= best_distance * 2 and builder.nearest_patient(truck) == unit:
				return null                        # the repair vehicle comes to it
	return best


## Can the unit get to the workshop? Aircraft always (they land on it), otherwise a reachable neighbour cell.
func _can_enter_shop(unit: UnitState, shop: UnitState) -> bool:
	if _match.pathfinder.flies(unit):
		return true
	for c in AiBuilder._ring(shop.occupied_cells()):
		if c == unit.cell or builder.can_reach(unit, c):
			return true
	return false


func _shop_reason(unit: UnitState) -> String:
	return "needs service" if needs_retreat(unit) else "upgrade"


## Where this ship should go: [cell, reason].
func _ship_goal(unit: UnitState, ships: int) -> Array:
	var station := _station_cell()
	var attacking := not needs_retreat(unit) and ships >= SHIPS_TO_ATTACK and _match.turn >= _attack_turn()
	var targets := (_known_enemies() if attacking else _visible_enemies()).filter(func(o: UnitState) -> bool:
		return _match.combat.can_target(unit, o) and (attacking or station.x < 0 or _distance(o.cell, station) <= DEFEND_RANGE))
	targets.sort_custom(func(a: UnitState, b: UnitState) -> bool:
		return _distance(unit.cell, a.cell) < _distance(unit.cell, b.cell))
	for i in mini(SCOUT_TRIES, targets.size()):             # coast may be in the way: the next target within reach
		var path := _match.pathfinder.find_path_into_range(unit, targets[i].cell, unit.data.weapon.range)
		if not path.is_empty():
			return [path[-1], "attacks %s %s" % [targets[i].display_name(), _cell_text(targets[i].cell)]]
	for yard in _match.units:
		if yard.team == _team and yard.unit_id == AiBuilder.SHIPYARD:
			if _distance(unit.cell, yard.cell) <= SHIP_POST:
				return [unit.cell, "at shipyard"]
			return [_path_end(_match.pathfinder.find_path_into_range(unit, yard.cell, SHIP_POST), unit), "back to shipyard"]
	return [unit.cell, "no shipyard"]


## Next free own landing pad, (-1,-1) = none (also none that another aircraft is already heading for).
func _free_pad(unit: UnitState) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := 1 << 30
	for pad in _match.units:
		if pad.team != _team or pad.unit_id != Construction.LANDING_PAD or pad.at_site() \
				or not _match.is_free(pad.cell):
			continue
		var taken := false
		for other in _match.units:
			if other != unit and other.team == _team and not other.path.is_empty() and other.path[-1] == pad.cell:
				taken = true
		var d := _distance(unit.cell, pad.cell)
		if not taken and d < best_distance:
			best = pad.cell
			best_distance = d
	return best


## Infiltrator: sneaks to the next known enemy with electronics and disables it; from STEAL_FROM it steals
## already disabled vehicles. If it finds no path, it waits on a guard spot.
func _infiltrator_action() -> Dictionary:
	for unit in _match.units:
		if unit.team != _team or unit.unit_id != AiBuilder.INFILTRATOR or _moved.has(unit):
			continue
		var targets := _known_enemies().filter(func(o: UnitState) -> bool: return o.data.res_name in Infiltration.ELECTRONIC)
		var steal_allowed := _match.config.computer_level >= STEAL_FROM
		if steal_allowed:
			targets.append_array(_known_aliens())       # from expert: capture alien wrecks, those first
		targets.sort_custom(func(a: UnitState, b: UnitState) -> bool:
			return _infiltrator_rank(unit, a) < _infiltrator_rank(unit, b))
		for target: UnitState in targets:
			if unit.shots > 0 and target.disabled_turns > 0 and steal_allowed and _match.infiltration.can_sabotage(unit, target, true):
				return {"kind": "sabotage", "unit": unit, "target": target, "steal": true, "why": "steal disabled unit"}
			if unit.shots > 0 and _match.infiltration.can_sabotage(unit, target, false):
				return {"kind": "sabotage", "unit": unit, "target": target, "steal": false, "why": "disable"}
		if _infiltrator_steps.has(unit) or unit.moves_left <= 0:   # set off once per turn, afterwards only strike
			_moved[unit] = true
			continue
		_infiltrator_steps[unit] = true
		for i in mini(INFILTRATOR_TARGETS, targets.size()):
			var target: UnitState = targets[i]
			if target.disabled_turns > 0 and not (steal_allowed and target.data.is_mobile()):
				continue
			var path := _match.pathfinder.find_path_into_range(unit, target.cell, 1)
			if not path.is_empty():
				return {"kind": "move", "unit": unit, "cell": path[-1], "why": "sneaks to %s %s" % [target.display_name(), _cell_text(target.cell)]}
		var post := _guard_cell(unit, unit.uid)
		if post != unit.cell:
			return {"kind": "move", "unit": unit, "cell": post, "why": "guard post"}
	return {}


## Order of the infiltrator targets: the nearest first, alien wrecks count as nearer (original: priority 0x08).
func _infiltrator_rank(unit: UnitState, target: UnitState) -> int:
	return _distance(unit.cell, target.cell) - (ALIEN_PREFERENCE if target.team == _match.alien_team else 0)


## Transporter (no land route to the enemy, from the attack turn): loads a part of the troop at home, drops it near the
## known enemy and fetches the next ones; the guards stay. If no enemy over there is known yet,
## it brings a scout to the next unexplored land area.
func _transport_action() -> Dictionary:
	if not builder.uses_transports() or _match.turn < _attack_turn():
		return {}
	for unit in _match.units:
		if unit.team != _team or unit.unit_id not in [AiBuilder.AIR_TRANSPORT, AiBuilder.SEA_TRANSPORT] or unit.disabled_turns > 0:
			continue
		var steps: int = _transport_steps.get(unit, 0)
		if steps >= unit.data.storage * 3:
			continue
		_transport_steps[unit] = steps + 1
		var action := _transport_step(unit)
		if action.get("kind") == "move":
			if _transport_moved.get(unit) == unit.cell:    # the points do not suffice for another cell
				action = {}
			else:
				_transport_moved[unit] = unit.cell
		if not action.is_empty():
			return action
		_transport_steps[unit] = unit.data.storage * 3
	return {}


func _transport_step(carrier: UnitState) -> Dictionary:
	# Whoever is already on the way to it keeps going (the trip often takes several turns), unless it must withdraw.
	var wanted := _passengers(carrier)
	for unit in _match.units:
		if unit.boarding == carrier and unit.team == _team and unit not in wanted and not needs_retreat(unit):
			wanted.append(unit)
	# passengers only those who can also reach the transporter – otherwise it waits forever or shuttles
	var passengers: Array[UnitState] = []
	passengers.assign(wanted.filter(func(u: UnitState) -> bool: return _can_reach_carrier(u, carrier)))
	for unit in _match.units:
		if unit.boarding == carrier and unit not in passengers:
			unit.boarding = null                       # should no longer come along or cannot get there: guard again
	var away := _distance(carrier.cell, _station_cell()) > TRANSPORT_HOME
	var full := carrier.loaded.size() >= carrier.data.storage
	if not carrier.loaded.is_empty() and (full or away or passengers.is_empty()):
		return _deliver(carrier)                       # full, on the way or nobody else coming: go
	_drops.erase(carrier)
	var enough := not _far_enemies().is_empty() and wanted.size() >= TRANSPORT_MIN   # all who should come along
	if passengers.is_empty() and _far_enemies().is_empty() and _explore_region() >= 0:
		return _explore_with(carrier)
	if passengers.is_empty() or (carrier.loaded.is_empty() and not enough and not _far_enemies().is_empty()):
		return _transport_home(carrier)
	if not _match.logistics.air_carrier(carrier):                # ship: first to the own coast
		var home := _transport_home(carrier)
		if not home.is_empty():
			return home
	var ready := passengers.filter(func(u: UnitState) -> bool: return not _moved.has(u) and u.moves_left > 0)
	if ready.is_empty():
		return {}                                  # all on their way for this turn: wait
	var on_way := ready.filter(func(u: UnitState) -> bool: return u.boarding == carrier)
	var unit: UnitState = on_way[0] if not on_way.is_empty() else _nearest(carrier, ready)
	_moved[unit] = true
	return {"kind": "board", "unit": unit, "target": carrier, "why": "transport across water"}


## Can the unit get next to the transporter (or does it already stand there)? The air transport always – it picks them up.
func _can_reach_carrier(unit: UnitState, carrier: UnitState) -> bool:
	if _match.logistics.air_carrier(carrier) or _match.logistics.boards_now(carrier, unit):
		return true
	for c in AiBuilder._ring(carrier.occupied_cells()):
		if _match.map.has_cell(c) and _match.pathfinder.can_enter(unit, c) and builder.can_reach(unit, c):
			return true
	return false


## Who should ride along: a share of the troop standing at home; the first HOME_GUARD stay as guards.
func _passengers(carrier: UnitState) -> Array[UnitState]:
	var result: Array[UnitState] = []
	var home := builder.home_land()
	var fighters: Array[UnitState] = []
	var sent := 0
	for unit in _army():
		if unit.unit_id == SCOUT:
			continue
		if home.has(unit.cell):
			if not needs_retreat(unit) and _shop_for(unit, true) == null:   # first into the workshop
				fighters.append(unit)
		else:
			sent += 1
	for other in _match.units:
		if other.team == _team and other.unit_id in [AiBuilder.AIR_TRANSPORT, AiBuilder.SEA_TRANSPORT]:
			sent += other.loaded.size()
	if _far_enemies().is_empty():                  # no target yet: a scout explores
		if _explore_region() >= 0 and carrier.loaded.is_empty():
			for unit in _army():
				if unit.unit_id == SCOUT and home.has(unit.cell) and not _moved.has(unit) and _match.logistics.can_load(carrier, unit):
					result.append(unit)
					break
		return result
	var wanted := floori((fighters.size() + sent) * _share()) - sent
	for i in range(fighters.size() - 1, HOME_GUARD - 1, -1):
		if result.size() >= wanted:
			break
		if not _moved.has(fighters[i]) and _match.logistics.can_load(carrier, fighters[i]):
			result.append(fighters[i])
	return result


## Known enemies on other land areas.
func _far_enemies() -> Array[UnitState]:
	var home := builder.home_land()
	var result: Array[UnitState] = []
	for other in _known_enemies():
		if _match.map.is_land(other.cell) and not home.has(other.cell):
			result.append(other)
	return result


## Next unexplored land area (index in land_regions, the largest first), -1 = none left.
func _explore_region() -> int:
	var regions := builder.land_regions()
	var station := _station_cell()
	for i in regions.size():
		if not _explored.has(i) and not regions[i].has(station) and regions[i].size() >= GUARD_DISTANCE * GUARD_DISTANCE:
			return i
	return -1


## No scout at hand: the empty transporter looks for itself. Once arrived, the land area is done.
func _explore_with(carrier: UnitState) -> Dictionary:
	var index := _explore_region()
	var goal := Vector2i(-1, -1)
	for cell: Vector2i in builder.land_regions()[index]:
		if goal.x < 0 or _distance(cell, carrier.cell) < _distance(goal, carrier.cell):
			goal = cell
	var path := _match.pathfinder.find_path_into_range(carrier, goal, carrier.data.scan)
	if path.is_empty():
		_explored[index] = true                    # already close enough or not reachable
		return {}
	return {"kind": "move", "unit": carrier, "cell": path[-1], "why": "looks for the enemy"} if carrier.moves_left > 0 else {}


## With cargo to the drop spot, everyone out there.
func _deliver(carrier: UnitState) -> Dictionary:
	var goal: Vector2i = _drops.get(carrier, Vector2i(-1, -1))
	if goal.x < 0:
		goal = _find_drop(carrier)
		if goal.x < 0:
			return _transport_home(carrier)
		_drops[carrier] = goal
	var air := _match.logistics.air_carrier(carrier)
	if carrier.cell == goal or (not air and (carrier.cell - goal).length_squared() <= 2):
		var cargo: UnitState = carrier.loaded[0]
		var cells := _match.logistics.unload_cells(carrier, cargo)
		if cells.is_empty():
			_drops.erase(carrier)                      # occupied meanwhile: another spot next turn
			return {}
		if _far_enemies().is_empty():
			_explored[_explore_region()] = true
		var cell: Vector2i = goal if goal in cells else cells[0]
		return {"kind": "unload", "unit": carrier, "target": cargo, "cell": cell, "why": "dropped near the enemy"}
	if carrier.moves_left <= 0:
		return {}
	var path := [goal] if air else _match.pathfinder.find_path_into_range(carrier, goal, 1)
	if path.is_empty():
		_drops.erase(carrier)
		return {}
	return {"kind": "move", "unit": carrier, "cell": path[-1], "why": "carries %d to %s" % [carrier.loaded.size(), _cell_text(goal)]}


## Free spot on the land area of the next enemy, about DROP_DISTANCE from it (ship: at the coast and
## reachable). Without a known enemy: the cell of the unexplored land area that is nearest.
func _find_drop(carrier: UnitState) -> Vector2i:
	var target := _nearest(carrier, _far_enemies())
	var regions := builder.land_regions()
	var region := {}
	if target:
		for candidate in regions:
			if candidate.has(target.cell):
				region = candidate
	elif _explore_region() >= 0:
		region = regions[_explore_region()]
	var air := _match.logistics.air_carrier(carrier)
	var scored: Array[Array] = []
	for cell: Vector2i in region:
		if not _match.is_free(cell) or (not air and not _on_coast(cell)):
			continue
		var score := absi(_distance(cell, target.cell) - DROP_DISTANCE) * 4 if target else 0
		scored.append([score + _distance(cell, carrier.cell), cell])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in mini(DROP_TRIES, scored.size()):
		if air or (carrier.cell - scored[i][1]).length_squared() <= 2 \
				or not _match.pathfinder.find_path_into_range(carrier, scored[i][1], 1).is_empty():
			return scored[i][1]
	return Vector2i(-1, -1)


## Does the land here border on water?
func _on_coast(cell: Vector2i) -> bool:
	for d in AiBuilder.NEIGHBORS:
		if _match.map.has_cell(cell + d) and _match.map.get_terrain(cell + d) != MapData.Terrain.LAND:
			return true
	return false


## Back home: aircraft to the station, ship to the own coast. {} = already there.
func _transport_home(carrier: UnitState) -> Dictionary:
	var station := _station_cell()
	if _match.logistics.air_carrier(carrier):
		if _distance(carrier.cell, station) <= TRANSPORT_HOME or carrier.moves_left <= 0:
			return {}
		return {"kind": "move", "unit": carrier, "cell": _path_end(_match.pathfinder.find_path_into_range(carrier, station, GUARD_DISTANCE), carrier), "why": "back home"}
	var coast: Array[Array] = []
	for cell: Vector2i in builder.home_land():
		if _on_coast(cell) and _roomy(cell):
			coast.append([_distance(cell, station), cell])
	coast.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var exits := builder.factory_exits()
	for i in mini(DROP_TRIES, coast.size()):
		var cell: Vector2i = coast[i][1]
		if (carrier.cell - cell).length_squared() <= 2 and not exits.has(carrier.cell):
			return {}
		var path := _match.pathfinder.find_path_into_range(carrier, cell, 1)
		if not path.is_empty() and not exits.has(path[-1]):   # not in front of the shipyard, else it must leave again at once
			return {"kind": "move", "unit": carrier, "cell": path[-1], "why": "to the home coast"} if carrier.moves_left > 0 else {}
	return {}


## Enough room at this coastal cell for the troop to reach the transporter: this many land cells without buildings
## around it (5 × 5), otherwise the units jam between the buildings of the base.
func _roomy(cell: Vector2i) -> bool:
	var free := 0
	for y in range(-2, 3):
		for x in range(-2, 3):
			var c := cell + Vector2i(x, y)
			if _match.map.has_cell(c) and _match.map.get_terrain(c) == MapData.Terrain.LAND:
				var other := _match.unit_at(c)
				if other == null or other.data.is_mobile() or other.data.ground_cover or other.data.connector:
					free += 1
	return free >= ROOMY_COAST


## Almost empty or badly hit: belongs at the base (the trucks help there).
func needs_retreat(unit: UnitState) -> bool:
	return unit.hit_points < unit.data.hit_points * RETREAT_HITS or (unit.data.weapon != null \
			and unit.ammo < unit.data.weapon.ammo * RETREAT_AMMO)


## Head of the squad: whoever is closest to the next known enemy.
func _spearhead(group: Array[UnitState]) -> UnitState:
	var best := group[0]
	var best_distance := 1 << 30
	for unit in group:
		var target := _attack_target(unit)
		var distance := _distance(unit.cell, target.cell) if target else 1 << 29
		if distance < best_distance:
			best = unit
			best_distance = distance
	return best


## A straggler drives to the head; as long as there are any, the rest waits (without a move order) – but at most
## GROUP_MAX_WAIT turns, then it goes on. Whoever has no path to the head leaves the squad.
func _next_straggler(group: Array[UnitState]) -> Dictionary:
	if group.is_empty():
		return {}
	var spearhead := _spearhead(group)
	var behind := false
	for unit: UnitState in group.duplicate():
		if _distance(unit.cell, spearhead.cell) <= GROUP_SPREAD:
			continue
		if _moved.has(unit) or unit.moves_left <= 0:
			behind = true
			continue
		_moved[unit] = true
		var path := _match.pathfinder.find_path_into_range(unit, spearhead.cell, 2)
		if path.is_empty():
			_group.erase(unit)
			continue
		behind = true
		return {"kind": "move", "unit": unit, "cell": path[-1], "why": "catch up with group"}
	if not behind:
		return {}
	if _group_wait_turn != _match.turn:
		_group_wait_turn = _match.turn
		_group_waited += 1
	if _group_waited > GROUP_MAX_WAIT:
		_group_waited = 0
		return {}                                  # waited long enough: the head moves on
	for unit in group:
		_moved[unit] = true
	return {}


## Target of the squad: the known enemy closest to the lead unit.
func _attack_target(leader: UnitState) -> UnitState:
	return _nearest(leader, _known_enemies())


func _own_armed() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit in _match.units:
		if unit.team == _team and unit.data.weapon and unit.ammo > 0 and unit.shots > 0 and not _skipped.has(unit) \
				and unit.unit_id != AiBuilder.INFILTRATOR:     # does not shoot, that would give it away
			result.append(unit)
	return result


## Mobile combat units of the team (fixed order: by number – so each keeps its guard spot).
func _army() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit in _match.units:
		if unit.team == _team and unit.data.is_mobile() and unit.data.weapon and unit.unit_id not in NOT_ARMY \
				and unit.data.movement.terrain in [MovementData.TerrainType.LAND, MovementData.TerrainType.AMPHIBIOUS]:
			result.append(unit)
	result.sort_custom(func(a: UnitState, b: UnitState) -> bool: return a.uid < b.uid)
	return result


## Whom this unit can hit from here: armed enemies first, then the weakest.
func _best_target(unit: UnitState) -> UnitState:
	var best: UnitState = null
	var best_score := INF
	for other in _visible_enemies():
		if not _match.combat.can_fire_at(unit, other):
			continue
		var score := float(other.hit_points) - (1000.0 if other.data.weapon else 0.0)
		if score < best_score:
			best = other
			best_score = score
	return best


func _visible_enemies() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for other in _match.units:
		if other.team != _team and _is_ai_target(other) and _match.sees(_team, other):
			result.append(other)
	return result


## The AI does not attack roads, bridges, platforms and landing pads, it can use them itself;
## mines it does (original AiPlayer::UnitSpotted: GROUND_COVER except mines does not count as an enemy).
## Alien wrecks (original AiPlayer): never the buildings; destroy the vehicles below expert, from expert do not
## fire at them – the infiltrator takes them (see _infiltrator_action).
func _is_ai_target(other: UnitState) -> bool:
	if other.team == _match.alien_team:
		return other.data.is_mobile() and not _captures_aliens()
	return not other.data.ground_cover or other.unit_id in Mines.MINE_LAYERS.values()


## From expert the AI captures alien vehicles with the infiltrator (original: opponent >= OPPONENT_TYPE_EXPERT).
func _captures_aliens() -> bool:
	return _match.config.computer_level >= STEAL_FROM


## Known alien vehicles (still disabled).
func _known_aliens() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for other in _match.units:
		if other.team == _match.alien_team and other.data.is_mobile() and _match.visibility.knows(_team, other):
			result.append(other)
	return result


## Where a unit outside the squad should go: [cell, reason] – its own cell = stay put.
## Scouts explore; the others attack enemies near the station, else guard spot.
func _goal(unit: UnitState, index: int) -> Array:
	if unit.unit_id == SCOUT and not needs_retreat(unit):
		return [_scout(unit), "scouting"]
	var station := _station_cell()
	var target := _nearest(unit, _visible_enemies().filter(func(o: UnitState) -> bool:
		return _match.combat.can_target(unit, o) and (station.x < 0 or _distance(o.cell, station) <= DEFEND_RANGE)))
	if target:
		return [_path_end(_match.pathfinder.find_path_into_range(unit, target.cell, unit.data.weapon.range), unit),
				"defend against %s %s" % [target.display_name(), _cell_text(target.cell)]]
	# Dropped over there, but no enemy known (any more): the guard spot at home is unreachable – look for the
	# enemy on the foreign land area instead of standing still
	if builder.uses_transports() and not builder.home_land().has(unit.cell) and not needs_retreat(unit):
		return [_scout(unit, _land_of(unit.cell)), "searches foreign land"]
	# Below expert (original AiPlayer: alien vehicles as targets, also out of range): a few after the
	# guards drive to known alien wrecks and destroy them
	if not _captures_aliens() and index >= HOME_GUARD and index < HOME_GUARD + ALIEN_HUNTERS and not needs_retreat(unit):
		var wreck := _nearest(unit, _known_aliens().filter(func(o: UnitState) -> bool:
			return _match.combat.can_target(unit, o) and (station.x < 0 or _distance(o.cell, station) <= ALIEN_HUNT_RANGE)))
		if wreck:
			var cell := _path_end(_match.pathfinder.find_path_into_range(unit, wreck.cell, unit.data.weapon.range), unit)
			if cell != unit.cell:
				return [cell, "destroys alien %s %s" % [wreck.display_name(), _cell_text(wreck.cell)]]
	return [_guard_cell(unit, index), "retreat, needs help" if needs_retreat(unit) else "guard post"]


## Clear a factory exit (original TaskActivate → TaskClearZone): whoever stands idle next to an own
## factory drives a bit away so that finished units can come out. Constructors and engineers only if
## the factory cannot get out right now – otherwise they may be working there.
func _clear_exit_action(exits: Dictionary) -> Dictionary:
	for unit in _match.units:
		if unit.team != _team or not exits.has(unit.cell) or _moved.has(unit) or unit.moves_left <= 0 \
				or not unit.data.is_mobile() or unit.data.target_class() == "air" or unit.disabled_turns > 0 \
				or unit.order not in [UnitState.Order.NONE, UnitState.Order.SENTRY] or not unit.path.is_empty():
			continue
		var factory: UnitState = exits[unit.cell]
		if unit.unit_id in [AiBuilder.CONSTRUCTOR, AiBuilder.ENGINEER] \
				and (factory.order != UnitState.Order.BUILD_DONE or builder.factory_can_exit(factory)):
			continue
		_moved[unit] = true
		var cell := _clear_cell(unit, exits)
		if cell != unit.cell:
			return {"kind": "move", "unit": unit, "cell": cell,
					"why": "clears exit of %s %s" % [factory.display_name(), _cell_text(factory.cell)]}
	return {}


## Next free cell outside the factory exits that the unit reaches (at most CLEAR_RANGE away).
func _clear_cell(unit: UnitState, exits: Dictionary) -> Vector2i:
	var tries := 0
	for r in range(1, CLEAR_RANGE + 1):
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(y)) != r:
					continue
				var c := unit.cell + Vector2i(x, y)
				if exits.has(c) or not _match.map.has_cell(c) or not _match.is_free(c) or _chokepoint(c) \
						or not _match.pathfinder.can_enter(unit, c):
					continue
				var path := _match.pathfinder.find_path(unit, c)
				if not path.is_empty():
					return path[-1]
				tries += 1
				if tries >= CLEAR_TRIES:
					return unit.cell
	return unit.cell


## Guard spot: cells in the ring around the station, every GUARD_SPACING-th, in order all around –
## unit number index takes the index-th reachable free one. Whoever already stands on a spot stays there,
## even if the numbers shift through losses.
func _guard_cell(unit: UnitState, index: int) -> Vector2i:
	var station := _station_cell()
	if station.x < 0:
		return unit.cell
	var slots := _guard_slots(station)
	if slots.is_empty():
		return unit.cell
	var exits := builder.factory_exits()
	if unit.cell in slots and not exits.has(unit.cell):
		return unit.cell
	for i in slots.size():
		var cell := slots[(index + i) % slots.size()]
		if not _match.is_free(cell) or exits.has(cell):
			continue
		if not _match.pathfinder.find_path(unit, cell).is_empty():
			return cell
	return unit.cell


## Guard spots: rings around the 2×2 station, first at distance GUARD_DISTANCE, then GUARD_RING_STEP further
## out each (up to GUARD_RINGS rings), clockwise from the top left, every GUARD_SPACING-th cell. Only land without
## buildings, and only with room around (GUARD_ROOM neighbours without buildings) – otherwise the guards stand in niches
## between the buildings and block each other in. Computed once per turn.
func _guard_slots(station: Vector2i) -> Array[Vector2i]:
	if _slots_turn == _match.turn and not _slots.is_empty():
		return _slots
	var slots: Array[Vector2i] = []
	var exits := builder.factory_exits()
	for r in GUARD_RINGS:
		var d := GUARD_DISTANCE + r * GUARD_RING_STEP
		var ring: Array[Vector2i] = []
		for x in range(-d, d + 2):
			ring.append(station + Vector2i(x, -d))
		for y in range(-d + 1, d + 2):
			ring.append(station + Vector2i(d + 1, y))
		for x in range(d, -d - 1, -1):
			ring.append(station + Vector2i(x, d + 1))
		for y in range(d, -d, -1):
			ring.append(station + Vector2i(-d, y))
		for i in range(0, ring.size(), GUARD_SPACING):
			if _open_land(ring[i]) and _room_around(ring[i]) >= GUARD_ROOM and not _chokepoint(ring[i]) \
					and not _near_exit(ring[i], exits):
				slots.append(ring[i])
	_slots = slots
	_slots_turn = _match.turn
	return slots


## Land without buildings (road, platform and connector do not count, vehicles drive away).
func _open_land(cell: Vector2i) -> bool:
	if not _match.map.has_cell(cell) or not _match.map.is_land(cell):
		return false
	for other in _match.units_at(cell):
		if not other.data.is_mobile() and not other.data.ground_cover and not other.data.connector:
			return false
	return true


## Is a factory or workshop exit at most GUARD_EXIT_GAP cells away? The guard would stand in the way of the
## finished unit there.
func _near_exit(cell: Vector2i, exits: Dictionary) -> bool:
	for y in range(-GUARD_EXIT_GAP, GUARD_EXIT_GAP + 1):
		for x in range(-GUARD_EXIT_GAP, GUARD_EXIT_GAP + 1):
			if exits.has(cell + Vector2i(x, y)):
				return true
	return false


## Drivable ground without buildings (also shore), for room around and bottlenecks.
func _open_ground(cell: Vector2i) -> bool:
	if not _match.map.has_cell(cell):
		return false
	var terrain := _match.pathfinder.terrain_at(cell)
	if terrain != MapData.Terrain.LAND and terrain != MapData.Terrain.SHORE:
		return false
	for other in _match.units_at(cell):
		if not other.data.is_mobile() and not other.data.ground_cover and not other.data.connector:
			return false
	return true


const RING: Array[Vector2i] = [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0),
		Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0)]


func _room_around(cell: Vector2i) -> int:
	var room := 0
	for d in RING:
		if _open_ground(cell + d):
			room += 1
	return room


## Bottleneck: the free neighbour cells are only connected via this cell (two or more separate pieces in the
## ring around it). Whoever stands here blocks the way – no guard spot and no evasion cell.
func _chokepoint(cell: Vector2i) -> bool:
	var open: Array[bool] = []
	for d in RING:
		open.append(_open_ground(cell + d))
	var runs := 0
	for i in RING.size():
		if open[i] and not open[(i + RING.size() - 1) % RING.size()]:
			runs += 1
	return runs > 1


## Enemies the team has discovered before (buildings stay known).
func _known_enemies() -> Array[UnitState]:
	var result: Array[UnitState] = []
	for other in _match.units:
		if other.team != _team and _is_ai_target(other) and _match.visibility.knows(_team, other):
			result.append(other)
	return result


## Exploring: every scout drives aimlessly – a random target, once arrived (or unreachable) the
## next. area (cells as keys): targets only there, e.g. on the land area the unit stands on.
func _scout(unit: UnitState, area := {}) -> Vector2i:
	var goal: Vector2i = _scout_goals.get(unit, Vector2i(-1, -1))
	if goal.x < 0 or _distance(unit.cell, goal) <= 3 or (not area.is_empty() and not area.has(goal)):
		goal = _random_cell(area)
	for i in SCOUT_TRIES:
		var path := _match.pathfinder.find_path_into_range(unit, goal, 3)
		if not path.is_empty():
			_scout_goals[unit] = goal
			return path[-1]
		goal = _random_cell(area)
	return unit.cell


func _random_cell(area := {}) -> Vector2i:
	if not area.is_empty():
		var cells := area.keys()
		return cells[_rng.randi_range(0, cells.size() - 1)]
	var size := _match.map.size
	return Vector2i(_rng.randi_range(2, size.x - 3), _rng.randi_range(2, size.y - 3))


## The land area this cell belongs to (empty if none).
func _land_of(cell: Vector2i) -> Dictionary:
	for region in builder.land_regions():
		if region.has(cell):
			return region
	return {}


func _path_end(path: Array[Vector2i], unit: UnitState) -> Vector2i:
	return path[-1] if not path.is_empty() else unit.cell


func _nearest(unit: UnitState, candidates: Array) -> UnitState:
	var best: UnitState = null
	var best_distance := 1 << 30
	for other: UnitState in candidates:
		var d := _distance(unit.cell, other.cell)
		if d < best_distance:
			best = other
			best_distance = d
	return best


func _station_cell() -> Vector2i:
	return _match.landing_sites.get(_team, Vector2i(-1, -1))


static func _cell_text(cell: Vector2i) -> String:
	return "(%d,%d)" % [cell.x, cell.y]


static func _distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))
