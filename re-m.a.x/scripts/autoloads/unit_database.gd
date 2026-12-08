extends Node
## Reads data/units.json at start and builds a UnitData for every type from it.
## Errors in the file (missing field, wrong ground …) are reported at start
## – with unit and field name –, instead of leading to a crash somewhere later.
##
## Usage:  UnitDatabase.get_unit("surveyor").movement.points

const PATH := "res://data/units.json"
const DEFAULTS := { TYPE_INT: 0, TYPE_STRING: "", TYPE_BOOL: false }

var _units := {}        # id -> UnitData
var _default_sounds: Dictionary[String, UnitSound] = {}   # for units without a sound of their own
var _errors: PackedStringArray = []


func _ready() -> void:
	load_file(PATH)


func get_unit(id: String) -> UnitData:
	if not _units.has(id):
		push_error("Unbekannte Einheit: " + id)
		return null
	return _units[id]


## Default sound of a kind (e.g. "hit", "explode") when a unit has no sound of its own.
func get_default_sound(kind: String) -> UnitSound:
	return _default_sounds.get(kind)


func has_unit(id: String) -> bool:
	return _units.has(id)


func get_ids() -> Array:
	return _units.keys()


## Unit by its name in MAX.RES (e.g. "ARTILLRY"), case does not matter. "" = none.
func find_by_res_name(res_name: String) -> String:
	for id: String in _units:
		if _units[id].res_name.to_upper() == res_name.to_upper():
			return id
	return ""


## All MAX.RES names (for the console), sorted.
func get_res_names() -> Array:
	var names: Array = []
	for unit: UnitData in _units.values():
		if unit.res_name != "":
			names.append(unit.res_name)
	names.sort()
	return names


func load_file(path: String) -> bool:
	_units.clear()
	_errors.clear()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.has("units"):
		push_error("%s konnte nicht gelesen werden (kein gültiges JSON oder 'units' fehlt)" % path)
		return false

	_default_sounds = _build_sounds(data.get("default_sounds", {}), "default_sounds")
	for id: String in data.units:
		var unit := _build_unit(id, data.units[id])
		_units[id] = unit

	for error in _errors:
		push_error("units.json: " + error)
	print("UnitDatabase: %d Einheiten geladen, %d Fehler" % [_units.size(), _errors.size()])
	return _errors.is_empty()


# --- Reading ------------------------------------------------------------------

func _build_unit(id: String, d: Dictionary) -> UnitData:
	var unit := UnitData.new()
	unit.id = id
	unit.name_key = _read(d, "name", TYPE_STRING, id)
	unit.res_name = d.get("res_name", "")
	unit.size = _read(d, "size", TYPE_INT, id)
	unit.turns_to_build = _read(d, "turns_to_build", TYPE_INT, id)
	unit.fixed_turns = bool(d.get("fixed_turns", false))   # optional
	unit.hit_points = _read(d, "hit_points", TYPE_INT, id)
	unit.armor = _read(d, "armor", TYPE_INT, id)
	unit.scan = _read(d, "scan", TYPE_INT, id)
	unit.storage = _read(d, "storage", TYPE_INT, id)
	unit.cargo_type = d.get("cargo", "")   # optional
	unit.survey = int(d.get("survey", 0))   # optional
	unit.clears_rubble = bool(d.get("clears_rubble", false))
	unit.ground_cover = bool(d.get("ground_cover", false))
	unit.connector = bool(d.get("connector", false))
	unit.connector_frame = int(d.get("connector_frame", 0))
	unit.built_by = d.get("built_by", "")   # optional
	unit.description_key = d.get("description", "")   # optional
	unit.gender = int(d.get("gender", 0))   # optional
	unit.portrait = d.get("portrait", "")   # optional
	unit.armory = d.get("armory", "")       # optional
	unit.frames_per_clan = int(d.get("frames_per_clan", 0))
	unit.idle_frames = int(d.get("idle_frames", 0))
	unit.spin_frames = int(d.get("spin_frames", 0))
	unit.variants = int(d.get("variants", 0))
	unit.slab = d.get("slab", "")
	unit.build_on = d.get("build_on", "land")
	unit.sprite_cell = int(d.get("sprite_cell", 0))
	unit.shadow_cell = int(d.get("shadow_cell", 0))
	if d.has("sprite_rows"):                # optional, default: ["body", "water"]
		unit.sprite_rows = PackedStringArray(d.sprite_rows)
	for offset: Array in d.get("turret_offsets", []):   # optional, 8 × [x, y]
		unit.turret_offsets.append(Vector2(offset[0], offset[1]))
	if d.has("animation"):                  # optional: {"file": "surveyor.png", "frame_ms": 71}
		unit.animation = _read(d.animation, "file", TYPE_STRING, id + ".animation")
		unit.animation_frame_ms = _read(d.animation, "frame_ms", TYPE_INT, id + ".animation")
	unit.sounds = _build_sounds(d.get("sounds", {}), id + ".sounds")

	if d.has("movement"):
		var m: Dictionary = d.movement
		var where := id + ".movement"
		unit.movement = MovementData.new()
		unit.movement.points = _read(m, "points", TYPE_INT, where)
		unit.movement.fuel = _read(m, "fuel", TYPE_INT, where)
		var terrain: String = _read(m, "terrain", TYPE_STRING, where)
		if MovementData.TERRAIN_NAMES.has(terrain):
			unit.movement.terrain = MovementData.TERRAIN_NAMES[terrain]
		else:
			_errors.append("%s.terrain: '%s' unbekannt (erlaubt: %s)"
					% [where, terrain, ", ".join(MovementData.TERRAIN_NAMES.keys())])
		for surface in m.get("surfaces", []):
			if str(surface) in MovementData.SURFACE_OF.values():
				unit.movement.surfaces.append(str(surface))
			else:
				_errors.append("%s.surfaces: '%s' unbekannt" % [where, surface])

	if d.has("weapon"):
		var w: Dictionary = d.weapon
		var where := id + ".weapon"
		unit.weapon = WeaponData.new()
		unit.weapon.attack = _read(w, "attack", TYPE_INT, where)
		unit.weapon.range = _read(w, "range", TYPE_INT, where)
		unit.weapon.shots = _read(w, "shots", TYPE_INT, where)
		unit.weapon.ammo = _read(w, "ammo", TYPE_INT, where)
		unit.weapon.blast_radius = _read(w, "blast_radius", TYPE_INT, where)
		unit.weapon.projectile = w.get("projectile", "")   # optional
		unit.weapon.move_and_fire = _read(w, "move_and_fire", TYPE_BOOL, where)
		unit.weapon.targets = PackedStringArray(_read(w, "targets", TYPE_ARRAY, where))
	return unit


func _build_sounds(d: Dictionary, where: String) -> Dictionary[String, UnitSound]:
	var result: Dictionary[String, UnitSound] = {}
	for kind: String in d:
		var sound := UnitSound.new()
		sound.file = _read(d[kind], "file", TYPE_STRING, where + "." + kind)
		sound.volume = _read(d[kind], "volume", TYPE_INT, where + "." + kind)
		result[kind] = sound
	return result


## Reads a field and checks the type. On error: remember the message, return the default value.
## (JSON only knows decimal numbers – whole numbers arrive as float and are converted.)
func _read(d: Dictionary, key: String, type: int, where: String) -> Variant:
	if not d.has(key):
		_errors.append("%s: Feld '%s' fehlt" % [where, key])
		return DEFAULTS[type]
	var value: Variant = d[key]
	if type == TYPE_INT and value is float and value == floorf(value):
		return int(value)
	if typeof(value) != type:
		_errors.append("%s.%s: '%s' hat den falschen Typ" % [where, key, value])
		return DEFAULTS[type]
	return value
