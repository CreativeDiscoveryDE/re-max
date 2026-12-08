class_name MvePlayer
extends TextureRect
## Plays an Interplay MVE video (MveDecoder). The frame goes to the graphics card as a palette index (R8);
## the shader on the node puts in the colours from palette_tex (256 × 1). The sound runs
## through an AudioStreamGenerator in the child "Audio". The clock is the summed-up game time (delta),
## so that recordings (Movie Maker) also run evenly; if the game falls behind, frames are
## caught up and only the last one is shown.

signal finished

const MAX_CATCH_UP := 8                   # catch up at most this many frames per game frame

var _dec: MveDecoder
var _clock_usec := 0.0
var _image: Image
var _tex: ImageTexture
var _pal_image: Image
var _pal_tex: ImageTexture
var _pending := PackedVector2Array()      # sound that did not fit into the buffer yet
var _playback: AudioStreamGeneratorPlayback

@onready var _audio: AudioStreamPlayer = $Audio


func play(path: String) -> bool:
	_dec = MveDecoder.new()
	if not _dec.open(path) or not _dec.next_frame():
		_dec = null
		return false
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = _dec.sample_rate
	stream.buffer_length = 2.0               # the video reads the sound almost 1 s ahead
	_audio.stream = stream
	_audio.play()
	_playback = _audio.get_stream_playback()
	_image = Image.create_from_data(_dec.width, _dec.height, false, Image.FORMAT_R8, _dec.pixels)
	_tex = ImageTexture.create_from_image(_image)
	_pal_image = Image.create_from_data(256, 1, false, Image.FORMAT_RGB8, _dec.palette)
	_pal_tex = ImageTexture.create_from_image(_pal_image)
	texture = _tex
	(material as ShaderMaterial).set_shader_parameter("palette_tex", _pal_tex)
	_push_audio()
	_clock_usec = 0.0
	set_process(true)
	return true


func stop() -> void:
	set_process(false)
	_dec = null
	_playback = null                       # otherwise it is left over at exit (ObjectDB warning)
	if _audio:
		_audio.stop()


func _exit_tree() -> void:
	stop()


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	_clock_usec += delta * 1000000.0
	var due := int(_clock_usec / _dec.frame_usec)
	var shown := false
	for i in MAX_CATCH_UP:
		if _dec.frame_index >= due:
			break
		if not _dec.next_frame():
			stop()
			finished.emit()
			return
		shown = true
		_push_audio()
	if _dec.frame_index < due - MAX_CATCH_UP:      # too far behind (window moved or similar): pull the clock along
		_clock_usec = float(_dec.frame_index * _dec.frame_usec)
	if shown:
		_image.set_data(_dec.width, _dec.height, false, Image.FORMAT_R8, _dec.pixels)
		_tex.update(_image)
		_pal_image.set_data(256, 1, false, Image.FORMAT_RGB8, _dec.palette)
		_pal_tex.update(_pal_image)
	_push_audio()


func _push_audio() -> void:
	if _dec.audio.size():
		_pending.append_array(_dec.audio)
		_dec.audio.clear()
	if _pending.is_empty() or _playback == null:
		return
	var n := mini(_playback.get_frames_available(), _pending.size())
	if n <= 0:
		return
	_playback.push_buffer(_pending.slice(0, n))
	_pending = _pending.slice(n)
