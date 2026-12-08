extends Node
## Map options (the buttons at the minimap): on or off, in ONE place.
## Keyboard (G, R) and the buttons at the minimap switch here; grid, resources,
## minimap … listen to "changed". So key and button always show the same state.
##
## Usage:  MapOptions.toggle("grid")   MapOptions.is_on("survey")
##              MapOptions.changed.connect(func(option, on): …)

signal changed(option: String, on: bool)

## Order as at the minimap: left from top to bottom, then right
const OPTIONS := ["survey", "hits", "scan", "status", "ammo", "grid", "colors", "range", "names", "zoom"]

## Shortcut -> option
const SHORTCUTS := {"toggle_resources": "survey", "toggle_grid": "grid"}

var _state := {}


func _ready() -> void:
	for option in OPTIONS:
		_state[option] = false


func is_on(option: String) -> bool:
	return _state.get(option, false)


func set_option(option: String, on: bool) -> void:
	if not _state.has(option):
		push_error("Unbekannte Kartenoption: " + option)
		return
	if _state[option] != on:
		_state[option] = on
		changed.emit(option, on)


func toggle(option: String) -> void:
	set_option(option, not is_on(option))


func _unhandled_input(event: InputEvent) -> void:
	for action: String in SHORTCUTS:
		if event.is_action_pressed(action):
			toggle(SHORTCUTS[action])
			get_viewport().set_input_as_handled()
			return
