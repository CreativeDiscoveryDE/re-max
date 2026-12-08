class_name EndScreen
extends Control
## Final screen after the end of the game as in the original (menu_wrap_up_game, menu_draw_game_over_screen):
## one of the 9 briefing pictures (ENDGAME1–9, random), on it per team number and name, below points
## and place, built factories, mines and buildings, lost buildings, built and lost
## units – typed text by text (50 ms per character). Victory: winner music and announcement F283, else
## loser music and F010. Click or key (after typing) – back to the main menu.
##
## Data comes from Game.end_result (GameWorld sets it before switching here).
## Positions: original pixels × 4.5.

const SCALE := 4.5
const CHAR_TIME := 0.05
const SILVER := Color(0.82, 0.84, 0.9)
const FONT := preload("res://assets/fonts/RobotoSlab-VariableFont_wght.ttf")
const MUSIC := {true: "res://assets/audio/music/end/win.wav", false: "res://assets/audio/music/end/lose.wav"}
## Rows: [label text, y, statistics key] (original: points at 116, place at 132)
const ROWS := [["END_FACTORIES", 166, "factories"], ["END_MINES", 198, "mines"], ["END_BUILDINGS", 230, "buildings"],
		["END_LOST", 246, "buildings_lost"], ["END_UNITS", 278, "units"], ["END_LOST", 294, "units_lost"]]
const PLACES := ["END_ELIMINATED", "END_PLACE_1", "END_PLACE_2", "END_PLACE_3", "END_PLACE_4"]

var _typing: Array[Label] = []             # type in this order
var _done := false


func _ready() -> void:
	var result: Dictionary = Game.end_result
	%Frame.texture = load("res://scenes/end_screen/img/ENDGAME%d.png" % (randi() % 9 + 1))
	var won: bool = result.get("won", false)
	%Music.stream = load(MUSIC[won])
	%Music.play()
	Announcer.say(&"victory" if won else &"defeat")
	_label(tr("END_TITLE"), Vector2(100, 10), 440, SILVER, false)
	var teams: Array = result.get("teams", [])
	var x := 80
	var headers := []
	for i in teams.size():
		x += 110
		var t: Dictionary = teams[i]
		headers.append(_label(str(i + 1), Vector2(x, 44), 90, t.color, false))
		var name_label := _label(t.name, Vector2(x, 61), 90, SILVER, false)
		name_label.size.y = 55 * SCALE
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_label(tr("END_POINTS"), Vector2(0, 116), 172, SILVER)
	x = 80
	for t: Dictionary in teams:
		x += 110
		_label(str(t.points), Vector2(x, 116), 90, SILVER)
		_label(tr(PLACES[clampi(t.rank, 0, 4)]), Vector2(x, 132), 90, SILVER)
	for row: Array in ROWS:
		_label(tr(row[0]), Vector2(0, row[1]), 172, SILVER)
		x = 80
		for t: Dictionary in teams:
			x += 110
			_label(str(t.stats.get(row[2], 0)), Vector2(x, row[1]), 90, SILVER)
	_type_all()


## A line of text at the original position (x, y), width in original pixels, centred. typed = gets typed.
func _label(text: String, at: Vector2, width: float, color: Color, typed := true) -> Label:
	var label := Label.new()
	label.text = text
	label.position = at * SCALE
	label.size = Vector2(width * SCALE, 16 * SCALE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", 44)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	%Texts.add_child(label)
	if typed:
		label.visible_characters = 0
		_typing.append(label)
	return label


## Original Text_TypeWriter_TextBox: one text after the other, character by character.
func _type_all() -> void:
	for label in _typing:
		if _done:
			break
		var count := label.get_total_character_count()
		for n in range(1, count + 1):
			if _done:
				break
			label.visible_characters = n
			await get_tree().create_timer(CHAR_TIME).timeout
	for label in _typing:
		label.visible_characters = -1
	_done = true


func _input(event: InputEvent) -> void:              # not unhandled: the background catches the clicks
	var pressed := (event is InputEventMouseButton or event is InputEventKey) and event.is_pressed()
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	if not _done:
		_done = true                               # first click: show everything at once
		return
	Game.end_result = {}
	get_tree().change_scene_to_file("res://scenes/main_menu/start.tscn")
