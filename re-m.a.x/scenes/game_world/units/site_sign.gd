class_name SiteSign
extends Label
## Sign on a finished construction site as in the original (DrawMap_RenderNamesDisplay):
## "New mine available" – pulsing green, black outline, wrapped and centred in the
## building's area. Set the look (font, colour, outline) in site_sign.tscn; the font
## has a fixed size in map pixels and is zoomed with the map (Godot draws it sharp).

## Not preload: the scene depends on this script – that would make a cycle ("Parse Error: Busy")
const SCENE_PATH := "res://scenes/game_world/units/site_sign.tscn"

## Font size per building size in cells (1×1, 2×2)
@export var font_sizes: Array[int] = [10, 20]
## Pulsing: this bright at the darkest point (1 = colour from LabelSettings)
@export_range(0.0, 1.0) var dim := 0.4
@export var pulse_time := 1.0              # seconds for one dark → bright → dark


static func create(sign_text: String, cells: int) -> SiteSign:
	var sign: SiteSign = load(SCENE_PATH).instantiate()
	sign.text = sign_text
	var side := Unit.FRAME_SIZE * cells
	sign.size = Vector2(side, side)
	sign.position = -sign.size / 2                 # centred on the construction site node
	sign.label_settings = sign.label_settings.duplicate()
	sign.label_settings.font_size = sign.font_sizes[clampi(cells - 1, 0, sign.font_sizes.size() - 1)]
	return sign


func _process(_delta: float) -> void:
	var t := (sin(Time.get_ticks_msec() / 1000.0 * TAU / pulse_time) + 1.0) / 2.0
	var v := lerpf(dim, 1.0, t)
	self_modulate = Color(v, v, v)                 # the outline stays black
