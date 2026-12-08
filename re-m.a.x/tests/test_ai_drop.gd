extends MatchTest
## AI air transport drops combat units on the enemy's island: afterwards they attack by themselves
## (original: dropped units do not wait until they are fired at). Two islands, water in between;
## team 0 (human) does nothing, team 1 (computer) plays its turns via ComputerTurn without a picture.

const HOME := Vector2i(5, 12)          # station of the AI, left island
const ENEMY := Vector2i(40, 12)        # station of the human, right island
const OFFSHORE := Vector2i(22, 11)     # the loaded transporter stands here, above the water in front of the island

var ai: ComputerPlayer


func before_each() -> void:
	var map := land_map(Vector2i(48, 24))
	for y in 24:
		for x in range(18, 24):
			set_terrain(map, Vector2i(x, y), MapData.Terrain.WATER)
	match_state = make_match(map)
	match_state.config.computer_level = 2
	match_state.landing_sites = {0: ENEMY, 1: HOME}
	match_state.turn = 60                          # long after the attack turn
	match_state.active_team = 1
	spawn("power_station", 1, HOME)
	ai = ComputerPlayer.new(match_state, 1)


## Loaded air transport in front of the enemy's island; the AI drops by itself (ComputerPlayer._deliver).
func load_transport() -> Array[UnitState]:
	var carrier := spawn("air_transport", 1, OFFSHORE)
	var troops: Array[UnitState] = []
	for id in ["rocket_launcher", "rocket_launcher", "infantry"]:
		var unit := spawn(id, 1, HOME + Vector2i(2, troops.size()))
		match_state.logistics.load_unit(carrier, unit)
		troops.append(unit)
	return troops


## Until all are dropped (at most turns turns of the AI).
func play_until_dropped(troops: Array[UnitState], turns: int) -> void:
	for i in turns:
		if troops.all(func(u: UnitState) -> bool: return u in match_state.units):
			return
		await play_ai_turns(1)


## Play AI turns; the human ends each of its turns at once.
func play_ai_turns(turns: int) -> void:
	var played := 0
	while played < turns and match_state.phase == MatchState.Phase.PLAYING:
		if match_state.active_team == 1:
			await ComputerTurn.new(match_state, ai, RulesExecutor.new(match_state)).play(1)
			played += 1
		match_state.end_team_turn()


## An enemy building is known (a scout saw it and fell), but cannot be seen right now.
## Dropping happens about DROP_DISTANCE in front of it – the missile launchers (range 7, sight 4) then almost
## have it in range and still have to get closer until they see it; then they shoot.
func test_dropped_troops_attack_known_building() -> void:
	var plant := spawn("power_station", 0, ENEMY + Vector2i(0, -2))
	var spotter := spawn("scout", 1, plant.cell + Vector2i(-3, 0))
	match_state.remove(spotter)
	assert_true(match_state.visibility.knows(1, plant), "bekannt")
	assert_false(match_state.sees(1, plant), "aber gerade nicht zu sehen")
	var troops: Array[UnitState] = []              # already dropped, as after test_dropped_troops_attack_known_building
	for id in ["rocket_launcher", "rocket_launcher", "infantry"]:
		troops.append(spawn(id, 1, Vector2i(30, 10 + 2 * troops.size())))
	for unit in troops:
		assert_gt(unit.cell.x, 23, "auf der Insel des Gegners")
	var full := plant.hit_points
	await play_ai_turns(4)
	assert_true(plant not in match_state.units or plant.hit_points < full, "abgesetzte Truppe greift von selbst an")


## No enemy known (the target has driven out of sight): the troop searches on the foreign island
## instead of wanting to reach its unreachable guard spot at home and standing still.
func test_dropped_troops_search_without_known_enemy() -> void:
	var troops: Array[UnitState] = []              # already dropped, as after test_dropped_troops_attack_known_building
	for id in ["rocket_launcher", "rocket_launcher", "infantry"]:
		troops.append(spawn(id, 1, Vector2i(30, 10 + 2 * troops.size())))
	var start: Array[Vector2i] = []
	for unit in troops:
		start.append(unit.cell)
	await play_ai_turns(1)
	for i in troops.size():
		assert_ne(troops[i].cell, start[i], "%s fährt los" % troops[i].unit_id)
		assert_gt(troops[i].cell.x, 23, "bleibt auf der fremden Insel")
