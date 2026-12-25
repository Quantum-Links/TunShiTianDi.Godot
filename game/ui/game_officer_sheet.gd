class_name GameOfficerSheet
extends RefCounted
## 队伍、编所和战场查看共用一页，敌方的能力按本场实际出战配置显示。

const STAT_LABELS := ["武力", "智力", "速度", "攻击", "防御", "谋略"]
const HEADING := Color8(248, 218, 157)
const TRACK := Color8(78, 75, 75)
const BAR := Color8(231, 162, 74)
const PANEL_WIDTH := 1680
const TOP_HEIGHT := 490
const GAP := 22
const LESSON_ROW := 66
# 三个入口都预留五行，能放下 25 个计策和 10 个阵法。换将只更新内容。
const LESSON_ROWS := 5
const LESSON_HEIGHT := 106 + LESSON_ROWS * LESSON_ROW
const SHEET_HEIGHT := TOP_HEIGHT + GAP + LESSON_HEIGHT


static func show_officer_sheet(app, id: int, reserve: bool, back: Callable) -> void:
	app.statistics_officer = id
	app.statistics_reserve = reserve
	app.statistics_back = back
	app.menu = null
	app.dialogue = null
	app.mode = ScreenMode.STATISTICS


static func update_officer_sheet(app, buttons: int) -> void:
	if (buttons & app.CANCEL_BUTTON) != 0:
		if app.statistics_back != null and app.statistics_back.is_valid():
			app.statistics_back.call()
		return
	var move := int((buttons & FieldInputRules.RIGHT) != 0) - int((buttons & FieldInputRules.LEFT) != 0)
	var list: Array = app.state.reserve if app.statistics_reserve else app.state.formation
	if move != 0 and not list.is_empty():
		app.statistics_officer = list[posmod(list.find(app.statistics_officer) + move, list.size())]


static func viewing_battle_officer(app) -> bool:
	return app.mode == ScreenMode.BATTLE and app.battle != null \
		and app.battle_controller != null \
		and app.battle_controller.presentation.phase == BattlePhase.STATISTICS


static func draw_selected_enemy(app, target) -> void:
	var slot: int = app.battle_controller.presentation.stats_index
	if slot >= 0 and slot < app.battle.enemies.size():
		draw_officer_sheet(app, target, app.battle.enemies[slot])


static func draw_officer_sheet(app, target, enemy = null) -> void:
	var layout := FieldMenuLayout.new(target)
	# 超宽屏按高度封顶，上下各留六个逻辑像素。
	if GameDisplay.is_stretch_4_3():
		layout.scale = minf(layout.scale, (float(target.canvas_width) * 0.5 - 4.0) / 872.0)
		layout.scale_y = minf(0.245, (GameDisplay.LOGICAL_HEIGHT - 16.0) / SHEET_HEIGHT)
	else:
		layout.scale = minf(layout.scale, (GameDisplay.LOGICAL_HEIGHT - 12.0) / SHEET_HEIGHT)
		layout.scale_y = layout.scale
	var id: int = enemy.id if enemy != null else app.statistics_officer
	var profile = NostalgicOfficer.get_entry(id)
	var member = app.state.member(id) if enemy == null and not app.statistics_reserve else null
	var unit = enemy
	var fallen := false
	if member != null:
		unit = BattleLoadout.from_party(app.database, app.state, member)
		fallen = not app.state.is_alive(member)
	elif enemy == null:
		unit = BattleLoadout.from_character(app.database, id, app.state.level)
		unit.attack = 0
		unit.defense = 0
		fallen = app.state.general_state(id, app.database.character(id)) == RosterRules.DEAD_RESERVE_STATE
	var caption := GameMenus.menu_member_name(app, member) if member != null else UiSkin.officer_name(unit.name, fallen)
	var tactics: Array[String] = []
	var ids: Array = unit.tactic_ids if enemy != null else BattleLoadout.available_field_tactics(id, unit.level)
	for key in ids:
		var tactic = app.database.tactic(key)
		if tactic != null:
			tactics.append(tactic.name)
	var forms := _formations(unit, profile, enemy != null)
	var top := SHEET_HEIGHT * 0.5
	var compact := true
	var top_h: float = 545.0 if compact else float(TOP_HEIGHT)
	var lesson_h: float = float(SHEET_HEIGHT) - top_h - float(GAP)
	var lower := top - top_h - float(GAP)
	var left := -PANEL_WIDTH * 0.5
	if compact:
		_draw_identity(app, target, layout, layout.rect(left, top, 610, top_h),
				unit, profile, caption, fallen, enemy != null)
		_draw_stats(app, target, layout, layout.rect(-208, top, 380, top_h), unit, enemy != null)
		_draw_gear(app, target, layout, layout.rect(194, top, 646, top_h), unit)
		_draw_lessons(app, target, layout, layout.rect(left, lower, 1012, lesson_h),
				"习得计策", tactics, 5)
		_draw_lessons(app, target, layout, layout.rect(194, lower, 646, lesson_h),
				"习得阵法", forms, 2)
	else:
		_draw_identity(app, target, layout, layout.rect(left, top, 504, TOP_HEIGHT),
				unit, profile, caption, fallen, enemy != null)
		_draw_stats(app, target, layout, layout.rect(-314, top, 570, TOP_HEIGHT), unit, enemy != null)
		_draw_gear(app, target, layout, layout.rect(278, top, 562, TOP_HEIGHT), unit)
		_draw_lessons(app, target, layout, layout.rect(left, lower, 1096, LESSON_HEIGHT),
				"习得计策", tactics, 5)
		_draw_lessons(app, target, layout, layout.rect(278, lower, 562, LESSON_HEIGHT),
				"习得阵法", forms, 2)
	var roster: Array = app.battle.enemies if enemy != null else (
			app.state.reserve if app.statistics_reserve else app.state.formation)
	if roster.size() > 1:
		UiSkin.get_left_cursor(target, layout.centered(-862, 0, 18, 32))
		UiSkin.get_right_cursor(target, layout.centered(862, 0, 18, 32))


static func _formations(unit, profile, enemy: bool) -> Array[String]:
	var forms: Array[String] = []
	var lessons: Array = profile.lessons() if profile != null and not enemy else []
	for form in FormationRules.MENU_ORDER:
		if enemy:
			if form == FormationRules.FormationId.SCATTER or not SanguowaiTactics.enemy_knows_formation(
					unit.id, unit.level, form, unit.intelligence):
				continue
		else:
			var row = SanguowaiTactics.formation(form)
			if not lessons.has(row.sanguowai_id) or not SanguowaiTactics.unlocked(row, unit.level):
				continue
		forms.append(FormationRules.name(form))
	return forms


static func _pair(app, target, layout, rect: Rect2i, label: String, value: String) -> void:
	GameFieldOverview.draw_reference_text(app, target, layout, label, rect, 39, UiSkin.muted)
	GameFieldOverview.draw_reference_text(app, target, layout, value, rect, 40, null, HORIZONTAL_ALIGNMENT_RIGHT)


static func _pair_split(app, target, layout: FieldMenuLayout, rect: Rect2i,
		label: String, value: String, label_ratio := 0.48) -> void:
	var gap := layout.pixels(12)
	var label_w := maxi(1, roundi(float(rect.size.x - gap) * label_ratio))
	var left_box := Rect2i(rect.position.x, rect.position.y, label_w, rect.size.y)
	var right_box := Rect2i(left_box.end.x + gap, rect.position.y, maxi(1, rect.end.x - left_box.end.x - gap), rect.size.y)
	GameFieldOverview.draw_reference_text(app, target, layout, label, left_box, 39, UiSkin.muted)
	GameFieldOverview.draw_reference_text(app, target, layout, value, right_box, 40, null, HORIZONTAL_ALIGNMENT_RIGHT)


static func _compact_gear_power(piece) -> String:
	var power := ItemDetails.gear_power(piece)
	if power.begins_with("攻击 "):
		return "攻 " + power.substr(3)
	if power.begins_with("防御 "):
		return "防 " + power.substr(3)
	return power


static func _draw_identity(app, target, layout: FieldMenuLayout, bounds: Rect2i,
		unit, profile, caption: String, fallen: bool, enemy: bool) -> void:
	UiSkin.frame(target, bounds)
	var compact := true
	var pad := layout.pixels(20 if compact else 32)
	var inner := bounds.grow(-pad)
	var width := layout.pixels(310 if compact else 210)
	var header_h := maxi(width, layout.pixels_y(210)) if compact else width
	var portrait := Rect2i(inner.position.x, inner.position.y + ((header_h - width) >> 1), width, width)
	UiSkin.scaled_portrait(target, app.art, unit.id, portrait, not enemy)
	var info := Rect2i(portrait.end.x + layout.pixels(14 if compact else 32), inner.position.y,
			inner.end.x - portrait.end.x - layout.pixels(14 if compact else 32), header_h)
	var style: String = profile.style_name if profile != null else ""
	if compact:
		var is_strategist := caption.ends_with("★")
		var main_name := caption.trim_suffix("★") if is_strategist and not style.is_empty() else caption
		var sub_name := (style + "★") if is_strategist and not style.is_empty() else style
		var name_h := roundi(header_h * 0.40)
		var style_h := roundi(header_h * 0.28)
		var level_h := header_h - name_h - style_h
		var name_box := Rect2i(info.position.x, info.position.y, info.size.x, name_h)
		var style_box := Rect2i(info.position.x, name_box.end.y, info.size.x, style_h)
		var level_box := Rect2i(info.position.x, style_box.end.y, info.size.x, level_h)
		GameFieldOverview.draw_reference_text(app, target, layout, main_name, name_box, 46, HEADING, HORIZONTAL_ALIGNMENT_CENTER)
		if not sub_name.is_empty():
			var style_pt := maxi(7, roundi(maxi(10, layout.pixels(46)) * 0.72))
			UiSkin.text(target, sub_name, style_box.position.x, style_box.position.y,
					style_box.size.x, style_box.size.y, style_pt, null,
					HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
		_pair_split(app, target, layout, level_box, "历练", str(unit.level), 0.62)
	else:
		GameFieldOverview.draw_reference_text(app, target, layout, caption, FieldMenuLayout.row(info, 0, 3),
				46, HEADING, HORIZONTAL_ALIGNMENT_CENTER)
		if not style.is_empty():
			GameFieldOverview.draw_reference_text(app, target, layout, style, FieldMenuLayout.row(info, 1, 3),
					40, null, HORIZONTAL_ALIGNMENT_CENTER)
		_pair(app, target, layout, FieldMenuLayout.row(info, 2, 3), "历练", str(unit.level))
	var details := inner.grow_individual(0, -header_h - layout.pixels_y(12), 0, 0)
	var troops := "%d/%d" % [0 if fallen else unit.soldiers, unit.max_soldiers]
	var family := WeaponRules.officer_label(unit.id, unit.weapon)
	var terrain: int = profile.terrain if profile != null else 0
	var terrain_name: String = {2: "平", 4: "山", 6: "林", 8: "水"}.get(terrain, "--")
	var formation: int = app.battle.formation(1) if enemy else app.state.map_formation_id
	var odds := BattleRules.critical_odds(unit, formation)
	var chance := ("%.2f" % (100.0 * odds.x / odds.y)).trim_suffix(".00") + "%"
	if compact:
		_pair_split(app, target, layout, FieldMenuLayout.row(details, 0, 3), "兵力", troops, 0.32)
		var mid_row := FieldMenuLayout.row(details, 1, 3)
		var mid_gap := layout.pixels(22)
		var half_w := (mid_row.size.x - mid_gap) >> 1
		var weapon_box := Rect2i(mid_row.position.x, mid_row.position.y, half_w, mid_row.size.y)
		var terrain_box := Rect2i(weapon_box.end.x + mid_gap, mid_row.position.y, mid_row.size.x - half_w - mid_gap, mid_row.size.y)
		_pair_split(app, target, layout, weapon_box, "武器", family, 0.60)
		_pair_split(app, target, layout, terrain_box, "地形", terrain_name, 0.60)
		_pair_split(app, target, layout, FieldMenuLayout.row(details, 2, 3), "会心", chance, 0.40)
		return
	_pair(app, target, layout, FieldMenuLayout.row(details, 0, 3), "兵力", troops)
	_pair(app, target, layout, FieldMenuLayout.row(details, 1, 3), "武器类型", family)
	var line := FieldMenuLayout.row(details, 2, 3)
	var map := line
	map.size.x = layout.pixels(145)
	_pair(app, target, layout, map, "地形", terrain_name)
	_pair(app, target, layout, line.grow_individual(-layout.pixels(196), 0, 0, 0), "会心", chance)


static func _draw_stats(app, target, layout: FieldMenuLayout, bounds: Rect2i, unit, enemy: bool) -> void:
	UiSkin.frame(target, bounds)
	var strategy: int = app.battle.enemy_points(app.battle.enemies.find(unit)) if enemy \
		else BattleLoadout.restored_strategy_points(unit.intelligence, app.state.maximum_sp)
	var unlimited: bool = enemy and app.battle.unlimited_enemy_sp
	var values := [unit.strength, unit.intelligence, unit.agility, unit.attack, unit.defense, strategy]
	var inner := bounds.grow(-layout.pixels(22))
	for i in values.size():
		var line := FieldMenuLayout.row(inner, i, values.size())
		var value := "无限" if unlimited and i == values.size() - 1 else str(values[i])
		_pair_split(app, target, layout, line, STAT_LABELS[i], value, 0.48)


static func _draw_gear(app, target, layout: FieldMenuLayout, bounds: Rect2i, unit) -> void:
	UiSkin.frame(target, bounds)
	var compact := true
	var inner := bounds.grow(-layout.pixels(22 if compact else 30))
	GameFieldOverview.draw_reference_text(app, target, layout, "当前装备", FieldMenuLayout.row(inner, 0, 6),
			42, HEADING, HORIZONTAL_ALIGNMENT_CENTER)
	for i in OfficerInventory.SLOTS.size():
		var item_id: int = unit.get(OfficerInventory.SLOTS[i])
		var piece = app.database.item(item_id) if item_id > 0 else null
		var line := FieldMenuLayout.row(inner, i + 1, 6)
		if compact:
			var slot_w := layout.pixels(150)
			var gap1 := layout.pixels(14)
			var effect_w := layout.pixels(174)
			var gap2 := layout.pixels(10)
			var slot_box := Rect2i(line.position.x, line.position.y, slot_w, line.size.y)
			var name_x := slot_box.end.x + gap1
			var effect_x := line.end.x - effect_w
			var name_box := Rect2i(name_x, line.position.y, maxi(1, effect_x - gap2 - name_x), line.size.y)
			var effect_box := Rect2i(effect_x, line.position.y, effect_w, line.size.y)
			GameFieldOverview.draw_reference_text(app, target, layout, FieldEquipmentView.SLOT_LABELS[i], slot_box, 39, UiSkin.muted)
			GameFieldOverview.draw_reference_text(app, target, layout, piece.name if piece != null else "无", name_box, 40)
			var power := _compact_gear_power(piece)
			if power.begins_with("攻 ") or power.begins_with("防 "):
				var tag_w := layout.pixels(74)
				var tag_box := Rect2i(effect_box.position.x, effect_box.position.y, tag_w, effect_box.size.y)
				var num_box := Rect2i(tag_box.end.x, effect_box.position.y, maxi(1, effect_box.end.x - tag_box.end.x), effect_box.size.y)
				GameFieldOverview.draw_reference_text(app, target, layout, power.left(1), tag_box, 39, UiSkin.muted)
				GameFieldOverview.draw_reference_text(app, target, layout, power.substr(2), num_box, 39, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
			else:
				GameFieldOverview.draw_reference_text(app, target, layout, power, effect_box,
						39, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)
			continue
		GameFieldOverview.draw_reference_text(app, target, layout, FieldEquipmentView.SLOT_LABELS[i], line, 38, UiSkin.muted)
		var name_box := line.grow_individual(-layout.pixels(110), 0, -layout.pixels(193), 0)
		GameFieldOverview.draw_reference_text(app, target, layout, piece.name if piece != null else "无", name_box, 40)
		var effect := line.grow_individual(-layout.pixels(318), 0, 0, 0)
		GameFieldOverview.draw_reference_text(app, target, layout, ItemDetails.gear_power(piece), effect,
				36, UiSkin.muted, HORIZONTAL_ALIGNMENT_RIGHT)


static func _draw_lessons(app, target, layout: FieldMenuLayout, bounds: Rect2i,
		title: String, names: Array[String], columns: int) -> void:
	UiSkin.frame(target, bounds)
	var compact := true
	var pad := layout.pixels(22 if compact else 24)
	var inner := bounds.grow(-pad)
	var heading := inner
	heading.size.y = layout.pixels_y(68) if compact else layout.pixels(58)
	GameFieldOverview.draw_reference_text(app, target, layout, title, heading, 42, HEADING, HORIZONTAL_ALIGNMENT_CENTER)
	var grid := inner.grow_individual(0, -heading.size.y, 0, 0)
	if names.is_empty():
		GameFieldOverview.draw_reference_text(app, target, layout, "暂未习得", grid, 39 if compact else 38, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
		return
	# 单行时整组居中，多行时共用固定列距。
	var rows := maxi(LESSON_ROWS, ceili(float(names.size()) / columns))
	if names.size() <= columns:
		grid = FieldMenuLayout.row(grid, 0, 1, layout.pixels_y(76) if compact else layout.pixels(LESSON_ROW))
		var width := mini(grid.size.x, layout.pixels(220) * names.size())
		grid.position.x += (grid.size.x - width) >> 1
		grid.size.x = width
		columns = names.size()
		rows = 1
	var step := float(grid.size.x) / columns
	for i in names.size():
		var cell := FieldMenuLayout.row(grid, floori(float(i) / columns), rows)
		cell.position.x += roundi(i % columns * step)
		cell.size.x = floori(step)
		GameFieldOverview.draw_reference_text(app, target, layout, names[i], cell, 40, null, HORIZONTAL_ALIGNMENT_CENTER)
