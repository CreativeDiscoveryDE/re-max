class_name Research
extends RefCounted
## Research as in the original (ResearchMenu_*): every running research centre works on one
## of 8 topics and gives it 1 turn of progress per turn. When a level is done, the value
## of all unit types rises by 10 % of their base value (cost: build time drops) – as a new model, like a
## bought upgrade. Existing units are upgraded afterwards (workshop, "Upgrade" at the building).
##
##   duration of a level (turns):  ((L/10 + 1.1)^7.5 − (L/10 + 1)^7.5) · 256 / factor   (L = level reached)
##   value after level L:         base value + base value · L / 10 (integer)
##   build time after level L:    base value · 10 / (L + 10), rounded, at least 1

## Topics in the order of the menu: [field in UnitData, factor (original *_factor), text, icon]
const TOPICS := [
	["weapon.attack", 16, "RESEARCH_ATTACK", "I_HRDATK"],
	["weapon.shots", 16, "RESEARCH_SHOTS", "I_SHOTS"],
	["weapon.range", 8, "RESEARCH_RANGE", "I_RANGE"],
	["armor", 32, "RESEARCH_ARMOR", "I_ARMOR"],
	["hit_points", 32, "RESEARCH_HITS", "I_HITS"],
	["movement.points", 16, "RESEARCH_SPEED", "I_SPEED"],
	["scan", 8, "RESEARCH_SCAN", "I_SCAN"],
	["turns_to_build", 8, "RESEARCH_COST", "I_GOLD"],
]
const COST := 7                            # topic "cost" (build time)


## Turns until topic goes from level level to level + 1.
static func turns_for_level(topic: int, level: int) -> int:
	var base := level / 10.0 + 1.0
	var factor: float = TOPICS[topic][1]
	return int(pow(base + 0.1, 7.5) * 256.0 / factor - pow(base, 7.5) * 256.0 / factor)


## Share of research in a type's value (original ResearchMenu_CalculateFactor) – does not count for the
## upgrade price.
@warning_ignore("integer_division")
static func share(topic: int, level: int, base_value: int) -> int:
	if topic == COST or level <= 0:
		return 0
	return base_value * level / 10


## What level level (just reached) changes in a type's value (original ResearchMenu_ApplyUpgrades).
@warning_ignore("integer_division")
static func delta(topic: int, level: int, base_value: int) -> int:
	if base_value <= 0:
		return 0
	if topic == COST:
		var before := maxi(1, ((level + 9) / 2 + base_value * 10) / (level + 9))
		var after := maxi(1, ((level + 10) / 2 + base_value * 10) / (level + 10))
		return after - before
	return level * base_value / 10 - (level - 1) * base_value / 10


## Topic of the upgrade field (e.g. "weapon.attack" → 0), -1 = none (ammo).
static func topic_of(field: String) -> int:
	for i in TOPICS.size():
		if TOPICS[i][0] == field:
			return i
	return -1
