class_name UnitStatsDialog
extends Control
## Unit status as in the original (UnitStatsMenu, background STATS): top left the large picture of the
## unit, bottom left its stats panel (the same as in the build menu), on the right name and description.
## In the original on the right click – here via the ⓘ in front of the name in the info panel.
## Positions = original (640 × 480) × 4.5, entered in unit_stats_dialog.tscn.
## Esc, Enter or "Done" close; while it is open the mouse wheel does not reach the map.

func _ready() -> void:
	hide()
	%Done.pressed.connect(close)
	%Done.set_meta("ui_sound", "done")


## Open the dialog for this unit (own and foreign).
func open(unit: UnitState) -> void:
	if unit == null:
		return
	var data := unit.data
	%NameText.text = unit.display_name()
	%DescriptionText.text = tr(data.description_key) if data.description_key != "" else ""
	_set_picture(data)
	%Stats.show_unit(data)
	show()
	%Done.grab_focus()


func close() -> void:
	hide()


## Large picture: always the portrait (P_…), not the info panel animation.
func _set_picture(data: UnitData) -> void:
	var path := data.portrait_path()
	%Picture.texture = load(path) if path != "" and ResourceLoader.exists(path) else null


## Swallow the mouse wheel – otherwise the map behind zooms.
func _input(event: InputEvent) -> void:
	if visible and event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
		UiSounds.play("done")
		close()
		get_viewport().set_input_as_handled()
