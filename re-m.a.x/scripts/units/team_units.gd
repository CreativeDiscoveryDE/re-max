class_name TeamUnits
extends RefCounted
## Valid unit values of ONE team: blueprint (UnitDatabase) + bonuses.
## Base values of the team = blueprint + clan (Clans.BONUSES), plus bonuses from gold upgrades and research.
##
## The blueprints stay unchanged – here a copy with the
## bonuses is computed per type. If a bonus changes, it applies to NEWLY built units;
## already built ones keep their values (in the original: upgrading in the depot).
##
## Usage:  match.teams[0].get_stats("surveyor").movement.points

var team := 0
var clan := 0          # 1–8 (clans), 0 = none (old save games)
## Credit for upgrades (original team_units->GetGold): start gold, then 5 per running
## gold refinery and turn
var credits := 0
## Satellite in orbit: for this many of the team's turns it still sees the whole map (0 = none)
var satellite_turns := 0
## Research per topic (Research.TOPICS): level reached and turns until the next (0 = not started)
## Victory points (eco-spheres, original team_points)
var points := 0
## Statistics for the end of the game (original stats_*_built, casualties): built factories, mines, large
## buildings, units; lost large buildings and units
var stats := {"factories": 0, "mines": 0, "buildings": 0, "units": 0, "buildings_lost": 0, "units_lost": 0}
var research_levels: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
var research_left: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]

var _bonus := {}       # unit_id -> { "hit_points": 4, "movement.points": 1, … }
var _cache := {}       # unit_id -> UnitData (fully computed)
var _base := {}        # unit_id -> UnitData with the clan only
var _marks := {}       # unit_id -> MK level (1 = blueprint, every upgrade +1)
var _history := {}     # unit_id -> {MK level: bonuses of this model} – for units of older models
var _serials := {}     # unit_id -> serial number assigned last


func _init(team_index: int) -> void:
	team = team_index


## Values of this type for this team (blueprint + bonuses).
func get_stats(unit_id: String) -> UnitData:
	if not _cache.has(unit_id):
		_cache[unit_id] = _compute(unit_id)
	return _cache[unit_id]


## Set the clan: applies to the base values of all types.
func set_clan(value: int) -> void:
	clan = value
	_cache.clear()
	_base.clear()


## Base values of the team: blueprint + clan, without upgrades (original GetBaseUnitValues). Upgrade prices
## and research are computed from them.
func base_stats(unit_id: String) -> UnitData:
	if not _base.has(unit_id):
		_base[unit_id] = _compute_with(unit_id, {})
	return _base[unit_id]


## Raises a value, e.g. add_bonus("tank", "weapon.attack", 2).
## Allowed are fields of UnitData and, with a dot, those of the components.
func add_bonus(unit_id: String, attribute: String, amount: int) -> void:
	var bonuses: Dictionary = _bonus.get_or_add(unit_id, {})
	bonuses[attribute] = bonuses.get(attribute, 0) + amount
	_marks[unit_id] = get_mark(unit_id) + 1   # every upgrade = new model (MK II, MK III …)
	_cache.erase(unit_id)                     # recompute on the next query


## Take over bought upgrades: {field: plus} – together a new model (MK II, MK III …).
func apply_upgrade(unit_id: String, deltas: Dictionary) -> void:
	var bonuses: Dictionary = _bonus.get_or_add(unit_id, {})
	for attribute: String in deltas:
		bonuses[attribute] = bonuses.get(attribute, 0) + int(deltas[attribute])
	_marks[unit_id] = get_mark(unit_id) + 1
	_history.get_or_add(unit_id, {})[_marks[unit_id]] = bonuses.duplicate()
	_cache.erase(unit_id)


## Values of a particular model (save game: an MK I stays MK I even if the team already
## builds MK II). Without an entry: the current values.
func get_stats_for_mark(unit_id: String, mark: int) -> UnitData:
	if mark == get_mark(unit_id):
		return get_stats(unit_id)
	var bonus: Dictionary = _history.get(unit_id, {}).get(mark, {}) if mark > 1 else {}
	return _compute_with(unit_id, bonus)


## Current model of this type: 1 = MK I (no upgrades yet).
func get_mark(unit_id: String) -> int:
	return _marks.get(unit_id, 1)


## Next serial number for a new unit of this type ("Surveyor 3").
## Number the next unit of this type would get (without assigning it).
func peek_serial(unit_id: String) -> int:
	return _serials.get(unit_id, 0) + 1


func next_serial(unit_id: String) -> int:
	_serials[unit_id] = _serials.get(unit_id, 0) + 1
	return _serials[unit_id]


func get_bonus(unit_id: String, attribute: String) -> int:
	return _bonus.get(unit_id, {}).get(attribute, 0)


func _compute(unit_id: String) -> UnitData:
	return _compute_with(unit_id, _bonus.get(unit_id, {}))


func _compute_with(unit_id: String, bonuses: Dictionary) -> UnitData:
	var base := UnitDatabase.get_unit(unit_id)
	if base == null:
		return null
	var stats: UnitData = base.duplicate(true)  # true = also copy the components
	_add_bonuses(stats, unit_id, Clans.bonus(clan, base.res_name))
	_add_bonuses(stats, unit_id, bonuses)
	if base.fixed_turns:
		stats.turns_to_build = base.turns_to_build    # satellite rocket: research and clan change nothing
	elif base.turns_to_build > 0:
		stats.turns_to_build = maxi(1, stats.turns_to_build)
	return stats


func _add_bonuses(stats: UnitData, unit_id: String, bonuses: Dictionary) -> void:
	for attribute: String in bonuses:
		var amount: int = bonuses[attribute]
		var target: Object = stats
		var field := attribute
		if "." in attribute:                      # "weapon.attack" -> stats.weapon, "attack"
			var parts := attribute.split(".")
			target = stats.get(parts[0])
			field = parts[1]
		if target == null or not field in target:
			push_error("Bonus für unbekanntes Feld: %s.%s" % [unit_id, attribute])
			continue
		target.set(field, target.get(field) + amount)


## For save games: bonuses, models and serial numbers.
func to_dict() -> Dictionary:
	return {"bonus": _bonus, "marks": _marks, "serials": _serials, "credits": credits, "history": _history,
			"research": [research_levels, research_left], "points": points, "stats": stats, "clan": clan,
			"satellite": satellite_turns}


func load_dict(d: Dictionary) -> void:
	_bonus.clear()
	for unit_id: String in d.get("bonus", {}):
		_bonus[unit_id] = SaveCodec.to_int_dict(d.bonus[unit_id])
	_marks = SaveCodec.to_int_dict(d.get("marks", {}))
	_serials = SaveCodec.to_int_dict(d.get("serials", {}))
	credits = int(d.get("credits", 0))
	satellite_turns = int(d.get("satellite", 0))
	points = int(d.get("points", 0))
	for key: String in d.get("stats", {}):
		stats[key] = int(d.stats[key])
	var research: Array = d.get("research", [[], []])
	for i in mini(research[0].size(), research_levels.size()):
		research_levels[i] = int(research[0][i])
		research_left[i] = int(research[1][i])
	_history.clear()
	for unit_id: String in d.get("history", {}):
		var marks := {}
		for mark: String in d.history[unit_id]:
			marks[int(mark)] = SaveCodec.to_int_dict(d.history[unit_id][mark])
		_history[unit_id] = marks
	clan = int(d.get("clan", 0))
	_base.clear()
	_cache.clear()
