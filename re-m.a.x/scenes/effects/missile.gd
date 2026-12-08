class_name Missile
extends Sprite2D
## Missile that flies from the shooter to the target (original ROCKET/TORPEDO with AirPath): straight line,
## one cell per CELL_TIME, image in one of 16 directions. It leaves smoke or bubbles behind
## (original RKTSMOKE/TRPBUBLE: three puffs per cell that play once).
##
## Usage:  await Missile.launch(parent, "rocket", from, to).arrived

## Arrived at the target (the missile is already gone then – the impact is up to the caller)
signal arrived

const KINDS := {
	"rocket": ["res://assets/effects/rocket.png", "res://assets/effects/rocket_smoke.png"],
	"torpedo": ["res://assets/effects/torpedo.png", "res://assets/effects/torpedo_bubbles.png"],
}
const FRAME_SIZE := 64
const CELL_TIME := 0.04                 # seconds per cell (original: one cell per tick)
const TRAIL_PER_CELL := 3               # puffs per cell
const TRAIL_FRAME_TIME := 0.06


static func launch(parent: Node, kind: String, from: Vector2, to: Vector2) -> Missile:
	var missile := Missile.new()
	missile.texture = load(KINDS[kind][0])
	missile.hframes = maxi(1, int(missile.texture.get_width() / float(FRAME_SIZE)))
	missile.vframes = maxi(1, int(missile.texture.get_height() / float(FRAME_SIZE)))
	var d := to - from
	missile.frame = posmod(roundi(atan2(d.x, -d.y) / (TAU / 16)), 16)   # 0 = north, clockwise
	missile.position = from
	missile.z_index = 5                    # above units and aircraft
	parent.add_child(missile)
	missile._fly(load(KINDS[kind][1]), from, to)
	return missile


func _fly(trail: Texture2D, from: Vector2, to: Vector2) -> void:
	var cells := from.distance_to(to) / FRAME_SIZE
	var steps := maxi(1, ceili(cells * TRAIL_PER_CELL))
	var step_time := cells * CELL_TIME / steps
	for i in range(1, steps + 1):
		_puff(trail)
		position = from.lerp(to, float(i) / steps)
		await get_tree().create_timer(step_time).timeout
	arrived.emit()
	queue_free()


## A puff at the current spot that plays once and disappears.
func _puff(trail: Texture2D) -> void:
	var puff := Sprite2D.new()
	puff.texture = trail
	puff.hframes = maxi(1, int(trail.get_width() / float(FRAME_SIZE)))
	puff.vframes = maxi(1, int(trail.get_height() / float(FRAME_SIZE)))
	puff.position = position
	puff.z_index = z_index - 1
	get_parent().add_child(puff)
	var tween := puff.create_tween()
	for f in range(1, puff.hframes * puff.vframes):
		tween.tween_interval(TRAIL_FRAME_TIME)
		tween.tween_property(puff, "frame", f, 0.0)
	tween.tween_interval(TRAIL_FRAME_TIME)
	tween.tween_callback(puff.queue_free)
