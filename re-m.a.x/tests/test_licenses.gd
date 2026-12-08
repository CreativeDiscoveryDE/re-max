extends GutTest
## Licence notes stay complete: the exported copy of the licence matches the repository's,
## and every font the game ships is named in THIRD_PARTY_NOTICES.md with its licence text present.

const NOTICES := "res://licenses/THIRD_PARTY_NOTICES.md"


func test_exported_licence_matches_repository_licence() -> void:
	var root := ProjectSettings.globalize_path("res://").path_join("../LICENSE").simplify_path()
	if not FileAccess.file_exists(root):
		pass_test("no repository root (exported or copied project)")
		return
	assert_eq(FileAccess.get_file_as_string("res://licenses/LICENSE.txt"), FileAccess.get_file_as_string(root))


func test_every_font_is_listed_in_notices() -> void:
	var notices := FileAccess.get_file_as_string(NOTICES)
	assert_false(notices.is_empty(), "notices missing")
	for dir in ["res://assets/fonts/", "res://assets/fonts/map/"]:
		for file in DirAccess.get_files_at(dir):
			if file.get_extension() in ["ttf", "otf", "woff", "woff2"]:
				assert_string_contains(notices, file)


func test_licence_texts_named_in_notices_exist() -> void:
	var notices := FileAccess.get_file_as_string(NOTICES)
	var regex := RegEx.create_from_string("`([A-Za-z0-9-]+\\.txt)`")
	for m in regex.search_all(notices):
		var name := m.get_string(1)
		if name == "OFL.txt":       # GUT's own, lives in addons/gut/fonts/
			continue
		if name.begins_with("OFL-"):    # blender/ folder, outside the Godot project
			continue
		assert_true(FileAccess.file_exists("res://licenses/" + name), name)
