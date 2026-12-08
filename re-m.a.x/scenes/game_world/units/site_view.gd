class_name SiteView
extends Node2D
## Construction sites on the map (original: tape, cones and slab as units of their own): cones and tape, the
## growing concrete slab, the sign "New … available" at the finished building or the factory and
## tape and cones of the clearing bulldozer. The node itself is the drawing layer (below the units).

const LARGE_TAPE := preload("res://assets/ui/tapes/large_tape.png")
const SMALL_TAPE := preload("res://assets/ui/tapes/small_tape.png")
const LARGE_CONES := preload("res://assets/ui/tapes/large_cones.png")
const SMALL_CONES := preload("res://assets/ui/tapes/small_cones.png")
var nodes := {}                          # builder -> Node2D of its construction site

@onready var _layer: UnitLayer = get_parent()
var _match: MatchState:
	get:
		return _layer.match_state


## Show or remove a builder's construction site (original: tape and cones as units of their own
## LRGTAPE/LRGCONES – on water and shore without cones). Buildings with a concrete slab get it
## right at the start of construction (original PrepareConstructionSite); newly started (fresh) it grows,
## for the constructor only once it stands in the middle. When the building is finished it is not
## drawn yet – only the sign "New … available" (own team); it becomes active and visible
## when the builder drives out.
func update(state: UnitState, fresh := false) -> void:
	if nodes.has(state):
		fresh = false                          # the construction site already existed – just rebuild it
		nodes[state].queue_free()
		nodes.erase(state)
	if Construction.is_factory(state.unit_id):
		_add_factory_sign(state)
		return
	if state.order == UnitState.Order.CLEARING and state.clear_size > 0 and state in _match.units:
		_add_clearing(state, state.clear_site, state.clear_size)   # original StartClearing: tape and cones
		return
	var building := state.at_site()
	if not building or state.build_site == Construction.NO_SITE or state not in _match.units:
		return
	var data := UnitDatabase.get_unit(state.build_unit)
	var size := 1 if state.build_path else data.size
	var node := Node2D.new()
	node.position = _match.map.cell_center(state.build_site, size)
	if data.slab != "":
		var texture: Texture2D = load("res://assets/units/slabs/%s_slab.png" % data.slab)
		var slab := _sprite(texture, maxi(1, int(texture.get_width() / float(Unit.FRAME_SIZE * size))), 0)
		slab.vframes = maxi(1, int(texture.get_height() / float(Unit.FRAME_SIZE * size)))
		slab.frame = absi(hash(state.build_site)) % (slab.hframes * slab.vframes)   # like the building later
		node.add_child(slab)
		if fresh and state.order == UnitState.Order.BUILDING:
			_grow_slab(slab, Unit.SLIDE_TIME if size > 1 else 0.0, state.team == _layer.player_team)
	_add_cones_and_tape(node, state.build_site, size)
	if state.order == UnitState.Order.BUILD_DONE and state.team == _layer.player_team:
		var sign := SiteSign.create(tr("SIGN_NEW_UNIT_%d" % data.gender) % tr(data.name_key), size)
		sign.z_index = UnitLayer.AIR_Z + 1                   # above everything as in the original
		node.add_child(sign)
	_show_site(state, node)


## Clearing bulldozer: only tape and cones on the heap.
func _add_clearing(state: UnitState, cell: Vector2i, size: int) -> void:
	var node := Node2D.new()
	node.position = _match.map.cell_center(cell, size)
	_add_cones_and_tape(node, cell, size)
	_show_site(state, node)


## Cones (only on land) and tape of a construction site.
func _add_cones_and_tape(node: Node2D, cell: Vector2i, size: int) -> void:
	if _match.pathfinder.terrain_at(cell) == MapData.Terrain.LAND:   # platform counts as land
		node.add_child(_sprite(LARGE_CONES if size > 1 else SMALL_CONES, 1, 0))
	node.add_child(_sprite(LARGE_TAPE if size > 1 else SMALL_TAPE, 2, 1))   # frame 1: post


func _show_site(state: UnitState, node: Node2D) -> void:
	node.visible = _layer.shown(state)
	add_child(node)
	nodes[state] = node


## Factory with a finished unit: the sign "New … available" above the factory (own team), until
## the unit has been taken out.
func _add_factory_sign(factory: UnitState) -> void:
	if factory.order != UnitState.Order.BUILD_DONE or factory.team != _layer.player_team \
			or factory not in _match.units or factory.unit_id == Construction.LAUNCH_PAD:
		return                                     # launch pad: the rocket stands there visibly, lamps blink green
	var data := UnitDatabase.get_unit(factory.build_unit)
	var node := Node2D.new()
	node.position = _match.map.cell_center(factory.cell, factory.data.size)
	var sign := SiteSign.create(tr("SIGN_NEW_UNIT_%d" % data.gender) % tr(data.name_key), factory.data.size)
	sign.z_index = UnitLayer.AIR_Z + 1
	node.add_child(sign)
	add_child(node)
	nodes[factory] = node


## The concrete slab grows (like Unit.grow), after delay seconds; invisible before.
func _grow_slab(slab: Sprite2D, delay: float, with_sound: bool) -> void:
	slab.scale = Vector2.ZERO
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	if with_sound and is_instance_valid(slab):
		var sound := UnitDatabase.get_default_sound("expand")
		if sound and sound.get_stream():
			var player := AudioStreamPlayer2D.new()
			player.stream = sound.get_stream()
			player.volume_db = sound.volume_db()
			player.bus = &"SFX"
			player.finished.connect(player.queue_free)
			player.position = slab.get_parent().position
			add_child(player)                  # not on the construction site – it is often rebuilt
			player.play()
	for factor in Unit.GROW_STEPS:
		if not is_instance_valid(slab):
			return
		slab.scale = Vector2.ONE * factor
		await get_tree().create_timer(Unit.GROW_STEP_TIME).timeout


func _sprite(texture: Texture2D, hframes: int, frame: int) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.hframes = hframes
	sprite.frame = frame
	return sprite
