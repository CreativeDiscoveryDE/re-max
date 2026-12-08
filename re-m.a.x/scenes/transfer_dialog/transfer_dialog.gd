class_name TransferDialog
extends Control
## Transfer dialog as in the original (TransferMenu, graphic XFERPIC): raw material, fuel or gold
## from one unit to another. Source on the left, target on the right, the slider below.
##   number left:  what the source has afterwards    middle: amount    right: what the target has afterwards
##   slider:       how full the target is afterwards (original LimitedScrollbar)
## Preset is the most that is possible: min(room in the target, stock of the source). To the left
## below 0 you take back from the target – then the arrow turns round.
## Enter/Done = take over, Esc/Cancel = 0. The rules (amounts, carrying out) are in MatchState.
##
##   var amount := await transfer_dialog.ask(source, target, amounts, source_view, target_view)

signal answered(amount: int)

## Positions in the frame: original pixels × 4.5 (that is the size the graphics come in)
const BAR_TEXTURES := {
	"raw": preload("res://scenes/transfer_dialog/img/SMBRRAW.png"),
	"fuel": preload("res://scenes/transfer_dialog/img/SMBRFUEL.png"),
	"gold": preload("res://scenes/transfer_dialog/img/SMBRGOLD.png"),
}
const ARROW_GIVE := preload("res://scenes/transfer_dialog/img/XFRRTARO.png")
const ARROW_TAKE := preload("res://scenes/transfer_dialog/img/XFRLFARO.png")

var _value := 0
var _give_max := 0                     # at most this much to the target
var _take_max := 0                     # at most this much back (negative)
var _source_stock := 0
var _target_stock := 0
var _target_capacity := 1
var _sliding := false                  # mouse button pressed in the slider (not the click that opened the dialog)


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")             # original: NDONE0 / NCANC0 / NHELP0 / KCARG0
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	%Left.set_meta("ui_sound", "select")
	%Right.set_meta("ui_sound", "select")
	%Done.pressed.connect(_answer.bind(true))
	%Cancel.pressed.connect(_answer.bind(false))
	%Left.pressed.connect(func(): _set_value(_value - 1))
	%Right.pressed.connect(func(): _set_value(_value + 1))
	%Slot.gui_input.connect(_on_slot_input)


## Show the dialog and wait for the amount (0 = cancelled, < 0 = taken back).
## amounts from MatchState.transfer_amounts: {"source": [stock, room], "target": [...]}.
func ask(source: UnitState, target: UnitState, amounts: Dictionary, source_view: Unit, target_view: Unit) -> int:
	_source_stock = amounts.source[0]
	_target_stock = amounts.target[0]
	_target_capacity = maxi(amounts.target[1], 1)
	_give_max = mini(amounts.target[1] - _target_stock, _source_stock)
	_take_max = -mini(amounts.source[1] - _source_stock, _target_stock)
	_show_unit(%SourceIcon, %SourceName, source, source_view)
	_show_unit(%TargetIcon, %TargetName, target, target_view)
	var bar: Texture2D = BAR_TEXTURES.get(source.data.cargo_type, BAR_TEXTURES.raw)
	%Bar.texture = bar
	%Bar.size = Vector2(bar.get_width() * %BarClip.size.y / bar.get_height(), %BarClip.size.y)
	_set_value(_give_max)
	_sliding = false
	show()
	%Done.grab_focus()
	return await answered


func _show_unit(icon: TextureRect, label: Label, unit: UnitState, view: Unit) -> void:
	label.text = tr(unit.data.name_key)
	icon.texture = view.icon() if view else null
	icon.material = view.sprite.material if view else null     # team colour


func _set_value(value: int) -> void:
	_value = clampi(value, _take_max, _give_max)
	%Amount.text = str(absi(_value))
	%SourceAmount.text = str(_source_stock - _value)
	%TargetAmount.text = str(_target_stock + _value)
	%Arrow.texture = ARROW_GIVE if _value >= 0 else ARROW_TAKE
	%BarClip.size.x = %Slot.size.x * float(_target_stock + _value) / _target_capacity


## Click or drag in the slider: amount by position (how full the target should be afterwards).
## Dragging only counts after a press in the slider – otherwise the still held button of the
## click that opened the dialog would set the amount.
func _on_slot_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_sliding = event.pressed
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	var dragged: bool = _sliding and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT != 0
	if pressed or dragged:
		var fill: float = clampf(event.position.x / %Slot.size.x, 0.0, 1.0)
		var before := _value
		_set_value(roundi(fill * _target_capacity) - _target_stock)
		if _value != before and pressed:
			UiSounds.play("select")


func _answer(ok: bool) -> void:
	hide()
	answered.emit(_value if ok else 0)


## The mouse wheel sets the amount (up = more), wherever the mouse is – and so never reaches
## the camera behind (which would otherwise zoom the map).
func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		_set_value(_value + 1)
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_set_value(_value - 1)
	else:
		return
	get_viewport().set_input_as_handled()


## Sits at the back of the HUD and therefore gets the keys before the game menu.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		UiSounds.play("cancel")
		_answer(false)
	elif event.is_action_pressed("ui_accept"):
		UiSounds.play("done")
		_answer(true)
	elif event.is_action_pressed("ui_left", true):
		_set_value(_value - 1)
	elif event.is_action_pressed("ui_right", true):
		_set_value(_value + 1)
	else:
		return
	get_viewport().set_input_as_handled()
