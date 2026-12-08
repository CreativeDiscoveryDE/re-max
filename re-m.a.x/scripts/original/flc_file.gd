class_name FlcFile
extends RefCounted
## Reads an animation of the original installation (*.FLC, Autodesk Animator Pro), cf.
## tools/flc2strip.py (there via ffmpeg):
##   header 128 bytes: uint32 size | uint16 0xAF12 | uint16 frames, width, height | … | uint32 ms/frame
##   frame chunk: uint32 size | uint16 0xF1FA | uint16 sub-chunks | 10 bytes | sub-chunks
##   sub-chunk: uint32 size | uint16 kind | data. The originals only use
##     4  COLOR_256  uint16 packets; per packet uint8 skip, uint8 count (0 = 256), RGB…
##     15 BYTE_RUN   per line: uint8 (unused), then int8 n: n > 0 → next byte n times,
##                   n < 0 → copy −n bytes
##     7  DELTA_FLC  uint16 lines; per line words: 11… → skip lines, 10… → last
##                   pixel, 00… → packet count; packet: uint8 skip columns, int8 n:
##                   n > 0 → copy n words, n < 0 → next word −n times
##     18 PSTAMP     preview image, skipped
## At the end there is a "ring frame" back to the first; it is left out as in flc2strip.py.

const MAGIC_FLC := 0xAF12
const MAGIC_FLI := 0xAF11

var size := Vector2i.ZERO
var frame_count := 0                       # according to the header
var speed_ms := 0
var _data := PackedByteArray()


func open(path: String) -> bool:
	_data = FileAccess.get_file_as_bytes(path)
	if _data.size() < 128:
		return false
	var magic := _data.decode_u16(4)
	if magic != MAGIC_FLC and magic != MAGIC_FLI:
		return false
	frame_count = _data.decode_u16(6)
	size = Vector2i(_data.decode_u16(8), _data.decode_u16(10))
	speed_ms = _data.decode_u32(16)
	if magic == MAGIC_FLI:                 # old FLI: speed in 1/70 seconds
		speed_ms = roundi(speed_ms * 1000.0 / 70.0)
	return true


## All frames (without the ring frame) as RGBA8, opaque.
func frames() -> Array[Image]:
	var out: Array[Image] = []
	var w := size.x
	var px := PackedByteArray()
	px.resize(w * size.y)
	var pal := PackedByteArray()
	pal.resize(768)
	var lut := PackedInt32Array()
	var p := 128
	while p + 6 <= _data.size():
		var chunk_size := _data.decode_u32(p)
		if chunk_size < 6:
			break
		if _data.decode_u16(p + 4) == 0xF1FA:
			var q := p + 16
			for c in _data.decode_u16(p + 6):
				var sub_size := _data.decode_u32(q)
				match _data.decode_u16(q + 4):
					4:
						_color_256(q + 6, pal)
						lut = PackedInt32Array()
					15:
						_byte_run(q + 6, px)
					7:
						_delta_flc(q + 6, px)
				q += sub_size
			if lut.is_empty():
				lut = AssetBuilder.palette_lut(pal)
			var rgba := PackedInt32Array()
			rgba.resize(px.size())
			for i in px.size():
				rgba[i] = lut[px[i]]
			out.append(Image.create_from_data(w, size.y, false, Image.FORMAT_RGBA8, rgba.to_byte_array()))
		p += chunk_size
	if out.size() == frame_count + 1:
		out.pop_back()
	return out


func _color_256(p: int, pal: PackedByteArray) -> void:
	var at := 0
	var packets := _data.decode_u16(p)
	p += 2
	for k in packets:
		at += _data[p]
		var n := _data[p + 1]
		if n == 0:
			n = 256
		p += 2
		for i in mini(n * 3, 768 - at * 3):
			pal[at * 3 + i] = _data[p + i]
		p += n * 3
		at += n


func _byte_run(p: int, px: PackedByteArray) -> void:
	var w := size.x
	for y in size.y:
		p += 1                              # packet count of the line, unused
		var x := 0
		var at := y * w
		while x < w:
			var n := _data.decode_s8(p)
			p += 1
			if n > 0:
				var v := _data[p]
				p += 1
				for i in n:
					px[at + x + i] = v
				x += n
			elif n < 0:
				for i in -n:
					px[at + x + i] = _data[p + i]
				p += -n
				x += -n
			else:
				break


func _delta_flc(p: int, px: PackedByteArray) -> void:
	var w := size.x
	var lines := _data.decode_u16(p)
	p += 2
	var y := 0
	while lines > 0 and y < size.y:
		var word := _data.decode_u16(p)
		p += 2
		match word >> 14:
			3:                              # skip lines
				y += 65536 - word
				continue
			2:                              # last pixel of the line
				px[y * w + w - 1] = word & 0xff
				continue
			1:
				continue                    # not defined
		var x := 0
		var at := y * w
		for k in word:
			x += _data[p]
			var n := _data.decode_s8(p + 1)
			p += 2
			if n > 0:
				for i in n * 2:
					px[at + x + i] = _data[p + i]
				p += n * 2
				x += n * 2
			elif n < 0:
				var a := _data[p]
				var b := _data[p + 1]
				p += 2
				for i in -n:
					px[at + x + i * 2] = a
					px[at + x + i * 2 + 1] = b
				x += -n * 2
		y += 1
		lines -= 1
