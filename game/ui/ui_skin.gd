extends RefCounted
class_name UiSkin

const BODY_SIZE := 14
const COMPACT_SIZE := 9
const RESOURCE_PATH: String = "res://assets/resources/Presentation/NostalgicUi/"

const BOARD: Texture2D = preload("res://assets/resources/Presentation/NostalgicUi/Board.png")
const PORTRAIT_BOARD: Texture2D = preload("res://assets/resources/Presentation/NostalgicUi/PortraitBoard.png")
const CURSOR: Texture2D = preload("res://assets/resources/Presentation/NostalgicUi/Cursor.png")
const BATTLE_TARGET: Texture2D = preload("res://assets/resources/Presentation/NostalgicUi/BattleTarget.png")

static var white: Color = Color8(255, 251, 248, 255)
static var muted: Color = Color8(200, 196, 198, 255)
static var untinted: Color = Color8(255, 255, 255, 255)
static var allied_battle_hp: Color = Color8(252, 95, 172, 255)
static var enemy_battle_hp: Color = Color8(96, 160, 255, 255)
const BATTLE_HP_WIDTH: int = 50
const BATTLE_HP_HEIGHT: int = 8
const BATTLE_TARGET_SIZE: int = 16
const MENU_CURSOR_HEIGHT: int = 7
const DISABLED_CURSOR := Color("777777")
const FONT: FontFile = preload("res://assets/ui/tstd_serif.otf")
static var right_cursor: Texture2D
static var left_cursor: Texture2D
static var battle_hp_slices: Dictionary[Vector4i, Texture2D] = {}
static var battle_hp_source: Image = null

# v1.0.5 prefixes fallen officers' names in the status and reserve lists.
const FALLEN_MARKER: String = ":"

## 滚动菜单时通常只有数字改变。重复覆盖字体会让 Godot 重新测量整行文字。
static func apply_label_font(node: Label, font: Font, size: int) -> void:
	if not node.has_theme_font_override(&"font") or node.get_theme_font(&"font") != font:
		node.add_theme_font_override(&"font", font)
	if not node.has_theme_font_size_override(&"font_size") or node.get_theme_font_size(&"font_size") != size:
		node.add_theme_font_size_override(&"font_size", size)


static func officer_name(name: String, fallen: bool) -> String:
	return FALLEN_MARKER + name if fallen and name != "" else name

static func frame(screen, bounds: Rect2i) -> void:
	screen.blit_ui_sprite(BOARD, 11, bounds, untinted, true)

static func centered_rows_top(bounds: Rect2i, rows: int, row_height: int) -> int:
	return bounds.position.y + ((bounds.size.y - rows * row_height) >> 1)

static func confirmation(screen, popup: Rect2i, scale: float, yes: String, no: String, selection: int,
		max_row_height := 0) -> void:
	var padding := 4
	var content := popup.grow_individual(0, -padding, 0, -padding)
	var font_size := maxi(10, roundi(40.0 * scale))
	frame(screen, popup)
	for row in 2:
		var line := FieldMenuLayout.row(content, row, 2, max_row_height)
		if max_row_height > 0 and GameplaySettings.pixel_font():
			# 两字下沿贴齐字格，行高减一使字面中心上移半个逻辑像素。
			line.size.y -= 1
		choice_row(screen, yes if row == 0 else no, line, font_size, row == selection, true)

static func choice_row(screen, label: String, row: Rect2i, font_size: int,
	selected: bool, centered: bool = false, next_page: bool = false) -> void:
	var arrow_width := maxi(3, roundi(font_size * 0.42))
	var arrow_height := maxi(5, roundi(font_size * 0.68))
	@warning_ignore("integer_division")
	var marker_x: int = row.position.x + (row.size.x / 7 if centered else maxi(4, font_size / 2))
	if next_page:
		@warning_ignore("integer_division")
		var cx: int = row.position.x + (row.size.x - arrow_height) / 2
		@warning_ignore("integer_division")
		var cy: int = row.position.y + (row.size.y - arrow_width) / 2
		get_down_cursor(screen, Rect2i(cx, cy, arrow_height, arrow_width))
	else:
		var inset: int = 0 if centered else marker_x - row.position.x + arrow_width + 3
		text(screen, label, row.position.x + inset, row.position.y, row.size.x - inset - (0 if centered else 3),
			row.size.y, font_size, null, HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	if selected:
		@warning_ignore("integer_division")
		var ry: int = row.position.y + (row.size.y - arrow_height) / 2
		get_right_cursor(screen, Rect2i(marker_x, ry, arrow_width, arrow_height))

static func soldier_bar_fill(current: int, maximum: int, inner_width: int) -> int:
	if current <= 0 or maximum <= 0 or inner_width <= 0:
		return 0
	@warning_ignore("integer_division")
	return maxi(1, int((mini(current, maximum) * inner_width + maximum - 1) / maximum))

static func battle_hp(screen, x: int, y: int, current: int, maximum: int, align_right: bool,
	width: int, height: int = BATTLE_HP_HEIGHT) -> void:
	var fill := soldier_bar_fill(current, maximum, BATTLE_HP_WIDTH)
	draw_hp_slice(screen, x, y, fill, BATTLE_HP_WIDTH, align_right, width, height, -1)

## 转场快照和详情页复用同一张分格图。长度相同、兵力档位或地形颜色不同的条不能混用。
static func draw_hp_slice(screen, x: int, y: int, fill: int, steps: int, align_right: bool,
		width: int, height: int, ink_index: int) -> void:
	if fill <= 0 or steps <= 0 or width <= 0:
		return
	var key := Vector4i(int(align_right), fill, steps, ink_index)
	var bar: Texture2D = battle_hp_slices.get(key)
	if bar == null:
		var ink := enemy_battle_hp if align_right else allied_battle_hp
		if ink_index >= 0:
			ink = PaletteDisplay.color(ink_index)
		bar = build_hp_slice(fill, steps, align_right, ink)
		if bar == null:
			return
		battle_hp_slices[key] = bar
	var display_fill := clampi(roundi(width * fill / float(steps)), 1, width)
	if align_right:
		x += width - display_fill
	screen.blit_ui_sprite(bar, 0, Rect2i(x, y, display_fill, height), untinted, false, true)

static func build_hp_slice(fill: int, steps: int, align_right: bool, ink: Color) -> Texture2D:
	if battle_hp_source == null:
		var path := RESOURCE_PATH + "HpBar.png"
		var image: Image = null
		# 优先导入纹理（导出包可用、无 Image.load raw 读运行时警告）；开发期
		# 导入缓存缺失时才回落 raw 读取。
		if ResourceLoader.exists(path):
			var tex: Texture2D = ResourceLoader.load(path)
			if tex != null:
				image = tex.get_image()
		if image == null:
			var raw := Image.new()
			if raw.load(path) == OK:
				image = raw
		if image != null:
			if image.get_format() != Image.FORMAT_RGBA8:
				image.convert(Image.FORMAT_RGBA8)
			battle_hp_source = image
	if battle_hp_source == null:
		push_error("Missing readable v1.0.5 interface sprite: HpBar")
		return null
	# The live reference crops the atlas to roughly 13 ticks at full strength.
	@warning_ignore("integer_division")
	var full_source_width: int = battle_hp_source.get_width() / 2
	var source_width := roundi(full_source_width * fill / float(steps))
	# Both source Images flip x. Ally and enemy fill from opposite source ends.
	var left := 0 if align_right else battle_hp_source.get_width() - source_width
	# The source has three transparent rows at the top. At fractional canvas scales
	# repeat sampling wrapped the bottom edge into that gap as a detached line.
	var ink_height := battle_hp_source.get_height() - 3
	if source_width <= 0 or ink_height <= 0 or left < 0 or left + source_width > battle_hp_source.get_width():
		push_error("Invalid Battle HP source crop.")
		return null
	var region := battle_hp_source.get_region(
		Rect2i(left, battle_hp_source.get_height() - ink_height, source_width, ink_height))
	for py in region.get_height():
		for px in region.get_width():
			var c := region.get_pixel(px, py)
			if c.a8 > 0 and c.g8 < 192:
				region.set_pixel(px, py, ink)
	var texture := ImageTexture.create_from_image(region)
	texture.resource_name = "Battle HP"
	return texture

static func get_battle_target(screen, x: int, y: int, allied: bool) -> void:
	screen.blit_ui_sprite(BATTLE_TARGET, 0,
		Rect2i(x, y, BATTLE_TARGET_SIZE, BATTLE_TARGET_SIZE), untinted, false, allied)

static func leader_portrait(screen, art: RomArt, leader: int, x: int, y: int) -> void:
	portrait(screen, art, leader, x, y, true, true)

static func portrait(screen, art: RomArt, id: int, x: int, y: int, on_left: bool,
	compact: bool = false) -> void:
	var size: int = 41 if compact and id == 0xA8 else 48
	scaled_portrait(screen, art, id, Rect2i(x, y, size, size), on_left)

static func framed_portrait(screen, art: RomArt, id: int, bounds: Rect2i, on_left: bool) -> void:
	scaled_portrait(screen, art, id, bounds, on_left)
	screen.blit_ui_sprite(PORTRAIT_BOARD, 10, bounds, untinted)

static func scaled_portrait(screen, art: RomArt, id: int, bounds: Rect2i, on_left: bool) -> void:
	if id >= 0:
		if bounds.size.x != bounds.size.y:
			var side := mini(bounds.size.x, bounds.size.y)
			bounds = Rect2i(bounds.position + (bounds.size - Vector2i(side, side)) / 2, Vector2i(side, side))
		art.portrait_bounds(screen, id, bounds, not on_left)

static func text(screen, label: String, x: int, y: int, width: int, height: int, font_size: int,
	color: Variant = null, horizontal: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
	vertical: VerticalAlignment = VERTICAL_ALIGNMENT_TOP) -> void:
	screen.draw_text_aligned(label, x, y, width, height, maxi(1, font_size),
		color if color != null else white, FONT, horizontal, vertical)

static func cursor(screen, x: int, y: int, down: bool = false) -> void:
	if down:
		get_down_cursor(screen, Rect2i(x, y, 7, 4))
		return
	get_right_cursor(screen, Rect2i(x, y, 4, MENU_CURSOR_HEIGHT))

static func _horizontal_cursor(right: bool) -> Texture2D:
	# 无窗口渲染器可能共享底图。只在副本上旋转，避免改变向下箭头的尺寸和像素。
	var image := CURSOR.get_image().duplicate() as Image
	if image.is_compressed():
		image.decompress()
	image.rotate_90(CLOCKWISE)
	if right:
		image.flip_x()
	return ImageTexture.create_from_image(image)


static func get_right_cursor(screen, bounds: Rect2i, enabled := true) -> void:
	if right_cursor == null:
		right_cursor = _horizontal_cursor(true)
	screen.blit_ui_sprite(right_cursor, 0, bounds, untinted if enabled else DISABLED_CURSOR)


static func get_left_cursor(screen, bounds: Rect2i, enabled := true) -> void:
	if left_cursor == null:
		left_cursor = _horizontal_cursor(false)
	screen.blit_ui_sprite(left_cursor, 0, bounds, untinted if enabled else DISABLED_CURSOR)


static func get_down_cursor(screen, bounds: Rect2i) -> void:
	screen.blit_ui_sprite(CURSOR, 0, bounds, untinted)
