class_name PurchaseMenu
extends Control
## Purchase menu before a custom game as in the original (CargoMenu, background CARGOPIC) – built like
## the upgrade menu (in the original the same base):
##   right    "Available": in buy mode the 15 buyable land vehicles with price (3 × build time), in
##            upgrade mode all types with the filters below; "Buy" puts the vehicle into the list
##   middle   "Purchased": free equipment (constructor 40, engineer 20, surveyor; Axis Inc. more) and purchases;
##            "Del" returns a purchase. Beside it the cargo of the chosen vehicle: number, bar,
##            arrows – 1 credit per 5 raw material (fuel); the free cargo cannot be sold
##   left     picture or description and stats panel with ◀ ▶ and price per upgrade, credit bar
## At the bottom right you switch between "Buy" (units) and "Upgrades".
## "Done" remembers everything in the PlayerSetup (the landing sets it up), Esc = Cancel (back).
##
## Positions: original pixels × 4.5 (in the .tscn).

signal done
signal canceled

const SCALE := 4.5
const ROW_HEIGHT := 19 * SCALE
const LEFT_IMG := ["res://scenes/upgrade_menu/img/UPGLFT_U.png", "res://scenes/upgrade_menu/img/UPGLFT_D.png",
		"res://scenes/upgrade_menu/img/UPGLFT_X.png"]
const RIGHT_IMG := ["res://scenes/upgrade_menu/img/UPGRGT_U.png", "res://scenes/upgrade_menu/img/UPGRGT_D.png",
		"res://scenes/upgrade_menu/img/UPGRGT_X.png"]
const GOLD_ICON := preload("res://scenes/build_menu/img/I_GOLD.png")
const COST_FONT := preload("res://assets/fonts/RobotoSlab-VariableFont_wght.ttf")
## Bar per cargo kind (original VERTRAW, VERTFUEL, VERTGOLD)
const CARGO_BARS := {"raw": "res://scenes/purchase_menu/img/VERTRAW.png", "fuel": "res://scenes/purchase_menu/img/VERTFUEL.png",
		"gold": "res://scenes/upgrade_menu/img/VERTGOLD.png"}
## Cargo in the list text (original CargoSelector)
const CARGO_TEXT := {"raw": "PURCHASE_CARGO_RAW", "fuel": "PURCHASE_CARGO_FUEL", "gold": "PURCHASE_CARGO_GOLD"}
const COST_COLOR := Color(1, 0.85, 0.2)
const TOO_EXPENSIVE := Color(0.9, 0.2, 0.15)
## Switch: chosen side golden, the other dark orange (original Fonts_GoldColor/DarkOrage)
const MODE_ON := Color(1, 0.85, 0.2)
const MODE_OFF := Color(0.75, 0.4, 0.1)

var _player: PlayerSetup
var _team_units: TeamUnits                 # team values before the game (without bonuses)
var _credits := 0
var _start_credits := 0
var _upgrades := {}                        # unit_id -> {field: plus}
var _units: Array[String] = []             # Purchased: free equipment first, then purchases
var _free_count := 0                       # this many entries at the front are free equipment
var _cargo: Array[int] = []
var _unit_id := ""                         # type whose picture and values are shown right now

@onready var _list: UnitList = %List
@onready var _purchased: UnitList = %Purchased
@onready var _filters: Array[TextureButton] = [%Ground, %Air, %Sea, %Building, %Combat]


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	for button: BaseButton in [%Description, %Up, %Down, %PurchasedUp, %PurchasedDown, %CargoUp, %CargoDown, %Mode,
			%Buy, %Delete]:
		button.set_meta("ui_sound", "select")       # original KCARG0
	UiSounds.attach(self, "menu")
	for button: TextureButton in _filters:
		button.toggled.connect(func(_on: bool): _fill_list())
	%Done.pressed.connect(_finish)
	%Cancel.pressed.connect(_cancel)
	%Description.toggled.connect(func(_on: bool): _show_unit())
	%Up.pressed.connect(_list.scroll.bind(-1))
	%Down.pressed.connect(_list.scroll.bind(1))
	%PurchasedUp.pressed.connect(_purchased.scroll.bind(-1))
	%PurchasedDown.pressed.connect(_purchased.scroll.bind(1))
	%Mode.toggled.connect(func(_on: bool): _fill_list())
	%Buy.pressed.connect(_buy)
	%Delete.pressed.connect(_delete)
	%CargoUp.pressed.connect(_change_cargo.bind(StartRules.CARGO_STEP))
	%CargoDown.pressed.connect(_change_cargo.bind(-StartRules.CARGO_STEP))
	%CargoBar.gui_input.connect(_on_cargo_bar_input)
	_list.up_button = %Up
	_list.down_button = %Down
	_list.turns_value = func(data: UnitData) -> int: return StartRules.price(data)
	_list.turns_color = func(data: UnitData) -> Color:
		return COST_COLOR if StartRules.price(data) <= _credits else TOO_EXPENSIVE
	_list.chosen.connect(func(_i: int): _show_current(_list))
	_list.activated.connect(func(_i: int):
		if not %Mode.button_pressed:
			_buy())
	_purchased.up_button = %PurchasedUp
	_purchased.down_button = %PurchasedDown
	_purchased.name_text = _purchased_text
	_purchased.chosen.connect(func(_i: int): _show_current(_purchased))


## Purchase for this team (one human): opened again, the last purchase is still there.
func open(team: int) -> void:
	_player = Game.config.players[team]
	_team_units = TeamUnits.new(team)
	_team_units.set_clan(_player.clan)
	_start_credits = Game.config.starting_credit
	var free := StartRules.loadout(_team_units, _start_credits)
	_free_count = free.size()
	if _player.purchased_units.is_empty():
		_units.clear()
		_cargo.clear()
		for entry: Array in free:
			_units.append(entry[0])
			_cargo.append(entry[1])
		_upgrades = {}
		_credits = _start_credits
	else:
		_units = _player.purchased_units.duplicate()
		_cargo = _player.purchased_cargo.duplicate()
		_upgrades = _player.upgrades.duplicate(true)
		_credits = _player.credits
	_fill_purchased(0)
	_fill_list()
	_show_current(_purchased)
	show()


func _stats(unit_id: String) -> UnitData:
	return Upgrades.with_deltas(_team_units.get_stats(unit_id), _upgrades.get(unit_id, {}))


## Available: in buy mode the buyable vehicles, in upgrade mode all types by the filters
## (as in the upgrade menu). The filters only apply to upgrades (original: locked in buy mode).
func _fill_list() -> void:
	var upgrades: bool = %Mode.button_pressed
	%BuyUnitsLabel.self_modulate = MODE_OFF if upgrades else MODE_ON
	%UpgradesLabel.self_modulate = MODE_ON if upgrades else MODE_OFF
	for button in _filters:
		button.disabled = not upgrades
	_list.show_turns = not upgrades
	%CostListHeader.visible = not upgrades
	var items: Array[UnitData] = []
	if upgrades:
		var combat: bool = %Combat.button_pressed
		for group: Array in [[%Ground, "land"], [%Sea, "sea"], [%Air, "air"], [%Building, "building"]]:
			if not (group[0] as TextureButton).button_pressed:
				continue
			for id: String in UnitDatabase.get_ids():
				var data := UnitDatabase.get_unit(id)
				if data.built_by == "" or not ResourceLoader.exists(data.sprite_path()) or Upgrades.available(id).is_empty():
					continue
				var kind := data.target_class() if data.is_mobile() else "building"
				if kind == group[1] and not (combat and data.weapon == null):
					items.append(_stats(id))
	else:
		for id in StartRules.PURCHASABLE:
			if UnitDatabase.has_unit(id) and ResourceLoader.exists(UnitDatabase.get_unit(id).sprite_path()):
				items.append(_stats(id))
	var ids := items.map(func(d: UnitData) -> String: return d.id)
	_list.set_items(items, _player.team, maxi(0, ids.find(_unit_id)))
	_update_buttons()


func _fill_purchased(select: int) -> void:
	var items: Array[UnitData] = []
	for id in _units:
		items.append(_stats(id))
	_purchased.set_items(items, _player.team, select)


## "Constructor 2" and the cargo below it (original CargoSelector::Draw).
func _purchased_text(index: int, data: UnitData) -> String:
	var number := 1
	for i in index:
		if _units[i] == data.id:
			number += 1
	var text := "%s %d" % [tr(data.name_key), number]
	if data.storage > 0:
		var cargo := _cargo[index]
		if cargo <= 0:
			text += "\n" + tr("PURCHASE_EMPTY")
		elif cargo >= data.storage:
			text += "\n" + tr("PURCHASE_FULL")
		else:
			text += "\n" + tr(CARGO_TEXT.get(data.cargo_type, "PURCHASE_CARGO_RAW")) % cargo
	return text


func _show_current(list: UnitList) -> void:
	_unit_id = list.current().id if list.current() else ""
	_show_unit()


## Picture or description, values (with everything already bought) and the upgrade buttons of the chosen type.
func _show_unit() -> void:
	for child in %Controls.get_children():
		child.queue_free()
	%Credits.text = str(_credits)
	_update_bar()
	_update_cargo()
	_update_buttons()
	_list.refresh()
	_purchased.refresh()
	if _unit_id == "":
		%Picture.show_unit(null)
		%DescriptionText.text = ""
		%Stats.clear()
		return
	var base := UnitDatabase.get_unit(_unit_id)
	var preview := _stats(_unit_id)
	%Picture.show_unit(base)
	%DescriptionText.visible = %Description.button_pressed
	%DescriptionText.text = tr(base.description_key) if base.description_key != "" else ""
	%Stats.show_unit(preview)
	for entry: Array in Upgrades.available(_unit_id):
		var row: int = %Stats.row_of(entry[1])
		if row >= 0:
			_add_control(entry, row, preview)


## ◀ ▶ and price for a value in its row of the stats panel (as in the upgrade menu; before the game
## there is no research yet).
func _add_control(entry: Array, row: int, preview: UnitData) -> void:
	var base_value := Upgrades.value(_team_units.base_stats(_unit_id), entry[0])
	var current := Upgrades.value(preview, entry[0])
	var step := Upgrades.step(base_value)
	var bought: int = _upgrades.get(_unit_id, {}).get(entry[0], 0)
	var cost := Upgrades.cost(entry, current, base_value)
	var top := row * ROW_HEIGHT + (ROW_HEIGHT - 72) / 2
	var left := _arrow(LEFT_IMG, Vector2(0, top))
	left.disabled = bought < step
	left.pressed.connect(_change_upgrade.bind(entry, -step))
	var right := _arrow(RIGHT_IMG, Vector2(18 * SCALE, top))
	right.disabled = cost > _credits or cost >= Upgrades.COST_LIMIT
	right.pressed.connect(_change_upgrade.bind(entry, step))
	if cost > 0 and cost < Upgrades.COST_LIMIT:
		var price := Label.new()
		price.text = str(cost)
		price.position = Vector2(38 * SCALE, top)
		price.size = Vector2(22 * SCALE, 72)
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		price.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		price.add_theme_font_override("font", COST_FONT)
		price.add_theme_font_size_override("font_size", 36)
		price.add_theme_color_override("font_color", COST_COLOR)
		price.add_theme_constant_override("outline_size", 6)
		price.add_theme_color_override("font_outline_color", Color.BLACK)
		%Controls.add_child(price)
		var icon := TextureRect.new()
		icon.texture = GOLD_ICON
		icon.position = Vector2(61 * SCALE, top + (72 - GOLD_ICON.get_height()) / 2.0)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		%Controls.add_child(icon)


func _arrow(images: Array, at: Vector2) -> TextureButton:
	var button := TextureButton.new()
	button.texture_normal = load(images[0])
	button.texture_pressed = load(images[1])
	button.texture_disabled = load(images[2])
	button.position = at
	button.pressed.connect(UiSounds.play.bind("select"))   # original KCARG0
	%Controls.add_child(button)
	return button


func _change_upgrade(entry: Array, delta: int) -> void:
	var base_value := Upgrades.value(_team_units.base_stats(_unit_id), entry[0])
	var current := Upgrades.value(_stats(_unit_id), entry[0])
	var deltas: Dictionary = _upgrades.get_or_add(_unit_id, {})
	if delta > 0:
		_credits -= Upgrades.cost(entry, current, base_value)
	else:
		_credits += Upgrades.cost(entry, current + delta, base_value)
	deltas[entry[0]] = deltas.get(entry[0], 0) + delta
	_refresh_items()


## Refresh the values in both lists (upgrades change them), the selection stays.
func _refresh_items() -> void:
	var selected := _purchased.selected
	var first := _purchased.first
	_fill_purchased(selected)
	_purchased.first = first
	var list_first := _list.first
	_fill_list()
	_list.first = list_first
	_show_unit()


## Original BuyUnit: vehicle to the end of "Purchased", empty.
func _buy() -> void:
	var data := _list.current()
	if %Mode.button_pressed or data == null or StartRules.price(data) > _credits:
		return
	_credits -= StartRules.price(data)
	_units.append(data.id)
	_cargo.append(0)
	_fill_purchased(_units.size() - 1)
	_show_unit()


## Original DeleteUnit: only purchases, with price and cargo back.
@warning_ignore("integer_division")
func _delete() -> void:
	var index := _purchased.selected
	if index < _free_count or index >= _units.size():
		return
	_credits += StartRules.price(_stats(_units[index])) + _cargo[index] / StartRules.CARGO_STEP
	_units.remove_at(index)
	_cargo.remove_at(index)
	_fill_purchased(index - 1)
	_show_current(_purchased)


## Cargo of the chosen vehicle: at most its storage (gold truck: nothing), not below the free cargo.
func _cargo_limits(index: int) -> Vector2i:
	var data := _stats(_units[index])
	var free: int = StartRules.LOADOUT[index][1] if index < StartRules.LOADOUT.size() else 0
	var top := 0 if data.cargo_type == "gold" else data.storage - data.storage % StartRules.CARGO_STEP
	return Vector2i(free, maxi(free, top))


@warning_ignore("integer_division")
func _set_cargo(index: int, value: int) -> void:
	var limits := _cargo_limits(index)
	value = clampi(value, limits.x, limits.y)
	var steps := (value - _cargo[index]) / StartRules.CARGO_STEP
	steps = mini(steps, _credits)                  # 1 credit per 5
	_cargo[index] += steps * StartRules.CARGO_STEP
	_credits -= steps
	_purchased.refresh()
	_show_unit()


func _change_cargo(delta: int) -> void:
	var index := _purchased.selected
	if index < _units.size():
		_set_cargo(index, _cargo[index] + delta)


## Click into the bar: cargo up to there (original LimitedScrollbar).
func _on_cargo_bar_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var index := _purchased.selected
	if index >= _units.size():
		return
	var storage := _stats(_units[index]).storage
	var fraction: float = 1.0 - event.position.y / (%CargoBar as Control).size.y
	var value := roundi(fraction * storage / StartRules.CARGO_STEP) * StartRules.CARGO_STEP
	UiSounds.play("select")
	_set_cargo(index, value)


func _update_cargo() -> void:
	var index := _purchased.selected
	if index >= _units.size():
		%Cargo.text = ""
		%Fill.offset_top = 0
		return
	var data := _stats(_units[index])
	%Cargo.text = str(_cargo[index])
	%Fill.texture = load(CARGO_BARS.get(data.cargo_type, CARGO_BARS.raw))
	var full: float = %CargoBar.size.y
	%Fill.offset_top = -full * _cargo[index] / data.storage if data.storage > 0 else 0.0
	var limits := _cargo_limits(index)
	%CargoUp.disabled = _cargo[index] + StartRules.CARGO_STEP > limits.y or _credits < 1
	%CargoDown.disabled = _cargo[index] - StartRules.CARGO_STEP < limits.x


func _update_buttons() -> void:
	var data := _list.current()
	%Buy.disabled = %Mode.button_pressed or data == null or StartRules.price(data) > _credits
	%Delete.disabled = _purchased.selected < _free_count or _purchased.selected >= _units.size()


## Credit bar (original VERTGOLD): full = start credit.
func _update_bar() -> void:
	var full: float = %GoldBar.size.y
	var height := full * _credits / _start_credits if _start_credits > 0 else 0.0
	%GoldBar.get_node("Fill").offset_top = -height


func _finish() -> void:
	_player.purchased_units = _units.duplicate()
	_player.purchased_cargo = _cargo.duplicate()
	var upgrades := {}
	for unit_id: String in _upgrades:
		var deltas: Dictionary = _upgrades[unit_id]
		if deltas.values().any(func(v: int) -> bool: return v > 0):
			upgrades[unit_id] = deltas
	_player.upgrades = upgrades
	_player.credits = _credits
	hide()
	done.emit()


func _cancel() -> void:
	hide()
	canceled.emit()


## The mouse wheel scrolls the list under the mouse.
func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventMouseButton or not event.pressed:
		return
	var delta := -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else 0
	if delta == 0:
		return
	var list := _purchased if _purchased.get_global_rect().has_point(event.position) else _list
	list.scroll(delta)
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UiSounds.play("cancel")
		_cancel()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		UiSounds.play("done")
		_finish()
