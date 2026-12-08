extends MatchTest
## Building with constructor and engineer: choice, construction site, building over turns, driving out,
## buildings done at once (road), cancelling, speed, and factories with a build list.


## Set up builders with raw material.
func builder(unit_id: String, cell: Vector2i, raw := 40) -> UnitState:
	var unit := spawn(unit_id, 0, cell)
	unit.cargo = raw
	return unit


## As many starts of turn for team 0 as needed.
func turns(count: int) -> void:
	for i in count:
		match_state.start_team_turn(0)


func test_small_building_takes_turns_and_raw() -> void:
	var engineer := builder("engineer", Vector2i(5, 5))
	assert_true(match_state.builders.choose_build(engineer, "storage_unit", 1))
	var build_turns := match_state.build_turns(0, "storage_unit")
	assert_eq(match_state.builders.choose_site(engineer, engineer.cell), build_turns)
	assert_eq(engineer.order, UnitState.Order.BUILDING)
	turns(build_turns - 1)
	assert_eq(engineer.order, UnitState.Order.BUILDING, "noch nicht fertig")
	turns(1)
	assert_eq(engineer.order, UnitState.Order.BUILD_DONE)
	assert_eq(engineer.cargo, 40 - Construction.raw_per_turn("engineer", 1) * build_turns)


func test_building_appears_after_exit() -> void:
	var engineer := builder("engineer", Vector2i(5, 5))
	match_state.builders.choose_build(engineer, "storage_unit", 1)
	match_state.builders.choose_site(engineer, engineer.cell)
	turns(match_state.build_turns(0, "storage_unit"))
	assert_false(match_state.builders.can_exit(engineer, Vector2i(8, 5)), "nur auf ein Nachbarfeld")
	assert_true(match_state.builders.exit_build(engineer, Vector2i(6, 5)))
	assert_eq(engineer.order, UnitState.Order.EXITING)
	assert_true(match_state.step(engineer))
	var building := match_state.builders.finish_exit(engineer)
	assert_not_null(building)
	assert_eq(building.unit_id, "storage_unit")
	assert_eq(building.cell, Vector2i(5, 5))
	assert_eq(engineer.cell, Vector2i(6, 5))
	assert_eq(engineer.order, UnitState.Order.NONE)
	assert_eq(engineer.build_unit, "")


func test_not_enough_raw_for_rate_one() -> void:
	var constructor := builder("constructor", Vector2i(5, 5), 10)
	var needed := Construction.raw_per_turn("constructor", 1) * match_state.build_turns(0, "mining_station")
	assert_lt(10, needed)
	assert_false(match_state.builders.choose_build(constructor, "mining_station", 1))
	constructor.cargo = needed
	assert_true(match_state.builders.choose_build(constructor, "mining_station", 1))


func test_cannot_build_what_builder_does_not_make() -> void:
	var engineer := builder("engineer", Vector2i(5, 5))
	assert_false(match_state.builders.choose_build(engineer, "mining_station", 1), "großes Gebäude nur Konstrukteur")


func test_big_building_site_must_include_builder() -> void:
	var constructor := builder("constructor", Vector2i(5, 5), 60)
	match_state.builders.choose_build(constructor, "mining_station", 1)
	assert_eq(match_state.builders.choose_site(constructor, Vector2i(8, 8)), -1)
	assert_gt(match_state.builders.choose_site(constructor, Vector2i(4, 4)), 0)
	assert_eq(constructor.build_site, Vector2i(4, 4))


func test_site_is_reserved_while_building() -> void:
	var constructor := builder("constructor", Vector2i(5, 5), 60)
	match_state.builders.choose_build(constructor, "mining_station", 1)
	match_state.builders.choose_site(constructor, Vector2i(4, 4))
	var tank := spawn("tank", 0, Vector2i(2, 4))
	assert_false(match_state.order_move(tank, Vector2i(4, 4)), "Baustelle ist belegt")


func test_cancel_frees_site_and_loses_raw() -> void:
	var constructor := builder("constructor", Vector2i(5, 5), 60)
	match_state.builders.choose_build(constructor, "mining_station", 1)
	match_state.builders.choose_site(constructor, Vector2i(4, 4))
	turns(1)
	var left := constructor.cargo
	assert_lt(left, 60)
	match_state.builders.cancel_build(constructor)
	assert_eq(constructor.order, UnitState.Order.NONE)
	assert_eq(constructor.cargo, left, "verbrauchter Rohstoff ist weg")
	for cell: Vector2i in [Vector2i(4, 4), Vector2i(5, 4), Vector2i(4, 5)]:
		assert_true(match_state.is_free(cell), "Feld %s wieder frei" % cell)


func test_faster_rate_costs_more_raw() -> void:
	var constructor := builder("constructor", Vector2i(5, 5), 60)
	var slow := Construction.turns_and_cost(constructor, "mining_station", 1)
	var fast := Construction.turns_and_cost(constructor, "mining_station", 2)
	assert_lt(fast[0], slow[0], "schneller")
	assert_gt(fast[1], slow[1], "teurer")
	assert_eq(slow[1], Construction.raw_per_turn("constructor", 1) * slow[0])


func test_road_is_instant_and_builder_stays() -> void:
	var engineer := builder("engineer", Vector2i(5, 5))
	assert_true(match_state.builders.choose_build(engineer, "road", 1))
	match_state.builders.choose_site(engineer, engineer.cell)
	turns(match_state.build_turns(0, "road"))
	assert_not_null(match_state.road_at(Vector2i(5, 5)))
	assert_eq(engineer.cell, Vector2i(5, 5))
	assert_eq(engineer.order, UnitState.Order.NONE, "kein Hinausfahren nötig")


func test_placement_by_terrain() -> void:
	var map := land_map()
	set_terrain(map, Vector2i(8, 8), MapData.Terrain.WATER)
	match_state = make_match(map)
	var engineer := builder("engineer", Vector2i(8, 7))
	assert_false(Construction.can_place(match_state, "storage_unit", Vector2i(8, 8), engineer))
	assert_true(Construction.can_place(match_state, "water_platform", Vector2i(8, 8), engineer))
	assert_false(Construction.can_place(match_state, "water_platform", Vector2i(3, 3), engineer))
	spawn("tank", 1, Vector2i(3, 3))
	assert_false(Construction.can_place(match_state, "storage_unit", Vector2i(3, 3), engineer), "besetzt")


# --- Factory ------------------------------------------------------------------------

## Network that supplies a factory: mine (raw material, fuel), two generators, factory.
func factory_complex() -> UnitState:
	set_deposit(Vector2i(4, 4), 10, 6, 0)
	spawn("mining_station", 0, Vector2i(4, 4))
	spawn("power_generator", 0, Vector2i(6, 4))
	spawn("power_generator", 0, Vector2i(6, 5))
	var plant := match_state.spawn("light_vehicle_plant", 0, Vector2i(4, 6))
	return plant


func set_deposit(mine_cell: Vector2i, raw: int, fuel: int, gold: int) -> void:
	match_state.resources.set_amount(mine_cell, raw)
	match_state.resources.set_amount(mine_cell + Vector2i(1, 1), fuel)
	match_state.resources.set_amount(mine_cell + Vector2i(1, 0), gold)


func test_factory_builds_unit_over_turns() -> void:
	var plant := factory_complex()
	assert_false(plant.powered, "Fabrik ist nach dem Bau aus")
	var queue: Array[String] = ["scout"]
	var build_turns := match_state.factories.set_factory_queue(plant, queue, 1, false)
	assert_eq(build_turns, match_state.build_turns(0, "scout"))
	assert_true(plant.powered)
	watch_signals(match_state)
	turns(build_turns)
	assert_eq(plant.order, UnitState.Order.BUILD_DONE)
	assert_signal_emitted(match_state, "builds_completed")


func test_factory_exit_spawns_unit_and_switches_off() -> void:
	var plant := factory_complex()
	var queue: Array[String] = ["scout"]
	turns(match_state.factories.set_factory_queue(plant, queue, 1, false))
	assert_null(match_state.factories.factory_exit(plant, Vector2i(10, 10)), "nicht neben der Fabrik")
	var scout := match_state.factories.factory_exit(plant, Vector2i(3, 6))
	assert_not_null(scout)
	assert_eq(scout.unit_id, "scout")
	assert_eq(scout.cell, Vector2i(3, 6))
	assert_eq(scout.moves_left, scout.max_moves(), "volle Bewegung")
	assert_false(plant.powered, "Liste leer: Fabrik aus")
	assert_eq(plant.order, UnitState.Order.NONE)


func test_factory_repeat_requeues() -> void:
	var plant := factory_complex()
	var queue: Array[String] = ["scout"]
	turns(match_state.factories.set_factory_queue(plant, queue, 1, true))
	match_state.factories.factory_exit(plant, Vector2i(3, 6))
	assert_eq(plant.build_unit, "scout")
	assert_eq(plant.order, UnitState.Order.BUILDING)
	assert_true(plant.powered)


func test_factory_without_power_stays_off() -> void:
	set_deposit(Vector2i(4, 4), 10, 6, 0)
	spawn("mining_station", 0, Vector2i(4, 4))
	spawn("power_generator", 0, Vector2i(6, 4))     # only enough for the mine
	var plant := match_state.spawn("light_vehicle_plant", 0, Vector2i(4, 6))
	watch_signals(match_state)
	var queue: Array[String] = ["scout"]
	match_state.factories.set_factory_queue(plant, queue, 1, false)
	assert_false(plant.powered, "Strom fehlt: gleich wieder aus")
	assert_signal_emitted(match_state, "economy_adjusted")


func test_factory_rejects_foreign_units() -> void:
	var plant := factory_complex()
	var queue: Array[String] = ["tank"]               # builds the heavy vehicle plant
	assert_eq(match_state.factories.set_factory_queue(plant, queue, 1, false), -1)


func test_build_lists_follow_original_order() -> void:
	for builder_id: String in Construction.BUILD_ORDER:
		var ids := Construction.buildable(builder_id).map(func(d: UnitData) -> String: return d.id)
		var order: Array = Construction.BUILD_ORDER[builder_id]
		for id: String in ids:
			assert_has(order, id, "%s steht in der Reihenfolge von %s" % [id, builder_id])
		assert_eq(ids, order.filter(func(id: String) -> bool: return id in ids), builder_id)
	assert_eq(Construction.buildable("constructor")[0].id, "mining_station")
	assert_eq(Construction.buildable("engineer")[0].id, "storage_unit")


func test_build_list_sorted_by_name() -> void:
	var sorted := Construction.sorted_by_name(Construction.buildable("light_vehicle_plant"))
	for i in sorted.size() - 1:
		assert_true(tr(sorted[i].name_key).naturalnocasecmp_to(tr(sorted[i + 1].name_key)) <= 0)
