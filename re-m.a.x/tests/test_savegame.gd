extends MatchTest
## Save game and determinism: saving and loading gives the same state, and the same start plus
## the same commands give the same match (basis for replay and debugging).
## The AI match itself still runs via game_world today (animations) – here only that the AI decides
## the same from the same state.


## Match with as much as possible that a save game must hold: mine with a network, factory with
## build list, construction site, damaged and loaded units, scrap, attack target, upgrade.
func scenario(state: MatchState) -> void:
	match_state = state
	match_state.config.players[1].kind = PlayerSetup.Kind.COMPUTER
	match_state.resources.set_amount(Vector2i(4, 4), 10)
	match_state.resources.set_amount(Vector2i(5, 5), 8)
	match_state.resources.set_amount(Vector2i(5, 4), 4)
	spawn("mining_station", 0, Vector2i(4, 4))
	spawn("power_generator", 0, Vector2i(6, 4))
	spawn("power_generator", 0, Vector2i(6, 5))
	spawn("storage_unit", 0, Vector2i(4, 6)).cargo = 20
	var plant := match_state.spawn("light_vehicle_plant", 0, Vector2i(6, 6))
	var queue: Array[String] = ["scout", "supply_truck"]
	match_state.factories.set_factory_queue(plant, queue, 1, true)
	var engineer := spawn("engineer", 0, Vector2i(10, 4))
	engineer.cargo = 30
	match_state.builders.choose_build(engineer, "storage_unit", 1)
	match_state.builders.choose_site(engineer, engineer.cell)
	var carrier := spawn("personnel_carrier", 0, Vector2i(10, 8))
	match_state.logistics.load_unit(carrier, spawn("infantry", 0, Vector2i(11, 8)))
	match_state.teams[0].credits = 500
	match_state.workshop.buy_upgrades(0, {"tank": {"armor": Upgrades.step(match_state.teams[0].get_stats("tank").armor)}})
	var tank := spawn("tank", 0, Vector2i(12, 12))
	var enemy := spawn("tank", 1, Vector2i(15, 12))
	var wreck := spawn("scout", 1, Vector2i(14, 13))
	wreck.hit_points = 1
	match_state.combat.fire(tank, wreck)                     # scrap
	match_state.combat.order_attack(tank, enemy)
	match_state.combat.fire(tank, enemy)
	spawn("constructor", 1, Vector2i(18, 18)).cargo = 40
	spawn("mining_station", 1, Vector2i(20, 20))
	spawn("scout", 1, Vector2i(16, 18))
	var mover := spawn("scout", 0, Vector2i(2, 20))
	match_state.order_move(mover, Vector2i(22, 20))   # path over several turns
	match_state.step(mover)


func snapshot(state: MatchState) -> String:
	return JSON.stringify(state.to_dict(), "", true)


## Same state? On a difference only show the spot, not the whole save game.
func assert_same_state(actual: String, expected: String) -> void:
	if actual == expected:
		pass_test("gleicher Zustand")
		return
	var i := 0
	while i < mini(actual.length(), expected.length()) and actual[i] == expected[i]:
		i += 1
	var from := maxi(0, i - 60)
	fail_test("Zustand weicht ab bei Zeichen %d:\n  erwartet …%s\n  erhalten …%s" \
			% [i, expected.substr(from, 120), actual.substr(from, 120)])


func reload(state: MatchState) -> MatchState:
	var saved: Dictionary = JSON.parse_string(JSON.stringify(state.to_dict()))   # as in the file
	var loaded := MatchState.new(GameConfig.from_dict(saved.config), state.map)
	loaded.load_state(saved)
	return loaded


func test_save_and_load_gives_same_state() -> void:
	scenario(match_state)
	var before := snapshot(match_state)
	var loaded := reload(match_state)
	assert_same_state(snapshot(loaded), before)


func test_loaded_game_plays_on_identically() -> void:
	scenario(match_state)
	var original := match_state
	var loaded := reload(original)
	for state: MatchState in [original, loaded]:
		for i in 6:                                   # three turns, both teams
			for unit: UnitState in state.units.duplicate():
				if unit.team == state.active_team and unit in state.units and unit.data.is_mobile():
					while state.step(unit):
						pass
			state.end_team_turn()
	assert_eq(original.turn, loaded.turn)
	assert_same_state(snapshot(loaded), snapshot(original))


func test_same_start_gives_same_match() -> void:
	scenario(make_match())
	var a := match_state
	scenario(make_match())
	var b := match_state
	for state: MatchState in [a, b]:
		for i in 4:
			state.end_team_turn()
	assert_same_state(snapshot(b), snapshot(a))


func test_rubble_and_cargo_survive_loading() -> void:
	scenario(match_state)
	var loaded := reload(match_state)
	assert_eq(loaded.rubble.size(), match_state.rubble.size())
	assert_gt(loaded.rubble.size(), 0)
	var carrier: UnitState = loaded.units.filter(func(u: UnitState) -> bool:
			return u.unit_id == "personnel_carrier")[0]
	assert_eq(carrier.loaded.size(), 1)
	assert_eq(carrier.loaded[0].unit_id, "infantry")
	var tank: UnitState = loaded.units.filter(func(u: UnitState) -> bool:
			return u.unit_id == "tank" and u.team == 0)[0]
	assert_not_null(tank.attack_target, "Angriffsziel bleibt")
	assert_eq(loaded.teams[0].get_mark("tank"), 2, "Upgrade bleibt")


func test_ai_decides_the_same_from_the_same_state() -> void:
	var decisions: Array[String] = []
	for i in 2:
		scenario(make_match())
		match_state.end_team_turn()                  # team 1 (computer) has the turn
		assert_eq(match_state.active_team, 1)
		var ai := ComputerPlayer.new(match_state, 1)
		ai.begin_turn()
		var action := ai.next_action()
		assert_false(action.is_empty(), "die KI hat etwas zu tun")
		decisions.append("%s %d %s" % [action.kind, action.unit.uid, action.get("cell", "")])
	assert_eq(decisions[0], decisions[1])


func test_match_is_freed_when_dropped() -> void:
	scenario(make_match())
	var ref: WeakRef = weakref(match_state)
	match_state = null
	assert_null(ref.get_ref(), "die Regel-Klassen halten die Partie nicht fest")
