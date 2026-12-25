extends SceneTree
## 验证虚拟按键三段模式（关闭 / 自动 / 开启）、旧配置兼容及真实手柄输入触发自动隐藏。

const PAD_A := 12
const PAD_B := 13

var _checks := 0
var _fails := 0


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("  ok  ", label)
	else:
		_fails += 1
		printerr("  FAIL ", label)


func _initialize() -> void:
	_run.call_deferred()


func _btn(device: int, index: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = index
	ev.pressed = pressed
	return ev


func _axis(device: int, axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = value
	return ev


func _touch(index: int, pressed: bool, pos: Vector2) -> InputEventScreenTouch:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.pressed = pressed
	ev.position = pos
	return ev


func _run() -> void:
	var saved_touch := GameDisplay.touch_enabled
	GameDisplay.touch_enabled = true
	GameplaySettings.settings_path = "user://VirtualButtonsAutoCheck.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameplaySettings.settings_path))
	GameplaySettings.settings = null

	# 1. 默认值与配置读写兼容
	_check(GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.AUTO,
			"新配置默认使用自动模式")
	var write_raw := func(payload: Dictionary) -> void:
		var f := FileAccess.open(GameplaySettings.settings_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(payload))
		f.close()
		GameplaySettings.settings = null
	write_raw.call({"virtualButtons": false})
	_check(GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.OFF,
			"旧布尔配置 false 兼容为关闭")
	write_raw.call({"virtualButtons": true})
	_check(GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.ON,
			"旧布尔配置 true 兼容为开启")
	for mode in GameplaySettings.VirtualButtons.values():
		GameplaySettings.set_virtual_buttons(mode)
		GameplaySettings.settings = null
		_check(GameplaySettings.virtual_buttons() == mode, "重新读档保留模式 %d" % mode)
	for broken in ["bad", 99, -1, null, {}]:
		write_raw.call({"virtualButtons": broken})
		_check(GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.AUTO,
				"损坏字段回退默认自动：%s" % [broken])
	_check(DisplayText.to_traditional("关闭/自动/开启") == "關閉/自動/開啟",
			"三段选项繁简转换完整")

	# 2. 真实 TouchControls 场景行为
	GameplaySettings.set_virtual_buttons(GameplaySettings.VirtualButtons.AUTO)
	var pad: TouchControls = load("res://game/ui/touch_controls.tscn").instantiate()
	root.add_child(pad)
	await process_frame
	_check(pad.visible and TouchControls.active_visible, "自动模式启动时默认显示虚拟按键")

	# 仅连接而不输入（模拟安卓假手柄传感器），不误藏虚拟按键
	Input.joy_connection_changed.emit(PAD_A, true)
	_check(pad.visible, "仅触发连接事件不误隐藏虚拟按键")
	# 轻微摇杆漂移不触发隐藏
	pad._input(_axis(PAD_A, JOY_AXIS_LEFT_X, 0.2))
	_check(pad.visible, "轻微摇杆漂移不触发自动隐藏")

	# 真实按键按下立即隐藏，并清除未松开的触控输入
	pad._change(0, TouchControls.A)
	_check(Input.is_action_pressed("fc_confirm"), "隐藏前触控 A 按下生效")
	pad._input(_btn(PAD_A, JOY_BUTTON_A, true))
	_check(not pad.visible and not TouchControls.active_visible and not Input.is_action_pressed("fc_confirm"),
			"自动模式收到真实手柄按键立即隐藏并释放触控输入")
	# 断开该手柄后立即恢复
	Input.joy_connection_changed.emit(PAD_A, false)
	_check(pad.visible and TouchControls.active_visible, "断开活跃手柄后立即恢复虚拟按键")

	# 有效摇杆推动触发隐藏；双活跃手柄时须全部断开才恢复
	pad._input(_axis(PAD_A, JOY_AXIS_LEFT_X, 0.8))
	_check(not pad.visible, "有效摇杆推动触发自动隐藏")
	pad._input(_btn(PAD_B, JOY_BUTTON_B, true))
	Input.joy_connection_changed.emit(PAD_A, false)
	_check(not pad.visible, "第二只活跃手柄仍在线时保持隐藏")
	Input.joy_connection_changed.emit(PAD_B, false)
	_check(pad.visible, "最后一只活跃手柄断开后恢复显示")

	# 自动隐藏后，双指轻点立即切为常开并恢复（防锁死保底）
	pad._input(_btn(PAD_A, JOY_BUTTON_A, true))
	_check(not pad.visible, "再次进入自动隐藏")
	pad._input(_touch(0, true, Vector2(100, 100)))
	_check(not pad.visible, "单指轻点不误恢复")
	pad._input(_touch(1, true, Vector2(200, 100)))
	_check(pad.visible and GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.ON,
			"自动隐藏时双指轻点直接切到开启并恢复")

	# 常开模式收到手柄输入和断开均保持显示
	pad._input(_btn(PAD_A, JOY_BUTTON_A, true))
	_check(pad.visible, "常开模式不受手柄按键影响")
	Input.joy_connection_changed.emit(PAD_A, false)
	_check(pad.visible, "常开模式不受手柄断开影响")

	# 手动关闭模式不受手柄插拔和按键影响
	GameplaySettings.set_virtual_buttons(GameplaySettings.VirtualButtons.OFF)
	pad.refresh_controls()
	_check(not pad.visible, "手动关闭后立即隐藏")
	pad._input(_btn(PAD_A, JOY_BUTTON_A, true))
	Input.joy_connection_changed.emit(PAD_A, false)
	_check(not pad.visible, "手动关闭不受手柄断开覆盖")

	pad.queue_free()
	await process_frame
	GameDisplay.touch_enabled = saved_touch
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameplaySettings.settings_path))
	print("SMOKE VIRTUAL-BUTTONS-AUTO %s CHECKS=%d FAILS=%d" % ["OK" if _fails == 0 else "FAIL", _checks, _fails])
	quit(0 if _fails == 0 else 1)
