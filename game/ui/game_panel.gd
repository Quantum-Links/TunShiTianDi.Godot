class_name GamePanel
extends Control
## 编辑器按逻辑坐标排版，显示时字体在实际像素字号下栅格化。

var _metrics: Dictionary = {}
var _ratio: float = 0.0
var _pixel_font := false
var _language := GameplaySettings.Language.SIMPLIFIED


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in get_children():
		if child is Control:
			remember(child)


func remember(node: Control) -> void:
	var box := Rect2(node.position, node.size)
	var points := 0
	var alignment := Vector2.ZERO
	var source := ""
	if node is Label:
		source = node.text
		points = node.get_theme_font_size(&"font_size")
		if node.custom_minimum_size.y > 0:
			box.size.y = node.custom_minimum_size.y
		alignment = Vector2(node.horizontal_alignment, node.vertical_alignment) * 0.5
	_metrics[node] = [box, points, alignment, source]


func fit(ratio: float) -> void:
	var pixel := GameplaySettings.pixel_font()
	var language := GameplaySettings.language()
	if is_equal_approx(ratio, _ratio) and _pixel_font == pixel and _language == language:
		return
	_ratio = ratio
	_pixel_font = pixel
	_language = language
	for child in _metrics:
		var metrics: Array = _metrics[child]
		var box: Rect2 = metrics[0]
		var points: int = metrics[1]
		var origin := box.position * ratio
		if child is Label:
			child.text = DisplayText.localize(metrics[3])
			if pixel:
				PixelUiFont.layout(child, child.text, box, ratio, points * ratio, metrics[2])
				continue
			PixelUiFont.restore(child)
			var size_px := maxi(1, roundi(points * ratio))
			child.add_theme_font_size_override(&"font_size", size_px)
			# Label 内置居中会先截断半像素，和贴图的取整方向相反。
			var align: Vector2 = metrics[2]
			var font: Font = child.get_theme_font(&"font")
			var width := font.get_string_size(child.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
			origin.x += (box.size.x * ratio - width) * align.x
			origin.y += (box.size.y - points) * ratio * align.y
			child.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			child.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		child.position = origin
		child.size = box.size * ratio
