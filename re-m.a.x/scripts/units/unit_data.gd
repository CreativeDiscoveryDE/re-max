class_name UnitData
extends Resource
## Blueprint of a unit type – the same for all units of this type.
## Read from data/units.json (UnitDatabase) and NEVER changed at runtime:
## current values (damage, ammo …) belong to the individual unit,
## improvements of a team are in TeamUnits.
##
## abilities are components: movement / weapon are null if the unit
## does not have them. So query with "if data.weapon:" instead of by type.

@export var id := ""                 # e.g. "surveyor"
@export var res_name := ""           # name in MAX.RES, e.g. "ARTILLRY" (assault gun) – for the console
@export var name_key := ""           # translation key, e.g. "UNIT_SURVEYOR"
@export var portrait := ""           # picture in the info panel, e.g. "P_SURVEY" (empty = none)
@export var armory := ""             # large picture in the storage dialog, e.g. "A_TANK" (empty = none)
@export var animation := ""          # animation in the info panel (frame strip from the FLC), e.g. "surveyor.png"
@export var animation_frame_ms := 0  # display duration per frame
@export var size := 1                # 1 = 1×1 cell, 2 = 2×2 cells
@export var frames_per_clan := 0     # >0: every clan has its own images (mining station: off/on per clan)
## Building with a continuous animation (original ANIMATED, radar): the first this many frames in turn
@export var idle_frames := 0
## Frames of the spinning dish if the last "spin" row is not full (AWAC: 30), else 0
@export var spin_frames := 0
## Building in several views (concrete block): frame 0 … variants-1, chosen fixed per cell
@export var variants := 0
@export var slab := ""               # concrete slab below: "large" (2×2), "small" (1×1) or ""
## Terrain on which the building may be built (original land_type): "land" or "water"
@export var build_on := "land"
## Cell size in the sprite sheet (0 = 64 × size). Larger if images stick out (muzzle flash).
@export var sprite_cell := 0
## Cell size in the shadow sheet (0 = sprite cell + 64). Larger if a shadow sticks out further
## (hangar, shipyard, death frames of the infantry).
@export var shadow_cell := 0
## Meaning of the rows in the sprite sheet of vehicles (8 directions each):
## "body" = vehicle, "water" = on the water, "turret" = turret (turns on its own),
## "turret_fire" = turret while shooting, "fire" = vehicle while shooting
@export var sprite_rows: PackedStringArray = ["body", "water"]
## Turret: offset against the vehicle centre per facing of the VEHICLE (8 values,
## pixels). From the original data D_TANK, D_BATTLS … – the turret does not sit exactly in the middle.
@export var turret_offsets: PackedVector2Array = []
@export var turns_to_build := 0
## The build time stays fixed – research "cost", clans and computer levels do not change it (satellite rocket:
## its build time is also the satellite's lifetime).
@export var fixed_turns := false
@export var hit_points := 0
@export var armor := 0
@export var scan := 0                # sight range in cells
@export var agent_adjust := 0        # infiltrator: starting experience (clan, original ATTRIB_AGENT_ADJUST)
@export var storage := 0             # storage capacity
@export var cargo_type := ""         # what is stored: "raw", "fuel", "gold" ("" = no resources)
@export var survey := 0              # explores resources around it (0 = not at all)
@export var clears_rubble := false   # clears scrap (bulldozer)
@export var ground_cover := false    # lies on the ground, is driven over (road, platform, later bridge)
@export var connector := false       # connector (coupling): own level, connects buildings into a network
## First frame of the connector pieces in the sprite sheet (then one or two per side), 0 = does not connect
@export var connector_frame := 0
## Who builds the building: "constructor" (large buildings) or "engineer" (small ones), "" = nobody.
## Original: max_get_builder_type in the (encrypted) rules script – here from the manual.
@export var built_by := ""
@export var description_key := ""    # description in the build menu, e.g. "UNIT_MINING_STATION_DESC"
## Grammatical gender of the name for the original texts ("ein neues/neuer/neue …"):
## 0 = neuter, 1 = masculine, 2 = feminine (original Unit::GetGender)
@export var gender := 0

@export var movement: MovementData   # null = immobile (building)
@export var weapon: WeaponData       # null = unarmed

## Sounds by kind: "idle", "idle_water", "drive", "drive_water", "stop", "stop_water",
## "fire", "hit", "explode" … -> UnitSound. If a kind is missing, the unit has none.
@export var sounds: Dictionary[String, UnitSound] = {}


func is_mobile() -> bool:
	return movement != null


func is_armed() -> bool:
	return weapon != null


## Which target kind does this unit count as? "land", "sea", "air" or "building".
## As in the original: bridge, water platform and sea mine count as land targets.
func target_class() -> String:
	if movement == null:
		return "land" if id in ["bridge", "water_platform", "sea_mine"] else "building"
	match movement.terrain:
		MovementData.TerrainType.AIR:
			return "air"
		MovementData.TerrainType.WATER:
			return "sea"
	return "land"                        # land and amphibious (surveyor)


## Sound of a kind; on the water the water variant if there is one.
func get_sound(kind: String, on_water := false) -> UnitSound:
	if on_water and sounds.has(kind + "_water"):
		return sounds[kind + "_water"]
	if sounds.has(kind):
		if sounds[kind].exists():
			return sounds[kind]
		# Own file planned but never shipped (attack14, gunbt14, mstat17 are already missing on
		# the CD): as in the original the default sound of this kind – for every unit, also buildings.
		return UnitDatabase.get_default_sound(kind)
	# no sound of its own at all: vehicles take the default (SOUNDVOL), buildings stay silent.
	return UnitDatabase.get_default_sound(kind) if is_mobile() else null


## Row in the sprite sheet with this meaning, -1 if it does not exist.
func sprite_row(meaning: String) -> int:
	return sprite_rows.find(meaning)


## How many rows have this meaning (frame sequence, e.g. 12 × "walk" for the infantry).
func sprite_row_count(meaning: String) -> int:
	return sprite_rows.count(meaning)


## How many frames the spinning dish has (scanner, AWAC – original SPINNING_TURRET).
func spin_frame_count() -> int:
	return spin_frames if spin_frames > 0 else sprite_row_count("spin") * 8


## Picture for the info panel (assets/units/portraits/<portrait>.png) or "" if none.
func portrait_path() -> String:
	return "res://assets/units/portraits/%s.png" % portrait if portrait != "" else ""


## Large picture in the storage dialog (assets/units/armory/<armory>.png) or "" if none.
func armory_path() -> String:
	return "res://assets/units/armory/%s.png" % armory if armory != "" else ""


## Frame strip of the animation (assets/units/animations/<animation>) or "" if none.
func animation_path() -> String:
	return "res://assets/units/animations/" + animation if animation != "" else ""


## Sprite grid of this type: assets/units/sprites/<id>.png, plus optionally
## <id>_team.png (team colour), <id>_cycle.png (cycling colours), <id>_shadow.png (shadow).
func sprite_path(suffix := "") -> String:
	return "res://assets/units/sprites/%s%s.png" % [id, suffix]
