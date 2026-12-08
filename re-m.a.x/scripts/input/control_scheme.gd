class_name ControlScheme
extends Resource
## Mouse layout in the game as a template (resources/controls/*.tres): which button is "command" and which
## "selection" and how the unit menu opens. What a command means in context
## (move, attack, transfer, construction site, driving out …) is decided by UnitLayer – here it only says
## which button triggers which intention.
##
##   Original (M.A.X.): left everything the pointer shows; left on the selected unit: menu open/closed,
##                      own buildings open it already when selected. Right selects, right on the
##                      selected unit: info, right into empty space keeps the selection. Digits: menu commands.
##   Modern:            left selects and moves; right on an own unit selects it and opens
##                      its menu, right on an enemy selects it, right into empty space deselects.
##   Strategy:          left only selects, right commands; right on an own unit opens its menu.

## How the unit menu opens
enum MenuOn {
	COMMAND_AGAIN,     # command click on the already selected unit (original); selection click on it: info
	COMMAND_ON_OWN,    # command click on an own unit – selects it and opens the menu (strategy)
	SELECT_ON_OWN,     # selection click on an own unit – selects it and opens the menu (modern)
}

## Name in the game (translation key)
@export var title := ""
## Button for "selection"
@export var select_button: MouseButton = MOUSE_BUTTON_LEFT
## Button for "command" – what the mouse pointer shows right now
@export var command_button: MouseButton = MOUSE_BUTTON_RIGHT
## Own key for the unit menu (freely assignable, KeyBindings), NONE = only like menu_on
var menu_button: MouseButton = MOUSE_BUTTON_NONE
@export var menu_on: MenuOn = MenuOn.COMMAND_ON_OWN
## A command click that cannot command anything (on another own unit, or nothing
## movable is selected) selects – in the original the pointer shows the hand there
@export var command_selects := false
## A selection click into empty space deselects (original: no, the selection stays)
@export var select_empty_deselects := true
## Digits trigger menu commands (original, ReadMe "Advanced Hot Keys"), the groups then have no key
@export var digit_menu := false
