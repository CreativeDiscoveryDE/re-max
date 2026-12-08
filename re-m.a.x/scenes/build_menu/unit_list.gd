class_name UnitList
extends Control
## List of units as in the original (UnitTypeSelector): per entry 32 original pixels with icon,
## name and – in the build list – the turns next to it on the right; a frame around the chosen entry.
## As many entries as fit in the height. Click selects (chosen), double click emits activated.
## Used by the build menu and the factory menu (build list and queue).

signal chosen(index: int)
signal activated(index: int)

const SLOT_HEIGHT := 32 * 4.5
const NAME_COLOR := Color(0.91, 0.86, 0.75)
const FONT := preload("res://assets/fonts/RobotoSlab-VariableFont_wght.ttf")

## Show the turns column (build list); otherwise only icon and name (factory queue)
@export var show_turns := true

var items: Array[UnitData] = []
var selected := 0
var first := 0                             # topmost visible entry
var team := 0
## Colour of the turns per unit (build menu: red if the raw material is short)
var turns_color := func(_data: UnitData) -> Color: return NAME_COLOR
## Number in the right column (purchase menu: the price instead of the turns)
var turns_value := func(data: UnitData) -> int: return data.turns_to_build
## Text next to the icon (purchase menu: "Constructor 1 (40 raw material)")
var name_text := func(_index: int, data: UnitData) -> String: return tr(data.name_key)
## Scroll buttons that are locked when there is nothing to scroll
var up_button: BaseButton
var down_button: BaseButton
var _slots: Array[Control] = []


func _ready() -> void:
	for i in slot_count():
		_slots.append(_make_slot(i))


func slot_count() -> int:
	return int(size.y / SLOT_HEIGHT)


func set_items(new_items: Array[UnitData], new_team: int, new_selected := 0) -> void:
	items = new_items
	team = new_team
	first = 0
	select(new_selected)


## Build menu list: in original order or by name (sorted), this type chosen (else the first).
func show_items(new_items: Array[UnitData], new_team: int, chosen_id: String, sorted: bool) -> void:
	var shown := Construction.sorted_by_name(new_items) if sorted else new_items
	var ids := shown.map(func(d: UnitData) -> String: return d.id)
	set_items(shown, new_team, maxi(0, ids.find(chosen_id)))


## Choose an entry and make it visible.
func select(index: int) -> void:
	selected = clampi(index, 0, maxi(0, items.size() - 1))
	first = clampi(first, selected - slot_count() + 1, selected)
	scroll(0)


func current() -> UnitData:
	return items[selected] if selected < items.size() else null


func scroll(delta: int) -> void:
	first = clampi(first + delta, 0, maxi(0, items.size() - slot_count()))
	refresh()


func refresh() -> void:
	for i in _slots.size():
		var slot := _slots[i]
		var index := first + i
		slot.visible = index < items.size()
		if not slot.visible:
			continue
		var data := items[index]
		var icon: TextureRect = slot.get_node("Icon")
		icon.texture = Unit.sheet_icon(data)
		icon.material = Unit.team_material(data, team)
		var turret: TextureRect = icon.get_node("Turret")   # tanks & co.: turret above the hull
		turret.texture = Unit.turret_icon(data)
		turret.material = icon.material
		(slot.get_node("Name") as Label).text = name_text.call(index, data)
		var turns: Label = slot.get_node("Turns")
		turns.visible = show_turns
		turns.text = str(turns_value.call(data))
		turns.self_modulate = turns_color.call(data)
		slot.get_node("Selection").visible = index == selected
	if up_button:
		up_button.disabled = first == 0
	if down_button:
		down_button.disabled = first + slot_count() >= items.size()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var index := first + int(event.position.y / SLOT_HEIGHT)
		if index < items.size():
			if index != selected:
				UiSounds.play("select")
			selected = index
			refresh()
			chosen.emit(index)
			if event.double_click:
				activated.emit(index)
		accept_event()


## One entry: icon (32 original pixels), name, turns in the column on the right.
func _make_slot(i: int) -> Control:
	var slot := Control.new()
	slot.position = Vector2(0, i * SLOT_HEIGHT)
	slot.size = Vector2(size.x, SLOT_HEIGHT)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var selection := ReferenceRect.new()           # original: frame around the chosen entry
	selection.name = "Selection"
	selection.border_color = NAME_COLOR
	selection.border_width = 4.0
	selection.editor_only = false
	selection.size = Vector2(115 * 4.5 if show_turns else size.x, SLOT_HEIGHT)
	selection.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(selection)
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.position = Vector2(8, 8)
	icon.size = Vector2(SLOT_HEIGHT - 16, SLOT_HEIGHT - 16)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(icon)
	var turret := TextureRect.new()
	turret.name = "Turret"
	turret.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	turret.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	turret.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	turret.size = icon.size
	turret.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.add_child(turret)
	var settings := LabelSettings.new()
	settings.font = FONT
	settings.font_size = 36
	settings.outline_size = 6
	settings.outline_color = Color.BLACK
	settings.font_color = NAME_COLOR
	var label := Label.new()
	label.name = "Name"
	label.label_settings = settings
	label.position = Vector2(35 * 4.5, 0)
	label.size = Vector2(80 * 4.5 if show_turns else size.x - 35 * 4.5, SLOT_HEIGHT)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(label)
	var turns := Label.new()
	turns.name = "Turns"
	turns.label_settings = settings.duplicate()
	turns.label_settings.font_color = Color.WHITE        # colour comes via self_modulate
	turns.position = Vector2(115 * 4.5, 0)
	turns.size = Vector2(20 * 4.5, SLOT_HEIGHT)
	turns.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	turns.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	turns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(turns)
	add_child(slot)
	return slot
