class_name OptionsMenu
extends Control
## Options menu before a custom game as in the original (GameConfigMenu, background OPTNFRM): six panels
## computer opponent, turn clocks, play mode, start credits, resource levels and victory condition. The
## chosen option has a white frame. Victory condition: six presets (turns 100/200/400 or
## points 200/400/800) or an own number in the field below.
##
## The play mode is fixed for now (simultaneous turns do not exist yet). Below it (not in the original):
## rocket launch pad on/off. The computer opponent decides
## which characters the AI has and how early and how hard it attacks (ComputerPlayer.LEVELS), which turrets
## it builds (AiBuilder) as well as build penalty and production bonus (MatchState.build_turns, mining_factor).
## "Done" takes the values into Game.config and remembers them in the settings; Esc = Cancel.
##
## Positions: original pixels × 4.5 (in the .tscn).

signal done
signal canceled

## Values per group in the order of the choice labels (original texts "120", "15 seconds" …)
const TIMERS := [0, 60, 120, 180, 240, 300, 360]
const END_TURNS := [0, 15, 30, 45, 60, 75, 90]
const CREDITS := [0, 50, 100, 150, 200, 250]
## Victory condition: [by turns?, limit] (original EventVictoryCondition)
const VICTORY := [[true, 100], [true, 200], [true, 400], [false, 200], [false, 400], [false, 800]]
## Fixed groups (not selectable yet: simultaneous turns do not exist yet)
const FIXED := ["PlayMode"]

var _config: GameConfig                    # working copy, only "Done" writes it back
var _selector := StyleBoxFlat.new()


func _ready() -> void:
	hide()
	_selector.draw_center = false
	_selector.set_border_width_all(5)
	_selector.border_color = Color.WHITE
	%Done.set_meta("ui_sound", "done")
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	UiSounds.attach(self, "menu")
	%Done.pressed.connect(_finish)
	%Cancel.pressed.connect(_cancel)
	for group in ["Opponent", "Timer", "EndTurnTime", "Credit", "Raw", "Fuel", "Gold", "Alien", "Rockets", "Victory"]:
		for label: Label in _options(group):
			label.gui_input.connect(_on_option_input.bind(group, label.get_index()))
			label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for group in FIXED:
		for label: Label in _options(group):
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# start credits: the name on the left also selects the row
	for label: Label in $Frame/CreditNames.get_children():
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.gui_input.connect(_on_option_input.bind("Credit", label.get_index()))
	for edit: LineEdit in [%TurnsEdit, %PointsEdit]:
		edit.text_changed.connect(_digits_only.bind(edit))
		edit.text_submitted.connect(func(_text: String): edit.release_focus())
		edit.focus_exited.connect(_take_edit.bind(edit))


func open() -> void:
	_config = GameConfig.from_dict(Game.config.to_dict())
	_refresh()
	show()


func _options(group: String) -> Array[Node]:
	return get_node("Frame/" + group).get_children()


func _refresh() -> void:
	_select("Opponent", _config.computer_level)
	%OpponentText.text = "OPT_LEVEL_DESC_%d" % _config.computer_level
	_select("Timer", _index_at_most(TIMERS, _config.turn_time))
	_select("EndTurnTime", _index_at_most(END_TURNS, _config.end_turn_time))
	_select("PlayMode", _config.play_mode)
	_select("Credit", _index_at_most(CREDITS, _config.starting_credit))
	_select("Raw", _config.raw_materials)
	_select("Fuel", _config.fuel)
	_select("Gold", _config.gold)
	_select("Alien", _config.alien_derelicts)
	_select("Rockets", 1 if _config.rockets else 0)
	# original DrawPanelVictoryCondition: preset by the limit, number in the field of the chosen kind
	var limit := _config.victory_value
	var victory := (0 if limit <= 100 else 1 if limit <= 200 else 2) if _config.victory_by_turns \
			else (3 if limit <= 200 else 4 if limit <= 400 else 5)
	_select("Victory", victory)
	%TurnsEdit.text = str(limit) if _config.victory_by_turns else ""
	%PointsEdit.text = "" if _config.victory_by_turns else str(limit)


## Frame around the chosen option of the group, fixed groups show the others faded.
func _select(group: String, index: int) -> void:
	for label: Label in _options(group):
		var chosen := label.get_index() == index
		label.add_theme_stylebox_override("normal", _selector if chosen else StyleBoxEmpty.new())
		if group in FIXED:
			label.modulate.a = 1.0 if chosen else 0.4


## Original: the largest level the value reaches.
func _index_at_most(values: Array, value: int) -> int:
	for i in range(values.size() - 1, 0, -1):
		if value >= values[i]:
			return i
	return 0


func _on_option_input(event: InputEvent, group: String, index: int) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	UiSounds.play("select")                    # original KCARG0
	match group:
		"Opponent": _config.computer_level = index
		"Timer": _config.turn_time = TIMERS[index]
		"EndTurnTime": _config.end_turn_time = END_TURNS[index]
		"Credit": _config.starting_credit = CREDITS[index]
		"Raw": _config.raw_materials = index as GameConfig.Level
		"Fuel": _config.fuel = index as GameConfig.Level
		"Gold": _config.gold = index as GameConfig.Level
		"Alien": _config.alien_derelicts = index
		"Rockets": _config.rockets = index == 1
		"Victory":
			_config.victory_by_turns = VICTORY[index][0]
			_config.victory_value = VICTORY[index][1]
	_refresh()


func _digits_only(text: String, edit: LineEdit) -> void:
	var digits := ""
	for c in text:
		if c.is_valid_int():
			digits += c
	if digits != text:
		var caret := edit.caret_column
		edit.text = digits
		edit.caret_column = mini(caret, digits.length())


## Take over an own number (original UpdateTextEdit): the field decides the kind (turns/points).
func _take_edit(edit: LineEdit) -> void:
	var value := edit.text.to_int()
	if value > 0:
		_config.victory_by_turns = edit == %TurnsEdit
		_config.victory_value = value
	_refresh()


func _finish() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit:
		focused.release_focus()                # still take over the number in the field
	var players := Game.config.players
	var seed_value := Game.config.match_seed
	Game.config = _config
	Game.config.players = players
	for player in players:
		player.clear_purchase()                    # start credits may have changed
	Game.config.match_seed = seed_value
	Settings.custom_game.merge(_config.custom_dict(), true)   # the team choice stays
	Settings.save_settings()
	hide()
	done.emit()


func _cancel() -> void:
	hide()
	canceled.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UiSounds.play("cancel")
		_cancel()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		UiSounds.play("done")
		_finish()
