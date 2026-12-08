extends Node
## Mouse pointer in the game: the pointer over the map shows what the next click would do
## (move, not possible, attack …). Graphics from MAX.RES, scaled ×3 like the hand.
##
## Trick: every pointer sits on one of Godot's fixed pointer shapes (CURSOR_MOVE …).
## Over the map the "default shape" applies – that is switched here. Over the HUD
## the controls decide their shape themselves (arrow = hand), so the hand stays there
## without anyone having to check where the mouse is right now.
##
## Usage:  Cursors.set_kind(Cursors.Kind.GO)

enum Kind { NORMAL, GO, NO_GO, ATTACK, ATTACK_FAR, SELECT, XFER, PLACE, ACTIVATE, RELOAD, REPAIR, LOAD, STEAL, DISABLE, WAY }

const DIR := "res://assets/ui/cursors/"
const HAND := "res://assets/ui/handpointer_big.png"     # normal pointer (arrow), hotspot top left
const SCALE := 3

## Pointer -> [image, hotspot in the original, Godot pointer shape]
const CURSORS := {
	Kind.GO: ["UNIT_GO", Vector2i(12, 12), Input.CURSOR_MOVE],
	Kind.NO_GO: ["UNIT_NGO", Vector2i(12, 12), Input.CURSOR_FORBIDDEN],
	Kind.ATTACK: ["ENMY_PTR", Vector2i(18, 13), Input.CURSOR_CROSS],
	Kind.ATTACK_FAR: ["PTR_FTRG", Vector2i(18, 13), Input.CURSOR_BUSY],
	Kind.SELECT: ["FRND_PTR", Vector2i(12, 12), Input.CURSOR_POINTING_HAND],
	Kind.XFER: ["FRND_XFR", Vector2i(12, 12), Input.CURSOR_CAN_DROP],   # transfer to this unit
	Kind.PLACE: ["MAP_PTR", Vector2i(12, 12), Input.CURSOR_DRAG],       # build here (original CURSOR_MAP2)
	Kind.ACTIVATE: ["ACTVTPTR", Vector2i(12, 12), Input.CURSOR_VSPLIT], # drive out of the construction site
	Kind.RELOAD: ["PTR_RLD", Vector2i(12, 12), Input.CURSOR_HSPLIT],    # reload this unit
	Kind.REPAIR: ["FRND_FIX", Vector2i(12, 12), Input.CURSOR_FDIAGSIZE], # repair this unit
	Kind.LOAD: ["FRND_LOD", Vector2i(12, 12), Input.CURSOR_BDIAGSIZE],  # load this unit
	Kind.STEAL: ["STEALPTR", Vector2i(18, 13), Input.CURSOR_IBEAM],     # infiltrator: steal
	Kind.DISABLE: ["DISBLPTR", Vector2i(18, 13), Input.CURSOR_WAIT],    # infiltrator: disable
	Kind.WAY: ["WAY_PTR", Vector2i(12, 12), Input.CURSOR_VSIZE],        # Shift: only show the path
}

var current := Kind.NORMAL
var _attack_bar := Vector3i(-1, -1, -1)  # bar drawn last (rest, damage, full)
var _chance := {Kind.STEAL: -1, Kind.DISABLE: -1}   # chance of success drawn last


func _ready() -> void:
	if not ResourceLoader.exists(HAND):            # original files are still missing (setup dialog)
		return
	# The hand is not set in project.godot (display/mouse_cursor/custom_image): the engine loads
	# that pointer before the autoloads, i.e. before OriginalPack has loaded the package.
	Input.set_custom_mouse_cursor(load(HAND).get_image(), Input.CURSOR_ARROW)
	for kind: Kind in CURSORS:
		_apply(kind, _base_image(kind))


func _base_image(kind: Kind) -> Image:
	return load(DIR + CURSORS[kind][0] + ".png").get_image()


## Scale the image up and set it as the pointer of the matching Godot shape.
func _apply(kind: Kind, image: Image) -> void:
	var entry: Array = CURSORS[kind]
	image.resize(image.get_width() * SCALE, image.get_height() * SCALE, Image.INTERPOLATE_NEAREST)
	Input.set_custom_mouse_cursor(image, entry[2], Vector2(entry[1] * SCALE))


## Attack pointer with a bar as in the original (Cursor_DrawAttackPowerCursor): 35 pixels wide,
## green = hits the target still has afterwards, red = what this shot takes off.
@warning_ignore("integer_division")
func show_attack(target_hits: int, damage: int, target_max_hits: int) -> void:
	var bar := Vector3i(target_hits, damage, target_max_hits)
	if bar != _attack_bar:
		_attack_bar = bar
		var image := _base_image(Kind.ATTACK)
		image.convert(Image.FORMAT_RGBA8)
		damage = mini(damage, target_hits)
		var rest := (target_hits - damage) * 35 / target_max_hits
		var hit := target_hits * 35 / target_max_hits - rest
		var origin := Vector2i(0, 28)                  # at the bottom of the pointer (hotspot - 18, + 15)
		image.fill_rect(Rect2i(origin, Vector2i(37, 5)), Color.BLACK)
		image.fill_rect(Rect2i(origin + Vector2i(1, 1), Vector2i(35, 3)), Color.TRANSPARENT)
		image.fill_rect(Rect2i(origin + Vector2i(1, 1), Vector2i(rest, 3)), Color(0, 1, 0))
		image.fill_rect(Rect2i(origin + Vector2i(1 + rest, 1), Vector2i(hit, 3)), Color(1, 0, 0))
		_apply(Kind.ATTACK, image)
		current = Kind.NORMAL                          # set the shape again so that the image takes effect
	set_kind(Kind.ATTACK)


## Steal/disable with a bar as in the original (Cursor_DrawStealthActionChanceCursor): 35 pixels = 100 %.
@warning_ignore("integer_division")
func show_chance(kind: Kind, percent: int) -> void:
	if percent != _chance[kind]:
		_chance[kind] = percent
		var image := _base_image(kind)
		image.convert(Image.FORMAT_RGBA8)
		var origin := Vector2i(0, 27)
		image.fill_rect(Rect2i(origin, Vector2i(37, 5)), Color.BLACK)
		image.fill_rect(Rect2i(origin + Vector2i(1, 1), Vector2i(35, 3)), Color.TRANSPARENT)
		image.fill_rect(Rect2i(origin + Vector2i(1, 1), Vector2i(percent * 35 / 100, 3)), Color(0, 1, 0))
		_apply(kind, image)
		current = Kind.NORMAL                          # set the shape again so that the image takes effect
	set_kind(kind)


## Switch the pointer over the map (NORMAL = hand).
func set_kind(kind: Kind) -> void:
	if kind == current:
		return
	current = kind
	Input.set_default_cursor_shape(Input.CURSOR_ARROW if kind == Kind.NORMAL else CURSORS[kind][2])
