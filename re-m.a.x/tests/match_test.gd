class_name MatchTest
extends GutTest
## Base for rule tests: a small map without graphics and a match with two teams,
## team 0 has the turn. The rules (MatchState) run entirely without display.
##
## Example:
##   var tank := spawn("tank", 0, Vector2i(2, 2))
##   assert_true(match_state.order_move(tank, Vector2i(5, 2)))

const MAP_SIZE := Vector2i(24, 24)

var match_state: MatchState


func before_each() -> void:
	match_state = make_match()


func after_each() -> void:
	match_state = null


## Match on a map of nothing but land; land_map() and set_terrain() change the terrain.
func make_match(map := land_map(), players := 2) -> MatchState:
	var config := GameConfig.new()
	config.alien_derelicts = 0
	config.match_seed = 1
	for i in players:
		var player := PlayerSetup.new()
		player.team = i
		player.kind = PlayerSetup.Kind.HUMAN if i == 0 else PlayerSetup.Kind.COMPUTER
		config.players.append(player)
	var state := MatchState.new(config, map)
	state.phase = MatchState.Phase.PLAYING
	state.active_team = 0
	return state


func land_map(size := MAP_SIZE) -> MapData:
	var map := MapData.new()
	map.id = "test"
	map.size = size
	map.terrain.resize(size.x * size.y)
	map.terrain.fill(MapData.Terrain.LAND)
	return map


## Change the terrain of a cell – before make_match() on the map the match gets.
func set_terrain(map: MapData, cell: Vector2i, terrain: MapData.Terrain) -> void:
	map.terrain[cell.y * map.size.x + cell.x] = terrain


## Set up a unit, ready for the turn (full movement, shots, ammo), building on.
func spawn(unit_id: String, team: int, cell: Vector2i) -> UnitState:
	return match_state.spawn(unit_id, team, cell, true)


## Drive until the path ends or nothing works any more; returns the number of steps.
func drive(unit: UnitState) -> int:
	var steps := 0
	while match_state.step(unit):
		steps += 1
	return steps
