class_name FieldMenuLayout
extends RefCounted
## 把菜单设计稿中的位置换算为逻辑像素，左右边缘分别取整，防止相邻控件出现缝隙。

var scale: float = 1.0
var scale_y: float = 1.0


func _init(screen) -> void:
	if GameDisplay.is_stretch_4_3():
		# 4:3 模式下横向铺满安全宽度，纵向单独撑高消除上下留白，给字号留出空间。
		scale = minf(0.24, (float(screen.canvas_width) - 8.0) / 1620.0)
		scale_y = minf(0.252, (float(GameDisplay.LOGICAL_HEIGHT) - 16.0) / 900.0)
		return
	if GameDisplay.touch_enabled:
		# 以安全区宽度铺开整页，长屏最多占用 216 行。
		scale = minf(0.24, float(screen.canvas_width) / 1920.0)
		scale_y = scale
		return
	var reference: float = float(GameDisplay.LOGICAL_HEIGHT) / 1080.0
	var aspect: float = float(screen.canvas_width) / (1920.0 * reference)
	scale = minf(reference * pow(aspect, 0.8), (float(screen.canvas_width) / 2.0 - 4.0) / 868.0)
	scale_y = scale


func pixels(size: float) -> int:
	return maxi(1, roundi(size * scale))


func pixels_y(size: float) -> int:
	return maxi(1, roundi(size * scale_y))


## （left/top 为设计空间左上角；y 轴向上）。
func rect(left: float, top: float, width: float, height: float) -> Rect2i:
	@warning_ignore("integer_division")
	var half_width: int = GameDisplay.LOGICAL_WIDTH / 2
	@warning_ignore("integer_division")
	var half_height: int = GameDisplay.LOGICAL_HEIGHT / 2
	var x: int = half_width + roundi(left * scale)
	var y: int = half_height - roundi(top * scale_y)
	var right: int = half_width + roundi((left + width) * scale)
	var bottom: int = half_height - roundi((top - height) * scale_y)
	return Rect2i(x, y, right - x, bottom - y)


func centered(x: float, y: float, width: float, height: float) -> Rect2i:
	return rect(x - width / 2.0, y + height / 2.0, width, height)


var overview: Rect2i:
	get:
		return rect(-810.0, 450.0, 1236.0, 900.0)


# 右栏固定在主菜单的位置，切到紧凑的物品或装备页时也保持原有行距。
const COLUMN_GAP := 24.0
const SIDEBAR_LEFT := 490.0 + COLUMN_GAP
const SIDEBAR_WIDTH := 810.0 - SIDEBAR_LEFT
const COMMAND_HEIGHT := 560.0

var commands: Rect2i:
	get:
		return rect(450.0, 450.0, 360.0, 596.0)


var level_badge: Rect2i:
	get:
		var menu := commands
		var inset := pixels(20)
		var gap := pixels_y(14)
		var height := pixels_y(76)
		return Rect2i(menu.position.x + inset, menu.end.y + gap,
				menu.size.x - 2 * inset, height)

var resources: Rect2i:
	get:
		var menu := commands
		var top := level_badge.get_center().y
		return Rect2i(menu.position.x, top, menu.size.x, overview.end.y - top)


var skill_details: Rect2i:
	get:
		var area := overview
		var height := pixels_y(450)
		return Rect2i(area.position.x, area.end.y - height, area.size.x, height)


var skill_list: Rect2i:
	get: return overview.grow_individual(0, 0, 0, -skill_details.size.y - pixels_y(COLUMN_GAP))


# 从同一矩形划分行，首尾边界保持对称，避免行距取整后余量堆在最后一行。
static func row(bounds: Rect2i, index: int, count: int, max_height: int = 0) -> Rect2i:
	# 条目较少时限制行距，让整组条目在窗口内居中。
	if max_height > 0 and count * max_height < bounds.size.y:
		bounds.position.y += (bounds.size.y - count * max_height) >> 1
		bounds.size.y = count * max_height
	var step := float(bounds.size.y) / count
	var top := roundi(index * step)
	return Rect2i(bounds.position.x, bounds.position.y + top, bounds.size.x,
			roundi((index + 1) * step) - top)


var submenu: Rect2i:
	get:
		return centered(260.0, 310.0, 260.0, 200.0)

var roster: Rect2i:
	get:
		return rect(-760.0, 130.0, 790.0, 545.0)

var equipment: Rect2i:
	get:
		var area := inventory_body if inventory_body.has_area() else overview
		area.end.x = inventory.position.x - (pixels(COLUMN_GAP) if inventory_body.has_area() else 0)
		return area

var inventory: Rect2i:
	get:
		var area := inventory_body if inventory_body.has_area() else overview
		var right_w := roundi(area.size.x * 0.56)
		return Rect2i(area.end.x - right_w, area.position.y, right_w, area.size.y)


var gear_officer: Rect2i
var gear_face: Rect2i
var gear_list: Rect2i
var gear_stats: Rect2i
var inventory_body: Rect2i
var inventory_details: Rect2i


## 只借用行内空隙，给方向键旁的文字留出位置。窄屏优先保留五位兵力的空间。
func inventory_text_area(line: Rect2i) -> Rect2i:
	if not GameDisplay.touch_enabled:
		return line
	var inset := clampi(GameDisplay.touch_pad_right + pixels(12) - line.position.x, 0, pixels(128))
	return line.grow_individual(-inset, 0, 0, 0)


func inventory_caption() -> Rect2i:
	var pad := pixels(38)
	return inventory_text_area(inventory_details.grow_individual(-pad, 0, -pad, 0))


## 左侧与默认右栏共用顶边和底边。增加的高度用于装备行距和兵力条，头像保持原尺寸。
func fit_inventory() -> void:
	var area := overview
	var gap := pixels_y(COLUMN_GAP)
	# 部位和换装选项复用同一列，不随库存数量改变头像区的宽度。
	var list_width := pixels(645)
	var profile_width := area.size.x - list_width
	# 保持原头像上限，留出五位兵力和军师星号的空间。小窗改为上下排。
	var face_size := mini(pixels(254), profile_width - pixels(104) - 46)
	if face_size < 38 or profile_width < 102:
		face_size = pixels(168)
	var top := commands.size.y
	var footer := maxi(16, pixels_y(100))
	var y := area.position.y
	gear_officer = Rect2i(area.position.x, y, area.size.x, top)
	gear_list = Rect2i(area.position.x + profile_width, y, list_width, top)
	inventory_details = Rect2i(area.position.x, area.end.y - footer, area.size.x, footer)
	inventory_body = area.grow_individual(0, 0, 0, -footer - gap)
	gear_stats = inventory_body.grow_individual(0, -top - gap, 0, 0)
	var inset := pixels(34 if face_size < 38 else 42)
	gear_face = Rect2i(area.position.x + inset, y + inset, face_size, face_size)
