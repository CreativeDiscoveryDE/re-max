@tool
class_name ResourceDisplay
extends Control
## One resource in the top bar: icon on the plate + bar in the hollow.
## Built once, used three times (raw material, fuel, gold) – only the images differ.
##
## The bar is not clipped but pushed through a window (BarWindow, clip_contents)
## – so the frayed end moves with the value, as in the original.
##   Fill   (front)   sits at the smaller value: now or after this turn
##   Change (behind)  sits at the larger value: green = coming in, red = going out
##
## @tool: images and preview values are already visible in the editor.

const GAIN := Color(0.6, 1.4, 0.6)     # greenish (values > 1 brighten)
const LOSS := Color(1.4, 0.45, 0.45)   # reddish
const SLIDE_TIME := 0.4                # seconds for sliding

@export var icon: Texture2D:
	set(value):
		icon = value
		if is_node_ready():
			%Icon.texture = icon
@export var bar: Texture2D:
	set(value):
		bar = value
		if is_node_ready():
			%Fill.texture = bar
			%Change.texture = bar
## Translation key for the name in the tooltip, e.g. "HUD_RAW"
@export var name_key := ""

@export_group("Vorschau im Editor")
@export var preview_stock := 30:
	set(value):
		preview_stock = value
		_preview()
@export var preview_capacity := 50:
	set(value):
		preview_capacity = value
		_preview()
@export var preview_change := 0:
	set(value):
		preview_change = value
		_preview()

var _tween: Tween


func _ready() -> void:
	%Icon.texture = icon
	%Fill.texture = bar
	%Change.texture = bar
	if Engine.is_editor_hint():
		_preview()
	else:
		set_values(0, 1, 0, false)       # empty until real values arrive


## stock = supply now, capacity = storage size, change = +/- this turn
func set_values(stock: int, capacity: int, change: int, animate := true) -> void:
	capacity = maxi(capacity, 1)
	var after := clampi(stock + change, 0, capacity)
	var fill_x := _offset(mini(stock, after), capacity)
	var change_x := _offset(maxi(stock, after), capacity)
	%Change.modulate = GAIN if change > 0 else LOSS
	%Change.visible = after != stock

	if _tween:
		_tween.kill()
	if animate:
		_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(%Fill, "position:x", fill_x, SLIDE_TIME)
		_tween.tween_property(%Change, "position:x", change_x, SLIDE_TIME)
	else:
		%Fill.position.x = fill_x
		%Change.position.x = change_x

	tooltip_text = tr("HUD_RESOURCE_TOOLTIP") % [tr(name_key), stock, capacity, change]


## How far the bar is pushed to the left: full = 0, empty = entirely out of the window
func _offset(value: int, capacity: int) -> float:
	return (float(value) / capacity - 1.0) * %BarWindow.size.x


func _preview() -> void:
	if Engine.is_editor_hint() and is_node_ready():
		set_values(preview_stock, preview_capacity, preview_change, false)
