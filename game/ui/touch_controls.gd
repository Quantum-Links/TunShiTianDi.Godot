class_name TouchControls
extends CanvasLayer
## 常驻于转场和游戏场景之上。每个触点只管理自己的键，动作由原有的 Input Map 采样。

const ACTIONS := [&"move_up", &"move_right", &"move_down", &"move_left", &"fc_confirm", &"fc_cancel"]
const A := 4
const B := 5
const NONE := -1
const MOUSE := -2
const BACK := -3
const DESIGN := 400.0
const PAD_RADIUS := 178.0
const PAD_SCALE := 1.35
const KEY_RADIUS := 86.0
# 图案略小于触摸范围，方便在外圈按下和滑动。
const VISUAL_SCALE := 0.9
const IDLE_COLOR := Color(1, 1, 1, 0.62)
const HELD_COLOR := Color(1.12, 0.94, 0.70, 0.97)
const HEADINGS: Array[Vector2] = [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
## Travel that sets the first heading, about 2 mm on a phone.
const SLIDE := 30.0
## Turning takes twice as far, so that a thumb rolling while it holds does not turn the party.
const TURN := 60.0
## Travel per second that is forgotten while holding. Slow drift would otherwise add up to a turn.
const DRIFT := 60.0
## Outside the map one slide is one step. The step ends before the fastest menu repeat (0.15 s).
const STEP_TIME := 0.1
const REPEAT_DELAY := 0.4
const GAMEPAD_AXIS_THRESHOLD := 0.5

static var active_visible := false

@export var menu_panel: CanvasItem
@onready var _app: GameApplication = owner
@onready var _pad: Control = $DirectionPad
@onready var _arrow: Control = $SlideArrow
@onready var _keys: Array[Control] = [
	$DirectionPad/Up, $DirectionPad/Right, $DirectionPad/Down, $DirectionPad/Left,
	$Confirm, $Cancel,
]
var _fingers: Dictionary[int, int] = {}
var _down := 0
var _pulse := 0
var _unit := 1.0
var _pad_unit := 1.0
var _restore_touches: Array[int] = []
# The finger that steers by sliding, where it is, the point its travel is measured from, and the time since it last turned.
var _slider := NONE
var _slide_point := Vector2.ZERO
var _anchor := Vector2.ZERO
var _slide_time := 0.0
var _slid_on_map := false
## 自动模式下仅记录实际产生过手柄按键或有效摇杆输入的设备，避开安卓系统虚报的假手柄。
var _active_joypads: Array[int] = []


func _ready() -> void:
	# 导出时子场景根控件的位置可能被归零。四个箭头的旋转轴始终落在触摸中心。
	for arrow: Control in _pad.get_children():
		arrow.position = _pad.size * 0.5 - arrow.pivot_offset
	for key in _keys:
		key.modulate = IDLE_COLOR
	if GameDisplay.touch_enabled:
		get_tree().quit_on_go_back = false
		get_window().size_changed.connect(_layout)
		Input.joy_connection_changed.connect(_on_joy_connection_changed)
		if menu_panel != null:
			menu_panel.visibility_changed.connect(_update_menu_contrast)
			_update_menu_contrast()
	refresh_controls()
	set_process(false)


## 菜单两侧是武将属性和经验数字。淡化相交的笔画，保留外侧方向键和 A、B 的触摸位置。
func _update_menu_contrast() -> void:
	var reading := menu_panel.is_visible_in_tree()
	_pad.self_modulate.a = 0.46 if reading else 1.0
	$DirectionPad/Right.self_modulate.a = 0.36 if reading else 1.0
	var swap := GameplaySettings.swap_touch_ab()
	$Confirm/Legend.self_modulate.a = 0.24 if reading and swap else 1.0
	$Cancel/Legend.self_modulate.a = 0.24 if reading and not swap else 1.0


func should_show() -> bool:
	if not GameDisplay.touch_enabled:
		return false
	match GameplaySettings.virtual_buttons():
		GameplaySettings.VirtualButtons.OFF:
			return false
		GameplaySettings.VirtualButtons.AUTO:
			return _active_joypads.is_empty()
		_:
			return true


func refresh_controls() -> void:
	if GameplaySettings.virtual_buttons() != GameplaySettings.VirtualButtons.AUTO:
		_active_joypads.clear()
	visible = should_show()
	active_visible = visible
	set_process_input(GameDisplay.touch_enabled)
	if GameDisplay.touch_enabled:
		if menu_panel != null:
			_update_menu_contrast()
		_layout()


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected or not _active_joypads.has(device):
		return
	_active_joypads.erase(device)
	if _active_joypads.is_empty() and GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.AUTO:
		refresh_controls()


static func _is_gamepad_input(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.pressed
	if event is InputEventJoypadMotion:
		return absf(event.axis_value) >= GAMEPAD_AXIS_THRESHOLD
	return false


func _layout() -> void:
	_clear()
	var window := get_window().size
	if window.x < 2 or window.y < 2:
		return
	var margin := Vector2i.ZERO
	if OS.has_feature("android") or OS.has_feature("ios"):
		var safe := DisplayServer.get_display_safe_area().intersection(Rect2i(Vector2i.ZERO, window))
		if safe.has_area():
			margin = safe.position.max(window - safe.end).min(window / 4)
	GameDisplay.safe_margin = margin
	var play := GameDisplay.play_area(window, margin)
	# 超宽屏的文字不能随宽度无限放大，否则最上和最下两行会超出屏幕。
	GameDisplay.touch_hud_width = clampi(2 * floori(120.0 * play.size.x / play.size.y), 256, 460)
	_pad.visible = GameplaySettings.touch_pad()
	if visible:
		_layout_buttons(play, window)
	if not visible or not _pad.visible:
		GameDisplay.touch_pad_right = -GameDisplay.LOGICAL_WIDTH


func _layout_buttons(play: Rect2i, window: Vector2i) -> void:
	var height := float(play.size.y)
	var span := minf(play.size.x * 0.17, height * 0.37)
	_unit = span / DESIGN
	_pad_unit = _unit * PAD_SCALE
	var center_y := play.position.y + height * 0.684
	# 菜单保留原有行内留白，放大方向盘不挤压装备和物品说明。
	var inset := span * 0.56
	var pad_right := play.position.x + inset + PAD_RADIUS * _unit * VISUAL_SCALE
	GameDisplay.touch_pad_right = ceili(GameDisplay.LOGICAL_WIDTH * 0.5
			+ (pad_right - window.x * 0.5) * GameDisplay.LOGICAL_HEIGHT / height)
	# 沿左侧向内放大，底部空间不足时上移，保留按键外圈的触摸余量。
	var pad_inset := inset + span * (PAD_SCALE - 1.0) * 0.5
	var pad_center := Vector2(play.position.x + pad_inset, minf(center_y, play.end.y - pad_inset))
	_place(_pad, pad_center, _pad_unit)
	# A 在右上、B 在左下。中心间距大于两键的触摸半径之和，窄屏也保留相同斜度。
	var anchor := Vector2(play.end.x, center_y)
	var upper := anchor + Vector2(-0.34, -0.18) * span
	var lower := anchor + Vector2(-0.80, 0.18) * span
	var swap := GameplaySettings.swap_touch_ab()
	_place($Confirm, lower if swap else upper, _unit)
	_place($Cancel, upper if swap else lower, _unit)
	_arrow.scale = Vector2.ONE * (_unit * VISUAL_SCALE)


func _place(node: Control, center: Vector2, unit: float) -> void:
	node.scale = Vector2.ONE * (unit * VISUAL_SCALE)
	node.position = center - node.size * 0.5 * node.scale


func _center(node: Control) -> Vector2:
	return node.position + node.size * 0.5 * node.scale


## 十字键的四个扇区可以一指连续转向。回到中心或离开按键区即停。
func _hit(point: Vector2, previous: int = NONE) -> int:
	var offset := (point - _center(_pad)) / _pad_unit
	var radius := offset.length()
	var reach := PAD_RADIUS * (1.30 if previous >= 0 and previous < A else 1.12)
	if _pad.visible and radius <= reach:
		if radius < PAD_RADIUS * 0.18:
			return NONE
		if absf(offset.x) > absf(offset.y):
			return 1 if offset.x > 0.0 else 3
		return 2 if offset.y > 0.0 else 0
	for button in [A, B]:
		if point.distance_to(_center(_keys[button])) <= KEY_RADIUS * 1.22 * _unit:
			return button
	return NONE


func _input(event: InputEvent) -> void:
	if GameDisplay.touch_enabled and GameplaySettings.virtual_buttons() == GameplaySettings.VirtualButtons.AUTO \
			and _is_gamepad_input(event):
		if not _active_joypads.has(event.device):
			_active_joypads.append(event.device)
		if visible:
			refresh_controls()
		return
	if not visible:
		# 没有外接设备或被自动隐藏时，双指同时点按可立即切回常开。
		if event is InputEventScreenTouch and GameDisplay.touch_enabled:
			_restore_touches.erase(event.index)
			if event.pressed and not event.canceled:
				_restore_touches.append(event.index)
				if _restore_touches.size() >= 2:
					_active_joypads.clear()
					GameplaySettings.set_virtual_buttons(GameplaySettings.VirtualButtons.ON)
					refresh_controls()
		return
	if event is InputEventScreenTouch:
		if event.canceled:
			_release(event.index, true)
		elif event.pressed:
			_press(event.index, event.position)
		else:
			# A quick flick can end before any drag event is delivered.
			if event.index == _slider:
				_slide(event.position)
			_release(event.index)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif not (OS.has_feature("android") or OS.has_feature("ios")) and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(MOUSE, event.position)
			else:
				_release(MOUSE)
		elif event is InputEventMouseMotion:
			_drag(MOUSE, event.position)


func _press(id: int, point: Vector2) -> void:
	var key := _hit(point)
	if key != NONE or _pad.visible and point.distance_to(_center(_pad)) < PAD_RADIUS * _pad_unit:
		_change(id, key)
	elif not _pad.visible and _fingers.get(_slider, NONE) == NONE:
		# A finger that rests without steering gives way to the next one.
		_fingers.erase(_slider)
		_fingers[id] = NONE
		_slider = id
		_anchor = point


func _drag(id: int, point: Vector2) -> void:
	if id == _slider:
		_slide(point)
	elif _fingers.has(id):
		var key := _hit(point, _fingers[id])
		if key != _fingers[id]:
			_change(id, key)


## Sliding on in the held direction pulls the anchor along, and so does sideways drift of up to half that travel.
## Turning or going back therefore takes the same short slide from wherever the finger is.
func _slide(point: Vector2) -> void:
	var heading := _fingers[_slider]
	var travel := point - _anchor
	_slide_point = point
	if heading != NONE:
		var ahead := travel.dot(HEADINGS[heading])
		if ahead > 0.0:
			var forward := HEADINGS[heading] * ahead
			_anchor += forward + (travel - forward).limit_length(ahead * 0.5)
			travel = point - _anchor
		_arrow.position = point - _arrow.pivot_offset
	if maxf(absf(travel.x), absf(travel.y)) < (SLIDE if heading == NONE else TURN) * _unit:
		return
	if absf(travel.x) > absf(travel.y):
		heading = 1 if travel.x > 0.0 else 3
	else:
		heading = 2 if travel.y > 0.0 else 0
	_anchor = point
	_slide_time = 0.0
	_slid_on_map = _on_map()
	_arrow.position = point - _arrow.pivot_offset
	_arrow.rotation = heading * PI * 0.5
	_arrow.visible = true
	_change(_slider, heading)


func _on_map() -> bool:
	return _app != null and _app.mode == ScreenMode.WORLD


## The map walks for as long as the finger stays down. Elsewhere a slide moves one step and repeats
## after a pause. A slide made on the map does nothing in a menu or battle that opens under the finger.
func _slide_holds() -> bool:
	return _on_map() or not _slid_on_map and (_slide_time < STEP_TIME or _slide_time >= REPEAT_DELAY)


func _change(id: int, key: int) -> void:
	var previous := _fingers.get(id, NONE) as int
	if previous != NONE:
		_pulse &= ~(1 << previous)
	_fingers.erase(id)
	_fingers[id] = key
	# 同一帧内滑过的中间方向不应额外走一步。
	if key >= 0 and key < A:
		_pulse &= ~15
	if key != NONE:
		_pulse |= 1 << key
		set_process(true)
	_sync()


func _release(id: int, canceled := false) -> void:
	if not _fingers.has(id):
		return
	if canceled and _fingers[id] != NONE:
		_pulse &= ~(1 << _fingers[id])
	_fingers.erase(id)
	if id == _slider:
		_slider = NONE
		_arrow.visible = false
	_sync()


func _sync() -> void:
	var mask := _pulse
	for id in _fingers:
		var key := _fingers[id]
		if key != NONE and (id != _slider or _slide_holds()):
			if key < A:
				mask &= ~15
			mask |= 1 << key
	var changed := mask ^ _down
	_down = mask
	for i in ACTIONS.size():
		var bit := 1 << i
		if not (changed & bit):
			continue
		if mask & bit:
			Input.action_press(ACTIONS[i])
			_keys[i].modulate = HELD_COLOR
		else:
			Input.action_release(ACTIONS[i])
			_keys[i].modulate = IDLE_COLOR


## 主场景在本节点前更新。两次采样间已抬起的轻触仍能被采样一次。
func _process(delta: float) -> void:
	_pulse = 0
	_slide_time += delta
	_slid_on_map = _slid_on_map or _on_map()
	_sync()
	var steering: bool = _fingers.get(_slider, NONE) != NONE
	if steering:
		_anchor = _anchor.move_toward(_slide_point, DRIFT * _unit * delta)
	set_process(steering)


func _clear() -> void:
	_restore_touches.clear()
	_fingers.clear()
	_slider = NONE
	_arrow.visible = false
	_pulse = 0
	_sync()


func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_APPLICATION_RESUMED:
		if not _active_joypads.is_empty():
			var connected := Input.get_connected_joypads()
			_active_joypads = _active_joypads.filter(func(id: int): return connected.has(id))
		refresh_controls()
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_clear()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if visible:
				_change(BACK, B)
				_release(BACK)


func _exit_tree() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)
	_active_joypads.clear()
	active_visible = false
	_clear()
