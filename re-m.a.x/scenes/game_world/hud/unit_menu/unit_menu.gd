class_name UnitMenu
extends Control
## Unit menu as in the original: a column of buttons to the right of the unit
## (graphic UNTBTN from MAX.RES, the text comes from the translation).
## Which buttons exist is decided by UnitActions. Follows the unit when the camera moves.
## Closes after a choice, with Esc and on every click beside it.

signal action_chosen(unit: UnitState, action: UnitActions.Id)
## A click beside the menu closed it (the same click must not open it again right away)
signal closed_by_click

const BUTTON_UP := preload("res://scenes/game_world/hud/unit_menu/img/UNTBTN_U.png")
const BUTTON_DOWN := preload("res://scenes/game_world/hud/unit_menu/img/UNTBTN_D.png")
const SCALE := 4                       # original size 42 × 21 pixels
const GAP := 3                         # spacing between the buttons (original pixels)
const OFFSET := Vector2(8, 0)          # distance to the unit (screen pixels)
const TEXT_COLOR := Color(0.86, 0.82, 0.72)
const TEXT_MARGIN := 14                # distance of the text to the button edge (both sides together)
const MIN_FONT_SIZE := 16
const FONT := preload("res://assets/fonts/RobotoSlab-VariableFont_wght.ttf")

var unit: UnitState

var _view: Unit                        # node of the unit, for the position
var _box := VBoxContainer.new()
var _label_settings := LabelSettings.new()


func _ready() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override("separation", GAP * SCALE)
	add_child(_box)
	_label_settings.font = FONT
	_label_settings.font_size = 30
	_label_settings.font_color = TEXT_COLOR
	_label_settings.shadow_color = Color.BLACK
	_label_settings.shadow_offset = Vector2(2, 2)


## Open the menu for this unit; view = its node on the map.
func open(for_unit: UnitState, view: Unit, match_state: MatchState) -> void:
	unit = for_unit
	_view = view
	for child in _box.get_children():
		child.queue_free()
	var actions := UnitActions.available(unit, match_state)
	if actions.is_empty():
		close()
		return
	for action in actions:
		_box.add_child(_make_button(action))
	_follow()
	show()


func close() -> void:
	hide()
	unit = null
	_view = null


func _make_button(action: UnitActions.Id) -> TextureButton:
	var button := TextureButton.new()
	button.texture_normal = BUTTON_UP
	button.texture_pressed = BUTTON_DOWN
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_SCALE
	button.custom_minimum_size = BUTTON_UP.get_size() * SCALE
	button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(UiSounds.play.bind("menu"))   # original: MBUTT0
	button.pressed.connect(_choose.bind(action))
	var label := Label.new()
	label.text = UnitActions.label(action)
	label.label_settings = _fitting_settings(tr(label.text), button.custom_minimum_size.x - TEXT_MARGIN)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)
	return button


func _choose(action: UnitActions.Id) -> void:
	var chosen := unit
	close()
	action_chosen.emit(chosen, action)


func _process(_delta: float) -> void:
	if visible:
		_follow()


## Font that makes the text fit on the button: long words (e.g. Italian "AGGIORNAMENTO")
## are set smaller instead of sticking out over the edge.
func _fitting_settings(text: String, width: float) -> LabelSettings:
	var size := _label_settings.font_size
	while size > MIN_FONT_SIZE and FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		size -= 1
	if size == _label_settings.font_size:
		return _label_settings
	var settings: LabelSettings = _label_settings.duplicate()
	settings.font_size = size
	return settings


## Top right next to the unit, but never beyond the screen edge.
func _follow() -> void:
	if _view == null or not is_instance_valid(_view):
		close()
		return
	var half := Vector2.ONE * Unit.FRAME_SIZE * unit.data.size / 2.0
	var corner := _view.get_global_transform_with_canvas() * Vector2(half.x, -half.y)
	var size_needed := _box.get_combined_minimum_size()
	var screen := get_viewport_rect().size
	_box.position = (corner + OFFSET).clamp(Vector2.ZERO, screen - size_needed)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed \
			and not _box.get_global_rect().has_point(event.position):
		close()                                # click beside: closed, the click still takes effect
		closed_by_click.emit()
