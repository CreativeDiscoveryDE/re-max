extends TextureRect

const UNIT_DIR := "res://assets/units/portraits/"

@export var interval := 5.0  # seconds until the next picture

var _paths: Array[String] = []
var _bag: Array[String] = []
var _timer := Timer.new()


func _ready() -> void:
	# find all pictures in the folder (also works in the exported game)
	for file in ResourceLoader.list_directory(UNIT_DIR):
		if file.ends_with(".png"):
			_paths.append(UNIT_DIR + file)

	mouse_filter = Control.MOUSE_FILTER_STOP  # so that clicks arrive

	_timer.wait_time = interval
	_timer.timeout.connect(show_next)
	add_child(_timer)

	show_next()


func show_next() -> void:
	if _paths.is_empty():
		return
	# "bag" principle: show all pictures once shuffled, then shuffle again
	if _bag.is_empty():
		_bag = _paths.duplicate()
		_bag.shuffle()
	texture = load(_bag.pop_back())
	_timer.start()  # restart the timer after every change (also by click)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		show_next()
