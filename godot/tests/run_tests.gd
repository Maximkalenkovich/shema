extends SceneTree
## Запуск без окна:
##   godot --headless --path godot --script res://tests/run_tests.gd
## Выполняет методы test_* во всех tests/test_*.gd, код выхода 1 при ошибках.

const TESTS_DIR := "res://tests/"


func _init() -> void:
	var failed := 0
	var passed := 0
	for file in DirAccess.get_files_at(TESTS_DIR):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var suite: TestSuite = load(TESTS_DIR + file).new()
		for method in suite.get_method_list():
			var test_name: String = method.name
			if not test_name.begins_with("test_"):
				continue
			suite.failures.clear()
			suite.call(test_name)
			if suite.failures.is_empty():
				passed += 1
			else:
				failed += 1
				printerr("FAIL %s::%s — %s" % [file, test_name, "; ".join(suite.failures)])
	print("Тесты: %d прошло, %d упало." % [passed, failed])
	quit(1 if failed > 0 else 0)
