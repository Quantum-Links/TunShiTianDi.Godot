extends SceneTree
## 直接检查编辑器场景中实际使用的控件、窗口淡入和复用。

var checks := 0
var failures := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	check(not GameplaySettings.pixel_font(), "新建配置默认使用黑体字体")
	# 本段核对原版基线布局，随后检查两套字体的切换及缩放。
	GameplaySettings.settings.pixel_font = false
	GameplaySettings.settings.font_scale_percent = 100
	GameplaySettings.settings.dialogue_font_scale_percent = 100
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	app.menu = MenuPanel.new("", [MenuEntry.new("是", Callable()), MenuEntry.new("否", Callable())], Callable())
	GameMenus.configure_confirmation_menu(app)
	check(app.menu.actor_window_bounds == DialoguePanel.field_choice_bounds(app.wide_canvas_width()),
			"确认框的遮挡范围与实际位置一致")
	var released: WeakRef = weakref(app.menu)
	app.menu = null
	check(released.get_ref() == null, "关闭确认框后回调不保留菜单")
	var ui := app.ui_scene
	ui.set_native_active(true)
	for group in ui.get_children():
		check(group is HudSection and group.scene_file_path != "", "editable panel " + group.name)
		check(group.find_children("*","Label").size() >= 2, "authored labels " + group.name)
		check(group.find_children("*","NinePatchRect").size() > 0, "authored frame " + group.name)
	var panel := ui.get_node("Menu") as HudSection
	var starts := panel.get_child_count()
	var frame := Rect2i(20, 30, 100, 60)
	var board: NinePatchRect
	var portrait: TextureRect
	var labels := {}
	for i in 3:
		ui.begin(256, &"Menu")
		UiSkin.frame(ui, frame)
		UiSkin.text(ui, "攻击", 24, 34, 92, 10, 10, UiSkin.white, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
		ui.draw_text("靖圣", 24, 60, 60, 8, 8, Color8(255, 255, 255, 255))
		UiSkin.cursor(ui, 104, 36)
		ui.fill(20, 100, 100, 4, Color8(40, 40, 40, 200))
		ui.fill(220, 220, 0, 5, Color8(255, 0, 0, 255))
		ui.draw_layer = "Dialogue"
		ui.use_section(&"DialogueBox")
		UiSkin.framed_portrait(ui, app.art, 0xA8, Rect2i(30, 40, 48, 48), true)
		UiSkin.text(ui, "军师妙算", 84, 44, 100, 9, 9, UiSkin.white, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
		UiSkin.get_down_cursor(ui, Rect2i(120, 44, 7, 4))
		ui.finish()
		var orders := {}
		var visible := 0
		for node in ui.find_children("*","Control",true,false):
			if not node.is_visible_in_tree() or node is HudSection:
				continue
			visible += 1
			check(not orders.has(node.z_index), "unique depth " + node.name)
			orders[node.z_index] = true
			if node is Label:
				labels[node.text] = node
				check(node.get_theme_font("font") == UiSkin.FONT, "shared OTF " + node.text)
			if node is NinePatchRect and node.get_parent() == panel:
				board = node
			if node is TextureRect and node.z_index == 6:
				portrait = node
		check(visible == 9, "no zero-width or stale controls: %s" % visible)
		check(board != null and board.position == Vector2(20,30) * ui.ratio, "window position")
		check((board.size * board.scale).is_equal_approx(Vector2(100,60) * ui.ratio), "window bounds")
		check(board.patch_margin_left == 11 and board.texture != null, "native nine patch")
		check(portrait != null and portrait.position == Vector2(30,40) * ui.ratio, "portrait position")
		check(labels.size() == 3 and labels.has("攻击") and labels.has("靖圣") and labels.has("军师妙算"), "text")
		check(labels["攻击"].get_theme_font_size("font_size") == roundi(10 * ui.ratio), "font size")
		check(labels["攻击"].modulate.a8 == board.modulate.a8, "window fade synchronization")
		check(labels["军师妙算"].modulate.a8 == 255, "independent layers")
		if i == 0:
			check(board.modulate.a8 == 0, "enter fade")
			ui._windows[Rect2i(20,30,100,60)] -= 1.0
		else:
			check(board.modulate.a8 == 255, "persistent window")
	check(panel.get_child_count() == starts, "reuse authored controls")
	_check_pixel_font(panel, labels["攻击"])
	for enabled in [true, false]:
		GameplaySettings.settings.pixel_font = enabled
		app.title_scene.present(app.title_view, 300, 0.0)
		app.ending_scene.show_card(0, 1.0)
		for node in [app.title_scene.get_node("Headings/Copyright"),
				app.ending_scene.card_page().get_node("Heading")]:
			check((node.get_theme_font("font") != UiSkin.FONT) == enabled, "title and credits toggle")
	app.title_scene.hide()
	app.ending_scene.hide()
	ui.begin(428, &"Shop")
	UiSkin.frame(ui, frame)
	ui.finish()
	check(not panel.visible and not ui.get_node("DialogueBox").visible, "hide inactive panels")
	check(ui.get_node("Shop/Frame1").position.x == (20 + 86) * ui.ratio, "widescreen alignment")
	_check_section_reuse(ui, panel)
	ui.set_native_active(false)
	check(not ui.is_visible_in_tree(), "hidden overlay")
	print("SMOKE NATIVE-UI ", "OK" if failures == 0 else "FAIL", " CHECKS=", checks, " FAILS=", failures)
	quit(0 if failures == 0 else 1)


func _check_section_reuse(ui: UiScene, panel: HudSection) -> void:
	ui.begin(256, &"Menu")
	ui.draw_text("武力", 20, 30, 50, 12, 10, Color.WHITE)
	ui.use_section(&"DialogueBox")
	ui.draw_text("计策", 20, 60, 50, 12, 10, Color.WHITE)
	ui.use_section(&"Menu")
	ui.draw_text("智力", 20, 90, 50, 12, 10, Color.WHITE)
	ui.finish()
	var visible_text: Array[String] = []
	for label: Label in panel.find_children("*", "Label", false, false):
		if label.is_visible_in_tree():
			visible_text.append(label.text)
	check(visible_text == ["武力", "智力"], "同帧返回菜单保留前一个条目且不显示旧文字")
	check(ui.get_node("DialogueBox").visible and not ui.get_node("Shop").visible, "换页隐藏旧商店")
	ui.begin(256, &"Menu")
	ui.finish()
	check(not panel.visible and not ui.get_node("DialogueBox").visible, "空帧隐藏之前的全部面板")


func _check_pixel_font(panel: HudSection, label: Label) -> void:
	for grid in [8, 10, 12]:
		var face := PixelUiFont.font_for(grid)
		check(face.get_height(grid) == grid, "native height %d" % grid)
		check(face.get_string_size("刘备01", HORIZONTAL_ALIGNMENT_LEFT, -1, grid).x == grid * 3,
				"full and half width %d" % grid)
		for c in "像素字体开启关闭公孙瓒贲闿玉玺阚轸★↗↘":
			check(face.has_char(c.unicode_at(0)), "glyph %s %d" % [c, grid])
	for ratio in [3.0, 3.2, 4.0, 4.5, 6.0]:
		for enabled in [true, false]:
			GameplaySettings.settings.pixel_font = enabled
			panel.begin(ratio)
			panel.bind_label("攻击", UiSkin.FONT, 10, Rect2(24, 34, 92, 10),
					HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER, UiSkin.white, 1)
			panel.finish()
			var font := label.get_theme_font(&"font")
			var size := label.get_theme_font_size(&"font_size")
			if enabled:
				check(label.scale.x >= 0.5 and is_equal_approx(label.scale.x, label.scale.y), "scene grid")
				check(font == PixelUiFont.font_for(size) and size in [8, 10, 12], "native strike")
				check(label.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "nearest")
			else:
				check(font == UiSkin.FONT and label.scale == Vector2.ONE and size == roundi(10 * ratio),
						"same label returns to normal")
