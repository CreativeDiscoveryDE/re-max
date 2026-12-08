class_name ResearchMenu
extends Control
## Research menu as in the original (ResearchMenu, background RSRCHPIC), opened with "Research" at
## a working research centre. One row per topic:
##   labs (number) · ◀ slider ▶ · icon and topic · level reached (+N %) · turns until the next
## The team's working centres are distributed over the topics with ◀ ▶ (or a click on the slider);
## undistributed ones switch off on "Done" (original). Esc = Cancel, Enter = Done.
##
## Positions: original pixels × 4.5 (that is the size of the graphics).

signal closed

const SCALE := 4.5
const ROW_STEP := 28                       # original: row i at i · 28 + 70
const ROW_TOP := 70
const KNOB := preload("res://scenes/research_menu/img/PRFSLIDE.png")
const ICON_DIR := "res://scenes/build_menu/img/"
const LEFT_IMG := ["res://scenes/upgrade_menu/img/UPGLFT_U.png", "res://scenes/upgrade_menu/img/UPGLFT_D.png",
		"res://scenes/upgrade_menu/img/UPGLFT_X.png"]
const RIGHT_IMG := ["res://scenes/upgrade_menu/img/UPGRGT_U.png", "res://scenes/upgrade_menu/img/UPGRGT_D.png",
		"res://scenes/upgrade_menu/img/UPGRGT_X.png"]
const TEXT_COLOR := Color(0.91, 0.86, 0.75)
const FONT := preload("res://assets/fonts/RobotoSlab-VariableFont_wght.ttf")

var _match: MatchState
var _team := 0
var _counts: Array[int] = []               # labs per topic (as set here)
var _free := 0                             # not distributed yet
var _active := 0                           # running centres in total
var _rows: Array[Dictionary] = []          # per topic: count, knob, left, right, turns


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	%Done.pressed.connect(_finish)
	%Cancel.pressed.connect(_close)
	for i in Research.TOPICS.size():
		_rows.append(_make_row(i))


func open(team: int, match_state: MatchState) -> void:
	_match = match_state
	_team = team
	_counts = match_state.research.research_labs(team)
	_active = 0
	for n in _counts:
		_active += n
	_free = 0
	_refresh()
	show()


func _refresh() -> void:
	var t := _match.teams[_team]
	for i in _rows.size():
		var row := _rows[i]
		row.count.text = str(_counts[i])
		row.level.text = "+%d%%" % (t.research_levels[i] * 10)
		var turns := _match.research.research_turns(_team, i, _counts[i])
		row.turns.text = str(turns) if turns > 0 else ""
		row.left.disabled = _counts[i] <= 0
		row.right.disabled = _free <= 0
		var room: float = (48 * SCALE - KNOB.get_width())
		row.knob.position.x = room * _counts[i] / _active if _active > 0 else 0.0


func _set_count(topic: int, value: int) -> void:
	value = clampi(value, 0, _counts[topic] + _free)
	_free -= value - _counts[topic]
	_counts[topic] = value
	_refresh()


## One row (original ResearchControl::Init): all x/y in original pixels.
func _make_row(topic: int) -> Dictionary:
	var top := (topic * ROW_STEP + ROW_TOP) * SCALE
	var row := {}
	row.count = _label(Vector2(28, 0), Vector2(32, 17), HORIZONTAL_ALIGNMENT_RIGHT, top)
	row.left = _arrow(LEFT_IMG, Vector2(72 * SCALE, top))
	row.left.pressed.connect(func(): _set_count(topic, _counts[topic] - 1))
	row.right = _arrow(RIGHT_IMG, Vector2(143 * SCALE, top))
	row.right.pressed.connect(func(): _set_count(topic, _counts[topic] + 1))
	var slider := Control.new()                    # slider: a click sets the number (original OnClick_Slider)
	slider.position = Vector2(91 * SCALE, top)
	slider.size = Vector2(48, 17) * SCALE
	slider.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _active > 0:
			UiSounds.play("select")
			_set_count(topic, roundi(event.position.x / slider.size.x * _active)))
	%Rows.add_child(slider)
	var knob := TextureRect.new()
	knob.texture = KNOB
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slider.add_child(knob)
	row.knob = knob
	var icon := TextureRect.new()
	icon.texture = load(ICON_DIR + Research.TOPICS[topic][3] + ".png")
	icon.position = Vector2(170 * SCALE - icon.texture.get_width() / 2.0, top + 7 * SCALE - icon.texture.get_height() / 2.0)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	%Rows.add_child(icon)
	var name_label := _label(Vector2(185, 0), Vector2(49, 17), HORIZONTAL_ALIGNMENT_LEFT, top)
	name_label.text = Research.TOPICS[topic][2]
	row.level = _label(Vector2(234, 0), Vector2(44, 17), HORIZONTAL_ALIGNMENT_RIGHT, top)
	row.turns = _label(Vector2(293, 0), Vector2(40, 17), HORIZONTAL_ALIGNMENT_RIGHT, top)
	return row


func _label(at: Vector2, size: Vector2, align: HorizontalAlignment, top: float) -> Label:
	var label := Label.new()
	label.position = Vector2(at.x * SCALE, top)
	label.size = size * SCALE
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", 36)
	label.add_theme_color_override("font_color", TEXT_COLOR)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	%Rows.add_child(label)
	return label


func _arrow(images: Array, at: Vector2) -> TextureButton:
	var button := TextureButton.new()
	button.texture_normal = load(images[0])
	button.texture_pressed = load(images[1])
	button.texture_disabled = load(images[2])
	button.position = at
	button.set_meta("ui_sound", "select")                   # original KCARG0 (the HUD attaches the click)
	%Rows.add_child(button)
	return button


func _finish() -> void:
	_match.research.set_research(_team, _counts)
	_close()


func _close() -> void:
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UiSounds.play("cancel")
		_close()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		UiSounds.play("done")
		_finish()
