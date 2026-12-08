extends GutTest
## Setup dialog technology: installation search (InstallFinder) and package building (PackBuilder).

const FAKE := "user://test_install/"
const TEST_PACK := "user://test_original.pck"


func after_each() -> void:
	_remove_tree(ProjectSettings.globalize_path(FAKE))
	DirAccess.remove_absolute(TEST_PACK)


func test_reads_steam_library_paths_from_vdf() -> void:
	var vdf := '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"C:\\\\Program Files (x86)\\\\Steam"\n' \
			+ '\t\t"label"\t\t""\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"D:\\\\SteamLibrary"\n\t}\n}\n'
	assert_eq(InstallFinder.library_paths(vdf),
			PackedStringArray(["C:\\Program Files (x86)\\Steam", "D:\\SteamLibrary"]))
	assert_eq(InstallFinder.library_paths('"path"\t\t"/home/x/.steam/debian-installation"'),
			PackedStringArray(["/home/x/.steam/debian-installation"]))


func test_reads_values_from_reg_query_output() -> void:
	var text := "\r\nHKEY_LOCAL_MACHINE\\SOFTWARE\\WOW6432Node\\GOG.com\\Games\\1207658904\r\n" \
			+ "    path    REG_SZ    C:\\GOG Games\\MAX\r\n\r\nEnd of search: 1 match(es) found.\r\n"
	assert_eq(InstallFinder.reg_output_values(text, "path"), PackedStringArray(["C:/GOG Games/MAX"]))
	assert_eq(InstallFinder.reg_output_values(text, "exe"), PackedStringArray())


## CD layout: lower-case file names, everything below max/, language folders beside it.
func test_finds_install_below_chosen_folder_and_its_languages() -> void:
	var disc := ProjectSettings.globalize_path(FAKE + "disc")
	DirAccess.make_dir_recursive_absolute(disc.path_join("max/german"))
	DirAccess.make_dir_recursive_absolute(disc.path_join("max/french"))
	FileAccess.open(disc.path_join("max/max.res"), FileAccess.WRITE).close()
	assert_eq(InstallFinder.resolve(disc), disc.path_join("max"), "eine Ebene tiefer gefunden")
	assert_eq(InstallFinder.resolve(disc.path_join("max")), disc.path_join("max"))
	assert_eq(InstallFinder.resolve(ProjectSettings.globalize_path(FAKE)), "", "zwei Ebenen sind zu tief")
	var langs := InstallFinder.languages(disc.path_join("max"))
	langs.sort()
	assert_eq(langs, PackedStringArray(["de", "en", "fr"]))


## Small package with one file of each kind; the resources in it match what the
## AssetBuilder builds, and the .import redirect points to them.
func test_builds_pack_with_redirected_resources() -> void:
	var root := OriginalFiles.root()
	if root.is_empty():
		pending("keine Original-Installation in original/")
		return
	var files := PackedStringArray(["assets/ui/MLOGO.png", "assets/maps/snow_1/snow_1.json",
			"assets/maps/snow_1/snow_1_minimap.png", "assets/audio/sfx_ui/ping.wav"])
	var pack := PackBuilder.new()
	assert_true(pack.begin(root, TEST_PACK, files), pack.error)
	while not pack.step():
		pass
	assert_true(pack.finish(), pack.error)
	assert_eq(pack.missing.size(), 0)
	assert_false(DirAccess.dir_exists_absolute(pack.temp_dir), "Zwischendateien aufgeräumt")
	assert_gt(FileAccess.open(TEST_PACK, FileAccess.READ).get_length(), 500000, "Bilddaten im Paket")
	# Load without replacing: the project files stay, only res://.original/ is added.
	assert_true(ProjectSettings.load_resource_pack(TEST_PACK, false))
	var builder := AssetBuilder.new()
	builder.open(root)
	var tex := load(PackBuilder.STORE + "assets/ui/MLOGO.png.res") as Texture2D
	assert_not_null(tex, "Bild im Paket")
	if tex:
		var want := builder.build("assets/ui/MLOGO.png") as Image
		assert_eq(Vector2i(tex.get_size()), want.get_size())
		var got := tex.get_image()                   # without a graphics card (headless) there is no image
		if got:
			got.convert(want.get_format())
			assert_eq(got.get_data(), want.get_data(), "verlustfrei gespeichert")
	var wav := load(PackBuilder.STORE + "assets/audio/sfx_ui/ping.wav.res") as AudioStreamWAV
	assert_not_null(wav, "Sound im Paket")
	if wav:
		assert_eq(wav.format, AudioStreamWAV.FORMAT_QOA)


func _remove_tree(dir: String) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for sub in da.get_directories():
		_remove_tree(dir.path_join(sub))
	for f in da.get_files():
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
