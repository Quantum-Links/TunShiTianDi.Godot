class_name DirectScreen
extends Node
## 主画面直接画到屏幕，省掉引擎每帧的一次整屏拷贝。
## 只支持原生 OpenGL。ANGLE 上屏的方向不同，沿用默认方式。开启期间主画面不能读回，CRT 滤镜和截图要先切回中间图。

var active := false
var _main := RID()
var _swap := RID()


static func supported() -> bool:
	return DisplayServer.get_name() != "headless" and not GameDisplay.touch_enabled \
		and RenderingServer.get_current_rendering_driver_name() in ["opengl3", "opengl3_es"]


func present(enabled: bool) -> void:
	enabled = enabled and supported()
	if enabled == active:
		return
	active = enabled
	_main = get_viewport().get_viewport_rid()
	if not _swap.is_valid():
		_create_swap_view()
	RenderingServer.viewport_set_active(_swap, active)
	RenderingServer.viewport_set_parent_viewport(_main, _swap if active else RID())
	RenderingServer.viewport_set_render_direct_to_screen(_main, active)
	if active:
		RenderingServer.frame_pre_draw.connect(_flip)
	else:
		RenderingServer.frame_pre_draw.disconnect(_flip)
		RenderingServer.viewport_set_global_canvas_transform(_main, get_viewport().get_final_transform())


## 引擎只在拷贝上屏之后换帧，直接画时没有这一步。
## 另挂一个空视口，排在主画面后面上屏，由它触发换帧。
## 引擎会跳过边长不足 2 的视口。不从窗口原点按原尺寸上屏时，又会先清空整个窗口。
## 所以左下角固定留有 2×2 个黑色像素。
func _create_swap_view() -> void:
	_swap = RenderingServer.viewport_create()
	RenderingServer.viewport_set_disable_2d(_swap, true)
	RenderingServer.viewport_set_size(_swap, 2, 2)
	RenderingServer.viewport_set_clear_mode(_swap, RenderingServer.VIEWPORT_CLEAR_ONLY_NEXT_FRAME)
	RenderingServer.viewport_set_update_mode(_swap, RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	RenderingServer.viewport_attach_to_screen(_swap, Rect2(0, 0, 2, 2), DisplayServer.MAIN_WINDOW_ID)


## OpenGL 的中间图上下颠倒，平时在拷贝时翻正，直接画要自己翻。
## 只改渲染端的变换，节点坐标和鼠标位置不受影响。窗口缩放会重设变换，所以每帧绘制前都写一次。
func _flip() -> void:
	var view := get_viewport()
	var flip := Transform2D(Vector2.RIGHT, Vector2.UP, Vector2(0, get_window().size.y))
	RenderingServer.viewport_set_global_canvas_transform(_main, flip * view.get_final_transform())


func _exit_tree() -> void:
	present(false)
	if _swap.is_valid():
		RenderingServer.free_rid(_swap)
		_swap = RID()
