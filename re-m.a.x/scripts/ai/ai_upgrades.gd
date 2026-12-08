class_name AiUpgrades
extends RefCounted
## Upgrades of the computer as in the original (AiPlayer::ChooseUpgrade, ChooseInitialUpgrades): per character a
## list of unit and value, the cheapest step is always bought. In the purchase before the game a part of the
## credit by difficulty, in the game from IN_GAME_FROM everything the refinery brings in.

## Part of the credit for upgrades in the purchase, per difficulty (original: mostly a quarter to a half)
const START_SHARE := [0.1, 0.15, 0.25, 0.35, 0.4, 0.5]
const IN_GAME_FROM := 2                    # from this difficulty also in the game (beginner and easy only in the purchase)
const ATTACK := "weapon.attack"
const RANGE := "weapon.range"
const ARMOR := "armor"
const HITS := "hit_points"
const SPEED := "movement.points"
const SCAN := "scan"
const LISTS := {
	ComputerPlayer.Strategy.SCOUT: [["scout", SPEED], ["scout", SCAN], ["scout", ATTACK], ["tank", ATTACK], ["tank", ARMOR],
			["rocket_launcher", ATTACK], ["mobile_anti_aircraft", ATTACK]],
	ComputerPlayer.Strategy.DEFENDER: [["gun_turret", ATTACK], ["gun_turret", ARMOR], ["gun_turret", HITS], ["anti_aircraft", ATTACK],
			["tank", ATTACK], ["tank", ARMOR], ["tank", HITS], ["rocket_launcher", RANGE], ["mobile_anti_aircraft", ATTACK]],
	ComputerPlayer.Strategy.BUILDER: [["tank", ATTACK], ["tank", ARMOR], ["assault_gun", ATTACK], ["missile_crawler", ATTACK],
			["gun_turret", ATTACK], ["mobile_anti_aircraft", ATTACK]],
	ComputerPlayer.Strategy.STORMER: [["tank", ATTACK], ["tank", ARMOR], ["tank", HITS], ["tank", SPEED], ["assault_gun", ATTACK],
			["assault_gun", RANGE], ["rocket_launcher", ATTACK], ["missile_crawler", ATTACK]],
}
## In addition for later aircraft, from AiBuilder.AIR_FROM (they cannot be bought at the start)
const AIR_LIST := [["fighter", ATTACK], ["fighter", HITS], ["ground_attack_plane", ATTACK], ["ground_attack_plane", ARMOR]]
## In addition for later ships if the map has water
const SEA_LIST := [["corvette", ATTACK], ["gunboat", ATTACK], ["gunboat", ARMOR], ["submarine", ATTACK]]


## Purchase before the game: writes the upgrades into the player, returns the price.
static func buy_at_start(player: PlayerSetup, stats: TeamUnits, strategy: ComputerPlayer.Strategy, level: int,
		credits: int, rng: RandomNumberGenerator, sea: bool) -> int:
	var budget := int(credits * START_SHARE[clampi(level, 0, START_SHARE.size() - 1)] * rng.randf_range(0.75, 1.25))
	var result := plan(stats, _list(strategy, level, sea), budget, func(_field: String, _base: int) -> int: return 0)
	player.upgrades = result.deltas
	return result.spent


## In the game: buy from the credit. Returns the purchase ({unit_id: {field: plus}}, {} = nothing).
static func buy_in_game(match_state: MatchState, team: int, strategy: ComputerPlayer.Strategy, sea: bool) -> Dictionary:
	if match_state.config.computer_level < IN_GAME_FROM:
		return {}
	var share := func(field: String, base: int) -> int: return match_state.workshop.research_share(team, field, base)
	var result := plan(match_state.teams[team], _list(strategy, match_state.config.computer_level, sea),
			match_state.teams[team].credits, share)
	if result.spent > 0:
		match_state.workshop.buy_upgrades(team, result.deltas)
	return result.deltas


## Always the cheapest step as long as the budget suffices: {"deltas": {unit_id: {field: plus}}, "spent": price}.
## research_share: Callable(field, base value) – what research contributes does not count for the price.
static func plan(stats: TeamUnits, list: Array, budget: int, research_share: Callable) -> Dictionary:
	var deltas := {}
	var spent := 0
	while true:
		var best: Array = []
		var best_cost := Upgrades.COST_LIMIT
		for item: Array in list:
			var base_value := Upgrades.value(stats.base_stats(item[0]), item[1])
			if base_value <= 0:
				continue
			var plus: int = deltas.get(item[0], {}).get(item[1], 0)
			var current: int = Upgrades.value(stats.get_stats(item[0]), item[1]) + plus - research_share.call(item[1], base_value)
			var cost := Upgrades.cost(_entry(item[1]), current, base_value)
			if cost < best_cost:
				best_cost = cost
				best = item
		if best.is_empty() or spent + best_cost > budget:
			break
		var step := Upgrades.step(Upgrades.value(stats.base_stats(best[0]), best[1]))
		var unit_deltas: Dictionary = deltas.get_or_add(best[0], {})
		unit_deltas[best[1]] = unit_deltas.get(best[1], 0) + step
		spent += best_cost
	return {"deltas": deltas, "spent": spent}


static func _list(strategy: ComputerPlayer.Strategy, level: int, sea: bool) -> Array:
	if level < AiBuilder.AIR_FROM:
		return LISTS[strategy]
	return LISTS[strategy] + AIR_LIST + SEA_LIST if sea else LISTS[strategy] + AIR_LIST


static func _entry(field: String) -> Array:
	for entry: Array in Upgrades.ATTRIBUTES:
		if entry[0] == field:
			return entry
	return []
