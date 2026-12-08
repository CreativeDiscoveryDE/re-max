class_name PackBuilder
extends RefCounted
## Builds the package user://original.pck from the original installation (OriginalPack loads it):
## every file of the build list with AssetBuilder, saved as a resource below res://.original/…
## and reachable under its usual path via an .import redirect – scenes, preload and
## uid:// references do not change. Map JSON lies as text directly under its path.
## Images go in losslessly compressed (as when importing in the project), sounds as QOA.
##
## Flow: begin(root) – step() until done (at most budget_ms per call) – finish().

const STORE := "res://.original/"

var total := 0
var done := 0
var missing: PackedStringArray = []        # files whose source is missing in this installation
var error := ""

var _builder := AssetBuilder.new()
var _root := ""
var _files: PackedStringArray = []
var _packer := PCKPacker.new()
var _pack_path := ""
var _temp_files: PackedStringArray = []
var temp_dir := ""                          # intermediate files, next to the package


## files: build only these (test); else everything from the build list.
func begin(root: String, pack_path := OriginalPackLoader.PACK, files := PackedStringArray()) -> bool:
	_root = root
	_pack_path = pack_path
	temp_dir = pack_path.get_basename() + "_build/"
	if not _builder.open(root):
		error = "MAX.RES nicht gefunden oder Bauliste unlesbar"
		return false
	_files = files if files.size() else PackedStringArray(_builder.recipes.keys())
	total = _files.size()
	done = 0
	missing.clear()
	DirAccess.make_dir_recursive_absolute(temp_dir)
	ProjectSettings.set_setting("rendering/textures/lossless_compression/force_png", true)
	if _packer.pck_start(_temp_path("pack.pck")) != OK:
		error = "Paket konnte nicht angelegt werden"
		return false
	return true


## Keep building until budget_ms are up; true when all files are built.
func step(budget_ms := 50) -> bool:
	var until := Time.get_ticks_msec() + budget_ms
	while done < total and Time.get_ticks_msec() < until:
		_add(_files[done])
		done += 1
	return done >= total


## Write the package, put it in its place and remember the installation.
func finish() -> bool:
	if _packer.flush() != OK:
		error = "Paket konnte nicht geschrieben werden"
		_cleanup()
		return false
	DirAccess.remove_absolute(_pack_path)
	var moved := DirAccess.rename_absolute(_temp_path("pack.pck"), _pack_path)
	_cleanup()
	if moved != OK:
		error = "Paket konnte nicht abgelegt werden"
		return false
	if _pack_path == OriginalPackLoader.PACK:
		OriginalPackLoader.save_config(_root, OriginalPackLoader.stamp())
	return true


func _add(rel: String) -> void:
	var res := _builder.build(rel)
	if res == null:
		missing.append(rel)
		return
	var n := _temp_files.size()
	if res is JSON:
		var text_path := _temp_path("%d.json" % n)
		var f := FileAccess.open(text_path, FileAccess.WRITE)
		f.store_string(AssetBuilder.map_json_text(res))
		f.close()
		_packer.add_file("res://" + rel, text_path)
		return
	if res is Image:
		var tex := PortableCompressedTexture2D.new()
		tex.keep_compressed_buffer = true       # otherwise ResourceSaver stores no image data
		tex.create_from_image(res, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		res = tex
	var store := STORE + rel + ".res"
	var res_path := _temp_path("%d.res" % n)
	if ResourceSaver.save(res, res_path) != OK:
		missing.append(rel)
		return
	_packer.add_file(store, res_path)
	var spec: Dictionary = _builder.recipes[rel]
	var remap := "[remap]\n\ntype=\"%s\"\n" % res.get_class()
	if spec.has("uid"):
		remap += "uid=\"%s\"\n" % spec.uid
	remap += "path=\"%s\"\n" % store
	var import_path := _temp_path("%d.import" % n)
	var f := FileAccess.open(import_path, FileAccess.WRITE)
	f.store_string(remap)
	f.close()
	_packer.add_file("res://" + rel + ".import", import_path)


func _temp_path(file_name: String) -> String:
	var path := temp_dir + file_name
	_temp_files.append(path)
	return path


func _cleanup() -> void:
	for path in _temp_files:
		DirAccess.remove_absolute(path)
	_temp_files.clear()
	DirAccess.remove_absolute(temp_dir.trim_suffix("/"))
