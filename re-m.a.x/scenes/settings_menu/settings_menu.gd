extends Control

signal closed

@export var in_game := false

@onready var _mode_buttons: Array[BaseButton] = [%ModeWindow, %ModeFullscreen, %ModeExclusive]
@onready var _window_size_select := get_node_or_null("%WindowSizeSelect") as OptionButton
@onready var _vsync_check := get_node_or_null("%VSync") as BaseButton

var _backup := {}
var _tab := 0                                  # open tab: controls, keys, game aids, sound, display
var _capture_action := ""                      # row "Keys" is waiting for a key press
var _capture_slot := 0
var _key_rows := {}                            # action -> row
const KEY_ROW := preload("res://scenes/settings_menu/key_row.tscn")
var _delete_armed := false                     # "Delete" pressed once: the next press deletes
var _tab_on: LabelSettings = preload("res://scenes/settings_menu/tab_on.tres")
var _tab_off: LabelSettings

@onready var _tabs: Array[TextureButton] = [%TabControls, %TabKeys, %TabHelpers, %TabSound, %TabDisplay]
@onready var _pages: Array[Control] = [%PageControls, %PageKeys, %PageHelpers, %PageSound, %PageDisplay]

const MOUSE_SCHEMES := ["original", "modern", "strategy"]


func _ready() -> void:
	_fill_languages()
	_fill_window_sizes()
	_setup_tabs()
	_setup_presets()
	_setup_keys()

	# slider: 0–100 in the UI, 0.0–1.0 in the settings
	_bind_slider(%AudioMasterLevel, "master_volume")
	_bind_slider(%AudioMusicLevel, "music_volume")
	_bind_slider(%AudioSFXLevel, "sfx_volume")
	_bind_slider(%AudioVoiceLevel, "voice_volume")

	# off/on switch: pressed = sound on
	_bind_toggle(%AudioMasterOnOff, "master_muted")
	_bind_toggle(%AudioMusicOnOff, "music_muted")
	_bind_toggle(%AudioSFXOnOff, "sfx_muted")
	_bind_toggle(%AudioVoiceOnOff, "voice_muted")

	%AutoSave.toggled.connect(func(on: bool): Settings.autosave = on)
	%LanguageSelect.item_selected.connect(_on_language_selected)
	%ModeWindow.button_group.pressed.connect(_on_display_mode_pressed)

	if _window_size_select:
		_window_size_select.item_selected.connect(_on_window_size_selected)
	%Intro.toggled.connect(func(on: bool): Settings.intro = on)
	if _vsync_check:
		_vsync_check.toggled.connect(func(on: bool):
			Settings.vsync = on
			Settings.apply())
	
	_bind_preset_toggle(%HaltOnEnemy, "halt_on_enemy")
	_bind_preset_toggle(%EdgeScroll, "edge_scroll")
	_bind_preset_toggle(%PathsAtTurnEnd, "paths_at_turn_end")
	_bind_preset_toggle(%SeenBuildings, "seen_buildings")
	%GroupLimit.toggled.connect(func(on: bool):
		Settings.group_limit = Settings.GROUP_LIMIT_ORIGINAL if on else 0
		_refresh_presets())
	for scheme: String in MOUSE_SCHEMES:
		%MouseScheme.add_item(Settings.load_controls(scheme).title)
	%MouseScheme.item_selected.connect(func(index: int):
		Settings.set_mouse_template(MOUSE_SCHEMES[index])
		_refresh_keys()
		_refresh_presets())
	_bind_slider(%ScrollSpeed, "scroll_speed")
	%ScrollSpeed.value_changed.connect(func(_value: float): _refresh_presets())
	%CancelButton.pressed.connect(_on_cancel_pressed)
	%DoneButton.pressed.connect(_on_done_pressed)
	%CancelButton.set_meta("ui_sound", "cancel")       # click in the game (UiSounds, connected in the HUD)
	%DoneButton.set_meta("ui_sound", "done")

# --- Open / close ------------------------------------------------------

func open() -> void:
	_backup = Settings.to_dict()
	_load_values_into_ui()
	%PresetNameRow.hide()
	_show_tab(_tab)
	show()
	%DoneButton.grab_focus()


func _on_done_pressed() -> void:
	_stop_capture()
	Settings.game_name = %PlayerName.text.strip_edges()
	Settings.save_settings()
	_close()


func _on_cancel_pressed() -> void:
	_stop_capture()
	Settings.from_dict(_backup)
	Settings.apply()
	_close()


func _close() -> void:
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		if %PresetNameRow.visible:
			%PresetNameRow.hide()              # first only close the name input
		else:
			_on_cancel_pressed()
		get_viewport().set_input_as_handled()


# --- Tabs --------------------------------------------------------------

func _setup_tabs() -> void:
	_tab_off = _tabs[0].get_node("Label").label_settings
	var group := ButtonGroup.new()
	for i in _tabs.size():
		_tabs[i].button_group = group
		_tabs[i].pressed.connect(_show_tab.bind(i))


## Show a tab.
func _show_tab(index: int) -> void:
	_tab = index
	_stop_capture()
	for i in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == index)
		_tabs[i].get_node("Label").label_settings = _tab_on if i == index else _tab_off
		_pages[i].visible = i == index


# --- Keys (KeyBindings) --------------------------------------------------

## One row per action; click actions (mouse) only have one gap.
func _setup_keys() -> void:
	%KeysReset.pressed.connect(_reset_keys)
	var numbers := {}                                  # text key -> which numbered row
	for entry: Array in KeyBindings.ACTIONS:
		var action: String = entry[0]
		var row: Control = KEY_ROW.instantiate()
		if entry[1] in ["BIND_GROUP", "BIND_CAMERA_POS"]:
			numbers[entry[1]] = numbers.get(entry[1], 0) + 1
			row.set_meta("number_of", entry[1])
			row.set_meta("number", numbers[entry[1]])
		row.get_node("Title").text = entry[1]
		for slot in 2:
			var button: Button = row.get_node("Slot%d" % slot)
			button.visible = slot < KeyBindings.slot_count(action)
			button.pressed.connect(_start_capture.bind(action, slot))
		%KeyRows.add_child(row)
		_key_rows[action] = row


func _refresh_keys() -> void:
	for action: String in _key_rows:
		var row: Control = _key_rows[action]
		if row.has_meta("number"):
			row.get_node("Title").text = tr(row.get_meta("number_of")) % row.get_meta("number")
		var tokens := KeyBindings.tokens_of(action, Settings.bindings)
		for slot in 2:
			var token: String = tokens[slot] if slot < tokens.size() else ""
			row.get_node("Slot%d" % slot).text = KeyBindings.label(token)


func _start_capture(action: String, slot: int) -> void:
	_stop_capture()
	_capture_action = action
	_capture_slot = slot
	_key_rows[action].get_node("Slot%d" % slot).text = "BIND_PRESS"


func _stop_capture() -> void:
	if _capture_action != "":
		_capture_action = ""
		_refresh_keys()


## While waiting for a key, every input belongs to the binding, also clicks and the mouse wheel.
func _input(event: InputEvent) -> void:
	if _capture_action == "" or not visible:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_stop_capture()
		%KeyHint.text = "BIND_HELP"
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_DELETE:
		_clear_slot()
		get_viewport().set_input_as_handled()
	else:
		var token := KeyBindings.token_of(event)
		if token != "":
			_bind(token)
			get_viewport().set_input_as_handled()


func _bind(token: String) -> void:
	var result := KeyBindings.assign(Settings.bindings, _capture_action, _capture_slot, token)
	if result.has("mouse_only"):
		%KeyHint.text = "BIND_MOUSE_ONLY"
		return                                 # keeps waiting for a mouse button
	_capture_action = ""
	if result.has("refused"):
		%KeyHint.text = tr("BIND_REFUSED") % _action_title(result.refused)
	else:
		Settings.bindings = result.bindings
		var swapped: String = result.get("swapped", "")
		%KeyHint.text = tr("BIND_SWAPPED") % _action_title(swapped) if swapped != "" else "BIND_HELP"
	_refresh_keys()
	_refresh_presets()


func _clear_slot() -> void:
	var result := KeyBindings.clear(Settings.bindings, _capture_action, _capture_slot)
	_capture_action = ""
	if result.is_empty():
		%KeyHint.text = "BIND_NEEDED"
	else:
		Settings.bindings = result.bindings
		%KeyHint.text = "BIND_HELP"
	_refresh_keys()
	_refresh_presets()


## Reset the keys to the values of the chosen preset.
func _reset_keys() -> void:
	_stop_capture()
	Settings.bindings = SettingsPresets.values(Settings.active_preset).get("bindings", {}).duplicate(true)
	%KeyHint.text = "BIND_HELP"
	_refresh_keys()
	_refresh_presets()


func _action_title(action: String) -> String:
	var row: Control = _key_rows[action]
	return row.get_node("Title").text if row.has_meta("group") else tr(row.get_node("Title").text)


# --- Presets (SettingsPresets) -------------------------------------------

func _setup_presets() -> void:
	%PresetSelect.item_selected.connect(_on_preset_selected)
	%PresetSave.pressed.connect(_on_preset_save)
	%PresetDelete.pressed.connect(_on_preset_delete)
	%PresetNameOk.pressed.connect(_store_preset)
	%PresetName.text_submitted.connect(func(_text: String): _store_preset())


## Refill the selection list; the chosen preset shows "(changed)" if the values differ.
func _refresh_presets() -> void:
	var select: OptionButton = %PresetSelect
	select.clear()
	var ids := SettingsPresets.ids()
	if Settings.active_preset not in ids:      # deleted (e.g. after cancelling): back to Modern
		Settings.active_preset = SettingsPresets.MODERN
	for i in ids.size():
		var title := SettingsPresets.title(ids[i])
		if ids[i] == Settings.active_preset and Settings.preset_changed():
			title += " " + tr("PRESET_CHANGED")
		select.add_item(title)
		select.set_item_metadata(i, ids[i])
	select.select(ids.find(Settings.active_preset))
	var own := SettingsPresets.is_own(Settings.active_preset)
	%PresetDelete.disabled = not own
	%PresetDelete.modulate.a = 1.0 if own else 0.5
	_arm_delete(false)


func _on_preset_selected(index: int) -> void:
	Settings.apply_preset(%PresetSelect.get_item_metadata(index))
	%PresetNameRow.hide()
	_load_values_into_ui()


## Ask for a name; for an own preset its name is already there (Enter overwrites it).
func _on_preset_save() -> void:
	var active: String = Settings.active_preset
	%PresetName.text = SettingsPresets.title(active) if SettingsPresets.is_own(active) else ""
	%PresetNameRow.show()
	%PresetName.grab_focus()
	%PresetName.caret_column = %PresetName.text.length()


func _store_preset() -> void:
	var id := SettingsPresets.save_own(%PresetName.text, Settings.preset_values())
	if id == "":
		%PresetName.grab_focus()               # no valid name
		return
	Settings.active_preset = id
	%PresetNameRow.hide()
	_refresh_presets()


## Deleting cannot be undone: first "Sure?", the second press deletes.
func _on_preset_delete() -> void:
	if not _delete_armed:
		_arm_delete(true)
		return
	SettingsPresets.delete_own(Settings.active_preset)
	Settings.active_preset = SettingsPresets.MODERN
	_load_values_into_ui()


func _arm_delete(on: bool) -> void:
	_delete_armed = on
	%PresetDelete.get_node("Label").text = "PRESET_SURE" if on else "PRESET_DELETE"


# --- Fill the UI with the current values ---------------------------------

func _load_values_into_ui() -> void:
	# *_no_signal: set values without firing the signals
	%AudioMasterLevel.set_value_no_signal(Settings.master_volume * 100)
	%AudioMusicLevel.set_value_no_signal(Settings.music_volume * 100)
	%AudioSFXLevel.set_value_no_signal(Settings.sfx_volume * 100)
	%AudioVoiceLevel.set_value_no_signal(Settings.voice_volume * 100)

	%AudioMasterOnOff.set_pressed_no_signal(not Settings.master_muted)
	%AudioMusicOnOff.set_pressed_no_signal(not Settings.music_muted)
	%AudioSFXOnOff.set_pressed_no_signal(not Settings.sfx_muted)
	%AudioVoiceOnOff.set_pressed_no_signal(not Settings.voice_muted)

	%AutoSave.set_pressed_no_signal(Settings.autosave)
	%PlayerName.text = Settings.game_name

	_select_by_metadata(%LanguageSelect, Settings.locale)

	for i in _mode_buttons.size():
		_mode_buttons[i].set_pressed_no_signal(i == Settings.display_mode)

	if _window_size_select:
		_select_by_metadata(_window_size_select, Settings.window_size)
	%Intro.set_pressed_no_signal(Settings.intro)
	if _vsync_check:
		_vsync_check.set_pressed_no_signal(Settings.vsync)

	_update_window_size_enabled()
	
	%HaltOnEnemy.set_pressed_no_signal(Settings.halt_on_enemy)
	%EdgeScroll.set_pressed_no_signal(Settings.edge_scroll)
	%PathsAtTurnEnd.set_pressed_no_signal(Settings.paths_at_turn_end)
	%SeenBuildings.set_pressed_no_signal(Settings.seen_buildings)
	%GroupLimit.set_pressed_no_signal(Settings.group_limit > 0)
	%MouseScheme.select(maxi(MOUSE_SCHEMES.find(Settings.control_preset), 0))
	%ScrollSpeed.set_value_no_signal(Settings.scroll_speed * 100)
	_refresh_keys()
	_refresh_presets()

func _select_by_metadata(select: OptionButton, value: Variant) -> void:
	for i in select.item_count:
		if select.get_item_metadata(i) == value:
			select.select(i)
			return

# --- Connections ---------------------------------------------------------

func _bind_slider(slider: HSlider, key: String) -> void:
	slider.value_changed.connect(func(value: float):
		Settings.set(key, value / 100)
		Settings.apply())


## Switch of a value that belongs to the preset.
func _bind_preset_toggle(button: BaseButton, key: String) -> void:
	button.toggled.connect(func(on: bool):
		Settings.set(key, on)
		_refresh_presets())


func _bind_toggle(button: BaseButton, key: String) -> void:
	button.toggled.connect(func(on: bool):
		Settings.set(key, not on)
		Settings.apply())

func _on_display_mode_pressed(button: BaseButton) -> void:
	Settings.display_mode = _mode_buttons.find(button)
	_update_window_size_enabled()
	Settings.apply()

func _fill_window_sizes() -> void:
	if not _window_size_select:
		return
	_window_size_select.clear()
	var screen := DisplayServer.screen_get_size()
	for size in Settings.WINDOW_SIZES:
		if size.x <= screen.x and size.y <= screen.y:   # only what fits on the monitor
			var idx := _window_size_select.item_count
			_window_size_select.add_item("%d × %d" % [size.x, size.y])
			_window_size_select.set_item_metadata(idx, size)


func _on_window_size_selected(index: int) -> void:
	Settings.window_size = _window_size_select.get_item_metadata(index)
	Settings.apply()


func _update_window_size_enabled() -> void:
	if _window_size_select:
		_window_size_select.disabled = Settings.display_mode != Settings.DisplayMode.WINDOWED

# --- Language --------------------------------------------------------------

func _fill_languages() -> void:
	%LanguageSelect.clear()
	var locales: Array[String] = []
	for loc in TranslationServer.get_loaded_locales():
		if loc not in locales:
			locales.append(loc)
	locales.sort()
	for i in locales.size():
		%LanguageSelect.add_item(_language_name(locales[i]))
		%LanguageSelect.set_item_metadata(i, locales[i])


func _language_name(loc: String) -> String:
	var translation := TranslationServer.get_translation_object(loc)
	if translation:
		var lang_name := String(translation.get_message("LANGUAGE_NAME"))
		if not lang_name.is_empty():
			return lang_name
	return TranslationServer.get_locale_name(loc)


func _on_language_selected(index: int) -> void:
	Settings.locale = %LanguageSelect.get_item_metadata(index)
	Settings.apply()
	_refresh_keys()
	_refresh_presets()                         # the names are translated
