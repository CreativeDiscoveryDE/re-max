class_name GameConsole
extends Control
## Messages, chat and commands, at the bottom right above the coordinate display.
##
## Closed: new messages (Announcer, later chat) appear semi-transparent without a frame,
##   at most MAX_FEED lines, each for FEED_TIME seconds, then they fade out.
## Open (key ^ or the tab at the right edge): the whole history to read back, plus
##   the input. Slides in from the right.
##
##   /command arguments  -> run a command (e.g. /spawn TANK 2), /help lists all.
##                          The game commands only exist in debug mode (see DebugCommands).
##   other text          -> chat (comes with multiplayer, until then display only)
##
## ↑/↓ browses the last inputs, Tab completes commands and arguments.

## Text without "/" – for the later chat
signal chat_entered(text: String)

const SLIDE_TIME := 0.25
const ERROR_COLOR := Color(1.0, 0.45, 0.35)
const ECHO_COLOR := Color(0.6, 0.6, 0.55)
const MESSAGE_COLOR := Color(1.0, 0.85, 0.45)          # messages of the game
const FEED_TIME := 15.0                                # seconds until a popup fades out
const FEED_FADE := 1.0
const MAX_FEED := 4
const FONT := preload("res://assets/fonts/Hack-Regular.ttf")

var is_open := false

## name -> {"call": Callable(args: PackedStringArray) -> String, "usage": String, "completions": Array}
var _commands := {}
var _history: PackedStringArray = []
var _history_pos := 0
var _tween: Tween

@onready var _panel: PanelContainer = %Panel
@onready var _output: RichTextLabel = %Output
@onready var _line: LineEdit = %Input
@onready var _feed: VBoxContainer = %Feed
@onready var _tab: Button = %Tab


func _ready() -> void:
	_panel.hide()
	_line.text_submitted.connect(_on_submitted)
	_line.gui_input.connect(_on_input_key)
	_tab.pressed.connect(toggle)
	register("help", _help, "help – list all commands")
	register("clear", _clear, "clear – clear the window")


## Register a command. callback gets the arguments and returns a message ("" = none,
## starting with "!" = error). completions: suggestions for the first argument (Tab).
func register(command: String, callback: Callable, usage: String, completions: Array = []) -> void:
	_commands[command] = {"call": callback, "usage": usage, "completions": completions}


## Game message: into the history and – while the window is closed – shown briefly.
## Messages with a location get the hint [F1] (F1 jumps there).
func add_message(text: String, cell := Vector2i(-1, -1)) -> void:
	if cell.x >= 0:
		text += "  [F1]"
	print_line(text, MESSAGE_COLOR)
	_show_in_feed(text, MESSAGE_COLOR)


## Popup: semi-transparent, without a frame; the newest at the bottom.
func _show_in_feed(text: String, color: Color) -> void:
	while _feed.get_child_count() >= MAX_FEED:
		var oldest := _feed.get_child(0)
		_feed.remove_child(oldest)
		oldest.queue_free()
	var line := Label.new()
	line.text = text
	line.add_theme_font_override("font", FONT)
	line.add_theme_font_size_override("font_size", 28)
	line.add_theme_color_override("font_color", color)
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0, 0, 0, 0.45)
	background.set_content_margin_all(8)
	line.add_theme_stylebox_override("normal", background)
	line.size_flags_horizontal = Control.SIZE_SHRINK_END
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed.add_child(line)
	var tween := line.create_tween()
	tween.tween_interval(FEED_TIME)
	tween.tween_property(line, "modulate:a", 0.0, FEED_FADE)
	tween.tween_callback(line.queue_free)


## Write a line into the window.
func print_line(text: String, color := Color.TRANSPARENT) -> void:
	if color.a > 0:
		_output.push_color(color)
		_output.add_text(text + "\n")
		_output.pop()
	else:
		_output.add_text(text + "\n")


func toggle() -> void:
	if is_open:
		close()
	else:
		open()


## Slide in (from the right) and focus the input field.
func open() -> void:
	is_open = true
	_feed.hide()                               # when open, everything is in the history
	_tab.text = "▸"
	if not _panel.visible:
		_panel.position.x = size.x             # start outside on the right
		_panel.show()
	_slide(0.0)
	_line.grab_focus()


func close() -> void:
	is_open = false
	_feed.show()
	_tab.text = "◂"
	_line.release_focus()
	_slide(size.x).tween_callback(_panel.hide)


func _slide(target_x: float) -> Tween:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_panel, "position:x", target_x, SLIDE_TIME)
	return _tween


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return                                     # hidden (choosing the landing site)
	if event.is_action_pressed("toggle_console"):
		toggle()
		get_viewport().set_input_as_handled()
	elif is_open and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# --- Input -----------------------------------------------------------------------

func _on_submitted(text: String) -> void:
	text = text.strip_edges()
	_line.clear()
	if text.is_empty():
		return
	_history.append(text)
	_history_pos = _history.size()
	if not text.begins_with("/"):
		print_line("%s: %s" % [Settings.game_name, text])
		chat_entered.emit(text)
		return
	print_line(text, ECHO_COLOR)
	var parts := text.substr(1).split(" ", false)
	if parts.is_empty():
		return
	var command := parts[0].to_lower()
	if not _commands.has(command):
		print_line("Unknown command: %s – /help lists all" % command, ERROR_COLOR)
		return
	var result: String = _commands[command].call.call(parts.slice(1))
	if result.begins_with("!"):
		print_line(result.substr(1), ERROR_COLOR)
	elif result != "":
		print_line(result)


## ↑/↓ = history, Tab = complete. accept_event so that LineEdit/focus do not get the keys.
func _on_input_key(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	match event.keycode:
		KEY_UP, KEY_DOWN:
			if _history.is_empty():
				return
			_history_pos = clampi(_history_pos + (-1 if event.keycode == KEY_UP else 1), 0, _history.size())
			_line.text = _history[_history_pos] if _history_pos < _history.size() else ""
			_line.caret_column = _line.text.length()
			_line.accept_event()
		KEY_TAB:
			_complete()
			_line.accept_event()


## Completes the last word: first command names, then the command's suggestions.
## Several matches: insert the common start and show all matches.
func _complete() -> void:
	var text := _line.text
	if not text.begins_with("/"):
		return
	var parts := text.substr(1).split(" ")
	var candidates: Array = _commands.keys()
	if parts.size() > 1:
		candidates = _commands.get(parts[0].to_lower(), {}).get("completions", [])
	var word := parts[parts.size() - 1]
	var matches: Array = candidates.filter(func(c: String) -> bool: return c.to_lower().begins_with(word.to_lower()))
	if matches.is_empty():
		return
	var common: String = matches[0]
	for m: String in matches:
		while not m.begins_with(common):
			common = common.left(common.length() - 1)
	parts[parts.size() - 1] = common + (" " if matches.size() == 1 else "")
	_line.text = "/" + " ".join(parts)
	_line.caret_column = _line.text.length()
	if matches.size() > 1:
		print_line("  ".join(matches), ECHO_COLOR)


func _clear(_args: PackedStringArray) -> String:
	_output.clear()
	return ""


func _help(_args: PackedStringArray) -> String:
	var names: Array = _commands.keys()
	names.sort()
	var lines: PackedStringArray = []
	for command: String in names:
		lines.append("/" + _commands[command].usage)
	return "\n".join(lines)
