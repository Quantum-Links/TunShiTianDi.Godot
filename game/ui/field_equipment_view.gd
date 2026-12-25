class_name FieldEquipmentView
extends RefCounted
## 一次打开装备菜单对应一份快照。光标移动时只试穿选中的一件，不改动队伍或背包。

const ATTRIBUTES := ["兵力", "武力", "智力", "速度", "攻击", "防御", "会心"]
const CRITICAL := 6
const STAT_GROUPS := [[0, 3], [1, 2], [4, 5]]
const GAIN := "↗"
const LOSS := "↘"
const SLOT_LABELS := ["武器", "护甲", "头盔", "盾牌", "饰品"]
const EQUIP_BEST := -2
const REMOVE_ALL := -3
const BULK_LABELS := {EQUIP_BEST: "最强装备", REMOVE_ALL: "全部卸下"}
const PAGE_SIZE := 6

var current: Array[int]
var projected: Array[int]
var description: String
var blocked := false
var _selection := -4
var _current_only := false
var _wide_troops: bool


func _init(app, owner) -> void:
	current = attributes(app, owner)
	# 按能试穿的最大兵力预留宽度，移动光标时三列不跳动。
	_wide_troops = BattleLoadout.troop_limit(owner.base_soldiers, OfficerLoot.TIGER_TALLY) >= 100_000


## 兵力比较上限，会心比较命中后的实际概率。概率使用万分数，避免差值取整丢失。
static func attributes(app, member) -> Array[int]:
	var unit = BattleLoadout.from_party(app.database, app.state, member)
	var odds := BattleRules.critical_odds(unit, app.state.map_formation_id)
	return [unit.max_soldiers, unit.strength, unit.intelligence, unit.agility, unit.attack,
			unit.defense, roundi(10000.0 * odds.x / odds.y)]


func preview(app, owner, index: int, current_only: bool = false) -> void:
	if _selection == index and _current_only == current_only:
		return
	_selection = index
	_current_only = current_only
	var id: int = owner.entry_id(index)
	var item = app.database.item(id) if id != 0 else null
	description = ItemDetails.equipment_description(item)
	projected = []
	blocked = false
	var bulk := BULK_LABELS.has(index)
	if not bulk and (current_only or item == null):
		return
	var worn: bool = owner.worn_entry(index)
	if not bulk and not worn and not owner.can_equip(id):
		blocked = true
		return
	var sample := GameState.PartyMember.new()
	sample.id = owner.id
	sample.physical_slot = owner.physical_slot
	sample.base_soldiers = owner.base_soldiers
	sample.copy_from(owner)
	sample.soldiers = owner.soldiers
	# 只改样本上的穿戴，不复制或取出大背包里的实物。
	if bulk:
		var best := index == EQUIP_BEST
		description = "选用最强武器和防具，保留饰品" if best else "卸下武器、防具和饰品"
		var gear: Array = owner.best_loadout(app.database) if best else []
		for i in OfficerInventory.SLOTS.size():
			sample.set(OfficerInventory.SLOTS[i], gear[i] if best else 0)
	else:
		var group := FieldInventoryRules.equipment_group(id)
		sample.set(OfficerInventory.SLOTS[group], 0 if worn else id)
	projected = attributes(app, sample)


static func _value(stat: int, value: int) -> String:
	if stat == CRITICAL:
		return ("%.2f" % (value / 100.0)).trim_suffix(".00") + "%"
	return str(value)


func draw(app, target, painter: RomArt, layout: FieldMenuLayout, owner, index: int,
		panel: MenuPanel, opened_slot: int = -1) -> void:
	preview(app, owner, index, opened_slot < 0)
	var inscription := description.get_slice("\n", 1) if "\n" in description else ""
	if not inscription.is_empty():
		var extra := maxi(7, layout.pixels(40))
		layout.gear_stats.size.y -= extra
		layout.inventory_details = layout.inventory_details.grow_individual(0, extra, 0, 0)
	UiSkin.frame(target, layout.gear_officer)
	_draw_officer(app, target, painter, layout, owner)
	_draw_gear_list(app, target, layout, owner, index, panel, opened_slot)
	_draw_table(app, target, layout)
	UiSkin.frame(target, layout.inventory_details)
	var line := layout.inventory_caption()
	var caption := description.get_slice("\n", 0)
	if not inscription.is_empty():
		var body := line.grow_individual(0, -2, 0, -2)
		line = FieldMenuLayout.row(body, 0, 2)
		GameFieldOverview.draw_reference_text(app, target, layout, inscription,
				FieldMenuLayout.row(body, 1, 2), 37, UiSkin.muted)
	if blocked:
		GameFieldOverview.draw_reference_text(app, target, layout, "无法装备", line, 38,
				ItemDetails.change_color(-1), HORIZONTAL_ALIGNMENT_RIGHT)
		var reserve := maxi(36, layout.pixels(196))
		if GameDisplay.touch_enabled and GameplaySettings.pixel_font():
			reserve = maxi(reserve, ceili(PixelUiFont.full_width(layout.pixels(38)) * 4) + 4)
		line.size.x -= reserve
		if line.size.x < 160:
			caption = ItemDetails.equipment_description(app.database.item(owner.entry_id(index)), true).get_slice("\n", 0)
	elif not projected.is_empty() and current[CRITICAL] != projected[CRITICAL]:
		# 只在几率改变时借用说明右端，六项常规属性始终留在原位。
		var odds := line
		odds.size.x = maxi(76, layout.pixels(407))
		odds.position.x = line.end.x - odds.size.x
		line.end.x = odds.position.x - layout.pixels(30)
		_draw_stat(app, target, layout, odds, CRITICAL)
		if not BULK_LABELS.has(index) and PixelUiFont.SMALL.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x > line.size.x:
			var item = app.database.item(owner.entry_id(index))
			if not inscription.is_empty():
				caption = ItemDetails.equipment_description(item, true).get_slice("\n", 0)
			else:
				var effect := "会心+80个百分点" if item.id == OfficerLoot.BENHU_TALLY else ItemDetails.gear_power(item)
				caption = item.name + "　" + effect
	GameFieldOverview.draw_reference_text(app, target, layout, caption, line, 39)


static func _draw_officer(app, target, painter: RomArt, layout: FieldMenuLayout, owner) -> void:
	var face := layout.gear_face
	UiSkin.scaled_portrait(target, painter, owner.id, face, true)
	var pad := face.position.x - layout.gear_officer.position.x
	var right := layout.gear_list.position.x
	var name := GameMenus.menu_member_name(app, owner)
	var family := WeaponRules.officer_label(owner.id, owner.weapon) + "类"
	var troops := "%d/%d" % [owner.soldiers, owner.maximum_soldiers]
	var gap := layout.pixels(14)
	var info := Rect2i(face.end.x + gap, face.position.y, maxi(1, right - face.end.x - gap - pad), face.size.y)
	var profile = NostalgicOfficer.get_entry(owner.id)
	var style: String = profile.style_name if profile != null else ""
	var rows := 1 if style.is_empty() else 2
	GameFieldOverview.draw_reference_text(app, target, layout, name, FieldMenuLayout.row(info, 0, rows), 44)
	if not style.is_empty():
		draw_style_caption(target, layout, FieldMenuLayout.row(info, 1, rows), style)
	var below := Rect2i(face.position.x, face.end.y + layout.pixels_y(16),
			maxi(1, right - face.position.x - pad), maxi(1, layout.gear_officer.end.y - face.end.y - layout.pixels_y(16) - pad))
	_draw_profile_pair_4_3(app, target, layout, FieldMenuLayout.row(below, 0, 2), "擅长", family, 0.44)
	_draw_profile_pair_4_3(app, target, layout, FieldMenuLayout.row(below, 1, 2), "兵力", troops, 0.36)


## 4:3 CRT 上「字」取主名约 50%、「表字」取约 72%，层次分明且不糊字。
static func draw_style_caption(target, layout: FieldMenuLayout, line: Rect2i, style: String) -> void:
	var base := maxi(10, layout.pixels(44))
	var tag_size := maxi(5, roundi(base * 0.50))
	var style_size := maxi(7, roundi(base * 0.72))
	var tag_w := ceili(float(tag_size) * GameplaySettings.font_scale()) + 3
	tag_w = mini(tag_w, maxi(1, line.size.x / 3))
	UiSkin.text(target, "字", line.position.x, line.position.y, tag_w, line.size.y,
			tag_size, UiSkin.muted, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	UiSkin.text(target, style, line.position.x + tag_w, line.position.y,
			maxi(1, line.size.x - tag_w), line.size.y,
			style_size, null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)


static func _draw_profile_pair_4_3(app, target, layout: FieldMenuLayout, line: Rect2i,
		key: String, value: String, label_ratio: float) -> void:
	var gap := layout.pixels(10)
	var left_w := maxi(1, roundi(float(line.size.x - gap) * label_ratio))
	var left_box := Rect2i(line.position.x, line.position.y, left_w, line.size.y)
	var right_box := Rect2i(left_box.end.x + gap, line.position.y, maxi(1, line.end.x - left_box.end.x - gap), line.size.y)
	GameFieldOverview.draw_reference_text(app, target, layout, key, left_box, 40, UiSkin.muted)
	GameFieldOverview.draw_reference_text(app, target, layout, value, right_box, 40, null, HORIZONTAL_ALIGNMENT_RIGHT)


static func _draw_profile_line(app, target, layout: FieldMenuLayout, line: Rect2i, key: String, value: String) -> void:
	GameFieldOverview.draw_reference_text(app, target, layout, key, line, 38, UiSkin.muted)
	GameFieldOverview.draw_reference_text(app, target, layout, value, line, 39, null, HORIZONTAL_ALIGNMENT_RIGHT)


## 六位兵力的前后两组数字比其他列共多六位，缩短箭头两侧的空隙来补足宽度。
func _draw_table(app, target, layout: FieldMenuLayout) -> void:
	UiSkin.frame(target, layout.gear_stats)
	var inner := layout.gear_stats.grow(-layout.pixels(24))
	var content := layout.inventory_text_area(inner)
	var pad := clampi(floori((inner.size.x - 166) / 10.0), 1, layout.pixels(44))
	# 三列各有两侧间距，优先从这六处匀出左端所需的宽度，保留数字的字号。
	pad = maxi(1, pad - ceili((inner.size.x - content.size.x) / 6.0))
	if _wide_troops:
		pad = mini(pad, layout.pixels(28))
	var side := floori((content.size.x - (30 if _wide_troops else 16)) / 3.0)
	var left := content.position.x
	for col in STAT_GROUPS.size():
		var group: Array = STAT_GROUPS[col]
		var right := content.end.x - (2 - col) * side
		if col > 0 and pad >= 3:
			target.fill(left, content.position.y + 2, 1, content.size.y - 4, Color8(87, 86, 89))
		var column := Rect2i(left + pad, content.position.y, right - left - pad * 2, content.size.y)
		for i in group.size():
			var row := FieldMenuLayout.row(column, i, group.size(), layout.pixels(82))
			_draw_stat(app, target, layout, row, group[i])
		left = right


func _draw_stat(app, target, layout: FieldMenuLayout, row: Rect2i, stat: int) -> void:
	var compact := true
	var label_width := mini(roundi(row.size.x * 0.44), maxi(24, layout.pixels(140))) if compact else maxi(18, layout.pixels(94))
	var label := row
	if compact or GameDisplay.touch_enabled:
		label.size.x = maxi(1, label_width - 2)
	GameFieldOverview.draw_reference_text(app, target, layout, ATTRIBUTES[stat], label, 39 if compact else 38, UiSkin.muted)
	var values := row.grow_individual(-label_width, 0, 0, 0)
	if projected.is_empty():
		GameFieldOverview.draw_reference_text(app, target, layout, _value(stat, current[stat]),
				values, 39, null, HORIZONTAL_ALIGNMENT_RIGHT)
		return
	var center := values.get_center().x
	var gap := maxi(8, layout.pixels(40 if _wide_troops and stat != CRITICAL else 60))
	var before := values
	before.end.x = center - (gap >> 1)
	GameFieldOverview.draw_reference_text(app, target, layout, _value(stat, current[stat]),
			before, 39, null, HORIZONTAL_ALIGNMENT_RIGHT)
	var delta := projected[stat] - current[stat]
	var color := ItemDetails.change_color(delta)
	var arrow := Rect2i(before.end.x, row.position.y, gap, row.size.y)
	if delta != 0:
		GameFieldOverview.draw_reference_text(app, target, layout, GAIN if delta > 0 else LOSS,
				arrow, 39, color, HORIZONTAL_ALIGNMENT_CENTER)
	var after := values.grow_individual(values.position.x - arrow.end.x, 0, 0, 0)
	GameFieldOverview.draw_reference_text(app, target, layout, _value(stat, projected[stat]), after, 39, color)


## 换装沿用部位列表的区域，武将、整套操作、属性和说明均保持原位。
static func _draw_gear_list(app, target, layout: FieldMenuLayout, owner, index: int,
		panel: MenuPanel, opened_slot: int) -> void:
	var content := layout.gear_list.grow(-layout.pixels(20))
	target.fill(content.position.x, content.position.y, 1, content.size.y, Color8(87, 86, 89))
	var pad := layout.pixels(20)
	content = content.grow_individual(-pad, 0, -pad, 0)
	var header := FieldMenuLayout.row(content, 0, SLOT_LABELS.size() + 1)
	_draw_bulk_actions(app, target, layout, header, index, opened_slot < 0)
	var body := content.grow_individual(0, -header.size.y, 0, 0)
	if opened_slot < 0:
		for group in SLOT_LABELS.size():
			var row := FieldMenuLayout.row(body, group, SLOT_LABELS.size())
			_draw_slot(app, target, layout, owner, row, group, index == OfficerInventory.WORN + group)
		return

	var slot_row := FieldMenuLayout.row(body, 0, SLOT_LABELS.size())
	_draw_slot(app, target, layout, owner, slot_row, opened_slot, false)
	var choices := body.grow_individual(0, -slot_row.size.y, 0, 0)
	if panel.entries.is_empty():
		GameFieldOverview.draw_reference_text(app, target, layout, "暂无可用装备",
				choices, 36, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
		return
	var count := panel.entries.size()
	var first := panel.selection - panel.selection % PAGE_SIZE
	var pages := ceili(float(count) / PAGE_SIZE)
	var rows := clampi(count, SLOT_LABELS.size() - 1, PAGE_SIZE) + int(pages > 1)
	for i in range(first, mini(first + PAGE_SIZE, count)):
		var row := FieldMenuLayout.row(choices, i - first, rows)
		if panel.show_cursor and i == panel.selection:
			GameFieldOverview.draw_field_cursor(app, target, layout, row.position.x, row.get_center().y)
		row = row.grow_individual(-layout.pixels(32), 0, 0, 0)
		GameFieldOverview.draw_reference_text(app, target, layout, panel.entries[i].menu_label, row, 39)
	if pages > 1:
		var page := floori(float(first) / PAGE_SIZE) + 1
		GameFieldOverview.draw_reference_text(app, target, layout, "%d/%d" % [page, pages],
				FieldMenuLayout.row(choices, rows - 1, rows), 33, UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)


static func _draw_slot(app, target, layout: FieldMenuLayout, owner, row: Rect2i, group: int, focused: bool) -> void:
	if focused:
		GameFieldOverview.draw_field_cursor(app, target, layout, row.position.x, row.get_center().y)
	var id: int = owner.get(OfficerInventory.SLOTS[group])
	var item = app.database.item(id) if id != 0 else null
	row = row.grow_individual(-layout.pixels(28), 0, -layout.pixels(8), 0)
	var slot_w := layout.pixels(154)
	var gap := layout.pixels(18)
	var slot_box := Rect2i(row.position.x, row.position.y, slot_w, row.size.y)
	var name_box := Rect2i(slot_box.end.x + gap, row.position.y, maxi(1, row.end.x - slot_box.end.x - gap), row.size.y)
	GameFieldOverview.draw_reference_text(app, target, layout, SLOT_LABELS[group], slot_box, 39, UiSkin.muted)
	GameFieldOverview.draw_reference_text(app, target, layout, item.name if item != null else "无", name_box, 39)


static func _draw_bulk_actions(app, target, layout: FieldMenuLayout, row: Rect2i, selected: int, home: bool) -> void:
	var line := Color8(87, 86, 89)
	var center := row.get_center().x
	var inset := row.size.y >> 2
	target.fill(row.position.x, row.end.y - 1, row.size.x, 1, line)
	target.fill(center, row.position.y + inset, 1, row.size.y - 2 * inset, line)
	for action in BULK_LABELS:
		var option := row
		if action == EQUIP_BEST:
			option.end.x = center
		else:
			option.position.x = center
			option.end.x = row.end.x
		var pad := layout.pixels(24)
		if home and selected == action:
			GameFieldOverview.draw_field_cursor(app, target, layout, option.position.x + layout.pixels(6), option.get_center().y)
		GameFieldOverview.draw_reference_text(app, target, layout, BULK_LABELS[action],
				option.grow_individual(-pad, 0, -pad, 0), 39,
				null if home else UiSkin.muted, HORIZONTAL_ALIGNMENT_CENTER)
