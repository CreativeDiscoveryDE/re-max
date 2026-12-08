class_name ClanMenu
extends Control
## Clan choice as in the original (ClanSelectMenu, background CLANSEL): eight logos with names, below them
## description and bonuses of the chosen clan. "Random" closes at once with clan 0, "Done" with the choice;
## Esc = Cancel. Opened from the team choice, which also receives the result.
##
## Positions: original pixels × 4.5 (in the .tscn).

signal done(clan: int)

const NAME_SELECTED := Color(0.3, 0.95, 0.3)
const NAME_NORMAL := Color(0.9019608, 0.79607844, 0.6117647)
## Order of the values as in Clans::AttributeID
const STATS := [[Clans.TURNS, "CLAN_STAT_TURNS"], [Clans.HITS, "CLAN_STAT_HITS"], [Clans.ARMOR, "CLAN_STAT_ARMOR"],
		[Clans.ATTACK, "CLAN_STAT_ATTACK"], [Clans.SPEED, "CLAN_STAT_SPEED"], [Clans.RANGE, "CLAN_STAT_RANGE"],
		[Clans.SCAN, "CLAN_STAT_SCAN"], [Clans.AGENT, "CLAN_STAT_AGENT"]]

var _selection := 0


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")
	%Cancel.set_meta("ui_sound", "cancel")
	UiSounds.attach(self, "menu")
	%Done.pressed.connect(_finish.bind(true))
	%Random.pressed.connect(func() -> void:
		_selection = 0
		_finish(true))
	%Cancel.pressed.connect(_finish.bind(false))
	for clan in range(1, Clans.COUNT + 1):
		_button(clan).pressed.connect(_select.bind(clan))


func open(clan: int) -> void:
	_selection = clan
	for i in range(1, Clans.COUNT + 1):
		_button(i).set_pressed_no_signal(i == clan)
	_refresh()
	show()


func _button(clan: int) -> TextureButton:
	return get_node("Frame/Clan%d" % clan)


func _select(clan: int) -> void:
	_selection = clan
	_refresh()


func _refresh() -> void:
	for clan in range(1, Clans.COUNT + 1):
		var label: Label = get_node("Frame/Name%d" % clan)
		label.modulate = NAME_SELECTED if clan == _selection else NAME_NORMAL
	%Text.text = "[color=#4df24d]%s[/color] [color=#e6cb9c]%s[/color]" % [tr("CLAN_%d_DESC" % _selection), _bonuses()] \
			if _selection > 0 else ""


## Bonuses as text (original DrawClanUpgrades): "Tank: +4 attack, +1 speed."
func _bonuses() -> String:
	var parts := PackedStringArray()
	for id: String in UnitDatabase.get_ids():
		var data := UnitDatabase.get_unit(id)
		var bonus := Clans.bonus(_selection, data.res_name)
		var values := PackedStringArray()
		for stat: Array in STATS:
			if bonus.has(stat[0]):
				values.append("%+d %s" % [bonus[stat[0]], tr(stat[1])])
		if not values.is_empty():
			parts.append("%s: %s." % [tr(data.name_key), ", ".join(values)])
	return " ".join(parts)


func _finish(accepted: bool) -> void:
	hide()
	if accepted:
		done.emit(_selection)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UiSounds.play("cancel")
		_finish(false)
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		UiSounds.play("done")
		_finish(true)
