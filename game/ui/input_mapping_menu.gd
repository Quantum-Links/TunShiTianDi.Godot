class_name InputMappingMenu
extends MenuPanel
## 录入期间暂停普通菜单采样，等新键抬起再换表，防止确认、返回和方向键穿透。

var listening := false
var _time_left := 0.0
var _group := ""
var _code := 0
var _device := -1
var _released := false
var _reset_pending := false
var _notice := ""
var _values: Array = []
var _controls: TouchControls


func _init(controls: TouchControls, on_back: Callable) -> void:
	super("按键映射", [], on_back)
	_controls = controls
	source_menu = true
	for caption in InputBindings.LABELS:
		entries.append(MenuEntry.new(caption, _begin_capture))
	if _show_touch_row():
		entries.append(MenuEntry.new("触屏按键", _swap_touch))
	entries.append(MenuEntry.new("恢复默认", _reset))
	visible_rows = entries.size()
	selection_changed = _clear_notice.unbind(1)
	_update_values()


static func _show_touch_row() -> bool:
	return GameDisplay.touch_enabled and GameplaySettings.virtual_buttons()


func _update_values() -> void:
	_values.clear()
	for action in InputBindings.ACTIONS:
		_values.append(InputBindings.captions(action))


func _clear_notice() -> void:
	_notice = ""
	_reset_pending = false
	source_cursor_retained = false


func _swap_touch() -> void:
	GameplaySettings.set_input_bindings(GameplaySettings.input_bindings(), not GameplaySettings.swap_touch_ab())
	_controls.refresh_controls()
	_clear_notice()


func _reset() -> void:
	if not _reset_pending:
		_reset_pending = true
		_notice = "再次确认恢复默认按键，移动光标可取消"
		return
	InputBindings.reset()
	_controls.refresh_controls()
	_update_values()
	_clear_notice()
	_notice = "已恢复默认按键"


func _begin_capture() -> void:
	_clear_notice()
	listening = true
	_time_left = 10.0


func cancel_capture() -> void:
	listening = false
	_group = ""
	_device = -1
	_released = false
	_clear_notice()


func capture(event: InputEvent) -> void:
	var group := InputBindings.device_group(event)
	if group.is_empty() or event.is_echo() or _released:
		return
	var value := InputBindings.code(event)
	if group == InputBindings.KEYBOARD and absi(value) == KEY_ESCAPE and event.is_pressed():
		_group = ""
		_released = true
		return
	if _group.is_empty():
		if event is InputEventJoypadMotion:
			if absf(event.axis_value) < 0.75:
				return
		elif not event.is_pressed():
			return
		_group = group
		_code = value
		_device = event.device
	elif _group == group and _device == event.device:
		if event is InputEventJoypadMotion:
			_released = event.axis + 1 == absi(_code) and absf(event.axis_value) < 0.35
		else:
			_released = _code == value and not event.is_pressed()


func poll_capture(delta: float, fresh: int) -> void:
	_time_left -= delta
	if _released and not _group.is_empty():
		var result := InputBindings.rebind(InputBindings.ACTIONS[selection], _group, _code)
		cancel_capture()
		_update_values()
		_notice = result
	elif _released or _time_left <= 0.0 or (_group.is_empty() and (fresh & 0x40) != 0):
		cancel_capture()
		_notice = "已取消"


func _hint() -> String:
	if listening:
		if not _group.is_empty():
			return "请松开 " + InputBindings.label(_group, _code)
		var cancel := "触屏 B 或 Esc 取消" if GameDisplay.touch_enabled else "Esc 取消"
		return "请按新键或推动摇杆　%s　%d" % [cancel, ceili(_time_left)]
	if not _notice.is_empty():
		return _notice
	if selection == entries.size() - 1:
		return "恢复所有按键的默认设置"
	if selection == InputBindings.ACTIONS.size():
		return "确认交换虚拟 A、B 键的位置"
	return "确认后按新键或推动摇杆，重复按键自动交换"


func draw_mapping(app, target, layout: FieldMenuLayout) -> void:
	var compact := true
	var header := layout.overview
	header.size.y = layout.pixels_y(76) if compact else layout.pixels(86)
	var foot := header
	foot.size.y = layout.pixels_y(70) if compact else layout.pixels(86)
	foot.position.y = layout.overview.end.y - foot.size.y
	var top_side := header.size.y + layout.pixels_y(14 if compact else FieldMenuLayout.COLUMN_GAP)
	var bot_side := foot.size.y + layout.pixels_y(14 if compact else FieldMenuLayout.COLUMN_GAP)
	var body := layout.overview.grow_individual(0, -top_side, 0, -bot_side)
	for box in [header, body, foot]:
		UiSkin.frame(target, box)
	GameFieldOverview.draw_reference_text(app, target, layout, title, header, 42, null, HORIZONTAL_ALIGNMENT_CENTER)
	GameFieldOverview.draw_reference_text(app, target, layout, _hint(), foot, 39 if compact else 37,
			RpgPanelStyle.accent if listening or _reset_pending else UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
	var content := body.grow_individual(0, -layout.pixels_y(16), 0, -layout.pixels_y(16))
	var touch := _show_touch_row()
	for i in range(-1, entries.size()):
		var row := FieldMenuLayout.row(content, i + 1, entries.size() + 1)
		var action: Rect2i
		var keyboard: Rect2i
		var pad: Rect2i
		if compact and not touch:
			action = Rect2i(row.position.x + layout.pixels(72), row.position.y, layout.pixels(276), row.size.y)
			keyboard = Rect2i(action.end.x + layout.pixels(14), row.position.y, layout.pixels(440), row.size.y)
			pad = Rect2i(keyboard.end.x + layout.pixels(14), row.position.y, maxi(1, row.end.x - keyboard.end.x - layout.pixels(34)), row.size.y)
		else:
			action = row.grow_individual(-layout.pixels(318 if touch else 106), 0, -layout.pixels(780), 0)
			keyboard = row.grow_individual(-layout.pixels(490 if touch else 360), 0, -layout.pixels(370 if touch else 495), 0)
			pad = row.grow_individual(-layout.pixels(932 if touch else 815), 0, -layout.pixels(32 if touch else 56), 0)
		var color = UiSkin.muted if i < 0 else RpgPanelStyle.accent if i == selection else UiSkin.white
		var caption: String = "操作" if i < 0 else entries[i].menu_label
		var cell_pt := 39 if compact else 38
		GameFieldOverview.draw_reference_text(app, target, layout, caption, action, cell_pt, color)
		if i < _values.size():
			var cells: Array = ["键盘", "手柄"] if i < 0 else _values[i]
			GameFieldOverview.draw_reference_text(app, target, layout, cells[0], keyboard, cell_pt, color, HORIZONTAL_ALIGNMENT_CENTER)
			GameFieldOverview.draw_reference_text(app, target, layout, cells[1], pad, cell_pt, color, HORIZONTAL_ALIGNMENT_CENTER)
		elif i == InputBindings.ACTIONS.size() and touch:
			var arrangement := "左下 A　右上 B" if GameplaySettings.swap_touch_ab() else "左下 B　右上 A"
			GameFieldOverview.draw_reference_text(app, target, layout, arrangement, keyboard.merge(pad),
					cell_pt, color, HORIZONTAL_ALIGNMENT_CENTER)
		if i == selection:
			GameFieldOverview.draw_field_cursor(app, target, layout, action.position.x - layout.pixels(40), row.get_center().y)
