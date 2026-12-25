## 桌面全屏由 project.godot 在创建窗口时指定，地图和战场可独立于界面缩放。
class_name GameDisplay
extends RefCounted


const LOGICAL_WIDTH := 256
const LOGICAL_HEIGHT := 240
const WINDOWED_WIDTH: int = 1280
const WINDOWED_HEIGHT: int = 720
const NTSC_4_3_SIZE := Vector2i(640, 480)

## 桌面可用 -- --touch-controls 在独立窗口预览手机布局。
static var touch_enabled := OS.has_feature("android") or "--touch-controls" in OS.get_cmdline_user_args()
## 安全区和移动端帧率限制与虚拟按键的显示开关相互独立。
static var safe_margin := Vector2i.ZERO
static var touch_hud_width := 0
## 按方向盘的基础尺寸保留行内留白，放大触控键不会改变菜单排版。
static var touch_pad_right := -LOGICAL_WIDTH


## 让系统在当前显示器上切换全屏，保留桌面分辨率。
static func apply_default_fullscreen() -> void:
	if not can_toggle_fullscreen():
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


## 嵌入运行时由编辑器管理窗口。
static func can_toggle_fullscreen() -> bool:
	return not touch_enabled and not Engine.is_editor_hint() and not Engine.is_embedded_in_editor() \
			and DisplayServer.get_name() != "headless"


## 在独立窗口和桌面全屏之间切换。
static func toggle_fullscreen() -> void:
	if not can_toggle_fullscreen():
		return
	var fullscreen := DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN
	_set_mode(fullscreen)
	GameplaySettings.set_fullscreen(fullscreen)


static func restore_mode() -> void:
	if can_toggle_fullscreen() and not GameplaySettings.fullscreen():
		_set_mode(false)


## 4:3 拉伸模式将内部画幅固定为 4:3（320×240 逻辑视野）并铺满外部 16:9/宽屏输出，
## 用于经 HDMI→AV 转换盒接 4:3 CRT 电视时抵消横向压缩。
static func stretch_4_3_size() -> Vector2i:
	if GameplaySettings.display_aspect() == GameplaySettings.DisplayAspect.NTSC_4_3:
		return NTSC_4_3_SIZE
	return Vector2i.ZERO


static func is_stretch_4_3() -> bool:
	return stretch_4_3_size() != Vector2i.ZERO


static func apply_aspect() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null or DisplayServer.get_name() == "headless":
		return
	var root := tree.root
	var target := stretch_4_3_size()
	if target == Vector2i.ZERO:
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		root.content_scale_size = Vector2i(LOGICAL_WIDTH, LOGICAL_HEIGHT)
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	else:
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_size = target
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE


static func _set_mode(fullscreen: bool) -> void:
	if not fullscreen:
		var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		# 从全屏恢复时系统沿用启动窗口的左上角，放大后底部可能越过任务栏。
		var border := DisplayServer.window_get_size_with_decorations() - DisplayServer.window_get_size()
		var available := (area.size - border).min(Vector2i(WINDOWED_WIDTH, WINDOWED_HEIGHT))
		if available.x > 0 and available.y > 0:
			var size := Vector2i(frame_rect(available.x, available.y).size.floor())
			DisplayServer.window_set_size(size)
			var offset := DisplayServer.window_get_position() - DisplayServer.window_get_position_with_decorations()
			DisplayServer.window_set_position(area.position + (area.size - size - border) / 2 + offset)
	else:
		apply_default_fullscreen()


## 只扣除刘海和手势区。触控键叠在画面上，不参与游戏画幅或菜单缩放。
static func play_area(window: Vector2i, margin: Vector2i) -> Rect2i:
	var safe := (window - 2 * margin).max(Vector2i.ONE)
	return Rect2i((window - safe) / 2, safe)


## 只约束文字、指令和头像。两侧的地图和战场继续画到屏幕边缘。
static func hud_width(width: int) -> int:
	return mini(width, touch_hud_width) if touch_enabled and touch_hud_width > 0 else width


## 原始 256×240 画面在窗口中的居中矩形。
static func frame_rect(screen_width: int, screen_height: int) -> Rect2:
	var available := Vector2i(screen_width, screen_height)
	if touch_enabled and not is_stretch_4_3():
		available = play_area(available, safe_margin).size
	var scale := minf(available.x / float(GameDisplay.LOGICAL_WIDTH),
		available.y / float(GameDisplay.LOGICAL_HEIGHT))
	var width := GameDisplay.LOGICAL_WIDTH * scale
	var height := GameDisplay.LOGICAL_HEIGHT * scale
	return Rect2((screen_width - width) / 2.0, (screen_height - height) / 2.0, width, height)


## 窗口切换模式时系统报告的客户区尺寸可能滞后一帧，画面以实际根视口为准。
static func render_size() -> Vector2i:
	var target := stretch_4_3_size()
	if target != Vector2i.ZERO:
		return target
	var tree := Engine.get_main_loop() as SceneTree
	var size := DisplayServer.window_get_size()
	if tree != null and tree.root != null and DisplayServer.get_name() != "headless":
		size = tree.root.size
	if size.x <= 0 or size.y <= 0:
		return Vector2i(WINDOWED_WIDTH, WINDOWED_HEIGHT)
	return size


## 1080p 的菜单和文字仍按 4.5 倍排版，场景图像使用整数像素。
static func art_scale(ui_scale: float) -> float:
	return 4.0 if is_equal_approx(ui_scale, 1080.0 / LOGICAL_HEIGHT) else ui_scale


## 以原视野中心为基准，两侧取整后多出的像素由窗口裁掉。
static func art_padding(canvas_width: int, ui_scale: float) -> Vector2i:
	if ui_scale <= 0.0:
		return Vector2i.ZERO
	if touch_enabled:
		var span := Vector2(render_size()) / art_scale(ui_scale)
		return Vector2i(((span - Vector2(canvas_width, LOGICAL_HEIGHT)) * 0.5).ceil()).max(Vector2i.ZERO)
	var extra := (ui_scale / art_scale(ui_scale) - 1.0) * 0.5
	return Vector2i(ceili(canvas_width * extra), ceili(LOGICAL_HEIGHT * extra))


## 快照合成层保持窗口比例，快照内部的地图和独立人物层使用相同的场景比例。
static func apply_canvas_layout(layer: Node2D, canvas_width: int, field := false) -> float:
	var window := render_size()
	var frame := frame_rect(window.x, window.y)
	var ui_scale := frame.size.y / float(LOGICAL_HEIGHT)
	if ui_scale <= 0.0:
		return 1.0
	var scale := art_scale(ui_scale) if field else ui_scale
	layer.scale = Vector2.ONE * scale
	layer.position = (Vector2(window) - Vector2(canvas_width, LOGICAL_HEIGHT) * scale) * 0.5
	return ui_scale
