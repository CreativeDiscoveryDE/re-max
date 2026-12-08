class_name UnitState
extends RefCounted
## A unit as pure data – level 3: its current state.
## "data" are the team values at the time the unit was created (level 2, TeamUnits).
## What you see and hear (sprite, move animation, sounds) is done by the node Unit.
## The state is changed via MatchState (rules), not by the display.
##
## Movement points are counted in quarter points (see Pathfinder):
## 7 points = 28 quarters. If the rest does not suffice for the next step,
## the unit stops and keeps the points.

## Standing orders: what the unit does by itself
enum Order {
	NONE,
	AUTO_SURVEY,       # drives a spiral at the end of the turn and surveys (surveyor "Auto")
	SENTRY,            # sentry (reacts to enemies in sight later)
	DONE,              # done for this turn, applies until the next
	CLEARING,          # clears scrap (bulldozer), for clear_turns turns
	BUILDING,          # building (constructor, engineer) – build_time build turns left
	BUILD_DONE,        # building done, waiting for "drive out" (then the building appears)
	EXITING,           # driving out of the finished construction site right now (afterwards the building appears)
}

## Facings in the order of the sprite frames (clockwise from north)
const DIRECTIONS: Array[Vector2i] = [
	Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1),
	Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1),
]
## flight_to when the aircraft does not fly in a straight line
const NO_FLIGHT := Vector2i(-1, -1)

var uid := 0                           # fixed number in the match (save game: references like the attack target)
var unit_id := ""                      # type, e.g. "surveyor"
var data: UnitData
var team := 0
var serial := 0                        # serial number per team and type
var mark := 1                          # model at build time: 1 = MK I
var cell := Vector2i.ZERO              # top left cell
var hit_points := 0
var moves_left := 0                    # quarter points
var path: Array[Vector2i] = []         # path still to drive, also applies across the end of the turn
## Moves in a group (original group_speed): at most as many quarter points per turn as the
## slowest of the group, so that all stay together – 0 = alone. group_moves: how much of it is left.
var group_speed := 0
var group_moves := 0
var facing := 4                        # index in DIRECTIONS, 4 = south
var turret_facing := 4                 # facing of the turret (tank), turns towards the target
var powered := true                    # building: on (working)
var clan := 1                          # clan of the team (1–8)
var order := Order.NONE
var ammo := 0                          # ammo left
var cargo := 0                         # cargo or storage (kind: data.cargo_type), at most data.storage
## Mine: output per turn per kind (together at most Economy.MINE_OUTPUT)
var raw_mining := 0
var fuel_mining := 0
var gold_mining := 0
var clear_turns := 0                   # clearing: this many starts of turn left, then done
## Clearing: the heap (top left corner and size 1/2) – for tape, cones and the position in the
## middle. Not saved, set anew on loading from the scrap below the bulldozer.
var clear_site := Vector2i(-1, -1)
var clear_size := 0
## Building (constructor, engineer): chosen last in the build menu – building, speed (1/2/4) and
## whether as a path (engineer: roads/connectors as a line). "" = nothing chosen yet.
var build_unit := ""
var build_rate := 1
var build_path := false
var build_site := Vector2i(-1, -1)     # construction site (top left corner; for the path the current cell), -1 = none
var build_target := Vector2i(-1, -1)   # engineer's path: build up to here, else -1
var build_time := 0                    # build turns left (counts down by the speed at every start of turn)
## Factory: build list (build_unit = first entry, being built right now) and whether finished entries
## are appended at the end again (original "Repeat")
var build_queue: Array[String] = []
var build_repeat := false
var shots := 0                         # shots left this turn
## Aircraft stands on a landing pad (original: not HOVERING): cannot shoot, counts as a land unit,
## trucks can serve it, and it blocks the cell for ground units
var landed := false
## Minelayer: lays (2) or clears (1) cell by cell while moving, 0 = nothing (original laying_state)
var laying := 0
## Disabled: this many own turns left without moving, shooting and scan (original disabled_turns_remaining)
var disabled_turns := 0
var experience := 0                    # infiltrator: successful actions (original experience)
## Does an enemy see it right now? (picture: submarine and transporter surface, infiltrator looks caught)
var revealed := false
## Attack order: drive there until in range, then fire (null = none)
var attack_target: UnitState
var auto_origin := Vector2i.ZERO       # centre of the survey spiral
var auto_index := 0                    # the spiral has been driven up to here
## Aircraft on a straight line (like original AirPath): from where to where it leads. The cells of the
## path lie on it; the display puts aircraft and arrows exactly on the line.
var flight_from := Vector2i.ZERO
var flight_to := NO_FLIGHT
## Transporter, depot …: loaded units. They are not in MatchState.units – not on the
## map, without sight, no obstacle; destroyed with the transporter, saved with it in the save game.
var loaded: Array[UnitState] = []
## Hit since the last start of the own turn – then a building does not repair itself (original
## damaged_this_turn, UnitInfo::Regenerate)
var damaged := false
## Eco-sphere: points it has collected (lost with it)
var points := 0
## Research centre: topic it is working on (index in Research.TOPICS)
var research_topic := 0
## Driving to this transporter right now to board (air transport: to this unit to
## pick it up) – also applies across the end of the turn
var boarding: UnitState


func _init(id: String, unit_data: UnitData, team_index: int, start_cell: Vector2i) -> void:
	unit_id = id
	data = unit_data
	team = team_index
	cell = start_cell
	hit_points = data.hit_points
	if data.weapon:
		ammo = data.weapon.ammo
	start_turn()


## All cells the unit occupies (1 for vehicles, 4 for 2×2 buildings).
func occupied_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in data.size:
		for x in data.size:
			cells.append(cell + Vector2i(x, y))
	return cells


## At the start of the turn: full movement points (remaining points are not saved up),
## "done" only applies for one turn.
func start_turn() -> void:
	moves_left = max_moves()
	group_moves = group_speed
	if data.weapon:
		shots = mini(data.weapon.shots, ammo)
	if order == Order.DONE:
		order = Order.NONE


## Facing (index in DIRECTIONS) towards another cell, rounded to 45°.
func direction_to(target: Vector2i) -> int:
	return direction_of(Vector2(target - cell))


## Facing (index in DIRECTIONS) for a direction vector, rounded to 45°.
static func direction_of(d: Vector2) -> int:
	return posmod(roundi(atan2(d.x, -d.y) / (PI / 4)), 8)      # 0 = north, clockwise


## Is it flying on a straight line right now (and still has a way ahead)?
func on_flight_line() -> bool:
	return flight_to != NO_FLIGHT and not path.is_empty()


## Where a cell of the flight lies on the line, in cell coordinates with decimals.
func flight_point(c: Vector2i) -> Vector2:
	var d := (c - flight_from).abs()
	return Pathfinder.line_point(flight_from, flight_to, maxi(d.x, d.y))


## Points that still count for the move: in a group also limited by its speed.
func drive_moves() -> int:
	return mini(moves_left, group_moves) if group_speed > 0 else moves_left


## Points of a whole turn of moving (for the display of where a turn ends).
func turn_moves() -> int:
	return mini(max_moves(), group_speed) if group_speed > 0 else max_moves()


## Stands on a construction site (building, done or driving out right now) – the construction site is occupied.
## Factories build inside themselves and have no construction site.
func at_site() -> bool:
	return order in [Order.BUILDING, Order.BUILD_DONE, Order.EXITING] and not Construction.is_factory(unit_id)


func max_moves() -> int:
	return data.movement.points * Pathfinder.STRAIGHT if data.is_mobile() else 0


## Display name as in the original, e.g. "MK II Surveyor 3".
func display_name() -> String:
	return TranslationServer.translate("HUD_UNIT_NAME") % [roman(mark), TranslationServer.translate(data.name_key), serial]


static func roman(n: int) -> String:
	const NUMERALS := [[10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]]
	var out := ""
	for pair in NUMERALS:
		while n >= pair[0]:
			out += pair[1]
			n -= pair[0]
	return out


## For save games: the whole state. The values (data) come from the team values on loading.
## The attack target is saved as a number (uid), MatchState connects it after loading.
func to_dict() -> Dictionary:
	return {
		"uid": uid, "unit_id": unit_id, "team": team, "serial": serial, "mark": mark,
		"cell": SaveCodec.vec(cell), "hit_points": hit_points, "moves_left": moves_left, "landed": landed, "laying": laying, "disabled_turns": disabled_turns, "experience": experience,
		"path": SaveCodec.vecs(path), "group": [group_speed, group_moves], "facing": facing, "turret_facing": turret_facing,
		"powered": powered, "clan": clan, "order": Order.keys()[order],
		"auto_origin": SaveCodec.vec(auto_origin), "auto_index": auto_index,
		"flight_from": SaveCodec.vec(flight_from), "flight_to": SaveCodec.vec(flight_to),
		"ammo": ammo, "shots": shots, "cargo": cargo, "clear_turns": clear_turns,
		"mining": [raw_mining, fuel_mining, gold_mining],
		"build": [build_unit, build_rate, build_path, SaveCodec.vec(build_site), build_time, SaveCodec.vec(build_target)],
		"queue": [build_queue, build_repeat],
		"attack_target": attack_target.uid if attack_target else -1,
		"boarding": boarding.uid if boarding else -1,
		"damaged": damaged,
		"research": research_topic,
		"points": points,
		"loaded": loaded.map(func(u: UnitState) -> Dictionary: return u.to_dict()),
	}


## Take over values from a save game (without attack target, see MatchState.load_state).
func load_dict(d: Dictionary) -> void:
	uid = int(d.uid)
	serial = int(d.serial)
	mark = int(d.mark)
	hit_points = int(d.hit_points)
	moves_left = int(d.moves_left)
	landed = d.get("landed", false)
	laying = int(d.get("laying", 0))
	disabled_turns = int(d.get("disabled_turns", 0))
	experience = int(d.get("experience", 0))
	path = SaveCodec.to_vecs(d.path)
	var group: Array = d.get("group", [0, 0])
	group_speed = int(group[0])
	group_moves = int(group[1])
	facing = int(d.facing)
	turret_facing = int(d.turret_facing)
	powered = d.powered
	clan = int(d.clan)
	order = Order.keys().find(d.order) as Order
	auto_origin = SaveCodec.to_vec(d.auto_origin)
	auto_index = int(d.auto_index)
	flight_from = SaveCodec.to_vec(d.get("flight_from", [0, 0]))
	flight_to = SaveCodec.to_vec(d.get("flight_to", [-1, -1]))
	ammo = int(d.ammo)
	shots = int(d.shots)
	cargo = int(d.cargo)
	clear_turns = int(d.clear_turns)
	var mining: Array = d.get("mining", [0, 0, 0])
	raw_mining = int(mining[0])
	fuel_mining = int(mining[1])
	gold_mining = int(mining[2])
	var build: Array = d.get("build", ["", 1, false, [-1, -1]])
	build_unit = str(build[0])
	build_rate = int(build[1])
	build_path = bool(build[2])
	build_site = SaveCodec.to_vec(build[3]) if build.size() > 3 else Vector2i(-1, -1)
	build_time = int(build[4]) if build.size() > 4 else 0
	build_target = SaveCodec.to_vec(build[5]) if build.size() > 5 else Vector2i(-1, -1)
	var queue: Array = d.get("queue", [[], false])
	build_queue.assign(queue[0].map(func(id): return str(id)))
	build_repeat = bool(queue[1])
	damaged = bool(d.get("damaged", false))
	research_topic = int(d.get("research", 0))
	points = int(d.get("points", 0))

