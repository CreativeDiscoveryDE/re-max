class_name Credits
extends Control
## Credits as in the original (menu_credits_menu_loop): large picture, in the middle the list of names
## scrolls up – headings white, names yellow. Keypad +/- (also + and -) change the speed,
## any other key or a click ends, at the end of the list it returns by itself.
## The list is in data/credits.json: the original team, then re-m.a.x.

signal closed

const DATA := "res://data/credits.json"
const SPEED := 450.0                   # pixels per second (original: 1 pixel per 1/100 s at 480 lines)
const SPEED_STEP := 40.0               # original: scroll_rate 9 of 100
const SPEED_MIN := 40.0
const SPEED_MAX := 4500.0

var _speed := SPEED


func _ready() -> void:
	hide()
	set_process(false)
	_fill()


## Build the lines from the list – one copy of the template per line (heading, name or gap).
func _fill() -> void:
	var file := FileAccess.open(DATA, FileAccess.READ)
	if file == null:
		push_error("Abspann fehlt: " + DATA)
		return
	var data: Dictionary = JSON.parse_string(file.get_as_text())
	for line: Array in data.get("lines", []):
		var row: Control
		if line.is_empty():
			row = %Gap.duplicate()
		elif line[0] == "title":
			row = %Title.duplicate()
			row.text = line[1]
		else:
			row = %Name.duplicate()
			row.text = line[1]
		row.unique_name_in_owner = false
		%Lines.add_child(row)


func open() -> void:
	_speed = SPEED
	show()
	await get_tree().process_frame             # size of the list is only known after layout
	%Lines.position.y = %Window.size.y
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN   # original: pointer off
	set_process(true)


func close() -> void:
	if not visible:
		return
	set_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hide()
	closed.emit()


func _process(delta: float) -> void:
	%Lines.position.y -= _speed * delta
	if %Lines.position.y + %Lines.size.y < 0:
		close()                                    # everything has scrolled through


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed:
		var typed := char(event.unicode) if event.unicode > 0 else ""
		if event.keycode == KEY_KP_ADD or typed == "+":
			_speed = minf(_speed + SPEED_STEP, SPEED_MAX)
		elif event.keycode == KEY_KP_SUBTRACT or typed == "-":
			_speed = maxf(_speed - SPEED_STEP, SPEED_MIN)
		elif not event.echo:
			close()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		close()
		get_viewport().set_input_as_handled()
