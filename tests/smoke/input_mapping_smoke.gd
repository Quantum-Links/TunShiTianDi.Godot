extends SceneTree
## 桌面和 -- --touch-controls 各跑一次。事件从 InputMap 进入游戏，配置与玩家隔离。

const PAD := 8
var app: GameApplication
var fails := 0
var checks := 0
var output := "user://InputMapping/"


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		printerr("FAIL ", label)


func frames(n := 4) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output + name + ".png")


func send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func key(value: Key, down: bool, logical_only := false) -> void:
	var event := InputEventKey.new()
	if not logical_only:
		event.physical_keycode = value
	event.keycode = value
	event.pressed = down
	send(event)


func tap(value: Key) -> void:
	key(value, true)
	await frames()
	key(value, false)
	await frames()


func button(value: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = PAD
	event.button_index = value
	event.pressed = down
	send(event)


func stick(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = PAD
	event.axis = axis
	event.axis_value = value
	send(event)


func finger(index: int, down: bool, pos: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = down
	event.position = pos
	send(event)


func touch_test() -> void:
	var pad := app.touch_controls
	var a: Control = pad.get_node("Confirm")
	var b: Control = pad.get_node("Cancel")
	check(pad.visible and pad._center(a).x > pad._center(b).x, "旧配置默认开启虚拟键")
	app.menu.selection = 8
	var location := pad._center(a)
	finger(0, true, location)
	await frames()
	finger(0, false, location)
	await frames()
	check(pad._center(a).x < pad._center(b).x and GameplaySettings.swap_touch_ab(), "触屏 A/B 互换")
	app.menu.selection = 0
	await tap(KEY_J)
	finger(0, true, pad._center(b))
	await frames()
	finger(0, false, pad._center(b))
	await frames()
	check(app.menu is InputMappingMenu and not app.menu.listening, "触屏 B 取消录入并停在原行")
	await tap(KEY_X)
	check(app.menu.entries[app.menu.selection].menu_label == "按键映射", "返回按键映射入口")
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_J)
	check(app.menu.title == "常用设置", "进入常用设置")
	await tap(KEY_UP)
	await tap(KEY_UP)
	await shot("virtual")
	check(app.menu.entries[app.menu.selection].caption == "虚拟按键", "虚拟按键设置")
	var option: FieldSettings.Option = app.menu.entries[app.menu.selection]
	check(option.value_text == "自动" and GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.AUTO,
			"默认自动模式")
	# 自动 -> 开启 -> 关闭，第二次触屏按 A 切到关闭并释放按住的 A。
	for _step in 2:
		finger(0, true, pad._center(a))
		await frames()
		finger(0, false, pad._center(a))
		await frames()
	check(not pad.visible and not Input.is_action_pressed("fc_confirm"), "关闭虚拟键释放按住的 A")
	GameplaySettings.settings = null
	pad.refresh_controls()
	check(not pad.visible and GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.OFF,
			"重新加载后保持关闭")
	Input.joy_connection_changed.emit(PAD, true)
	Input.joy_connection_changed.emit(PAD, false)
	check(not pad.visible, "断开手柄不会覆盖手动关闭")
	finger(0, true, Vector2(320, 100))
	check(not pad.visible, "单指不会误开")
	finger(1, true, Vector2(420, 100))
	finger(0, false, Vector2(320, 100))
	finger(1, false, Vector2(420, 100))
	await frames()
	check(pad.visible and pad._down == 0 and GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.ON,
			"双指恢复且没有残留输入")
	check(option.value_text == "开启" and option.can_adjust(-1) and not option.can_adjust(1), "恢复后开关和箭头同步")
	await tap(KEY_LEFT)
	check(pad.visible and option.value_text == "自动", "按左切回自动")
	await tap(KEY_LEFT)
	check(not pad.visible and option.value_text == "关闭", "再按左关闭")
	await tap(KEY_RIGHT)
	check(pad.visible and option.value_text == "自动", "按右切回自动")
	var pad_press := InputEventJoypadButton.new()
	pad_press.device = PAD
	pad_press.button_index = JOY_BUTTON_LEFT_SHOULDER
	pad_press.pressed = true
	Input.parse_input_event(pad_press)
	Input.flush_buffered_events()
	await frames()
	check(not pad.visible, "自动模式收到手柄按键后自动隐藏")
	Input.joy_connection_changed.emit(PAD, false)
	await frames()
	check(pad.visible, "自动模式断开手柄后自动恢复")
	await tap(KEY_RIGHT)
	check(pad.visible and option.value_text == "开启", "按右切到常开")
	Input.joy_connection_changed.emit(PAD, true)
	Input.parse_input_event(pad_press)
	Input.flush_buffered_events()
	await frames()
	check(pad.visible, "常开模式收到手柄按键仍保持虚拟按键开启")
	Input.joy_connection_changed.emit(PAD, false)
	check(pad.visible, "拔掉手柄保持虚拟按键开启")
	await tap(KEY_X)
	await tap(KEY_UP)
	await tap(KEY_UP)
	await tap(KEY_J)
	check(app.menu is InputMappingMenu, "从常用设置回到映射")


func run() -> void:
	output += "touch/" if GameDisplay.touch_enabled else "desktop/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	GameplaySettings.settings_path = output + "settings.json"
	var file := FileAccess.open(GameplaySettings.settings_path, FileAccess.WRITE)
	file.store_string('{"goldMultiplier":4,"inputMemory":true}')
	file.close()
	GameplaySettings.settings = null
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await frames(8)
	check(app.records_active and app.menu is RecordPanel and not app.title_scene.visible, "直接进入主菜单")
	await shot("main")
	await tap(KEY_X)
	check(app.records_active and app.menu is RecordPanel, "主界面返回不会退到提示页")
	app.begin_new_game()
	app.return_to_world()
	GameMenus.show_field_command_menu(app, GameMenus.FieldCommand.SETTINGS)
	await frames()
	await tap(KEY_J)
	check(app.menu.title == "设置", "从行军菜单进入设置")
	await tap(KEY_UP)
	await tap(KEY_UP)
	await frames()
	await shot("settings")
	await tap(KEY_J)
	check(app.menu is InputMappingMenu, "确认打开按键映射")
	if not app.menu is InputMappingMenu:
		quit(1)
		return
	var panel: InputMappingMenu = app.menu
	await shot("mapping")
	await tap(KEY_J)
	check(panel.listening, "等待新键")
	await shot("listening")
	await tap(KEY_ESCAPE)
	check(app.menu == panel and not panel.listening, "Esc 取消")
	await tap(KEY_J)
	panel.poll_capture(11.0, 0)
	check(not panel.listening and InputBindings.captions("move_up")[0].contains("W"), "超时不改键")
	if GameDisplay.touch_enabled:
		await touch_test()
		panel = app.menu
	for i in 4:
		await tap(KEY_DOWN)
	check(panel.selection == 4 and panel._notice.is_empty(), "方向键连续选中确认并清除提示")
	await tap(KEY_J)
	key(KEY_Q, true)
	await frames()
	check(panel.listening and panel.selection == 4, "等新键松开")
	key(KEY_Q, false)
	await frames()
	check(not panel.listening and InputBindings.captions("fc_confirm")[0] == "Q", "确认键改为 Q")
	await tap(KEY_J)
	check(not panel.listening, "旧确认键已解除")
	await tap(KEY_Q)
	await tap(KEY_X)
	check(app.menu == panel and not panel.listening, "映射已占用的取消键不会退出")
	key(KEY_Q, true)
	check(Input.is_action_pressed("fc_cancel") and not Input.is_action_pressed("fc_confirm"), "键盘冲突自动互换")
	key(KEY_Q, false)
	await frames()
	await tap(KEY_X)
	button(JOY_BUTTON_B, true)
	await frames()
	button(JOY_BUTTON_B, false)
	await frames()
	check(InputBindings.captions("fc_confirm")[1] == "B" and InputBindings.captions("fc_cancel")[1] == "A",
			"手柄 A/B 交换")
	await tap(KEY_UP)
	check(panel.selection == 3, "改键后按上选择方向")
	button(JOY_BUTTON_B, true)
	await frames()
	button(JOY_BUTTON_B, false)
	await frames()
	stick(JOY_AXIS_LEFT_X, 0.16)
	stick(JOY_AXIS_RIGHT_X, 0.93)
	await frames()
	stick(JOY_AXIS_RIGHT_X, 0.0)
	await frames()
	check(not panel.listening and panel.selection == 3, "摇杆过滤漂移且不移动光标")
	await shot("mapped")
	panel.selection = 6
	await tap(KEY_X)
	stick(JOY_AXIS_TRIGGER_LEFT, 0.88)
	await frames()
	stick(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await frames()
	panel.selection = 7
	await tap(KEY_X)
	key(KEY_U, true, true)
	await frames()
	key(KEY_U, false, true)
	await frames()
	check(not panel.listening and InputBindings.captions("fc_select")[0] == "U", "只有逻辑键码的外接键盘")
	GameplaySettings.settings = null
	InputMap.load_from_project_settings()
	InputBindings.apply_saved()
	if GameDisplay.touch_enabled:
		check(GameplaySettings.swap_touch_ab(), "修改实体键后仍保留虚拟键排列")
	key(KEY_U, true, true)
	stick(JOY_AXIS_TRIGGER_LEFT, 0.93)
	await frames()
	check((app.held_dialogue_buttons & 0x30) == 0x30, "选择和开始从外接键盘和扳机键进入游戏")
	stick(JOY_AXIS_TRIGGER_LEFT, 0.0)
	key(KEY_U, false, true)
	await frames()
	check((app.held_dialogue_buttons & 0x30) == 0, "松开扳机和外接键盘后不粘键")
	stick(JOY_AXIS_RIGHT_X, 0.96)
	check(Input.is_action_pressed("move_right"), "重启保留右摇杆")
	stick(JOY_AXIS_RIGHT_X, 0.0)
	button(JOY_BUTTON_DPAD_RIGHT, true)
	check(Input.is_action_pressed("move_right"), "重绑摇杆不影响十字键")
	button(JOY_BUTTON_DPAD_RIGHT, false)
	button(JOY_BUTTON_A, true)
	check(Input.is_action_pressed("fc_cancel"), "重启保留手柄")
	button(JOY_BUTTON_A, false)
	key(KEY_X, true)
	check(Input.is_action_pressed("fc_confirm"), "重启保留键盘")
	key(KEY_X, false)
	await frames()
	check(GameplaySettings.gold_multiplier() == 4, "保留其他配置")
	panel.selection = panel.entries.size() - 1
	await tap(KEY_X)
	await tap(KEY_UP)
	check(InputBindings.captions("fc_confirm")[0] == "X", "移动光标取消恢复默认")
	await tap(KEY_DOWN)
	await tap(KEY_X)
	check(InputBindings.captions("fc_confirm")[0] == "X", "再次选择恢复时仍需确认")
	await tap(KEY_X)
	check(InputBindings.captions("fc_confirm")[0].contains("J") and InputBindings.captions("fc_confirm")[1] == "A"
			and not GameplaySettings.swap_touch_ab(), "恢复全部默认映射")
	await tap(KEY_X)
	check(app.menu != panel and app.menu.entries[app.menu.selection].menu_label == "按键映射", "恢复默认后原按键可返回")
	print("MAPPING touch=", GameDisplay.touch_enabled, " checks=", checks, " FAILS=", fails)
	quit(1 if fails else 0)
