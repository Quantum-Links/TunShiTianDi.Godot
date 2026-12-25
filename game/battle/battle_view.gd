class_name BattleView
extends RefCounted
## 根据战斗阶段更新阵位、动作、兵力和指令面板。

const ARMY_READOUT_LAYER: String = "Battle Readout"

static var black: Color = Color8(0, 0, 0, 255)
static var white: Color = Color8(248, 248, 248, 255)
static var text_tint: Color = Color8(255, 255, 255, 255)
static var hit_tint: Color = Color8(255, 147, 147, 255)
const BATTLE_SOLDIER_BAR_WIDTH: int = 48
const BATTLE_ACTOR_HEIGHT: int = 16
const BATTLE_ACTOR_OFFSET_Y: int = 1
const ARMY_NAME_SIZE := 12
const TARGET_GAP := 3
# 全景战场共用固定五排。人数不足时空出末排，其他阵位不动。
const ARMY_TOP := 35
const ARMY_BAR_HEIGHT := 9
const ARMY_BAR_OFFSET := BATTLE_ACTOR_OFFSET_Y + 14
const ARMY_ROW_HEIGHT := ARMY_BAR_OFFSET - BATTLE_ACTOR_OFFSET_Y + ARMY_BAR_HEIGHT
const ARMY_ROW_SPACING := 25
const MAX_ARMY_SPREAD: int = 23
# 指令框和头像固定在底部，阵位按其上方的可用场地排列。
const DOCK_MARGIN := 4
const DOCK_HEIGHT := 56
const DOCK_TOP := GameDisplay.LOGICAL_HEIGHT - DOCK_HEIGHT - DOCK_MARGIN
const DOCK_ROW_HEIGHT := 17
const TACTIC_HINT_HEIGHT := 18
const TACTIC_HINT_TOP := DOCK_TOP - TACTIC_HINT_HEIGHT - 3
const DOCK_MAX_WIDTH: int = 212
const PORTRAIT_CARD_SIZE: int = 68
const SUMMARY_WIDTH: int = 76
const DOCK_TEXT_SIZE: int = 11
const FIRST_COMMANDS: Array[String] = ["攻击", "总攻", "谋略", "撤退", "防御", "部将", "宝物"]
const UNIT_COMMANDS: Array[String] = ["攻击", "谋略", "防御", "宝物", "部将"]
# The reference uses six overall commands for the first officer.
const FIRST_COMMAND_DISPLAY_ORDER: Array[int] = [0, 1, 2, 5, 6, 3]
const UNIT_COMMAND_DISPLAY_ORDER: Array[int] = [0, 4, 1, 3, 2, -1]
# Source gate confirmation closes the prompt, walks the former
# commander back, then walks the next commander out in order.
const GATE_PROMPT_CLOSE_FRAMES: int = 12
const GATE_NEXT_ADVANCE_FRAME: int = 29
const QUESTION_SCALE: float = 240.0 / 1080.0

static func gate_handoff_frames(has_next_actor: bool) -> int:
	return 38 if has_next_actor else 21


# Original hand sprite, monochrome plane reconstructed from tile 0..3
# in attack_00_target.ppu.bin. Original OAM is horizontal-flipped.
const HAND_ROWS: Array[int] = [0, 0, 0x0fbf, 0x9fce, 0xffe0, 0xfc30, 0xfd80, 0xf800, 0xb1e0,
	0xbc00, 0x9980, 0x0400, 0, 0, 0, 0]
const GATE_HAND_ROWS: Array[int] = [0, 0, 0xfdf0, 0x73f9, 0x07ff, 0x0c3f, 0x03bf, 0x001f, 0x078d,
	0x003d, 0x03b9, 0, 0, 0, 0, 0]

class SharedGraphics extends RefCounted:
	var hand_pattern: Array = []  # Array[int]
	var palette_rgb: Array = []  # Array[int]

	static func from_dict(d: Dictionary) -> SharedGraphics:
		var g := SharedGraphics.new()
		var hp = d.get("handPattern", [])
		if hp is Array:
			for v in hp:
				g.hand_pattern.append(int(v))
		var pr = d.get("paletteRgb", [])
		if pr is Array:
			for v in pr:
				g.palette_rgb.append(int(v))
		return g


var art: RomArt = null
var database: RomDatabase = null
var shared = null
var indexed_hand_rows = null


func _init(database_: RomDatabase, art_: RomArt) -> void:
	if database_ == null:
		push_error("ArgumentNullException: database")
	if art_ == null:
		push_error("ArgumentNullException: art")
	database = database_
	art = art_
	var text := FileAccess.get_file_as_string("res://assets/resources/Rom/Battle/shared_graphics.json")
	if text != "":
		var parsed = JSON.parse_string(text)
		if parsed is Dictionary:
			shared = SharedGraphics.from_dict(parsed)
	if shared != null and shared.hand_pattern.size() >= 64:
		var rows: Array[int] = []
		rows.resize(16)
		for row in 16:
			for col in 16:
				if hand_pixel_index(shared.hand_pattern, col, row) != 0:
					rows[row] |= 1 << (15 - col)
		indexed_hand_rows = rows


func draw(screen, battle, state) -> void:
	if state == null:
		state = BattleViewState.new()
	screen.clear(black)
	if state.phase == BattlePhase.STATISTICS:
		var units = battle.allies if state.stats_side == 0 else battle.enemies
		if state.stats_index >= 0 and state.stats_index < units.size():
			draw_battle_statistics(screen, units[state.stats_index], state.stats_side != 0)
			var formation: int = state.allied_formation if state.stats_side == 0 else state.enemy_formation
			var opposing: int = state.enemy_formation if state.stats_side == 0 else state.allied_formation
			var gate: int = state.allied_formation_gate if state.stats_side == 0 else state.enemy_formation_gate
			draw_formation_statistics(screen, formation, opposing, units[state.stats_index], state.stats_index,
				battle.formation_flat_terrain, gate)
		return
	BattleBackdrop.draw(screen, state.backdrop)
	var has_backdrop: bool = state.backdrop != BattleBackdrop.BackdropTerrain.NONE
	var layout := get_army_layout(state.backdrop)
	@warning_ignore("integer_division")
	var base_spread: int = MAX_ARMY_SPREAD if not has_backdrop else mini(MAX_ARMY_SPREAD, screen.center_offset_x * 2 / 3)
	var zoom := GameplaySettings.battle_zoom_factor() if has_backdrop else 1.0
	layout.spread = maxi(6, roundi(float(base_spread) - maxf(0.0, zoom - 1.0) * 26.0))
	var physical_playback: bool = state.phase == BattlePhase.ACTION and state.action != null \
		and state.action.kind == BattleTypes.BattleActionKind.ATTACK
	if not state.hide_army:
		var gauge_peak := BattleGauge.army_peak(battle.allies)
		draw_army(screen, battle.allies, 0, state.allied_soldiers, state, layout, gauge_peak)
		if not state.suppress_enemy_column:
			draw_army(screen, battle.enemies, 1, state.enemy_soldiers, state, layout, gauge_peak)
		if not physical_playback:
			draw_action_effect(screen, battle, state, layout)
	elif state.retained_portrait_id >= 0:
		draw_battle_portrait(screen, state.retained_portrait_id, state.retained_portrait_side)
	if state.phase == BattlePhase.FIRST_COMMAND or state.phase == BattlePhase.COMMAND:
		draw_commands(screen, battle, state.actor_index, state.selection, state.phase == BattlePhase.FIRST_COMMAND)
	elif state.phase == BattlePhase.FORMATION_GATE or (
			state.phase == BattlePhase.FORMATION_GATE_HANDOFF and state.gate_handoff_frame < GATE_PROMPT_CLOSE_FRAMES):
		if state.gate_prompt_frame >= 7:
			draw_message_with_source_prompt(screen, state.message, state.speaker_id, state.revealed_characters,
				0, false, false, 0, true, state.gate_prompt_tiles)
		else:
			draw_battle_portrait(screen, state.speaker_id, 0)
		if state.phase == BattlePhase.FORMATION_GATE and state.gate_cursor_ready:
			draw_target_cursor(screen, true, state.selected_target, state, layout)
	elif state.phase == BattlePhase.ENEMY_TARGET or state.phase == BattlePhase.ALLY_TARGET:
		if state.choices != null:
			draw_choice_menu(screen, battle, state)
		elif state.retain_command_menu:
			draw_commands(screen, battle, state.actor_index, state.selection, state.first_command_menu)
		var allied: bool = state.phase == BattlePhase.ALLY_TARGET
		if state.all_targets_selected:
			var cursor_units = battle.allies if allied else battle.enemies
			for index in cursor_units.size():
				if cursor_units[index].is_alive:
					draw_target_cursor(screen, allied, index, state, layout)
		else:
			draw_target_cursor(screen, allied, state.selected_target, state, layout)
	elif state.phase == BattlePhase.CHOICE_LIST:
		draw_choice_menu(screen, battle, state)
	elif state.phase == BattlePhase.MESSAGE:
		draw_message_with_source_prompt(screen, state.message, state.speaker_id, state.revealed_characters,
			state.message_side, state.source_aftermath_window, state.source_held_confirmation, state.source_confirmation_ticks,
			state.formation_lead_frame >= 0, -1, state.post_victory_summary, tactic_message_offset(state, layout))
	elif state.phase == BattlePhase.ACTION and not state.total_attack and str_null(state.message) != "":
		draw_message_with_source_prompt(screen, state.message, state.speaker_id, state.revealed_characters,
			state.message_side, state.source_aftermath_window, state.source_held_confirmation, state.source_confirmation_ticks,
			state.formation_lead_frame >= 0, -1, false, tactic_message_offset(state, layout))
	elif (state.phase == BattlePhase.OUTCOME_ANIMATION or state.phase == BattlePhase.FIELD) \
			and state.outcome_animation != BattleOutcomeRules.BattleOutcomeAnimation.NONE \
			and str_null(state.message) != "":
		draw_message_with_source_prompt(screen, state.message, state.speaker_id, state.revealed_characters,
			state.message_side, state.source_aftermath_window, state.source_held_confirmation, state.source_confirmation_ticks,
			false, -1, state.post_victory_summary)
	if state.post_victory_summary:
		draw_post_victory_summary(screen, state)
	if state.retain_capture_menu:
		draw_retained_capture_menu(screen, state)
	# The source weapon OAM has priority over the background, including dialogue.
	if physical_playback and not state.hide_army:
		draw_action_effect(screen, battle, state, layout)
	if not state.hide_army and not state.hit_numbers.is_empty():
		_draw_hit_numbers(screen, state, layout)


static func str_null(s) -> String:
	return "" if s == null else String(s)


func draw_post_victory_summary(screen, state) -> void:
	var message := battle_message_bounds(screen, true)
	var bounds := Rect2i(summary_left(screen), message.position.y, SUMMARY_WIDTH, message.size.y)
	# 结算与对话框上下对齐，历练小框跨在资源框上沿。
	var badge := Rect2i(bounds.position.x + 11, bounds.position.y, SUMMARY_WIDTH - 22, 16)
	var layout := FieldMenuLayout.new(screen)
	layout.scale = float(DOCK_TEXT_SIZE) / 39.0
	GameFieldOverview.draw_resource_summary(screen, layout, bounds.grow_individual(0, -8, 0, 0),
			badge, state.summary_level, state.summary_experience, state.summary_gold, state.summary_food)


static func summary_left(screen) -> int:
	return maxi(-49, 4 - screen.center_offset_x)


func draw_retained_capture_menu(screen, state) -> void:
	var record = database.reference_menu(0x21)
	if record == null:
		push_error("InvalidOperationException: Missing source capture menu21.")  # [B7]
		return
	var rows: Array = []
	for line in String(record.text).replace("\r", "").split("\n"):
		if line.length() != 0:
			rows.append(line)
	if rows.size() != 2:
		push_error("InvalidOperationException: Unexpected source capture menu rows.")  # [B7]
		return
	var portrait := battle_portrait_bounds(screen, 1)
	var height: int = roundi(200.0 * QUESTION_SCALE)
	var bounds := Rect2i(portrait.position.x, portrait.position.y - height - 4, portrait.size.x, height)
	UiSkin.confirmation(screen, bounds, QUESTION_SCALE, rows[0], rows[1], state.capture_menu_selection)


static func draw_source_aftermath_frame(screen, x: int, y: int, width: int, height: int,
	padding: int = 0) -> void:  # [B6] 4 参 public 委托合并入 5 参 internal（padding 缺省 0）
	RpgPanelStyle.frame(screen, x, y, width, height, padding)


static func draw_surrender_menu(screen, art_: RomArt, rows, x: int, y: int, width: int,
	selection: int) -> void:  # 桩冻结 7 参面；art_ 形参位保留（源即不用，game_bohai callv 契约）
	UiSkin.frame(screen, Rect2i(x, y, width, rows.size() * 16 + 14))
	for row in rows.size():
		UiSkin.choice_row(screen, rows[row], Rect2i(x + 2, y + 7 + row * 16, width - 4, 16),
			DOCK_TEXT_SIZE, selection == row)


static func draw_row_cursor(screen, x: int, y: int, height: int) -> void:
	UiSkin.cursor(screen, x, y + roundi(float(height - UiSkin.MENU_CURSOR_HEIGHT) * 0.5))


# SourceUi selected-ROM BG tile7A:00,20,30,38,38,30,20,00;
# the second plane is zero and palette01 is F8F8F8.
static func draw_surrender_cursor(screen, x: int, y: int) -> void:
	for row in range(1, 7):
		screen.fill(x + 2, y + row, row if row <= 3 else 7 - row, 1, white)


func draw_army(screen, units, side: int, counts, state, layout: ArmyLayout, gauge_peak: int) -> void:
	var gauge_tier := BattleGauge.tier(gauge_peak)
	var playing_action: bool = state.phase == BattlePhase.ACTION
	var ending_attack: bool = state.hold_attack_position or state.attack_return_frame >= 0
	var action = action_if(playing_action or ending_attack, state.action)
	var progress: float = clampf(state.action_progress, 0.0, 1.0)
	var action_frame: int = int(progress * 24)
	var physical_attack: bool = action != null and action.kind == BattleTypes.BattleActionKind.ATTACK
	var attack_frame: int = BattleAttackAnimation.frame_at(state.total_attack, progress, state.attack_weapon_frames) if physical_attack else 0
	var hit_age: int = BattleAttackAnimation.hit_age(state.total_attack, attack_frame, state.attack_weapon_frames)
	var recoil: int = BattleAttackAnimation.recoil(hit_age, state.total_attack)
	var weapon_age: int = BattleAttackAnimation.weapon_age(state.total_attack, attack_frame, state.attack_weapon_frames)
	var tactic = database.tactic(action.data_id) if action != null and action.kind == BattleTypes.BattleActionKind.TACTIC else null
	var visual_tactic_hit: bool = BattleTacticEffects.has_damage_visual(tactic)
	var tactic_frames: int = BattleTacticEffects.duration(tactic, action == null or action.failed)
	var tactic_frame: int = BattleTacticEffects.frame_at(progress, tactic_frames)
	var tactic_return: int = tactic_frames - BattleTacticEffects.APPROACH_TICKS
	var group: BattleTacticEffects.GroupCast = state.group_cast if playing_action else null
	var alive = state.allied_alive if side == 0 else state.enemy_alive
	var fallen = state.allied_fallen if side == 0 else state.enemy_fallen
	var column_offset: int = layout.outward(side)
	var enemy: bool = side != 0
	var panorama: bool = state.backdrop != BattleBackdrop.BackdropTerrain.NONE
	var army_layer: String = screen.draw_layer
	# Keep the readout in fixed columns while the actors move into formation or advance.
	var readout_anchor_x: int = FormationPresentationRules.anchor(side, FormationRules.FormationId.SCATTER, 0, false).x \
		+ column_offset
	# 小人缩到整数倍后，把多出的一行留给兵力条。条的下沿和指令框保持不动。
	var larger_gauge: bool = panorama and screen is UiScene and screen.battle_scene.art_factor < 1.0
	var hp_width := UiSkin.BATTLE_HP_WIDTH + (2 if larger_gauge else 0)
	var hp_height := layout.bar_height + int(larger_gauge)
	var zoom_pad: int = 5 if panorama and GameplaySettings.battle_zoom_factor() > 1.0 else 0
	var hp_bar_left: int = readout_anchor_x + zoom_pad if enemy else readout_anchor_x + BATTLE_ACTOR_HEIGHT - hp_width - zoom_pad
	var text_x: int = hp_bar_left + hp_width + 3 if enemy else maxi(hp_bar_left - 51, 4 - screen.center_offset_x)
	var text_end: int = GameDisplay.LOGICAL_WIDTH + screen.center_offset_x - 4 if enemy else hp_bar_left - 3
	var text_width: int = clampi(text_end - text_x, 1, 48)
	var align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT if enemy else HORIZONTAL_ALIGNMENT_RIGHT
	var hidden := FormationPresentationRules.army_hidden(state, side)
	for i in units.size():
		var unit = units[i]
		var visible: bool = (alive[i] if alive != null and i < alive.size() else unit.is_alive)
		var is_fallen: bool = (fallen[i] if fallen != null and i < fallen.size() else not unit.is_alive and not unit.has_fled)
		if not visible and not is_fallen:
			continue
		var y: int = layout.row_y(i)
		var soldiers: int = counts[i] if counts != null and i < counts.size() else unit.soldiers
		var filled := BattleGauge.fill(soldiers, gauge_tier, gauge_peak)
		var ink_index := BattleGauge.ink_index(unit.id, state.backdrop, enemy, gauge_tier)
		var number := str(maxi(0, soldiers))
		screen.draw_layer = ARMY_READOUT_LAYER
		if panorama:
			@warning_ignore("integer_division")
			var name_size: int = clampi(text_width / maxi(1, str_null(unit.name).length()), 1, ARMY_NAME_SIZE)
			# 宋体数字的可见字面约占字号的 77%，点阵字由读数控件按字面精确适配。
			var count_size := mini(roundi(hp_height / 0.72), maxi(1, floori(text_width / (0.58 * number.length()))))
			var name_y := layout.sprite_y(i) - 1
			var bar_y := y + layout.bar_offset - int(larger_gauge)
			if screen is UiScene:
				var slot: BattleUnitView = screen.battle_scene.unit(side, i)
				var start: int = text_x + screen.center_offset_x
				var is_active_actor: bool = not enemy and i == state.actor_index and state.phase in [
					BattlePhase.FIRST_COMMAND, BattlePhase.COMMAND, BattlePhase.ENEMY_TARGET,
					BattlePhase.ALLY_TARGET, BattlePhase.CHOICE_LIST, BattlePhase.FORMATION_GATE]
				var gauge_color := BattleGauge.display_color(unit.id, state.backdrop, enemy, gauge_tier)
				slot.show_strength(str_null(unit.name), soldiers, filled, enemy, gauge_color,
						Rect2(start, name_y, text_width, 14), name_size,
						Rect2(start, bar_y, text_width, hp_height), count_size,
						Rect2i(hp_bar_left + screen.center_offset_x, bar_y, hp_width, hp_height),
						screen.ratio, screen.next_order(), is_active_actor)
			else:
				UiSkin.text(screen, str_null(unit.name), text_x, name_y, text_width, BATTLE_ACTOR_HEIGHT, name_size, null, align, VERTICAL_ALIGNMENT_CENTER)
				UiSkin.text(screen, number, text_x, bar_y, text_width, hp_height, count_size, null, align, VERTICAL_ALIGNMENT_CENTER)
				UiSkin.draw_hp_slice(screen, hp_bar_left, bar_y, filled, BattleGauge.STEPS,
						enemy, hp_width, hp_height, ink_index)
		else:
			var bar_left: int = (192 - BATTLE_SOLDIER_BAR_WIDTH if enemy else 64) + column_offset
			art.text(screen, unit.name, (192 if enemy else 16) + column_offset, y, text_tint, 48, layout.name_size)
			art.number(screen, number, (240 if enemy else 56) + column_offset - number.length() * 8,
				y + layout.count_offset, text_tint)
			draw_soldier_bar(screen, bar_left, y + layout.bar_offset, BATTLE_SOLDIER_BAR_WIDTH,
					filled, BattleGauge.STEPS, enemy, enemy, layout.bar_height, ink_index)
		screen.draw_layer = army_layer
		var hit_target: bool = action != null and not action.failed and action.has_target_life \
			and not action.target_left_battle and action.target_side == side and action.target_index == i
		var taking_damage: bool = playing_action and hit_target \
			and (action.amount > 0 or action.amount == 0 and (not action.target_alive or visual_tactic_hit))
		var tactic_hit: bool = taking_damage and visual_tactic_hit and tactic_frame < tactic_return
		if group != null:
			var age := group.frame - group.impact_frame
			taking_damage = age >= 0 and age < BattleTacticEffects.TARGET_SHAKE_TICKS and group.hit_at(side, i)
			tactic_hit = taking_damage
		var first_hit_pose: bool = taking_damage and physical_attack and BattleAttackAnimation.is_flashing(hit_age)
		# The source replaces the upright tiles after the damage report, once the hit has finished.
		var awaiting_damage_report: bool = not state.total_attack and physical_attack and hit_target and not action.target_alive \
			and (playing_action or state.hold_attack_position)
		var finish_hit: bool = awaiting_damage_report or taking_damage \
			and (first_hit_pose or tactic_hit or physical_attack and recoil != 0)
		if not visible and not finish_hit:
			var fallen_position := self.fallen_position(side, i, state, layout)
			_anchor_art(screen, fallen_position)
			if screen is UiScene:
				screen.battle_scene.contact(screen.battle_scene.art_anchor, true)
			art.fallen_battle_character(screen, unit.id, side, fallen_position)
			continue
		if hidden:
			continue
		var placed := unit_sprite_position(side, i, state, layout)
		var position: Vector2i = placed[0]
		var formation_walk_frame: int = placed[1]
		var forward: int = 1 if side == 0 else -1
		var animation: int = 0
		if formation_walk_frame >= 0:
			@warning_ignore("integer_division")
			animation = (formation_walk_frame / 3) & 1
		elif state.total_attack and state.total_attack_return_frame < 0 \
				and state.total_attack_advance_frame >= state.total_attack_advance_frames:
			@warning_ignore("integer_division")
			animation = state.animation_frame / 8
		var direction: int = 1 if side == 0 else 3
		var acting: bool = action != null and action.side == side and action.actor_index == i
		if acting and physical_attack and not state.total_attack:
			var step_frame: int = state.attack_return_frame
			if step_frame >= 0:
				position.x += forward * (BattleAttackAnimation.STEP_PIXELS - BattleAttackAnimation.step_distance(step_frame))
			else:
				step_frame = BattleAttackAnimation.STEP_FRAMES if state.hold_attack_position else attack_frame
				position.x += forward * BattleAttackAnimation.step_distance(step_frame)
			if step_frame < BattleAttackAnimation.STEP_FRAMES:
				@warning_ignore("integer_division")
				animation = (step_frame / 3) & 1
		elif acting and action.kind == BattleTypes.BattleActionKind.TACTIC:
			if not state.total_attack:
				var step: int = caster_step_frame(state, tactic_frame)
				position.x += forward * BattleAttackAnimation.step_distance(step)
				if step < BattleAttackAnimation.STEP_FRAMES:
					@warning_ignore("integer_division")
					animation = (step / 3) & 1
		var tint: Variant = Color(0.68, 0.88, 1.0, 0.74) if unit.is_spirit else null
		if taking_damage:
			if physical_attack:
				position.x += (1 if action.side == 0 else -1) * recoil
				if first_hit_pose:
					@warning_ignore("integer_division")
					animation = (hit_age / 4) & 1
			elif visual_tactic_hit:
				var shake: int = BattleTacticEffects.target_shake(tactic, tactic_frame) if group == null else \
					BattleTacticEffects.shake_at_age(group.frame - group.impact_frame)
				position.x += -shake if side == 0 else shake
			elif progress >= 0.60 and progress < 0.83 and (action_frame & 2) == 0:
				tint = hit_tint
		if acting and not physical_attack and action.kind != BattleTypes.BattleActionKind.TACTIC:
			@warning_ignore("integer_division")
			animation = (action_frame / 4) & 1
		if not visible:
			position = self.fallen_position(side, i, state, layout)
		if visible and (side == 0 and state.outcome_animation == BattleOutcomeRules.BattleOutcomeAnimation.VICTORY \
				or side == 1 and state.outcome_animation == BattleOutcomeRules.BattleOutcomeAnimation.DEFEAT):
			direction = 2
			animation = BattleOutcomeRules.celebration_animation(state.outcome_frame)
		elif side == 0 and state.outcome_animation == BattleOutcomeRules.BattleOutcomeAnimation.RETREAT:
			direction = BattleOutcomeRules.retreat_direction(state.outcome_frame,
				BattleOutcomeRules.living_ordinal(state.outcome_living_order, i))
			animation = 0
		var swinging: bool = visible and playing_action and acting and physical_attack \
			and BattleAttackArt.is_weapon_visible(weapon_age, state.attack_weapon_frames)
		var weapon_replaces_actor: bool = swinging and BattleAttackArt.get_shared().replaces_actor(unit)
		if screen is UiScene:
			screen.battle_scene.contact(Vector2(position) + Vector2(screen.center_offset_x + 8, 8))
		if swinging and not weapon_replaces_actor:
			animation = BattleAttackArt.get_shared().weapon_pose_index(unit, weapon_age) & 1
		if not weapon_replaces_actor:
			if screen is UiScene:
				var actor: BattleUnitView = screen.battle_scene.unit(side, i)
				actor.body.scale = Vector2.ONE * screen.battle_scene.art_factor
				actor.pose(art.characters.entries[unit.id], position + Vector2i(screen.center_offset_x, 0),
						direction, animation, Color.WHITE if tint == null else tint, screen.next_order())
			else:
				art.character(screen, unit.id, direction, animation, position.x, position.y, null, tint)


static func action_if(cond: bool, action):
	return action if cond else null


class ArmyLayout extends RefCounted:
	var spread := 0
	var first_row: int = 0
	var spacing: float = 0.0
	var count_offset: int = 0
	var bar_offset: int = 0
	var bar_height: int = 0
	var name_size: int = 0

	func _init(first_row_: int, spacing_: float, count_offset: int, bar_offset: int = ARMY_BAR_OFFSET,
		bar_height: int = ARMY_BAR_HEIGHT, name_size: int = UiSkin.BODY_SIZE) -> void:
		first_row = first_row_
		spacing = spacing_
		self.count_offset = count_offset
		self.bar_offset = bar_offset
		self.bar_height = bar_height
		self.name_size = name_size

	func outward(side: int) -> int:
		return -spread if side == 0 else spread

	func row_y(slot: int) -> int:
		return first_row + roundi(float(slot) * spacing)

	func sprite_y(slot: int) -> int:
		return row_y(slot) + BATTLE_ACTOR_OFFSET_Y


static func get_army_layout(terrain: int) -> ArmyLayout:
	if terrain == BattleBackdrop.BackdropTerrain.NONE:
		return ArmyLayout.new(FormationPresentationRules.INITIAL_Y - 1, float(FormationPresentationRules.ROW_SPACING), 16)
	return ArmyLayout.new(ARMY_TOP - BATTLE_ACTOR_OFFSET_Y, ARMY_ROW_SPACING, ARMY_BAR_OFFSET)


static func unit_sprite_position(side: int, index: int, state, layout: ArmyLayout) -> Array:
	var walk_frame := -1
	var id: int = FormationRules.FormationId.SCATTER if state == null else (state.allied_formation if side == 0 else state.enemy_formation)
	var position: Vector2i = FormationPresentationRules.anchor(side, id, index,
		false if state == null else state.total_attack)
	if state == null:
		return [position, walk_frame]
	var outward: int = layout.outward(side)
	position.y = layout.sprite_y(index)
	if state.total_attack:
		var slot_ticks: int = FormationPresentationRules.total_attack_slot_ticks(id, index)
		if state.total_attack_return_frame >= 0:
			var tick: int = state.total_attack_return_frame - (0 if side == 0 else state.total_attack_allied_return_frames)
			position.x = FormationPresentationRules.total_attack_x(side, id, index, false, tick) \
				+ total_attack_spread(outward, tick, slot_ticks)
			if tick >= 0 and tick < slot_ticks:
				walk_frame = tick
		elif state.total_attack_advance_frame < state.total_attack_advance_frames:
			var tick2: int = state.total_attack_advance_frame - BattleAttackAnimation.STEP_FRAMES
			position.x = FormationPresentationRules.total_attack_x(side, id, index, true, tick2) \
				+ outward - total_attack_spread(outward, tick2, slot_ticks)
			if tick2 >= 0 and tick2 < slot_ticks:
				walk_frame = tick2
			if tick2 < 0 and side == 0 and index == state.total_attack_lead_actor:
				position.x += BattleAttackAnimation.step_distance(-tick2)
				walk_frame = state.total_attack_advance_frame
		return [position, walk_frame]

	var action = state.action
	if state.phase == BattlePhase.ACTION and action != null and action.has_formation_change \
			and action.formation_side == side:
		var lead_slot: int = action.actor_index if state.formation_lead_frame >= 0 else -1
		var move_frame: int = state.formation_move_frame
		if state.formation_from == FormationRules.FormationId.SILENCE and id != state.formation_from:
			move_frame -= FormationPresentationRules.SILENCE_EXIT_TICKS
		position.x = FormationPresentationRules.position_x(side, state.formation_from, id, index, false,
			maxi(0, move_frame), lead_slot)
		if move_frame >= 0 and move_frame < FormationPresentationRules.slot_transition_ticks(state.formation_from, id,
				index, index == lead_slot):
			walk_frame = move_frame
	elif state.formation_lead_frame >= 0 and action != null and action.side == side and action.actor_index == index:
		position.x += (1 if side == 0 else -1) * BattleAttackAnimation.step_distance(state.formation_lead_frame)
		if state.formation_lead_frame < BattleAttackAnimation.STEP_FRAMES:
			walk_frame = state.formation_lead_frame
	elif side == 0 and state.phase == BattlePhase.FORMATION_GATE_HANDOFF:
		if index == state.gate_handoff_actor:
			var tick3: int = state.gate_handoff_frame - GATE_PROMPT_CLOSE_FRAMES
			position.x += BattleAttackAnimation.STEP_PIXELS - BattleAttackAnimation.step_distance(tick3)
			if tick3 >= 0 and tick3 < BattleAttackAnimation.STEP_FRAMES:
				walk_frame = tick3
		elif index == state.gate_handoff_next_actor:
			var tick4: int = state.gate_handoff_frame - GATE_NEXT_ADVANCE_FRAME
			position.x += BattleAttackAnimation.step_distance(tick4)
			if tick4 >= 0 and tick4 < BattleAttackAnimation.STEP_FRAMES:
				walk_frame = tick4
	elif side == 0 and state.actor_index == index and (state.phase == BattlePhase.FIRST_COMMAND \
			or state.phase == BattlePhase.COMMAND or state.phase == BattlePhase.ENEMY_TARGET \
			or state.phase == BattlePhase.ALLY_TARGET or state.phase == BattlePhase.CHOICE_LIST \
			or state.phase == BattlePhase.FORMATION_GATE):
		position.x = FormationPresentationRules.command_anchor(side, id, index).x
		if state.backdrop != BattleBackdrop.BackdropTerrain.NONE:
			position.x += 4
	position.x += outward
	return [position, walk_frame]


static func fallen_position(side: int, index: int, state, layout: ArmyLayout) -> Vector2i:
	var anchor = state.fallen_anchors.get_entry(side, index)
	if anchor == null:
		return unit_sprite_position(side, index, state, layout)[0]
	var spread: int = 0 if anchor[1] else layout.outward(side)
	return Vector2i(anchor[0] + spread, layout.sprite_y(index))


func _impact_x(state, side: int, index: int) -> int:
	var x: int = unit_sprite_position(side, index, state, get_army_layout(state.backdrop))[0].x
	var action = state.action
	var forward: int = 1 if side == 0 else -1
	if not state.total_attack and action != null and action.side == side and action.actor_index == index:
		if action.kind == BattleTypes.BattleActionKind.ATTACK:
			x += forward * BattleAttackAnimation.step_distance(BattleAttackAnimation.frame_at(false,
				state.action_progress, state.attack_weapon_frames))
		elif action.kind == BattleTypes.BattleActionKind.TACTIC:
			var length: int = BattleTacticEffects.duration(database.tactic(action.data_id), action.failed)
			x += forward * BattleAttackAnimation.step_distance(BattleTacticEffects.frame_at(state.action_progress, length))
	return x


func mark_fallen_at_impact(state, side: int, index: int) -> void:
	state.fallen_anchors.set_entry(side, index, [_impact_x(state, side, index), state.total_attack])


func show_hit_number(state, side: int, slot: int, amount: int, text := "", color := Color.WHITE) -> void:
	if slot < 0 or slot >= FormationRules.SLOT_COUNT:
		return
	for i in state.hit_numbers.size():
		var other: BattleViewState.HitNumber = state.hit_numbers[i]
		if other.side != side or other.slot != slot:
			continue
		# 多人同时反弹到同一武将时，合计显示本次损兵。
		if other.age == 0 and other.amount != 0:
			if amount == 0:
				return
			if signi(other.amount) == signi(amount):
				amount += other.amount
		state.hit_numbers.remove_at(i)
		break
	var hit := BattleViewState.HitNumber.new()
	hit.side = side
	hit.slot = slot
	hit.anchor_x = _impact_x(state, side, slot)
	hit.close_range = state.total_attack
	hit.amount = amount
	if amount > 0:
		hit.text = str(amount)
		hit.color = Color("ff4848")
	elif amount < 0:
		hit.text = "+" + str(-amount)
		hit.color = Color("67ff95")
	else:
		hit.text = text
		hit.color = color
	state.hit_numbers.append(hit)


static func _draw_hit_numbers(screen, state, layout: ArmyLayout) -> void:
	for hit in state.hit_numbers:
		var x: int = hit.anchor_x + layout.outward(hit.side)
		var y: int = layout.sprite_y(hit.slot) - hit.bounce()
		var align := HORIZONTAL_ALIGNMENT_LEFT if hit.side == 0 else HORIZONTAL_ALIGNMENT_RIGHT
		if hit.close_range:
			# 总攻时小人之间只剩一格，把长数字提到交锋点上方。
			x = (GameDisplay.LOGICAL_WIDTH - 48) >> 1
			y -= 7
			align = HORIZONTAL_ALIGNMENT_CENTER
			for other in state.hit_numbers:
				if other.close_range and other.slot == hit.slot and other.side != hit.side:
					x += -18 if hit.side == 0 else 18
					y = layout.sprite_y(hit.slot) - 11 - (hit.bounce() >> 2)
					break
		else:
			x += 20 if hit.side == 0 else -52
		var ink: Color = hit.color
		ink.a = clampf((BattleViewState.HitNumber.LIFETIME - hit.age) / 8.0, 0.0, 1.0)
		if screen is UiScene:
			var actor: BattleUnitView = screen.battle_scene.unit(hit.side, hit.slot)
			actor.show_hit(hit.text, ink, Vector2i(x + screen.center_offset_x, y), align, screen.ratio, screen.next_order())
		else:
			UiSkin.text(screen, hit.text, x, y, 48, 16, 13, ink, align, VERTICAL_ALIGNMENT_CENTER)


static func total_attack_spread(outward: int, tick: int, slot_ticks: int) -> int:
	if tick <= 0:
		return 0
	@warning_ignore("integer_division")
	return outward if tick >= slot_ticks else outward * tick / slot_ticks


static func _anchor_art(screen, actor_position: Vector2i) -> void:
	if screen is UiScene:
		screen.battle_scene.art_anchor = Vector2(actor_position) + Vector2(screen.center_offset_x + 8, 8)


func draw_action_effect(screen, battle, state, layout: ArmyLayout) -> void:
	if state.phase != BattlePhase.ACTION or state.action == null:
		return
	var action = state.action
	if action.kind != BattleTypes.BattleActionKind.ATTACK and action.kind != BattleTypes.BattleActionKind.TACTIC:
		return

	# 左慈的全体计策来自场外，无需占用武将栏。
	if state.group_cast != null:
		_draw_group_effects(screen, state, layout, state.group_cast)
		return
	var actors = battle.allies if action.side == 0 else battle.enemies
	if action.actor_index < 0 or action.actor_index >= actors.size():
		return
	var targets = battle.allies if action.target_side == 0 else battle.enemies
	var has_target: bool = action.has_target_life and not action.failed \
		and action.target_index >= 0 and action.target_index < targets.size()
	var source: Vector2i = unit_sprite_position(action.side, action.actor_index, state, layout)[0]
	var target_fallen: bool = has_target and state.fallen_anchors.get_entry(action.target_side, action.target_index) != null
	var target: Vector2i = source if not has_target else (
		fallen_position(action.target_side, action.target_index, state, layout) if target_fallen
		else unit_sprite_position(action.target_side, action.target_index, state, layout)[0])
	var progress: float = clampf(state.action_progress, 0.0, 1.0)
	var previous_layer: String = screen.draw_layer
	screen.draw_layer = "Battle Effect"
	if action.kind == BattleTypes.BattleActionKind.ATTACK:
		var frame: int = BattleAttackAnimation.frame_at(state.total_attack, progress, state.attack_weapon_frames)
		var weapon_age: int = BattleAttackAnimation.weapon_age(state.total_attack, frame, state.attack_weapon_frames)
		if BattleAttackArt.is_weapon_visible(weapon_age, state.attack_weapon_frames) \
				and not FormationPresentationRules.army_hidden(state, action.side):
			screen.draw_layer = "Battle Weapon"
			if not state.total_attack:
				source.x += (1 if action.side == 0 else -1) * BattleAttackAnimation.step_distance(frame)
			var officer = actors[action.actor_index]
			_anchor_art(screen, source)
			BattleAttackArt.get_shared().draw_weapon(screen, officer, action.side, source, weapon_age,
				art.character_battle_colors(officer.id))
		var hit_age: int = BattleAttackAnimation.hit_age(state.total_attack, frame, state.attack_weapon_frames)
		if has_target and BattleAttackAnimation.is_flashing(hit_age):
			screen.draw_layer = "Battle Effect"
			if not state.total_attack and not target_fallen and action.target_side == action.side \
					and action.target_index == action.actor_index:
				target.x += (1 if action.side == 0 else -1) * BattleAttackAnimation.step_distance(frame)
			var target_id: int = targets[action.target_index].id
			_anchor_art(screen, target)
			BattleAttackArt.get_shared().draw_hit(screen, target_id, action.target_side,
				target, action.critical, hit_age, art.character_battle_colors(target_id))
	else:
		var center_offset := Vector2i(8, 8)
		var tactic = database.tactic(action.data_id)
		if not state.total_attack and has_target and not target_fallen and action.target_side == action.side \
				and action.target_index == action.actor_index:
			var frames: int = BattleTacticEffects.duration(tactic, action.failed)
			var tick: int = BattleTacticEffects.frame_at(progress, frames)
			var step: int = caster_step_frame(state, tick)
			target.x += (1 if action.side == 0 else -1) * BattleAttackAnimation.step_distance(step)
		_anchor_art(screen, target)
		BattleTacticEffects.draw(screen, tactic, action, progress, target + center_offset, has_target)
	screen.draw_layer = previous_layer


func _draw_group_effects(screen, state, layout: ArmyLayout, cast: BattleTacticEffects.GroupCast) -> void:
	var tactic = database.tactic(state.action.data_id)
	var layer: String = screen.draw_layer
	screen.draw_layer = "Battle Effect"
	for i in cast.targets.size():
		var event := cast.targets[i]
		var frame := cast.target_frame(i)
		if event.failed or not event.has_target_life or frame < BattleTacticEffects.APPROACH_TICKS:
			continue
		var side := event.target_side
		var slot := event.target_index
		var point: Vector2i = unit_sprite_position(side, slot, state, layout)[0]
		if not state.total_attack and side == event.side and slot == event.actor_index:
			point.x += (1 if side == 0 else -1) * BattleAttackAnimation.STEP_PIXELS
		_anchor_art(screen, point)
		BattleTacticEffects.draw_frame(screen, tactic, side, frame, point + Vector2i(8, 8))
	screen.draw_layer = layer


static func caster_step_frame(state, tactic_frame: int) -> int:
	if state.attack_return_frame >= 0:
		return maxi(0, BattleAttackAnimation.STEP_FRAMES - state.attack_return_frame)
	return BattleAttackAnimation.STEP_FRAMES if state.hold_attack_position else tactic_frame


static func battle_dock_bounds(screen) -> Rect2i:
	# 窄屏左右各预留一个头像位，物品效果和策略点也使用侧栏。
	var viewport_width: int = GameDisplay.LOGICAL_WIDTH + screen.center_offset_x * 2
	var width: int = mini(DOCK_MAX_WIDTH, viewport_width - 2 * (PORTRAIT_CARD_SIZE + 8))
	@warning_ignore("integer_division")
	return Rect2i((GameDisplay.LOGICAL_WIDTH - width) / 2, DOCK_TOP, width, DOCK_HEIGHT)


static func battle_portrait_bounds(screen, side: int) -> Rect2i:
	var padding: int = screen.center_offset_x
	var x: int = maxi(-31, -padding + 4) if side == 0 else \
		mini(224, GameDisplay.LOGICAL_WIDTH + padding - PORTRAIT_CARD_SIZE - 4)
	var y: int = DOCK_TOP + DOCK_HEIGHT - PORTRAIT_CARD_SIZE
	return Rect2i(x, y, PORTRAIT_CARD_SIZE, PORTRAIT_CARD_SIZE)


func tactic_message_offset(state, layout: ArmyLayout) -> int:
	var action = state.action
	if state.group_cast != null:
		var lowest := 0
		for event in state.group_cast.targets:
			if event.has_target_life and not event.failed:
				lowest = maxi(lowest, layout.sprite_y(event.target_index) + BATTLE_ACTOR_HEIGHT / 2)
		return clampi(lowest + BattleTacticEffects.bottom(database.tactic(action.data_id)) - DOCK_TOP, 0, DOCK_MARGIN)
	if action == null or action.kind != BattleTypes.BattleActionKind.TACTIC or action.failed or not action.has_target_life \
			or action.target_index < 0 or action.target_index >= FormationRules.SLOT_COUNT:  # [B5] (uint) 判
		return 0
	var center_y: int = layout.sprite_y(action.target_index) + BATTLE_ACTOR_HEIGHT / 2
	var bottom: int = center_y + BattleTacticEffects.bottom(database.tactic(action.data_id))
	return clampi(bottom - DOCK_TOP, 0, GameDisplay.LOGICAL_HEIGHT - DOCK_TOP - DOCK_HEIGHT)


func draw_battle_portrait(screen, id: int, side: int, offset_y: int = 0) -> void:
	if id < 0 or art.character_portrait(id) == null:
		return
	var bounds := battle_portrait_bounds(screen, side)
	bounds.position.y += offset_y
	UiSkin.framed_portrait(screen, art, id, bounds, side == 0)


func draw_commands(screen, battle, actor_index: int, selection: int, first: bool) -> void:
	if actor_index < 0 or actor_index >= battle.allies.size():  # [B5]
		return
	var dock := battle_dock_bounds(screen)
	draw_battle_portrait(screen, battle.allies[actor_index].id, 0)
	var width: int = mini(136, dock.size.x)
	@warning_ignore("integer_division")
	var commands := Rect2i((GameDisplay.LOGICAL_WIDTH - width) / 2, dock.position.y, width, dock.size.y)
	UiSkin.frame(screen, commands)
	var order: Array = FIRST_COMMAND_DISPLAY_ORDER if first else UNIT_COMMAND_DISPLAY_ORDER
	@warning_ignore("integer_division")
	var cell_width: int = (width - 16) / 2
	var row_height := DOCK_ROW_HEIGHT
	var top := UiSkin.centered_rows_top(commands, order.size() >> 1, row_height)
	for cell in order.size():
		var command: int = order[cell]
		if command < 0:
			continue
		var x: int = commands.position.x + 8 + cell % 2 * cell_width
		var y := top + (cell >> 1) * row_height
		if command == selection:
			draw_row_cursor(screen, x + 4, y, row_height)
		UiSkin.text(screen, command_at(first, command), x + 4, y, cell_width - 4, row_height, DOCK_TEXT_SIZE,
			null, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)


static func move_command_selection(selection: int, direction: int, first: bool) -> int:
	var order: Array = FIRST_COMMAND_DISPLAY_ORDER if first else UNIT_COMMAND_DISPLAY_ORDER
	var cell: int = order.find(selection)
	if cell < 0:
		return order[0]
	var column: int = cell & 1
	var row: int = cell >> 1
	if direction == 0 or direction == 2:
		@warning_ignore("integer_division")
		var rows: int = order.size() / 2
		var step: int = rows - 1 if direction == 0 else 1
		while true:
			row = (row + step) % rows
			cell = row * 2 + column
			if order[cell] >= 0:
				break
		return order[cell]
	column ^= 1
	var neighbor: int = order[row * 2 + column]
	return neighbor if neighbor >= 0 else order[column]


func draw_target_cursor(screen, allied: bool, index: int, state, layout: ArmyLayout) -> void:
	if index < 0 or index >= FormationRules.SLOT_COUNT:
		return
	var position: Vector2i = unit_sprite_position(0 if allied else 1, index, state, layout)[0]
	if state != null and state.backdrop != BattleBackdrop.BackdropTerrain.NONE:
		var previous: String = screen.draw_layer
		screen.draw_layer = "Actor"
		_anchor_art(screen, position)
		var dx := BATTLE_ACTOR_HEIGHT + TARGET_GAP if allied else -UiSkin.BATTLE_TARGET_SIZE - TARGET_GAP
		var dy := (BATTLE_ACTOR_HEIGHT - UiSkin.BATTLE_TARGET_SIZE) >> 1
		UiSkin.get_battle_target(screen, position.x + dx, position.y + dy, allied)
		screen.draw_layer = previous
		return
	var x: int = position.x + (16 if allied else -16)
	var y: int = position.y + 4
	var gate: bool = state != null and state.phase == BattlePhase.FORMATION_GATE  # [B4] ?.==
	var rows: Array = GATE_HAND_ROWS if gate else (indexed_hand_rows if indexed_hand_rows != null else HAND_ROWS)
	var flip: bool = not gate and ((not allied) if indexed_hand_rows != null else allied)
	if not gate and indexed_hand_rows != null:
		draw_indexed_sprite(screen, shared.hand_pattern, x, y, 0, flip)
		return
	var white: Color = text_tint if gate else self.white
	for row in 16:
		for col in 16:
			if (rows[row] & (1 << (15 - col))) != 0:
				screen.fill(x + (15 - col if flip else col), y + row, 1, 1, white)


func draw_choice_menu(screen, battle, state) -> void:
	var tactics: bool = state.tactic_menu_stage != BattleTacticMenuStage.NONE
	if tactics:
		draw_tactic_choices(screen, state)
	else:
		draw_choices(screen, state.choices, state.choice_selection, state.choice_title,
			state.choice_rows, state.choice_columns)
		if state.actor_index >= 0 and state.actor_index < battle.allies.size():
			var owner = battle.allies[state.actor_index]
			if state.choice_selection >= 0 and state.choice_selection < owner.inventory.size():
				draw_item_effect(screen, owner.inventory[state.choice_selection])
	if state.actor_index >= 0 and state.actor_index < battle.allies.size():  # [B5]
		draw_battle_portrait(screen, battle.allies[state.actor_index].id, 0)


func draw_item_effect(screen, id: int) -> void:
	var width := mini(196, battle_dock_bounds(screen).size.x)
	var x := (GameDisplay.LOGICAL_WIDTH + width) / 2 + 4
	var available := GameDisplay.LOGICAL_WIDTH + int(screen.center_offset_x) - x - 4
	var box := Rect2i(x, DOCK_TOP, mini(102, available), DOCK_HEIGHT)
	var lines := ItemDetails.effects(id)
	UiSkin.frame(screen, box)
	var h := DOCK_ROW_HEIGHT
	var top := UiSkin.centered_rows_top(box, 3, h)
	for i in lines.size():
		var size := mini(10, (box.size.x - 9) / maxi(1, lines[i].length()))
		UiSkin.text(screen, lines[i], box.position.x + 5, top + i * h, box.size.x - 9, h,
				size, null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)


func draw_choices(screen, choices, selection: int, title = null,
	rows: int = 0, columns: int = 2) -> void:
	if choices == null:
		choices = []
	columns = clampi(columns, 1, 2)
	rows = clampi(rows, 1, 4) if rows > 0 else clampi(ceili(float(choices.size()) / columns), 1, 4)
	var dock := battle_dock_bounds(screen)
	var width: int = mini(dock.size.x, 196 if columns == 2 else 106)
	@warning_ignore("integer_division")
	var bounds := Rect2i((GameDisplay.LOGICAL_WIDTH - width) / 2, dock.position.y, width, dock.size.y)
	UiSkin.frame(screen, bounds)
	var title_empty: bool = title == null or title == ""  # [B10]
	var heading_height: int = 0 if title_empty else mini(14, (bounds.size.y - 8) / (rows + 1))
	@warning_ignore("integer_division")
	var row_height: int = mini(17, (bounds.size.y - heading_height - 8) / rows)
	var top := UiSkin.centered_rows_top(bounds, 1, rows * row_height + heading_height)
	if not title_empty:
		UiSkin.text(screen, title, bounds.position.x + 13, top, width - 20, heading_height, mini(11, heading_height - 1),
			UiSkin.muted, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
		top += heading_height
	@warning_ignore("integer_division")
	var cell_width: int = (width - 10) / columns
	for i in mini(choices.size(), rows * columns):
		var x: int = bounds.position.x + 5 + (i % columns) * cell_width
		@warning_ignore("integer_division")
		var y: int = top + (i / columns) * row_height
		if i == selection:
			draw_row_cursor(screen, x, y, row_height)
		var label = choices[i]
		var size := mini(mini(11, row_height - 1), floori(float(cell_width - 9) / maxi(1, str_null(label).length())))
		UiSkin.text(screen, "" if label == null else label, x + 8, y, cell_width - 9, row_height, size,
			null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)


func draw_tactic_choices(screen, state) -> void:
	# 说明框从原指令栏向上展开，不占用列表和策略点的高度。
	var portrait := battle_portrait_bounds(screen, 0)
	var left := portrait.end.x + 4
	var right := GameDisplay.LOGICAL_WIDTH - portrait.position.x
	var point_width := clampi(right - left - 196, 54, 70)
	var width := right - left - point_width - 4
	var bounds := Rect2i(left, DOCK_TOP, width, DOCK_HEIGHT)
	if not state.tactic_choice_effect.is_empty():
		var info := Rect2i(left, TACTIC_HINT_TOP, right - left if width < 188 else width, TACTIC_HINT_HEIGHT)
		UiSkin.frame(screen, info)
		UiSkin.text(screen, state.tactic_choice_effect, info.position.x + 4, info.position.y,
			info.size.x - 8, info.size.y, DOCK_TEXT_SIZE, Color("ffda83"),
			HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	UiSkin.frame(screen, bounds)
	var visible_rows := clampi((state.choices.size() + 1) >> 1, 1, 3)
	@warning_ignore("integer_division")
	var first_row: int = clampi(state.choice_selection / 2 - visible_rows + 1, 0,
		maxi(0, state.choice_rows - visible_rows))
	@warning_ignore("integer_division")
	var cell_width: int = (width - 18) / 2
	var row_height := DOCK_ROW_HEIGHT
	var first: int = first_row * 2
	var end := mini(first + visible_rows * 2, state.choices.size())
	var top := UiSkin.centered_rows_top(bounds, 3, row_height)
	for i in range(first, end):
		var label = state.choices[i]
		if label == null or label == "":
			continue
		var x: int = bounds.position.x + 9 + i % 2 * cell_width
		var y: int = top + ((i - first) >> 1) * row_height
		var selected: bool = i == state.choice_selection and state.phase == BattlePhase.CHOICE_LIST
		var font_size: int = DOCK_TEXT_SIZE
		if selected:
			@warning_ignore("integer_division")
			draw_row_cursor(screen, x + (cell_width - label.length() * font_size) / 2 - 9, y, row_height)
		var locked: bool = state.formation_choices_enabled != null and not state.formation_choices_enabled[i]
		var aiming: bool = i == state.choice_selection and state.phase in [BattlePhase.ALLY_TARGET, BattlePhase.ENEMY_TARGET]
		UiSkin.text(screen, label, x, y, cell_width, row_height, font_size,
			Color("ffda83") if aiming else (UiSkin.muted if locked else UiSkin.white),
			HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)
	if end < state.choices.size():
		UiSkin.cursor(screen, bounds.get_center().x - 3, bounds.end.y - 6, true)

	var label_height := (DOCK_HEIGHT - 2) >> 1
	var points := Rect2i(bounds.end.x + 4, DOCK_TOP, point_width, label_height)
	draw_tactic_point_label(screen, points, "策略点", state.tactic_choice_points)
	if state.tactic_choice_cost != null:
		points.position.y = bounds.end.y - label_height
		draw_tactic_point_label(screen, points, "消耗", state.tactic_choice_cost,
			state.tactic_choice_cost > state.tactic_choice_points)


static func draw_tactic_point_label(screen, bounds: Rect2i, label: String, value: int, shortfall := false) -> void:
	UiSkin.frame(screen, bounds)
	var inset := clampi((bounds.size.x - 52) >> 1, 4, 10)
	var font_size: int = DOCK_TEXT_SIZE if bounds.size.x >= 60 else 8
	UiSkin.text(screen, label, bounds.position.x + inset, bounds.position.y, bounds.size.x - 2 * inset, bounds.size.y,
		font_size, UiSkin.muted, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	UiSkin.text(screen, str(value), bounds.position.x + inset, bounds.position.y, bounds.size.x - 2 * inset,
		bounds.size.y, font_size, Color("ff9187") if shortfall else UiSkin.white,
		HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER)


func draw_formation_statistics(screen, own: int, opposing: int, unit, slot: int, flat: bool,
	gate: int = -1) -> void:
	if own == FormationRules.FormationId.SCATTER or slot < 0 or slot >= FormationRules.SLOT_COUNT:  # [B5]
		return
	var bounds := Rect2i(19, 208, 217, 28)
	var height: int = 12
	var top: int = bounds.position.y + 2
	var second: int = top + height
	UiSkin.frame(screen, bounds)
	UiSkin.text(screen, FormationRules.name(own), 28, top, 55, height, DOCK_TEXT_SIZE,
		null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	draw_battle_value(screen, "阵位", str(slot + 1), 96, top, 42, height)
	var speed: int = FormationRules.speed(own, slot, unit.agility, flat)
	draw_battle_value(screen, "阵速", str(speed), 160, top, 66, height)
	if own == FormationRules.FormationId.BAGUA:
		var gate_label: String = "门位未明" if gate < 0 else ("生门" if slot == gate else
			("反弹门" if slot == FormationRules.reflection_gate(gate) else "闭门"))
		UiSkin.text(screen, gate_label, 28, second, 72, height, DOCK_TEXT_SIZE,
			null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
		return
	draw_battle_value(screen, "物攻", str(percent(FormationRules.attack_multiplier(own, opposing, slot, flat))),
		28, second, 57, height)
	draw_battle_value(screen, "承伤", str(percent(FormationRules.defense_multiplier(own, opposing, slot, flat))),
		160, second, 66, height)


static func percent(multiplier: int) -> int:
	@warning_ignore("integer_division")
	return (multiplier * 100 + 128) / 256


static func draw_battle_value(screen, label: String, value: String, x: int, y: int, width: int,
	height: int) -> void:
	UiSkin.text(screen, label, x, y, width, height, DOCK_TEXT_SIZE, UiSkin.muted, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	UiSkin.text(screen, value, x, y, width, height, DOCK_TEXT_SIZE, null, HORIZONTAL_ALIGNMENT_RIGHT, VERTICAL_ALIGNMENT_CENTER)


func draw_battle_statistics(screen, unit, enemy: bool) -> void:
	var bounds := Rect2i(-screen.center_offset_x, 0, GameDisplay.LOGICAL_WIDTH + 2 * screen.center_offset_x, GameDisplay.LOGICAL_HEIGHT)
	UiSkin.frame(screen, bounds)
	var profile := Rect2i(19, 23, PORTRAIT_CARD_SIZE, PORTRAIT_CARD_SIZE)
	UiSkin.frame(screen, profile)
	UiSkin.portrait(screen, art, unit.id, profile.position.x + 2, profile.position.y + 2, not enemy)
	UiSkin.text(screen, str_null(unit.name), profile.position.x, profile.end.y + 6, profile.size.x, 17, DOCK_TEXT_SIZE,
		null, HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)

	var labels: Array[String] = ["武力", "智力", "速度", "攻击", "防御", "谋略"]
	var values: Array[int] = [unit.strength, unit.intelligence, unit.agility, unit.attack, unit.defense,
		BattleLoadout.restored_strategy_points(unit.intelligence, 10)]
	var attributes := Rect2i(91, 23, 145, 105)
	UiSkin.frame(screen, attributes)
	for row in labels.size():
		var y: int = attributes.position.y + 4 + row * 16
		draw_battle_value(screen, labels[row], str(maxi(0, values[row])),
			attributes.position.x + 9, y, attributes.size.x - 19, 16)

	var troops := Rect2i(19, 134, 217, 22)
	UiSkin.frame(screen, troops)
	draw_battle_value(screen, "兵力", str(unit.soldiers) + " / " + str(unit.max_soldiers),
		troops.position.x + 9, troops.position.y, 118, troops.size.y)
	@warning_ignore("integer_division")
	UiSkin.battle_hp(screen, troops.position.x + 139, troops.position.y + (troops.size.y - UiSkin.BATTLE_HP_HEIGHT) / 2,
		unit.soldiers, unit.max_soldiers, enemy, 68)

	var tactics := Rect2i(19, 162, 217, 42)
	UiSkin.frame(screen, tactics)
	var count := mini(6, unit.tactic_ids.size())
	@warning_ignore("integer_division")
	var top := UiSkin.centered_rows_top(tactics, 3, 12)
	UiSkin.text(screen, "谋略", tactics.position.x + 9, top, 46, 12, DOCK_TEXT_SIZE,
		UiSkin.muted, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	for i in count:
		var record = database.tactic(unit.tactic_ids[i])
		UiSkin.text(screen, str_null(record.name) if record != null else "", tactics.position.x + 9 + i % 3 * 68,
			top + 12 + i / 3 * 12, 64, 12, DOCK_TEXT_SIZE, null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)


func draw_statistics(screen, unit, maximum_sp: int = 10, equipment_names = null,
	enemy: bool = false) -> void:
	# [B6] public 4 参委托 private enemy=false 合并为默认参。
	screen.clear(black)
	art.portrait(screen, unit.id, 16, 32)
	art.text(screen, UiSkin.officer_name(str_null(unit.name), not unit.is_alive and not unit.has_fled), 16, 96, text_tint, 64)
	var labels: Array[String] = ["武力", "智力", "速度", "攻击", "防御"]
	var values: Array[int] = [unit.strength, unit.intelligence, unit.agility, unit.attack, unit.defense]
	for i in labels.size():
		art.label_value_line(screen, labels[i], maxi(0, values[i]), 80, 24 + 16 * i, 64, text_tint)
		@warning_ignore("integer_division")
		var width: int = mini(64, maxi(0, values[i]) / 4)
		for x in width:
			if (x & 3) != 3:
				screen.fill(160 + x, 33 + 16 * i, 1, 6, Color8(188, 80, 0, 255))
	CompactLabels.draw_sp(screen, 80, 112)
	var sp := str(BattleLoadout.restored_strategy_points(unit.intelligence, maximum_sp))
	art.number(screen, sp, 144 - sp.length() * 8, 112, text_tint)
	CompactLabels.draw_soldier(screen, 80, 128)
	var soldiers := str(maxi(0, unit.soldiers))
	art.number(screen, soldiers, 144 - soldiers.length() * 8, 128, text_tint)
	draw_soldier_bar(screen, 16, 119, 48, unit.soldiers, unit.max_soldiers, enemy, false)
	draw_frame(screen, 17, 145, 94, 62)
	draw_frame(screen, 113, 145, 126, 62)
	screen.fill(40, 145, 40, 1, black)
	screen.fill(152, 145, 40, 1, black)
	art.text(screen, "装备", 48, 136, text_tint, 32)
	art.text(screen, "计谋", 160, 136, text_tint, 32)
	if equipment_names != null:
		var extra_slots: bool = equipment_names.size() >= 5 and (
			not (equipment_names[3] == null or equipment_names[3] == "")
			or not (equipment_names[4] == null or equipment_names[4] == ""))  # [B10] IsNullOrEmpty
		if extra_slots:
			var row := 0
			for name in equipment_names:
				if not (name == null or name == ""):
					UiSkin.text(screen, name, 26, 149 + 11 * row, 78, 11, 10, text_tint, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
					row += 1
		else:
			for i in mini(3, equipment_names.size()):
				art.text(screen, equipment_names[i], 32, 152 + i * 16, text_tint, 64)
	for i in mini(6, unit.tactic_ids.size()):
		var record = database.tactic(unit.tactic_ids[i])
		art.text(screen, record.name if record != null else "", 120 + (i % 2) * 56, 152 + (i / 2) * 16, text_tint, 48)


static func soldier_bar_fill(current: int, maximum: int, inner_width: int) -> int:
	return UiSkin.soldier_bar_fill(current, maximum, inner_width)


static func draw_soldier_bar(screen, x: int, y: int, width: int, current: int, maximum: int,
	enemy: bool = false, align_right: bool = false, height: int = 5, ink_index: int = -1) -> void:
	var fill: int = soldier_bar_fill(current, maximum, width)
	if fill == 0:
		return

	var tick_spacing: int = 4
	var color := PaletteDisplay.color(ink_index if ink_index >= 0 else (0x21 if enemy else 0x25))
	var end: int = x + width
	var left: int = end - fill if align_right else x
	var tick_height: int = maxi(1, height - 2)
	screen.fill(left, y, fill, height, color)
	var offset := 0
	while offset < fill:
		screen.fill(end - 1 - offset if align_right else x + offset, y + 1, 1, tick_height, white)
		offset += tick_spacing


func draw_indexed_sprite(screen, pattern, x: int, y: int, palette: int, flip: bool) -> void:
	for row in 16:
		for col in 16:
			var index: int = hand_pixel_index(pattern, 15 - col if flip else col, row)
			if index == 0:
				continue
			var rgb: int = shared.palette_rgb[(palette & 15) * 4 + index]
			screen.fill(x + col, y + row, 1, 1,
				Color8(rgb & 0xFF, (rgb >> 8) & 0xFF, (rgb >> 16) & 0xFF, 255))


static func hand_pixel_index(pattern, col: int, row: int) -> int:
	@warning_ignore("integer_division")
	var quadrant: int = (col / 8) * 2 + row / 8
	var offset: int = quadrant * 16 + row % 8
	var bit: int = 7 - col % 8
	return (pattern[offset] >> bit & 1) | ((pattern[offset + 8] >> bit & 1) << 1)


func draw_message(screen, message, speaker_id: int = -1, revealed_characters: int = -1,
	side: int = 1, source_aftermath_window: bool = false) -> void:
	draw_message_with_source_prompt(screen, message, speaker_id, revealed_characters, side, source_aftermath_window, false, 0)


static func battle_message_bounds(screen, summary_visible: bool) -> Rect2i:
	var dock := battle_dock_bounds(screen)
	var width: int = mini(193, dock.size.x)
	@warning_ignore("integer_division")
	var bounds := Rect2i((GameDisplay.LOGICAL_WIDTH - width) / 2, dock.position.y, width, dock.size.y)
	if summary_visible:
		bounds.position.x = maxi(bounds.position.x, summary_left(screen) + SUMMARY_WIDTH + 4)
		bounds.size.x = mini(bounds.size.x, battle_portrait_bounds(screen, 1).position.x - 4 - bounds.position.x)
	return bounds


static func draw_battle_confirmation(screen, selection: int, summary_visible: bool) -> void:
	# 战中由敌方发问，用空闲的左侧头像位。战后左侧显示结算，右侧已撤下敌军。
	var popup := battle_portrait_bounds(screen, 0)
	if summary_visible:
		var message := battle_message_bounds(screen, true)
		popup.size.y = roundi(200.0 * QUESTION_SCALE)
		popup.position = Vector2i(message.end.x - popup.size.x, message.position.y - popup.size.y - 4)
	UiSkin.confirmation(screen, popup, QUESTION_SCALE, "是", "否", selection)


func draw_message_with_source_prompt(screen, message, speaker_id: int, revealed_characters: int,
	side: int, source_aftermath_window: bool, source_held_confirmation: bool, source_confirmation_ticks: int,
	sanguowai_prompt: bool = false, prompt_tiles: int = -1, summary_visible: bool = false,
	offset_y: int = 0) -> void:
	# sanguowaiPrompt 形参位保留（源签名 L1027 如此，函数体即不使用）。
	var message_bounds := battle_message_bounds(screen, summary_visible)
	message_bounds.position.y += offset_y
	UiSkin.frame(screen, message_bounds)
	if not summary_visible or side != 0:
		draw_battle_portrait(screen, speaker_id, side, offset_y)

	var text := str_null(message).replace("<END>", "")  # [B10]
	var limit: int = text.length() if revealed_characters < 0 else mini(revealed_characters, text.length())
	if prompt_tiles >= 0:
		@warning_ignore("integer_division")
		limit = mini(limit, prompt_tiles / 2)
	if source_aftermath_window and limit > 0 and limit < text.length() and text[limit - 1] == "\n":
		limit -= 1
	var width: int = message_bounds.size.x - 18
	var lines: Array = []
	# 整页参与字号计算，只有已揭示的换行才参与滚动。
	var full_lines := PackedStringArray()
	# 断行仍按原文计算，两种语言的版面才会相同。
	var shown := DisplayText.localize(text)
	var visible_start := 0
	var start := 0
	var dialogue_scale := GameplaySettings.dialogue_font_scale()
	var advance := 0
	for index in text.length():
		var glyph: int = text.unicode_at(index)
		var glyph_width: int = 0 if glyph == 10 else ceili(art.advance(glyph) * DOCK_TEXT_SIZE * dialogue_scale / 16.0)
		if glyph == 10 or advance + glyph_width > width:
			full_lines.append(shown.substr(start, index - start))
			start = index + 1 if glyph == 10 else index
			if index < limit:
				lines.append(full_lines[-1])
				visible_start = start
			advance = 0
		advance += glyph_width
	full_lines.append(shown.substr(start))
	lines.append(shown.substr(visible_start, limit - visible_start))
	var base_rows: int = 3 if source_aftermath_window else 4
	var visible_rows: int = 2 if dialogue_scale >= 1.55 else mini(base_rows, 3 if dialogue_scale >= 1.2 else base_rows)
	var row_height: int = floori(float(message_bounds.size.y - 10) / float(visible_rows))
	var top := UiSkin.centered_rows_top(message_bounds, visible_rows, row_height)
	var first: int = maxi(0, lines.size() - visible_rows) if (source_aftermath_window or lines.size() > visible_rows) else 0
	if screen is UiScene:
		screen.section.dialogue_page = "\n".join(full_lines)
	for row in visible_rows:
		if first + row < lines.size():
			UiSkin.text(screen, lines[first + row], message_bounds.position.x + 9, top + row * row_height,
				width, row_height, DOCK_TEXT_SIZE, null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	if screen is UiScene:
		screen.section.dialogue_page = ""
	if source_aftermath_window and source_held_confirmation and (source_confirmation_ticks & 16) == 0:
		@warning_ignore("integer_division")
		UiSkin.cursor(screen, message_bounds.position.x + message_bounds.size.x / 2 - 4,
			message_bounds.end.y - 7, true)


# D456/D365 prints7B below the last visible text row; old5D bit10
# selects the sixteen-frame blink half. The caller clears it onAB.
static func draw_source_confirmation_prompt(screen, frame_x: int, rows: int, ticks: int) -> void:
	if (ticks & 16) != 0:
		return
	var y: int = 162 + 16 * maxi(1, mini(3, rows))
	for row in 3:
		screen.fill(frame_x + 72 + row, y + row, 6 - row * 2, 1, white)


static func draw_frame(screen, x: int, y: int, width: int, height: int) -> void:
	RpgPanelStyle.frame(screen, x, y, width, height)


static func command_at(first: bool, selection: int) -> String:
	var commands: Array = FIRST_COMMANDS if first else UNIT_COMMANDS
	return commands[selection] if selection >= 0 and selection < commands.size() else ""
