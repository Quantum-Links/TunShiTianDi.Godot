class_name PixelUiFont
extends RefCounted
## 字形只在设计字号下栅格化。手机屏幕按整数像素放大，避免同一行笔画粗细不一。

const SMALL: FontFile = preload("res://assets/ui/pixel/grid_8.otf")
const MEDIUM: FontFile = preload("res://assets/ui/pixel/grid_10.otf")
const LARGE: FontFile = preload("res://assets/ui/pixel/grid_12.otf")


static func grid_size(height: float) -> int:
	if height >= 11.0:
		return 12
	return 10 if height >= 9.0 else 8


static func dot_size(ratio: float) -> float:
	if GameDisplay.touch_enabled:
		return maxf(1.0, ceilf(ratio - 0.5))
	return GameDisplay.art_scale(ratio)


## 每个全角字占用的逻辑宽度。与 HudSection 的实际字号取整一致。
static func full_width(points: int) -> float:
	var view := GameDisplay.render_size()
	var ratio := GameDisplay.frame_rect(view.x, view.y).size.y / GameDisplay.LOGICAL_HEIGHT
	var dot := dot_size(ratio)
	return grid_size(roundi(points * ratio) / dot) * dot / ratio


static func font_for(grid: int) -> FontFile:
	match grid:
		12: return LARGE
		10: return MEDIUM
	return SMALL


static func _text_width(font: Font, grid: int, caption: String, page: String) -> float:
	if page.is_empty():
		return font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, grid).x
	return font.get_multiline_string_size(page, HORIZONTAL_ALIGNMENT_LEFT, -1, grid).x


## bounds 是逻辑坐标。正常 UI 与战斗读数的父节点均以窗口像素为单位。
static func layout(node: Label, caption: String, bounds: Rect2, ratio: float,
		requested_px: float, align: Vector2, page := "") -> void:
	var base_dot := dot_size(ratio)
	var dot := base_dot
	var box := Rect2(bounds.position * ratio, bounds.size * ratio)
	var grid := grid_size(requested_px / base_dot)
	var font := font_for(grid)
	var width := _text_width(font, grid, caption, page)
	var desired_scale := base_dot
	if requested_px >= 9.0 * base_dot:
		# 统一按最清晰的 12px 点阵平滑适配字号，避免同菜单相邻行在 12/10/8 点阵间骤降错位。
		grid = 12
		font = LARGE
		width = _text_width(font, grid, caption, page)
	desired_scale = requested_px / float(grid)
	var fit := minf((box.size.x + 0.01) / maxf(width, 1.0), (box.size.y + 0.01) / float(grid))
	dot = maxf(0.5, minf(desired_scale, fit))

	# 以场景中心为原点对齐整格，避免居中、右对齐或窗口变宽时产生半格偏移。
	var center: Vector2 = Vector2(GameDisplay.render_size()) * 0.5 - node.get_parent().global_position
	if not page.is_empty():
		width = font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, grid).x
	var extent := Vector2(width, grid)
	var origin := box.position + (box.size - extent * dot) * align
	UiSkin.apply_label_font(node, font, grid)
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	node.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	node.scale = Vector2.ONE * dot
	node.position = (origin - center).round() + center if (GameDisplay.touch_enabled or dot != base_dot) else center + ((origin - center) / dot).round() * dot
	node.size = extent.max(box.size / dot)
	node.text = caption


## 两套字模的数字上方都留了两格，实际笔画分别高 7 和 8 格。
## 以可见字面贴齐血条的两条边，避免整行字框挤进血条后再次缩小。
static func fit_digits(node: Label, caption: String, bounds: Rect2, ratio: float,
		align: HorizontalAlignment) -> void:
	var grid := 12 if bounds.size.y >= 8 else 10
	var font := font_for(grid)
	var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, grid).x
	var box := Rect2(bounds.position * ratio, bounds.size * ratio)
	var dot := box.size.y / (8.0 if grid == 12 else 7.0)
	UiSkin.apply_label_font(node, font, grid)
	node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	node.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	node.scale = Vector2(minf(dot, box.size.x / width), dot)
	node.position = box.position - Vector2(0, 2 * dot)
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		node.position.x += box.size.x - width * node.scale.x
	node.size = Vector2(width, grid)
	node.text = caption


static func restore(node: Label) -> void:
	if node.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
		return
	if node.get_theme_font(&"font") not in [SMALL, MEDIUM, LARGE]:
		return
	node.scale = Vector2.ONE
	node.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
	node.remove_theme_font_override(&"font")
