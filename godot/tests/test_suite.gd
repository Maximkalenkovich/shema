class_name TestSuite
extends RefCounted
## База для наборов тестов: check копит ошибки, run_tests.gd их печатает.

var failures: PackedStringArray = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func check_eq(actual: Variant, expected: Variant, message: String) -> void:
	if actual != expected:
		failures.append("%s: ожидалось %s, получено %s" % [message, expected, actual])
