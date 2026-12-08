class_name BuildMenu
extends Control
## Build menu for constructor and engineer as in the original (MobileBuildMenu, background CONBUILD):
##   right    list of buildable buildings (icon, name, turns – red if the raw material is short)
##   left     large picture or description (checkbox button), below it the stats panel
##   middle   build speed ×1 / ×2 / ×4 with turns and cost (chosen = green, too expensive = locked)
##   bottom   Cancel, ?, Done – for the engineer also "Path"
## Enter = Done, Esc = Cancel, double click in the list = Done.
## The rules (who builds what, turns, cost) are in Construction, remembered in MatchState.
##
##   var choice := await build_menu.ask(builder, team_units)     # {} = cancelled, else {"unit", "rate", "path"}
##
## Positions: original pixels × 4.5 (that is the size of the graphics).

signal answered(choice: Dictionary)

const NAME_COLOR := Color(0.91, 0.86, 0.75)
const NORMAL_COLOR := Color(0.91, 0.86, 0.75)
const CHOSEN_COLOR := Color(0.3, 0.95, 0.3)      # chosen speed (original: green)
const SHORT_COLOR := Color(0.95, 0.25, 0.2)      # raw material is short (original: red)

## The "Describe" checkbox keeps its state between calls, as in the original
static var show_description := false

var _builder: UnitState
var _rate := 1
var _items: Array[UnitData] = []               # in original order

@onready var _list: UnitList = %List
@onready var _rate_buttons: Array[TextureButton] = [%RateX1, %RateX2, %RateX4]
@onready var _turn_labels: Array[Label] = [%TurnsX1, %TurnsX2, %TurnsX4]
@onready var _cost_labels: Array[Label] = [%CostX1, %CostX2, %CostX4]


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")             # original: NDONE0 / NCANC0 / NHELP0
	%Path.set_meta("ui_sound", "done")
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	%Description.set_meta("ui_sound", "select")    # KCARG0
	%Up.set_meta("ui_sound", "select")
	%Down.set_meta("ui_sound", "select")
	%Done.pressed.connect(_finish.bind(false))
	%Path.pressed.connect(_finish.bind(true))
	%Cancel.pressed.connect(_cancel)
	%Description.toggled.connect(_on_description_toggled)
	%Sort.set_meta("ui_sound", "select")
	%Sort.toggled.connect(_on_sort_toggled)
	%Up.pressed.connect(_list.scroll.bind(-1))
	%Down.pressed.connect(_list.scroll.bind(1))
	var group := ButtonGroup.new()
	for i in _rate_buttons.size():
		var button := _rate_buttons[i]
		button.button_group = group
		button.set_meta("ui_sound", "menu")        # MBUTT0
		button.pressed.connect(_set_rate.bind(Construction.RATES[i]))
	_list.up_button = %Up
	_list.down_button = %Down
	_list.turns_color = _turns_color
	_list.chosen.connect(func(_i: int): _update())
	_list.activated.connect(func(_i: int): _finish(false))


## Open the menu for this builder and wait for the choice.
## hidden: types not offered here (rocket launch pad if the team already has one).
func ask(builder: UnitState, team_units: TeamUnits, hidden: Array = []) -> Dictionary:
	_builder = builder
	_items.assign(Construction.buildable(builder.unit_id, team_units).filter(func(d: UnitData) -> bool:
		return d.id not in hidden))                # with upgrades and research
	%Sort.set_pressed_no_signal(Settings.build_list_sorted)
	_list.show_items(_items, builder.team, builder.build_unit, Settings.build_list_sorted)
	_rate = builder.build_rate
	%Path.visible = builder.unit_id == "engineer"
	%Description.set_pressed_no_signal(show_description)
	_update()
	show()
	%Done.grab_focus()
	return await answered


# --- Display -----------------------------------------------------------------------

func _update() -> void:
	_list.refresh()
	var data := _list.current()
	if data == null:
		return
	%Picture.show_unit(data)
	%DescriptionText.text = tr(data.description_key) if data.description_key != "" else ""
	%DescriptionText.visible = show_description
	%Stats.show_unit(data)
	_update_rates(data)


## Turns in the list are red if the builder's raw material is short.
func _turns_color(data: UnitData) -> Color:
	var enough := _builder.cargo >= data.turns_to_build * Construction.raw_per_turn(_builder.unit_id, 1)
	return NAME_COLOR if enough else SHORT_COLOR


## Speed buttons: turns and cost per speed; whatever the stock cannot pay for is locked
## (original AbstractBuildMenu::Draw). The chosen speed is shown green.
func _update_rates(data: UnitData) -> void:
	var max_rate := Construction.max_rate(_builder.unit_id, data.turns_to_build, _builder.cargo)
	_rate = mini(_rate, max_rate)
	for i in Construction.RATES.size():
		var rate: int = Construction.RATES[i]
		var allowed := rate <= max_rate
		_rate_buttons[i].disabled = not allowed
		_rate_buttons[i].modulate = Color.WHITE if allowed else Color(0.55, 0.55, 0.55)
		_rate_buttons[i].set_pressed_no_signal(rate == _rate)
		var color := CHOSEN_COLOR if rate == _rate else NORMAL_COLOR
		var values: Array[int]
		if rate == 1:
			values = [data.turns_to_build, data.turns_to_build * Construction.raw_per_turn(_builder.unit_id, 1)]
		elif allowed:
			values = Construction.turns_and_cost(_builder, data.id, rate, data.turns_to_build)
		_turn_labels[i].text = str(values[0]) if allowed else ""
		_cost_labels[i].text = str(values[1]) if allowed else ""
		_turn_labels[i].self_modulate = color
		_cost_labels[i].self_modulate = color


# --- Controls ----------------------------------------------------------------------

func _set_rate(rate: int) -> void:
	_rate = rate
	if _list.current():
		_update_rates(_list.current())


func _on_sort_toggled(on: bool) -> void:
	Settings.build_list_sorted = on
	Settings.save_settings()
	_list.show_items(_items, _builder.team, _list.current().id if _list.current() else "", on)
	_update()


func _on_description_toggled(on: bool) -> void:
	show_description = on
	%DescriptionText.visible = on


## The mouse wheel scrolls the list wherever the mouse is in the menu – and so never reaches the
## camera behind it (which would otherwise zoom the map).
func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		_list.scroll(-1)
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_list.scroll(1)
	else:
		return
	get_viewport().set_input_as_handled()


func _finish(path: bool) -> void:
	if _list.current() == null:
		_cancel()
		return
	hide()
	answered.emit({"unit": _list.current().id, "rate": _rate, "path": path})


func _cancel() -> void:
	hide()
	answered.emit({})


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		UiSounds.play("cancel")
		_cancel()
	elif event.is_action_pressed("ui_accept"):
		UiSounds.play("done")
		_finish(false)
	elif event.is_action_pressed("ui_up", true):
		_select_step(-1)
	elif event.is_action_pressed("ui_down", true):
		_select_step(1)
	else:
		return
	get_viewport().set_input_as_handled()


func _select_step(delta: int) -> void:
	_list.select(_list.selected + delta)
	_update()
