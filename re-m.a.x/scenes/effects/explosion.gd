class_name Explosion
extends Sprite2D
## One-off explosion: plays the frames of a sheet (original HITEXPLD, LNDEXPLD …),
## plus a sound, then it deletes itself.
##
## Usage:  Explosion.spawn(parent, Explosion.HIT, position, sound)
##               await boom.finished   (for whoever wants to wait for the end of the frames)

## All frames have been played (the sound may still fade out)
signal finished

const HIT := ["res://assets/effects/hit_explosion.png", 64]          # hit
const LAND := ["res://assets/effects/land_explosion.png", 128]       # vehicle destroyed
const FRAME_TIME := 0.06


## kind: HIT or LAND. sound may be null.
@warning_ignore("integer_division")
static func spawn(parent: Node, kind: Array, at: Vector2, sound: UnitSound) -> Explosion:
	var boom := Explosion.new()
	boom.texture = load(kind[0])
	boom.hframes = maxi(1, boom.texture.get_width() / kind[1])
	boom.vframes = maxi(1, boom.texture.get_height() / kind[1])
	boom.position = at
	boom.z_index = 3                           # above the units, also above aircraft
	parent.add_child(boom)
	if sound and sound.get_stream():
		var player := AudioStreamPlayer2D.new()
		player.name = "Sound"
		player.stream = sound.get_stream()
		player.volume_db = sound.volume_db()
		player.bus = &"SFX"
		player.max_distance = 3000.0           # as with the units (unit.tscn)
		player.attenuation = 0.6
		boom.add_child(player)
		player.play()
	boom._play()
	return boom


func _play() -> void:
	for i in hframes * vframes:
		frame = i
		await get_tree().create_timer(FRAME_TIME).timeout
	hide()
	finished.emit()
	var player := get_node_or_null("Sound") as AudioStreamPlayer2D
	if player and player.playing:
		await player.finished                  # let the sound fade out
	queue_free()
