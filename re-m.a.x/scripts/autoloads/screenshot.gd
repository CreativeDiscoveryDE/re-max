extends Node
## Saves a screenshot with F12 – everywhere in the game, also in menus and during the pause.
## Stored in: user://screenshots/ (Linux: ~/.local/share/godot/app_userdata/ReM.A.X/screenshots)

const DIR := "user://screenshots/"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS     # also while the game is paused


# _input instead of _unhandled_input: F12 should also work when a menu catches the key
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("screenshot"):
		take()
		get_viewport().set_input_as_handled()


## Saves the current frame and returns the full path ("" on error).
func take() -> String:
	var image := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(DIR)
	# timestamp in the name, e.g. max_2026-10-24_21-05-33.png
	var stamp := Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
	var path := DIR + "max_%s.png" % stamp
	if image.save_png(path) != OK:
		push_error("Screenshot konnte nicht gespeichert werden: " + path)
		return ""
	var full_path := ProjectSettings.globalize_path(path)
	print("Screenshot: ", full_path)
	return full_path
