class_name TeamMenu
extends Control
## Team choice before a custom game as in the original (ChoosePlayerMenu, background CHOSPLYR): per team 1–4
## human, computer or none. As in the original's single player there is only one human – choosing
## it for another team swaps the two teams. At least two must take part.
##
## The clan button is bright for the human, shows the logo of its clan ("?" = random) and opens the clan choice;
## for the computer it is dark with "?".
## "Done" writes the teams into Game.config and remembers them (Settings.custom_game["teams"]); Esc = Cancel.

signal done
signal canceled
signal clan_requested(clan: int)

const KINDS := ["Human", "Computer", "None"]          # button per PlayerSetup.Kind
const CLAN_IMG := "res://scenes/team_menu/img/CH_TM%d_%s.png"
const RANDOM_LOGO := "res://scenes/team_menu/img/CLN0LOGO.png"
const CLAN_LOGO := "res://scenes/clan_menu/img/CLN%dLOGO.png"
const LOGO_CENTER := Vector2(184.5, 180.0)            # original: Button::Copy(logo, 41, 40)

var _kinds: Array[int] = []
var _clan := 0                                        # choice of the human, 0 = random
var _reroll := false                                  # from a clan back to "random": draw again


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	for team in 4:
		for kind in KINDS.size():
			_button(team, kind).set_meta("ui_sound", "select")   # original NHUMN0/NCOMP0/NNONE0
	UiSounds.attach(self, "menu")
	%Done.pressed.connect(_finish)
	%Cancel.pressed.connect(_cancel)
	for team in 4:
		for kind in KINDS.size():
			_button(team, kind).pressed.connect(_choose.bind(team, kind))
	for team in 4:
		get_node("Frame/Team%d/Clan" % (team + 1)).gui_input.connect(_on_clan_input.bind(team))
	%Message.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			%Message.hide())


func open() -> void:
	_kinds.clear()
	for player: PlayerSetup in Game.config.players:
		_kinds.append(player.kind)
	_clan = int(Settings.custom_game.get("clan", 0))
	%Message.hide()
	_refresh()
	show()


func _button(team: int, kind: int) -> TextureButton:
	return get_node("Frame/Team%d/%s" % [team + 1, KINDS[kind]])


func _refresh() -> void:
	for team in 4:
		for kind in KINDS.size():
			_button(team, kind).set_pressed_no_signal(_kinds[team] == kind)
		var human := _kinds[team] == PlayerSetup.Kind.HUMAN
		var button: TextureRect = get_node("Frame/Team%d/Clan" % (team + 1))
		button.texture = load(CLAN_IMG % [team + 1, "U" if human else "D"])
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if human else Control.CURSOR_ARROW
		var logo: TextureRect = button.get_node("Logo")
		logo.texture = load(CLAN_LOGO % _clan if human and _clan > 0 else RANDOM_LOGO)
		logo.size = logo.texture.get_size()
		logo.position = LOGO_CENTER - logo.size / 2


func _on_clan_input(event: InputEvent, team: int) -> void:
	if _kinds[team] == PlayerSetup.Kind.HUMAN and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		UiSounds.play("menu")
		clan_requested.emit(_clan)


## Result of the clan choice.
func set_clan(clan: int) -> void:
	if clan == 0 and _clan != 0:
		_reroll = true
	_clan = clan
	Settings.custom_game["clan"] = clan
	_refresh()


## Original EventSelectHuman (single player): the previous human gets what this team had.
func _choose(team: int, kind: int) -> void:
	if kind == PlayerSetup.Kind.HUMAN:
		var other := _kinds.find(PlayerSetup.Kind.HUMAN)
		if other >= 0 and other != team:
			_kinds[other] = _kinds[team]
	_kinds[team] = kind
	_refresh()


func _finish() -> void:
	var playing := _kinds.count(PlayerSetup.Kind.HUMAN) + _kinds.count(PlayerSetup.Kind.COMPUTER)
	if playing < 2:
		_message("TEAM_TOO_FEW")                       # original: at least two players
		return
	if not _kinds.has(PlayerSetup.Kind.HUMAN):
		_message("TEAM_NO_HUMAN")                      # not in the original: no game without a human
		return
	Game.set_teams(_kinds)
	var human: PlayerSetup = Game.config.players[Game.config.human_team()]
	var clan := _clan if _clan > 0 else (randi_range(1, Clans.COUNT) if _reroll else human.clan)
	_reroll = false
	if clan != human.clan:
		human.clan = clan
		human.clear_purchase()                         # another clan: prices and values no longer fit
	Settings.custom_game["teams"] = _kinds.duplicate()
	Settings.save_settings()
	hide()
	done.emit()


func _message(text: String) -> void:
	UiSounds.play("cancel")
	%MessageText.text = text
	%Message.show()


func _cancel() -> void:
	hide()
	canceled.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if %Message.visible and (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed():
		get_viewport().set_input_as_handled()
		%Message.hide()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UiSounds.play("cancel")
		_cancel()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		UiSounds.play("done")
		_finish()
