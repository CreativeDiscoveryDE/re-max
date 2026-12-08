class_name SaveLoadDialog
extends Control
## Save/load as in the original (LOADPIC): 10 slots per page, browse with ▲▼,
## brain animation in the middle. Two modes:
##   SAVE: choose a slot, type a description, "Save"  (slot 10 = autosave, locked)
##   LOAD: choose an occupied slot, "Load"
## Positions from the original (640 × 480, klei1984/max saveloadmenu.cpp). The graphics are
## scaled up (currently 450 %: maxres.py export --scale 4.5); the factor follows from the width
## of loadpic.png (2880 / 640 = 4.5).
## All positions are converted with it, the font is drawn at real size.
## Scaling the graphics anew = swapping the images, the code adapts.
## The dialog only reports the choice – saving/loading is done by whoever opened it.

signal save_chosen(slot: int, description: String)
signal load_chosen(slot: int)
signal canceled

enum Mode { SAVE, LOAD }

const IMG := "res://scenes/save_load/img/"
const SLOTS_PER_PAGE := 10
const PAGES := 10
const ORIGINAL_WIDTH := 640.0
const ANIM_FRAMES := 30
## Frames per row in the animation sheet – at 450 % a single strip would be wider than
## Godot allows for a texture (16384 px)
const ANIM_COLUMNS := 10
const ANIM_FRAME_MS := 67
const NAME_COLOR := Color(0.1, 0.85, 0.1)             # green as in the original
const DESC_COLOR := Color(0.9, 0.12, 0.1)             # red
const NUMBER_UP := Color8(165, 177, 199)
const NUMBER_DOWN := Color8(5, 58, 199)
const FONT := preload("res://assets/fonts/Hack-Regular.ttf")

var mode := Mode.LOAD
var page := 0
var selected := -1                     # index 0–9 on the current page, -1 = none

var _slots: Array[Dictionary] = []     # per slot: button, name, type, desc
var _group := ButtonGroup.new()
var _anim: AtlasTexture
var _anim_frame := Vector2.ZERO
var _confirm_button: TextureButton
var _k := 1.0                          # scale against the original

@onready var _frame: TextureRect = %Frame


func _ready() -> void:
	hide()
	_k = _frame.texture.get_width() / ORIGINAL_WIDTH
	%Title.add_theme_font_size_override("font_size", _font_size(13))
	_place(%Title, Rect2(234, 10, 176, 20))
	_build_slots()
	_build_buttons()
	_build_animation()


## Open the dialog. In the game the caller pauses; the dialog still runs (process_mode).
func open(new_mode: Mode) -> void:
	mode = new_mode
	%Title.text = tr("SAVE_TITLE" if mode == Mode.SAVE else "LOAD_TITLE")
	%SaveButton.visible = mode == Mode.SAVE
	%LoadButton.visible = mode == Mode.LOAD
	_confirm_button = %SaveButton if mode == Mode.SAVE else %LoadButton
	selected = -1
	_refresh()
	show()


func close() -> void:
	hide()


@warning_ignore("integer_division")
func _process(_delta: float) -> void:
	if visible and _anim:
		var frame := int(Time.get_ticks_msec() / float(ANIM_FRAME_MS)) % ANIM_FRAMES
		_anim.region.position = Vector2(frame % ANIM_COLUMNS, frame / ANIM_COLUMNS) * _anim_frame


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_on_cancel()
		get_viewport().set_input_as_handled()


func _slot_number(index: int) -> int:
	return page * SLOTS_PER_PAGE + index + 1


## Convert a rectangle from original coordinates to the scaled graphics
func _place(control: Control, original: Rect2) -> void:
	control.position = original.position * _k
	control.size = original.size * _k


## Font size: original size times factor, but drawn sharp
func _font_size(original: float) -> int:
	return roundi(original * _k)


# --- Setup -----------------------------------------------------------------------

@warning_ignore("integer_division")
func _build_slots() -> void:
	for i in SLOTS_PER_PAGE:
		var button := TextureButton.new()
		button.texture_normal = load(IMG + "file%d_up.png" % (i + 1))
		button.texture_pressed = load(IMG + "file%d_dn.png" % (i + 1))
		button.toggle_mode = true
		button.set_meta("ui_sound", "select")          # original: KCARG0
		button.button_group = _group
		button.position = Vector2(402 * (i / 5) + 16, 76 * (i % 5) + 44) * _k
		button.pressed.connect(_select.bind(i))
		_frame.add_child(button)

		var number := _label(button, Rect2(0, 0, 40, 70), 20, NUMBER_UP)
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var name_label := _label(button, Rect2(43, 16, 97, 18), 10, NAME_COLOR)
		var type_label := _label(button, Rect2(146, 16, 47, 18), 7, NAME_COLOR)
		type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

		var desc := LineEdit.new()                     # description, only editable when saving
		_place(desc, Rect2(45, 39, 143, 17))
		desc.flat = true
		desc.max_length = 30
		desc.add_theme_font_override("font", FONT)
		desc.add_theme_font_size_override("font_size", _font_size(10))
		desc.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		desc.add_theme_color_override("font_color", DESC_COLOR)
		desc.add_theme_color_override("font_uneditable_color", DESC_COLOR)
		desc.add_theme_constant_override("minimum_character_width", 0)
		var empty := StyleBoxEmpty.new()
		for style in ["normal", "focus", "read_only"]:
			desc.add_theme_stylebox_override(style, empty)
		desc.text_submitted.connect(func(_t): _on_confirm())
		button.add_child(desc)

		_slots.append({"button": button, "number": number, "name": name_label, "type": type_label, "desc": desc})


func _build_buttons() -> void:
	_menu_button("PageUp", "mnuuaro", Vector2(33, 438), "", func(): _turn_page(-1)).set_meta("ui_sound", "select")
	_menu_button("PageDown", "mnudaro", Vector2(63, 438), "", func(): _turn_page(1)).set_meta("ui_sound", "select")
	# In the original a mixed dialog (save on the left, "?" beside it) – here separate modes:
	# save and load sit at the same spot on the right, "?" is dropped.
	_menu_button("SaveButton", "mnubtn6", Vector2(514, 438), "SAVE_BUTTON", _on_confirm).set_meta("ui_sound", "done")
	_menu_button("LoadButton", "mnubtn6", Vector2(514, 438), "LOAD_BUTTON", _on_confirm).set_meta("ui_sound", "done")
	_menu_button("CancelButton", "mnubtn4", Vector2(354, 438), "CANCEL_BUTTON", _on_cancel).set_meta("ui_sound", "cancel")


func _menu_button(node_name: String, image: String, at: Vector2, text: String, action: Callable) -> TextureButton:
	var button := TextureButton.new()
	button.name = node_name
	button.texture_normal = load(IMG + image + "u.png")
	button.texture_pressed = load(IMG + image + "d.png")
	button.texture_disabled = button.texture_normal
	button.position = at * _k
	button.pressed.connect(action)
	_frame.add_child(button)
	button.owner = self                                # needed so that %Name finds the node
	button.unique_name_in_owner = true
	if text != "":
		var label := _label(button, Rect2(Vector2.ZERO, button.texture_normal.get_size() / _k), 12, Color(0.9, 0.8, 0.61))
		label.text = text
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return button


func _build_animation() -> void:
	var strip: Texture2D = load(IMG + "saveload_anim.png")
	var rows := ceili(ANIM_FRAMES / float(ANIM_COLUMNS))
	_anim_frame = Vector2(strip.get_width() / float(ANIM_COLUMNS), strip.get_height() / float(rows))
	_anim = AtlasTexture.new()
	_anim.atlas = strip
	_anim.region = Rect2(Vector2.ZERO, _anim_frame)
	var rect := TextureRect.new()
	rect.texture = _anim
	rect.position = Vector2(256, 104) * _k
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(rect)
	_frame.move_child(rect, 1)                         # directly above the background


## Time of the last save, always from large to small: "2026-10-29 23:30".
func _saved_at(info: Dictionary) -> String:
	var stamp := str(info.get("saved_at", ""))         # "2026-10-29T23:30:12"
	return stamp.substr(0, 16).replace("T", " ")


## Label at a spot in original coordinates, font size in original pixels.
func _label(parent: Control, rect: Rect2, font_size: float, color: Color) -> Label:
	var label := Label.new()
	_place(label, rect)
	label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR    # font smooth, not pixelated
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", _font_size(font_size))
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


# --- Display ---------------------------------------------------------------------

func _refresh() -> void:
	for i in SLOTS_PER_PAGE:
		var s: Dictionary = _slots[i]
		var number := _slot_number(i)
		var info := SaveGames.slot_info(number)
		s.number.text = str(number)
		s.name.text = _saved_at(info) if not info.is_empty() else ""   # when last saved
		s.type.text = tr(info.get("type", "")) if not info.is_empty() else ""
		s.desc.text = info.get("description", "")
		s.desc.editable = false
		s.button.set_pressed_no_signal(i == selected)
		s.number.add_theme_color_override("font_color", NUMBER_DOWN if i == selected else NUMBER_UP)
		# loading: only occupied slots; saving: all except the autosave
		s.button.disabled = (mode == Mode.LOAD and info.is_empty()) \
				or (mode == Mode.SAVE and number == SaveGames.AUTOSAVE_SLOT)
	%PageUp.disabled = page == 0
	%PageDown.disabled = page == PAGES - 1
	_confirm_button.disabled = selected < 0


func _select(index: int) -> void:
	selected = index
	_refresh()
	if mode == Mode.SAVE:
		var desc: LineEdit = _slots[index].desc
		desc.editable = true
		desc.grab_focus()
		desc.caret_column = desc.text.length()


func _turn_page(delta: int) -> void:
	page = clampi(page + delta, 0, PAGES - 1)
	selected = -1
	_refresh()


func _on_confirm() -> void:
	if selected < 0:
		return
	var number := _slot_number(selected)
	if mode == Mode.SAVE:
		save_chosen.emit(number, _slots[selected].desc.text.strip_edges())
	else:
		load_chosen.emit(number)


func _on_cancel() -> void:
	close()
	canceled.emit()
