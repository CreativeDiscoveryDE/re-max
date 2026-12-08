class_name Clans
extends RefCounted
## The eight clans as in the original (SC_CLANS): bonuses on a team's base values, by MAX.RES names.
## They do not count as a model (MK), upgrades and research compute from these values.
## Index 0 = no clan (old save games), 1–8 in the order of the original.

const COUNT := 8
const AXIS := 8
const ATTACK := "weapon.attack"
const RANGE := "weapon.range"
const SPEED := "movement.points"
const SCAN := "scan"
const ARMOR := "armor"
const HITS := "hit_points"
const TURNS := "turns_to_build"
const AGENT := "agent_adjust"

const BONUSES: Array[Dictionary] = [
	{},
	{   # The Chosen: air
		"AWAC": {SCAN: 2},
		"FIGHTER": {RANGE: 1, TURNS: -1},
		"AIRTRANS": {SPEED: 4},
		"BOMBER": {ATTACK: 4, TURNS: -1},
		"AIRPLT": {TURNS: -5},
	},
	{   # Crimson Path: sea
		"MSSLBOAT": {RANGE: 1, TURNS: -1},
		"FASTBOAT": {SPEED: 2, SCAN: 1},
		"CORVETTE": {SPEED: 2, ARMOR: 1},
		"BATTLSHP": {ARMOR: 2, HITS: 4, RANGE: 1},
		"SUBMARNE": {ATTACK: 4, SPEED: 2, TURNS: -1},
		"SEATRANS": {SPEED: 2},
		"CARGOSHP": {SPEED: 2},
		"SHIPYARD": {TURNS: -5},
	},
	{   # Von Griffin: espionage
		"SCANNER": {SCAN: 4, SPEED: 1},
		"SCOUT": {SCAN: 2, SPEED: 2, ATTACK: 2},
		"SUBMARNE": {SCAN: 2, SPEED: 2, ATTACK: 4},
		"COMMANDO": {SCAN: 1, SPEED: 1, AGENT: 2, TURNS: -1},
		"RADAR": {SCAN: 6},
		"AWAC": {SCAN: 4, SPEED: 2},
		"CLNTRANS": {ARMOR: 1, HITS: 2, SPEED: 2},
	},
	{   # Ayers Hand: missiles
		"ROCKTLCH": {RANGE: 1, ATTACK: 2, TURNS: -2},
		"MISSLLCH": {RANGE: 1, ATTACK: 2, TURNS: -2},
		"ANTIMSSL": {RANGE: 1, ATTACK: 2, TURNS: -2},
		"MSSLBOAT": {RANGE: 1, ATTACK: 2, TURNS: -2},
	},
	{   # Musashi: armour
		"GUNTURRT": {ATTACK: 4, ARMOR: 2, HITS: 4},
		"TANK": {ATTACK: 4, ARMOR: 2, HITS: 4, SPEED: 1},
		"BATTLSHP": {ATTACK: 4, ARMOR: 2, HITS: 8, RANGE: 1},
		"CLNTRANS": {ARMOR: 2, HITS: 4, SPEED: 1},
	},
	{   # Sacred Eights: fast units
		"FASTBOAT": {RANGE: 1, SPEED: 2},
		"SP_FLAK": {RANGE: 1, SPEED: 2},
		"BOMBER": {ATTACK: 2, SPEED: 2},
		"ARTILLRY": {ATTACK: 4, SPEED: 2, RANGE: 1, TURNS: -2},
		"SCOUT": {ATTACK: 2, SPEED: 2},
		"CORVETTE": {ATTACK: 2, SPEED: 2},
	},
	{   # 7 Knights: defence
		"RADAR": {SCAN: 2},
		"SEAMINE": {ATTACK: 8},
		"ANTIMSSL": {RANGE: 1, ATTACK: 2, TURNS: -1},
		"GUNTURRT": {ATTACK: 4, ARMOR: 2, HITS: 4},
		"LANDMINE": {ATTACK: 8},
		"ARTYTRRT": {RANGE: 1, ATTACK: 2},
		"ANTIAIR": {RANGE: 1, ATTACK: 2},
	},
	{   # Axis Inc.: build-up, plus free constructors and engineers (StartRules.loadout)
		"LANDPLT": {TURNS: -4},
		"LIGHTPLT": {TURNS: -2},
	},
]


## Bonuses of this clan for a unit type, {} = none.
static func bonus(clan: int, res_name: String) -> Dictionary:
	return BONUSES[clan].get(res_name, {}) if clan >= 0 and clan <= COUNT else {}
