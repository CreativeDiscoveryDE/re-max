class_name SeenBuildings
extends Node2D
## Seen buildings in the fog (game aid, Settings.seen_buildings): when an enemy building
## disappears from sight, its last image stays dark until the spot is seen again.
## Remembered in Visibility (also in the save game), only shown here. The node itself is the
## drawing layer (below the units, above the construction sites).

const SEEN_TINT := Color(0.55, 0.55, 0.55, 0.85)   # remembered building: darker and slightly translucent
var _nodes := {}                    # uid -> Node2D

@onready var _layer: UnitLayer = get_parent()
var _match: MatchState:
	get:
		return _layer.match_state


## Game aid on or off: remembering always happens, so switching it on has lost nothing.
func update_option() -> void:
	visible = Settings.seen_buildings


## Loaded save game: show remembered buildings. Known ones from older saves are added.
func restore() -> void:
	var visibility := _match.visibility
	for unit: UnitState in visibility.known_units(_layer.player_team):
		if not visibility.remembered(_layer.player_team).has(unit.uid):
			update(unit)
	for uid: int in _nodes.keys():            # (already created while loading)
		_remove_node(uid)
	var memory := visibility.remembered(_layer.player_team)
	for uid: int in memory.keys():
		if visibility.covers_entry(_layer.player_team, memory[uid]):
			visibility.forget(_layer.player_team, uid)
		else:
			_add_node(uid, memory[uid])


## A building leaves sight: show it as a memory. If it comes into sight: memory gone.
func update(state: UnitState) -> void:
	if not Visibility.remembers(state):
		return
	var visibility := _match.visibility
	if visibility.sees(_layer.player_team, state):
		visibility.forget(_layer.player_team, state.uid)
		_remove_node(state.uid)
	elif state in _match.units:                # (destroyed: if it was seen while that happened, it is simply gone)
		var entry := visibility.remember(_layer.player_team, state, _layer.view_of(state).inactive_frames())
		_remove_node(state.uid)
		_add_node(state.uid, entry)


## Cells newly in sight: if nothing stands on a remembered spot any more, the memory is wrong.
func on_coverage_changed(team: int) -> void:
	if team != _layer.player_team:
		return
	var visibility := _match.visibility
	var memory := visibility.remembered(_layer.player_team)
	for uid: int in memory.keys():
		if visibility.covers_entry(_layer.player_team, memory[uid]):
			visibility.forget(_layer.player_team, uid)
			_remove_node(uid)


func _add_node(uid: int, entry: Dictionary) -> void:
	var data := UnitDatabase.get_unit(entry.id)
	var node := Node2D.new()
	node.position = _match.map.cell_center(entry.cell, data.size)
	var cell_px := data.sprite_cell if data.sprite_cell > 0 else Unit.FRAME_SIZE * data.size
	if data.slab != "":
		var slab_px := Unit.FRAME_SIZE * (2 if data.slab == "large" else 1)
		var slab := _sprite(load("res://assets/units/slabs/%s_slab.png" % data.slab), slab_px, 0)
		slab.frame = absi(hash(entry.cell)) % (slab.hframes * slab.vframes)
		slab.modulate = SEEN_TINT
		node.add_child(slab)
	var material := Unit.team_material(data, entry.team)   # the shader colours by itself, modulate does not count there
	material.set_shader_parameter("tint", SEEN_TINT)
	var body := _sprite(load(data.sprite_path()), cell_px, entry.frame)
	body.material = material
	node.add_child(body)
	if entry.turret >= 0:
		var turret := _sprite(load(data.sprite_path()), cell_px, entry.turret)
		turret.material = material
		if data.turret_offsets.size() == 8:
			turret.position = data.turret_offsets[entry.facing]
		node.add_child(turret)
	add_child(node)
	_nodes[uid] = node


func _sprite(texture: Texture2D, cell_px: int, frame: int) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.hframes = maxi(1, int(texture.get_width() / float(cell_px)))
	sprite.vframes = maxi(1, int(texture.get_height() / float(cell_px)))
	sprite.frame = mini(frame, sprite.hframes * sprite.vframes - 1)
	return sprite


func _remove_node(uid: int) -> void:
	if _nodes.has(uid):
		_nodes[uid].queue_free()
		_nodes.erase(uid)
