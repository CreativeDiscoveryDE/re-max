class_name OriginalPackLoader
extends Node
## First autoload: loads the package with the files from the original (user://original.pck) before
## anything else needs them. The package is built by the setup dialog (scenes/original_setup/) with
## PackBuilder from the player's installation. If it is missing or does not match the build list, the
## game shows the setup dialog instead of the intro.
##
## In the editor the files lie in the project; there the package is only loaded with "-- --original-pack"
## and the dialog only shown with "-- --original-setup" (for trying it out).

const PACK := "user://original.pck"
const CONFIG := "user://original.cfg"
const SETUP_SCENE := "res://scenes/original_setup/original_setup.tscn"
const FORMAT := 1                          # increase when the layout of the package changes

var loaded := false                        # package loaded
var needs_setup := false                   # show the setup dialog


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var use_pack := not OS.has_feature("editor") or "--original-pack" in args
	if use_pack and is_pack_current():
		loaded = load_pack()
	needs_setup = "--original-setup" in args or (use_pack and not loaded)


func _ready() -> void:
	if needs_setup:
		get_tree().change_scene_to_file.call_deferred(SETUP_SCENE)


## Load the package and register the UIDs of its files (scenes refer to them via uid://).
func load_pack() -> bool:
	if not ProjectSettings.load_resource_pack(PACK):
		push_error("OriginalPack: %s ließ sich nicht laden" % PACK)
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(AssetBuilder.MANIFEST))
	if data is Dictionary:
		register_uids(data.files)
	return true


static func register_uids(files: Dictionary) -> void:
	for rel: String in files:
		var uid: String = files[rel].get("uid", "")
		if uid.is_empty():
			continue
		var id := ResourceUID.text_to_id(uid)
		if ResourceUID.has_id(id):
			ResourceUID.set_id(id, "res://" + rel)
		else:
			ResourceUID.add_id(id, "res://" + rel)


## Package present and built with this build list?
static func is_pack_current() -> bool:
	if not FileAccess.file_exists(PACK):
		return false
	var cfg := ConfigFile.new()
	return cfg.load(CONFIG) == OK and cfg.get_value("pack", "stamp", "") == stamp()


## ID of the build list: if it changes (update), the package is rebuilt.
static func stamp() -> String:
	return "%d-%s" % [FORMAT, FileAccess.get_md5(AssetBuilder.MANIFEST)]


## Folder of the installation the package was built from; "" if none yet.
static func saved_root() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG) != OK:
		return ""
	return cfg.get_value("install", "root", "")


static func save_config(root: String, current_stamp: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(CONFIG)
	cfg.set_value("install", "root", root)
	cfg.set_value("pack", "stamp", current_stamp)
	cfg.save(CONFIG)
