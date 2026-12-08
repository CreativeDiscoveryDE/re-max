class_name UpgradeMenu
extends Control
## Upgrade menu as in the original (UpgradeMenu, background UPGRADE), opened with "Upgrade" at the
## gold refinery:
##   right    all units the team can build, filtered with the five buttons below
##            (land, air, sea, buildings – "combat" shows only armed ones)
##   left     large picture or description, below it the stats panel with the bought values
##   middle   per buyable value ◀ ▶ and the price of the next step in gold; beside it the
##            credit as a number and bar
## Buying only happens with "Done" (for all types at once), "Cancel" discards everything.
## Enter = Done, Esc = Cancel.
##
## Positions: original pixels × 4.5 (that is the size of the graphics).

signal closed

const SCALE := 4.5
const ROW_HEIGHT := 19 * SCALE
const LEFT_IMG := ["res://scenes/upgrade_menu/img/UPGLFT_U.png", "res://scenes/upgrade_menu/img/UPGLFT_D.png",
		"res://scenes/upgrade_menu/img/UPGLFT_X.png"]
const RIGHT_IMG := ["res://scenes/upgrade_menu/img/UPGRGT_U.png", "res://scenes/upgrade_menu/img/UPGRGT_D.png",
		"res://scenes/upgrade_menu/img/UPGRGT_X.png"]
const GOLD_ICON := preload("res://scenes/build_menu/img/I_GOLD.png")
const COST_FONT := preload("res://assets/fonts/RobotoSlab-VariableFont_wght.ttf")

var _match: MatchState
var _team := 0
var _credits := 0                          # credit with everything already bought here
var _start_credits := 0                    # when opening (bar: full = this much)
var _purchases := {}                       # unit_id -> {field: plus}
var _unit_id := ""

@onready var _list: UnitList = %List
@onready var _filters: Array[TextureButton] = [%Ground, %Air, %Sea, %Building, %Combat]


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	%Description.set_meta("ui_sound", "select")
	for button: BaseButton in [%Up, %Down]:
		button.set_meta("ui_sound", "select")
	for button: TextureButton in _filters:
		button.set_meta("ui_sound", "select")
		button.toggled.connect(func(_on: bool): _fill_list())
	%Done.pressed.connect(_finish)
	%Cancel.pressed.connect(_close)
	%Description.toggled.connect(func(on: bool): _show_unit())
	%Up.pressed.connect(_list.scroll.bind(-1))
	%Down.pressed.connect(_list.scroll.bind(1))
	_list.up_button = %Up
	_list.down_button = %Down
	_list.chosen.connect(func(_i: int):
		_unit_id = _list.current().id if _list.current() else ""
		_show_unit())


func open(team: int, match_state: MatchState) -> void:
	_match = match_state
	_team = team
	_credits = match_state.teams[team].credits
	_start_credits = _credits
	_purchases.clear()
	_unit_id = ""
	_fill_list()
	show()


## All types the team can build (original IsBuildable), by the filters; land, sea, air,
## then buildings (original IsBetterUnit).
func _fill_list() -> void:
	var items: Array[UnitData] = []
	var combat: bool = %Combat.button_pressed
	for group: Array in [[%Ground, "land"], [%Sea, "sea"], [%Air, "air"], [%Building, "building"]]:
		if not (group[0] as TextureButton).button_pressed:
			continue
		for id: String in UnitDatabase.get_ids():
			var data := UnitDatabase.get_unit(id)
			if data.built_by == "" or not ResourceLoader.exists(data.sprite_path()) or Upgrades.available(id).is_empty():
				continue
			var kind := data.target_class() if data.is_mobile() else "building"
			if kind != group[1] or (combat and data.weapon == null):
				continue
			items.append(_match.teams[_team].get_stats(id))
	var ids := items.map(func(d: UnitData) -> String: return d.id)
	_list.set_items(items, _team, maxi(0, ids.find(_unit_id)))
	_unit_id = _list.current().id if _list.current() else ""
	_show_unit()


## Picture or description, values (with everything already bought) and the buy buttons of the chosen type.
func _show_unit() -> void:
	for child in %Controls.get_children():
		child.queue_free()
	%Credits.text = str(_credits)
	_update_bar()
	if _unit_id == "":
		%Picture.show_unit(null)
		%DescriptionText.text = ""
		%Stats.clear()
		return
	var base := UnitDatabase.get_unit(_unit_id)
	var preview := Upgrades.with_deltas(_match.teams[_team].get_stats(_unit_id), _purchases.get(_unit_id, {}))
	%Picture.show_unit(base)
	%DescriptionText.visible = %Description.button_pressed
	%DescriptionText.text = tr(base.description_key) if base.description_key != "" else ""
	%Stats.show_unit(preview)
	for entry: Array in Upgrades.available(_unit_id):
		var row: int = %Stats.row_of(entry[1])
		if row >= 0:
			_add_control(entry, row, preview)


## ◀ ▶ and price for a value in its row of the stats panel.
func _add_control(entry: Array, row: int, preview: UnitData) -> void:
	var base_value := Upgrades.value(_match.teams[_team].base_stats(_unit_id), entry[0])
	var current := Upgrades.value(preview, entry[0]) - _match.workshop.research_share(_team, entry[0], base_value)
	var step := Upgrades.step(base_value)
	var bought: int = _purchases.get(_unit_id, {}).get(entry[0], 0)
	var cost := Upgrades.cost(entry, current, base_value)
	var top := row * ROW_HEIGHT + (ROW_HEIGHT - 72) / 2
	var left := _arrow(LEFT_IMG, Vector2(0, top))
	left.disabled = bought < step                  # only back what was bought here
	left.pressed.connect(_change.bind(entry, -step))
	var right := _arrow(RIGHT_IMG, Vector2(18 * SCALE, top))
	right.disabled = cost > _credits or cost >= Upgrades.COST_LIMIT
	right.pressed.connect(_change.bind(entry, step))
	if cost > 0 and cost < Upgrades.COST_LIMIT:    # price with gold icon (original DrawUnitStats)
		var price := Label.new()
		price.text = str(cost)
		price.position = Vector2(38 * SCALE, top)
		price.size = Vector2(22 * SCALE, 72)
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		price.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		price.add_theme_font_override("font", COST_FONT)
		price.add_theme_font_size_override("font_size", 36)
		price.add_theme_color_override("font_color", Color(1, 0.85, 0.2))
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


## Buy one step (+) or give it back (−); the price is always that of the step between the
## both values.
func _change(entry: Array, delta: int) -> void:
	var stats := Upgrades.with_deltas(_match.teams[_team].get_stats(_unit_id), _purchases.get(_unit_id, {}))
	var base_value := Upgrades.value(_match.teams[_team].base_stats(_unit_id), entry[0])
	var current := Upgrades.value(stats, entry[0]) - _match.workshop.research_share(_team, entry[0], base_value)
	var deltas: Dictionary = _purchases.get_or_add(_unit_id, {})
	if delta > 0:
		_credits -= Upgrades.cost(entry, current, base_value)
	else:
		_credits += Upgrades.cost(entry, current + delta, base_value)
	deltas[entry[0]] = deltas.get(entry[0], 0) + delta
	_show_unit()


## credit bars (original VERTGOLD): full = credit when opening.
func _update_bar() -> void:
	var full: float = %GoldBar.size.y
	var height := full * _credits / _start_credits if _start_credits > 0 else 0.0
	%GoldBar.get_node("Fill").offset_top = -height


func _finish() -> void:
	var purchases := {}
	for unit_id: String in _purchases:
		var deltas: Dictionary = _purchases[unit_id]
		if deltas.values().any(func(v: int) -> bool: return v > 0):
			purchases[unit_id] = deltas
	if not purchases.is_empty():
		_match.workshop.buy_upgrades(_team, purchases)
	_close()


func _close() -> void:
	hide()
	closed.emit()


## The mouse wheel scrolls the list – and so never reaches the camera.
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


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UiSounds.play("cancel")
		_close()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		UiSounds.play("done")
		_finish()
