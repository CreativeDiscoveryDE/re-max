class_name Minimap
extends Control
## Minimap at the bottom left: frame with map view, 10 map option buttons and the "Map" sign.
## Click on the sign (a push button) or key M: the minimap slides down out of view or back up;
## retracted, only the sign peeks out.
##
## The buttons are switches (toggle) and are tied to MapOptions – keyboard (G, R) and buttons
## so always show the same state. Images: minimap_up/_down.png (all buttons up/pressed),
## each button shows only its part via AtlasTexture.

const UP := preload("res://scenes/game_world/hud/minimap/minimap_up.png")
const DOWN := preload("res://scenes/game_world/hud/minimap/minimap_down.png")
const ICON_DIR := "res://scenes/game_world/hud/minimap/icons/"
const BUTTON_LABEL := preload("res://resources/themes/hud_button_label.tres")

## Button areas in the image (measured from minimap_up/_down), order as in MapOptions.OPTIONS
const ROWS := [Vector2(72, 66), Vector2(143, 65), Vector2(213, 66), Vector2(284, 65), Vector2(354, 62)]
const LEFT_X := 12.0
const RIGHT_X := 553.0
const BUTTON_W := 62.0
## The raised plate in each button (shadow falls to the bottom right) – that is where the icon sits
const PLATE := Rect2(2, 3, 49, 49)
const TITLE_RECT := Rect2(218, 4, 188, 68)
const SLIDE_TIME := 0.35

var _open := true
var _tween: Tween
var _buttons := {}                     # option -> TextureButton
var _icons := {}                       # option -> TextureRect

@onready var _body: TextureRect = %Body
@onready var map_view: MinimapView = %MapView


func _ready() -> void:
	for i in MapOptions.OPTIONS.size():
		var row: Vector2 = ROWS[i % 5]
		var x := LEFT_X if i < 5 else RIGHT_X
		_add_option_button(MapOptions.OPTIONS[i], Rect2(x, row.x, BUTTON_W, row.y))
	_add_title_button()
	MapOptions.changed.connect(_on_option_changed)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_minimap"):
		toggle()
		get_viewport().set_input_as_handled()


## Slide out or in. Retracted, only the sign stays visible.
func toggle() -> void:
	_open = not _open
	UiSounds.play("open" if _open else "close")    # as in the original IOPEN0 / ICLOS0
	if _tween:
		_tween.kill()
	# Retracted, the bottom edge of the sign is at the bottom edge of the screen – no matter how far
	# the minimap is shifted down in the scene (parts may stick out at the bottom).
	var screen_bottom := get_viewport_rect().size.y
	var closed_y := screen_bottom - global_position.y - TITLE_RECT.end.y
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(_body, "position:y", 0.0 if _open else closed_y, SLIDE_TIME)


func _add_option_button(option: String, rect: Rect2) -> void:
	var button := _make_button(rect)
	button.toggle_mode = true
	button.button_pressed = MapOptions.is_on(option)
	button.tooltip_text = tr("MAP_OPT_" + option.to_upper())
	button.toggled.connect(func(on: bool): MapOptions.set_option(option, on))

	var icon := TextureRect.new()                  # icon centred on the plate
	icon.position = PLATE.position
	icon.size = PLATE.size
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(icon)

	_buttons[option] = button
	_icons[option] = icon
	_update_icon(option)


func _add_title_button() -> void:
	var button := _make_button(TITLE_RECT)         # push button: springs back after the click
	button.set_meta("ui_sound", "")                # sounds via toggle(): slide out or in
	button.pressed.connect(toggle)
	var label := Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.text = "HUD_MINIMAP"
	label.label_settings = BUTTON_LABEL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)


## Button at rect: normal = part of UP, pressed = the same part of DOWN.
func _make_button(rect: Rect2) -> TextureButton:
	var button := TextureButton.new()
	button.position = rect.position
	button.size = rect.size
	button.texture_normal = _atlas(UP, rect)
	button.texture_pressed = _atlas(DOWN, rect)
	_body.add_child(button)
	return button


func _atlas(texture: Texture2D, rect: Rect2) -> AtlasTexture:
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = rect
	return atlas


func _on_option_changed(option: String, on: bool) -> void:
	if _buttons.has(option):
		_buttons[option].set_pressed_no_signal(on)   # e.g. after key G – without reporting again
		_update_icon(option)


func _update_icon(option: String) -> void:
	var state := "on" if MapOptions.is_on(option) else "off"
	_icons[option].texture = load(ICON_DIR + option + "_" + state + ".svg")
