extends SceneTree
## 分别用键盘动作和触屏方向盘验证设置行。测试只写入独立配置。

var app: GameApplication
var panel: MenuPanel
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _press(action: StringName) -> void:
	if GameDisplay.touch_enabled:
		var pad: TouchControls = app.get_node("TouchControls")
		var key := pad._keys[TouchControls.ACTIONS.find(action)]
		for down in [true, false]:
			var event := InputEventScreenTouch.new()
			event.index = 0
			event.position = key.get_global_transform_with_canvas() * (key.size * 0.5)
			event.pressed = down
			Input.parse_input_event(event)
			Input.flush_buffered_events()
			await process_frame
	else:
		Input.action_press(action)
		await process_frame
		await process_frame
		Input.action_release(action)
	for i in 5:
		await process_frame


func _visible(caption: String) -> bool:
	for node in app.ui_scene.find_children("*", "Label", true, false):
		if node.is_visible_in_tree() and node.text == caption:
			return true
	return false


func _run() -> void:
	GameplaySettings.settings_path = "user://SettingsCycle/test.json"
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://SettingsCycle"))
	var file := FileAccess.open(GameplaySettings.settings_path, FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.begin_new_game()
	app.return_to_world()
	_check(app.text_speed_raw == 0 and not GameplaySettings.instant_dialogue(), "normal uses the former fast speed")
	GameplaySettings.set_master_volume(3)
	GameMenus.show_field_command_menu(app, GameMenus.FieldCommand.SETTINGS)
	for i in 8:
		await process_frame
	await _press("fc_confirm")
	var titles := ["常用设置", "画面设置", "游戏辅助", "按键映射", "返回标题界面"]
	_check(app.menu.entries.size() == titles.size() and not _visible("1/2"), "one settings index")
	for title in titles:
		_check(_visible(title), "visible link " + title)
	var toggle := ["关闭", "开启"]
	var rewards := ["0倍", "1倍", "2倍", "4倍", "8倍"]
	await _enter(titles[0])
	_check(panel.entries.size() == (6 if GameDisplay.touch_enabled else 5), "common options")
	_check(panel.entries.back().caption == "语言", "language option last")
	# 从当前菜单切换并切回，确认已显示的标签立即刷新，键盘和触屏都能返回首行。
	for step in panel.entries.size() - 1:
		await _press("move_down")
	await _press("move_right")
	_check(_visible("語言") and _visible("背景音樂"), "traditional labels after switch")
	await _press("move_left")
	_check(_visible("语言") and _visible("背景音乐"), "simplified labels after switch")
	for step in panel.entries.size() - 1:
		await _press("move_up")
	await _cycle(["文字速度", "音量", "背景音乐", "按键记忆"],
			[["正常", "瞬间"], ["0%", "25%", "50%", "75%", "100%"], ["FC版", "增强版"], toggle], [0, 3, 0, 0])
	await _press("fc_confirm")
	_check(GameplaySettings.input_memory(), "remember settings cursor")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://SettingsCycle/memory.png")
	_check(_visible("虚拟按键") == GameDisplay.touch_enabled, "touch toggle on mobile only")
	_check(_visible("关闭后双指轻点屏幕即可恢复") == GameDisplay.touch_enabled, "virtual button hint")
	await _leave(titles[0])
	await _press("move_down")
	await _enter(titles[1])
	_check(not _visible("关闭后双指轻点屏幕即可恢复"), "no touch hint in display")
	_check(not app.crt_layer.visible and not GameplaySettings.crt_filter(), "CRT starts disabled")
	await _cycle(["字体风格"], [["黑体", "像素"]], [0])
	for spec in [
		[1, "菜单大小", GameplaySettings.font_scale_percent, 137],
		[2, "对话大小", GameplaySettings.dialogue_font_scale_percent, 160],
	]:
		await _press("move_down")
		var opt: FieldSettings.Option = panel.entries[spec[0]]
		var base_pct: int = spec[3]
		_check(opt.caption == spec[1] and opt.value_text == "%d%%" % base_pct, "font base " + spec[1])
		await _press("move_right")
		_check(opt.value_text == "%d%%" % (base_pct + 1) and int(spec[2].call()) == base_pct + 1, "font +1% " + spec[1])
		await _press("move_left")
		_check(opt.value_text == "%d%%" % base_pct and int(spec[2].call()) == base_pct, "font restore " + spec[1])
	await _press("move_down")
	await _cycle(["战斗缩放", "武将头像", "人物描边", "CRT滤镜", "HD-2D透视", "画面比例"],
			[["标准 100%", "放大 125%", "特写 145%"], ["默认", "一代", "二代"], toggle, toggle, toggle, ["自动", "4:3 NTSC"]],
			[2, 0, 1, 0, 1, 0], 3)
	_check(GameplaySettings.battle_zoom() == GameplaySettings.BattleZoom.CLOSEUP, "restore battle zoom")
	_check(GameplaySettings.hd2d_perspective(), "restore perspective")
	_check(GameplaySettings.display_aspect() == GameplaySettings.DisplayAspect.AUTO, "restore display aspect")
	_check(GameplaySettings.font_scale_percent() == 137 and GameplaySettings.dialogue_font_scale_percent() == 160, "restore font sizes")
	_check(GameplaySettings.actor_outline() and not app.crt_layer.visible, "restore outline and CRT")
	_check(panel.entries.size() == (10 if GameDisplay.can_toggle_fullscreen() else 9), "platform display options")
	if GameDisplay.can_toggle_fullscreen():
		var mode := root.mode
		await _press("move_down")
		await _press("move_right")
		var label: String = panel.entries[panel.selection].menu_label
		_check(root.mode == mode and label.begins_with("切换到"), "fullscreen requires confirm")
		await _press("fc_confirm")
		_check(root.mode != mode and app.menu == panel and panel.selection == 9
				and panel.entries[9].menu_label != label, "toggle screen in place")
		await _press("fc_confirm")
		_check(root.mode == mode and panel.entries[9].menu_label == label, "restore screen mode")
	await _leave(titles[1])
	await _press("move_down")
	await _enter(titles[2])
	await _cycle(["随机遇敌", "战斗经验", "战斗金钱", "兵粮不消耗", "穿墙"],
			[toggle, rewards, rewards, toggle, toggle], [1, 1, 1, 0, 0])
	await _press("move_up")
	await _press("move_up")
	await _press("move_right")
	await _press("move_up")
	await _press("move_right")
	await _press("move_right")
	await _leave(titles[2])
	for n in 4:
		if n % 2 == 1:
			GameplaySettings.settings = null
		await _enter(titles[2])
		_check(panel.entries[1].value_text == "4倍" and GameplaySettings.experience_multiplier() == 4,
				"经验倍率重新打开 %d" % n)
		_check(panel.entries[2].value_text == "2倍" and GameplaySettings.gold_multiplier() == 2,
				"金钱倍率重新打开 %d" % n)
		await _leave(titles[2])
	await _press("move_down")
	await _enter(titles[3])
	_check(panel is InputMappingMenu, "open mapping")
	await _leave(titles[3])
	await _press("move_down")
	panel = app.menu
	_check(panel.selection == titles.size() - 1 and _visible("返回标题界面"), "return to title is last")
	await _press("move_left")
	await _press("move_right")
	_check(app.menu == panel and panel.selection == titles.size() - 1, "directions cannot quit")
	await _press("move_down")
	_check(panel.selection == 0, "last entry wraps to first")
	await _press("move_up")
	_check(panel.selection == titles.size() - 1, "first entry wraps to last")
	await _press("fc_cancel")
	_check(app.menu != panel and app.menu.selection == GameMenus.FieldCommand.SETTINGS, "back to commands")
	await _press("fc_confirm")
	await _press("move_up")
	await _press("fc_confirm")
	_check(app.mode == ScreenMode.MENU and app.menu is RecordPanel and app.state == null and app.records_active,
			"confirm returns directly to main menu once")
	_check(not app.title_scene.visible and app.audio_player.current_music == SoundRules.RECORD_MENU_MUSIC, "main menu music")
	await _press("fc_confirm")
	_check(app.mode == ScreenMode.OPENING, "one fresh confirm starts the game")
	print("Grouped settings touch=", GameDisplay.touch_enabled, " failures=", failures)
	quit(1 if failures else 0)


func _enter(title: String) -> void:
	var index: MenuPanel = app.menu
	_check(index.entries[index.selection].menu_label == title, "selected " + title)
	await _press("move_right")
	_check(app.menu == index and index.entries[index.selection].menu_label == title, "no adjustment on index")
	await _press("fc_confirm")
	panel = app.menu
	_check(panel != index and panel.title == title and panel.selection == 0, "open " + title)
	_check(panel.visible_rows == panel.entries.size(), "all options fit " + title)


func _leave(title: String) -> void:
	await _press("fc_cancel")
	_check(app.menu.title == "设置" and app.menu.entries[app.menu.selection].menu_label == title,
			"back to " + title)


func _cycle(captions: Array, choices: Array, initial: Array, start_row: int = 0) -> void:
	for idx in choices.size():
		var row := start_row + idx
		if idx:
			await _press("move_down")
		var entry: FieldSettings.Option = panel.entries[row]
		_check(entry.caption == captions[idx] and _visible(entry.caption), "option " + captions[idx])
		var values: Array = choices[idx]
		_check(entry.index == initial[idx], "initial selection at row %d" % row)
		for i in initial[idx] + 1:
			await _press("move_left")
		_check(entry.value_text == values.front() and not entry.can_adjust(-1), "left limit at row %d" % row)
		for i in range(1, values.size()):
			await _press("move_right")
			_check(app.menu == panel and panel.selection == row and entry.value_text == values[i],
					"Right at row %d: %s" % [row, entry.menu_label])
			_check(entry.can_adjust(-1) and entry.can_adjust(1) == (i < values.size() - 1),
					"arrows at row %d, index %d" % [row, i])
			if entry.caption == "战斗经验" and values[i] == "2倍":
				_check(GameplaySettings.experience_multiplier() == 2 and GameplaySettings.gold_multiplier() == 1,
						"independent rewards")
				if DisplayServer.get_name() != "headless":
					await RenderingServer.frame_post_draw
					var file_name := "touch.png" if GameDisplay.touch_enabled else "pc.png"
					root.get_texture().get_image().save_png("user://SettingsCycle/" + file_name)
		await _press("move_right")
		_check(entry.value_text == values.back() and not entry.can_adjust(1), "right limit at row %d" % row)
		if entry.caption == "文字速度":
			GameplaySettings.settings = null
			_check(GameplaySettings.instant_dialogue() and _visible("瞬间"), "instant dialogue saved")
		elif entry.caption == "音量":
			_check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(0)), 1.0), "volume at 100%")
		await _press("fc_confirm")
		_check(app.menu == panel and entry.value_text == values.front(), "Confirm at row %d" % row)
		if entry.caption == "文字速度":
			_check(not GameplaySettings.instant_dialogue() and _visible("正常"), "normal dialogue restored")
		if entry.caption == "人物描边":
			_check(not GameplaySettings.actor_outline(), "disable outline")
		if entry.caption == "HD-2D透视":
			_check(not GameplaySettings.hd2d_perspective(), "disable perspective")
		for i in initial[idx]:
			await _press("move_right")
