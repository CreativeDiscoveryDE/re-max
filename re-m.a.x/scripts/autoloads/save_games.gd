extends Node
## Save games: slots 1, 2, 3 … as JSON files in user://saves/ (e.g. save3.json).
## Layout: {"header": {...overview for the dialog...}, "game": {...save game...}}
## The save game itself is supplied by the game world (MatchState.to_dict + camera, selection).
## VERSION goes up when the layout changes – older saves can then be converted specifically.

const DIR := "user://saves/"
const AUTOSAVE_SLOT := 10            # as in the original: slot 10 = saved automatically
const VERSION := 1


func slot_path(slot: int) -> String:
	return DIR + "save%d.json" % slot


func has_slot(slot: int) -> bool:
	return FileAccess.file_exists(slot_path(slot))


## Header of a save game: {"description", "type", "turn", "saved_at"} – empty if free.
func slot_info(slot: int) -> Dictionary:
	if not has_slot(slot):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(slot_path(slot)))
	if data is Dictionary and data.has("header"):
		return data.header
	return {}


## Write a save game to a slot. game = dictionary of the game world (see GameWorld).
func save_game(slot: int, description: String, game: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(DIR)
	var header := {
		"description": description,
		"type": "SAVE_TYPE_CUSTOM",
		"turn": game.match.turn,
		"map": game.match.config.map_id,
		"saved_at": Time.get_datetime_string_from_system(),
		"version": VERSION,
	}
	var file := FileAccess.open(slot_path(slot), FileAccess.WRITE)
	if file == null:
		push_error("Spielstand %d konnte nicht gespeichert werden: %s" % [slot, error_string(FileAccess.get_open_error())])
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"header": header, "game": game}, "\t"))
	return OK


## Read the save game of a slot; {} if empty, broken or from a newer version.
func load_game(slot: int) -> Dictionary:
	if not has_slot(slot):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(slot_path(slot)))
	if not (data is Dictionary and data.has("game")):
		push_error("Spielstand %d ist beschädigt" % slot)
		return {}
	if int(data.header.get("version", 0)) > VERSION:
		push_error("Spielstand %d stammt aus einer neueren Version" % slot)
		return {}
	return data.game

