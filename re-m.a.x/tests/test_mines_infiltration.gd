extends MatchTest
## Mines (lay, clear, discover, drive onto) and infiltrator (disable, steal, chance of success).


# --- Mines -------------------------------------------------------------------------

func test_mine_layer_lays_and_picks_up() -> void:
	var layer := spawn("mine_layer", 0, Vector2i(5, 5))
	layer.cargo = 3
	assert_eq(match_state.mines.toggle_laying(layer, 2), "")
	assert_not_null(match_state.mine_at(Vector2i(5, 5)), "Mine gleich auf dem eigenen Feld")
	assert_eq(layer.cargo, 2)
	match_state.mines.toggle_laying(layer, 2)        # off
	assert_eq(layer.laying, 0)
	match_state.mines.toggle_laying(layer, 1)        # clear
	assert_null(match_state.mine_at(Vector2i(5, 5)))
	assert_eq(layer.cargo, 3)


func test_empty_mine_layer_cannot_lay() -> void:
	var layer := spawn("mine_layer", 0, Vector2i(5, 5))
	layer.cargo = 0
	assert_eq(match_state.mines.toggle_laying(layer, 2), "empty")
	assert_null(match_state.mine_at(Vector2i(5, 5)))


func test_driving_onto_enemy_mine_hits_and_stops() -> void:
	var mine := spawn("land_mine", 1, Vector2i(6, 5))
	var tank := spawn("tank", 0, Vector2i(4, 5))
	match_state.halt_on_enemy = false
	assert_true(match_state.order_move(tank, Vector2i(8, 5)))
	watch_signals(match_state)
	drive(tank)
	assert_eq(tank.cell, Vector2i(6, 5), "hält auf der Mine")
	assert_eq(tank.hit_points, tank.data.hit_points - match_state.combat.damage(mine, tank))
	assert_does_not_have(match_state.units, mine)
	assert_signal_emitted(match_state, "mine_exploded")


func test_own_mine_is_harmless() -> void:
	spawn("land_mine", 0, Vector2i(6, 5))
	var tank := spawn("tank", 0, Vector2i(4, 5))
	match_state.order_move(tank, Vector2i(8, 5))
	drive(tank)
	assert_eq(tank.cell, Vector2i(8, 5))
	assert_eq(tank.hit_points, tank.data.hit_points)


func test_surveyor_spots_enemy_mines_next_to_it() -> void:
	var mine := spawn("land_mine", 1, Vector2i(6, 5))
	assert_false(match_state.sees(0, mine), "Minen sind getarnt")
	spawn("surveyor", 0, Vector2i(5, 5))
	assert_true(match_state.sees(0, mine))


# --- Infiltrator ---------------------------------------------------------------------

## Try until it works (fixed seed: always the same number of attempts). Returns the number of attempts.
func sabotage_until_ok(unit: UnitState, target: UnitState, steal: bool) -> int:
	for i in 100:
		unit.shots = 1
		if match_state.infiltration.sabotage(unit, target, steal):
			return i + 1
	return -1


func test_sabotage_needs_electronic_neighbour() -> void:
	var infiltrator := spawn("infiltrator", 0, Vector2i(5, 5))
	var tank := spawn("tank", 1, Vector2i(6, 5))
	var far := spawn("tank", 1, Vector2i(9, 5))
	var road := spawn("road", 1, Vector2i(5, 6))
	assert_true(match_state.infiltration.can_sabotage(infiltrator, tank, false))
	assert_false(match_state.infiltration.can_sabotage(infiltrator, far, false), "nur direkt daneben")
	assert_false(match_state.infiltration.can_sabotage(infiltrator, road, false), "keine Elektronik")
	infiltrator.shots = 0
	assert_false(match_state.infiltration.can_sabotage(infiltrator, tank, false), "Aktion der Runde verbraucht")


func test_steal_only_vehicles() -> void:
	var infiltrator := spawn("infiltrator", 0, Vector2i(5, 5))
	var generator := spawn("power_generator", 1, Vector2i(6, 5))
	assert_true(match_state.infiltration.can_sabotage(infiltrator, generator, false))
	assert_false(match_state.infiltration.can_sabotage(infiltrator, generator, true))


func test_chance_lower_for_stealing_and_capped() -> void:
	var infiltrator := spawn("infiltrator", 0, Vector2i(5, 5))
	var scout := spawn("scout", 1, Vector2i(6, 5))
	var disable := match_state.infiltration.sabotage_chance(infiltrator, scout, false)
	var steal := match_state.infiltration.sabotage_chance(infiltrator, scout, true)
	assert_lte(disable, 90)
	assert_lt(steal, disable)


func test_disabled_unit_cannot_move_or_fire() -> void:
	var infiltrator := spawn("infiltrator", 0, Vector2i(5, 5))
	var tank := spawn("tank", 1, Vector2i(6, 5))
	assert_gt(sabotage_until_ok(infiltrator, tank, false), 0)
	assert_gt(tank.disabled_turns, 0)
	assert_eq(tank.moves_left, 0)
	assert_eq(tank.shots, 0)
	assert_eq(infiltrator.experience, 1)
	assert_false(match_state.combat.can_hit(tank, infiltrator), "lahmgelegt: kein Schuss")


func test_disabled_building_is_switched_off() -> void:
	var infiltrator := spawn("infiltrator", 0, Vector2i(5, 5))
	var generator := spawn("power_generator", 1, Vector2i(6, 5))
	assert_true(generator.powered)
	sabotage_until_ok(infiltrator, generator, false)
	assert_false(generator.powered)


func test_stolen_vehicle_changes_team() -> void:
	var infiltrator := spawn("infiltrator", 0, Vector2i(5, 5))
	var scout := spawn("scout", 1, Vector2i(6, 5))
	watch_signals(match_state)
	assert_gt(sabotage_until_ok(infiltrator, scout, true), 0)
	assert_eq(scout.team, 0)
	assert_signal_emitted(match_state, "unit_team_changed")


func test_failed_attempt_reveals_infiltrator() -> void:
	var infiltrator := spawn("infiltrator", 0, Vector2i(5, 5))
	var tank := spawn("tank", 1, Vector2i(6, 5))
	match_state.visibility.remove_unit(infiltrator)  # start safely hidden
	match_state.visibility.add_unit(infiltrator)
	for i in 100:
		infiltrator.shots = 1
		if not match_state.infiltration.sabotage(infiltrator, tank, true):
			break
	assert_true(match_state.sees(1, infiltrator), "misslungen: entdeckt")
