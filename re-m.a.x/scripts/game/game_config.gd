class_name GameConfig
extends Resource

enum PlayMode { TURN_BASED, SIMULTANEOUS}
enum Level { POOR, MEDIUM, RICH}

@export var computer_level := 1              # 0 Clueless … 5 God
## Time per turn in seconds, 0 = no time limit (original "timer", default 180 there)
@export var turn_time := 0
## Remaining time for the others when one is done (simultaneous mode, original "endturn")
@export var end_turn_time := 45
@export var play_mode := PlayMode.TURN_BASED
@export var starting_credit := 150
@export var raw_materials := Level.MEDIUM
@export var fuel := Level.MEDIUM
@export var gold := Level.MEDIUM
@export var alien_derelicts := 1             # 0 None, 1 Rare, 2 Common
## Rocket launch pad and satellite (not in the original, optional)
@export var rockets := false
@export var victory_by_turns := false
@export var victory_value := 800

@export var map_id := "snow_1"
## Seed for all randomness of the match (resources, computer landing …).
## Same seed = same match. See MatchState.rng().
@export var match_seed := 0

@export var players: Array[PlayerSetup] = []

## For save games: all settings as a dictionary (JSON) and back.
const SAVED := ["computer_level", "turn_time", "end_turn_time", "play_mode", "starting_credit",
		"raw_materials", "fuel", "gold", "alien_derelicts", "rockets", "victory_by_turns", "victory_value", "map_id", "match_seed"]

## What the options menu sets and remembers for the next custom game (Settings.custom_game).
const CUSTOM := ["computer_level", "turn_time", "end_turn_time", "starting_credit", "raw_materials", "fuel", "gold",
		"alien_derelicts", "rockets", "victory_by_turns", "victory_value", "map_id"]


## The team of the (first) human – the game world shows the match from its view.
func human_team() -> int:
	for player in players:
		if player.kind == PlayerSetup.Kind.HUMAN:
			return player.team
	return 0


func custom_dict() -> Dictionary:
	var d := {}
	for key in CUSTOM:
		d[key] = get(key)
	return d


func apply_custom(d: Dictionary) -> void:
	for key in CUSTOM:
		if d.has(key):
			set(key, d[key] if d[key] is bool or d[key] is String else int(d[key]))


func to_dict() -> Dictionary:
	var d := {}
	for key in SAVED:
		d[key] = get(key)
	d["match_seed"] = str(match_seed)               # large number: as text, else JSON rounds
	d["players"] = players.map(func(p: PlayerSetup) -> Dictionary: return p.to_dict())
	return d


static func from_dict(d: Dictionary) -> GameConfig:
	var config := GameConfig.new()
	for key in SAVED:
		if d.has(key) and key != "match_seed":
			var value: Variant = d[key]
			config.set(key, value if value is String or value is bool else int(value))
	config.match_seed = int(str(d.get("match_seed", "0")))
	for p: Dictionary in d.get("players", []):
		config.players.append(PlayerSetup.from_dict(p))
	return config

