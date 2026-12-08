class_name BuildStats
extends Control
## Stats panel in the build menu as in the original (UnitStats_DrawStats): per row a number (yellow), label
## and a row of icons, separated by a red line. Order of the original:
##   military (attack, shots, range, ammo) · cargo · production · needs ·
##   armour, hits, scan · speed · cost
## Sizes in original pixels × 4.5 (that is the size of the background).

const SCALE := 4.5
const ROW_HEIGHT := 19 * SCALE
const NUMBER_RIGHT := 24 * SCALE           # number ends here (right-aligned)
const LABEL_X := 28 * SCALE
const ICONS_X := 76 * SCALE
const GROUP := 5                           # icons in groups of five
const NUMBER_COLOR := Color(1.0, 0.85, 0.2)
const LABEL_COLOR := Color(0.91, 0.86, 0.75)
const LINE_COLOR := Color(0.6, 0.1, 0.06)
const FONT := preload("res://assets/fonts/RobotoSlab-VariableFont_wght.ttf")
const FONT_SIZE := 36
const ICON_DIR := "res://scenes/build_menu/img/"
## The original shows cargo only for these (UnitStats_DrawCargo) – not e.g. for the mine
const CARGO_UNITS := ["storage_unit", "fuel_tank", "gold_vault", "supply_truck", "fuel_truck",
		"gold_truck", "cargo_ship", "constructor", "engineer"]
const CARGO_ICONS := {"raw": "I_RAW", "fuel": "I_FUEL", "gold": "I_GOLD"}

var _rows: Array[Array] = []               # per row [number, label, [[icon, count], …], line]
## Keep the loaded icons – loaded only in _draw, they would already be freed before drawing
var _textures := {}


## Show the stats of this building (or unit).
@warning_ignore("integer_division")
func show_unit(data: UnitData) -> void:
	_rows.clear()
	if data.weapon:
		_add(data.weapon.attack, "STAT_ATTACK", [["I_HRDATK", data.weapon.attack]])
		_add(data.weapon.shots, "STAT_SHOTS", [["I_SHOTS", data.weapon.shots]])
		_add(data.weapon.range, "STAT_RANGE", [["I_RANGE", data.weapon.range]])
		_add(data.weapon.ammo, "STAT_AMMO", [["I_AMMO", data.weapon.ammo]])
	if data.storage > 0 and data.id in CARGO_UNITS:
		_add(data.storage, "STAT_CARGO", [[CARGO_ICONS.get(data.cargo_type, "I_RAW"), data.storage / 10]])
	var power := Economy.power_rate(data.id)
	var workers: int = Economy.WORKERS.get(data.id, 0)
	if power > 0:
		_add(power, "STAT_PRODUCES", [["I_POWER", power]])
	if workers > 0:                                # housing: provides workers
		_add(workers, "STAT_PRODUCES", [["I_LIFE", workers]])
	var uses: Array = []
	var raw_use := Construction.raw_per_turn(data.id, 1)
	if raw_use > 0:
		uses.append(["I_RAW", raw_use])
	if Economy.PLANTS.has(data.id):
		uses.append(["I_FUEL", Economy.PLANTS[data.id][0]])
	if data.id == Construction.LAUNCH_PAD:          # per turn while building a rocket
		uses.append(["I_FUEL", Economy.ROCKET_FUEL])
		uses.append(["I_GOLD", Economy.ROCKET_GOLD])
	if power < 0:
		uses.append(["I_POWER", -power])
	if workers < 0:
		uses.append(["I_LIFE", -workers])
	if not uses.is_empty():
		_add(0, "STAT_USES", uses)
	_add(data.armor, "STAT_ARMOR", [["I_ARMOR", data.armor]])
	_add(data.hit_points, "STAT_HITS", [["I_HITS", data.hit_points]])
	_add(data.scan, "STAT_SCAN", [["I_SCAN", data.scan]])
	if data.movement:
		_add(data.movement.points, "STAT_SPEED", [["I_SPEED", data.movement.points]])
	var cost := Construction.build_cost(data)
	if data.id == Construction.ROCKET:             # plus fuel and gold from the network (not in the original)
		_add(cost, "ECO_RAW", [["I_RAW", cost]])
		_add(Economy.ROCKET_FUEL * data.turns_to_build, "ECO_FUEL", [["I_FUEL", Economy.ROCKET_FUEL * data.turns_to_build]])
		var gold := Economy.ROCKET_GOLD * data.turns_to_build
		_rows.append([gold, "ECO_GOLD", [["I_GOLD", gold]], false])
	else:
		_rows.append([cost, "STAT_COST", [["I_RAW", cost]], false])   # last row without a line
	queue_redraw()


## Clear the panel (nothing chosen).
func clear() -> void:
	_rows.clear()
	queue_redraw()


## Row (0 = top) with this label, -1 = does not exist (the upgrade menu aligns to it).
func row_of(label_key: String) -> int:
	for i in _rows.size():
		if _rows[i][1] == label_key:
			return i
	return -1


func _add(value: int, label_key: String, icons: Array) -> void:
	var count := 0
	for icon: Array in icons:
		count += icon[1]
	if count > 0 or value > 0:
		_rows.append([value, label_key, icons, true])


func _draw() -> void:
	for i in _rows.size():
		var row: Array = _rows[i]
		var top := i * ROW_HEIGHT
		var baseline := top + (ROW_HEIGHT + FONT_SIZE * 0.7) / 2
		if row[0] > 0:
			var text := str(row[0])
			var w := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
			draw_string_outline(FONT, Vector2(NUMBER_RIGHT - w, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, Color.BLACK)
			draw_string(FONT, Vector2(NUMBER_RIGHT - w, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, NUMBER_COLOR)
		draw_string(FONT, Vector2(LABEL_X, baseline), tr(row[1]), HORIZONTAL_ALIGNMENT_LEFT, ICONS_X - LABEL_X, FONT_SIZE, LABEL_COLOR)
		_draw_icons(row[2], top)
		if row[3]:
			draw_line(Vector2(2 * SCALE, top + 18 * SCALE), Vector2(size.x - 2 * SCALE, top + 18 * SCALE), LINE_COLOR, SCALE)


## Icons of a row side by side, in groups of five; if there is not enough room they move
## together and overlap (as in the original).
func _draw_icons(icons: Array, top: float) -> void:
	var textures: Array[Texture2D] = []
	for icon: Array in icons:
		if not _textures.has(icon[0]):
			_textures[icon[0]] = load(ICON_DIR + icon[0] + ".png")
		var texture: Texture2D = _textures[icon[0]]
		for n in icon[1]:
			textures.append(texture)
	if textures.is_empty():
		return
	var width := size.x - ICONS_X - 2 * SCALE
	var icon_w := float(textures[0].get_width())
	var groups := ceili(textures.size() / float(GROUP))
	var gap := icon_w * 0.4                     # between the groups
	var step := icon_w
	if textures.size() > 1:
		step = minf(icon_w, (width - icon_w - (groups - 1) * gap) / (textures.size() - 1))
		if step < 2.0:                          # very many: groups without spacing
			gap = 0.0
			step = maxf(1.0, (width - icon_w) / (textures.size() - 1))
	var x := ICONS_X
	for i in textures.size():
		if i > 0:
			x += step + (gap if i % GROUP == 0 else 0.0)
		var texture := textures[i]
		draw_texture(texture, Vector2(x, top + (ROW_HEIGHT - texture.get_height()) / 2))
