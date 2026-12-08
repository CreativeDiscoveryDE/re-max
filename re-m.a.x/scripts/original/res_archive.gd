class_name ResArchive
extends RefCounted
## Reads MAX.RES from the original installation (archive "RES0"):
##   0  "RES0" | 4  uint32 offset of the directory | 8  uint32 its size (n × 16)
##   directory: n × { char[8] name, uint32 offset, uint32 size }
## Plus the image kinds the game rebuilds (cf. tools/maxres.py):
##   simple  uint16 w, h, int16 x, y | w·h palette indices
##   big     int16 x, y, w, h | 768 bytes palette | RLE (int16 n: n < 0 → next byte −n times,
##           n > 0 → copy n bytes)
##   sprite  uint16 n | uint32 offset[n]; per frame int16 w, h, hotspot x, y | uint32 line[h];
##           line: { uint8 skip, uint8 count, count pixels } until 0xFF
##   shadow (S_…) like sprite, but the lines only have the pairs, no pixels

var _data := PackedByteArray()
var _entries := {}                          # name → Vector2i(offset, size)


func open(path: String) -> bool:
	_data = FileAccess.get_file_as_bytes(path)
	if _data.size() < 12 or _data.slice(0, 4).get_string_from_ascii() != "RES0":
		_data = PackedByteArray()
		return false
	var dir_off := _data.decode_u32(4)
	var dir_size := _data.decode_u32(8)
	for i in dir_size / 16:
		var p := dir_off + i * 16
		var entry_name := _data.slice(p, p + 8).get_string_from_ascii()
		_entries[entry_name] = Vector2i(_data.decode_u32(p + 8), _data.decode_u32(p + 12))
	return true


func has(entry_name: String) -> bool:
	return _entries.has(entry_name)


func raw(entry_name: String) -> PackedByteArray:
	var e: Vector2i = _entries[entry_name]
	return _data.slice(e.x, e.x + e.y)


## Simple image (w·h raw pixels)?
func is_simple(entry_name: String) -> bool:
	var e: Vector2i = _entries[entry_name]
	return e.y >= 8 and e.y == 8 + _data.decode_u16(e.x) * _data.decode_u16(e.x + 2)


## Image as {size: Vector2i, hotspot: Vector2i, pixels: palette indices, palette: 768 bytes RGB
## or empty (simple images have none of their own)}.
func image(entry_name: String) -> Dictionary:
	var v := raw(entry_name)
	if is_simple(entry_name):
		var sw := v.decode_u16(0)
		var sh := v.decode_u16(2)
		return {size = Vector2i(sw, sh), hotspot = Vector2i(v.decode_s16(4), v.decode_s16(6)),
				pixels = v.slice(8, 8 + sw * sh), palette = PackedByteArray()}
	var w := v.decode_s16(4)
	var h := v.decode_s16(6)
	var total := w * h
	var px := PackedByteArray()
	var run := PackedByteArray()
	var p := 776
	while px.size() < total:
		var n := v.decode_s16(p)
		p += 2
		if n < 0:                                 # repetition: byte −n times
			run.resize(-n)
			run.fill(v[p])
			px.append_array(run)
			p += 1
		elif n > 0:                               # n bytes directly
			px.append_array(v.slice(p, p + n))
			p += n
		else:
			break
	return {size = Vector2i(w, h), hotspot = Vector2i(v.decode_s16(0), v.decode_s16(2)),
			pixels = px, palette = normalize_palette(v.slice(8, 776))}


## Frames of a sprite set (or shadow), coloured via lut: palette index → colour value
## (bytes R, G, B, A in an int32, 0 = transparent); shadows get shadow_color everywhere.
## Returns per frame {image: Image (RGBA8), hotspot: Vector2i}.
func sprite_images(entry_name: String, lut: PackedInt32Array, shadow := false,
		shadow_color := 0) -> Array[Dictionary]:
	var v := raw(entry_name)
	var out: Array[Dictionary] = []
	var n := v.decode_u16(0)
	for k in n:
		var o := v.decode_u32(2 + k * 4)
		var w := v.decode_s16(o)
		var h := v.decode_s16(o + 2)
		var rgba := PackedInt32Array()
		rgba.resize(w * h)
		for y in h:
			var p := v.decode_u32(o + 8 + y * 4)
			var x := 0
			while v[p] != 0xff:
				x += v[p]
				var c := v[p + 1]
				p += 2
				var at := y * w + x
				if shadow:
					for i in mini(c, w - x):
						rgba[at + i] = shadow_color
				else:
					for i in c:
						rgba[at + i] = lut[v[p + i]]
					p += c
				x += c
		out.append({image = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba.to_byte_array()),
				hotspot = Vector2i(v.decode_s16(o + 4), v.decode_s16(o + 6))})
	return out


## VGA palettes often have only 6 bits per channel (0–63): then scale up to 0–255.
static func normalize_palette(raw_pal: PackedByteArray) -> PackedByteArray:
	for c in raw_pal:
		if c >= 64:
			return raw_pal
	var out := PackedByteArray()
	out.resize(raw_pal.size())
	for i in raw_pal.size():
		var c := raw_pal[i]
		out[i] = mini(255, (c << 2) | (c >> 4))
	return out
