class_name GameFieldOverview
extends RefCounted
## 将队伍、物品、计策和资源绑定到野外菜单各区域。

const FieldCommand := GameMenus.FieldCommand

const FIELD_COMMAND_LABELS := GameMenus.FIELD_COMMAND_LABELS
const TEAM_LABELS: Array = ["队列", "军师"]


static func _rect_center_y(rect: Rect2i) -> float:
	return rect.position.y + 0.5 * rect.size.y


## MenuPanel team = null, bool showParty = true, int rosterSelection = -1,
static func draw_field_overview(app, target, painter: RomArt, selection: int,
		team = null, show_party: bool = true, roster_selection: int = -1, roster = null) -> FieldMenuLayout:
	var layout := FieldMenuLayout.new(target)
	if not show_party and selection in [FieldCommand.EQUIPMENT, FieldCommand.ITEMS]:
		layout.fit_inventory()
	target.fill(-target.center_offset_x, 0, target.canvas_width, GameDisplay.LOGICAL_HEIGHT, Color8(0, 0, 0, 102))
	if show_party:
		draw_overview_party(app, target, painter, layout, roster_selection,
			roster if roster != null else app.state.formation)
	draw_overview_commands(app, target, layout, layout.commands, FIELD_COMMAND_LABELS, selection)
	draw_overview_resources(app, target, layout)
	if team != null:
		draw_overview_commands(app, target, layout, layout.submenu, TEAM_LABELS, team.selection)
	return layout


static func draw_overview_commands(app, target, layout: FieldMenuLayout,
		bounds: Rect2i, entries: Array, selection: int, min_rows: int = 0) -> void:
	UiSkin.frame(target, bounds)
	var content := bounds.grow(-layout.pixels(20))
	var capacity := maxi(min_rows, entries.size())
	for i in entries.size():
		var row := FieldMenuLayout.row(content, i, capacity)
		draw_reference_text(app, target, layout, entries[i], row, 42, null, HORIZONTAL_ALIGNMENT_CENTER)
		if i == selection:
			draw_field_cursor(app, target, layout, content.position.x, _rect_center_y(row))


static func _draw_party_header(app, target, painter: RomArt, layout: FieldMenuLayout) -> void:
	UiSkin.frame(target, layout.overview)
	var leader: int = -1 if app.state.formation.size() == 0 else app.state.formation[0]
	var head_left := -750.0
	UiSkin.scaled_portrait(target, painter, leader, layout.rect(head_left, 390.0, 200.0, 200.0), true)
	draw_reference_text(app, target, layout, "大将", layout.centered(head_left + 303.0, 326.0, 150.0, 100.0), 44, UiSkin.muted)
	draw_reference_text(app, target, layout,
		"无" if leader < 0 else GameMenus.menu_member_name(app, app.state.member(leader)),
		layout.rect(head_left + 228.0, 276.0, 250.0, 100.0), 44)


static func draw_overview_party(app, target, painter: RomArt, layout: FieldMenuLayout,
		roster_selection: int, roster) -> void:
	_draw_overview_party_4_3(app, target, painter, layout, roster_selection, roster)


## 4:3 CRT 主总览：左栏直排大将与军师放大头像，右栏上队列表、下独立谋略/阵法框。
static func _draw_overview_party_4_3(app, target, painter: RomArt, layout: FieldMenuLayout,
		roster_selection: int, roster) -> void:
	UiSkin.frame(target, layout.overview)
	var leader: int = -1 if app.state.formation.size() == 0 else app.state.formation[0]
	var strat_id: int = app.state.strategist_id
	var right_top := 420.0
	var roster_frame := layout.rect(-350.0, right_top, 750.0, 668.0)
	var tactic_frame := layout.rect(-350.0, right_top - 668.0 - 24.0, 750.0, 148.0)
	var left_col := Rect2i(layout.overview.position.x + layout.pixels(22), roster_frame.position.y,
			maxi(1, roster_frame.position.x - layout.overview.position.x - layout.pixels(40)),
			maxi(1, tactic_frame.end.y - roster_frame.position.y))
	var half_h := (left_col.size.y - layout.pixels_y(16)) >> 1
	var leader_block := Rect2i(left_col.position.x, left_col.position.y, left_col.size.x, half_h)
	var strat_block := Rect2i(left_col.position.x, left_col.end.y - half_h, left_col.size.x, half_h)
	var leader_name := "无" if leader < 0 else GameMenus.menu_member_name(app, app.state.member(leader))
	var strat_name := "无" if strat_id < 0 else GameMenus.menu_member_name(app, app.state.member(strat_id))
	_draw_portrait_card(app, target, painter, layout, leader_block, "大将", leader, leader_name)
	_draw_portrait_card(app, target, painter, layout, strat_block, "军师", strat_id, strat_name)

	if not roster.is_empty():
		UiSkin.frame(target, roster_frame)
	var r_inner := roster_frame.grow_individual(-layout.pixels(24), -layout.pixels_y(16), -layout.pixels(24), -layout.pixels_y(16))
	var cursor_w := layout.pixels(34)
	var count := mini(roster.size(), 7)
	for slot in count:
		var member = app.state.member(roster[slot])
		if member == null:
			continue
		var row := FieldMenuLayout.row(r_inner, slot, 7)
		var name_x := row.position.x + cursor_w
		var name_w := layout.pixels(290)
		var name_box := Rect2i(name_x, row.position.y, name_w, row.size.y)
		var troops_x := name_box.end.x + layout.pixels(10)
		var troops_box := Rect2i(troops_x, row.position.y, maxi(1, row.end.x - troops_x), row.size.y)
		var troop_text := "%d/%d" % [member.soldiers, member.maximum_soldiers]
		draw_reference_text(app, target, layout, GameMenus.menu_member_name(app, member), name_box, 42)
		draw_reference_text(app, target, layout, troop_text, troops_box, 42, null, HORIZONTAL_ALIGNMENT_RIGHT)
		if slot == roster_selection:
			draw_field_cursor(app, target, layout, row.position.x, _rect_center_y(row))

	UiSkin.frame(target, tactic_frame)
	var t_inner := tactic_frame.grow_individual(-layout.pixels(28), -layout.pixels_y(14), -layout.pixels(28), -layout.pixels_y(14))
	var mp_label_w := layout.pixels(78)
	var mp_val_w := layout.pixels(300)
	var mp_label := Rect2i(t_inner.position.x, t_inner.position.y, mp_label_w, t_inner.size.y)
	var mp_val := Rect2i(mp_label.end.x + layout.pixels(10), t_inner.position.y, mp_val_w, t_inner.size.y)
	var form_x := mp_val.end.x + layout.pixels(12)
	var form_box := Rect2i(form_x, t_inner.position.y, maxi(1, t_inner.end.x - form_x), t_inner.size.y)
	draw_reference_text(app, target, layout, "谋", mp_label, 42, UiSkin.muted)
	draw_reference_text(app, target, layout, "%d/%d" % [app.state.sp, app.state.strategy_capacity], mp_val, 42)
	draw_reference_text(app, target, layout, FormationRules.name(app.state.map_formation_id),
			form_box, 42, null, HORIZONTAL_ALIGNMENT_RIGHT)


static func _draw_portrait_card(app, target, painter: RomArt, layout: FieldMenuLayout,
		block: Rect2i, heading: String, officer_id: int, officer_name: String) -> void:
	var label_h := layout.pixels_y(76)
	var name_h := layout.pixels_y(78)
	var title_box := Rect2i(block.position.x, block.position.y, block.size.x, label_h)
	var name_box := Rect2i(block.position.x, block.end.y - name_h, block.size.x, name_h)
	var avail_h := maxi(16, name_box.position.y - title_box.end.y - 4)
	var side := mini(mini(block.size.x - 4, avail_h), layout.pixels(256))
	var face := Rect2i(block.position.x + ((block.size.x - side) >> 1),
			title_box.end.y + ((name_box.position.y - title_box.end.y - side) >> 1), side, side)
	draw_reference_text(app, target, layout, heading, title_box, 42, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
	if officer_id >= 0:
		UiSkin.scaled_portrait(target, painter, officer_id, face, true)
	draw_reference_text(app, target, layout, officer_name, name_box, 42, null, HORIZONTAL_ALIGNMENT_CENTER)


static func draw_overview_resources(app, target, layout: FieldMenuLayout) -> void:
	draw_resource_summary(target, layout, layout.resources, layout.level_badge, app.state.level,
			app.state.experience, app.state.gold, app.state.food)


static func draw_resource_summary(target, layout: FieldMenuLayout, frame: Rect2i, badge: Rect2i,
		level: int, experience: int, gold: int, food: int) -> void:
	UiSkin.frame(target, frame)
	UiSkin.frame(target, badge)
	var pad := layout.pixels(20)
	draw_overview_value(target, layout, badge.grow_individual(-pad, 0, -pad, 0), "历练", level)
	var gap := layout.pixels(12)
	var content := frame.grow_individual(-pad, frame.position.y - badge.end.y - gap, -pad, -gap)
	draw_overview_value(target, layout, FieldMenuLayout.row(content, 0, 3), "经验", experience)
	draw_overview_value(target, layout, FieldMenuLayout.row(content, 1, 3), "金钱", gold)
	draw_overview_value(target, layout, FieldMenuLayout.row(content, 2, 3), "兵粮", food)


static func draw_overview_value(target, layout: FieldMenuLayout,
		bounds: Rect2i, label: String, value: int) -> void:
	var label_width: int = layout.pixels(85)
	var min_points := maxi(10, layout.pixels(39))
	var char_w := PixelUiFont.full_width(min_points) if GameplaySettings.pixel_font() else float(min_points)
	var scaled_label := ceili(2.0 * char_w * GameplaySettings.font_scale())
	label_width = mini(roundi(bounds.size.x * 0.56), maxi(label_width, scaled_label))
	var name := Rect2i(bounds.position.x, bounds.position.y, label_width, bounds.size.y)
	var number := Rect2i(name.end.x, bounds.position.y, bounds.end.x - name.end.x, bounds.size.y)
	draw_reference_text(null, target, layout, label, name, 39, UiSkin.muted)
	draw_reference_text(null, target, layout, str(maxi(0, value)), number, 39, null, HORIZONTAL_ALIGNMENT_RIGHT)


static func draw_reference_text(app, target, layout: FieldMenuLayout, text,
		bounds: Rect2i, point_size: int, color = null, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if text == null or String(text) == "" or bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var advance: float = 0.0
	for i in text.length():
		advance += 0.59 if text.unicode_at(i) < 128 else 1.0
	var points := layout.pixels(point_size)
	if point_size >= 39:
		points = maxi(10, points)
	var size: int = mini(points,
		maxi(1, floori(float(bounds.size.x) / advance)))
	UiSkin.text(target, text, bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y, size, color, alignment, VERTICAL_ALIGNMENT_CENTER)


static func draw_field_cursor(app, target, layout: FieldMenuLayout, x: int, center_y: float) -> void:
	var width: int = layout.pixels(16)
	var height: int = layout.pixels(26)
	UiSkin.get_right_cursor(target, Rect2i(x, roundi(center_y - float(height) / 2.0), width, height))


static func present_field_party_picker(app, command, team_page: int = -1, roster = null) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := FieldMenuLayout.new(target)
		draw_field_overview(app, target, painter, int(command), null, true, current.selection, roster)
		if team_page >= 0:
			draw_overview_commands(app, target, layout, layout.submenu, TEAM_LABELS, team_page)


static func present_field_popup(app, command) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	var entries: Array = []
	for entry in panel.entries:
		entries.append(entry.menu_label)
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := FieldMenuLayout.new(target)
		draw_field_overview(app, target, painter, int(command), null, true, -1, null)
		draw_overview_commands(app, target, layout, layout.submenu, entries, current.selection)


static func present_field_skills(app, skills: Array, empty: String) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	panel.columns = 2
	panel.wrap_selection = false
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := FieldMenuLayout.new(target)
		draw_field_overview(app, target, painter, int(FieldCommand.TACTICS), null, false)
		var list := layout.skill_list
		var compact := true
		if compact:
			var vis_rows := maxi(2, ceili(float(mini(20, maxi(1, skills.size()))) / 2.0))
			var hug_h := layout.pixels_y(44 + vis_rows * 74)
			list.size.y = mini(list.size.y, hug_h)
		UiSkin.frame(target, list)
		if app.menu == current:
			UiSkin.frame(target, layout.skill_details)
			if current.selection >= 0 and current.selection < skills.size():
				var chosen_name: String = current.entries[current.selection].menu_label
				draw_skill_effect(app, target, layout, skills[current.selection], chosen_name)
		if skills.is_empty():
			draw_reference_text(app, target, layout, empty, list, 39 if compact else 38, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
			return
		const PAGE_SIZE := 20
		@warning_ignore("integer_division")
		var first: int = current.selection / PAGE_SIZE * PAGE_SIZE
		var last := mini(first + PAGE_SIZE, skills.size())
		var visible_count := last - first
		var rows := maxi(2, (visible_count + 1) >> 1) if compact else maxi(5, (mini(PAGE_SIZE, skills.size()) + 1) >> 1)
		var content := list.grow_individual(-layout.pixels(24), -layout.pixels_y(18), -layout.pixels(24), -layout.pixels_y(18)) if compact else list.grow(-layout.pixels(25))
		var col_width := content.size.x >> 1
		for i in range(first, last):
			var index: int = i - first
			var row := FieldMenuLayout.row(content, index >> 1, rows, layout.pixels_y(74) if compact else layout.pixels(110))
			row.size.x = col_width
			row.position.x += (index & 1) * col_width
			var color: Color = UiSkin.white if skills[i][1] else Color8(128, 128, 128)
			var name := row.grow_individual(-layout.pixels(66 if compact else 100), 0, 0, 0)
			draw_reference_text(app, target, layout, current.entries[i].menu_label, name, 40, color)
			if i == current.selection:
				draw_field_cursor(app, target, layout, row.position.x + layout.pixels(26 if compact else 54), _rect_center_y(row))


## 每项依次提供消耗、可用性、效果和状态。即使当前不能使用，也保留效果供比较。
static func draw_skill_effect(app, target, layout: FieldMenuLayout, skill: Array, skill_name := "") -> void:
	var body := layout.skill_details.grow_individual(-layout.pixels(28), -layout.pixels_y(20),
			-layout.pixels(28), -layout.pixels_y(20))
	var header_h := layout.pixels_y(76)
	var header := Rect2i(body.position.x, body.position.y, body.size.x, header_h)
	var name_w := layout.pixels(290)
	var cost_w := layout.pixels(340)
	var name_box := Rect2i(header.position.x, header.position.y, name_w, header.size.y)
	var cost_box := Rect2i(name_box.end.x + layout.pixels(12), header.position.y, cost_w, header.size.y)
	var status_x := cost_box.end.x + layout.pixels(12)
	var status_box := Rect2i(status_x, header.position.y, maxi(1, header.end.x - status_x), header.size.y)
	if not skill_name.is_empty():
		draw_reference_text(app, target, layout, skill_name, name_box, 42, GameOfficerSheet.HEADING)
	draw_reference_text(app, target, layout, "消耗 %d 点" % skill[0], cost_box, 40, null,
			HORIZONTAL_ALIGNMENT_LEFT if not skill_name.is_empty() else HORIZONTAL_ALIGNMENT_LEFT)
	if skill.size() > 3 and not skill[3].is_empty():
		draw_reference_text(app, target, layout, skill[3], status_box, 39,
				UiSkin.muted if skill[1] else ItemDetails.change_color(-1), HORIZONTAL_ALIGNMENT_RIGHT)
	var divider_y := header.end.y + layout.pixels_y(6)
	target.fill(body.position.x, divider_y, body.size.x, 1, Color8(87, 86, 89))
	var notes_top := divider_y + layout.pixels_y(12)
	var notes_box := Rect2i(body.position.x, notes_top, body.size.x, maxi(1, body.end.y - notes_top))
	if skill.size() > 2:
		var effects: Array = skill[2]
		var wrap_cols := maxi(10, floori(20.0 / GameplaySettings.font_scale()))
		var wrapped: Array = []
		for idx in effects.size():
			var src: String = str(effects[idx])
			var lines := FieldTextLayout.wrap_chinese(src, wrap_cols)
			for line in lines:
				wrapped.append([line, idx == 0])
		var row_count := maxi(4, wrapped.size())
		for r in mini(wrapped.size(), row_count):
			var entry: Array = wrapped[r]
			draw_reference_text(app, target, layout, entry[0],
					FieldMenuLayout.row(notes_box, r, row_count), 39,
					UiSkin.white if entry[1] else UiSkin.muted)


## 两栏都按实际槽位读取武将。撤销和重新排序时，兵力始终跟着本人。
static func _draw_order_column(app, target, layout: FieldMenuLayout, frame: Rect2i,
		title: String, slots: Array, cursor: int = -1) -> void:
	UiSkin.frame(target, frame)
	var content := frame.grow(-layout.pixels(20))
	var inset := layout.pixels(34)
	var split := content.position.x + roundi(content.size.x * 0.42)
	for i in range(-1, slots.size()):
		var row := FieldMenuLayout.row(content, i + 1, 8)
		var name := Rect2i(row.position.x + inset, row.position.y, split - row.position.x - inset, row.size.y)
		var troops := Rect2i(split, row.position.y, row.end.x - split - layout.pixels(10), row.size.y)
		if i == -1:
			draw_reference_text(app, target, layout, title, name, 38, UiSkin.muted)
			draw_reference_text(app, target, layout, "兵力", troops, 38, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
			continue
		var member = app.state.member_at_physical_slot(slots[i])
		if member == null:
			continue
		var count := "%d/%d" % [member.soldiers, member.maximum_soldiers]
		draw_reference_text(app, target, layout, GameMenus.menu_member_name(app, member), name, 42)
		draw_reference_text(app, target, layout, count, troops, 42, null, HORIZONTAL_ALIGNMENT_RIGHT)
		if cursor == i:
			draw_field_cursor(app, target, layout, row.position.x, _rect_center_y(row))


static func present_field_list(app, command, team_page: int = -1, order: FieldOrderState = null, empty = null) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		var replace_overview: bool = order != null or command in [FieldCommand.SAVE, FieldCommand.SETTINGS]
		var layout := draw_field_overview(app, target, painter, int(command), null, not replace_overview)
		if order != null:
			_draw_party_header(app, target, painter, layout)
		if command == FieldCommand.SETTINGS:
			draw_settings(app, target, layout, current)
			return
		if command == FieldCommand.SAVE:
			draw_field_list(app, target, layout.overview, current, empty, layout.pixels(86))
			return
		if team_page >= 0:
			draw_overview_commands(app, target, layout, layout.submenu, TEAM_LABELS, team_page)
		if order != null:
			var col_w := 562.0
			var right_x := -182.0
			var left := layout.rect(-765, 145, col_w, 550)
			var right := layout.rect(right_x, 145, col_w, 550)
			_draw_order_column(app, target, layout, left, "待选", order.remaining,
					current.selection if current.show_cursor else -1)
			_draw_order_column(app, target, layout, right, "已排", order.selected)
			return

		var title_height: int = 0 if String(current.title) == "" else 74
		var raw_height: int = mini(860, maxi(200, 72 + title_height + current.entries.size() * 74))
		draw_field_list(app, target, layout.rect(-690.0, 358.0, 720.0, float(raw_height)), current, empty,
			layout.pixels(74.0))


static func draw_settings(app, target, layout: FieldMenuLayout, panel: MenuPanel) -> void:
	if panel is InputMappingMenu:
		panel.draw_mapping(app, target, layout)
		return
	var header := layout.overview
	header.size.y = layout.pixels_y(92)
	UiSkin.frame(target, header)
	draw_reference_text(app, target, layout, panel.title, header, 42, null, HORIZONTAL_ALIGNMENT_CENTER)
	var frame := layout.overview.grow_individual(0, -header.size.y - layout.pixels_y(FieldMenuLayout.COLUMN_GAP), 0, 0)
	UiSkin.frame(target, frame)
	var margin := layout.pixels_y(24)
	var content := frame.grow_individual(0, -margin, 0, -margin)
	var arrow := Vector2i(layout.pixels(20), layout.pixels_y(32))
	# 触屏上给方向盘留出左边的空位，分类标题与说明各自对齐。
	var touch_inset := GameDisplay.touch_enabled and GameplaySettings.virtual_buttons()
	var label_inset := layout.pixels(328 if touch_inset else 78)
	var summary_inset := layout.pixels(660 if touch_inset else 504)
	for i in panel.entries.size():
		var row := FieldMenuLayout.row(content, i, panel.entries.size(), layout.pixels_y(132))
		var entry: MenuEntry = panel.entries[i]
		var active := panel.show_cursor and i == panel.selection
		var tint = RpgPanelStyle.accent if active else UiSkin.white
		var label := row.grow_individual(-layout.pixels(328 if touch_inset else 140), 0, -layout.pixels(580), 0)
		if entry is FieldSettings.Link:
			label = Rect2i(row.position.x + label_inset, row.position.y,
					summary_inset - label_inset - margin, row.size.y)
			var summary := row.grow_individual(-summary_inset, 0, -margin, 0)
			draw_reference_text(app, target, layout, entry.menu_label, label, 42, tint)
			draw_reference_text(app, target, layout, entry.summary, summary, 37, UiSkin.muted)
		elif entry is FieldSettings.Option:
			var value := row.grow_individual(-layout.pixels(640), 0, -layout.pixels(120), 0)
			draw_reference_text(app, target, layout, entry.caption, label, 39, tint)
			draw_reference_text(app, target, layout, entry.value_text, value, 39, tint, HORIZONTAL_ALIGNMENT_CENTER)
			var top := roundi(_rect_center_y(row) - arrow.y * 0.5)
			UiSkin.get_left_cursor(target, Rect2i(Vector2i(value.position.x, top), arrow), entry.can_adjust(-1))
			UiSkin.get_right_cursor(target, Rect2i(Vector2i(value.end.x - arrow.x, top), arrow), entry.can_adjust(1))
			if not entry.hint.is_empty():
				var note := Rect2i(frame.position.x, row.end.y, frame.size.x, frame.end.y - row.end.y)
				draw_reference_text(app, target, layout, entry.hint, note, 37, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			draw_reference_text(app, target, layout, entry.menu_label, label, 39, tint)
		if active:
			draw_field_cursor(app, target, layout, label.position.x - layout.pixels(48), _rect_center_y(row))


static func draw_field_list(app, target, bounds: Rect2i, panel, empty = null, row_height: int = 0,
		frozen = null, frozen_selection: int = 0, slots: int = 0) -> void:
	UiSkin.frame(target, bounds)
	var layout := FieldMenuLayout.new(target)
	var padding: int = layout.pixels(25)
	var cursor_space: int = layout.pixels(48)
	var line: int = row_height if row_height > 0 else layout.pixels(74)
	var title: String = panel.title if frozen == null else ""
	var heading := int(title != "")
	var count: int = panel.entries.size() if frozen == null else frozen.size()
	var content := bounds.grow_individual(-cursor_space, -padding, -padding, -padding)
	# 大面板按整页预留行，只有内容自适应的小弹窗按实际条目排版。
	var fixed := bounds == layout.overview
	@warning_ignore("integer_division")
	var capacity := maxi(heading + 1, content.size.y / line) if fixed else heading + maxi(1, count)
	if slots > 0:
		capacity = slots + heading
	var visible := capacity - heading
	var selection: int = panel.selection if frozen == null else frozen_selection
	@warning_ignore("integer_division")
	var first: int = clampi(selection, 0, maxi(0, count - 1)) / visible * visible
	if heading > 0:
		var header := FieldMenuLayout.row(content, 0, capacity)
		draw_reference_text(app, target, layout, title, header, 39, UiSkin.muted)
	if count == 0:
		draw_reference_text(app, target, layout, empty, FieldMenuLayout.row(content, heading, capacity),
				39, UiSkin.muted)
		return
	for i in range(first, mini(count, first + visible)):
		var row := FieldMenuLayout.row(content, heading + i - first, capacity)
		var label = panel.entries[i].menu_label if frozen == null else frozen[i]
		draw_reference_text(app, target, layout, label, row, 39)
		if frozen == null and panel.show_cursor and i == panel.selection:
			draw_field_cursor(app, target, layout, bounds.position.x + padding, _rect_center_y(row))


static func present_equipment(app, owner, indices: Array, opened_slot: int = -1) -> void:
	app.field_overview_menu = app.menu
	var preview := FieldEquipmentView.new(app, owner)
	app.menu.content_draw = func(target, painter, current: MenuPanel) -> void:
		var layout := draw_field_overview(app, target, painter, FieldCommand.EQUIPMENT, null, false)
		var index: int = indices[current.selection] if current.selection >= 0 and current.selection < indices.size() else -1
		preview.draw(app, target, painter, layout, owner, index, current, opened_slot)


static func present_field_inventory(app, owner, equipment: bool, picking_officer: bool = false,
		item_index: int = -1, frozen_items = null) -> void:
	app.field_overview_menu = app.menu
	var panel = app.field_overview_menu
	var command: int = FieldCommand.EQUIPMENT if equipment else FieldCommand.ITEMS
	var indices: Array = owner.item_indices() if owner != null else []
	var selected := indices.find(item_index)
	var labels = frozen_items
	if labels == null and owner != null and item_index >= 0:
		labels = GameMenus.field_item_labels(app, app.database, owner, indices)
	# 物品操作弹出后，目标编号不能随背包前移而改变。
	var selected_id: int = owner.entry_id(item_index) if item_index >= 0 else 0
	panel.content_draw = func(target, painter, current: MenuPanel) -> void:
		if picking_officer:
			draw_field_overview(app, target, painter, int(command), null, true, current.selection, null)
			return

		var layout := draw_field_overview(app, target, painter, int(command), null, false)
		if owner == null:
			return
		var index: int = item_index
		if index < 0 and current.selection >= 0 and current.selection < indices.size():
			index = indices[current.selection]
		draw_inventory_officer(app, target, painter, layout, owner)
		draw_field_list(app, target, layout.inventory, current, "暂无物品", 0, labels, selected,
				FieldInventoryRules.SLOT_COUNT)
		var id: int = selected_id if item_index >= 0 else owner.entry_id(index)
		var item = app.database.item(OfficerLoot.inventory_id(id)) if id != 0 else null
		UiSkin.frame(target, layout.inventory_details)
		var line := layout.inventory_caption()
		draw_reference_text(app, target, layout, ItemDetails.inventory_description(item), line, 39)
		if item_index < 0:
			return
		var popup := layout.inventory.grow(-layout.pixels(18))
		var height := mini(popup.size.y, layout.pixels_y(maxi(170, current.entries.size() * 74 + 50)))
		popup.position.y = popup.get_center().y - (height >> 1)
		popup.size.y = height
		popup = popup.grow_individual(-maxi(0, popup.size.x - layout.pixels(282)), 0, 0, 0)
		draw_field_list(app, target, popup, current)


static func draw_inventory_officer(app, target, painter: RomArt, layout: FieldMenuLayout, owner) -> void:
	_draw_inventory_officer_4_3(app, target, painter, layout, owner)
	return
	UiSkin.frame(target, layout.equipment)
	var pad := layout.pixels(40)
	var content := layout.equipment.grow(-pad)
	var details := content.grow_individual(0, 0, 0, -layout.pixels(114))
	var portrait := layout.pixels(200)
	var face := Rect2i(content.position.x, content.position.y, portrait, portrait)
	UiSkin.scaled_portrait(target, painter, owner.id, face, true)
	var caption := Rect2i(face.position.x, face.end.y, portrait, details.end.y - face.end.y)
	draw_reference_text(app, target, layout, GameMenus.menu_member_name(app, owner),
			caption, 42, null, HORIZONTAL_ALIGNMENT_CENTER)

	var unit = BattleLoadout.from_party(app.database, app.state, owner)
	var stats := details.grow_individual(-portrait - pad, 0, 0, 0)
	var names := ["兵力", "武力", "智力", "速度"]
	var values := ["%d/%d" % [owner.soldiers, owner.maximum_soldiers],
			str(unit.strength), str(unit.intelligence), str(unit.agility)]
	var extra := int(stats.size.x < 64)
	for i in names.size():
		var key := FieldMenuLayout.row(stats, 0 if i == 0 else i + extra, names.size() + extra)
		var value := FieldMenuLayout.row(stats, i + extra, names.size() + extra)
		draw_reference_text(app, target, layout, names[i], key, 38, UiSkin.muted)
		draw_reference_text(app, target, layout, values[i], value, 38, null, HORIZONTAL_ALIGNMENT_RIGHT)

	var slots := FieldInventoryRules.SLOT_COUNT
	var used: int = owner.inventory.size() - owner.inventory.count(0)
	var capacity := content.grow_individual(0, -details.size.y - pad, 0, 0)
	target.fill(capacity.position.x, details.end.y + (pad >> 1), capacity.size.x, 1, Color8(87, 86, 89))
	capacity = layout.inventory_text_area(capacity)
	# 数字和容量格分别分配宽度，避免移开方向键后末尾的 8 与第一格重叠。
	var reserved := maxi(46, layout.pixels(270))
	var step := clampi(floori((capacity.size.x - reserved) / float(slots)), 2, layout.pixels(32))
	var caption_area := capacity.grow_individual(0, 0, -slots * step - layout.pixels(12), 0)
	draw_reference_text(app, target, layout, "物品　%d / %d" % [used, slots], caption_area, 39, UiSkin.muted)
	var height := layout.pixels(28)
	for i in slots:
		target.fill(capacity.end.x - (slots - i) * step, capacity.get_center().y - (height >> 1),
				step - 1, height, UiSkin.white if i < used else Color8(82, 82, 82))


## 4:3 CRT 物品页左框：紧贴内容收短高度露出背景，头像下排 4 行大字 + 物品容量。
static func _draw_inventory_officer_4_3(app, target, painter: RomArt, layout: FieldMenuLayout, owner) -> void:
	var pad_x := layout.pixels(24)
	var pad_y := layout.pixels_y(22)
	var portrait := layout.pixels(172)
	var stat_row_h := layout.pixels_y(66)
	var footer_h := layout.pixels_y(68)
	var content_h := portrait + layout.pixels_y(16) + 4 * stat_row_h + layout.pixels_y(18) + footer_h
	var frame := layout.equipment
	frame.size.y = mini(frame.size.y, content_h + pad_y * 2)
	UiSkin.frame(target, frame)

	var inner := frame.grow_individual(-pad_x, -pad_y, -pad_x, -pad_y)
	var face := Rect2i(inner.position.x, inner.position.y, portrait, portrait)
	UiSkin.scaled_portrait(target, painter, owner.id, face, true)
	var info_x := face.end.x + layout.pixels(16)
	var info := Rect2i(info_x, face.position.y, maxi(1, inner.end.x - info_x), portrait)
	var profile = NostalgicOfficer.get_entry(owner.id)
	var style: String = profile.style_name if profile != null else ""
	var rows := 1 if style.is_empty() else 2
	draw_reference_text(app, target, layout, GameMenus.menu_member_name(app, owner),
			FieldMenuLayout.row(info, 0, rows), 44)
	if not style.is_empty():
		FieldEquipmentView.draw_style_caption(target, layout, FieldMenuLayout.row(info, 1, rows), style)

	var unit = BattleLoadout.from_party(app.database, app.state, owner)
	var names := ["兵力", "武力", "智力", "速度"]
	var values := ["%d/%d" % [owner.soldiers, owner.maximum_soldiers],
			str(unit.strength), str(unit.intelligence), str(unit.agility)]
	var ratios := [0.36, 0.48, 0.48, 0.48]
	var stats_y := face.end.y + layout.pixels_y(16)
	var stats_box := Rect2i(inner.position.x, stats_y, inner.size.x, 4 * stat_row_h)
	var gap := layout.pixels(10)
	for i in names.size():
		var line := FieldMenuLayout.row(stats_box, i, 4)
		var left_w := maxi(1, roundi(float(line.size.x - gap) * ratios[i]))
		var left_box := Rect2i(line.position.x, line.position.y, left_w, line.size.y)
		var right_box := Rect2i(left_box.end.x + gap, line.position.y, maxi(1, line.end.x - left_box.end.x - gap), line.size.y)
		draw_reference_text(app, target, layout, names[i], left_box, 40, UiSkin.muted)
		draw_reference_text(app, target, layout, values[i], right_box, 40, null, HORIZONTAL_ALIGNMENT_RIGHT)

	var divider_y := stats_box.end.y + layout.pixels_y(8)
	target.fill(inner.position.x, divider_y, inner.size.x, 1, Color8(87, 86, 89))
	var cap_box := Rect2i(inner.position.x, divider_y + layout.pixels_y(8), inner.size.x,
			maxi(1, inner.end.y - divider_y - layout.pixels_y(8)))
	var slots := FieldInventoryRules.SLOT_COUNT
	var used: int = owner.inventory.size() - owner.inventory.count(0)
	var cap_left_w := maxi(1, roundi(float(cap_box.size.x - gap) * 0.45))
	draw_reference_text(app, target, layout, "物品",
			Rect2i(cap_box.position.x, cap_box.position.y, cap_left_w, cap_box.size.y), 40, UiSkin.muted)
	draw_reference_text(app, target, layout, "%d / %d" % [used, slots],
			Rect2i(cap_box.position.x + cap_left_w + gap, cap_box.position.y,
			maxi(1, cap_box.size.x - cap_left_w - gap), cap_box.size.y), 40, null, HORIZONTAL_ALIGNMENT_RIGHT)
