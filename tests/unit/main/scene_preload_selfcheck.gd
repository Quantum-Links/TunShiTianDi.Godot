extends SceneTree
## 游戏脚本不能 preload 场景。启动画面在后台加载主场景时，编译脚本和加载场景的
## 两个线程会互相等待，游戏停在标题图。

var checks := 0
var failures := 0


func _initialize() -> void:
	var pattern := RegEx.create_from_string("preload\\(\\s*[\"'][^\"']+\\.tscn[\"']")
	_scan("res://game", pattern)
	if checks == 0:
		failures += 1
		printerr("FAIL no scripts found")
	print("SMOKE SCENE PRELOAD ", "OK" if failures == 0 else "FAILED", " checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func _scan(folder: String, pattern: RegEx) -> void:
	for name in DirAccess.get_directories_at(folder):
		_scan(folder.path_join(name), pattern)
	for name in DirAccess.get_files_at(folder):
		if name.get_extension() != "gd":
			continue
		checks += 1
		var path := folder.path_join(name)
		if pattern.search(FileAccess.get_file_as_string(path)) != null:
			failures += 1
			printerr("FAIL ", path, " preloads a scene")
