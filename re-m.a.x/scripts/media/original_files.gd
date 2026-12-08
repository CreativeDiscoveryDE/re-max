class_name OriginalFiles
extends RefCounted
## Finds files of the original installation, case does not matter (Steam: MAXINT.MVE, CD:
## maxint.mve). Searched in the folder the player chose in the setup dialog
## (OriginalPack), then in original/ next to the project (development) or next to the program.


static func dirs() -> PackedStringArray:
	var out := PackedStringArray()
	var chosen := OriginalPackLoader.saved_root()
	if not chosen.is_empty():
		out.append(chosen)
	out.append(ProjectSettings.globalize_path("res://").path_join("../original").simplify_path())
	out.append(OS.get_executable_path().get_base_dir().path_join("original"))
	return out


## Full path of the file or "" if it lies in none of the known folders.
static func find(file_name: String) -> String:
	for dir in dirs():
		var path := find_in(dir, file_name)
		if not path.is_empty():
			return path
	return ""


## Folder of the installation (MAX.RES lies there) or "".
static func root() -> String:
	return find("MAX.RES").get_base_dir()


## File below the folder, rel with subfolders ("GERMAN/F001.WAV"), case does not matter.
## If a .WAV is missing, the .SPW also counts (CD: renamed WAV). "" if it does not exist.
static func find_path(dir: String, rel: String) -> String:
	var parts := rel.split("/")
	for i in parts.size() - 1:
		dir = _find_entry(dir, parts[i], true)
		if dir.is_empty():
			return ""
	var path := find_in(dir, parts[-1])
	if path.is_empty() and parts[-1].to_upper().ends_with(".WAV"):
		path = find_in(dir, parts[-1].get_basename() + ".SPW")
	return path


static func _find_entry(dir: String, entry: String, want_dir: bool) -> String:
	var da := DirAccess.open(dir)
	if da == null:
		return ""
	for f in (da.get_directories() if want_dir else da.get_files()):
		if f.to_lower() == entry.to_lower():
			return dir.path_join(f)
	return ""


## File in this folder, case does not matter; "" if it does not exist.
static func find_in(dir: String, file_name: String) -> String:
	return _find_entry(dir, file_name, false)
