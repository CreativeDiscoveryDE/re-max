class_name GameHUD
extends CanvasLayer
## Game interface. Stays fixed on the screen, the map lies behind it.

const SLIDE_TIME := 0.5
const SLIDE_STAGGER := 0.15            # the bottom comes a little later than the top – does not look like one block
const TOP_HIDDEN := 300.0              # this far the bar slides out at the top
const BOTTOM_HIDDEN := 900.0           # this far the displays slide out at the bottom (the minimap is tall)
const PAUSE_FADE := 1.2                # seconds per fade in or out of "PAUSE"

## Emitted when the map area changes (e.g. window size).
signal map_area_changed(rect: Rect2)
## Player pressed "End turn"
signal end_turn_requested
## Alt+P (the HUD also runs during the pause, the game world does not)
signal pause_key_pressed

var _pause_tween: Tween


func _ready() -> void:
	%MapArea.resized.connect(func(): map_area_changed.emit(get_map_rect()))
	$Topbar.end_turn_pressed.connect(end_turn_requested.emit)
	# click sounds as in the original: bar and menus MENUOP, map options IHITS0 …
	# (single buttons have their own metadata "ui_sound", see UiSounds)
	UiSounds.attach($Topbar, "menu")
	UiSounds.attach(get_minimap(), "option")
	UiSounds.attach(%GameMenu, "menu")
	UiSounds.attach(%SaveLoadDialog, "menu")
	UiSounds.attach(%BuildMenu, "menu")
	UiSounds.attach(%FactoryMenu, "menu")
	UiSounds.attach(%StorageMenu, "menu")
	UiSounds.attach(%UpgradeMenu, "menu")
	UiSounds.attach(%ResearchMenu, "menu")
	UiSounds.attach(%TransferDialog, "menu")
	UiSounds.attach(%SelfDestructDialog, "menu")
	UiSounds.attach(%ConfirmDialog, "menu")
	UiSounds.attach(%TimerDialog, "menu")
	UiSounds.attach(%Console, "menu")
	UiSounds.attach(%UnitStatsDialog, "menu")
	UiSounds.attach(%AllocateMenu, "menu")
	UiSounds.attach(get_unit_info(), "menu")             # ⓘ in the info panel
	get_unit_info().info_requested.connect(%UnitStatsDialog.open)
	_no_focus($Topbar)                                   # Enter and space belong to the game, not to the
	_no_focus($HudBottom)                                # button clicked last


func _no_focus(node: Node) -> void:
	if node is BaseButton:
		node.focus_mode = Control.FOCUS_NONE
	for child in node.get_children():
		_no_focus(child)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.alt_pressed \
			and event.physical_keycode == KEY_P:
		pause_key_pressed.emit()
		get_viewport().set_input_as_handled()


## Is a dialog over the game? Then the game keys (Enter, digits …) do not apply.
func is_dialog_open() -> bool:
	for dialog: Control in [%GameMenu, %SaveLoadDialog, %BuildMenu, %FactoryMenu, %StorageMenu, %UpgradeMenu,
			%ResearchMenu, %TransferDialog, %SelfDestructDialog, %ConfirmDialog, %TimerDialog, %UnitStatsDialog,
			%AllocateMenu]:
		if dialog.visible:
			return true
	return false


## Pause button: map grey, "PAUSE" slowly fades in and out (the HUD also runs during the pause).
func show_paused(on: bool) -> void:
	if %PauseVeil.visible == on:
		return
	%PauseVeil.visible = on
	if _pause_tween:
		_pause_tween.kill()
		_pause_tween = null
	if on:
		%PauseLabel.modulate.a = 0.0
		_pause_tween = create_tween().set_loops()
		_pause_tween.tween_property(%PauseLabel, "modulate:a", 1.0, PAUSE_FADE).set_trans(Tween.TRANS_SINE)
		_pause_tween.tween_property(%PauseLabel, "modulate:a", 0.15, PAUSE_FADE).set_trans(Tween.TRANS_SINE)


## Large hint at the top centre (e.g. "Choose landing site"), "" = gone.
func show_center_hint(text: String) -> void:
	%CenterHint.text = text
	%CenterHint.visible = text != ""


## Choosing the landing site: only the frame stays. Bar, displays at the bottom and console are gone,
## so that nobody clicks around in menus beforehand.
func hide_controls() -> void:
	$Topbar.position.y = -TOP_HIDDEN
	$HudBottom.position.y += BOTTOM_HIDDEN
	%Console.hide()


## After landing: the bar slides in from the top, the displays at the bottom from below into place.
func slide_in_controls() -> void:
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property($Topbar, "position:y", 0.0, SLIDE_TIME)
	tween.tween_property($HudBottom, "position:y", $HudBottom.position.y - BOTTOM_HIDDEN, SLIDE_TIME) \
			.set_delay(SLIDE_STAGGER)
	await tween.finished
	%Console.show()


func set_turn(turn: int) -> void:
	$Topbar.set_turn(turn)


## Top bar
func get_top_bar() -> Control:
	return $Topbar


## Unit menu next to the unit
func get_unit_menu() -> UnitMenu:
	return %UnitMenu


## Chat/commands at the bottom right (^)
func get_console() -> GameConsole:
	return %Console


func get_game_menu() -> GameMenu:
	return %GameMenu


func get_save_load_dialog() -> SaveLoadDialog:
	return %SaveLoadDialog


## Allocation menu of the mine ("Alloc" button)
func get_allocate_menu() -> AllocateMenu:
	return %AllocateMenu


## Build menu for constructor and engineer ("Build" button)
func get_build_menu() -> BuildMenu:
	return %BuildMenu


## Research menu ("Research" at the research centre)
func get_research_menu() -> ResearchMenu:
	return %ResearchMenu


## Upgrade menu ("Upgrade" at the gold refinery)
func get_upgrade_menu() -> UpgradeMenu:
	return %UpgradeMenu


## Storage dialog (transporter, later depot, hangar, dock)
func get_storage_menu() -> StorageMenu:
	return %StorageMenu


## Factory menu with build list ("Build" button of a factory)
func get_factory_menu() -> FactoryMenu:
	return %FactoryMenu


## Blow up a building ("Del" button)
func get_self_destruct_dialog() -> SelfDestructDialog:
	return %SelfDestructDialog


## Hand over raw material, fuel or gold ("x-fer" button)
func get_transfer_dialog() -> TransferDialog:
	return %TransferDialog


## Yes/no question as in the original (e.g. "End the game?")
func get_confirm_dialog() -> ConfirmDialog:
	return %ConfirmDialog


func get_timer_dialog() -> TimerDialog:
	return %TimerDialog


## Minimap at the bottom left
func get_minimap() -> Minimap:
	return $HudBottom/%Minimap


## Coordinate display at the bottom right
func get_coordinates() -> CoordinatesDisplay:
	return $HudBottom/%Coordinates


## Info panel/name bar at the bottom centre
func get_unit_info() -> UnitInfo:
	return $HudBottom/%UnitInfo


## Visible map area inside the frame, in screen coordinates.
func get_map_rect() -> Rect2:
	return %MapArea.get_global_rect()
