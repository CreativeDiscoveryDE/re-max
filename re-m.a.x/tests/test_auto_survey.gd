extends MatchTest
## Auto survey: the surveyor drives a spiral, plans only to reachable cells and
## ends the order when everything reachable has been surveyed.


## Map with a mountain range (BLOCKED) from top to bottom in column wall_x.
func _walled_match(size: Vector2i, wall_x: int) -> MatchState:
	var map := land_map(size)
	for y in size.y:
		set_terrain(map, Vector2i(wall_x, y), MapData.Terrain.BLOCKED)
	return make_match(map)


## Play turns until the order ends; returns the number of turns.
func _survey_rounds(unit: UnitState, max_rounds: int) -> int:
	var rounds := 0
	while unit.order == UnitState.Order.AUTO_SURVEY and rounds < max_rounds:
		match_state.auto_survey.plan(unit)
		drive(unit)
		unit.start_turn()
		rounds += 1
	return rounds


func test_surveys_reachable_side_and_stops() -> void:
	match_state = _walled_match(MAP_SIZE, 10)
	var surveyor := spawn("surveyor", 0, Vector2i(4, 12))
	match_state.perform(surveyor, UnitActions.Id.AUTO)
	assert_eq(surveyor.order, UnitState.Order.AUTO_SURVEY)
	_survey_rounds(surveyor, 60)
	assert_eq(surveyor.order, UnitState.Order.NONE, "Auftrag endet, wenn alles Erreichbare vermessen ist")
	assert_lt(surveyor.cell.x, 10, "bleibt diesseits der Berge")
	var explored := 0
	for y in MAP_SIZE.y:
		for x in 10:
			if match_state.resources.is_explored(0, Vector2i(x, y)):
				explored += 1
	assert_gt(explored, MAP_SIZE.y * 10 * 9 / 10, "diesseits fast alles vermessen (%d Felder)" % explored)


## Large map, everything beyond the mountains unsurveyed: before, the planning searched a path across the
## whole map for every point there (many seconds, the game stood still). Now it stays quick.
func test_unreachable_land_does_not_stall_planning() -> void:
	var size := Vector2i(112, 112)
	match_state = _walled_match(size, 12)
	var surveyor := spawn("surveyor", 0, Vector2i(5, 56))
	match_state.resources.explore(0, Rect2i(0, 0, 20, size.y))      # this side surveyed (up to range behind the mountains)
	match_state.perform(surveyor, UnitActions.Id.AUTO)
	var start := Time.get_ticks_msec()
	match_state.auto_survey.plan(surveyor)
	var took := Time.get_ticks_msec() - start
	assert_true(surveyor.path.is_empty(), "nichts Erreichbares mehr zu vermessen")
	assert_eq(surveyor.order, UnitState.Order.NONE)
	assert_lt(took, 500, "Planung dauerte %d ms" % took)
