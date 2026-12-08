class_name AllocBar
extends Control
## A bar in the allocation menu as in the original (AllocMenu CargoBarData::Draw): the coloured bar
## (raw material, fuel, gold) slides in from the left until its end sits at the value (as in
## the top bar – not clipped); from the right the barrier tape over the part that cannot be
## reached; the number in the middle. Scale = largest value of the row.

## Click into the bar: desired value at that spot (only used for the mining bar)
signal value_clicked(value: int)

var bar: Texture2D
var tape: Texture2D
var value := 0
var scale_max := 0
var reachable := -1                    # tape from here; -1 = no tape
var _label := Label.new()
const TEXT_BOX := Color(0.06, 0.07, 0.2, 0.85)   # dark blue as in the original


func setup(bar_texture: Texture2D, tape_texture: Texture2D, text_settings: LabelSettings) -> void:
	clip_contents = true                       # the shifted image stays inside the bar field
	bar = bar_texture
	tape = tape_texture
	_label.label_settings = text_settings
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Dark box only as wide as the number (original: background darkened behind the text)
	var box := StyleBoxFlat.new()
	box.bg_color = TEXT_BOX
	box.content_margin_left = 14
	box.content_margin_right = 14
	_label.add_theme_stylebox_override("normal", box)
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.grow_vertical = Control.GROW_DIRECTION_BOTH


func show_value(new_value: int, new_scale: int, new_reachable: int, text: String) -> void:
	value = new_value
	scale_max = new_scale
	reachable = new_reachable
	_label.text = text
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)   # box fits the number
	queue_redraw()


func _draw() -> void:
	if scale_max <= 0:
		if reachable >= 0:                     # nothing can be mined: tape everywhere
			_draw_slid(tape, 0.0)
		return
	var filled := size.x * clampi(value, 0, scale_max) / float(scale_max)
	if filled > 0.0:
		_draw_slid(bar, filled - bar.get_width())  # right, frayed end sits at the value
	if reachable >= 0 and reachable < scale_max:
		_draw_slid(tape, size.x * reachable / float(scale_max))   # tape slides in from the right


## Draw the image at full size at x (not squashed, not clipped) – whatever sticks out over the
## edge is cut off by clip_contents. So the end moves with the value as in the top bar.
func _draw_slid(texture: Texture2D, x: float) -> void:
	if texture:
		draw_texture(texture, Vector2(x, (size.y - texture.get_height()) / 2.0))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and scale_max > 0:
		value_clicked.emit(roundi(event.position.x / size.x * scale_max))
		accept_event()
