class_name StorageSlot
extends Control
## A slot in the storage dialog (original RepairShopSlot): large picture of the unit with its name, below it
## hits and ammo (or cargo) as in the info panel, below them the buttons. Transporters only have
## "Activate"; depot, hangar and dock also reload, repair and upgrade.

signal action_pressed(unit: UnitState, action: StringName)

## Hangar: picture 200 instead of 128 original pixels wide, values and buttons indented by 35 pixels
const WIDE_PICTURE := 900.0
const WIDE_SHIFT := 157.5

var unit: UnitState
var _wide := false

@onready var _buttons := {&"activate": %Activate, &"reload": %Reload, &"repair": %Repair, &"upgrade": %Upgrade}


func _ready() -> void:
	for action: StringName in _buttons:
		var button: TextureButton = _buttons[action]
		button.set_meta("ui_sound", "menu")        # original MBUTT0
		button.pressed.connect(func(): action_pressed.emit(unit, action))


## Hangar: wide picture (original 200 × 128); bay: background behind the picture (dock: E_DOCK).
func set_layout(wide: bool, bay: Texture2D) -> void:
	%Bay.texture = bay
	if wide == _wide:
		return
	_wide = wide
	var shift := WIDE_SHIFT if wide else -WIDE_SHIFT
	for node: Control in [%Hits, %Ammo, %Activate, %Reload, %Repair, %Upgrade]:
		node.position.x += shift
	for node: Control in [%Picture, %Bay]:
		node.size.x = WIDE_PICTURE if wide else 576.0


## Show a unit (null = empty slot). shop: depot & co. (more buttons). allowed: which buttons
## possible right now, e.g. {&"activate": true, &"repair": false}.
func show_unit(state: UnitState, shop: bool, allowed: Dictionary) -> void:
	unit = state
	for action: StringName in _buttons:
		var button: TextureButton = _buttons[action]
		button.visible = shop or action == &"activate"
		button.disabled = state == null or not allowed.get(action, false)
	%Picture.texture = null
	%UnitName.text = ""
	if state == null:
		%Hits.clear()
		%Ammo.clear()
		return
	var data := state.data
	if data.armory_path() != "":
		%Picture.texture = load(data.armory_path())
	%UnitName.text = state.display_name()
	%Hits.set_row("ROW_HITS", "hits", state.hit_points, data.hit_points, 4)
	if data.weapon:
		%Ammo.set_row("ROW_AMMO", "ammo", state.ammo, data.weapon.ammo)
	elif data.storage > 0 and data.cargo_type != "":
		%Ammo.set_row("ROW_CARGO", data.cargo_type, state.cargo, data.storage, 10)
	else:
		%Ammo.clear()
