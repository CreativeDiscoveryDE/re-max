class_name WeaponData
extends Resource
## Component "can shoot": values per unit type.

@export var attack := 0              # attack strength
@export var range := 0               # range in cells
@export var shots := 0               # shots per turn
@export var ammo := 0                # ammo (full)
@export var blast_radius := 0        # area damage (0 = only the target)
@export var move_and_fire := false   # may still shoot after moving
## Missile that flies to the target (original FIRES_MISSILES): "rocket" or "torpedo";
## "" = hit at once (cannons)
@export var projectile := ""
## What the weapon may hit: "land", "sea", "air", "building" (as in the original,
## Access_GetValidAttackTargetTypes). Mobile flak e.g. only ["air"].
@export var targets: PackedStringArray = []
