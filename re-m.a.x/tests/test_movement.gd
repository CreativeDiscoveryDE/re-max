extends MatchTest
## Moving: pathfinding, cost per cell, occupation, blocked paths, halt on enemy contact.


func test_drives_to_target_and_occupies_cell() -> void:
	var tank := spawn("tank", 0, Vector2i(2, 2))
	assert_true(match_state.order_move(tank, Vector2i(5, 2)))
	assert_eq(drive(tank), 3)
	assert_eq(tank.cell, Vector2i(5, 2))
	assert_true(tank.path.is_empty())
	assert_eq(match_state.blocker(tank, Vector2i(5, 2)), tank, "Zielfeld belegt")
	assert_true(match_state.is_free(Vector2i(2, 2)), "Startfeld frei")


func test_straight_and_diagonal_cost() -> void:
	var tank := spawn("tank", 0, Vector2i(2, 2))
	var full := tank.moves_left
	match_state.order_move(tank, Vector2i(3, 2))
	drive(tank)
	assert_eq(tank.moves_left, full - Pathfinder.STRAIGHT)
	match_state.order_move(tank, Vector2i(4, 3))
	drive(tank)
	assert_eq(tank.moves_left, full - Pathfinder.STRAIGHT - Pathfinder.DIAGONAL)


func test_emits_unit_moved_per_step() -> void:
	var tank := spawn("tank", 0, Vector2i(2, 2))
	watch_signals(match_state)
	match_state.order_move(tank, Vector2i(4, 2))
	drive(tank)
	assert_signal_emit_count(match_state, "unit_moved", 2)
	assert_signal_emitted_with_parameters(match_state, "unit_moved", [tank, Vector2i(3, 2), Vector2i(4, 2)])


func test_keeps_path_when_out_of_moves_and_goes_on_next_turn() -> void:
	var tank := spawn("tank", 0, Vector2i(0, 0))
	var reach := tank.max_moves() / Pathfinder.STRAIGHT        # cells per turn straight ahead
	var goal := Vector2i(reach + 2, 0)
	assert_true(match_state.order_move(tank, goal))
	assert_eq(drive(tank), reach)
	assert_eq(tank.path.size(), 2, "Rest des Wegs bleibt für die nächste Runde")
	match_state.start_team_turn(0)
	drive(tank)
	assert_eq(tank.cell, goal)


func test_no_path_into_water_for_land_unit() -> void:
	var map := land_map()
	set_terrain(map, Vector2i(6, 2), MapData.Terrain.WATER)
	match_state = make_match(map)
	var tank := spawn("tank", 0, Vector2i(2, 2))
	assert_false(match_state.order_move(tank, Vector2i(6, 2)))
	assert_true(tank.path.is_empty())


func test_no_path_onto_occupied_cell() -> void:
	var tank := spawn("tank", 0, Vector2i(2, 2))
	spawn("tank", 0, Vector2i(5, 2))
	assert_false(match_state.order_move(tank, Vector2i(5, 2)))


func test_path_blocked_after_order_stops_and_clears() -> void:
	var tank := spawn("tank", 0, Vector2i(2, 2))
	assert_true(match_state.order_move(tank, Vector2i(5, 2)))
	var next := tank.path[0]
	spawn("tank", 0, next)                          # steps into the way afterwards
	assert_false(match_state.step(tank))
	assert_eq(tank.cell, Vector2i(2, 2))
	assert_true(tank.path.is_empty(), "versperrter Weg wird verworfen")


func test_walls_are_driven_around() -> void:
	var map := land_map()
	for y in range(0, 5):
		set_terrain(map, Vector2i(4, y), MapData.Terrain.BLOCKED)
	match_state = make_match(map)
	var tank := spawn("tank", 0, Vector2i(2, 2))
	assert_true(match_state.order_move(tank, Vector2i(6, 2)))
	for cell in tank.path:
		assert_ne(map.get_terrain(cell), MapData.Terrain.BLOCKED)
	match_state.start_team_turn(0)
	drive(tank)
	match_state.start_team_turn(0)
	drive(tank)
	assert_eq(tank.cell, Vector2i(6, 2))


func test_halts_on_newly_spotted_enemy() -> void:
	var scout := spawn("scout", 0, Vector2i(0, 10))
	var scan := scout.data.scan
	var enemy := spawn("tank", 1, Vector2i(scan + 3, 10))
	assert_false(match_state.sees(0, enemy), "anfangs außer Sicht")
	watch_signals(match_state)
	assert_true(match_state.order_move(scout, Vector2i(scan + 1, 10)))
	drive(scout)
	assert_signal_emitted(match_state, "enemy_halt")
	assert_true(match_state.sees(0, enemy))
	assert_true(scout.path.is_empty(), "Weg verworfen")
	assert_ne(scout.cell, Vector2i(scan + 1, 10), "hält vor dem Ziel an")


func test_no_halt_when_option_off() -> void:
	match_state.halt_on_enemy = false
	var scout := spawn("scout", 0, Vector2i(0, 10))
	var scan := scout.data.scan
	spawn("tank", 1, Vector2i(scan + 3, 10))
	match_state.order_move(scout, Vector2i(scan + 1, 10))
	drive(scout)
	assert_eq(scout.cell, Vector2i(scan + 1, 10))


func test_driving_far_reduces_shots() -> void:
	var tank := spawn("tank", 0, Vector2i(0, 0))
	assert_eq(tank.shots, tank.data.weapon.shots)
	var reach := tank.max_moves() / Pathfinder.STRAIGHT
	match_state.order_move(tank, Vector2i(reach, 0))
	drive(tank)
	assert_eq(tank.moves_left, 0)
	assert_eq(tank.shots, 0, "ganz ausgefahren: kein Schuss mehr")


func test_move_and_fire_keeps_shots() -> void:
	var scout := spawn("scout", 0, Vector2i(0, 0))
	assert_true(scout.data.weapon.move_and_fire)
	match_state.order_move(scout, Vector2i(scout.max_moves() / Pathfinder.STRAIGHT, 0))
	drive(scout)
	assert_eq(scout.shots, scout.data.weapon.shots)
