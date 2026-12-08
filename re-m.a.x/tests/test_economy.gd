extends MatchTest
## Economy per start of turn: networks, mining, power, fuel, storage, refinery.
## Mine always at (4, 4): raw material (4, 4), gold (5, 4), fuel (5, 5) – grid as in the original.

const MINE_CELL := Vector2i(4, 4)


func set_deposit(raw: int, fuel: int, gold: int) -> void:
	match_state.resources.set_amount(MINE_CELL, raw)
	match_state.resources.set_amount(MINE_CELL + Vector2i(1, 1), fuel)
	match_state.resources.set_amount(MINE_CELL + Vector2i(1, 0), gold)


func run_turn() -> Array:
	var notes := []
	Economy.run_turn(match_state, 0, notes)
	return notes


func has_note(notes: Array, kind: String) -> bool:
	return notes.any(func(n: Array) -> bool: return n[0] == kind)


func test_initial_mining_fuel_first_then_raw() -> void:
	set_deposit(10, 8, 4)
	var mine := spawn("mining_station", 0, MINE_CELL)
	# first 2 fuel (one generator), then raw material, then the remaining fuel, then gold
	assert_eq(mine.raw_mining, 10)
	assert_eq(mine.fuel_mining, 6)
	assert_eq(mine.gold_mining, 0)
	assert_eq(mine.raw_mining + mine.fuel_mining + mine.gold_mining, Economy.MINE_OUTPUT)


func test_mining_is_limited_by_deposit() -> void:
	set_deposit(3, 2, 1)
	var mine := spawn("mining_station", 0, MINE_CELL)
	assert_eq([mine.raw_mining, mine.fuel_mining, mine.gold_mining], [3, 2, 1])


func test_complexes_by_touching_edges() -> void:
	var a := spawn("storage_unit", 0, Vector2i(2, 2))
	var b := spawn("storage_unit", 0, Vector2i(3, 2))
	var corner := spawn("storage_unit", 0, Vector2i(4, 3))   # only diagonally: own network
	var enemy := spawn("storage_unit", 1, Vector2i(2, 3))
	var group := Economy.complex_of(match_state, a)
	assert_has(group, b)
	assert_does_not_have(group, corner)
	assert_does_not_have(group, enemy)
	assert_eq(Economy.complexes(match_state, 0).size(), 2)


func test_connector_joins_complexes() -> void:
	var a := spawn("storage_unit", 0, Vector2i(2, 2))
	var b := spawn("storage_unit", 0, Vector2i(4, 2))
	assert_eq(Economy.complexes(match_state, 0).size(), 2)
	spawn("connector", 0, Vector2i(3, 2))
	assert_eq(Economy.complexes(match_state, 0).size(), 1)
	assert_has(Economy.complex_of(match_state, a), b)


func test_mine_without_power_is_switched_off() -> void:
	set_deposit(10, 6, 0)
	var mine := spawn("mining_station", 0, MINE_CELL)
	var notes := run_turn()
	assert_false(mine.powered)
	assert_eq(mine.cargo, 0, "aus: keine Förderung")
	assert_true(has_note(notes, Economy.MORE_OFF))


func test_generator_is_switched_on_when_power_is_short() -> void:
	set_deposit(10, 6, 0)
	var mine := spawn("mining_station", 0, MINE_CELL)
	var generator := match_state.spawn("power_generator", 0, Vector2i(6, 4))   # off after building
	assert_false(generator.powered)
	var notes := run_turn()
	assert_true(generator.powered)
	assert_true(mine.powered)
	assert_true(has_note(notes, Economy.MORE_ON))


func test_raw_goes_into_storage_until_full() -> void:
	set_deposit(10, 6, 0)
	var mine := spawn("mining_station", 0, MINE_CELL)
	spawn("power_generator", 0, Vector2i(6, 4))
	var notes := run_turn()
	assert_eq(mine.cargo, 10)
	assert_false(has_note(notes, Economy.FULL))
	run_turn()
	notes = run_turn()
	assert_eq(mine.cargo, mine.data.storage, "voll, Rest verloren")
	assert_true(has_note(notes, Economy.FULL), "einmal melden, wenn es voll wird")
	notes = run_turn()
	assert_false(has_note(notes, Economy.FULL), "nicht jeden Zug wieder")


func test_storage_unit_extends_capacity() -> void:
	set_deposit(10, 6, 0)
	var mine := spawn("mining_station", 0, MINE_CELL)
	spawn("power_generator", 0, Vector2i(6, 4))
	var store := spawn("storage_unit", 0, Vector2i(4, 6))
	for i in 4:
		run_turn()
	assert_eq(mine.cargo + store.cargo, 40)


func test_fuel_is_burnt_by_generator() -> void:
	set_deposit(10, 6, 0)
	spawn("mining_station", 0, MINE_CELL)
	spawn("power_generator", 0, Vector2i(6, 4))
	var tank := spawn("fuel_tank", 0, Vector2i(4, 6))
	run_turn()
	assert_eq(tank.cargo, 6 - Economy.GENERATOR_FUEL)


func test_missing_fuel_shifts_mining_to_fuel() -> void:
	set_deposit(10, 8, 0)
	var mine := spawn("mining_station", 0, MINE_CELL)
	spawn("power_generator", 0, Vector2i(6, 4))
	mine.raw_mining = 10
	mine.fuel_mining = 0                              # everything to raw material by hand
	run_turn()
	assert_true(mine.powered)
	assert_eq(mine.fuel_mining, Economy.GENERATOR_FUEL)
	assert_eq(mine.raw_mining, 10 - Economy.GENERATOR_FUEL)


func test_refinery_turns_gold_into_credits() -> void:
	set_deposit(0, 4, 12)
	var mine := spawn("mining_station", 0, MINE_CELL)
	assert_eq(mine.gold_mining, 12)
	spawn("power_generator", 0, Vector2i(6, 4))
	spawn("power_generator", 0, Vector2i(6, 5))
	spawn("comm_tower", 0, Vector2i(4, 6))
	var credits := match_state.teams[0].credits
	run_turn()
	assert_eq(match_state.teams[0].credits, credits + Economy.REFINERY_GOLD)


func test_refinery_without_gold_is_switched_off() -> void:
	set_deposit(10, 4, 0)
	spawn("mining_station", 0, MINE_CELL)
	spawn("power_generator", 0, Vector2i(6, 4))
	spawn("power_generator", 0, Vector2i(6, 5))
	var tower := spawn("comm_tower", 0, Vector2i(4, 6))
	var credits := match_state.teams[0].credits
	run_turn()
	assert_false(tower.powered)
	assert_eq(match_state.teams[0].credits, credits)


func test_turn_start_runs_economy() -> void:
	set_deposit(10, 6, 0)
	var mine := spawn("mining_station", 0, MINE_CELL)
	spawn("power_generator", 0, Vector2i(6, 4))
	match_state.start_team_turn(0)
	assert_eq(mine.cargo, 10)
	match_state.start_team_turn(1)
	assert_eq(mine.cargo, 10, "nur im eigenen Zug")
