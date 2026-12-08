class_name StorageMenu
extends Control
## Storage dialog as in the original (RepairShopMenu, background DEPOTFRM): six slots with the
## loaded units, each with a large picture, hits, ammo and buttons; on the right "All …",
## "Done" and the scroll arrows. Transporters (original: "Activate" button) only show Activate –
## depot, hangar and dock get reload, repair and upgrade later.
## "Activate" closes the dialog; then you choose the cell beside it that the unit goes onto.
## Esc or Enter = Done.
##
## Positions: original pixels × 4.5 (that is the size of the graphics).

## A unit should go out – the player now chooses the cell (UnitLayer.start_unload)
signal activate_requested(carrier: UnitState, unit: UnitState)
## All out, each onto the next free cell beside it
signal activate_all_requested(carrier: UnitState)
signal closed

const SLOT_SCENE := preload("res://scenes/storage_menu/storage_slot.tscn")
const SLOT_COUNT := 6
const HANGAR_SLOTS := 4                        # hangar: two rows of two wide slots
const SCALE := 4.5
const DEPOT_FRAME := preload("res://scenes/storage_menu/img/DEPOTFRM.png")
const HANGAR_FRAME := preload("res://scenes/storage_menu/img/HANGRFRM.png")
const DOCK_BAY := preload("res://scenes/storage_menu/img/E_DOCK.png")

var _carrier: UnitState
var _match: MatchState
var _first := 0
var _per_page := SLOT_COUNT
var _slots: Array[StorageSlot] = []


func _ready() -> void:
	hide()
	for i in SLOT_COUNT:
		var slot: StorageSlot = SLOT_SCENE.instantiate()
		%Slots.add_child(slot)
		slot.action_pressed.connect(_on_slot_action)
		_slots.append(slot)
	%Done.set_meta("ui_sound", "done")
	%Help.set_meta("ui_sound", "menu")
	for button: BaseButton in [%ActivateAll, %ReloadAll, %RepairAll, %UpgradeAll]:
		button.set_meta("ui_sound", "menu")
	for button: BaseButton in [%Up, %Down]:
		button.set_meta("ui_sound", "select")
	%Done.pressed.connect(_close)
	%ActivateAll.pressed.connect(func():
		hide()
		activate_all_requested.emit(_carrier))
	%ReloadAll.pressed.connect(_service_all.bind(&"reload"))
	%RepairAll.pressed.connect(_service_all.bind(&"repair"))
	%UpgradeAll.pressed.connect(_upgrade_all)
	%Up.pressed.connect(func(): _scroll(-_per_page))
	%Down.pressed.connect(func(): _scroll(_per_page))


func open(carrier: UnitState, match_state: MatchState) -> void:
	_carrier = carrier
	_match = match_state
	_first = 0
	_lay_out(carrier.unit_id)
	_refresh()
	show()


## Arrange the slots as in the original: depot and transporter 3 × 2 (i % 3 · 155 + 17, i / 3 · 235 + 9),
## hangar 2 × 2 wide (i % 2 · 226 + 18, i / 2 · 235 + 9), dock like the depot with a harbour basin.
func _lay_out(unit_id: String) -> void:
	var hangar := unit_id == "hangar"
	%Frame.texture = HANGAR_FRAME if hangar else DEPOT_FRAME
	_per_page = HANGAR_SLOTS if hangar else SLOT_COUNT
	for i in SLOT_COUNT:
		var slot := _slots[i]
		slot.visible = i < _per_page
		if hangar:
			slot.position = Vector2((i % 2) * 226 + 18, (i / 2) * 235 + 9) * SCALE
		else:
			slot.position = Vector2((i % 3) * 155 + 17, (i / 3) * 235 + 9) * SCALE
		slot.set_layout(hangar, DOCK_BAY if unit_id == "dock" else null)


func _refresh() -> void:
	var shop := _match.workshop.is_shop(_carrier)
	var loaded := _carrier.loaded
	_first = clampi(_first, 0, maxi(0, (loaded.size() - 1) / _per_page * _per_page))
	var any := {&"reload": false, &"repair": false, &"upgrade": false}
	for i in _per_page:
		var index := _first + i
		var unit: UnitState = loaded[index] if index < loaded.size() else null
		var allowed := {}
		if unit:
			allowed[&"activate"] = not _match.logistics.unload_cells(_carrier, unit).is_empty()
			allowed[&"reload"] = _match.workshop.can_shop_reload(_carrier, unit)
			allowed[&"repair"] = _match.workshop.can_shop_repair(_carrier, unit)
			allowed[&"upgrade"] = _match.workshop.can_shop_upgrade(_carrier, unit)
		_slots[i].show_unit(unit, shop, allowed)
	for unit in loaded:
		any[&"reload"] = any[&"reload"] or _match.workshop.can_shop_reload(_carrier, unit)
		any[&"repair"] = any[&"repair"] or _match.workshop.can_shop_repair(_carrier, unit)
		any[&"upgrade"] = any[&"upgrade"] or _match.workshop.can_shop_upgrade(_carrier, unit)
	%ActivateAll.disabled = loaded.is_empty()
	for button: TextureButton in [%ReloadAll, %RepairAll, %UpgradeAll]:
		button.visible = shop
	%ReloadAll.disabled = not any[&"reload"]
	%RepairAll.disabled = not any[&"repair"]
	%UpgradeAll.disabled = not any[&"upgrade"]
	%Up.disabled = _first == 0
	%Down.disabled = _first + _per_page >= loaded.size()


func _scroll(delta: int) -> void:
	_first += delta
	_refresh()


func _on_slot_action(unit: UnitState, action: StringName) -> void:
	match action:
		&"activate":
			hide()
			activate_requested.emit(_carrier, unit)
		&"reload", &"repair":
			_service(unit, action)
			_refresh()
		&"upgrade":
			_upgrade(unit)
			_refresh()


## Reload or repair in the workshop, with the announcement as for the truck (all: without announcement).
func _service(unit: UnitState, action: StringName, quiet := false) -> bool:
	var done := _match.workshop.shop_reload(_carrier, unit) if action == &"reload" \
			else _match.workshop.shop_repair(_carrier, unit) > 0
	if done and not quiet:
		Announcer.say(&"reloaded" if action == &"reload" else &"repaired")
	return done


## "Reload all" / "Repair all": every unit as long as the raw material in the network suffices – one
## announcement for all as in the original (V_F089 or V_F211).
func _service_all(action: StringName) -> void:
	var any := false
	for unit in _carrier.loaded:
		any = _service(unit, action, true) or any
	if any:
		Announcer.say(&"reloaded_all" if action == &"reload" else &"repaired_all")
	_refresh()


## Upgrade to the current model, with the message as in the original ("… to model MK II for
## 3 raw material upgraded.").
func _upgrade(unit: UnitState) -> void:
	var cost := _match.workshop.shop_upgrade(_carrier, unit)
	if cost > 0:
		Announcer.notice(tr("MSG_UNIT_UPGRADED") % [tr(unit.data.name_key), UnitState.roman(unit.mark), cost])
	else:
		Announcer.notice(tr("MSG_NO_RAW_UPGRADE") % _match.workshop.shop_upgrade_cost(unit))


## "Upgrade all": every unit as long as the raw material in the network suffices.
func _upgrade_all() -> void:
	for unit in _carrier.loaded:
		_match.workshop.shop_upgrade(_carrier, unit)
	_refresh()


func _close() -> void:
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		UiSounds.play("done")
		_close()
