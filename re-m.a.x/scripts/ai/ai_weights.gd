class_name AiWeights
extends RefCounted
## Weight tables of the computer as in the original (AiPlayer::GetWeightTable, WeightTable::RollUnitType):
## per sighted enemy kind a table of the own units to fight it with. Factories,
## constructors and engineers roll from the sum of the tables of all known enemies – so the AI builds
## what helps against what it has seen of the enemy. Data in data/ai_weights.json.

const PATH := "res://data/ai_weights.json"

static var _data: Dictionary = {}


static func _load() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _data


static var _units: Dictionary = {}


## All units that appear in any table (combat units and turrets).
static func units() -> Dictionary:
	if _units.is_empty():
		for name: String in _load().tables:
			for entry: Array in _data.tables[name]:
				_units[entry[0]] = true
	return _units


## A table as unit -> weight, only entries up to this difficulty.
static func _table(name: String, level: int) -> Dictionary:
	var result := {}
	for entry: Array in _load().tables.get(name, []):
		if entry.size() < 3 or level >= int(entry[2]):
			result[entry[0]] = result.get(entry[0], 0) + int(entry[1])
	return result


## The pool (original GetWeightTable(INVALID_ID)): anti-air, bomber and submarine table (from expert also
## infiltrator) plus the table of every known enemy, times the factors of the character.
## enemies: the unit IDs of the known enemies (every unit on its own, same kinds count several times).
static func pot(enemies: Array, level: int, strategy: ComputerPlayer.Strategy) -> Dictionary:
	var data := _load()
	var result := {}
	var names: Array = []
	for always: Array in data.always:
		if level >= int(always[1]):
			names.append(always[0])
	for unit_id: String in enemies:
		names.append(data.target_tables.get(unit_id, data.default_table))
	var cache := {}
	for name: String in names:
		if not cache.has(name):
			cache[name] = _table(name, level)
		for unit_id: String in cache[name]:
			result[unit_id] = result.get(unit_id, 0) + cache[name][unit_id]
	var factors: Dictionary = data.characters.get(ComputerPlayer.STRATEGY_NAMES[strategy], {})
	for unit_id: String in factors:
		if result.has(unit_id):
			result[unit_id] *= int(factors[unit_id])
	return result


## Weighted roll (original RollUnitType): only the units keep allows. "" = none.
static func roll(pot: Dictionary, rng: RandomNumberGenerator, keep: Callable) -> String:
	var total := 0
	var ids: Array = []
	for unit_id: String in pot:
		if pot[unit_id] > 0 and keep.call(unit_id):
			ids.append(unit_id)
			total += pot[unit_id]
	if total <= 0:
		return ""
	var pick := rng.randi_range(1, total)
	for unit_id: String in ids:
		pick -= pot[unit_id]
		if pick <= 0:
			return unit_id
	return ""
