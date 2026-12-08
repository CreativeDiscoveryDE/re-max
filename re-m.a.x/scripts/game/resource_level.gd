class_name ResourceLevel
extends Resource
## Values for a resource at one level (Poor, Medium or Rich).
## Used in ResourceGenSettings.

@export_group("Grundrauschen")
## Smallest / largest amount on every cell before weak zones are removed
@export_range(0, 16) var normal_min := 0
@export_range(0, 16) var normal_max := 0

@export_group("Flecken")
## Strength of a patch in the middle (rolled between min and max)
@export_range(0, 16) var concentrate_min := 0
@export_range(0, 16) var concentrate_max := 0
## Distance between the patches in cells – smaller = more patches
@export_range(4, 64) var separation := 20
## How far a patch spreads – larger = wider
@export_range(1, 10) var diffusion := 5

@export_group("Zonen")
## Contribution to the minimum amount of a 2×2 zone (below it the zone is emptied)
@export var zone_min := 0
## Contribution to the maximum amount of a 2×2 zone (patches do not grow above it)
@export var zone_max := 0
