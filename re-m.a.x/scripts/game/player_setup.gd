class_name PlayerSetup
extends Resource

enum Kind { HUMAN, COMPUTER, NONE }

@export var team := 0                    # 0–3 → team 1–4
@export var kind := Kind.HUMAN
@export var player_name := ""
@export var color := Color.RED
@export var clan := 0                    # 1–8 (clans), 0 = none
## Purchase menu before the game (empty = nothing bought: the free equipment StartRules.LOADOUT)
@export var purchased_units: Array[String] = []   # all vehicles of the landing, free equipment first
@export var purchased_cargo: Array[int] = []      # raw material (fuel) on board, per vehicle
@export var upgrades := {}                        # unit_id -> {field: plus}, bought before the game
@export var credits := -1                         # credit after the purchase (-1 = start credit)
## Computer: character of the AI (ComputerPlayer.STRATEGY_NAMES, rolled in the purchase), "" = none yet
@export var ai_strategy := ""


## Discard the purchase (new options or teams: credit or players no longer fit).
func clear_purchase() -> void:
	purchased_units.clear()
	purchased_cargo.clear()
	upgrades = {}
	credits = -1


func to_dict() -> Dictionary:
	return {"team": team, "kind": kind, "player_name": player_name, "color": color.to_html(),
			"clan": clan, "purchased_units": purchased_units, "purchased_cargo": purchased_cargo,
			"upgrades": upgrades, "credits": credits, "ai_strategy": ai_strategy}


static func from_dict(d: Dictionary) -> PlayerSetup:
	var p := PlayerSetup.new()
	p.team = int(d.team)
	p.kind = int(d.kind) as Kind
	p.player_name = d.player_name
	p.color = Color.html(d.color)
	p.clan = int(d.get("clan", 0))
	p.purchased_units.assign(d.get("purchased_units", []))
	for cargo in d.get("purchased_cargo", []):
		p.purchased_cargo.append(int(cargo))
	p.upgrades = d.get("upgrades", {})
	p.credits = int(d.get("credits", -1))
	p.ai_strategy = d.get("ai_strategy", "")
	return p

