class_name RubbleLayer
extends Node2D
## Draws the scrap of the match (below the units). Every heap is a sprite with a
## random image from SMLRUBLE / LRGRUBLE and a shadow as in the original.

const SHEETS := {
	1: ["res://assets/units/rubble/small_rubble", 64],
	2: ["res://assets/units/rubble/large_rubble", 128],
}

var _match: MatchState
var _sprites := {}                     # Rubble -> Node2D


func setup(match_state: MatchState) -> void:
	_match = match_state
	_match.rubble_added.connect(_on_rubble_added)
	_match.rubble_removed.connect(_on_rubble_removed)


func _on_rubble_added(pile: Rubble) -> void:
	var sheet: Array = SHEETS[pile.size]
	var node := Node2D.new()
	node.position = _match.map.cell_center(pile.cell, pile.size)
	var shadow := _sprite(sheet[0] + "_shadow.png", sheet[1] + Unit.FRAME_SIZE, pile.variant)
	shadow.modulate = Color(1, 1, 1, 0.45)
	node.add_child(shadow)
	node.add_child(_sprite(sheet[0] + ".png", sheet[1], pile.variant))
	add_child(node)
	_sprites[pile] = node


func _on_rubble_removed(pile: Rubble) -> void:
	if _sprites.has(pile):
		_sprites[pile].queue_free()
		_sprites.erase(pile)


@warning_ignore("integer_division")
func _sprite(path: String, cell_px: int, frame: int) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = load(path)
	sprite.hframes = maxi(1, sprite.texture.get_width() / cell_px)
	sprite.frame = mini(frame, sprite.hframes - 1)
	return sprite
