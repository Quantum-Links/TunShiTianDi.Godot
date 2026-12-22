class_name InputBindings
extends RefCounted
## 只改游戏的八个动作，不改 Godot 的 ui_*。键盘、手柄键和摇杆方向分别保存。

const ACTIONS := ["move_up", "move_down", "move_left", "move_right",
		"fc_confirm", "fc_cancel", "fc_start", "fc_select"]
const LABELS := ["上", "下", "左", "右", "确认", "取消", "开始", "选择"]
const KEYBOARD := "keyboard"
const BUTTON := "button"
const AXIS := "axis"
const PAD_NAMES := ["A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3",
		"LB", "RB", "十字上", "十字下", "十字左", "十字右", "菜单", "P1", "P2", "P3", "P4", "触摸板"]
const KEY_NAMES := {KEY_UP: "上", KEY_DOWN: "下", KEY_LEFT: "左", KEY_RIGHT: "右",
		KEY_ENTER: "回车", KEY_SPACE: "空格", KEY_ESCAPE: "Esc", KEY_BACKSPACE: "退格"}


static func device_group(event: InputEvent) -> String:
	if event is InputEventKey:
		return KEYBOARD
	if event is InputEventJoypadButton:
		return BUTTON
	if event is InputEventJoypadMotion:
		return AXIS
	return ""


## 方向用正负号区分，轴号从 1 开始。部分安卓键盘只报告逻辑键码。
static func code(event: InputEvent) -> int:
	if event is InputEventKey:
		return event.physical_keycode if event.physical_keycode != 0 else -event.keycode
	if event is InputEventJoypadButton:
		return event.button_index
	if event is InputEventJoypadMotion:
		return (event.axis + 1) * int(signf(event.axis_value))
	return 0


static func label(group: String, value: int) -> String:
	match group:
		KEYBOARD:
			return KEY_NAMES.get(absi(value), OS.get_keycode_string(absi(value)))
		BUTTON:
			return PAD_NAMES[value] if value < PAD_NAMES.size() else "键%d" % value
		AXIS:
			var axis := absi(value) - 1
			if axis == JOY_AXIS_TRIGGER_LEFT or axis == JOY_AXIS_TRIGGER_RIGHT:
				return "LT" if axis == JOY_AXIS_TRIGGER_LEFT else "RT"
			var stick := "左杆" if axis <= JOY_AXIS_LEFT_Y else "右杆"
			if axis == JOY_AXIS_LEFT_X or axis == JOY_AXIS_RIGHT_X:
				return stick + ("左" if value < 0 else "右")
			return stick + ("上" if value < 0 else "下")
	return ""


static func _valid(group: String, value: int) -> bool:
	match group:
		KEYBOARD:
			return absi(value) > 0 and absi(value) < KEY_UNKNOWN and not label(group, value).is_empty()
		BUTTON:
			return value >= 0 and value < JOY_BUTTON_MAX
		AXIS:
			return value != 0 and value >= -4 and value <= JOY_AXIS_TRIGGER_RIGHT + 1
	return false


static func _event(group: String, value: int) -> InputEvent:
	if group == KEYBOARD:
		var key := InputEventKey.new()
		if value > 0:
			key.physical_keycode = value
		else:
			key.keycode = -value
		return key
	if group == BUTTON:
		var button := InputEventJoypadButton.new()
		button.button_index = value
		return button
	var axis := InputEventJoypadMotion.new()
	axis.axis = absi(value) - 1
	axis.axis_value = signi(value)
	return axis


## project.godot 是唯一的默认键表。重置时保留同一操作的多个快捷键。
static func _defaults() -> Dictionary:
	var bindings := {KEYBOARD: {}, BUTTON: {}, AXIS: {}}
	for action in ACTIONS:
		for group in bindings:
			bindings[group][action] = []
		for event in ProjectSettings.get_setting("input/" + action)["events"]:
			var group := device_group(event)
			if not group.is_empty():
				var value := code(event)
				var keys: Array = bindings[group][action]
				if group == KEYBOARD and value in [KEY_J, KEY_K]:
					keys.push_front(value)
				else:
					keys.append(value)
	return bindings


static func _profile() -> Dictionary:
	var bindings := _defaults()
	var saved := GameplaySettings.input_bindings()
	for group in bindings:
		if not saved.get(group) is Dictionary:
			continue
		for action in ACTIONS:
			var values = saved[group].get(action)
			if not values is Array or values.is_empty() or values.size() > 4:
				continue
			var valid: Array = []
			for value in values:
				if (value is int or value is float) and _valid(group, int(value)):
					valid.append(int(value))
			if valid.size() == values.size():
				bindings[group][action] = valid
	return bindings


static func _apply(bindings: Dictionary) -> void:
	for action in ACTIONS:
		Input.action_release(action)
		InputMap.action_erase_events(action)
		for group in bindings:
			for value in bindings[group][action]:
				var event := _event(group, value)
				event.device = -1
				InputMap.action_add_event(action, event)


static func apply_saved() -> void:
	_apply(_profile())


static func reset() -> void:
	GameplaySettings.set_input_bindings({}, false)
	if not GameplaySettings.touch_pad():
		GameplaySettings.set_touch_pad(true)
	_apply(_defaults())


static func rebind(action: String, group: String, value: int) -> String:
	if not ACTIONS.has(action) or not _valid(group, value):
		return "这个按键无法使用"
	var bindings := _profile()
	var rows: Dictionary = bindings[group]
	var old: Array = rows[action]
	var swapped := false
	for other in ACTIONS:
		if other == action:
			continue
		var keys: Array = rows[other]
		var index := keys.find(value)
		if index < 0 and group == KEYBOARD:
			index = keys.find(-value)
		if index < 0:
			continue
		# 只换同一类输入，十字键和摇杆各自独立。不能抢走另一行唯一的方向。
		if old.is_empty():
			return "这个方向已用于" + LABELS[ACTIONS.find(other)]
		keys.remove_at(index)
		if not keys.has(old[0]) and old[0] != value:
			keys.push_front(old[0])
		swapped = true
	rows[action] = [value]
	GameplaySettings.set_input_bindings(bindings, GameplaySettings.swap_touch_ab())
	_apply(bindings)
	return "已交换按键" if swapped else "已设为 " + label(group, value)


static func captions(action: String) -> Array:
	var keys := PackedStringArray()
	var pad := PackedStringArray()
	for event in InputMap.action_get_events(action):
		var group := device_group(event)
		var name := label(group, code(event))
		if group == KEYBOARD:
			keys.append(name)
		else:
			pad.append(name)
	return [" / ".join(keys), " / ".join(pad)]
