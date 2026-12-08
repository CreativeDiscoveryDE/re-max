extends Node
## Debug mode: on with the start parameter --debug AFTER "--" (everything after it belongs to the game,
## not Godot – Godot's own --debug is something else):
##
##   godot --path re-m.a.x -- --debug
##   In the editor: Project Settings → Editor → Run → Main Run Args:  -- --debug
##
## What it unlocks: console (key ^) with commands, F9 (show all resources).
## Usage:  if Debug.enabled: …

var enabled := false


func _ready() -> void:
	enabled = "--debug" in OS.get_cmdline_user_args()
	if enabled:
		print("Debug-Modus an")
