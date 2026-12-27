extends RefCounted
## Small assertion helper for the META tests.
var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("PASS ", what)
	else:
		failed += 1
		print("FAIL ", what)


func finish(tree: SceneTree) -> void:
	print("%d passed, %d failed" % [passed, failed])
	tree.quit(1 if failed > 0 else 0)
