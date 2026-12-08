extends GutTest
## Asset builder (scripts/original/): builds every file of the build list from the original installation
## and compares it with the file in the project. "ok" must be bit-identical, "gleichw." must have the same
## colour at the centres of the source pixels (like center_match in tools/asset_inventory.py)
## and be opaque or transparent there in the same way.
## Deliberately accepted deviations ("accepted") are only checked for size.
## Without original/ the test is skipped.

const CENTER_MATCH := 0.995


func _builder() -> AssetBuilder:
	var root := OriginalFiles.root()
	if root.is_empty():
		pending("keine Original-Installation in original/")
		return null
	var builder := AssetBuilder.new()
	assert_true(builder.open(root), "MAX.RES und Bauliste geöffnet")
	return builder


func _report(bad: Array[String], total: int, start: int, what: String) -> void:
	gut.p("%d %s in %d ms gebaut" % [total, what, Time.get_ticks_msec() - start])
	for line in bad.slice(0, 30):
		gut.p(line)
	assert_eq(bad.size(), 0, "%d von %d weichen ab" % [bad.size(), total])


## Sounds and music are copies of the original WAVs (music: the .MSC), byte-identical; otherwise
## the built WAV must be as long as the project file.
func test_builds_sounds_and_music() -> void:
	var builder := _builder()
	if builder == null:
		return
	var start := Time.get_ticks_msec()
	var bad: Array[String] = []
	var total := 0
	for rel: String in builder.recipes:
		var spec: Dictionary = builder.recipes[rel]
		if spec.op != "wav":
			continue
		total += 1
		if spec.status == "ok":
			var want := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path("res://" + rel))
			if builder.source_bytes(spec) != want:
				bad.append("%s: Quelle %s nicht bytegleich" % [rel, spec.file])
			continue
		var built := builder.build(rel) as AudioStreamWAV
		var ogg := load("res://" + rel) as AudioStream
		if built == null:
			bad.append("%s: nicht gebaut" % rel)
		elif absf(built.get_length() - ogg.get_length()) > 0.1:
			bad.append("%s: %.2f s statt %.2f s" % [rel, built.get_length(), ogg.get_length()])
	var sample := builder.build("assets/units/sounds/" + _first_unit_sound(builder)) as AudioStreamWAV
	assert_not_null(sample, "Sound wird als AudioStreamWAV gebaut")
	if sample:
		assert_eq(sample.format, AudioStreamWAV.FORMAT_QOA, "komprimiert wie beim Import")
	_report(bad, total, start, "Sounds")


func _first_unit_sound(builder: AssetBuilder) -> String:
	for rel: String in builder.recipes:
		if rel.begins_with("assets/units/sounds/"):
			return rel.get_file()
	return ""


func test_builds_every_image_like_the_project_files() -> void:
	var builder := _builder()
	if builder == null:
		return
	var start := Time.get_ticks_msec()
	var bad: Array[String] = []
	var total := 0
	for rel: String in builder.recipes:
		var spec: Dictionary = builder.recipes[rel]
		if not spec.op in ["image", "sheet", "strip", "palette", "flc"]:
			continue
		total += 1
		var built := builder.build(rel) as Image
		if built and built.get_format() != Image.FORMAT_RGBA8:
			built.convert(Image.FORMAT_RGBA8)
		var want := Image.load_from_file(ProjectSettings.globalize_path("res://" + rel))
		want.convert(Image.FORMAT_RGBA8)
		var why := ""
		if spec.has("accepted"):                    # project file deliberately different (painted over by hand)
			if built == null or built.get_size() != want.get_size():
				why = "nicht oder in falscher Größe gebaut"
		else:
			why = _difference(built, want, builder.last_source_size, spec.status == "ok")
		if not why.is_empty():
			bad.append("%s (%s): %s" % [rel, spec.status, why])
	_report(bad, total, start, "Bilder")


## Maps: tile atlas, index atlas, palette and minimap bit-identical, the JSON identical in text
## (except for whitespace at the end).
func test_builds_every_map_file() -> void:
	var builder := _builder()
	if builder == null:
		return
	var start := Time.get_ticks_msec()
	var bad: Array[String] = []
	var total := 0
	for rel: String in builder.recipes:
		var spec: Dictionary = builder.recipes[rel]
		if spec.op != "map":
			continue
		total += 1
		var built := builder.build(rel)
		var path := ProjectSettings.globalize_path("res://" + rel)
		var why := ""
		if built is JSON:
			if AssetBuilder.map_json_text(built) != FileAccess.get_file_as_string(path).strip_edges():
				why = "Text anders"
		elif built is Image:
			var img := built as Image
			img.convert(Image.FORMAT_RGBA8)
			var want := Image.load_from_file(path)
			want.convert(Image.FORMAT_RGBA8)
			why = _difference(img, want, Vector2i.ZERO, true)
		else:
			why = "nicht gebaut"
		if not why.is_empty():
			bad.append("%s: %s" % [rel, why])
	_report(bad, total, start, "Kartendateien")


## Empty if equal enough; else the reason.
func _difference(built: Image, want: Image, source: Vector2i, exact: bool) -> String:
	if built == null:
		return "nicht gebaut"
	if built.get_size() != want.get_size():
		return "Größe %s statt %s" % [built.get_size(), want.get_size()]
	if exact:
		if built.get_data() == want.get_data():
			return ""
		var n := _pixel_differences(built, want)
		return "" if n == 0 else "%d Punkte anders" % n
	var hits := 0
	var visible := 0
	var w := want.get_width()
	var h := want.get_height()
	for sy in source.y:
		var y := int((sy + 0.5) * h / source.y)
		for sx in source.x:
			var x := int((sx + 0.5) * w / source.x)
			var t := want.get_pixel(x, y)
			var b := built.get_pixel(x, y)
			if t.a <= 0.5 and b.a <= 0.5:
				continue
			visible += 1                            # opaque in one of the two images
			if t.a > 0.5 and b.a > 0.5 \
					and maxf(maxf(absf(t.r - b.r), absf(t.g - b.g)), absf(t.b - b.b)) <= 6.5 / 255.0:
				hits += 1
	var share := float(hits) / maxi(visible, 1)
	return "" if share >= CENTER_MATCH else "nur %.3f der Mitten gleich" % share


## Pixels with a different colour; fully transparent ones count as equal regardless of the colour.
func _pixel_differences(a: Image, b: Image) -> int:
	var da := a.get_data().to_int32_array()
	var db := b.get_data().to_int32_array()
	var n := 0
	for i in da.size():
		if da[i] != db[i] and (da[i] >> 24 & 0xff != 0 or db[i] >> 24 & 0xff != 0):
			n += 1
	return n
