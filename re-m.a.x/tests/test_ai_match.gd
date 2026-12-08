extends GutTest
## AI against AI without a game world: real map, landing as in the game, computer turns via ComputerTurn with
## the RulesExecutor (rules only, at once). Checks that the AI plays without errors over turns, makes progress
## and plays exactly the same match with the same seed.

const MAP_ID := "snow_1"
const SETTINGS := preload("res://resources/game/resource_gen_settings.tres")


## Match as from the start menu: team 0 human (does nothing), teams 1 and 2 computer.
func new_match(seed_value: int) -> MatchState:
	var config := GameConfig.new()
	config.map_id = MAP_ID
	config.match_seed = seed_value
	config.computer_level = 2
	for i in 3:
		var player := PlayerSetup.new()
		player.team = i
		player.kind = PlayerSetup.Kind.HUMAN if i == 0 else PlayerSetup.Kind.COMPUTER
		config.players.append(player)
	var match_state := MatchState.new(config, MapData.load_map(MAP_ID))
	var landing := StartRules.computer_landing(match_state.map, [] as Array[Vector2i], match_state.rng("test_landing"))
	match_state.land(0, landing, SETTINGS)
	return match_state


## Play turns: the human ends its turn at once, the computers play theirs fully.
func play_rounds(match_state: MatchState, rounds: int) -> void:
	var computers := {}
	var last := match_state.turn + rounds
	while match_state.turn < last and match_state.phase == MatchState.Phase.PLAYING:
		var team := match_state.active_team
		if match_state.is_computer(team):
			if not computers.has(team):
				computers[team] = ComputerPlayer.new(match_state, team)
			await ComputerTurn.new(match_state, computers[team], RulesExecutor.new(match_state)).play(team)
		match_state.end_team_turn()


func count(match_state: MatchState, team: int, mobile: bool) -> int:
	return match_state.units.filter(func(u: UnitState) -> bool:
			return u.team == team and u.data.is_mobile() == mobile).size()


func test_computers_play_and_grow() -> void:
	var match_state := new_match(7)
	var start := {1: count(match_state, 1, false), 2: count(match_state, 2, false)}
	await play_rounds(match_state, 12)
	assert_eq(match_state.turn, 13)
	for team in [1, 2]:
		assert_gt(count(match_state, team, false), start[team], "Team %d hat gebaut" % team)
		assert_gt(count(match_state, team, true), 0, "Team %d hat Fahrzeuge" % team)


func test_same_seed_same_match() -> void:
	var a := new_match(11)
	var b := new_match(11)
	await play_rounds(a, 6)
	await play_rounds(b, 6)
	var sa := JSON.stringify(a.to_dict(), "", true)
	var sb := JSON.stringify(b.to_dict(), "", true)
	assert_eq(sa.hash(), sb.hash(), "gleicher Seed, gleiche Partie")
	assert_gt(a.units.size(), 0)


func test_other_seed_other_match() -> void:
	var a := new_match(11)
	var b := new_match(12)
	await play_rounds(a, 3)
	await play_rounds(b, 3)
	assert_ne(JSON.stringify(a.to_dict(), "", true).hash(), JSON.stringify(b.to_dict(), "", true).hash())
