class_name GameMusic
extends AudioStreamPlayer
## Music in the game as in the original (SoundManager::PlayMusic / UpdateMusic in the port):
## first the piece of the world (snow, crater, green, desert), then shuffled through all
## game pieces – each once before one repeats.
## The original files (*_MSC.MSC, WAV 22 kHz) are copied unchanged to assets/audio/music/game/*.wav.

const DIR := "res://assets/audio/music/game/"
const TRACKS := ["main", "snow", "crtr", "gren", "dsrt", "bkg1", "bkg2", "bkg3", "bkg4", "bkg5", "bkg6"]
## World (start of the map ID, e.g. "snow_1") -> its piece
const WORLD_TRACKS := {"snow": "snow", "crater": "crtr", "green": "gren", "desert": "dsrt"}

var _current := ""
var _bag: Array = []                   # pieces that have not been played in this round yet


func _ready() -> void:
	finished.connect(_play_next)


## Start with the piece of this map's world.
func start(map_id: String) -> void:
	var world := map_id.get_slice("_", 0)
	_play(WORLD_TRACKS.get(world, "main"))


func _play_next() -> void:
	if _bag.is_empty():
		_bag = TRACKS.filter(func(track: String) -> bool: return track != _current)
	var track: String = _bag.pick_random()
	_bag.erase(track)
	_play(track)


func _play(track: String) -> void:
	_current = track
	stream = load(DIR + track + ".wav")
	play()
