class_name MovementData
extends Resource
## Component "can move": values per unit type.
## The movement code itself is the same for all units and only reads these values.

enum TerrainType { LAND, WATER, AMPHIBIOUS, AIR }

const TERRAIN_NAMES := {
	"land": TerrainType.LAND,
	"water": TerrainType.WATER,
	"amphibious": TerrainType.AMPHIBIOUS,
	"air": TerrainType.AIR,
}

@export var points := 0              # movement points per turn
@export var fuel := 0                # fuel (from ATTRIBS, not used yet)
@export var terrain := TerrainType.LAND
## Drivable terrain as in the original (land_type): "land", "coast", "water". A tank e.g. may
## only go onto pure land, the scout also onto shore and water, some ships also to the shore.
## Empty = derived from terrain.
@export var surfaces: Array[String] = []

const SURFACE_OF := {
	MapData.Terrain.LAND: "land",
	MapData.Terrain.SHORE: "coast",
	MapData.Terrain.WATER: "water",
}


## May the unit enter a cell with this terrain? Mountains only for aircraft.
func can_enter(ground: MapData.Terrain) -> bool:
	if terrain == TerrainType.AIR:
		return true
	if ground == MapData.Terrain.BLOCKED:
		return false
	if not surfaces.is_empty():
		return SURFACE_OF[ground] in surfaces
	match terrain:
		TerrainType.LAND:
			return ground == MapData.Terrain.LAND or ground == MapData.Terrain.SHORE
		TerrainType.WATER:
			return ground == MapData.Terrain.WATER
	return true                                         # amphibious


## Land vehicle that may also go into the water (original MOBILE_LAND_UNIT with water in land_type)?
func is_amphibious() -> bool:
	return terrain != TerrainType.WATER and terrain != TerrainType.AIR \
			and (terrain == TerrainType.AMPHIBIOUS or "water" in surfaces)
