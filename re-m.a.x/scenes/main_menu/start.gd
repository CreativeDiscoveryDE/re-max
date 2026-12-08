extends Control

## Keys of the main menu and their labels in the "New Game" menu (original menu_new_game_menu_loop).
## Only "Custom Game" and "Cancel" already do something – the rest do not exist yet.
const NEW_GAME_LABELS := {
	"NewGame": "NEW_GAME_TRAINING", "LoadGame": "NEW_GAME_STAND_ALONE", "Multiplayer": "NEW_GAME_CUSTOM",
	"Setup": "NEW_GAME_SCENARIOS", "Introduction": "NEW_GAME_CAMPAIGN", "Credits": "NEW_GAME_TIPS",
	"Exit": "NEW_GAME_CANCEL",
}
const NEW_GAME_ACTIVE := ["Multiplayer", "Exit"]

@onready var SFXplayer: AudioStreamPlayer = $SFXplayer
@onready var menu_label: Label = $Layout/VBox/MenuLabel

var _new_game_menu := false                # keys show the "New Game" menu
var _main_labels := {}
var _logo_tween: Tween
const LOGO_TIME := 2.0
const LOGO_FADE := 0.6                     # labels of the main menu (for switching back)


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	for button in find_children("*", "BaseButton"):
		button.pressed.connect(_click)
	var version: String = ProjectSettings.get_setting("application/config/version")
	%CopyrightLabel.text = "Copyright 1996 Interplay Productions, 2026 CreativeDiscovery V" + version
	for button_name in NEW_GAME_LABELS:
		_main_labels[button_name] = _label(button_name).text
	_main_labels["MenuLabel"] = menu_label.text
	%NewGame.pressed.connect(_show_new_game_menu.bind(true))
	%LoadGame.pressed.connect(%SaveLoadDialog.open.bind(SaveLoadDialog.Mode.LOAD))
	%SaveLoadDialog.load_chosen.connect(_load_game)
	%Multiplayer.pressed.connect(_on_custom_game)
	%OptionsMenu.done.connect(%PlanetMenu.open)
	%PlanetMenu.canceled.connect(%OptionsMenu.open)      # original: Cancel goes one step back
	%PlanetMenu.done.connect(%TeamMenu.open)
	%TeamMenu.canceled.connect(%PlanetMenu.open)
	%TeamMenu.done.connect(_open_purchase)
	%TeamMenu.clan_requested.connect(%ClanMenu.open)
	%ClanMenu.done.connect(%TeamMenu.set_clan)
	%PurchaseMenu.canceled.connect(%TeamMenu.open)       # back to the team choice
	%PurchaseMenu.done.connect(_start_new_game)
	%Credits.pressed.connect(_on_credits)
	%Introduction.pressed.connect(_on_introduction)
	if Game.show_logo:                              # after the intro: logo, the music is already playing
		Game.show_logo = false
		_show_logo()
	if Game.back_to_purchase:                       # Esc while choosing the landing site
		Game.back_to_purchase = false
		_show_new_game_menu.call_deferred(true)
		_open_purchase.call_deferred()


## Clicks of the buttons. Those of the attached menus also end up here, after their own signal: "Done"
## in the purchase has then already started the game, this menu is no longer in the tree.
func _click() -> void:
	if is_inside_tree():
		SFXplayer.play()


func _on_exit_button_up() -> void:
	if _new_game_menu:
		_show_new_game_menu(false)
		return
	await SFXplayer.finished
	get_tree().quit(0)


func _on_setup_button_up() -> void:
	if not _new_game_menu:
		%SettingsMenu.open()


## Switch between the main menu and the "New Game" menu: same keys, different labels.
func _show_new_game_menu(on: bool) -> void:
	_new_game_menu = on
	menu_label.text = "NEW_GAME_TITLE" if on else _main_labels["MenuLabel"]
	for button_name in NEW_GAME_LABELS:
		var button: TextureButton = get_node("%" + button_name)
		var label := _label(button_name)
		label.text = NEW_GAME_LABELS[button_name] if on else _main_labels[button_name]
		_fit(label, button.size.x * 0.94)
		button.disabled = on and button_name not in NEW_GAME_ACTIVE
		label.self_modulate.a = 0.4 if button.disabled else 1.0


## Set a label that is too long (e.g. "Custom Scenarios") smaller so that it fits on the key.
func _fit(label: Label, width: float) -> void:
	if not label.has_meta("settings"):
		label.set_meta("settings", label.label_settings)
	var original: LabelSettings = label.get_meta("settings")
	var size := original.font_size
	var text := tr(label.text)
	while size > 20 and original.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		size -= 2
	if size == original.font_size:
		label.label_settings = original
	else:
		var settings: LabelSettings = original.duplicate()
		settings.font_size = size
		label.label_settings = settings


func _label(button_name: String) -> Label:
	return get_node("%" + button_name).get_node("Label")


## M.A.X. logo above the menu (like the original after the intro), fades out; key/click: gone at once.
func _show_logo() -> void:
	%LogoScreen.show()
	%LogoScreen.modulate.a = 1.0
	_logo_tween = create_tween()
	_logo_tween.tween_interval(LOGO_TIME)
	_logo_tween.tween_property(%LogoScreen, "modulate:a", 0.0, LOGO_FADE)
	_logo_tween.tween_callback(%LogoScreen.hide)


func _input(event: InputEvent) -> void:
	if %LogoScreen.visible and ((event is InputEventKey and event.pressed and not event.echo) \
			or (event is InputEventMouseButton and event.pressed)):
		get_viewport().set_input_as_handled()
		if _logo_tween:
			_logo_tween.kill()
		%LogoScreen.hide()


## "Introduction": the intro once more, then back without the logo (in the "New Game" menu it is "Campaign").
func _on_introduction() -> void:
	if not _new_game_menu and not OriginalFiles.find(Intro.MOVIE).is_empty():
		Game.replay_intro = true
		get_tree().change_scene_to_file("res://scenes/intro/intro.tscn")


## Credits (in the "New Game" menu the key is "Tips" and does nothing yet).
func _on_credits() -> void:
	if not _new_game_menu:
		%CreditsScreen.open()


## "Custom Game": options, planet choice, team choice, purchase (original menu_custom_game_menu).
func _on_custom_game() -> void:
	if _new_game_menu:
		Game.new_game()
		%OptionsMenu.open()


func _unhandled_input(event: InputEvent) -> void:
	if _new_game_menu and event.is_action_pressed("ui_cancel") and not %OptionsMenu.visible \
			and not %PlanetMenu.visible and not %TeamMenu.visible and not %ClanMenu.visible and not %PurchaseMenu.visible:
		get_viewport().set_input_as_handled()
		SFXplayer.play()
		_show_new_game_menu(false)


## Purchase for the human (original: every human player in turn; here there is one).
func _open_purchase() -> void:
	%PurchaseMenu.open(Game.config.human_team())


## Load a save game: the game world then starts with it instead of the landing.
func _load_game(slot: int) -> void:
	var game := SaveGames.load_game(slot)
	if game.is_empty():
		return
	Game.pending_load = game
	get_tree().change_scene_to_file("res://scenes/game_world/game_world.tscn")


func _start_new_game() -> void:
	get_tree().change_scene_to_file("res://scenes/game_world/game_world.tscn")
