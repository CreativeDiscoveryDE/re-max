class_name UnitInfo
extends TextureRect
## Name bar at the bottom (always visible) + info panel above it (only with a selection).
##   nothing selected, mouse over no unit         -> bar empty, info panel gone
##   nothing selected, mouse over a unit          -> bar shows its name
##   unit selected                                -> bar + info panel show the selected one
##
## As in the original the info panel has four fixed rows (StatRow):
##   1 hits · 2 ammo (armed) or cargo · 3 movement · 4 shots
## If a unit does not have a value, its row stays empty – the others do not move up.
## Unit here also means building (there e.g. movement and shots stay empty).
## As in the original the status sits above the picture (moving, waiting, sentry, working …).

## ⓘ in front of the name pressed: open the unit status for the selected unit
signal info_requested(unit: UnitState)

const STATUS_FONT_SIZE := 26          # font size of the status line, gets smaller for long texts
const SLIDE := 36.0                    # this far the info panel slides when showing/hiding
const FADE_TIME := 0.18

var _selected: UnitState
var _hovered: UnitState
var _status_shown := ""                # status shown last (translated), for the font size
var _note := ""                        # hint for the cell under the mouse (e.g. scrap)
var _hint := ""                        # text in the name bar when no unit is there
var _panel_y := 0.0
var _tween: Tween
var _anim: AtlasTexture                # current frame from the animation strip
var _anim_frames := 0
var _anim_frame_ms := 0

## Is the unit moving right now? Callable(UnitState) -> bool, set by the game world
## (only the display playing the movement knows that).
var is_moving: Callable
## Network of an own building: Callable(UnitState) -> Array, empty for foreign units
## (the original shows network values only for your own).
var own_complex: Callable
## Credit of a team (gold refinery, fourth row), Callable(team) -> int. Set by GameWorld.
var team_credits: Callable
## Victory points of a team and the goal (eco-sphere), Callable(team) -> [points, goal]. Set by GameWorld.
var team_score: Callable
## Turns a team's satellite still lasts (0 = none), Callable(team) -> int. Set by GameWorld.
var team_satellite: Callable

@onready var _name_label: Label = %NameLabel
@onready var _info_button: Button = %InfoButton
@onready var _panel: TextureRect = %InfoPanel
@onready var _portrait: TextureRect = %Portrait
@onready var _status: Label = %StatusLabel
@onready var _rows: Array[StatRow] = [%Row1, %Row2, %Row3, %Row4]


func _ready() -> void:
	_panel_y = _panel.position.y
	_panel.hide()
	_name_label.text = ""
	_info_button.pressed.connect(func(): info_requested.emit(_selected))


func show_selected(unit: UnitState) -> void:
	_selected = unit
	_info_button.visible = unit != null            # ⓘ: unit status (original: right click)
	_update_name()
	if unit:
		_set_picture(unit.data)
		_update_rows()
	_show_panel(unit != null)


## Hint in the name bar (e.g. "Choose landing site"), "" = none.
func set_hint(text: String) -> void:
	_hint = text
	_update_name()


## Hint for the cell under the mouse ("Scrap: 6 raw material"), "" = none. Takes precedence over the name.
func set_note(text: String) -> void:
	_note = text
	_update_name()


func set_hovered(unit: UnitState) -> void:
	_hovered = unit
	_update_name()


func _process(_delta: float) -> void:
	# keep updating the values (movement points while moving, hits …)
	if _selected and _panel.visible:
		_update_rows()
		if _anim:
			var frame := int(Time.get_ticks_msec() / float(_anim_frame_ms)) % _anim_frames
			_anim.region.position.x = frame * _anim.region.size.x


func _update_name() -> void:
	if _note != "":
		_name_label.text = _note
		return
	var unit := _selected if _selected else _hovered
	_name_label.text = unit.display_name() if unit else _hint


## Left in the info panel: the animation from the FLC, else the still image, else nothing.
## The strip holds the frames side by side; a square part is always shown.
func _set_picture(data: UnitData) -> void:
	_anim = null
	var anim_path := data.animation_path()
	if anim_path != "" and data.animation_frame_ms > 0:
		var strip: Texture2D = load(anim_path)
		var side := strip.get_height()               # frames are square
		_anim = AtlasTexture.new()
		_anim.atlas = strip
		_anim.region = Rect2(0, 0, side, side)
		_anim_frames = int(strip.get_width() / float(side))
		_anim_frame_ms = data.animation_frame_ms
		_portrait.texture = _anim
	else:
		var path := data.portrait_path()
		_portrait.texture = load(path) if path != "" else null


## Status text (translation key). "Done" deliberately also shows "waiting":
## the unit is waiting for the next turn. BUILDING, DISABLED … come with their abilities.
func _status_key(unit: UnitState) -> String:
	if not unit.data.is_mobile():
		if Economy.power_rate(unit.unit_id) == 0 and not Economy.WORKERS.has(unit.unit_id):
			return "STATUS_AWAITING"               # storage, connector …: nothing to switch (original "Waiting")
		return "STATUS_POWER_ON" if unit.powered else "STATUS_POWER_OFF"
	if unit.disabled_turns > 0:
		return "STATUS_DISABLED"
	if is_moving.is_valid() and is_moving.call(unit):
		return "STATUS_MOVING"
	if unit.attack_target:
		return "STATUS_ATTACKING"
	match unit.order:
		UnitState.Order.BUILDING, UnitState.Order.BUILD_DONE:
			return "STATUS_BUILDING"
		UnitState.Order.AUTO_SURVEY:
			return "STATUS_SURVEYING"
		UnitState.Order.CLEARING:
			return "STATUS_CLEARING"
		UnitState.Order.SENTRY:
			return "STATUS_SENTRY"
	return "STATUS_AWAITING"


## Set the status; if the (translated) text does not fit the width, the font gets smaller
## (the original texts are partly long, e.g. "AUF WACHPOSTEN", "ENERGIE ACTIVÉE").
func _set_status(key: String) -> void:
	var text := tr(key)
	if text == _status_shown:
		return                                     # unchanged (also checked after a language change)
	_status_shown = text
	_status.text = key
	var settings := _status.label_settings
	var size := STATUS_FONT_SIZE
	while size > 14 and settings.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > _status.size.x:
		size -= 1
	settings.font_size = size


## Fill the four rows by the rules of the original, plus the status.
func _update_rows() -> void:
	var unit := _selected
	_set_status(_status_key(unit))
	var d := unit.data
	# 1: hit points, one icon per 4 points
	_rows[0].set_row("ROW_HITS", "hits", unit.hit_points, d.hit_points, 4)
	# 2: ammo for armed units, else cargo
	if d.weapon:
		_rows[1].set_row("ROW_AMMO", "ammo", unit.ammo, d.weapon.ammo)
	elif d.storage > 0:
		var icon := d.cargo_type if d.cargo_type != "" else "raw"           # raw material, fuel, gold
		_rows[1].set_row("ROW_CARGO", icon, unit.cargo, d.storage, 10)
	else:
		_rows[1].clear()
	# 3: movement – text with half points ("4,5/7"), icons for whole points
	if d.movement:
		var points := unit.moves_left / Pathfinder.STRAIGHT
		_rows[2].set_row("ROW_SPEED", "speed", points, d.movement.points, 1,
				"%s/%d" % [_points_text(unit.moves_left), d.movement.points])
	else:
		_rows[2].clear()
	# 4: shots still possible this turn (moving and ammo limit them)
	if d.weapon:
		_rows[3].set_row("ROW_SHOTS", "shots", unit.shots, d.weapon.shots)
	else:
		_rows[3].clear()
	if not d.is_mobile():
		_update_building_rows(unit)


## Own buildings also show values of their network (original GameManager_DrawInfoDisplay):
##   with workers            housing:     2 teams · 3 total (provided) · 4 usage (in the network)
##                           consumer:    2 usage · 3 total (need in the network) – instead of power
##   no storage, with power  power plant: 2 energy · 3 total (output) · 4 usage (in the network)
##                           consumer:    2 usage · 3 total (consumption in the network)
##   with storage (raw material/fuel/gold): 3 total = stock of all storages of this kind in the network
func _update_building_rows(unit: UnitState) -> void:
	var group: Array = own_complex.call(unit) if own_complex.is_valid() else []
	if group.is_empty():
		return
	var d := unit.data
	var rate := Economy.power_rate(unit.unit_id)
	var workers: int = Economy.WORKERS.get(unit.unit_id, 0)
	if unit.unit_id == MatchState.ECO_SPHERE and team_score.is_valid():   # original DrawInfoDisplayType3
		var score: Array = team_score.call(unit.team)
		var per_icon := maxi(1, (maxi(score[1], 10) + 14) / 15)
		_rows[1].set_row("ROW_POINTS", "work", unit.points, maxi(unit.points, 1), per_icon, str(unit.points))
		_rows[2].set_row("ROW_TOTAL", "work", score[0], maxi(score[1], 1), per_icon)
	elif workers != 0:                               # workers instead of power (original DrawInfoDisplayType1)
		var info := Economy.worker_info(group, unit)
		if workers > 0:
			_rows[1].set_row("ROW_TEAMS", "work", info.own[0], info.own[1])
			_rows[2].set_row("ROW_TOTAL", "work", info.made[0], info.made[1])
			_rows[3].set_row("ROW_USAGE", "work", info.used[0], info.used[1])
		else:
			_rows[1].set_row("ROW_USAGE", "work", info.own[0], info.own[1])
			_rows[2].set_row("ROW_TOTAL", "work", info.used[0], info.used[1])
	elif d.storage == 0 and rate != 0:
		var power := Economy.power_info(group, unit)
		if rate > 0:
			_rows[1].set_row("ROW_POWER", "power", power.own[0], power.own[1])
			_rows[2].set_row("ROW_TOTAL", "power", power.made[0], power.made[1])
			_rows[3].set_row("ROW_USAGE", "power", power.used[0], power.used[1])
		else:
			_rows[1].set_row("ROW_USAGE", "power", power.own[0], power.own[1])
			_rows[2].set_row("ROW_TOTAL", "power", power.used[0], power.used[1])
		if unit.unit_id == Construction.LAUNCH_PAD and team_satellite.is_valid():   # not in the original
			var turns: int = team_satellite.call(unit.team)
			if turns > 0:                            # remaining time of the satellite, fuel icons per turn
				_rows[3].set_row("ROW_SATELLITE", "fuel", turns, UnitDatabase.get_unit(Construction.ROCKET).turns_to_build)
			else:
				_rows[3].clear()
		if unit.unit_id == Economy.REFINERY and team_credits.is_valid():   # not in the original: credit
			var credits: int = team_credits.call(unit.team)
			_rows[3].set_row("ROW_CREDIT", "gold", credits, maxi(credits, 1), maxi(1, ceili(credits / 25.0)), str(credits))
	elif d.storage > 0 and d.cargo_type in ["raw", "fuel", "gold"]:
		var capacity := 0
		for other: UnitState in group:
			if other.data.cargo_type == d.cargo_type:
				capacity += other.data.storage
		_rows[2].set_row("ROW_TOTAL", d.cargo_type, Economy.stored(group, d.cargo_type), capacity, 10)


## Quarter points as text: 14 -> "3,5", 28 -> "7"
func _points_text(quarters: int) -> String:
	var value := quarters / float(Pathfinder.STRAIGHT)
	var text := str(int(value)) if is_equal_approx(value, roundf(value)) else "%.1f" % value
	return text.replace(".", ",") if TranslationServer.get_locale().begins_with("de") else text


## Smoothly show or hide the info panel (slides up out of the name bar).
func _show_panel(on: bool) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if on:
		if not _panel.visible:
			_panel.position.y = _panel_y + SLIDE
			_panel.modulate.a = 0.0
			_panel.show()
		_tween.tween_property(_panel, "position:y", _panel_y, FADE_TIME)
		_tween.tween_property(_panel, "modulate:a", 1.0, FADE_TIME)
	else:
		_tween.tween_property(_panel, "position:y", _panel_y + SLIDE, FADE_TIME)
		_tween.tween_property(_panel, "modulate:a", 0.0, FADE_TIME)
		_tween.chain().tween_callback(_panel.hide)
