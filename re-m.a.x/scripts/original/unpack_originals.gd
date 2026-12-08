extends SceneTree
## Developer tool: writes every file of the build list (data/asset_recipes.json) into the project,
## built from your own M.A.X. installation. The repository does not contain these files; their
## .import files (settings and UIDs) are tracked, so Godot imports them as before.
##
## Usage (from re-m.a.x/), then open the editor or run "--import" once:
##   godot --headless --path . -s res://scripts/original/unpack_originals.gd -- [install dir] [--force]
## Without a directory the usual places are searched (original/ next to the project, Steam, GOG,
## CD; see InstallFinder). Existing files are kept unless --force is given.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var force := "--force" in args
	args.erase("--force")
	var root := ""
	if args.size():
		root = InstallFinder.resolve(args[0])
	else:
		var found := InstallFinder.find_all()
		if found.size():
			root = found[0].path
	if root.is_empty():
		printerr("No M.A.X. installation found (MAX.RES). Pass the folder as argument.")
		quit(1)
		return
	print("Installation: ", root)
	var builder := AssetBuilder.new()
	if not builder.open(root):
		printerr("MAX.RES or build list could not be read.")
		quit(1)
		return
	var written := 0
	var kept := 0
	var missing: PackedStringArray = []
	for rel: String in builder.recipes:
		var path := ProjectSettings.globalize_path("res://" + rel)
		if FileAccess.file_exists(path) and not force:
			kept += 1
			continue
		if _write(builder, rel, path):
			written += 1
		else:
			missing.append(rel)
	print("%d files written, %d kept, %d missing in this installation" % [written, kept, missing.size()])
	for rel in missing.slice(0, 20):
		print("  missing: ", rel)
	quit()


func _write(builder: AssetBuilder, rel: String, path: String) -> bool:
	var spec: Dictionary = builder.recipes[rel]
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if spec.op == "wav":                       # sounds and music: the original WAV, unchanged
		var data := builder.source_bytes(spec)
		if data.is_empty():
			return false
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(data)
		return true
	var res := builder.build(rel)
	if res is Image:
		return (res as Image).save_png(path) == OK
	if res is JSON:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(AssetBuilder.map_json_text(res))
		return true
	return false
