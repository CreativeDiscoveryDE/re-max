class_name FactoryMenu
extends Control
## Factory menu as in the original (FactoryBuildMenu, background FACBUILD):
##   right    what the factory can build (icon, name, turns); "Build" or double click puts the
##            entry after the chosen one into the build list
##   middle   the build list; "Del" or double click removes the chosen entry, the arrows
##            move it one place up or down (original: they only scroll – here scrolling is
##            done with the mouse wheel), "Repeat" appends every finished unit again at the end
##   left     large picture or description and stats panel of the unit clicked last
##   bottom   build speed ×1 / ×2 / ×4 with turns and raw material, Cancel, ?, Done
## Done takes over list, speed and repeat – an empty list means: stop building.
## Enter = Done, Esc = Cancel.
##
##   var choice := await factory_menu.ask(factory, team_units)   # {} = cancelled, else {"queue", "rate", "repeat"}
##
## Positions: original pixels × 4.5 (that is the size of the graphics).

signal answered(choice: Dictionary)

const NORMAL_COLOR := Color(0.91, 0.86, 0.75)
const CHOSEN_COLOR := Color(0.3, 0.95, 0.3)      # chosen speed (original: green)

var _factory: UnitState
var _rate := 1
var _active: UnitList                      # list whose entry is shown on the left
var _items: Array[UnitData] = []           # what the factory can build, in original order

@onready var _list: UnitList = %List
@onready var _queue: UnitList = %Queue
@onready var _rate_buttons: Array[TextureButton] = [%RateX1, %RateX2, %RateX4]
@onready var _turn_labels: Array[Label] = [%TurnsX1, %TurnsX2, %TurnsX4]
@onready var _cost_labels: Array[Label] = [%CostX1, %CostX2, %CostX4]


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")             # original: NDONE0 / NCANC0 / NHELP0
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	%Description.set_meta("ui_sound", "select")    # KCARG0
	%Repeat.set_meta("ui_sound", "select")         # KCARG0
	%Sort.set_meta("ui_sound", "select")
	%Build.set_meta("ui_sound", "menu")            # MBUTT0
	%Delete.set_meta("ui_sound", "menu")
	for button: BaseButton in [%Up, %Down, %QueueUp, %QueueDown]:
		button.set_meta("ui_sound", "select")
	%Done.pressed.connect(_finish)
	%Cancel.pressed.connect(_cancel)
	%Description.toggled.connect(_on_description_toggled)
	%Sort.toggled.connect(_on_sort_toggled)
	%Build.pressed.connect(_add)
	%Delete.pressed.connect(_remove)
	%Up.pressed.connect(_list.scroll.bind(-1))
	%Down.pressed.connect(_list.scroll.bind(1))
	%QueueUp.pressed.connect(_move.bind(-1))
	%QueueDown.pressed.connect(_move.bind(1))
	var group := ButtonGroup.new()
	for i in _rate_buttons.size():
		var button := _rate_buttons[i]
		button.button_group = group
		button.set_meta("ui_sound", "menu")        # MBUTT0
		button.pressed.connect(_set_rate.bind(Construction.RATES[i]))
	_list.up_button = %Up
	_list.down_button = %Down
	_list.chosen.connect(func(_i: int): _pick(_list))
	_queue.chosen.connect(func(_i: int): _pick(_queue))
	_list.activated.connect(func(_i: int): _add())
	_queue.activated.connect(func(_i: int): _remove())


## Open the menu for this factory and wait for the choice.
func ask(factory: UnitState, team_units: TeamUnits) -> Dictionary:
	_factory = factory
	_items = Construction.buildable(factory.unit_id, team_units)   # with upgrades and research
	%Sort.set_pressed_no_signal(Settings.build_list_sorted)
	_list.show_items(_items, factory.team, factory.build_unit, Settings.build_list_sorted)
	var queue: Array[UnitData] = []
	for id in factory.build_queue:
		queue.append(team_units.get_stats(id))
	_queue.set_items(queue, factory.team)
	_rate = factory.build_rate
	%Repeat.set_pressed_no_signal(factory.build_repeat)
	%Description.set_pressed_no_signal(BuildMenu.show_description)
	_active = _queue if not queue.is_empty() else _list   # original: picture of the first entry of the build list
	_update()
	show()
	%Done.grab_focus()
	return await answered


# --- Display -----------------------------------------------------------------------

func _update() -> void:
	_list.refresh()
	_queue.refresh()
	%QueueUp.disabled = _queue.items.is_empty() or _queue.selected == 0
	%QueueDown.disabled = _queue.selected >= _queue.items.size() - 1
	var data := _active.current()
	if data == null:
		return
	%Picture.show_unit(data)
	%DescriptionText.text = tr(data.description_key) if data.description_key != "" else ""
	%DescriptionText.visible = BuildMenu.show_description
	%Stats.show_unit(data)
	_update_rates(data)


## Build turns of a unit: for the one currently being built only what is left
## (original FactoryBuildMenu::GetTurnsToBuild).
func _turns(data: UnitData) -> int:
	if data.id == _factory.build_unit and _factory.order == UnitState.Order.BUILDING:
		return _factory.build_time
	return data.turns_to_build


## Speed buttons: turns and raw material per speed. Factories take the raw material from the network – locked
## is only a speed higher than the build turns left. The chosen speed is shown green.
func _update_rates(data: UnitData) -> void:
	var turns := _turns(data)
	var max_rate := Construction.max_rate(_factory.unit_id, turns, 32767)
	_rate = mini(_rate, max_rate)
	for i in Construction.RATES.size():
		var rate: int = Construction.RATES[i]
		var allowed := rate <= max_rate
		_rate_buttons[i].disabled = not allowed
		_rate_buttons[i].modulate = Color.WHITE if allowed else Color(0.55, 0.55, 0.55)
		_rate_buttons[i].set_pressed_no_signal(rate == _rate)
		var values := Construction.turns_and_cost(_factory, data.id, rate, turns)
		if _factory.unit_id == Construction.LAUNCH_PAD:   # cost = raw material + fuel + gold together
			values[1] += values[0] * (Economy.ROCKET_FUEL + Economy.ROCKET_GOLD)
		var color := CHOSEN_COLOR if rate == _rate else NORMAL_COLOR
		_turn_labels[i].text = str(values[0]) if allowed else ""
		_cost_labels[i].text = str(values[1]) if allowed else ""
		_turn_labels[i].self_modulate = color
		_cost_labels[i].self_modulate = color


# --- Controls ----------------------------------------------------------------------

func _pick(list: UnitList) -> void:
	_active = list
	_update()


func _set_rate(rate: int) -> void:
	_rate = rate
	if _active.current():
		_update_rates(_active.current())


func _on_sort_toggled(on: bool) -> void:
	Settings.build_list_sorted = on
	Settings.save_settings()
	_list.show_items(_items, _factory.team, _list.current().id if _list.current() else "", on)
	_update()


func _on_description_toggled(on: bool) -> void:
	BuildMenu.show_description = on
	%DescriptionText.visible = on


## Put the chosen unit of the right list into the build list after the chosen entry
## (original AddSelection).
func _add() -> void:
	var data := _list.current()
	if data == null:
		return
	var at := _queue.selected + 1 if not _queue.items.is_empty() else 0
	_queue.items.insert(at, data)
	_queue.select(at)
	_update()


## Remove the chosen entry from the build list (original RemoveSelection).
func _remove() -> void:
	if _queue.items.is_empty():
		return
	_queue.items.remove_at(_queue.selected)
	_queue.select(_queue.selected)
	if _queue.items.is_empty():
		_active = _list
	_update()


## Move the chosen entry of the build list one place up (-1) or down (+1). If another unit comes
## to the front, the factory starts over with it – like Del and inserting again.
func _move(delta: int) -> void:
	var at := _queue.selected + delta
	if _queue.items.is_empty() or at < 0 or at >= _queue.items.size():
		return
	var data: UnitData = _queue.items.pop_at(_queue.selected)
	_queue.items.insert(at, data)
	_queue.select(at)
	_active = _queue
	_update()


func _finish() -> void:
	hide()
	var queue: Array[String] = []
	for data in _queue.items:
		queue.append(data.id)
	answered.emit({"queue": queue, "rate": _rate, "repeat": %Repeat.button_pressed})


func _cancel() -> void:
	hide()
	answered.emit({})


## The mouse wheel scrolls the list under the mouse (else the right one) – and so never reaches the camera.
func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventMouseButton or not event.pressed:
		return
	var list := _queue if _queue.get_global_rect().has_point(event.global_position) else _list
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		list.scroll(-1)
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		list.scroll(1)
	else:
		return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		UiSounds.play("cancel")
		_cancel()
	elif event.is_action_pressed("ui_accept"):
		UiSounds.play("done")
		_finish()
	elif event.is_action_pressed("ui_up", true):
		_select_step(-1)
	elif event.is_action_pressed("ui_down", true):
		_select_step(1)
	else:
		return
	get_viewport().set_input_as_handled()


func _select_step(delta: int) -> void:
	_active.select(_active.selected + delta)
	_update()
