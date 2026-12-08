extends Node

const PATH := "user://settings.cfg"

enum DisplayMode { WINDOWED, FULLSCREEN, EXCLUSIVE }

const WINDOW_SIZES: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]

const KEYS := [
	"locale", "game_name", "autosave",
	"master_volume", "music_volume", "sfx_volume", "voice_volume",
	"master_muted", "music_muted", "sfx_muted", "voice_muted",
	"display_mode", "window_size", "vsync", "max_fps",
	"halt_on_enemy", "edge_scroll",	 "scroll_speed", "control_preset", "custom_game",
	"group_limit", "paths_at_turn_end", "seen_buildings", "active_preset", "bindings", "intro",
	"build_list_sorted",
]

var locale := "en"                     # first start: English, the setup dialog offers the choice
var game_name := "Player 1"
var autosave := true

var master_volume := 0.5
var music_volume := 0.5
var sfx_volume := 0.5
var voice_volume := 0.5

var master_muted := false
var music_muted := false
var sfx_muted := false
var voice_muted := false

var display_mode := DisplayMode.FULLSCREEN
var window_size := Vector2i(1920, 1080)
var vsync := true
var max_fps := 0
## Show the original's intro at start (scenes/intro)
var intro := true    

var halt_on_enemy := true
var edge_scroll := true
var scroll_speed := 0.5
## Values chosen last in the options menu for a custom game (GameConfig.custom_dict)
var custom_game := {}
## Mouse layout in the game: name in resources/controls/ ("original", "modern", "strategy")
var control_preset := "modern":
	set(value):
		control_preset = "modern" if value == "context" else value   # "context" is now called Modern
		KeyBindings.apply(bindings)            # (depending on the template the groups have digits or nothing)
		_update_controls()
## The layout currently in effect (ControlScheme with free assignment) – UnitLayer asks here which key does what
var controls: ControlScheme = load_controls("modern").duplicate()
## Free assignment of keyboard and mouse, only what differs from the default (KeyBindings)
var bindings := {}:
	set(value):
		bindings = value
		KeyBindings.apply(bindings)
		_update_controls()
## At most this many units in the selection frame (original: 10), 0 = any number
var group_limit := 0
## Drive started paths only on "End turn" (original: at the start of the turn)
var paths_at_turn_end := true
## Sort build menus by name ("A–Z" button), else the original's order
var build_list_sorted := false
## Keep showing seen enemy buildings in the fog (original: they disappear again)
var seen_buildings := true
## Chosen preset of the settings (SettingsPresets)
var active_preset := SettingsPresets.MODERN

const CONTROLS_DIR := "res://resources/controls/"
const GROUP_LIMIT_ORIGINAL := 10


## Take over the values of a preset.
func apply_preset(id: String) -> void:
	var values := SettingsPresets.values(id)
	if values.is_empty():
		return
	from_dict(values)
	active_preset = id


## The values a preset stores, as they are currently set.
func preset_values() -> Dictionary:
	var values := {}
	for key: String in SettingsPresets.KEYS:
		values[key] = get(key)
	values.bindings = bindings.duplicate(true)
	return values


## Does anything differ from the chosen preset?
func preset_changed() -> bool:
	return not SettingsPresets.same(preset_values(), SettingsPresets.values(active_preset))


## Take a template and enter the freely assigned mouse buttons.
func _update_controls() -> void:
	var scheme: ControlScheme = load_controls(control_preset).duplicate()
	scheme.command_button = KeyBindings.button_of(KeyBindings.COMMAND, bindings)
	scheme.select_button = KeyBindings.button_of(KeyBindings.SELECT, bindings)
	scheme.menu_button = KeyBindings.button_of(KeyBindings.MENU, bindings)
	controls = scheme


## Choose a mouse template: it sets command, selection and menu anew, free assignments of these three are gone.
func set_mouse_template(preset: String) -> void:
	var rest := bindings.duplicate(true)
	for action: String in [KeyBindings.COMMAND, KeyBindings.SELECT, KeyBindings.MENU]:
		rest.erase(action)
	control_preset = preset
	bindings = rest


func load_controls(preset: String) -> ControlScheme:
	var path := CONTROLS_DIR + preset + ".tres"
	if not ResourceLoader.exists(path):
		path = CONTROLS_DIR + "modern.tres"
	return load(path)


func _ready() -> void:
	load_settings()
	apply()


func apply() -> void:
	TranslationServer.set_locale(locale)
	_apply_bus("Master", master_volume, master_muted)
	_apply_bus("Music", music_volume, music_muted)
	_apply_bus("SFX", sfx_volume, sfx_muted)
	_apply_bus("Voice", voice_volume, voice_muted)

	_apply_display()

func _apply_bus(bus_name: String, volume: float, muted: bool) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_volume_db(idx, linear_to_db(volume))
	AudioServer.set_bus_mute(idx, muted)

func _apply_display() -> void:
	var window := get_window()

	var wanted_mode: Window.Mode
	match display_mode:
		DisplayMode.WINDOWED:   wanted_mode = Window.MODE_WINDOWED
		DisplayMode.FULLSCREEN: wanted_mode = Window.MODE_FULLSCREEN
		DisplayMode.EXCLUSIVE:  wanted_mode = Window.MODE_EXCLUSIVE_FULLSCREEN

	# only change when needed – apply() runs on every slider movement!
	if window.mode != wanted_mode:
		window.mode = wanted_mode

	if display_mode == DisplayMode.WINDOWED and window.size != window_size:
		window.size = window_size
		window.move_to_center()

	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = max_fps

func to_dict() -> Dictionary:
	var d := {}
	for key in KEYS:
		d[key] = get(key)
	return d


func from_dict(d: Dictionary) -> void:
	for key in d:
		set(key, d[key])


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for key in KEYS:
		cfg.set_value("settings", key, get(key))
	var err := cfg.save(PATH)
	if err != OK:
		push_error("Settings konnten nicht gespeichert werden: %s" % error_string(err))

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return  # first start → default values
	for key in KEYS:
		set(key, cfg.get_value("settings", key, get(key)))
	# state from before the presets: "Controls as in the original" was set
	if not cfg.has_section_key("settings", "active_preset") and control_preset == "original":
		apply_preset(SettingsPresets.ORIGINAL)
