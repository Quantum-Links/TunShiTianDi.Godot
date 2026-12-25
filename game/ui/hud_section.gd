class_name HudSection
extends Control
## 一个可单独运行的界面。固定内容在场景里排版，条目多于预览时才扩充列表。
## 窗口变宽时保留编辑器里相对于参考尺寸的调整量。

@export var reference_width := 256
@export var text_scale := 1.0
## 以汉字字面中心对齐菜单行和光标。
@export var center_ideographs := true
@export var offset := Vector2.ZERO

var _slots: Dictionary = {}
var _used: Dictionary = {}
var _visible_count: Dictionary = {}
var _has_content := false
var _adjustments := {}
var _font_offsets := {}
var _ratio := 1.0
var _pixel_font := false
## 逐字显示时用整页最宽一行确定点阵，标题和正文分别排版。
## 不为空时，整页已由调用方转成显示语言，正文不再转换。
var dialogue_page := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for item in get_children():
		if not item is Control:
			continue
		var kind := item.get_class()
		if not _slots.has(kind):
			_slots[kind] = []
		_slots[kind].append(item)
		_visible_count[kind] = _slots[kind].size()
		# 场景中的基准矩形与节点当前属性之差就是手工调整。
		if item.has_meta("reference_rect"):
			var original: Rect2 = item.get_meta("reference_rect")
			var size_delta: Vector2 = item.size - original.size
			if item is Label:
				# Label 的最小高度由字体决定，不能把自动增长当作手工拖拽。
				size_delta = Vector2.ZERO
				_font_offsets[item] = item.get_theme_font_size("font_size") - int(item.get_meta("reference_size"))
			_adjustments[item] = Rect2(item.position - original.position, size_delta)
	if get_tree().current_scene == self:
		preview()


func preview() -> void:
	var view := get_viewport_rect().size
	scale = Vector2.ONE * minf(view.x / reference_width, view.y / 240.0)
	position = (view - Vector2(reference_width, 240) * scale) * 0.5
	show()


func begin(ratio: float) -> void:
	_used.clear()
	_has_content = false
	_ratio = ratio
	_pixel_font = GameplaySettings.pixel_font()
	position = offset * ratio


func reserve(kind: String) -> void:
	# 布局中的可选字段即使本帧为空，后面的节点也保持各自的编辑器位置。
	var index: int = _used.get(kind, 0)
	if index < _slots.get(kind, []).size():
		_slots[kind][index].hide()
		_used[kind] = index + 1


func finish() -> void:
	# 整页只在打开或关闭时切换可见性，避免每帧通知所有子控件重绘。
	visible = _has_content
	for kind in _visible_count:
		var first: int = _used.get(kind, 0)
		for i in range(first, _visible_count[kind]):
			_slots[kind][i].hide()
	var spare := _visible_count
	_visible_count = _used
	_used = spare


func acquire(kind: String, order: int) -> Control:
	if not _slots.has(kind):
		_slots[kind] = []
	var nodes: Array = _slots[kind]
	var index: int = _used.get(kind, 0)
	if index == nodes.size():
		var item: Control
		match kind:
			"Label":
				item = Label.new()
				item.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			"TextureRect":
				item = TextureRect.new()
				item.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			"NinePatchRect":
				item = NinePatchRect.new()
			_:
				item = ColorRect.new()
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.name = kind + str(index + 1)
		add_child(item)
		nodes.append(item)
	var node: Control = nodes[index]
	_used[kind] = index + 1
	_has_content = true
	if node.z_index != order:
		node.z_index = order
	if not node.visible:
		node.show()
	return node


func adjusted(node: Control, bounds: Rect2) -> Rect2:
	if _adjustments.has(node):
		var delta: Rect2 = _adjustments[node]
		bounds.position += delta.position
		bounds.size += delta.size
	return bounds


func bind_label(caption: String, font: Font, points: int, bounds: Rect2, horizontal: HorizontalAlignment,
		vertical: VerticalAlignment,
		ink: Color, order: int, fit_digits := false) -> void:
	var page_text := dialogue_page
	if page_text.is_empty():
		caption = DisplayText.localize(caption)
	var node := acquire("Label", order) as Label
	# 开窗时只有透明度在变，沿用同一份字形、字号和像素位置。
	if node.modulate != ink:
		node.modulate = ink
	bounds = adjusted(node, bounds)
	var is_dialogue := name == &"DialogueBox" or not page_text.is_empty()
	var font_scale := 1.0 if fit_digits else (GameplaySettings.dialogue_font_scale() if is_dialogue else GameplaySettings.font_scale())
	var fs := maxi(1, roundi((points + int(_font_offsets.get(node, 0))) * _ratio * text_scale * font_scale))
	var key := [caption, font, fs, bounds, horizontal, vertical, _ratio, center_ideographs, _pixel_font, fit_digits, page_text, font_scale]
	if node.get_meta(&"layout_key", []) == key:
		return
	node.set_meta(&"layout_key", key)
	if _pixel_font:
		if fit_digits:
			PixelUiFont.fit_digits(node, caption, bounds, _ratio, horizontal)
			return
		PixelUiFont.layout(node, caption, bounds, _ratio, fs, Vector2(horizontal, vertical) * 0.5, page_text)
		return
	PixelUiFont.restore(node)
	var max_w := bounds.size.x * _ratio
	var max_h := bounds.size.y * _ratio
	if font_scale > 1.0 and max_w > 0.0 and max_h > 0.0:
		var measured_w := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if measured_w > max_w and measured_w > 0.0:
			fs = maxi(1, floori(fs * max_w / measured_w))
		if fs > roundi(max_h):
			fs = maxi(1, roundi(max_h))
	var origin := bounds.position * _ratio
	if horizontal != HORIZONTAL_ALIGNMENT_LEFT:
		var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		origin.x += (bounds.size.x * _ratio - width) * 0.5 * horizontal
	if center_ideographs and vertical == VERTICAL_ALIGNMENT_CENTER:
		# 思源宋体的汉字字面中心在基线以上 0.38 em，字号不包含上下行距。
		origin.y += bounds.size.y * _ratio * 0.5 - font.get_ascent(fs) + 0.38 * fs
	else:
		origin.y += (bounds.size.y - float(fs) / _ratio) * _ratio * 0.5 * vertical
	UiSkin.apply_label_font(node, font, fs)
	node.text = caption
	node.position = origin
	node.size = bounds.size * _ratio


func bind_picture(texture: Texture2D, bounds: Rect2, mirror: bool, tint: Color, order: int) -> void:
	var node := acquire("TextureRect", order) as TextureRect
	bounds = adjusted(node, bounds)
	node.position = bounds.position * _ratio
	node.size = bounds.size * _ratio
	node.texture = texture
	node.flip_h = mirror
	node.modulate = tint


func bind_panel(texture: Texture2D, bounds: Rect2, border: int, margin: int, tint: Color, order: int) -> void:
	var panel := acquire("NinePatchRect", order) as NinePatchRect
	bounds = adjusted(panel, bounds)
	panel.texture = texture
	for side in 4:
		if panel.get_patch_margin(side) != border:
			panel.set_patch_margin(side, border)
	# NinePatchRect 的边距使用原图像素。按游戏中的边宽缩放节点，四角不会被拉伸。
	panel.position = bounds.position * _ratio
	panel.scale = Vector2(margin, margin).min(bounds.size * 0.5) * (_ratio / border)
	panel.size = bounds.size * _ratio / panel.scale
	panel.modulate = tint


func bind_fill(bounds: Rect2, ink: Color, order: int) -> void:
	var node := acquire("ColorRect", order) as ColorRect
	bounds = adjusted(node, bounds)
	node.position = bounds.position * _ratio
	node.size = bounds.size * _ratio
	node.color = ink
