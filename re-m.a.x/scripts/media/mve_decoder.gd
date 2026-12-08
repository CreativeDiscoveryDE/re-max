class_name MveDecoder
extends RefCounted
## Reads Interplay MVE videos (MAXINT.MVE) directly from the original installation, without conversion.
## Supports what the M.A.X. films need: 8-bit frames with a palette (block codes 0–15 of
## version 3) and 16-bit DPCM sound (mono/stereo). One call of next_frame() reads up to the
## next frame; afterwards pixels (palette index per pixel), palette (256 × RGB) and the sound
## read up to there in audio are ready (the caller empties audio).
##
## Layout of the format after the description in the MIT-licensed M.A.X. port (klei1984/max,
## src/mvelib32.c, Copyright (c) 2020-2026 M.A.X. Port Team); the DELTA table comes from there.

const MAGIC := "Interplay MVE File"

enum { OP_END, OP_END_RECORD, OP_TIMER, OP_AUDIO_BUFFERS, OP_AUDIO_SYNC, OP_VIDEO_BUFFERS,
	OP_DECOMP0, OP_SHOW_FRAME, OP_AUDIO_FRAME, OP_SILENCE_FRAME, OP_GFX_MODE, OP_SYNTH_PALETTE,
	OP_PALETTE, OP_COMP_PALETTE, OP_MAP1, OP_MAP2, OP_DECOMP1, OP_DECOMP2 }

## Sound: difference to the previous value per byte (non-linear, 16 bit)
const DELTA: Array[int] = [
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26,
	27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 47, 51, 56, 61, 66, 72, 79, 86,
	94, 102, 112, 122, 133, 145, 158, 173, 189, 206, 225, 245, 267, 292, 318, 348, 379, 414, 452, 493,
	538, 587, 640, 699, 763, 832, 908, 991, 1081, 1180, 1288, 1405, 1534, 1673, 1826, 1993, 2175, 2373,
	2590, 2826, 3084, 3365, 3672, 4008, 4373, 4772, 5208, 5683, 6202, 6767, 7385, 8059, 8794, 9597,
	10472, 11428, 12471, 13609, 14851, 16206, 17685, 19298, 21060, 22981, 25078, 27367, 29864, 32589,
	-29973, -26728, -23186, -19322, -15105, -10503, -5481, -1, 1, 1, 5481, 10503, 15105, 19322, 23186,
	26728, 29973, -32589, -29864, -27367, -25078, -22981, -21060, -19298, -17685, -16206, -14851,
	-13609, -12471, -11428, -10472, -9597, -8794, -8059, -7385, -6767, -6202, -5683, -5208, -4772,
	-4373, -4008, -3672, -3365, -3084, -2826, -2590, -2373, -2175, -1993, -1826, -1673, -1534, -1405,
	-1288, -1180, -1081, -991, -908, -832, -763, -699, -640, -587, -538, -493, -452, -414, -379, -348,
	-318, -292, -267, -245, -225, -206, -189, -173, -158, -145, -133, -122, -112, -102, -94, -86, -79,
	-72, -66, -61, -56, -51, -47, -43, -42, -41, -40, -39, -38, -37, -36, -35, -34, -33, -32, -31, -30,
	-29, -28, -27, -26, -25, -24, -23, -22, -21, -20, -19, -18, -17, -16, -15, -14, -13, -12, -11,
	-10, -9, -8, -7, -6, -5, -4, -3, -2, -1]

var width := 0
var height := 0
var frame_usec := 66666                  # duration of a frame
var sample_rate := 22050
var stereo := false
var frame_index := -1                    # frame read last
var finished := false
var pixels := PackedByteArray()          # current frame, one palette index per pixel
var palette := PackedByteArray()         # 256 × RGB, valid from the current frame on
var audio := PackedVector2Array()        # sound read (left, right), the caller empties it

var _file: FileAccess
var _rec := PackedByteArray()
var _pos := 0
var _prv := PackedByteArray()
var _map := PackedByteArray()
var _loaded := PackedByteArray()         # palette loaded last, taken over when showing
var _bits16 := true
var _compressed := false
var _colors := PackedByteArray([0, 0, 0, 0])


func open(path: String) -> bool:
	_file = FileAccess.open(path, FileAccess.READ)
	if _file == null:
		return false
	var head := _file.get_buffer(26)
	if head.size() < 26 or head.slice(0, MAGIC.length()).get_string_from_ascii() != MAGIC:
		_file = null
		return false
	_loaded.resize(768)
	palette.resize(768)
	return true


## Reads up to the next frame. false at the end of the film or on an error.
func next_frame() -> bool:
	if _file == null or finished:
		return false
	while true:
		if _pos + 4 > _rec.size():
			if not _next_record():
				finished = true
				return false
			continue
		var size := _rec.decode_u16(_pos)
		var op := _rec[_pos + 2]
		var ver := _rec[_pos + 3]
		var p := _pos + 4
		_pos = p + size
		match op:
			OP_END:
				finished = true
				return false
			OP_END_RECORD:
				_pos = _rec.size()
			OP_TIMER:
				frame_usec = _rec.decode_u32(p) * _rec.decode_u16(p + 4)
			OP_AUDIO_BUFFERS:
				var flags := _rec.decode_u16(p + 2)
				stereo = flags & 1 != 0
				_bits16 = flags & 2 != 0
				_compressed = ver >= 1 and flags & 4 != 0
				sample_rate = _rec.decode_u16(p + 4)
			OP_VIDEO_BUFFERS:
				width = _rec.decode_u16(p) * 8
				height = _rec.decode_u16(p + 2) * 8
				pixels.resize(width * height)
				pixels.fill(0)
				_prv = pixels.duplicate()
			OP_SHOW_FRAME:
				var start := _rec.decode_u16(p)
				var count := _rec.decode_u16(p + 2)
				for i in range(start * 3, mini(start + count, 256) * 3):
					palette[i] = _loaded[i]
				frame_index += 1
				return true
			OP_AUDIO_FRAME, OP_SILENCE_FRAME:
				if _rec.decode_u16(p + 2) & 1:
					_audio(p + 6, _rec.decode_u16(p + 4), op == OP_SILENCE_FRAME)
			OP_PALETTE:
				var start := _rec.decode_u16(p)
				var count := _rec.decode_u16(p + 2)
				for i in mini(count, 256 - start) * 3:
					var v := _rec[p + 4 + i] & 63
					_loaded[start * 3 + i] = (v << 2) | (v >> 4)
			OP_MAP2:
				_map = _rec.slice(p, p + size)
			OP_DECOMP2:
				if _rec.decode_u16(p + 12) & 1:
					var t := pixels
					pixels = _prv
					_prv = t
				_video(_rec, p + 14)
			_:
				pass                                  # graphics mode, sound sync etc. are not needed by Godot
	return false


func _next_record() -> bool:
	if _file.get_position() + 4 > _file.get_length():
		return false
	var length := _file.get_16()
	_file.get_16()                               # kind of the chunk
	_rec = _file.get_buffer(length)
	_pos = 0
	return _rec.size() == length


func _audio(p: int, length: int, silent: bool) -> void:
	var channels := 2 if stereo else 1
	var frames := length / (2 if _bits16 else 1) / channels
	var start := audio.size()
	audio.resize(start + frames)
	if silent:
		for i in frames:
			audio[start + i] = Vector2.ZERO
		return
	if not _compressed:                          # does not occur in M.A.X., for completeness
		for i in frames:
			var l := _rec.decode_s16(p + i * 2 * channels) / 32768.0 if _bits16 else (_rec[p + i * channels] - 128) / 128.0
			var r := l
			if stereo:
				r = _rec.decode_s16(p + i * 4 + 2) / 32768.0 if _bits16 else (_rec[p + i * 2 + 1] - 128) / 128.0
			audio[start + i] = Vector2(l, r)
		return
	var l := _rec.decode_s16(p)
	var r := l
	var q := p + 2
	if stereo:
		r = _rec.decode_s16(q)
		q += 2
	audio[start] = Vector2(l, r) / 32768.0
	for i in range(1, frames):
		l = ((l + DELTA[_rec[q]] + 32768) & 0xFFFF) - 32768
		q += 1
		if stereo:
			r = ((r + DELTA[_rec[q]] + 32768) & 0xFFFF) - 32768
			q += 1
		else:
			r = l
		audio[start + i] = Vector2(l, r) / 32768.0


# --- Frame: 8 × 8 blocks, code per block (4 bits) from the decoding table, data in d from s ---

func _video(d: PackedByteArray, s: int) -> void:
	var w := width
	var cols := width / 8
	var rows := height / 8
	var size := pixels.size()
	for by in rows:
		for bx in cols:
			var bi := by * cols + bx
			var code := (_map[bi >> 1] >> ((bi & 1) * 4)) & 15
			var o := by * 8 * w + bx * 8
			match code:
				0:
					_copy(_prv, o, o)
				1:
					pass
				2, 3:
					var b := d[s]
					s += 1
					var x := 8 + b % 7 if b < 56 else -14 + (b - 56) % 29
					var y := b / 7 if b < 56 else 8 + (b - 56) / 29
					if code == 3:
						x = -x
						y = -y
					_copy_self(bx * 8 + x, by * 8 + y, o)
				4:
					var b := d[s]
					s += 1
					_copy_moved(_prv, bx * 8 - 8 + (b & 15), by * 8 - 8 + (b >> 4), o)
				5:
					var x := d[s] - 256 if d[s] > 127 else d[s]
					var y := d[s + 1] - 256 if d[s + 1] > 127 else d[s + 1]
					s += 2
					_copy_moved(_prv, bx * 8 + x, by * 8 + y, o)
				7:
					if d[s] <= d[s + 1]:
						_pattern(d, s + 2, o, 8, 8, 1, 1, 1, d[s], d[s + 1])
						s += 10
					else:
						_pattern(d, s + 2, o, 4, 4, 2, 2, 1, d[s], d[s + 1])
						s += 4
				8:
					if d[s] <= d[s + 1]:
						for q in 4:                      # quarters: top left, bottom left, top right, bottom right
							var qo := o + (q & 1) * 4 * w + (q >> 1) * 4
							_pattern(d, s + 2, qo, 4, 4, 1, 1, 1, d[s], d[s + 1])
							s += 4
					elif d[s + 6] <= d[s + 7]:          # left and right half
						_pattern(d, s + 2, o, 4, 8, 1, 1, 1, d[s], d[s + 1])
						_pattern(d, s + 8, o + 4, 4, 8, 1, 1, 1, d[s + 6], d[s + 7])
						s += 12
					else:                                # top and bottom half
						_pattern(d, s + 2, o, 8, 4, 1, 1, 1, d[s], d[s + 1])
						_pattern(d, s + 8, o + 4 * w, 8, 4, 1, 1, 1, d[s + 6], d[s + 7])
						s += 12
				9:
					_set_colors(d, s)
					if d[s] <= d[s + 1]:
						if d[s + 2] <= d[s + 3]:
							_pattern(d, s + 4, o, 8, 8, 1, 1, 2)
							s += 20
						else:
							_pattern(d, s + 4, o, 4, 4, 2, 2, 2)
							s += 8
					elif d[s + 2] <= d[s + 3]:
						_pattern(d, s + 4, o, 4, 8, 2, 1, 2)
						s += 12
					else:
						_pattern(d, s + 4, o, 8, 4, 1, 2, 2)
						s += 12
				10:
					if d[s] <= d[s + 1]:
						for q in 4:
							var qo := o + (q & 1) * 4 * w + (q >> 1) * 4
							_set_colors(d, s)
							_pattern(d, s + 4, qo, 4, 4, 1, 1, 2)
							s += 8
					else:
						var side := d[s + 12] <= d[s + 13]
						_set_colors(d, s)
						if side:
							_pattern(d, s + 4, o, 4, 8, 1, 1, 2)
						else:
							_pattern(d, s + 4, o, 8, 4, 1, 1, 2)
						_set_colors(d, s + 12)
						if side:
							_pattern(d, s + 16, o + 4, 4, 8, 1, 1, 2)
						else:
							_pattern(d, s + 16, o + 4 * w, 8, 4, 1, 1, 2)
						s += 24
				11:
					for y in 8:
						for x in 8:
							pixels[o + y * w + x] = d[s + y * 8 + x]
					s += 64
				12:
					for y in 8:
						for x in 8:
							pixels[o + y * w + x] = d[s + (y >> 1) * 4 + (x >> 1)]
					s += 16
				13:
					for y in 8:
						for x in 8:
							pixels[o + y * w + x] = d[s + (y >> 2) * 2 + (x >> 2)]
					s += 4
				14:
					var c := d[s]
					s += 1
					for y in 8:
						for x in 8:
							pixels[o + y * w + x] = c
				15:
					var c0 := d[s]
					var c1 := d[s + 1]
					s += 2
					for y in 8:
						for x in 8:
							pixels[o + y * w + x] = c0 if (x + y) & 1 == 0 else c1
				_:
					pass                                 # code 6 does not occur in the M.A.X. films
	if pixels.size() != size:
		push_error("MVE: Bildgröße verändert")


func _set_colors(d: PackedByteArray, s: int) -> void:
	_colors[0] = d[s]
	_colors[1] = d[s + 1]
	_colors[2] = d[s + 2]
	_colors[3] = d[s + 3]


## Pattern: cols × rows cells of sx × sy pixels each, bits bits per cell (lowest bit first).
## With 1 bit it picks c0/c1, with 2 bits one of the four colours from _colors.
func _pattern(d: PackedByteArray, s: int, o: int, cols: int, rows: int, sx: int, sy: int,
		bits: int, c0 := 0, c1 := 0) -> void:
	var w := width
	var bit := 0
	var byte := d[s]
	for cy in rows:
		for cx in cols:
			var v := (byte >> bit) & (1 if bits == 1 else 3)
			bit += bits
			if bit == 8:
				bit = 0
				s += 1
				byte = d[s] if s < d.size() else 0
			var c := (c1 if v else c0) if bits == 1 else _colors[v]
			var po := o + cy * sy * w + cx * sx
			for yy in sy:
				for xx in sx:
					pixels[po + yy * w + xx] = c


func _copy(src: PackedByteArray, from: int, to: int) -> void:
	var w := width
	for y in 8:
		var a := from + y * w
		var b := to + y * w
		for x in 8:
			pixels[b + x] = src[a + x]


func _copy_moved(src: PackedByteArray, x: int, y: int, to: int) -> void:
	if x < 0 or y < 0 or x > width - 8 or y > height - 8:
		return
	_copy(src, y * width + x, to)


func _copy_self(x: int, y: int, to: int) -> void:
	if x < 0 or y < 0 or x > width - 8 or y > height - 8:
		return
	var w := width
	var from := y * w + x
	for yy in 8:
		for xx in 8:
			pixels[to + yy * w + xx] = pixels[from + yy * w + xx]
