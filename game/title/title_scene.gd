class_name TitleScene
extends Node2D
## 标题与人物介绍直接读取时间轴。文字只在切页时排版，逐帧仅更新显隐与淡入。

@export_range(0, 10827) var preview_frame := 300
var _page := -2
var _stage := -1
var _rows: Array = []
var _glyphs: Array[Label] = []
var _scans: Array[Sprite2D] = []
var _portrait_positions: Array[Vector2] = []
var _last_size := Vector2i.ZERO
var _pixel_font := false
var _language := GameplaySettings.Language.SIMPLIFIED


func _ready() -> void:
	if get_tree().current_scene == self:
		var view := TitleView.new(RomArt.new(RomDatabase.load_game()))
		present(view, preview_frame, 0.0)
	else:
		hide()


func present(view: TitleView, frame: int, subframe: float) -> void:
	show()
	var size := GameDisplay.render_size()
	var pixel := GameplaySettings.pixel_font()
	var language := GameplaySettings.language()
	if _last_size != size or _pixel_font != pixel or _language != language:
		_pixel_font = pixel
		_language = language
		_last_size = size
		var area := GameDisplay.frame_rect(size.x, size.y)
		position = area.position
		$Art.scale = Vector2.ONE * (area.size.y / 240.0)
		$Headings.fit($Art.scale.x)
		_page = -2
	var time := frame + subframe
	var scan := frame >= 20 and frame <= 147
	var intro: bool = frame > view.data.attract_start_frame
	var page := -1
	if intro:
		for group in view.data.groups:
			if frame >= group.start_frame:
				page = group.index
	$Art/Scanlines.visible = scan
	$Art/Logo.visible = frame >= 148 and page < 0
	$Art/Caption.visible = $Art/Logo.visible
	$Headings.visible = frame >= 148 and not intro
	$Art/Portraits.visible = false
	$Introduction.visible = intro
	if scan:
		_show_scan(view, (frame - 20) >> 2, time)
		return
	if frame < 148:
		return
	if not intro:
		var caption := TitleView.caption_reveal.brightness_at(time)
		$Art/Logo.modulate = _shade(TitleView.logo_reveal.brightness_at(time))
		$Art/Caption.modulate = _shade(caption)
		$Headings.modulate = _ink(caption)
		return
	var fade = view.data.global_fades[page + 1]
	var brightness := ScreenFade.new(fade.start_frame, fade.end_frame - fade.start_frame, true).brightness_at(time)
	if page < 0:
		$Art/Logo.modulate = _shade(brightness)
		$Art/Caption.modulate = _shade(brightness)
	else:
		var group = view.data.groups[page]
		if frame < group.display_frame:
			$Introduction.hide()
			return
		_show_portraits(view, group, frame, brightness)
	if page != _page:
		_layout_page(view, page)
		_page = page
	for row in _rows:
		var reveal := 1.0
		if row.source.palette_group != 1:
			reveal = row.fade.brightness_at(time)
		var tint := _ink(reveal * brightness)
		for slot in row.letters:
			slot.label.visible = frame > slot.at
			slot.label.modulate = tint


func _show_scan(view: TitleView, stage: int, time: float) -> void:
	$Art/Scanlines.modulate = _shade(TitleView.scan_exit.brightness_at(time))
	if stage == _stage:
		return
	_stage = stage
	var used := 0
	for part in view._scan[stage]:
		var box := Rect2i(part.x, part.y, part.width, mini(part.height, 96 - part.source_y))
		var clip := box.intersection(Rect2i(8, 8, 240, 224))
		if not clip.has_area():
			continue
		if used == _scans.size():
			var band := Sprite2D.new()
			band.centered = false
			band.texture = $Art/Logo.texture
			band.region_enabled = true
			$Art/Scanlines.add_child(band)
			_scans.append(band)
		var node := _scans[used]
		used += 1
		var source := Vector2i(part.source_x, part.source_y) + clip.position - box.position
		node.position = clip.position
		node.region_rect = Rect2(source, clip.size)
		node.show()
	for i in range(used, _scans.size()):
		_scans[i].hide()


func _show_portraits(view: TitleView, group, frame: int, brightness: float) -> void:
	var portraits: Node2D = $Art/Portraits
	portraits.show()
	portraits.modulate = _shade(brightness)
	var shift := 0 if group.slide_frame < 0 else maxi(0, 248 - (frame - group.slide_frame) * 8)
	for i in portraits.get_child_count():
		var sprite: Sprite2D = portraits.get_child(i)
		if _portrait_positions.size() <= i:
			_portrait_positions.append(sprite.position)
		sprite.visible = i < group.portraits.size()
		if not sprite.visible:
			continue
		if _page != group.index:
			var entry = view._art.characters.entries[group.portraits[i]]
			sprite.texture = load(BattleCharacterArt.RESOURCE_FOLDER + entry.portrait + ".png")
		var anchor := Vector2i(_portrait_positions[i])
		var box := Rect2i(anchor.x + (-shift if sprite.flip_h else shift), anchor.y, 48, 48)
		var clip := box.intersection(Rect2i(8, 8, 240, 224))
		sprite.visible = clip.has_area()
		if sprite.visible:
			var left := box.end.x - clip.end.x if sprite.flip_h else clip.position.x - box.position.x
			sprite.position = clip.position
			sprite.region_rect = Rect2(left, clip.position.y - box.position.y, clip.size.x, clip.size.y)


func _layout_page(view: TitleView, page: int) -> void:
	_rows.clear()
	var used := 0
	var ratio: float = $Art.scale.x
	var rows: Array = view.data.text_rows.filter(func(row): return row.page == page)
	var lines := _page_lines(view, rows)
	for index in rows.size():
		var row = rows[index]
		var letters := []
		for column in row.glyphs.size():
			var glyph = row.glyphs[column]
			if glyph.space:
				continue
			if used == _glyphs.size():
				var label := Label.new()
				label.name = "Glyph%d" % used
				label.mouse_filter = Control.MOUSE_FILTER_IGNORE
				$Introduction.add_child(label)
				_glyphs.append(label)
			var label := _glyphs[used]
			used += 1
			label.text = lines[index][column]
			if _pixel_font:
				PixelUiFont.layout(label, label.text, Rect2(glyph.x, glyph.y, 16, 16), ratio,
						UiSkin.BODY_SIZE * ratio, Vector2(0.5, 0.5))
			else:
				PixelUiFont.restore(label)
				label.position = Vector2(glyph.x, glyph.y) * ratio
				label.add_theme_font_size_override(&"font_size", maxi(1, roundi(UiSkin.BODY_SIZE * ratio)))
				label.size = Vector2(16, 16) * ratio
			letters.append({"label":label, "at":maxi(glyph.load_frame, row.fade_frame)})
		_rows.append({"source":row, "letters":letters, "fade":ScreenFade.new(row.fade_frame, 20, false)})
	for i in range(used, _glyphs.size()):
		_glyphs[i].hide()


## 每个字各有一个 Label，转换时要合回整页，才看得到上下文。
static func _page_lines(view: TitleView, rows: Array) -> PackedStringArray:
	var lines := PackedStringArray()
	for row in rows:
		var line := ""
		for glyph in row.glyphs:
			line += " " if glyph.space else String.chr(view._art.database.reference_character(glyph.code))
		lines.append(line)
	return DisplayText.localize("\n".join(lines)).split("\n")


static func _shade(brightness: float) -> Color:
	var value := roundi(clampf(brightness, 0.0, 1.0) * 255.0)
	return Color8(value, value, value)


static func _ink(brightness: float) -> Color:
	return TitleView.text_color(brightness)
