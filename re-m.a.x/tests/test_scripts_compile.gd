extends GutTest
## Every script of the game can be loaded and compiled – also catches typos and wrong calls in
## scenes the rule tests do not start (display, menus, AI).

const DIRS := ["res://scripts", "res://scenes", "res://tests"]


func test_all_scripts_compile() -> void:
	var broken: Array[String] = []
	var count := 0
	for path in _scripts():
		count += 1
		var script := load(path) as GDScript
		if script == null or not script.can_instantiate():
			broken.append(path)
	assert_gt(count, 50, "Skripte gefunden")
	assert_eq(broken, [] as Array[String], "fehlerhafte Skripte")


func _scripts() -> Array[String]:
	var result: Array[String] = []
	var todo: Array = DIRS.duplicate()
	while not todo.is_empty():
		var dir: String = todo.pop_back()
		for sub in DirAccess.get_directories_at(dir):
			todo.append(dir + "/" + sub)
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".gd"):
				result.append(dir + "/" + file)
	return result
