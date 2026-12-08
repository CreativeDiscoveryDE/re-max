class_name StatRow
extends Control
## One row in the info panel as in the original:  "16/16  HITS  ♦♦♦♦"
##   Number:   green, from ≤ 50 % yellow, from ≤ 25 % red
##   Icons:    one per "factor" points, at most 25; used points as an empty icon;
##             in groups of five, overlapping when short of room (as in the original)
## Rules from the reconstructed original (klei1984/max, GameManager_DrawInfoDisplayRow).

const ICON_DIR := "res://scenes/game_world/hud/unit_info/icons/"
const ICON_SCALE := 3.0            # original icons are 5–9 px in size
const MAX_ICONS := 25
const GROUP_GAP := 6.0             # spacing between groups of five
const VALUE_WIDTH := 140.0            # room for "100/200" (building in a network)
const LABEL_WIDTH := 140.0
const ICON_GAP := 14.0             # spacing between label and icons
const GREEN := Color(0.3, 0.9, 0.3)
const YELLOW := Color(0.95, 0.85, 0.2)
const RED := Color(0.95, 0.25, 0.2)
const LINE_COLOR := Color(0.45, 0.12, 0.08)   # divider (original: dark red)
const STAT_LABEL := preload("res://resources/themes/hud_stat_label.tres")

## Draw a divider below the row (off for the last row)
@export var separator := true

var _value_label := Label.new()
var _name_label := Label.new()
var _icon_full: Texture2D
var _icon_empty: Texture2D
var _filled := 0
var _total := 0
var _settings := {}            # colour -> LabelSettings (created once)


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST     # scale icons up pixel-sharp
	for label in [_value_label, _name_label]:
		label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR   # font smooth
		label.label_settings = STAT_LABEL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.clip_text = true
		add_child(label)
	_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	resized.connect(_layout)
	_layout()
	clear()


## Clear the row (the unit does not have this value – in the original the row stays empty).
func clear() -> void:
	_value_label.text = ""
	_name_label.text = ""
	_total = 0
	queue_redraw()


## label_key: translation, icon: file name without extension (e.g. "speed"),
## current/base: value now/maximum, factor: points per icon (before the limit of 25).
func set_row(label_key: String, icon: String, current: int, base: int, factor := 1, text := "") -> void:
	if base <= 0 or factor <= 0:
		clear()
		return
	current = clampi(current, 0, base)
	var color := GREEN
	if current <= base / 4.0:
		color = RED
	elif current <= base / 2.0:
		color = YELLOW
	if icon == "hits":                          # hit points also switch the icon
		icon = "hits_r" if color == RED else ("hits_y" if color == YELLOW else "hits_b")

	_value_label.text = text if text != "" else "%d/%d" % [current, base]
	_value_label.label_settings = _colored(color)
	_name_label.text = tr(label_key)

	if ceili(float(base) / factor) > MAX_ICONS:
		factor = ceili(float(base) / MAX_ICONS)
	_filled = ceili(float(current) / factor)
	_total = ceili(float(base) / factor)
	_icon_full = load(ICON_DIR + icon + ".png")
	_icon_empty = load(ICON_DIR + icon + "_empty.png")
	queue_redraw()


func _layout() -> void:
	_value_label.position = Vector2.ZERO
	_value_label.size = Vector2(VALUE_WIDTH, size.y)
	_name_label.position = Vector2(VALUE_WIDTH + 14, 0)
	_name_label.size = Vector2(LABEL_WIDTH, size.y)
	queue_redraw()


func _draw() -> void:
	if separator:
		draw_line(Vector2(0, size.y - 1), Vector2(size.x, size.y - 1), LINE_COLOR, 2.0)
	if _total == 0 or _icon_full == null:
		return
	var icon_size := _icon_full.get_size() * ICON_SCALE
	var area_x := VALUE_WIDTH + 14 + LABEL_WIDTH + ICON_GAP
	var area_w := size.x - area_x
	var gaps := floorf((_total - 1) / 5.0) * GROUP_GAP
	# normally 2 px apart; if there is not enough room the icons move together (overlap)
	var step := icon_size.x + 2.0
	if _total > 1 and _total * step + gaps > area_w:
		step = (area_w - icon_size.x - gaps) / (_total - 1)
	var y := (size.y - icon_size.y) / 2.0
	for i in _total:
		var x := area_x + i * step + floorf(i / 5.0) * GROUP_GAP
		var tex := _icon_full if i < _filled else _icon_empty
		draw_texture_rect(tex, Rect2(Vector2(x, y), icon_size), false)


## LabelSettings in another colour (a copy, so the shared file stays unchanged).
func _colored(color: Color) -> LabelSettings:
	if not _settings.has(color):
		var settings: LabelSettings = STAT_LABEL.duplicate()
		settings.font_color = color
		_settings[color] = settings
	return _settings[color]
