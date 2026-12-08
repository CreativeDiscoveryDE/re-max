class_name PlanetMenu
extends Control
## Planet choice before a custom game as in the original (PlanetSelectMenu, background PLANETSE): four
## worlds with six maps each. On the left the name, globe of the world and ◀ ▶ to change the world, on the right the six
## map pictures (the chosen one framed red), below the description. "Random" takes any map and
## goes straight on. Double click = Done (not in the original). Esc = Cancel.
##
## Positions: original pixels × 4.5 (in the .tscn).

signal done
signal canceled

## Worlds in the order of the original: [start of the map ID, globe]
const WORLDS := [["snow", "SNOW_PIC"], ["crater", "CRTR_PIC"], ["green", "GREN_PIC"], ["desert", "DSRT_PIC"]]
const MAPS_PER_WORLD := 6
const GLOBE_DIR := "res://scenes/planet_menu/img/%s.png"

var _index := 0                            # chosen map, 0–23
var _animating := false                    # the globe is sliding to the next world right now

const SLIDE_STEPS := 16                    # original AnimateWorldChange: 16 steps of 1/8 width each, 24 per second
const SLIDE_STEP_TIME := 1.0 / 24.0


func _ready() -> void:
	hide()
	%Done.set_meta("ui_sound", "done")
	%Cancel.set_meta("ui_sound", "cancel")
	%Help.set_meta("ui_sound", "menu")
	%Random.set_meta("ui_sound", "done")
	%Previous.set_meta("ui_sound", "select")
	%Next.set_meta("ui_sound", "select")
	UiSounds.attach(self, "menu")
	%Done.pressed.connect(_finish)
	%Cancel.pressed.connect(_cancel)
	%Previous.pressed.connect(_change_world.bind(-1))
	%Next.pressed.connect(_change_world.bind(1))
	%Random.pressed.connect(func():
		_index = randi() % (WORLDS.size() * MAPS_PER_WORLD)
		_finish())
	for slot: TextureRect in $Frame/Slots.get_children():
		slot.gui_input.connect(_on_slot_input.bind(slot.get_index()))


func open() -> void:
	_index = maxi(0, _index_of(Game.config.map_id))
	_refresh()
	show()


@warning_ignore("integer_division")
## Map ID of the map number index, e.g. 7 → "crater_2".
static func map_id(index: int) -> String:
	return "%s_%d" % [WORLDS[index / MAPS_PER_WORLD][0], index % MAPS_PER_WORLD + 1]


static func _index_of(id: String) -> int:
	for i in WORLDS.size() * MAPS_PER_WORLD:
		if map_id(i) == id:
			return i
	return -1


@warning_ignore("integer_division")
func _refresh() -> void:
	var world := _index / MAPS_PER_WORLD
	%Globe.texture = load(GLOBE_DIR % WORLDS[world][1])
	%PlanetName.text = "PLANET_NAME_%d" % _index
	%Description.text = "PLANET_DESC_%d" % _index
	for slot: TextureRect in $Frame/Slots.get_children():
		var id := map_id(world * MAPS_PER_WORLD + slot.get_index())
		slot.texture = load("res://assets/maps/%s/%s_minimap.png" % [id, id])
		slot.get_node("Selection").visible = slot.get_index() == _index % MAPS_PER_WORLD


@warning_ignore("integer_division")
## Original EventWorld: next or previous world, its first map there (wrapping around).
func _change_world(delta: int) -> void:
	if _animating:
		return
	var old_world := _index / MAPS_PER_WORLD
	var world := posmod(old_world + delta, WORLDS.size())
	_index = world * MAPS_PER_WORLD
	await _slide_globe(old_world, world, delta > 0)
	_refresh()


## Changing the world as in the original: old globe, stars, new globe slide through in 16 steps.
## To the right (▶) the picture moves left, to the left (◀) the other way round.
func _slide_globe(old_world: int, new_world: int, forward: bool) -> void:
	_animating = true
	var width: float = %GlobeStrip.size.x
	var old_tex: Texture2D = load(GLOBE_DIR % WORLDS[old_world][1])
	var new_tex: Texture2D = load(GLOBE_DIR % WORLDS[new_world][1])
	%First.texture = old_tex if forward else new_tex
	%Last.texture = new_tex if forward else old_tex
	%GlobeStrip.show()
	for i in range(1, SLIDE_STEPS + 1):
		var step := i if forward else SLIDE_STEPS - i
		%Row.position.x = -width / 8.0 * step
		await get_tree().create_timer(SLIDE_STEP_TIME).timeout
	%GlobeStrip.hide()
	_animating = false


@warning_ignore("integer_division")
func _on_slot_input(event: InputEvent, slot: int) -> void:
	if _animating:
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	UiSounds.play("select")                    # original PSELM0
	_index = _index / MAPS_PER_WORLD * MAPS_PER_WORLD + slot
	_refresh()
	if event.double_click:
		_finish()


func _finish() -> void:
	Game.config.map_id = map_id(_index)
	Settings.custom_game.merge(Game.config.custom_dict(), true)
	Settings.save_settings()
	hide()
	done.emit()


func _cancel() -> void:
	hide()
	canceled.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UiSounds.play("cancel")
		_cancel()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		UiSounds.play("done")
		_finish()
