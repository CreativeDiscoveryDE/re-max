extends MatchTest
## Transfer of cargo, reloading and repairing, loading and unloading, workshop (depot) and upgrades.


# --- Transfer ----------------------------------------------------------------------

func test_transfer_between_vehicles() -> void:
	var truck := spawn("supply_truck", 0, Vector2i(5, 5))
	var engineer := spawn("engineer", 0, Vector2i(6, 6))      # diagonally beside counts
	truck.cargo = 30
	assert_true(match_state.logistics.is_transfer_target(truck, engineer))
	assert_eq(match_state.logistics.transfer(truck, engineer, 20), 20)
	assert_eq([truck.cargo, engineer.cargo], [10, 20])
	assert_eq(match_state.logistics.transfer(truck, engineer, -5), -5, "zurück")
	assert_eq([truck.cargo, engineer.cargo], [15, 15])


func test_transfer_limited_by_stock_and_room() -> void:
	var truck := spawn("supply_truck", 0, Vector2i(5, 5))
	var engineer := spawn("engineer", 0, Vector2i(6, 5))
	truck.cargo = 50
	engineer.cargo = 30
	assert_eq(match_state.logistics.transfer(truck, engineer, 100), engineer.data.storage - 30)
	assert_eq(engineer.cargo, engineer.data.storage)


func test_no_transfer_when_apart_or_other_kind() -> void:
	var truck := spawn("supply_truck", 0, Vector2i(5, 5))
	var far := spawn("engineer", 0, Vector2i(8, 5))
	var fuel := spawn("fuel_truck", 0, Vector2i(5, 6))
	truck.cargo = 30
	assert_false(match_state.logistics.is_transfer_target(truck, far))
	assert_false(match_state.logistics.is_transfer_target(truck, fuel))
	assert_eq(match_state.logistics.transfer(truck, far, 10), 0)
	assert_eq(truck.cargo, 30)


func test_transfer_into_complex_fills_its_stores() -> void:
	var truck := spawn("supply_truck", 0, Vector2i(3, 5))
	var near := spawn("storage_unit", 0, Vector2i(4, 5))
	var other := spawn("storage_unit", 0, Vector2i(5, 5))
	near.cargo = near.data.storage - 5
	truck.cargo = 30
	assert_eq(match_state.logistics.transfer(truck, near, 30), 30)
	assert_eq(near.cargo + other.cargo, near.data.storage - 5 + 30, "Rest ins nächste Lager des Verbunds")


# --- Reloading and repairing ------------------------------------------------------

func test_supply_truck_reloads_for_one_raw() -> void:
	var truck := spawn("supply_truck", 0, Vector2i(5, 5))
	var tank := spawn("tank", 0, Vector2i(6, 5))
	truck.cargo = 10
	assert_false(match_state.logistics.can_reload(truck, tank), "Munition voll")
	tank.ammo = 2
	assert_true(match_state.logistics.reload(truck, tank))
	assert_eq(tank.ammo, tank.data.weapon.ammo)
	assert_eq(truck.cargo, 9)


func test_empty_truck_cannot_reload() -> void:
	var truck := spawn("supply_truck", 0, Vector2i(5, 5))
	var tank := spawn("tank", 0, Vector2i(6, 5))
	tank.ammo = 0
	assert_false(match_state.logistics.reload(truck, tank))
	assert_eq(tank.ammo, 0)


func test_repair_unit_repairs_fully_when_raw_suffices() -> void:
	var repairer := spawn("repair_unit", 0, Vector2i(5, 5))
	var tank := spawn("tank", 0, Vector2i(6, 5))
	repairer.cargo = 30
	tank.hit_points = 4
	var cost := match_state.logistics.repair_cost(tank)
	assert_gt(cost, 0)
	assert_eq(match_state.logistics.repair(repairer, tank), cost)
	assert_eq(tank.hit_points, tank.data.hit_points)
	assert_eq(repairer.cargo, 30 - cost)


func test_repair_is_partial_when_raw_is_short() -> void:
	var repairer := spawn("repair_unit", 0, Vector2i(5, 5))
	var tank := spawn("tank", 0, Vector2i(6, 5))
	tank.hit_points = 1
	repairer.cargo = 1
	assert_gt(match_state.logistics.repair_cost(tank), 1)
	match_state.logistics.repair(repairer, tank)
	assert_gt(tank.hit_points, 1)
	assert_lt(tank.hit_points, tank.data.hit_points)
	assert_eq(repairer.cargo, 0)


func test_no_service_for_flying_planes() -> void:
	var repairer := spawn("repair_unit", 0, Vector2i(5, 5))
	var fighter := spawn("fighter", 0, Vector2i(6, 5))
	repairer.cargo = 30
	fighter.hit_points = 2
	assert_false(match_state.logistics.can_repair(repairer, fighter))


# --- Loading and unloading ---------------------------------------------------------

func test_personnel_carrier_takes_only_infantry() -> void:
	var carrier := spawn("personnel_carrier", 0, Vector2i(5, 5))
	var infantry := spawn("infantry", 0, Vector2i(6, 5))
	var tank := spawn("tank", 0, Vector2i(4, 5))
	assert_true(match_state.logistics.can_load(carrier, infantry))
	assert_false(match_state.logistics.can_load(carrier, tank))


func test_load_and_unload() -> void:
	var carrier := spawn("personnel_carrier", 0, Vector2i(5, 5))
	var infantry := spawn("infantry", 0, Vector2i(6, 5))
	assert_true(match_state.logistics.boards_now(carrier, infantry))
	match_state.logistics.load_unit(carrier, infantry)
	assert_does_not_have(match_state.units, infantry)
	assert_has(carrier.loaded, infantry)
	assert_eq(carrier.cargo, 1)
	assert_true(match_state.is_free(Vector2i(6, 5)))
	assert_false(match_state.logistics.can_unload(carrier, infantry, Vector2i(9, 9)), "nur daneben")
	assert_true(match_state.logistics.unload_unit(carrier, infantry, Vector2i(5, 4)))
	assert_has(match_state.units, infantry)
	assert_eq(infantry.cell, Vector2i(5, 4))
	assert_eq(carrier.cargo, 0)


func test_carrier_is_full_at_storage() -> void:
	var carrier := spawn("personnel_carrier", 0, Vector2i(10, 10))
	for i in carrier.data.storage:
		match_state.logistics.load_unit(carrier, spawn("infantry", 0, Vector2i(11, 10)))
	assert_false(match_state.logistics.can_load(carrier, spawn("infantry", 0, Vector2i(11, 10))))


func test_order_load_drives_next_to_carrier() -> void:
	var carrier := spawn("personnel_carrier", 0, Vector2i(5, 5))
	var infantry := spawn("infantry", 0, Vector2i(9, 5))
	assert_eq(match_state.logistics.order_load(carrier, infantry), infantry, "die Infanterie fährt")
	drive(infantry)
	assert_true(match_state.logistics.boards_now(carrier, infantry))
	var pair := match_state.logistics.boarding_pair(infantry)
	assert_eq(pair, [carrier, infantry] as Array[UnitState])


# --- Workshop and upgrades ----------------------------------------------------------

## Depot with a raw material storage in the network; the unit already stands inside.
func depot_with(unit: UnitState, raw := 20) -> UnitState:
	var depot := spawn("depot", 0, Vector2i(4, 4))
	var store := spawn("storage_unit", 0, Vector2i(6, 4))
	store.cargo = raw
	assert_true(match_state.logistics.can_load(depot, unit))
	match_state.logistics.load_unit(depot, unit)
	return depot


func test_depot_refuses_infantry() -> void:
	var depot := spawn("depot", 0, Vector2i(4, 4))
	assert_false(match_state.logistics.can_load(depot, spawn("infantry", 0, Vector2i(3, 4))))


func test_depot_repairs_and_reloads_from_complex() -> void:
	var tank := spawn("tank", 0, Vector2i(3, 4))
	var depot := depot_with(tank)
	tank.hit_points = 10
	tank.ammo = 0
	var cost := match_state.logistics.repair_cost(tank)
	assert_eq(match_state.workshop.shop_repair(depot, tank), cost)
	assert_eq(tank.hit_points, tank.data.hit_points)
	assert_true(match_state.workshop.shop_reload(depot, tank))
	assert_eq(tank.ammo, tank.data.weapon.ammo)
	assert_eq(match_state.workshop.shop_raw(depot), 20 - cost - 1)


func test_depot_without_raw_does_nothing() -> void:
	var tank := spawn("tank", 0, Vector2i(3, 4))
	var depot := depot_with(tank, 0)
	tank.ammo = 0
	assert_false(match_state.workshop.shop_reload(depot, tank))


func test_buying_upgrade_raises_mark_and_costs_credits() -> void:
	match_state.teams[0].credits = 1000
	var base := match_state.teams[0].get_stats("tank").weapon.attack
	var step := Upgrades.step(base)
	var price := match_state.workshop.upgrade_price(0, "tank", {"weapon.attack": step})
	assert_gt(price, 0)
	assert_eq(match_state.workshop.buy_upgrades(0, {"tank": {"weapon.attack": step}}), price)
	assert_eq(match_state.teams[0].credits, 1000 - price)
	assert_eq(match_state.teams[0].get_mark("tank"), 2)
	assert_eq(match_state.teams[0].get_stats("tank").weapon.attack, base + step)


func test_upgrade_not_bought_without_credits() -> void:
	match_state.teams[0].credits = 0
	assert_eq(match_state.workshop.buy_upgrades(0, {"tank": {"weapon.attack": 2}}), 0)
	assert_eq(match_state.teams[0].get_mark("tank"), 1)


func test_old_unit_is_upgraded_in_depot() -> void:
	var tank := spawn("tank", 0, Vector2i(3, 4))
	var depot := depot_with(tank, 50)
	match_state.teams[0].credits = 1000
	var base := tank.data.weapon.attack
	match_state.workshop.buy_upgrades(0, {"tank": {"weapon.attack": Upgrades.step(base)}})
	assert_eq(tank.mark, 1, "steht schon: bleibt MK I")
	assert_true(match_state.workshop.can_shop_upgrade(depot, tank))
	var cost := match_state.workshop.shop_upgrade(depot, tank)
	assert_eq(cost, match_state.workshop.shop_upgrade_cost(tank))
	assert_eq(tank.mark, 2)
	assert_gt(tank.data.weapon.attack, base)
	assert_eq(match_state.workshop.shop_raw(depot), 50 - cost)
