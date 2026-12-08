class_name AllocateMenu
extends Control
## Allocation menu as in the original (AllocMenu, background ALLOCFRM): for the whole network of the
## mine, three bars per kind –
##   Mining     sum of the mines switched on; ◄ ► change by 1, a click into the bar sets the
##              value; the tape on the right marks what cannot be reached by reallocating
##   Usage      what the buildings need per turn, followed by "(+n / turn)" = mining − usage
##   Reserve    stock against storage space in the network
## Positions = original (640 × 480) × 4.5. Changes go through MatchState.allocate; on closing
## MatchState.finish_allocation balances power and fuel (done by whoever opens the menu).

signal closed(mine: UnitState)

const K := 4.5
const IMG := "res://scenes/allocate_menu/img/"
const KINDS: Array[String] = ["raw", "fuel", "gold"]
const BARS := {"raw": "BARRAW", "fuel": "BARFUEL", "gold": "BARGOLD"}
const TITLES := {"raw": "ALLOC_RAW", "fuel": "ALLOC_FUEL", "gold": "ALLOC_GOLD"}
const BLOCK_Y := {"raw": 70, "fuel": 190, "gold": 310}    # original y of the first bar per resource
const ROW_STEP := 37                                       # spacing of the three bars
const BAR_X := 174
const BAR_SIZE := Vector2(240, 30)

## Font of the row titles on the left (green as in the original) and of the numbers in the bars
@export var title_settings: LabelSettings
@export var number_settings: LabelSettings

var _mine: UnitState
var _match: MatchState
var _bars := {}                        # resource -> [mining, usage, reserve] (AllocBar)


func _ready() -> void:
	hide()
	var tape: Texture2D = load(IMG + "BARTAPE.png")
	for kind in KINDS:
		var y: int = BLOCK_Y[kind]
		var row: Array[AllocBar] = []
		for i in 3:
			var bar := AllocBar.new()
			bar.position = Vector2(BAR_X, y + i * ROW_STEP) * K
			bar.size = BAR_SIZE * K
			bar.setup(load(IMG + BARS[kind] + ".png"), tape, number_settings)
			bar.mouse_filter = Control.MOUSE_FILTER_STOP if i == 0 else Control.MOUSE_FILTER_IGNORE
			%Frame.add_child(bar)
			row.append(bar)
			var title := Label.new()
			title.text = [TITLES[kind], "ALLOC_USAGE", "ALLOC_RESERVE"][i]
			title.label_settings = title_settings
			title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			title.position = Vector2(42, y + 4 + i * ROW_STEP) * K
			title.size = Vector2(78, 19) * K
			%Frame.add_child(title)
		row[0].value_clicked.connect(func(v: int): _set_mining(kind, v))
		_bars[kind] = row
		_arrow("LFARO", Vector2(139, y), func(): _step(kind, -1))
		_arrow("RTARO", Vector2(421, y), func(): _step(kind, 1))
	%Done.pressed.connect(close)
	%Done.set_meta("ui_sound", "done")


func _arrow(image: String, at: Vector2, action: Callable) -> void:
	var button := TextureButton.new()
	button.texture_normal = load(IMG + image + "_OF.png")
	button.texture_pressed = load(IMG + image + "_ON.png")
	button.position = at * K
	button.pressed.connect(action)
	button.set_meta("ui_sound", "select")             # original KCARG0
	%Frame.add_child(button)


## Open the menu for the network of this mine.
func open(mine: UnitState, match_state: MatchState) -> void:
	_mine = mine
	_match = match_state
	_refresh()
	show()
	%Done.grab_focus()


func close() -> void:
	hide()
	closed.emit(_mine)


func _step(kind: String, delta: int) -> void:
	var info := _match.allocation(_mine)
	_set_mining(kind, info.mining[kind] + delta)


func _set_mining(kind: String, target: int) -> void:
	_match.allocate(_mine, kind, target)
	_refresh()


func _refresh() -> void:
	var info := _match.allocation(_mine)
	for kind in KINDS:
		var row: Array = _bars[kind]
		var mining: int = info.mining[kind]
		var usage: int = info.usage[kind]
		var deposit: int = maxi(info.deposit[kind], usage)
		row[0].show_value(mining, deposit, info.reachable[kind], str(mining))
		row[1].show_value(usage, deposit, -1, tr("ALLOC_PER_TURN") % [usage, mining - usage])
		row[2].show_value(info.stored[kind], info.storage[kind], -1, str(info.stored[kind]))


## Swallow the mouse wheel – otherwise the map behind zooms.
func _input(event: InputEvent) -> void:
	if visible and event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept")):
		UiSounds.play("done")
		close()
		get_viewport().set_input_as_handled()
