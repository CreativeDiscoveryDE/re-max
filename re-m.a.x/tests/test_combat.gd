extends MatchTest
## Combat as in the original (no randomness): damage, shots, ammo, range, destruction,
## area damage, return fire and attack order.


func test_damage_is_attack_minus_armor() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var gun := spawn("assault_gun", 1, Vector2i(7, 5))
	assert_eq(match_state.combat.damage(gun, tank), gun.data.weapon.attack - tank.data.armor)
	assert_eq(match_state.combat.damage(tank, gun), tank.data.weapon.attack - gun.data.armor)


func test_damage_at_least_one() -> void:
	var infiltrator := spawn("infiltrator", 0, Vector2i(5, 5))
	var turret := spawn("gun_turret", 1, Vector2i(7, 5))
	assert_lt(infiltrator.data.weapon.attack, turret.data.armor)
	assert_eq(match_state.combat.damage(infiltrator, turret), 1)


func test_fire_costs_shot_ammo_and_hit_points() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var gun := spawn("assault_gun", 1, Vector2i(7, 5))
	assert_true(match_state.combat.can_fire_at(tank, gun))
	watch_signals(match_state)
	assert_false(match_state.combat.fire(tank, gun))
	assert_eq(gun.hit_points, gun.data.hit_points - match_state.combat.damage(tank, gun))
	assert_eq(tank.shots, tank.data.weapon.shots - 1)
	assert_eq(tank.ammo, tank.data.weapon.ammo - 1)
	assert_true(gun.damaged)
	assert_signal_emitted_with_parameters(match_state, "unit_hit", [gun, tank, false])


func test_shot_costs_movement_unless_move_and_fire() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var gun := spawn("assault_gun", 1, Vector2i(7, 5))
	var full := tank.moves_left
	match_state.combat.fire(tank, gun)
	assert_lt(tank.moves_left, full)
	var scout := spawn("scout", 0, Vector2i(5, 6))
	full = scout.moves_left
	match_state.combat.fire(scout, gun)
	assert_eq(scout.moves_left, full)


func test_destroyed_unit_is_removed_and_leaves_rubble() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var gun := spawn("assault_gun", 1, Vector2i(7, 5))
	gun.hit_points = 1
	watch_signals(match_state)
	assert_true(match_state.combat.fire(tank, gun))
	assert_does_not_have(match_state.units, gun)
	assert_true(match_state.is_free(Vector2i(7, 5)))
	assert_signal_emitted_with_parameters(match_state, "unit_hit", [gun, tank, true])
	assert_signal_emitted(match_state, "unit_removed")
	assert_eq(match_state.rubble.size(), 1, "Fahrzeug auf Land hinterlässt Schrott")


func test_infantry_leaves_no_rubble() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var infantry := spawn("infantry", 1, Vector2i(7, 5))
	infantry.hit_points = 1
	match_state.combat.fire(tank, infantry)
	assert_eq(match_state.rubble.size(), 0)


func test_cannot_fire_out_of_range() -> void:
	var tank := spawn("tank", 0, Vector2i(2, 2))
	var r := tank.data.weapon.range
	var near := spawn("scout", 1, Vector2i(2 + r, 2))
	var far := spawn("scout", 1, Vector2i(2 + r, 3))        # r² + 1 > r²: just outside the circle
	assert_true(match_state.combat.can_fire_at(tank, near))
	assert_false(match_state.combat.can_fire_at(tank, far))


func test_cannot_fire_without_shots_or_ammo() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var gun := spawn("assault_gun", 1, Vector2i(7, 5))
	tank.shots = 0
	assert_false(match_state.combat.can_fire_at(tank, gun))
	tank.shots = 1
	tank.ammo = 0
	assert_false(match_state.combat.can_fire_at(tank, gun))


func test_cannot_fire_at_own_team() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var own := spawn("assault_gun", 0, Vector2i(7, 5))
	assert_false(match_state.combat.can_fire_at(tank, own))


func test_cannot_fire_at_unseen_enemy() -> void:
	var gun := spawn("missile_crawler", 0, Vector2i(2, 2))   # range larger than scan
	assert_gt(gun.data.weapon.range, gun.data.scan)
	var enemy := spawn("tank", 1, Vector2i(2 + gun.data.weapon.range, 2))
	assert_false(match_state.sees(0, enemy))
	assert_false(match_state.combat.can_fire_at(gun, enemy))


func test_weapon_target_classes() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var fighter := spawn("fighter", 1, Vector2i(6, 5))
	var flak := spawn("mobile_anti_aircraft", 0, Vector2i(5, 6))
	assert_false(match_state.combat.can_target(tank, fighter), "Panzer trifft keine Flugzeuge")
	assert_true(match_state.combat.can_target(flak, fighter))
	assert_false(match_state.combat.can_target(fighter, tank), "Jäger trifft nur Flugzeuge")


func test_out_of_ammo_ends_attack_mode() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var gun := spawn("assault_gun", 1, Vector2i(7, 5))
	assert_true(match_state.combat.order_attack(tank, gun))
	assert_eq(tank.attack_target, gun)
	tank.ammo = 1
	match_state.combat.fire(tank, gun)
	assert_null(tank.attack_target)


func test_attack_order_drives_into_range() -> void:
	var tank := spawn("tank", 0, Vector2i(2, 10))
	var scout := spawn("scout", 0, Vector2i(14, 9))          # sees the target for the team
	var target := spawn("assault_gun", 1, Vector2i(16, 10))
	assert_true(match_state.sees(0, target))
	assert_false(match_state.combat.in_range(tank, target))
	assert_true(match_state.combat.order_attack(tank, target))
	assert_false(tank.path.is_empty())
	var last: Vector2i = tank.path.back()
	var r := tank.data.weapon.range
	assert_true((target.cell - last).length_squared() <= r * r, "Weg endet in Reichweite")
	assert_eq(tank.attack_target, target)
	assert_not_null(scout)


func test_reactors_are_enemies_that_can_fire() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	var gun := spawn("assault_gun", 1, Vector2i(7, 5))
	var empty := spawn("assault_gun", 1, Vector2i(7, 6))
	empty.shots = 0
	var reactors := match_state.combat.reactors(tank)
	assert_has(reactors, gun)
	assert_does_not_have(reactors, empty)


func test_blast_hits_neighbours_including_own() -> void:
	var launcher := spawn("rocket_launcher", 0, Vector2i(2, 10))
	var target := spawn("tank", 1, Vector2i(8, 10))
	var enemy_next := spawn("tank", 1, Vector2i(9, 10))
	var own_next := spawn("tank", 0, Vector2i(8, 11))
	var far := spawn("tank", 1, Vector2i(8, 13))
	assert_true(match_state.combat.can_fire_at(launcher, target))
	match_state.combat.fire(launcher, target)
	assert_has(match_state.last_blast, enemy_next)
	assert_has(match_state.last_blast, own_next, "Flächenschaden trifft auch eigene")
	assert_does_not_have(match_state.last_blast, far)
	assert_lt(enemy_next.hit_points, enemy_next.data.hit_points)
	assert_eq(far.hit_points, far.data.hit_points)


func test_fire_at_empty_cell_spends_shot() -> void:
	var tank := spawn("tank", 0, Vector2i(5, 5))
	assert_true(match_state.combat.can_fire_at_cell(tank, Vector2i(7, 5)))
	assert_false(match_state.combat.can_fire_at_cell(tank, Vector2i(5, 5)), "nicht aufs eigene Feld")
	var result := match_state.combat.fire_at_cell(tank, Vector2i(7, 5))
	assert_null(result.target)
	assert_eq(tank.shots, tank.data.weapon.shots - 1)
