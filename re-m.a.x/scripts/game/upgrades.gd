class_name Upgrades
extends RefCounted
## Unit upgrades with credit as in the original (UpgradeControl, AbstractUpgradeMenu):
## per unit type you buy a value higher in steps; the price rises steeply with the value.
##
##   price of a step from w to w + s:  level(w + s) − level(w), at least 1
##   level(w) = (w / base value)^7.5 · factor   (truncated to an integer)
##   step s by base value: below 10 → 1, below 25 → 2, below 50 → 5, else 10
##   if a step costs 800 or more, it is not possible (UPGRADECONTROL_UPGRADE_COST_LIMIT)
##
## The base value is the blueprint (UnitDatabase), later including the clan. Bought values apply to newly
## built units (new model MK II …); existing ones are upgraded in the workshop.

const COST_LIMIT := 800

## Values that can be bought, in the order of the menu (original AddUpgradeMilitary,
## AddUpgradeGeneric, AddUpgradeMobile): [field in UnitData, row of the stats panel, factor]
const ATTRIBUTES := [
	["weapon.attack", "STAT_ATTACK", 4],
	["weapon.shots", "STAT_SHOTS", 4],
	["weapon.range", "STAT_RANGE", 8],
	["weapon.ammo", "STAT_AMMO", 2],
	["armor", "STAT_ARMOR", 2],
	["hit_points", "STAT_HITS", 2],
	["scan", "STAT_SCAN", 8],
	["movement.points", "STAT_SPEED", 4],
]


## Value of a field ("weapon.attack" …) in this data, 0 if the component does not exist.
static func value(data: UnitData, field: String) -> int:
	var target: Object = data
	var name := field
	if "." in field:
		var parts := field.split(".")
		target = data.get(parts[0])
		name = parts[1]
	return int(target.get(name)) if target != null else 0


## Copy of the data with these plus values ({field: plus}) – for the preview in the menu.
static func with_deltas(data: UnitData, deltas: Dictionary) -> UnitData:
	var copy: UnitData = data.duplicate(true)
	for field: String in deltas:
		var target: Object = copy
		var name := field
		if "." in field:
			var parts := field.split(".")
			target = copy.get(parts[0])
			name = parts[1]
		if target:
			target.set(name, int(target.get(name)) + int(deltas[field]))
	return copy


## Buyable values of this type: all the blueprint has (weapon only with attack, speed only mobile).
static func available(unit_id: String) -> Array:
	var base := UnitDatabase.get_unit(unit_id)
	var result := []
	if unit_id == Construction.ROCKET or not Construction.enabled(unit_id):
		return result                              # rocket: nothing to upgrade; launch pad only with the option
	for entry: Array in ATTRIBUTES:
		if value(base, entry[0]) > 0:
			if entry[0].begins_with("weapon.") and value(base, "weapon.attack") <= 0:
				continue
			result.append(entry)
	return result


## Step size by base value.
static func step(base: int) -> int:
	if base >= 50:
		return 10
	if base >= 25:
		return 5
	if base >= 10:
		return 2
	return 1


static func _level(current: int, base: int, factor: int) -> int:
	return int(pow(float(current) / base, 7.5) * factor)


## Price to raise the value from current by one step (0 = not possible, base value 0).
static func cost(entry: Array, current: int, base: int) -> int:
	if base <= 0:
		return 0
	return maxi(1, _level(current + step(base), base, entry[2]) - _level(current, base, entry[2]))
