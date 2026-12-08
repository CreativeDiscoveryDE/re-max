extends Control
## Setup dialog on the first start (OriginalPack): finds the original installation of M.A.X.
## (InstallFinder) or lets the player choose the folder, builds the package from it
## (PackBuilder) and restarts the game. Uses nothing from the original itself.

const SOURCE_KEYS := {own = "SETUP_SOURCE_OWN", steam = "SETUP_SOURCE_STEAM", gog = "SETUP_SOURCE_GOG",
		disc = "SETUP_SOURCE_DISC", chosen = "SETUP_SOURCE_CHOSEN"}
const LANGUAGE_NAMES := {en = "English", de = "Deutsch", fr = "Français", it = "Italiano"}

var _installs: Array[Dictionary] = []
var _pack: PackBuilder
var _status_key := ""
var _status_arg := ""

@onready var _list: ItemList = %Installs
@onready var _status: Label = %Status
@onready var _progress: ProgressBar = %Progress
@onready var _choose: Button = %Choose
@onready var _build: Button = %Build
@onready var _quit: Button = %Quit
@onready var _folder: FileDialog = %FolderDialog
@onready var _language: OptionButton = %LanguageSelect


func _ready() -> void:
	_use_system_cursor()
	_fill_languages()
	_language.item_selected.connect(_on_language_selected)
	_choose.pressed.connect(_folder.popup_centered_ratio.bind(0.6))
	_build.pressed.connect(_start_build)
	_quit.pressed.connect(get_tree().quit)
	_folder.dir_selected.connect(_on_dir_selected)
	_list.item_selected.connect(func(_i: int) -> void: _update_buttons())
	_progress.hide()
	_installs = InstallFinder.find_all()
	_fill_list()
	if _installs.is_empty():
		_set_status("SETUP_NONE_FOUND")
	else:
		_list.select(0)
		_set_status("SETUP_FOUND")
	_update_buttons()


## Generic system pointer: the game's pointers come from the original (the hand is
## set as the project pointer) and are missing without the package; the intro also hid it.
func _use_system_cursor() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for shape in Input.CURSOR_HELP + 1:
		Input.set_custom_mouse_cursor(null, shape as Input.CursorShape)


## Languages as in the settings menu; the saved one is chosen, English on the first start.
func _fill_languages() -> void:
	_language.clear()
	var locales: Array[String] = []
	for loc in TranslationServer.get_loaded_locales():
		if loc not in locales:
			locales.append(loc)
	locales.sort()
	for loc in locales:
		var translation := TranslationServer.get_translation_object(loc)
		var lang_name := String(translation.get_message("LANGUAGE_NAME")) if translation else ""
		_language.add_item(lang_name if not lang_name.is_empty() else TranslationServer.get_locale_name(loc))
		_language.set_item_metadata(_language.item_count - 1, loc)
		if loc == Settings.locale:
			_language.select(_language.item_count - 1)


func _on_language_selected(index: int) -> void:
	Settings.locale = _language.get_item_metadata(index)
	TranslationServer.set_locale(Settings.locale)
	Settings.save_settings()                 # applies right away in the game too, after the restart
	_fill_list()
	_set_status(_status_key, _status_arg)


## Hint below the list; key and value are kept so that it changes along with the language.
func _set_status(key: String, arg := "") -> void:
	_status_key = key
	_status_arg = arg
	if key.is_empty():
		_status.text = ""
	elif tr(key).contains("%s"):
		_status.text = tr(key) % arg
	else:
		_status.text = tr(key)


func _fill_list() -> void:
	var selected := _list.get_selected_items()
	_list.clear()
	for install in _installs:
		var langs := PackedStringArray()
		for code: String in install.languages:
			langs.append(LANGUAGE_NAMES.get(code, code))
		# One line (the ItemList drops line breaks in this icon mode); the full path is in the tooltip.
		var index := _list.add_item("%s – %s – %s" % [tr(SOURCE_KEYS[install.source]), ", ".join(langs), install.path])
		_list.set_item_tooltip(index, install.path)
	if selected.size() and selected[0] < _list.item_count:
		_list.select(selected[0])


func _on_dir_selected(dir: String) -> void:
	var path := InstallFinder.resolve(dir)
	if path.is_empty():
		_set_status("SETUP_NOT_INSTALL", dir)
		return
	for i in _installs.size():
		if _installs[i].path.simplify_path() == path.simplify_path():
			_list.select(i)
			_update_buttons()
			return
	_installs.push_front({path = path, source = "chosen", languages = InstallFinder.languages(path)})
	_fill_list()
	_list.select(0)
	_set_status("SETUP_FOUND")
	_update_buttons()


func _update_buttons() -> void:
	_build.disabled = _pack != null or _list.get_selected_items().is_empty()
	_choose.disabled = _pack != null


func _start_build() -> void:
	var install: Dictionary = _installs[_list.get_selected_items()[0]]
	_pack = PackBuilder.new()
	_update_buttons()
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _pack.begin(install.path):
		_fail(_pack.error)
		return
	_progress.max_value = _pack.total
	_progress.value = 0
	_progress.show()
	_set_status("SETUP_BUILDING")
	while not _pack.step(40):
		_progress.value = _pack.done
		await get_tree().process_frame
	_progress.value = _pack.total
	_set_status("SETUP_WRITING")
	await get_tree().process_frame
	if not _pack.finish():
		_fail(_pack.error)
		return
	if _pack.missing.size():
		print("Startdialog: %d Dateien fehlen in dieser Installation (z. B. %s)" % [_pack.missing.size(), _pack.missing[0]])
	_set_status("SETUP_DONE")
	await get_tree().create_timer(1.0).timeout
	_restart()


func _fail(message: String) -> void:
	_set_status("SETUP_ERROR", message)
	_pack = null
	_progress.hide()
	_list.mouse_filter = Control.MOUSE_FILTER_STOP
	_update_buttons()


## Restart: the package must be loaded before the other autoloads and scenes start.
func _restart() -> void:
	var args := OS.get_cmdline_args()
	var user_args := OS.get_cmdline_user_args()
	var setup_at := user_args.find("--original-setup")      # not the dialog once more
	if setup_at >= 0:
		user_args.remove_at(setup_at)
	if user_args.size():
		args.append("--")
		args.append_array(user_args)
	OS.set_restart_on_exit(true, args)
	get_tree().quit()
