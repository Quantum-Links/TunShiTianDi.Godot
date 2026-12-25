extends SceneTree
## 窗口模式运行。模拟设备接入、拔出和摇杆事件，动作从项目 Input Map 进入游戏。
## 同一脚本也可加 -- --touch-controls 验证手机的按键与安全区切换。

const PAD := 5
var app: GameApplication
var controls: TouchControls
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(test: bool, label: String) -> void:
	if not test:
		failures += 1
		printerr("FAIL ", label)


func frames(count: int) -> void:
	for i in count:
		await process_frame


func send(event: InputEvent) -> void:
	event.device = PAD
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func button(code: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = code
	event.pressed = down
	send(event)


func stick(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	send(event)


func tap(code: JoyButton) -> void:
	button(code, true)
	await frames(4)
	button(code, false)
	await frames(5)


func _check_map() -> void:
	var buttons := {JOY_BUTTON_A: "fc_confirm", JOY_BUTTON_B: "fc_cancel", JOY_BUTTON_START: "fc_start",
			JOY_BUTTON_BACK: "fc_select", JOY_BUTTON_DPAD_UP: "move_up", JOY_BUTTON_DPAD_DOWN: "move_down",
			JOY_BUTTON_DPAD_LEFT: "move_left", JOY_BUTTON_DPAD_RIGHT: "move_right"}
	for code in buttons:
		button(code, true)
		check(Input.is_action_pressed(buttons[code]), buttons[code] + " down")
		button(code, false)
		check(not Input.is_action_pressed(buttons[code]), buttons[code] + " up")
	for axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		var actions := ["move_left", "move_right"] if axis == JOY_AXIS_LEFT_X else ["move_up", "move_down"]
		for direction in [-1.0, 1.0]:
			var name: String = actions[0 if direction < 0 else 1]
			stick(axis, direction * 0.25)
			check(not Input.is_action_pressed(name), name + " deadzone")
			stick(axis, direction * 0.85)
			check(Input.is_action_pressed(name), name + " stick")
			stick(axis, 0.0)
			check(not Input.is_action_pressed(name), name + " neutral")


func _run() -> void:
	GameplaySettings.settings_path = "user://PadProbe/settings.json"
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	controls = app.get_node("TouchControls")
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1440, 648)
	app.saves = SaveStore.new("user://PadProbe/records")
	await frames(8)
	var touch := GameDisplay.touch_enabled
	check(app.records_active and app.menu is RecordPanel, "boot to main menu")
	await frames(2)
	check(controls.visible == touch, "initial virtual controls")
	var original := GameDisplay.hud_width(500)
	if touch:
		var finger := InputEventScreenTouch.new()
		finger.pressed = true
		finger.index = 1
		# 方向键的箭头位于方向盘的局部坐标系，触点要使用屏幕坐标。
		finger.position = controls._center(controls._pad) + Vector2.UP * controls._pad_unit * 100
		send(finger)
		check(Input.is_action_pressed("move_up"), "finger down")
		Input.joy_connection_changed.emit(PAD, true)
		check(controls.visible and Input.is_action_pressed("move_up"), "connecting a pad keeps held touch")
		var release := finger.duplicate() as InputEventScreenTouch
		release.pressed = false
		send(release)
	else:
		Input.joy_connection_changed.emit(PAD, true)
	await frames(3)
	check(controls.visible == touch, "connection without gamepad input leaves virtual keys unchanged")
	check(not Input.is_action_pressed("move_up") and controls._down == 0, "finger release after connect")
	check(not app.title_scene.visible and app.records_active, "changing input keeps the main menu")
	if touch:
		check(GameDisplay.hud_width(500) == original, "no HUD jump on connection")
	app.menu.selection = 0
	_check_map()
	await frames(3)
	await tap(JOY_BUTTON_A)
	await frames(5)
	check(not controls.visible, "real gamepad button hides virtual controls in auto mode")
	check(app.mode == ScreenMode.OPENING, "one A starts new game")
	app.start_village_preview()
	await frames(15)
	var start: int = app.state.x
	stick(JOY_AXIS_LEFT_X, 0.9)
	await frames(20)
	stick(JOY_AXIS_LEFT_X, 0.0)
	await frames(16)
	check(app.state.x > start, "analog movement")
	await tap(JOY_BUTTON_B)
	check(app.mode == ScreenMode.MENU and app.menu != null, "B opens menu")
	if app.mode == ScreenMode.MENU:
		var index: int = app.menu.selection
		await tap(JOY_BUTTON_DPAD_DOWN)
		check(app.menu.selection != index, "D-pad moves cursor")
		await tap(JOY_BUTTON_B)
		check(app.mode == ScreenMode.WORLD, "B returns")
	Input.joy_connection_changed.emit(PAD + 1, true)
	var second_press := InputEventJoypadButton.new()
	second_press.device = PAD + 1
	second_press.button_index = JOY_BUTTON_LEFT_SHOULDER
	second_press.pressed = true
	Input.parse_input_event(second_press)
	Input.flush_buffered_events()
	Input.joy_connection_changed.emit(PAD, false)
	check(not controls.visible, "second active pad keeps virtual controls hidden")
	Input.joy_connection_changed.emit(PAD + 1, false)
	await frames(2)
	check(controls.visible == touch, "unplug last active pad restores virtual controls")
	check(GameDisplay.hud_width(500) == original, "restore layout")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_X
	key.pressed = true
	send(key)
	await frames(5)
	key.pressed = false
	send(key)
	await frames(5)
	check(app.mode == ScreenMode.MENU, "keyboard after unplug")
	print("GAMEPAD touch=", touch, " failures=", failures)
	quit(1 if failures else 0)
