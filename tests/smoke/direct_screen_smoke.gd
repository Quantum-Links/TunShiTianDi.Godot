extends SceneTree
## 窗口实测掌机性能模式。直接画到屏幕后主画面读不回来，所以截取真实屏幕，与默认模式逐像素比较。
## 测试窗口会置顶，期间不要遮挡。
const V = preload("res://tests/smoke/native_smoke_validation.gd")
# 中间图与窗口的颜色精度可能不同，允许末位取整差一级。
const TOLERANCE := 1
var app: GameApplication
var errors := 0
var output := "user://DirectScreen"
var cover: CanvasLayer


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ", message)
		errors += 1


## 时间停住，连续重画同一帧，等窗口管理器显示出来再截屏。
## 先换成纯色画面并确认它已经上屏，避免把没有换帧的旧画面当成结果。
func _screen(direct: bool, tag: String) -> Image:
	GameplaySettings.settings.handheld_mode = direct
	cover.show()
	var blank := await _grab()
	for at in [Vector2i(4, 4), blank.get_size() / 2, blank.get_size() - Vector2i(5, 5)]:
		check(at.x > 0 and at.y > 0 and blank.get_pixelv(at).is_equal_approx(Color.MAGENTA),
				"%s presents new frames, direct=%s" % [tag, direct])
	cover.hide()
	var image := await _grab()
	image.save_png(output.path_join("%s-%s.png" % [tag, "direct" if direct else "normal"]))
	return image


func _grab() -> Image:
	for i in 6:
		app.render_frame()
		await RenderingServer.frame_post_draw
	OS.delay_msec(120)
	var image := DisplayServer.screen_get_image(root.current_screen)
	if image == null or image.is_empty():
		return Image.create_empty(1, 1, false, Image.FORMAT_RGB8)
	image = image.get_region(Rect2i(root.position - DisplayServer.screen_get_position(root.current_screen), root.size))
	image.convert(Image.FORMAT_RGB8)
	# 左下角 2×2 个像素由触发换帧的空视口占用。
	image.fill_rect(Rect2i(0, image.get_height() - 2, 2, 2), Color.BLACK)
	return image


func _compare(tag: String) -> void:
	Engine.time_scale = 0.0
	var normal := await _screen(false, tag)
	check(not app.direct_screen.active and app.get_node("Background").visible, tag + " default path")
	var direct := await _screen(true, tag)
	check(app.direct_screen.active, tag + " direct path")
	var restored := await _screen(false, tag)
	Engine.time_scale = 1.0
	check(normal.get_size() == root.size and direct.get_size() == normal.get_size(), tag + " size")
	var before := normal.get_data()
	var after := direct.get_data()
	var again := restored.get_data()
	var most := 0
	var drift := 0
	var lit := 0
	for i in before.size():
		most = maxi(most, absi(before[i] - after[i]))
		drift = maxi(drift, absi(before[i] - again[i]))
		lit += int(before[i] > 32)
	print(tag, " ", root.size, " max difference=", most, " restored=", drift, " lit=", lit)
	check(lit > before.size() / 100, tag + " captured picture")
	check(drift == 0, tag + " still frame and clean restore")
	check(most <= TOLERANCE, tag + " same picture")


func _run() -> void:
	if not DirectScreen.supported():
		printerr("Requires a window and native OpenGL")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var at := args.find("--native-output")
	if at >= 0 and at + 1 < args.size():
		output = args[at + 1]
	DirAccess.make_dir_recursive_absolute(output)
	GameplaySettings.settings_path = output.path_join("settings.json")
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	GameplaySettings.settings.fullscreen = false
	check(not GameplaySettings.handheld_mode(), "off by default")
	cover = CanvasLayer.new()
	cover.layer = 128
	var fill := ColorRect.new()
	fill.color = Color.MAGENTA
	fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.add_child(fill)
	root.add_child(cover)
	# 玩家可能开着这个模式启动游戏，第一帧就要正常显示。
	GameplaySettings.settings.handheld_mode = true
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	root.mode = Window.MODE_WINDOWED
	root.borderless = true
	root.always_on_top = true
	root.position = Vector2i.ZERO
	root.size = Vector2i(1024, 768)
	for i in 4:
		await process_frame
	app.set_process(false)
	app.ui_scene.frozen = true
	await _screen(true, "startup")
	await _compare("title")
	app.begin_new_game()
	app.return_to_world()
	V.validation_teleport(app, 386, 387, 0x7F, 2)
	await _compare("village")
	root.size = Vector2i(1280, 720)
	for i in 4:
		await process_frame
	await _compare("village-wide")
	GameMenus.show_commands(app)
	await _compare("menu")
	app.return_to_world()

	# 翻正只在渲染端进行，节点和鼠标坐标不变。
	var transform := root.get_final_transform()
	await _screen(true, "input")
	check(root.get_final_transform() == transform, "input transform unchanged")
	# 截图要临时读回主画面。
	var path := output.path_join("capture.png")
	app.capture_frame(path)
	var shot := Image.load_from_file(path)
	check(shot != null and shot.get_size() == root.size, "capture while direct")
	app.render_frame()
	check(app.direct_screen.active, "direct again after capture")
	# CRT 滤镜需要读屏，开启后自动走默认路径，关闭后恢复。
	GameplaySettings.settings.crt_filter = true
	app.render_frame()
	check(app.crt_layer.visible and not app.direct_screen.active, "CRT uses the default path")
	GameplaySettings.settings.crt_filter = false
	app.render_frame()
	check(app.direct_screen.active, "direct again after CRT")

	GameplaySettings.settings.handheld_mode = false
	app.set_process(true)
	GameBattle.start_fixed_battle(app, 0)
	for i in 900:
		if V.validation_has_battle(app) and V.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND:
			break
		if V.validation_is_dialogue(app):
			V.validation_confirm(app)
		await process_frame
	check(V.validation_battle_phase(app) == BattlePhase.FIRST_COMMAND, "battle menu")
	app.set_process(false)
	await _compare("battle")
	app.free()
	await process_frame
	print("Direct screen errors=", errors)
	quit(0 if errors == 0 else 1)
