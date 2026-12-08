class_name UnitSound
extends Resource
## One sound of a unit: WAV file + volume as in the original (SOUNDVOL, 0–100).
## The WAVs are not normalised – only with this volume do they sound right.
## Driving and idle sounds have built-in loop points (start-up, then loop).

const DIR := "res://assets/units/sounds/"

@export var file := ""               # e.g. "survy5.wav"
@export_range(0, 100) var volume := 60


## Loads the sound. null (with a warning) if the file is not in the project yet.
func get_stream() -> AudioStream:
	var path := DIR + file
	if not ResourceLoader.exists(path):
		push_warning("Sound fehlt im Projekt: " + path)
		return null
	return load(path)


## Does the file lie in the project?
func exists() -> bool:
	return ResourceLoader.exists(DIR + file)


func volume_db() -> float:
	return linear_to_db(volume / 100.0)
