class_name InstallFinder
extends RefCounted
## Finds original installations of M.A.X. on Linux and Windows. An installation is a
## folder with MAX.RES (case does not matter); the chosen folder may also lie one level
## above (CD: max/, Steam: …/max).
##
## Searched in this order:
##   original/ next to the game – Steam (all libraries from libraryfolders.vdf) – GOG (Windows:
##   registry, else the usual folders) – drives or mounted media (CD).

const LANGUAGES := {"GERMAN": "de", "FRENCH": "fr", "ITALIAN": "it"}


## Installations found: each {path, source ("own", "steam", "gog", "disc"), languages}.
## Every folder at most once.
static func find_all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	for c in _candidates():
		var path := resolve(c.dir)
		if path.is_empty():
			continue
		var key := _identity(path)
		if seen.has(key):
			continue
		seen[key] = true
		out.append({path = path, source = c.source, languages = languages(path)})
	return out


## Folder of the installation (with MAX.RES) in or directly below dir; "" if none.
static func resolve(dir: String) -> String:
	if dir.is_empty() or not DirAccess.dir_exists_absolute(dir):
		return ""
	if not OriginalFiles.find_in(dir, "MAX.RES").is_empty():
		return dir
	var da := DirAccess.open(dir)
	if da == null:
		return ""
	var subs := da.get_directories()
	for preferred in ["max"]:                  # CD and Steam: max/
		for sub in subs:
			if sub.to_lower() == preferred and not OriginalFiles.find_in(dir.path_join(sub), "MAX.RES").is_empty():
				return dir.path_join(sub)
	for sub in subs:
		if not OriginalFiles.find_in(dir.path_join(sub), "MAX.RES").is_empty():
			return dir.path_join(sub)
	return ""


## Languages of the announcements: always "en", plus de/fr/it if the folder (GERMAN …) is there.
static func languages(path: String) -> PackedStringArray:
	var out := PackedStringArray(["en"])
	var da := DirAccess.open(path)
	if da:
		for sub in da.get_directories():
			if LANGUAGES.has(sub.to_upper()):
				out.append(LANGUAGES[sub.to_upper()])
	return out


static func _candidates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for dir in OriginalFiles.dirs():
		out.append({dir = dir, source = "own"})
	for lib in steam_libraries():
		for game in _subdirs(lib.path_join("steamapps/common")):
			out.append({dir = game, source = "steam"})
	for dir in _gog_dirs():
		out.append({dir = dir, source = "gog"})
	for dir in _disc_dirs():
		out.append({dir = dir, source = "disc"})
	return out


# --- Steam -----------------------------------------------------------------------------------

## All Steam libraries (folders with steamapps/) that exist.
static func steam_libraries() -> PackedStringArray:
	var roots := PackedStringArray()
	if OS.get_name() == "Windows":
		var reg := _reg_value("HKCU\\Software\\Valve\\Steam", "SteamPath")
		if not reg.is_empty():
			roots.append(reg)
		for env in ["ProgramFiles(x86)", "ProgramFiles"]:
			if not OS.get_environment(env).is_empty():
				roots.append(OS.get_environment(env).path_join("Steam"))
	else:
		var home := OS.get_environment("HOME")
		for rel in [".steam/steam", ".local/share/Steam", ".steam/debian-installation",
				".var/app/com.valvesoftware.Steam/.local/share/Steam"]:
			roots.append(home.path_join(rel))
	var libs := PackedStringArray()
	for root in roots:
		if not DirAccess.dir_exists_absolute(root.path_join("steamapps")):
			continue
		_add_unique(libs, root)
		var vdf := FileAccess.get_file_as_string(root.path_join("steamapps/libraryfolders.vdf"))
		for lib in library_paths(vdf):
			if DirAccess.dir_exists_absolute(lib.path_join("steamapps")):
				_add_unique(libs, lib)
	return libs


## Library folders from the text of libraryfolders.vdf ("path" "C:\\Games\\Steam").
static func library_paths(vdf: String) -> PackedStringArray:
	var out := PackedStringArray()
	var re := RegEx.create_from_string("\"path\"\\s+\"((?:[^\"\\\\]|\\\\.)*)\"")
	for m in re.search_all(vdf):
		out.append(m.get_string(1).replace("\\\\", "\\"))
	return out


# --- GOG -------------------------------------------------------------------------------------

static func _gog_dirs() -> PackedStringArray:
	var out := PackedStringArray()
	if OS.get_name() == "Windows":
		for key in ["HKLM\\SOFTWARE\\WOW6432Node\\GOG.com\\Games", "HKLM\\SOFTWARE\\GOG.com\\Games"]:
			for path in _reg_values(key, "path"):
				out.append(path)
		var bases := PackedStringArray(["C:/GOG Games"])
		for env in ["ProgramFiles(x86)", "ProgramFiles"]:
			if not OS.get_environment(env).is_empty():
				bases.append(OS.get_environment(env).path_join("GOG Galaxy/Games"))
				bases.append(OS.get_environment(env).path_join("GOG.com"))
		for base in bases:
			out.append_array(_subdirs(base))
	else:
		var home := OS.get_environment("HOME")
		for base in ["GOG Games", "Games", "Games/Heroic"]:
			out.append_array(_subdirs(home.path_join(base)))
	return out


# --- CD and other media -----------------------------------------------------------------------

static func _disc_dirs() -> PackedStringArray:
	var out := PackedStringArray()
	if OS.get_name() == "Windows":
		for i in DirAccess.get_drive_count():
			var drive := DirAccess.get_drive_name(i)
			if drive.to_upper().begins_with("A:") or drive.to_upper().begins_with("B:"):
				continue
			out.append(drive.trim_suffix("/").trim_suffix("\\") + "/")
	else:
		var user := OS.get_environment("USER")
		for base in ["/media/" + user, "/run/media/" + user, "/media", "/mnt"]:
			out.append_array(_subdirs(base))
	return out


# --- Helpers ---------------------------------------------------------------------------------

## The same installation via different routes (links like ~/.steam/steam): same MAX.RES by
## size and modification time.
static func _identity(path: String) -> String:
	var res := OriginalFiles.find_in(path, "MAX.RES")
	var f := FileAccess.open(res, FileAccess.READ)
	if f == null:
		return path.simplify_path().to_lower()
	return "%d-%d" % [f.get_length(), FileAccess.get_modified_time(res)]

static func _subdirs(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var da := DirAccess.open(dir)
	if da:
		for sub in da.get_directories():
			out.append(dir.path_join(sub))
	return out


static func _add_unique(list: PackedStringArray, path: String) -> void:
	var key := path.simplify_path().to_lower()
	for p in list:
		if p.simplify_path().to_lower() == key:
			return
	list.append(path)


## A registry value (Windows), "" if it does not exist.
static func _reg_value(key: String, value: String) -> String:
	var values := _reg_values(key, value, false)
	return values[0] if values.size() else ""


## Values named value below key (with recursive also in all subkeys), via "reg query".
static func _reg_values(key: String, value: String, recursive := true) -> PackedStringArray:
	var args := PackedStringArray(["query", key, "/v", value])
	if recursive:
		args.append("/s")
	var output := []
	if OS.execute("reg", args, output) != 0 or output.is_empty():
		return PackedStringArray()
	return reg_output_values(String(output[0]), value)


## Values from the output of "reg query" ("    path    REG_SZ    C:\GOG Games\MAX").
static func reg_output_values(text: String, value: String) -> PackedStringArray:
	var out := PackedStringArray()
	for line in text.split("\n"):
		var parts := line.strip_edges().split("    ", false)
		if parts.size() >= 3 and parts[0].strip_edges().to_lower() == value.to_lower() \
				and parts[1].strip_edges().begins_with("REG_"):
			out.append(parts[2].strip_edges().replace("\\", "/"))
	return out
