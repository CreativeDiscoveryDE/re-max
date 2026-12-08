class_name SettingsPresets
extends RefCounted
## Presets of the settings: controls and game aids together under one name. Sound and display
## do not belong to it – whoever switches the preset keeps volume and resolution.
##
## "Original M.A.X." and "Modern" are fixed. Own ones lie as JSON files in dir, one file each,
## so that they can be passed on: {"name": "My preset", "values": {...}}.

const ORIGINAL := "original"
const MODERN := "modern"
const OWN_PREFIX := "own:"
const NAME_MAX := 30

## What a preset stores (fields of Settings)
const KEYS := ["control_preset", "group_limit", "edge_scroll", "scroll_speed", "halt_on_enemy",
		"paths_at_turn_end", "seen_buildings", "bindings"]

const BUILT_IN := {
	ORIGINAL: {"control_preset": "original", "group_limit": 10, "edge_scroll": true, "scroll_speed": 0.5,
			"halt_on_enemy": true, "paths_at_turn_end": false, "seen_buildings": false, "bindings": {}},
	MODERN: {"control_preset": "modern", "group_limit": 0, "edge_scroll": true, "scroll_speed": 0.5,
			"halt_on_enemy": true, "paths_at_turn_end": true, "seen_buildings": true, "bindings": {}},
}
const TITLES := {ORIGINAL: "PRESET_ORIGINAL", MODERN: "PRESET_MODERN"}

## Folder of the own presets (tests set a different one)
static var dir := "user://presets/"


## All presets: the fixed ones first, then the own ones by name.
static func ids() -> Array[String]:
	var own: Array[String] = []
	if DirAccess.dir_exists_absolute(dir):
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".json"):
				own.append(OWN_PREFIX + file.get_basename())
	own.sort()
	var result: Array[String] = [ORIGINAL, MODERN]
	result.append_array(own)
	return result


static func is_own(id: String) -> bool:
	return id.begins_with(OWN_PREFIX)


## Name for display.
static func title(id: String) -> String:
	if not is_own(id):
		return TranslationServer.translate(TITLES.get(id, id))
	var data := _read(id)
	return str(data.get("name", id.trim_prefix(OWN_PREFIX)))


## The values of a preset, {} if it does not exist. Whatever is missing in an older file comes from Modern.
static func values(id: String) -> Dictionary:
	if not is_own(id):
		return BUILT_IN.get(id, {})
	var data := _read(id)
	if data.is_empty():
		return {}
	var saved: Dictionary = data.get("values", {})
	var result := {}
	for key: String in KEYS:
		var fallback: Variant = BUILT_IN[MODERN][key]
		result[key] = type_convert(saved.get(key, fallback), typeof(fallback))
	return result


## Save an own preset (the same name overwrites). Returns its ID, "" if it did not work.
static func save_own(preset_name: String, preset_values: Dictionary) -> String:
	var shown := preset_name.strip_edges().left(NAME_MAX)
	var file := shown.validate_filename().to_lower()
	if file == "":
		return ""
	DirAccess.make_dir_recursive_absolute(dir)
	var out := FileAccess.open(dir + file + ".json", FileAccess.WRITE)
	if out == null:
		push_error("Preset konnte nicht gespeichert werden: %s" % error_string(FileAccess.get_open_error()))
		return ""
	out.store_string(JSON.stringify({"name": shown, "values": preset_values}, "\t"))
	return OWN_PREFIX + file


static func delete_own(id: String) -> void:
	if is_own(id):
		DirAccess.remove_absolute(dir + id.trim_prefix(OWN_PREFIX) + ".json")


## Do two sets of values match?
static func same(a: Dictionary, b: Dictionary) -> bool:
	for key: String in KEYS:
		var x: Variant = a.get(key)
		var y: Variant = b.get(key)
		if x is float or y is float:
			if not is_equal_approx(float(x), float(y)):
				return false
		elif x != y:
			return false
	return true


static func _read(id: String) -> Dictionary:
	var path := dir + id.trim_prefix(OWN_PREFIX) + ".json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}
