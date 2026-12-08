class_name KeyBindings
extends RefCounted
## Free assignment of keyboard and mouse. Settings.bindings only holds what differs from the default:
## action -> list of codes ("k65" = key with physical_keycode 65, "m3" = mouse button 3). The default
## for Godot actions is the binding from project.godot, for command, selection and menu the mouse template
## (ControlScheme). Modifier keys alone do not exist: Ctrl + group saves the group.
##
## Esc and the left mouse button in menus are fixed so that nobody locks themselves out.

## Kind of action: CLICK = one mouse button, ANY = up to two keys or mouse buttons
enum Kind { CLICK, ANY }

const COMMAND := "mouse_command"
const SELECT := "mouse_select"
const MENU := "mouse_menu"
const DRAG := "camera_drag"

## [action, text key, kind]
const ACTIONS := [
	[COMMAND, "BIND_COMMAND", Kind.CLICK], [SELECT, "BIND_SELECT", Kind.CLICK], [MENU, "BIND_MENU", Kind.CLICK],
	[DRAG, "BIND_CAMERA_DRAG", Kind.CLICK],
	["camera_left", "BIND_CAMERA_LEFT", Kind.ANY], ["camera_right", "BIND_CAMERA_RIGHT", Kind.ANY],
	["camera_up", "BIND_CAMERA_UP", Kind.ANY], ["camera_down", "BIND_CAMERA_DOWN", Kind.ANY],
	["camera_zoom_in", "BIND_ZOOM_IN", Kind.ANY], ["camera_zoom_out", "BIND_ZOOM_OUT", Kind.ANY],
	["toggle_minimap", "BIND_MINIMAP", Kind.ANY], ["toggle_grid", "BIND_GRID", Kind.ANY],
	["toggle_resources", "BIND_RESOURCES", Kind.ANY], ["toggle_console", "BIND_CONSOLE", Kind.ANY],
	["jump_to_message", "BIND_JUMP", Kind.ANY], ["screenshot", "BIND_SCREENSHOT", Kind.ANY],
	["end_turn", "BIND_END_TURN", Kind.ANY], ["center_unit", "BIND_CENTER_UNIT", Kind.ANY],
	["enter_unit", "BIND_ENTER", Kind.ANY],
	["camera_pos_1", "BIND_CAMERA_POS", Kind.ANY], ["camera_pos_2", "BIND_CAMERA_POS", Kind.ANY],
	["camera_pos_3", "BIND_CAMERA_POS", Kind.ANY], ["camera_pos_4", "BIND_CAMERA_POS", Kind.ANY],
	["group_1", "BIND_GROUP", Kind.ANY], ["group_2", "BIND_GROUP", Kind.ANY], ["group_3", "BIND_GROUP", Kind.ANY],
	["group_4", "BIND_GROUP", Kind.ANY], ["group_5", "BIND_GROUP", Kind.ANY], ["group_6", "BIND_GROUP", Kind.ANY],
	["group_7", "BIND_GROUP", Kind.ANY], ["group_8", "BIND_GROUP", Kind.ANY], ["group_9", "BIND_GROUP", Kind.ANY],
]
const MOUSE_NAMES := {MOUSE_BUTTON_LEFT: "BIND_MOUSE_LEFT", MOUSE_BUTTON_RIGHT: "BIND_MOUSE_RIGHT",
		MOUSE_BUTTON_MIDDLE: "BIND_MOUSE_MIDDLE", MOUSE_BUTTON_WHEEL_UP: "BIND_WHEEL_UP",
		MOUSE_BUTTON_WHEEL_DOWN: "BIND_WHEEL_DOWN", MOUSE_BUTTON_XBUTTON1: "BIND_MOUSE_X1",
		MOUSE_BUTTON_XBUTTON2: "BIND_MOUSE_X2"}
const MODIFIERS := [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK, KEY_NUMLOCK, KEY_SCROLLLOCK]

static var _defaults := {}             # Godot action -> codes from project.godot


static func kind_of(action: String) -> Kind:
	for entry: Array in ACTIONS:
		if entry[0] == action:
			return entry[2]
	return Kind.ANY


static func slot_count(action: String) -> int:
	return 1 if kind_of(action) == Kind.CLICK else 2


## Must the action keep a key? The menu can do without (it then opens via the template),
## the groups too (in the original the digits hold menu commands).
static func required(action: String) -> bool:
	return action != MENU and not action.begins_with("group_")


## The current binding of an action.
static func tokens_of(action: String, bindings: Dictionary) -> Array:
	if bindings.has(action):
		return bindings[action]
	return default_tokens(action)


static func default_tokens(action: String) -> Array:
	match action:
		COMMAND: return [mouse_token(Settings.load_controls(Settings.control_preset).command_button)]
		SELECT: return [mouse_token(Settings.load_controls(Settings.control_preset).select_button)]
		MENU: return []
	if action.begins_with("group_") and Settings.load_controls(Settings.control_preset).digit_menu:
		return []
	_remember_defaults()
	return _defaults.get(action, [])


## Switch the Godot actions to the binding.
static func apply(bindings: Dictionary) -> void:
	_remember_defaults()
	for action: String in _defaults:
		InputMap.action_erase_events(action)
		for token: String in tokens_of(action, bindings):
			InputMap.action_add_event(action, to_event(token))


## Assign a key to a gap. If another action already has it, both swap.
## Returns {"bindings": new binding, "swapped": action}, or {"refused": action} if an
## action would be left without a matching key, or {"mouse_only": true} for a key on a mouse action.
static func assign(bindings: Dictionary, action: String, slot: int, token: String) -> Dictionary:
	if not _fits(action, token):
		return {"mouse_only": true}
	var result := bindings.duplicate(true)
	var mine: Array = tokens_of(action, result).duplicate()
	var old: String = mine[slot] if slot < mine.size() else ""
	if old == token:
		return {"bindings": result}
	var swapped := ""
	for entry: Array in ACTIONS:
		var other: String = entry[0]
		var theirs: Array = tokens_of(other, result).duplicate()
		var at := theirs.find(token)
		if at < 0:
			continue
		if other == action:                    # own second key: just swap the slots
			mine[at] = old
			break
		if old != "" and not _fits(other, old):
			return {"refused": other}
		if old == "":
			theirs.remove_at(at)
			if theirs.is_empty() and required(other):
				return {"refused": other}
		else:
			theirs[at] = old
		result[other] = theirs
		swapped = other
		break
	if slot < mine.size():
		mine[slot] = token
	else:
		mine.append(token)
	result[action] = mine.filter(func(t: String) -> bool: return t != "")
	return {"bindings": result, "swapped": swapped}


## Clear a gap. {} if the action would then have no key left and needs one.
static func clear(bindings: Dictionary, action: String, slot: int) -> Dictionary:
	var result := bindings.duplicate(true)
	var mine: Array = tokens_of(action, result).duplicate()
	if slot >= mine.size():
		return {"bindings": result}
	mine.remove_at(slot)
	if mine.is_empty() and required(action):
		return {}
	result[action] = mine
	return {"bindings": result}


## Code for a key press or mouse click; "" if it cannot be assigned (modifier key alone).
static func token_of(event: InputEvent) -> String:
	if event is InputEventMouseButton and event.pressed:
		return mouse_token(event.button_index)
	if event is InputEventKey and event.pressed and not event.echo:
		var code: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if code != KEY_NONE and code not in MODIFIERS:
			return "k%d" % code
	return ""


static func mouse_token(button: int) -> String:
	return "m%d" % button if button != MOUSE_BUTTON_NONE else ""


static func to_event(token: String) -> InputEvent:
	var value := token.substr(1).to_int()
	if token.begins_with("m"):
		var mouse := InputEventMouseButton.new()
		mouse.button_index = value as MouseButton
		return mouse
	var key := InputEventKey.new()
	key.physical_keycode = value as Key
	return key


## Text for the display, in the key labels of the own layout.
static func label(token: String) -> String:
	if token == "":
		return TranslationServer.translate("BIND_EMPTY")
	var value := token.substr(1).to_int()
	if token.begins_with("m"):
		return TranslationServer.translate(MOUSE_NAMES.get(value, "BIND_EMPTY"))
	if DisplayServer.get_name() == "headless":     # (tests: no keyboard layout)
		return OS.get_keycode_string(value as Key)
	var shown := DisplayServer.keyboard_get_keycode_from_physical(value as Key)
	return OS.get_keycode_string(shown if shown != KEY_NONE else value as Key)


## Mouse button of an action for the click logic, MOUSE_BUTTON_NONE if none.
static func button_of(action: String, bindings: Dictionary) -> MouseButton:
	var tokens := tokens_of(action, bindings)
	return tokens[0].substr(1).to_int() as MouseButton if not tokens.is_empty() else MOUSE_BUTTON_NONE


static func _fits(action: String, token: String) -> bool:
	if kind_of(action) == Kind.ANY:
		return true
	return token.begins_with("m") and token.substr(1).to_int() not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]


static func _remember_defaults() -> void:
	if not _defaults.is_empty():
		return
	for entry: Array in ACTIONS:
		var action: String = entry[0]
		if not InputMap.has_action(action):
			continue
		var tokens := []
		for event: InputEvent in InputMap.action_get_events(action):
			var token := ""
			if event is InputEventMouseButton:
				token = mouse_token(event.button_index)
			elif event is InputEventKey:
				token = "k%d" % (event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode)
			if token != "":
				tokens.append(token)
		_defaults[action] = tokens
