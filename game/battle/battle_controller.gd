#
#    null = 未订阅/未注入）；`X?.Invoke()` → `if X != null: X.call()`。
#    （push_back / pop_front / [0]=Peek / clear / size）；LINQ-free。
#    AdvanceRound 先例）→ 单函数默认参 heldSourceButtons=-1；-1 = 6 参路径按
#    ((confirmHeld||confirm)?0x80:0)|(cancel?0x40:0) 计算（与源逐字），≥0 = 原样
#    （7 参 raw 路径，0 合法）。调用点参数个数逐一核对。
#    （负→false、0..n-1→true、≥n→false；engine 头注 2 先例）。
#    `(int)(x+0.001f)` → int(x + 0.001)（值域非负，截断=floor）；float `%` → fmod；
#    `selection ^= 1` → GDScript 无位复合赋值 → 展开 `selection = selection ^ 1`。
#    state.FallenAnchors（BattleViewState.FallenAnchorGrid，元素
#    可 null → 无类型标注 var；`new string[n]`（null 元素）→ resize 填 null 一致
#    Array[int]/Array[bool]（resize 自动 0/false）。
# 8. 数组引用别名逐字：ShowBattleTactics Main 分支 `choiceIds = mainTacticIds`
#    （单元素 String），char 码走 character.unicode_at(0)（rom_art.gd 头注先例）。
#    char.IsWhiteSpace → `character.strip_edges() != ""`（消息文本字符集为
#    CJK/ASCII/空白，strip_edges 覆盖等价；RevealGlyphs 音效触发点核查）。
#    负索引回绕 → 以 maxi(previous,0) 钳制，仅防御不可达态。
#     var 惰性建（BattleAttackArt.Shared 先例）。
#     ArgumentException / InvalidOperationException → push_error + return，
# 12. switch→match；`is RomTactic tactic` 模式 → 显式 null 判断；
#     `?.` 链 → 显式 null 三目；Array.IndexOf → find；string.Join → "\n".join；
#     Substring(0,n) → substr(0,n)；Math.Max(0,Math.Min(v,len)) → clampi。
#     MarkFallenAtImpact/静态 GateHandoffFrames/MoveCommandSelection/
#     设计 Callable ctor 面 + _Fallback* 源值兜底，落地后已全部改直引删除
#     （stubs_BT3B.md 接线清单已销账）。
#     开场路径触达。
# 15. Dictionary/RNG 消费序：本类零 RNG 直调（RNG 全在 engine 侧）；仅按键位掩码
# 16. state.Message null 语义（BT3C 真类 original_battle_view_state.gd 核查点 6
#     → `= ""`；`state.Message == null` → `== ""` 或（不可达 null 态）删除。
#     WaitSourceMessage/TickSourceMessageWait 的 null 守卫按可达态化简
#     （null 态在 wait 激活期不可达，见各函数内注）。

extends RefCounted
class_name BattleController

var database = null
var art = null  # RomArt
var view = null  # BattleView（BT3C）
var engine = null  # BattleEngine
var state = BattleViewState.new()
var resolved = null  # Callable(BattleRoundResult)
var completed = null  # Callable(BattleOutcome)
var can_recruit = null  # Callable() -> bool
var events: Array = []
var message_pages: Array = []  # Array[String]
var reference_message_pages: Array = []  # Array[ReferenceMessagePage]


class ReferenceMessagePage:
	var text: String = ""
	var retain_previous: bool = false


var reference_message: bool = false
var reference_dialogue_id: int = -1
var reference_final_wait: int = 0  # DialogueWaitRules.DialogueWait（默认 Legacy=0）
var reference_message_completed = null  # Callable
var actor: int = 0
var first_actor: int = 0
var selection: int = 0
var target: int = 0
var data_id: int = 0
const UNIT_COMMAND_ACTIONS: Array = [0, 2, 4, 6, 5]
var target_action: int = 0  # BattleTypes.BattleActionKind
var target_allied: bool = false
var statistics_target: bool = false
var allow_dead_target: bool = false
var only_dead_target: bool = false
var can_target_group: bool = false
var target_group: bool = false
var auto_attack: bool = false
var cancel_auto: bool = false
var auto_next_frame: bool = false
var outcome_handled: bool = false
var yes_no: bool = false
var commandless_round_pending: bool = false
var retained_yes_no_menu: bool = false
var yes_no_ticks: int = 0
var yes_no_last_cursor: int = 0
var retained_yes_no_cursor: int = 0
var yes_no_accumulator: float = 0.0
var impact_applied: bool = false
var automatic_message: bool = false
var scripted_message: bool = false
var script_wait_for_confirmation: bool = false
var script_accept_held_confirmation: bool = false
var fresh_field_message_wait: bool = false
var source_message_wait: bool = false
var page_hold := DialogueWaitRules.PageHold.new()
var source_message_wait_accepted: bool = false
var source_message_wait_frames: int = 0
var source_message_wait_accumulator: float = 0.0
var source_message_wait_completed = null  # Callable
var opening_delay_time: float = 0.0
var opening_enemy_surprise_delay: bool = false
var ordinary_retreat_succeeded: bool = false
var automatic_message_duration: float = 0.0
var source_notice_hold_frames: int = 0
var source_notice_hold_accumulator: float = 0.0
var action_time: float = 0.0
var text_time: float = 0.0
var total_attack_advance_time: float = 0.0
var attack_return_time: float = 0.0
var total_attack_walk_time: float = 0.0
var total_attack_return_frames: int = 0
var formation_move_time: float = 0.0
var gate_handoff_time: float = 0.0
var _text_speed_raw: int = TextSpeedRules.DEFAULT_RAW
var instant_text := false


var text_speed_raw: int:
	get:
		return _text_speed_raw
	set(value):
		_text_speed_raw = TextSpeedRules.validate_raw(value)


const SPECIAL_TACTIC_CHOICE: int = -2
var choices = null  # Array[String|null] | null
var choice_ids = null  # Array[int] | null
const FORMATION_CHOICE: int = -5
const EMPTY_TACTIC_CHOICE: int = -1
var choice_selection: int = 0
# 记忆只在本场战斗有效。首将与后续武将的指令布局不同，物品也可能用完或换位。
var _last_command: Dictionary[int, int] = {}
var _last_choice: Dictionary[Vector2i, int] = {}
var main_tactic_ids = null  # Array[int] | null
var available_battle_tactics = null  # Array[RomData.RomTactic] | null

var is_tactic_choice: bool:
	get:
		return state.tactic_menu_stage != BattleTacticMenuStage.NONE


var message_complete = null  # Callable
var outcome_animation_complete = null  # Callable
var outcome_animation_time: float = 0.0
var outcome_animation_duration: int = 0
var current_result = null  # BattleTypes.BattleRoundResult

var cursor_moved = null  # Action
var confirmed = null  # Action
var source_wait_accepted = null  # Action
var canceled = null  # Action
var action_started = null  # Action[BattleEvent]
var tactic_sound = null
var text_glyph_revealed = null  # Action
var on_impact_applied = null  # Action[BattleEvent]

var is_command: bool:
	get:
		return state.phase == BattlePhase.FIRST_COMMAND or state.phase == BattlePhase.COMMAND

var is_message: bool:
	get:
		return state.phase == BattlePhase.MESSAGE and not yes_no

# Source aftermath owns internal FD waits without exposing mutable pages.
var has_more_message_pages: bool:
	get:
		return message_pages.size() != 0 or reference_message_pages.size() != 0

var uses_reference_message: bool:
	get:
		return reference_message


var total_attack: bool:
	get:
		return auto_attack

var is_outcome_animation: bool:
	get:
		return state.phase == BattlePhase.OUTCOME_ANIMATION

var is_opening_enemy_surprise_delay: bool:
	get:
		return opening_enemy_surprise_delay

var presentation:
	get:
		return state


func _init(database_, art_, engine_, resolved_, completed_, can_recruit_) -> void:
	database = database_
	art = art_
	engine = engine_
	resolved = resolved_
	completed = completed_
	can_recruit = can_recruit_
	view = BattleView.new(database, art)
	capture_army_state()
	begin_commands()


func draw(screen) -> void:
	state.actor_index = actor
	state.selection = selection
	state.selected_target = target
	state.all_targets_selected = target_group
	state.total_attack = auto_attack
	state.choice_selection = choice_selection
	if is_tactic_choice and state.choices != null and state.phase in [
			BattlePhase.CHOICE_LIST, BattlePhase.ALLY_TARGET, BattlePhase.ENEMY_TARGET]:
		_update_tactic_details()
	view.draw(screen, engine, state)
	if yes_no or retained_yes_no_menu:
		var cursor: int = retained_yes_no_cursor
		if yes_no:
			cursor = selection if (yes_no_ticks & 16) == 0 else -1
			yes_no_last_cursor = cursor
		BattleView.draw_battle_confirmation(screen, cursor, state.post_victory_summary)


func _update_tactic_details() -> void:
	state.tactic_choice_cost = null
	state.tactic_choice_effect = ""
	if choice_ids == null or choice_selection < 0 or choice_selection >= choice_ids.size():
		return
	var id: int = choice_ids[choice_selection]
	if id == SPECIAL_TACTIC_CHOICE:
		state.tactic_choice_effect = "查看其余计策，制敌或支援友军。"
	elif id == FORMATION_CHOICE:
		state.tactic_choice_effect = "选择阵型，改变全军站位和攻防。"
	elif id >= 0 and state.tactic_menu_stage == BattleTacticMenuStage.FORMATION:
		state.tactic_choice_cost = FormationRules.cost(id)
		state.tactic_choice_effect = BattleTacticText.FORMATIONS.get(id, "")
	elif id >= 0:
		var tactic = database.tactic(id)
		if tactic != null:
			state.tactic_choice_cost = tactic.sp_cost
			var targeting: bool = state.phase != BattlePhase.CHOICE_LIST
			var count: int = engine.living_unit_count(0 if target_allied else 1) if targeting and target_group else 0
			state.tactic_choice_effect = BattleTacticText.description(tactic, engine.allies[actor],
				targeting, can_target_group, count)


func tick(delta_time: float, direction: int, confirm: bool, cancel: bool, confirm_held: bool) -> void:
	# Preserve the existing direct-tick API. Runtime supplies the
	# actual controller edge mask separately; repeated menu direction
	# values are never treated as new source controller presses.
	tick_with_source_buttons(delta_time, direction, confirm, cancel, confirm_held,
		(0x80 if confirm else 0) | (0x40 if cancel else 0))


func tick_with_source_buttons(delta_time: float, direction: int, confirm: bool, cancel: bool,
		confirm_held: bool, fresh_buttons: int, held_source_buttons: int = -1) -> void:
	# 总攻会推进多个动作帧，飘字仍按实际显示时间跳动。
	state.advance_hit_numbers(delta_time)
	# Existing callers cannot distinguish a held hardwareSTART from
	# their confirm alias. The runtime uses the explicit raw overload.
	if held_source_buttons < 0:
		held_source_buttons = ((0x80 if (confirm_held or confirm) else 0) | (0x40 if cancel else 0))
	# 总攻按原节拍连续推进，跨过动作边界时保留命中、音效和回合结算。
	# 同一次按键只交给第一步，弹出对话或回到指令菜单就停止加速。
	var fast := delta_time > 0.0 and _total_attack_in_motion()
	_tick_step(delta_time, direction, confirm, cancel, confirm_held, fresh_buttons, held_source_buttons)
	if fast:
		for step in range(1, BattleAttackAnimation.TOTAL_ATTACK_SPEED):
			if not _total_attack_in_motion():
				break
			_tick_step(delta_time, -1, false, false, confirm_held, 0, held_source_buttons)


func _total_attack_in_motion() -> bool:
	return auto_attack and not yes_no and not source_message_wait and source_notice_hold_frames == 0 \
		and state.group_cast == null \
		and (state.phase == BattlePhase.ACTION or state.phase == BattlePhase.FIELD)


func _tick_step(delta_time: float, direction: int, confirm: bool, cancel: bool,
		confirm_held: bool, fresh_buttons: int, held_source_buttons: int) -> void:
	if opening_enemy_surprise_delay:
		opening_delay_time += maxf(0.0, delta_time) * 60.0
		if opening_delay_time >= 30:
			opening_enemy_surprise_delay = false
			capture_army_state()
			begin_result(engine.advance_enemy_surprise_round())
		return
	if auto_attack:
		total_attack_walk_time = fmod(total_attack_walk_time + maxf(0.0, delta_time) * 60.0, 16.0)
		state.animation_frame = int(total_attack_walk_time)
	if state.phase == BattlePhase.MESSAGE and has_more_message_pages:
		var repeat := page_hold.repeat_button(delta_time, held_source_buttons)
		if reference_message:
			fresh_buttons |= repeat
		elif repeat != 0 and state.revealed_characters >= state.message.length():
			confirm = true
	if instant_text and state.phase == BattlePhase.MESSAGE:
		held_source_buttons &= fresh_buttons
		confirm_held = confirm
	if tick_source_message_wait(delta_time, held_source_buttons):
		return
	if source_notice_hold_frames > 0:
		source_notice_hold_accumulator += maxf(0.0, delta_time) * 60.0
		var notice_ticks: int = int(source_notice_hold_accumulator)
		source_notice_hold_accumulator -= notice_ticks
		source_notice_hold_frames -= notice_ticks
		if source_notice_hold_frames <= 0:
			source_notice_hold_frames = 0
			next_event()
		return
	if state.phase == BattlePhase.OUTCOME_ANIMATION:
		# Fixed original frames. A/B and held A never accelerate it.
		outcome_animation_time += maxf(0.0, delta_time) * 60.0
		state.outcome_frame = mini(outcome_animation_duration - 1, int(outcome_animation_time))
		if outcome_animation_time >= outcome_animation_duration:
			state.outcome_frame = maxi(0, outcome_animation_duration - 1)
			state.phase = BattlePhase.FIELD
			var finished = outcome_animation_complete
			outcome_animation_complete = null
			if finished != null:
				finished.call()
		return
	if yes_no:
		yes_no_accumulator += maxf(0.0, delta_time) * 60.0
		var yes_ticks: int = int(yes_no_accumulator)
		yes_no_accumulator -= yes_ticks
		yes_no_ticks += yes_ticks
		if direction == 0 or direction == 2:
			selection = selection ^ 1
			if cursor_moved != null:
				cursor_moved.call()
		if confirm or cancel:
			var answer: bool = not cancel and selection == 0
			# CDD7 calls CCA7 for either exit and redraws bright7A,
			# regardless of the active menu's16/16 blink phase.
			retained_yes_no_menu = true
			retained_yes_no_cursor = selection
			yes_no = false
			if confirm:
				if confirmed != null:
					confirmed.call()
			else:
				if canceled != null:
					canceled.call()
			begin_result(engine.answer_interaction(answer, can_recruit == null or can_recruit.call()))
		return
	if state.phase == BattlePhase.MESSAGE:
		if auto_attack and cancel:
			cancel_auto = true
		if tick_reference_message(delta_time, confirm, cancel, fresh_buttons, held_source_buttons):
			return
		text_time += delta_time
		reveal_glyphs()
		if state.formation_lead_frame >= 0:
			# The original formation declaration runs through before the officers move.
			if text_time * 60.0 + 0.001 >= automatic_message_duration * 60.0 + 2.0:
				continue_message()
			return
		# B05D -> D442 after15F accepts fresh A/B or any direction,
		# excluding START/SELECT. It does not consume a held button
		# or ReadDirection's repeat value at the final-page wait.
		if fresh_field_message_wait and message_pages.size() == 0 \
				and state.revealed_characters >= state.message.length():
			if (fresh_buttons & DialogueWaitRules.FIELD_MASK) != 0:
				continue_message()
			return
		if confirm or cancel:
			continue_message()
		elif scripted_message and message_pages.size() == 0 \
				and state.revealed_characters >= state.message.length() \
				and (not instant_text or script_wait_for_confirmation or text_time >= automatic_message_duration) \
				and (not script_wait_for_confirmation or script_accept_held_confirmation and confirm_held):
			continue_message()
		elif automatic_message and state.revealed_characters >= state.message.length() \
				and text_time >= automatic_message_duration + 0.25:
			continue_message()
		return
	if state.phase == BattlePhase.FORMATION_GATE:
		text_time += maxf(0.0, delta_time)
		if not state.gate_cursor_ready:
			_update_gate_prompt(int(text_time * 60.0 + 0.001))
		if not state.gate_cursor_ready:
			return
		if direction == 0 or direction == 2:
			move_target(-1 if direction == 0 else 1)
			if cursor_moved != null:
				cursor_moved.call()
		if cancel:
			if canceled != null:
				canceled.call()
			show_command()
		elif confirm:
			if confirmed != null:
				confirmed.call()
			queue_battle_formation(FormationRules.FormationId.BAGUA, target)
		return
	if state.phase == BattlePhase.FORMATION_GATE_HANDOFF:
		gate_handoff_time += maxf(0.0, delta_time) * 60.0
		state.gate_handoff_frame = int(gate_handoff_time + 0.001)
		if state.gate_handoff_frame >= BattleView.gate_handoff_frames(state.gate_handoff_next_actor >= 0):
			if actor >= engine.allies.size():
				start_round(false)
			else:
				show_command()
		return
	if state.phase == BattlePhase.FORMATION_ADVANCE:
		formation_move_time += maxf(0.0, delta_time) * 60.0
		state.formation_lead_frame = mini(BattleAttackAnimation.STEP_FRAMES, int(formation_move_time + 0.001))
		if state.formation_lead_frame >= BattleAttackAnimation.STEP_FRAMES:
			show_formation_declaration()
		return
	if state.attack_return_frame >= 0:
		attack_return_time += maxf(0.0, delta_time) * 60.0
		state.attack_return_frame = int(attack_return_time + 0.001)
		if state.attack_return_frame >= BattleAttackAnimation.STEP_FRAMES:
			next_event()
		return
	if state.phase == BattlePhase.ACTION:
		if cancel and auto_attack:
			cancel_auto = true
		if state.action.has_formation_change:
			formation_move_time += maxf(0.0, delta_time) * 60.0
			state.formation_move_frame = mini(state.formation_move_frames, int(formation_move_time + 0.001))
			if state.formation_move_frame >= state.formation_move_frames:
				apply_impact()
				finish_action()
			return
		var weapon_frames: int = state.attack_weapon_frames
		var previous_action_time: float = action_time
		if state.group_cast != null:
			# 长按确认也保持群体施计的间距，音效与画面共用同一时钟。
			action_time += delta_time
			_tick_group_cast(state.group_cast)
			return
		action_time += delta_time * (2.0 if (confirm_held and not auto_attack and weapon_frames == 0) else 1.0)
		var physical_attack: bool = state.action != null and state.action.kind == BattleTypes.BattleActionKind.ATTACK
		var tactic = null
		if state.action != null and state.action.kind == BattleTypes.BattleActionKind.TACTIC \
				and not state.action.failed:
			tactic = database.tactic(state.action.data_id)
		var frames: int = BattleAttackAnimation.duration(auto_attack, weapon_frames) if physical_attack \
			else BattleTacticEffects.duration(tactic, tactic == null)
		var duration: float = frames / 60.0
		state.action_progress = minf(1.0, action_time / duration)
		# 用武器首帧作音效触点，跨帧推进时也只触发一次。
		if physical_attack and not auto_attack and not state.action.physical_gate_blocked \
				and action_started != null and previous_action_time * 60.0 + 0.001 < BattleAttackAnimation.STEP_FRAMES \
				and BattleAttackAnimation.frame_at(false, state.action_progress, weapon_frames) >= BattleAttackAnimation.STEP_FRAMES:
			action_started.call(state.action)
		if tactic != null and state.action.target_index >= 0:
			var cue_time: float = SequelTacticAudio.target_frame(tactic.id) / 60.0
			if previous_action_time < cue_time and action_time >= cue_time:
				emit_tactic_sound(SequelTacticAudio.target(tactic.id))
		if state.action.physical_gate_blocked:
			if auto_attack:
				next_event()
			elif BattleAttackAnimation.frame_at(false, state.action_progress) >= BattleAttackAnimation.STEP_FRAMES:
				finish_target()
			return
		var reached_impact: bool
		if physical_attack:
			reached_impact = BattleAttackAnimation.hit_age(auto_attack,
				BattleAttackAnimation.frame_at(auto_attack, state.action_progress, weapon_frames),
				weapon_frames) >= 0
		else:
			reached_impact = BattleTacticEffects.reached_impact(tactic, state.action_progress)
		if state.action.physical_miss and reached_impact:
			finish_action()
			return
		if not impact_applied and reached_impact:
			apply_impact()
		var caster_in_front: bool = not auto_attack and state.action.kind == BattleTypes.BattleActionKind.TACTIC
		var end_frame: int = frames - BattleTacticEffects.APPROACH_TICKS if caster_in_front else frames
		if BattleTacticEffects.frame_at(state.action_progress, frames) >= end_frame:
			apply_impact()
			finish_action()
		return
	if commandless_round_pending:
		commandless_round_pending = false
		start_round(false)
		return
	if state.total_attack_return_frame >= 0:
		total_attack_advance_time += maxf(0.0, delta_time) * 60.0
		state.total_attack_return_frame = int(total_attack_advance_time + 0.001)
		if state.total_attack_return_frame >= total_attack_return_frames:
			begin_commands()
		return
	if auto_next_frame:
		if cancel:
			cancel_auto = true
		if state.total_attack_advance_frame < state.total_attack_advance_frames:
			total_attack_advance_time += maxf(0.0, delta_time) * 60.0
			state.total_attack_advance_frame = mini(state.total_attack_advance_frames,
				int(total_attack_advance_time + 0.001))
			if state.total_attack_advance_frame < state.total_attack_advance_frames:
				return
		auto_next_frame = false
		start_round(true)
		return
	if state.phase == BattlePhase.STATISTICS:
		if confirm or cancel:
			state.phase = BattlePhase.ENEMY_TARGET
			if canceled != null:
				canceled.call()
		elif direction == 1 or direction == 3:
			move_target(1 if direction == 1 else -1)
			state.stats_index = target
		return
	if state.phase == BattlePhase.ENEMY_TARGET or state.phase == BattlePhase.ALLY_TARGET:
		if direction >= 0:
			if can_target_group and (direction == 1 or direction == 3):
				target_group = not target_group
			elif not target_group:
				move_target(-1 if (direction == 0 or direction == 3) else 1)
			if cursor_moved != null:
				cursor_moved.call()
		if cancel:
			if canceled != null:
				canceled.call()
			if choices != null:
				show_choices()
			else:
				show_command()
		elif confirm:
			if confirmed != null:
				confirmed.call()
			if statistics_target:
				state.phase = BattlePhase.STATISTICS
				state.stats_side = 1
				state.stats_index = target
			else:
				if target_action == BattleTypes.BattleActionKind.TACTIC and not target_group:
					var reason: String = engine.tactic_target_error(database.tactic(data_id), target)
					if not reason.is_empty():
						var resume_phase: int = state.phase
						show_message(reason, -1, func(): state.phase = resume_phase)
						return
				queue(BattleTypes.BattleCommand.new(target_action,
					BattleTypes.BattleCommand.ALL_TARGETS if target_group else target, data_id))
		return
	if state.phase == BattlePhase.CHOICE_LIST:
		if direction >= 0:
			move_choice(direction)
			if cursor_moved != null:
				cursor_moved.call()
		if (confirm or cancel) and GameplaySettings.input_memory() and choice_selection < choice_ids.size():
			_last_choice[_choice_key()] = choice_ids[choice_selection]
		if cancel:
			if canceled != null:
				canceled.call()
			back_from_battle_choice()
		elif confirm and choices != null and choice_selection < choice_ids.size() \
				and can_choose(choice_ids[choice_selection]):
			if confirmed != null:
				confirmed.call()
			data_id = choice_ids[choice_selection]
			statistics_target = false
			if is_tactic_choice:
				if state.tactic_menu_stage == BattleTacticMenuStage.FORMATION:
					confirm_battle_formation(data_id)
					return
				if data_id == SPECIAL_TACTIC_CHOICE:
					show_battle_tactics(BattleTacticMenuStage.SPECIAL)
					return
				if data_id == FORMATION_CHOICE:
					show_battle_formations()
					return
				var choice_tactic = database.tactic(data_id)
				var problem: String = engine.tactic_cast_error(0, choice_tactic, engine.command_strategy_points)
				if not problem.is_empty():
					show_tactic_choice_error(-1, problem, show_choices)
					return
				if choice_tactic.sanguowai_id == 0x34:
					show_revival_target(BattleTypes.BattleActionKind.TACTIC)
				elif choice_tactic.cursor_attribute == 0:
					queue(BattleTypes.BattleCommand.tactic(data_id, 0))
				else:
					show_target(BattleTypes.BattleActionKind.TACTIC, choice_tactic.cursor_attribute == 1, false)
			elif engine.zuo_ci_stage > 0 and not ZuoCiTrial.item_error(engine.zuo_ci_stage, data_id).is_empty():
				show_message(ZuoCiTrial.item_error(engine.zuo_ci_stage, data_id), -1, show_command)
			elif OfficerLoot.is_book(data_id):
				queue(BattleTypes.BattleCommand.item(data_id, BattleTypes.BattleCommand.ALL_TARGETS))
			elif data_id == SupplementalItems.TACTICS_PILL:
				queue(BattleTypes.BattleCommand.item(data_id, -1))
			elif data_id == SupplementalItems.CAMPING_TENT:
				show_message("此道具只能在野外使用。", -1, show_command)
			elif data_id == 0x30:
				show_revival_target(BattleTypes.BattleActionKind.ITEM)
			else:
				show_target(BattleTypes.BattleActionKind.ITEM,
					data_id != 0x19 and data_id != OfficerLoot.CRITICAL_STONE \
					and not (data_id >= 0x35 and data_id <= 0x38), false)
		return
	if not is_command:
		return
	var first: bool = state.phase == BattlePhase.FIRST_COMMAND
	if direction >= 0:
		selection = BattleView.move_command_selection(selection, direction, first)
		if cursor_moved != null:
			cursor_moved.call()
	if not confirm and not cancel:
		return
	var command: int = selection if first else UNIT_COMMAND_ACTIONS[selection]
	if GameplaySettings.input_memory():
		_last_command[engine.allies[actor].id] = command
	if cancel:
		if actor > first_actor:
			# do { actor--; } while (actor > firstActor && !CanReceiveCommand(actor));
			actor -= 1
			while actor > first_actor and not can_receive_command(actor):
				actor -= 1
		if canceled != null:
			canceled.call()
		show_command()
		return
	if confirmed != null:
		confirmed.call()
	if command in [0, 1] and engine.zuo_ci_stage == ZuoCiTrial.NO_ATTACK:
		show_message(ZuoCiTrial.ATTACK_BAN, -1, show_command)
		return
	if command == 2 and engine.zuo_ci_stage == ZuoCiTrial.NO_TACTICS:
		show_message(ZuoCiTrial.TACTIC_BAN, -1, show_command)
		return
	match command:
		0:
			choices = null
			data_id = 0
			statistics_target = false
			show_target(BattleTypes.BattleActionKind.ATTACK, false, false)
		1:
			begin_total_attack()
		2:
			open_tactics()
		3:
			if engine.zuo_ci_stage == 0 and FormationRules.blocks_retreat(engine.formation(0)):
				show_tactic_choice_error(-1, "背水阵中不能撤退。")
			else:
				engine.queue_command(first_actor, BattleTypes.BattleCommand.retreat())
				start_round(false)
		4:
			queue(BattleTypes.BattleCommand.defend())
		5:
			choices = null
			statistics_target = true
			show_target(BattleTypes.BattleActionKind.ATTACK, false, false)
		6:
			open_items()


func begin_total_attack() -> void:
	if not is_command:
		return
	auto_attack = true
	cancel_auto = false
	choices = null
	state.choices = null
	state.total_attack = true
	total_attack_advance_time = 0.0
	state.total_attack_advance_frame = 0
	total_attack_walk_time = 0.0
	state.animation_frame = 0
	state.total_attack_lead_actor = actor
	state.total_attack_advance_frames = BattleAttackAnimation.STEP_FRAMES + maxi(
		total_attack_travel_frames(0), total_attack_travel_frames(1))
	state.phase = BattlePhase.FIELD
	auto_next_frame = true


func total_attack_travel_frames(side: int) -> int:
	var formation: int = state.allied_formation if side == 0 else state.enemy_formation
	return FormationPresentationRules.total_attack_ticks(formation, army_mask(side))


func begin_total_attack_return() -> void:
	total_attack_advance_time = 0.0
	state.total_attack_return_frame = 0
	state.total_attack_allied_return_frames = total_attack_travel_frames(0)
	total_attack_return_frames = state.total_attack_allied_return_frames + total_attack_travel_frames(1)


func begin_commands() -> void:
	capture_formation_state()
	cancel_source_message_wait()
	cancel_reference_message()
	clear_source_yes_no_menu()
	source_notice_hold_frames = 0
	source_notice_hold_accumulator = 0.0
	state.hide_army = false
	auto_attack = false
	state.total_attack = false
	cancel_auto = false
	auto_next_frame = false
	commandless_round_pending = false
	state.hold_attack_position = false
	state.attack_return_frame = -1
	state.total_attack_return_frame = -1
	state.formation_lead_frame = -1
	actor = 0
	while actor < engine.allies.size() and not can_receive_command(actor):
		actor += 1
	first_actor = actor
	if actor >= engine.allies.size():
		if engine.outcome != BattleTypes.BattleOutcome.ONGOING:
			finish_outcome()
			return
		# 9D69-9D81 skips status-bound officers, not the battle.
		# Defer to the next Tick instead of recursively resolving
		# repeated rounds when neither army produces visible events.
		commandless_round_pending = true
		state.phase = BattlePhase.FIELD
		return
	show_command()


func can_receive_command(index: int) -> bool:
	var unit = engine.allies[index]
	return engine.can_command_officer(0, index) and unit.suspicion_turns <= 0 and unit.confusion_turns <= 0


func show_command() -> void:
	engine.clear_queued_command(actor)
	choices = null
	state.choices = null
	selection = 0
	if GameplaySettings.input_memory():
		var command: int = _last_command.get(engine.allies[actor].id, 0)
		selection = command if actor == first_actor else maxi(0, UNIT_COMMAND_ACTIONS.find(command))
	statistics_target = false
	available_battle_tactics = null
	state.tactic_menu_stage = BattleTacticMenuStage.NONE
	state.action = null
	state.message = ""
	state.retain_command_menu = false
	state.phase = BattlePhase.FIRST_COMMAND if actor == first_actor else BattlePhase.COMMAND


func queue(command, gate_handoff: bool = false) -> void:
	var acting_officer: int = actor
	engine.queue_command(actor, command)
	actor += 1
	while actor < engine.allies.size() and not can_receive_command(actor):
		actor += 1
	if gate_handoff:
		state.gate_handoff_actor = acting_officer
		state.gate_handoff_next_actor = actor if actor < engine.allies.size() else -1
		state.gate_handoff_frame = 0
		gate_handoff_time = 0.0
		state.tactic_menu_stage = BattleTacticMenuStage.NONE
		state.phase = BattlePhase.FORMATION_GATE_HANDOFF
		return
	if actor >= engine.allies.size():
		start_round(false)
	else:
		show_command()


func show_revival_target(action: int) -> void:
	for unit in engine.allies:
		if unit.is_alive or unit.has_fled:
			continue
		show_target(action, true, true, true)
		return
	show_message("没有需要招魂的武将。", -1, show_choices)


func show_target(action: int, allied: bool, allow_dead: bool, only_dead: bool = false) -> void:
	target_action = action
	target_allied = allied
	allow_dead_target = allow_dead
	only_dead_target = only_dead
	target = 0
	var units = engine.allies if allied else engine.enemies
	var living: int = 0
	for unit in units:
		if unit.is_alive:
			living += 1
	var group_source: int = 0
	var group_tactic = database.tactic(data_id)
	if group_tactic != null:
		group_source = group_tactic.sanguowai_id
	can_target_group = action == BattleTypes.BattleActionKind.TACTIC and living > 1 \
		and SanguowaiTactics.group_selectable(group_source)
	target_group = false
	while target < units.size() - 1 and not is_selectable_target(units[target]):
		target += 1
	state.phase = BattlePhase.ALLY_TARGET if allied else BattlePhase.ENEMY_TARGET
	state.choices = choices
	state.retain_command_menu = statistics_target or (action == BattleTypes.BattleActionKind.ATTACK and choices == null)
	state.first_command_menu = actor == first_actor


func move_target(delta: int) -> void:
	var units = engine.allies if target_allied else engine.enemies
	for i in range(units.size()):
		target = (target + delta + units.size()) % units.size()
		if is_selectable_target(units[target]):
			return


func is_selectable_target(unit) -> bool:
	return (not unit.is_alive and not unit.has_fled) if only_dead_target else (allow_dead_target or unit.is_alive)


func open_tactics() -> void:
	if not engine.has_living_allied_strategist:
		show_message("请先任命军师。" if engine.allied_strategist_id < 0 else "军师已败退。", -1, show_command)
		return
	available_battle_tactics = []
	main_tactic_ids = [EMPTY_TACTIC_CHOICE, EMPTY_TACTIC_CHOICE, EMPTY_TACTIC_CHOICE, EMPTY_TACTIC_CHOICE,
		SPECIAL_TACTIC_CHOICE, FORMATION_CHOICE]
	for id in engine.available_tactic_ids(0, actor):
		var tactic = database.tactic(id)
		if tactic == null:
			continue
		var slot: int = tactic_shortcut_slot(tactic)
		if slot >= 0 and main_tactic_ids[slot] == EMPTY_TACTIC_CHOICE:
			main_tactic_ids[slot] = id
		else:
			available_battle_tactics.append(tactic)
	show_battle_tactics(BattleTacticMenuStage.MAIN)


static func tactic_shortcut_slot(tactic) -> int:
	return tactic.category if tactic.category >= 0 and tactic.category < 4 else -1


func show_battle_tactics(stage: int) -> void:
	state.tactic_menu_stage = stage
	if stage == BattleTacticMenuStage.MAIN:
		choice_ids = main_tactic_ids
		choices = []
		choices.resize(choice_ids.size())
		for i in range(choices.size()):
			match choice_ids[i]:
				SPECIAL_TACTIC_CHOICE:
					choices[i] = "计策"
				FORMATION_CHOICE:
					choices[i] = "阵型"
				EMPTY_TACTIC_CHOICE:
					choices[i] = ""
				_:
					var tactic = database.tactic(choice_ids[i])
					choices[i] = tactic.name if tactic != null else null
	else:
		choice_ids = []
		choice_ids.resize(available_battle_tactics.size())
		choices = []
		choices.resize(available_battle_tactics.size())
		for i in range(choices.size()):
			var tactic = available_battle_tactics[i]
			choice_ids[i] = tactic.id
			choices[i] = tactic.name
	show_choices()


func back_from_battle_choice() -> void:
	match state.tactic_menu_stage:
		BattleTacticMenuStage.SPECIAL, BattleTacticMenuStage.FORMATION:
			show_battle_tactics(BattleTacticMenuStage.MAIN)
		_:
			show_command()


func show_battle_formations() -> void:
	if not engine.has_living_allied_strategist:
		show_message("请先任命军师。" if engine.allied_strategist_id < 0 else "军师已败退。", -1, show_command)
		return
	var labels: Array = []
	var ids: Array[int] = []
	for formation in FormationRules.MENU_ORDER:
		if not engine.knows_formation(0, formation):
			continue
		ids.append(int(formation))
		labels.append(FormationRules.name(formation))
	state.tactic_menu_stage = BattleTacticMenuStage.FORMATION
	choices = labels
	choice_ids = ids
	show_choices()


func confirm_battle_formation(id: int) -> void:
	var formation: int = id
	if formation != FormationRules.FormationId.BAGUA:
		queue_battle_formation(formation, -1)
		return
	var error = engine.formation_error(0, actor, formation, 0)
	if error != null:
		show_tactic_choice_error(-1, error, show_choices)
		return
	choices = null
	choice_ids = null
	state.formation_choice_ids = null
	state.formation_choices_enabled = null
	show_target(BattleTypes.BattleActionKind.FORMATION, true, false)
	state.tactic_menu_stage = BattleTacticMenuStage.FORMATION_GATE
	state.phase = BattlePhase.FORMATION_GATE
	state.message = "谁的部队在正面"
	state.speaker_id = engine.allies[actor].id
	state.message_side = 0
	state.revealed_characters = 0
	_update_gate_prompt(0)
	text_time = 0.0


func _update_gate_prompt(frame: int) -> void:
	var tiles: int = state.message.length() * 2
	var tile_frames := _text_speed_raw + 1
	var ready_at := 7 + tiles * tile_frames
	state.gate_prompt_frame = ready_at if instant_text else frame
	state.gate_cursor_ready = state.gate_prompt_frame >= ready_at
	@warning_ignore("integer_division")
	state.gate_prompt_tiles = 0 if state.gate_prompt_frame < 8 else mini(tiles,
			1 + (state.gate_prompt_frame - 8) / tile_frames)
	var revealed: int = (state.gate_prompt_tiles + 1) >> 1
	if not instant_text and revealed > state.revealed_characters and text_glyph_revealed != null:
		text_glyph_revealed.call()
	state.revealed_characters = revealed


func queue_battle_formation(id: int, gate: int) -> void:
	var error = engine.formation_error(0, actor, id, gate)
	if error != null:
		show_tactic_choice_error(-1, error, show_command if gate >= 0 else show_choices)
		return
	if id == FormationRules.FormationId.BAGUA and engine.confirm_active_bagua_gate(gate):
		state.allied_formation_gate = gate
	queue(BattleTypes.BattleCommand.change_formation(id, gate), gate >= 0)


func show_tactic_choice_error(dialogue_id: int, fallback: String, dismissed: Callable = Callable()) -> void:
	var dialogue = database.dialogue(dialogue_id)
	var text = dialogue.text if dialogue != null else fallback
	var finish = dismissed if dismissed.is_valid() else show_command
	show_message(text, -1, finish)


func can_choose(id: int) -> bool:
	return id >= 0 or (is_tactic_choice and (id == SPECIAL_TACTIC_CHOICE or id == FORMATION_CHOICE))


func open_items() -> void:
	var inventory = engine.allies[actor].inventory
	if inventory.size() == 0:
		var dialogue = database.dialogue(0x009)
		show_message(dialogue.text if dialogue != null else "没有持有道具。", -1, show_command)
		return
	choices = []
	choices.resize(8)
	choice_ids = [-1, -1, -1, -1, -1, -1, -1, -1]
	state.tactic_menu_stage = BattleTacticMenuStage.NONE
	for i in range(mini(8, inventory.size())):
		var id: int = inventory[i]
		choice_ids[i] = id
		var item = database.item(id)
		choices[i] = item.name + engine.allies[actor].quantity_suffix(id) if item != null else ""
	show_choices()


func _choice_key() -> Vector2i:
	return Vector2i(engine.allies[actor].id, state.tactic_menu_stage)


func show_choices() -> void:
	state.phase = BattlePhase.CHOICE_LIST
	state.choices = choices
	var rows: int
	if is_tactic_choice:
		@warning_ignore("integer_division")
		rows = maxi(1, (choices.size() + 1) / 2)
	else:
		rows = 4
	state.choice_rows = rows
	state.choice_columns = 2
	state.tactic_choice_points = engine.command_strategy_points if is_tactic_choice else 0
	state.choice_title = null
	state.formation_choice_ids = choice_ids if state.tactic_menu_stage == BattleTacticMenuStage.FORMATION else null
	state.formation_choices_enabled = null
	if state.formation_choice_ids != null:
		var enabled: Array[bool] = []
		enabled.resize(choice_ids.size())
		for i in range(enabled.size()):
			enabled[i] = choice_ids[i] < 0 or engine.formation_error(0, actor, choice_ids[i]) == null
		state.formation_choices_enabled = enabled
	elif is_tactic_choice:
		var enabled: Array[bool] = []
		for id in choice_ids:
			enabled.append(id < 0 or engine.tactic_cast_error(0, database.tactic(id), state.tactic_choice_points).is_empty())
		state.formation_choices_enabled = enabled
	if GameplaySettings.input_memory():
		var remembered: int = _last_choice.get(_choice_key(), EMPTY_TACTIC_CHOICE)
		var position: int = choice_ids.find(remembered)
		if position >= 0 and can_choose(remembered):
			choice_selection = position
			return
	choice_selection = 0
	while choice_selection < choice_ids.size() - 1 and not can_choose(choice_ids[choice_selection]):
		choice_selection += 1


func move_choice(direction: int) -> void:
	if choices.size() == 0:
		return
	if is_tactic_choice:
		if direction == 0 or direction == 2:
			var rows: int = state.choice_rows
			var row: int
			@warning_ignore("integer_division")
			row = choice_selection / 2
			var column: int = choice_selection % 2
			for i in range(rows):
				row = (row + (rows - 1 if direction == 0 else 1)) % rows
				var candidate: int = mini(choices.size() - 1, row * 2 + column)
				if not can_choose(choice_ids[candidate]):
					continue
				choice_selection = candidate
				break
		elif (choice_selection ^ 1) < choices.size() and can_choose(choice_ids[choice_selection ^ 1]):
			choice_selection = choice_selection ^ 1
		return
	var delta: int = -2 if direction == 0 else (2 if direction == 2 else (-1 if direction == 3 else 1))
	for i in range(choices.size()):
		choice_selection = (choice_selection + delta + choices.size()) % choices.size()
		if choice_ids[choice_selection] >= 0:
			return


func start_round(total_attack: bool) -> void:
	capture_army_state()
	choices = null
	state.choices = null
	begin_result(engine.auto_attack_round() if total_attack else engine.advance_round())


func begin_result(result) -> void:
	current_result = result
	if result.outcome == BattleTypes.BattleOutcome.ESCAPED:
		for action in result.events:
			if action.kind == BattleTypes.BattleActionKind.RETREAT and action.data_id == 0x2E:
				ordinary_retreat_succeeded = true
	if resolved != null:
		resolved.call(result)
	for action in result.events:
		events.push_back(action)
	next_event()


func next_event() -> void:
	state.group_cast = null
	state.hold_attack_position = false
	state.attack_return_frame = -1
	state.formation_lead_frame = -1
	if events.size() == 0:
		state.action = null
		state.message = ""
		state.phase = BattlePhase.FIELD
		if engine.pending_interaction != null:
			var interaction = engine.pending_interaction
			# 8A63/8A7F callC99F after printing: no extra body A.
			show_known_automatic_message(interaction.dialogue_id, interaction.prompt,
				interaction.speaker_id, 1, begin_source_yes_no_menu)
		elif engine.outcome != BattleTypes.BattleOutcome.ONGOING:
			finish_outcome()
		elif auto_attack:
			if cancel_auto:
				begin_total_attack_return()
			else:
				auto_next_frame = true
		else:
			begin_commands()
		return
	if events[0].group_event_count > 0:
		state.group_cast = BattleTacticEffects.GroupCast.new(events, database)
		state.action = state.group_cast.targets[0]
	else:
		state.action = events.pop_front()
	state.retain_command_menu = false
	state.hold_attack_position = state.action.continues_strike and not auto_attack
	show_formation_event(state.action)
	if state.action.kind == BattleTypes.BattleActionKind.NOTICE:
		if state.action.has_target_life:
			impact_applied = false
			apply_impact()
			# 总攻仍同步兵力和复活状态，回合末不插入额外对话打断取消流程。
			if auto_attack:
				next_event()
				return
		show_notice(state.action)
		return
	if state.action.kind != BattleTypes.BattleActionKind.ITEM or state.action.data_id != 0x19:
		clear_source_yes_no_menu()
	if not auto_attack and state.action.kind == BattleTypes.BattleActionKind.FORMATION \
			and state.action.has_formation_change:
		formation_move_time = 0.0
		state.formation_lead_frame = 0
		state.phase = BattlePhase.FORMATION_ADVANCE
		state.message = ""
		return
	if not auto_attack:
		if state.action.continues_strike:
			state.message = ""
			begin_action()
			return
		var units = engine.allies if state.action.side == 0 else engine.enemies
		var speaker = units[state.action.actor_index] \
			if state.action.actor_index >= 0 and state.action.actor_index < units.size() else null
		if state.action.forced_attack_tactic != 0:
			var cause = database.tactic(state.action.forced_attack_tactic)
			var victim = units[state.action.target_index]
			show_automatic_message("%s受%s影响，转而攻击%s！" % [speaker.name, cause.name, victim.name],
				speaker.id, state.action.side, begin_action)
		elif state.action.kind == BattleTypes.BattleActionKind.ATTACK:
			var declaration_id: int = state.action.attack_declaration_dialogue_id \
				if state.action.attack_declaration_dialogue_id >= 0 else 0x32
			var dialogue = database.dialogue(declaration_id)
			var declaration = dialogue.text if dialogue != null else "<F5>的攻击"
			show_automatic_message(strip(declaration.replace("<F5>", speaker.name if speaker != null else "")),
				speaker.id if speaker != null else -1, state.action.side, begin_action)
		elif state.group_cast != null:
			var caster: String = "左慈" if speaker == null else speaker.name
			var tactic = database.tactic(state.action.data_id)
			var summary := BattleTacticText.group_result(state.group_cast, tactic.category == 3)
			show_automatic_message("%s使用%s。\n%s" % [caster, tactic.name, summary],
				speaker.id if speaker != null else -1, state.action.side, begin_action)
		elif state.action.kind == BattleTypes.BattleActionKind.TACTIC:
			var notice := format_event(state.action)
			# 有演出的单体计策在命中后再报实际结果，其他计策同框读完。
			var tactic = action_tactic_with_visual()
			if tactic != null:
				var target_unit = engine.units(state.action.target_side)[state.action.target_index]
				notice = "%s对%s使用%s。" % [speaker.name, target_unit.name, tactic.name]
			show_automatic_message(notice,
				speaker.id if speaker != null else -1, state.action.side, begin_action)
		elif state.action.source_dialogue_id >= 0:
			show_known_automatic_message(state.action.source_dialogue_id, format_event(state.action),
				-1, state.action.side, begin_action)
		else:
			show_automatic_message(format_event(state.action), -1, state.action.side, begin_action)
	else:
		begin_action()


func show_formation_declaration() -> void:
	var action = state.action
	var officer = (engine.allies if action.side == 0 else engine.enemies)[action.actor_index]
	var declaration: String = officer.name + "军散开了" if action.active_formation == FormationRules.FormationId.SCATTER \
		else officer.name + "设置了\n" + FormationRules.name(action.active_formation)
	show_automatic_message(declaration, officer.id, action.side, begin_action)


func begin_action() -> void:
	clear_source_yes_no_menu()
	var start_in_front: bool = state.hold_attack_position
	state.hold_attack_position = false
	state.attack_weapon_frames = attack_weapon_frames(state.action)
	if state.action.has_formation_change:
		var side: int = state.action.formation_side
		state.formation_from = state.allied_formation if side == 0 else state.enemy_formation
		state.formation_move_frame = 0
		formation_move_time = 0.0
		state.formation_move_frames = 0 if auto_attack else FormationPresentationRules.transition_ticks(
			state.formation_from, state.action.active_formation, army_mask(side),
			state.action.actor_index if state.formation_lead_frame >= 0 else -1)
		set_formation_presentation(side, state.action.active_formation, state.action.formation_turns,
			state.action.formation_gate if side == 0 else -1)
	if auto_attack or (not state.action.has_formation_change
			and state.action.kind != BattleTypes.BattleActionKind.ATTACK
			and state.action.kind != BattleTypes.BattleActionKind.TACTIC):
		state.message = ""
		state.speaker_id = -1
	state.revealed_characters = state.message.length()
	state.phase = BattlePhase.ACTION
	var first_frame := 0
	state.action_progress = 0.0
	if start_in_front:
		# 连击从前进结束帧开始，避免闪回阵位。
		first_frame = BattleAttackAnimation.STEP_FRAMES
		state.action_progress = float(first_frame) / BattleAttackAnimation.duration(false, state.attack_weapon_frames)
	action_time = first_frame / 60.0
	impact_applied = false
	if action_started != null and (auto_attack or start_in_front or state.action.kind != BattleTypes.BattleActionKind.ATTACK):
		action_started.call(state.action)
	if state.action.kind == BattleTypes.BattleActionKind.TACTIC:
		emit_tactic_sound(SequelTacticAudio.cast(state.action.data_id))


func _tick_group_cast(cast: BattleTacticEffects.GroupCast) -> void:
	var previous := cast.frame
	cast.frame = floori(action_time * 60.0 + 0.001)
	var tactic = database.tactic(state.action.data_id)
	state.action_progress = minf(1.0, float(cast.frame) / BattleTacticEffects.duration(tactic, state.action.failed))
	for i in cast.targets.size():
		var event := cast.targets[i]
		var delay := cast.offsets[i]
		var start := BattleTacticEffects.APPROACH_TICKS + delay
		if i > 0 and previous < start and cast.frame >= start and action_started != null:
			action_started.call(event)
		var cue := SequelTacticAudio.target_frame(event.data_id) + delay
		if not event.failed and previous < cue and cast.frame >= cue:
			emit_tactic_sound(SequelTacticAudio.target(event.data_id))
	if previous < cast.impact_frame and cast.frame >= cast.impact_frame:
		apply_impact()
	if cast.frame >= cast.end_frame:
		if auto_attack:
			next_event()
		else:
			begin_attack_return()


func emit_tactic_sound(cue: int) -> void:
	if cue != SequelTacticAudio.SequelTacticCue.NONE:
		if tactic_sound != null:
			tactic_sound.call(cue)


func attack_weapon_frames(action) -> int:
	if action.kind != BattleTypes.BattleActionKind.ATTACK or action.physical_gate_blocked \
			or (action.failed and not action.physical_miss):
		return 0
	var units = engine.allies if action.side == 0 else engine.enemies
	if action.actor_index < 0 or action.actor_index >= units.size():
		return 0
	var unit = units[action.actor_index]
	return 0 if (action.side == 0 and unit.weapon_index <= 0) \
		else BattleAttackArt.get_shared().weapon_duration(unit)


func finish_action() -> void:
	if state.action.kind == BattleTypes.BattleActionKind.NOTICE:
		finish_notice(state.action.source_hold_frames)
	elif not auto_attack and state.action.kind == BattleTypes.BattleActionKind.ATTACK:
		state.hold_attack_position = true
		show_automatic_message(format_event(state.action), -1, state.action.side, finish_target)
	elif not auto_attack and state.action.kind == BattleTypes.BattleActionKind.TACTIC \
			and not state.action.has_formation_change:
		state.hold_attack_position = true
		if action_tactic_with_visual() != null:
			var report: String = state.action.tactic_result
			show_automatic_message(format_event(state.action) if report.is_empty() else report,
				-1, state.action.side, finish_target)
		else:
			finish_target()
	else:
		next_event()


func finish_target() -> void:
	if not events.is_empty() and events[0].continues_strike:
		next_event()
	else:
		begin_attack_return()


func show_notice(notice) -> void:
	clear_source_yes_no_menu()
	show_known_automatic_message(notice.source_dialogue_id, format_event(notice), -1, notice.side,
		begin_action if notice.has_formation_change else finish_notice.bind(notice.source_hold_frames))
	state.source_aftermath_window = true
	state.source_held_confirmation = false


func finish_notice(hold_frames: int) -> void:
	if auto_attack or hold_frames <= 0:
		next_event()
		return
	source_notice_hold_frames = hold_frames
	source_notice_hold_accumulator = 0.0


func action_tactic_with_visual():
	if state.action == null or state.action.kind != BattleTypes.BattleActionKind.TACTIC \
			or state.action.failed:
		return null
	var tactic = database.tactic(state.action.data_id)
	return tactic if BattleTacticEffects.has_visual(tactic) else null


func begin_attack_return() -> void:
	state.group_cast = null
	state.hold_attack_position = false
	state.attack_return_frame = 0
	attack_return_time = 0.0
	state.phase = BattlePhase.FIELD
	state.message = ""


func apply_impact() -> void:
	if impact_applied or state.action == null:
		return
	impact_applied = true
	if state.group_cast == null:
		_apply_target_impact(state.action)
		return
	for notice in state.group_cast.reflections:
		view.show_hit_number(state, notice.side, notice.target_index, 0, "反弹", Color("ffdb73"))
	for action in state.group_cast.targets:
		_apply_target_impact(action)


func _apply_target_impact(action: BattleTypes.BattleEvent) -> void:
	var counts = state.allied_soldiers if action.target_side == 0 else state.enemy_soldiers
	if action.amount != 0 and action.target_index >= 0 and action.target_index < counts.size():
		counts[action.target_index] = maxi(0, counts[action.target_index] - action.amount)
		if not action.failed and not action.target_left_battle:
			view.show_hit_number(state, action.target_side, action.target_index, action.amount)
	elif action.failed and state.group_cast != null:
		view.show_hit_number(state, action.target_side, action.target_index, 0, "无效", Color("f1eee5"))
	elif state.group_cast != null and action.has_target_life and database.tactic(action.data_id).category == 3:
		view.show_hit_number(state, action.target_side, action.target_index, 0, "已满", Color("9eeec4"))
	if action.target_left_battle and action.target_index >= 0 and action.target_index < counts.size():
		counts[action.target_index] = 0
	var alive = state.allied_alive if action.target_side == 0 else state.enemy_alive
	var fallen = state.allied_fallen if action.target_side == 0 else state.enemy_fallen
	var index: int = action.target_index
	if alive != null and index >= 0 and index < alive.size() \
			and (action.has_target_life or action.target_left_battle):
		var still_alive: bool = action.target_alive and not action.target_left_battle
		if still_alive or action.target_left_battle:
			state.fallen_anchors.set_entry(action.target_side, index, null)
		elif alive[index]:
			view.mark_fallen_at_impact(state, action.target_side, index)
		fallen[index] = not still_alive and not action.target_left_battle and (fallen[index] or alive[index])
		alive[index] = still_alive
	if on_impact_applied != null:
		on_impact_applied.call(action)


func finish_outcome() -> void:
	if outcome_handled:
		return
	outcome_handled = true
	auto_attack = false
	state.total_attack = false
	if engine.outcome == BattleTypes.BattleOutcome.ESCAPED and ordinary_retreat_succeeded:
		begin_outcome_animation(BattleOutcomeRules.BattleOutcomeAnimation.RETREAT,
			BattleOutcomeRules.retreat_duration(
				BattleOutcomeRules.living_order(engine.allies).size()),
			func():
				if completed != null:
					completed.call(engine.outcome))
	else:
		if completed != null:
			completed.call(engine.outcome)


## Call after003B victory text, before003D/003E reward text.
func play_victory_celebration(finished: Callable) -> void:
	begin_outcome_animation(BattleOutcomeRules.BattleOutcomeAnimation.VICTORY,
		BattleOutcomeRules.CELEBRATION_FRAMES, finished)


func play_defeat_celebration(finished: Callable) -> void:
	begin_outcome_animation(BattleOutcomeRules.BattleOutcomeAnimation.DEFEAT,
		BattleOutcomeRules.CELEBRATION_FRAMES, finished)


func begin_outcome_animation(animation: int, duration: int, finished: Callable) -> void:
	cancel_source_message_wait()
	cancel_reference_message()
	clear_source_yes_no_menu()
	source_notice_hold_frames = 0
	source_notice_hold_accumulator = 0.0
	auto_attack = false
	auto_next_frame = false
	cancel_auto = false
	yes_no = false
	state.total_attack = false
	state.action = null
	state.choices = null
	if animation == BattleOutcomeRules.BattleOutcomeAnimation.RETREAT:
		state.message = ""
	state.retain_command_menu = false
	state.outcome_animation = animation
	state.outcome_living_order = BattleOutcomeRules.living_order(
		engine.enemies if animation == BattleOutcomeRules.BattleOutcomeAnimation.DEFEAT \
		else engine.allies)
	state.outcome_frame = 0
	outcome_animation_time = 0.0
	outcome_animation_duration = duration
	outcome_animation_complete = finished
	state.phase = BattlePhase.OUTCOME_ANIMATION
	if duration <= 0:
		state.phase = BattlePhase.FIELD
		outcome_animation_complete = null
		if finished != null:
			finished.call()


func begin_source_yes_no_menu() -> void:
	# C99F/CDB3 enterCD14 with5D==0. Own this clock instead of
	# borrowing an unrelated actor/action animation frame.
	yes_no = true
	retained_yes_no_menu = false
	selection = 0
	yes_no_ticks = 0
	yes_no_accumulator = 0.0
	yes_no_last_cursor = 0
	retained_yes_no_cursor = 0
	state.phase = BattlePhase.MESSAGE


func clear_source_yes_no_menu() -> void:
	yes_no = false
	retained_yes_no_menu = false
	yes_no_ticks = 0
	yes_no_accumulator = 0.0
	yes_no_last_cursor = 0
	retained_yes_no_cursor = 0


func show_message(text: String, speaker_id: int, finished: Callable) -> void:
	automatic_message = false
	scripted_message = false
	fresh_field_message_wait = false
	state.message_side = 1
	prepare_message(text, speaker_id, finished)


# D124 uses the same FC/FD controls inside the battle window. Its
# 144px body scrolls three visible rows; a fourth row does not invent
# an input wait. Only the raw page controls enter D456.
func show_reference_message(dialogue_id: int, layout, speaker_id: int, side: int,
		caller_wait: int, completed_: Callable, automatic_completion: bool = false,
		append: bool = false) -> void:
	if layout == null:
		push_error("ArgumentNullException: layout")
		return
	var pages: Array = (layout.text if layout.text != null else "").split("\f")
	if layout.continue_pages.size() != pages.size() - 1:
		push_error("ArgumentException: Reference page controls do not match their text. (layout)")
		return
	cancel_source_message_wait()
	cancel_reference_message()
	source_notice_hold_frames = 0
	source_notice_hold_accumulator = 0.0
	automatic_message = false
	scripted_message = false
	fresh_field_message_wait = false
	message_pages.clear()
	message_complete = null
	reference_message = true
	reference_dialogue_id = dialogue_id
	reference_final_wait = DialogueWaitRules.DialogueWait.AUTOMATIC \
		if automatic_completion else caller_wait
	# 兵变等连续演出的原文以空页等待输入。整理稿停在最后一句，不再切到空白页。
	if layout.terminal_wait and reference_final_wait == DialogueWaitRules.DialogueWait.AUTOMATIC:
		reference_final_wait = DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY
	reference_message_completed = completed_
	state.speaker_id = speaker_id
	state.message_side = side
	state.source_aftermath_window = true
	var revised: bool = database.revised_dialogues.has(dialogue_id)
	for i in range(pages.size()):
		var lines: Array = wrap_text(pages[i], 144)
		# Preserve an explicitly empty final row. Wrap's ordinary
		# command-message path intentionally omits that trailing row.
		if pages[i].ends_with("\n"):
			lines.append("")
		var rows := 3 if revised else maxi(1, lines.size())
		for first in range(0, maxi(1, lines.size()), rows):
			var page := ReferenceMessagePage.new()
			page.text = "\n".join(lines.slice(first, first + rows))
			page.retain_previous = first == 0 and (append if i == 0 else layout.continue_pages[i - 1])
			reference_message_pages.push_back(page)
	next_reference_message_page()


func next_reference_message_page() -> void:
	var page = reference_message_pages.pop_front()
	var retained: String = visible_source_suffix() if page.retain_previous else ""
	if retained.length() != 0:
		retained += "\n"
	state.phase = BattlePhase.MESSAGE
	state.message = retained + page.text
	_start_message_text(retained)
	# 战果、升级和受降会在下一个阶段等确认，不再让同一页先吞掉一次按键。
	if state.post_victory_summary and reference_dialogue_id in [0x02A, 0x03D, 0x03E] \
			and database.revised_dialogues.has(reference_dialogue_id):
		automatic_message_duration = 0.0
	state.source_held_confirmation = false
	state.source_confirmation_ticks = 0


func visible_source_suffix() -> String:
	var previous: String = state.message
	var shown: int = previous.length() if state.revealed_characters < 0 \
		else clampi(state.revealed_characters, 0, previous.length())
	var lines: Array = previous.substr(0, shown).split("\n")
	var first: int = maxi(0, lines.size() - 3)
	return "\n".join(lines.slice(first, lines.size()))


func tick_reference_message(delta_time: float, confirm: bool, cancel: bool,
		fresh_buttons: int, held_source_buttons: int) -> bool:
	if not reference_message:
		return false
	text_time += maxf(0.0, delta_time)
	reveal_glyphs()
	if state.revealed_characters < state.message.length():
		return true
	if reference_message_pages.size() != 0:
		wait_source_message(next_reference_message_page)
		tick_source_message_wait(0.0, held_source_buttons)
		return true
	if reference_final_wait == DialogueWaitRules.DialogueWait.HELD_AB_WITH_DELAY:
		wait_source_message(complete_reference_message)
		tick_source_message_wait(0.0, held_source_buttons)
		return true
	# 自动战报仍留出阅读时间，手动确认的页不受出字时间限制。
	var accepted: bool = (reference_final_wait == DialogueWaitRules.DialogueWait.AUTOMATIC \
			and (not instant_text or text_time >= automatic_message_duration or confirm or cancel)) \
		or (reference_final_wait == DialogueWaitRules.DialogueWait.FRESH_AB and (fresh_buttons & DialogueWaitRules.AB_MASK) != 0) \
		or (reference_final_wait == DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON and (fresh_buttons & DialogueWaitRules.FIELD_MASK) != 0) \
		or (reference_final_wait == DialogueWaitRules.DialogueWait.LEGACY and confirm)
	if accepted:
		complete_reference_message()
	return true


func complete_reference_message() -> void:
	var done = reference_message_completed
	cancel_reference_message()
	message_complete = null
	if done != null:
		done.call()


func cancel_reference_message() -> void:
	reference_message = false
	reference_dialogue_id = -1
	reference_message_completed = null
	reference_message_pages.clear()


func show_known_automatic_message(dialogue_id: int, text: String, speaker_id: int, side: int, finished: Callable) -> void:
	var layout = null if dialogue_id < 0 else database.reference_field_layout(dialogue_id, text)
	if layout == null:
		show_automatic_message(text, speaker_id, side, finished)
	else:
		show_reference_message(dialogue_id, layout, speaker_id, side,
			DialogueWaitRules.DialogueWait.AUTOMATIC, finished)


func wait_source_message(completed_: Callable) -> void:
	if not completed_.is_valid():
		push_error("ArgumentNullException: completed")
		return
	if source_message_wait:
		push_error("InvalidOperationException: A source message wait is already active.")
		return
	if state.phase != BattlePhase.MESSAGE:
		push_error("InvalidOperationException: D456 requires the currently displayed battle message.")
		return
	# Do not call PrepareMessage: its current text, revealed prefix,
	# queued pages and glyph clock are the already printed source body.
	source_message_wait = true
	source_message_wait_accepted = false
	source_message_wait_frames = 0
	source_message_wait_accumulator = 0.0
	source_message_wait_completed = completed_
	automatic_message = false
	scripted_message = false
	fresh_field_message_wait = false
	state.source_held_confirmation = false
	state.source_confirmation_ticks = 0


func tick_source_message_wait(delta_time: float, held_source_buttons: int) -> bool:
	if not source_message_wait:
		return false
	if source_message_wait_accepted:
		source_message_wait_accumulator += maxf(0.0, delta_time) * 60.0
		var wait_ticks: int = int(source_message_wait_accumulator)
		source_message_wait_accumulator -= wait_ticks
		source_message_wait_frames -= wait_ticks
		if source_message_wait_frames <= 0:
			_finish_source_message_wait()
		return true
	if state.message != "" and state.revealed_characters < state.message.length():
		text_time += maxf(0.0, delta_time)
		reveal_glyphs()
	if state.revealed_characters < state.message.length():
		return true
	state.source_held_confirmation = true
	source_message_wait_accumulator += maxf(0.0, delta_time) * 60.0
	var prompt_ticks: int = int(source_message_wait_accumulator)
	source_message_wait_accumulator -= prompt_ticks
	state.source_confirmation_ticks += prompt_ticks
	if (held_source_buttons & DialogueWaitRules.AB_MASK) != 0:
		source_message_wait_accepted = true
		source_message_wait_frames = 0 if instant_text else DialogueWaitRules.CONFIRMATION_FRAMES
		source_message_wait_accumulator = 0.0
		state.source_held_confirmation = false
		state.source_confirmation_ticks = 0
		if source_wait_accepted != null:
			source_wait_accepted.call()
		if instant_text:
			_finish_source_message_wait()
	return true


func _finish_source_message_wait() -> void:
	var done = source_message_wait_completed
	cancel_source_message_wait()
	message_complete = null
	if done != null:
		done.call()


func cancel_source_message_wait() -> void:
	if not source_message_wait:
		return
	source_message_wait = false
	source_message_wait_accepted = false
	source_message_wait_frames = 0
	source_message_wait_accumulator = 0.0
	source_message_wait_completed = null
	state.source_held_confirmation = false
	state.source_confirmation_ticks = 0


func show_field_wait_message(text: String, speaker_id: int, finished: Callable) -> void:
	show_message(text, speaker_id, finished)
	fresh_field_message_wait = true


func show_enemy_surprise_opening(text: String) -> void:
	auto_attack = false
	auto_next_frame = false
	cancel_auto = false
	choices = null
	state.choices = null
	state.total_attack = false
	show_scripted_message(text, -1, 1, false, false, func():
		state.phase = BattlePhase.FIELD
		state.message = ""
		opening_delay_time = 0.0
		opening_enemy_surprise_delay = true)


func show_automatic_message(text: String, speaker_id: int, side: int, finished: Callable) -> void:
	automatic_message = true
	scripted_message = false
	fresh_field_message_wait = false
	state.message_side = side
	prepare_message(text, speaker_id, finished)


func show_scripted_message(text: String, speaker_id: int, side: int, wait_for_confirmation: bool,
		accept_held_confirmation: bool, finished: Callable) -> void:
	automatic_message = false
	scripted_message = true
	fresh_field_message_wait = false
	script_wait_for_confirmation = wait_for_confirmation
	script_accept_held_confirmation = accept_held_confirmation
	state.message_side = side
	prepare_message(text, speaker_id, finished)


# The source free-capture caller prints2A0 then006D without clearing
# the text window. Preserve already printed glyphs while typing only
# the appended text; ordinary scripted messages retain replace behavior.
func append_scripted_message(text: String, speaker_id: int, side: int, finished: Callable) -> void:
	var prefix: String = state.message
	var retained: String = "" if prefix.length() == 0 else prefix + "\n"
	show_scripted_message(retained + text, speaker_id, side, false, false, finished)
	_start_message_text(retained)


# B582's five messages have no FD. Keep the already visible suffix
# while appending/scrolling, without synthesizing a four-line page wait.
func append_source_level_up_message(text: String, speaker_id: int, side: int, finished: Callable) -> void:
	if text.find("\f") >= 0:
		push_error("ArgumentException: Source level-up text cannot contain a page control. (text)")
		return
	cancel_source_message_wait()
	cancel_reference_message()
	var previous: String = state.message
	var shown: int = previous.length() if state.revealed_characters < 0 \
		else clampi(state.revealed_characters, 0, previous.length())
	var visible: Array = previous.substr(0, shown).split("\n")
	var first: int = maxi(0, visible.size() - 3)
	var suffix: String = "\n".join(visible.slice(first, visible.size()))
	var retained: String = "" if suffix.length() == 0 else suffix + "\n"
	var appended: String = "\n".join(wrap_text(text, 144))

	automatic_message = false
	scripted_message = true
	fresh_field_message_wait = false
	script_wait_for_confirmation = false
	script_accept_held_confirmation = false
	message_pages.clear()
	message_complete = finished
	state.phase = BattlePhase.MESSAGE
	state.message = retained + appended
	state.speaker_id = speaker_id
	state.message_side = side
	state.source_aftermath_window = true
	_start_message_text(retained)


func prepare_message(text: String, speaker_id: int, finished: Callable) -> void:
	cancel_source_message_wait()
	cancel_reference_message()
	source_notice_hold_frames = 0
	source_notice_hold_accumulator = 0.0
	state.source_aftermath_window = false
	message_pages.clear()
	var rows := 3 if database is RomDatabase and not database.revised_dialogues.is_empty() else 4
	for page in text.split("\f"):
		var lines: Array = wrap_text(page, 144)
		for i in range(0, lines.size(), rows):
			message_pages.push_back("\n".join(lines.slice(i, i + rows)))
	if message_pages.size() == 0:
		message_pages.push_back("……")
	message_complete = finished
	state.speaker_id = speaker_id
	next_message_page()


func next_message_page() -> void:
	state.phase = BattlePhase.MESSAGE
	state.message = message_pages.pop_front()
	_start_message_text()


func _start_message_text(retained: String = "") -> void:
	page_hold.elapsed = 0.0
	var length: int = state.message.length()
	state.revealed_characters = length if instant_text else mini(retained.length(), length)
	text_time = 0.0 if retained.is_empty() else (message_frames(retained) + 0.001) / 60.0
	automatic_message_duration = message_frames(state.message) / 60.0


func message_frames(text: String) -> int:
	var frames: int = 0
	for character in text:
		if character != "\n":
			frames += TextSpeedRules.glyph_frames(
				_text_speed_raw, art.advance(character.unicode_at(0)), character == " ")
	return frames


func reveal_glyphs() -> void:
	if instant_text:
		return
	var budget: float = text_time * 60.0 + 0.0001
	var frames: int = 0
	var index: int = 0
	var message: String = state.message
	while index < message.length():
		if message[index] != "\n":
			var duration: int = TextSpeedRules.glyph_frames(
				_text_speed_raw, art.advance(message[index].unicode_at(0)), message[index] == " ")
			if frames + duration > budget:
				break
			frames += duration
		index += 1
	var previous: int = state.revealed_characters
	state.revealed_characters = index
	for i in range(maxi(previous, 0), index):
		if message[i] != "\n" and message[i].strip_edges() != "":
			if text_glyph_revealed != null:
				text_glyph_revealed.call()


func continue_message() -> void:
	if not is_message:
		return
	# Source controls are consumed by the sampled button masks, not
	# by a direct Continue shortcut that bypasses D456's ten ticks.
	if reference_message or source_message_wait:
		return
	if state.revealed_characters < state.message.length():
		text_time = 999.0
		state.revealed_characters = state.message.length()
		return
	if message_pages.size() > 0:
		next_message_page()
		return
	var finished = message_complete
	message_complete = null
	if finished != null:
		finished.call()


func format_event(action) -> String:
	var acting_units = engine.allies if action.side == 0 else engine.enemies
	var target_units = engine.allies if action.target_side == 0 else engine.enemies
	var actor_name: String = acting_units[action.actor_index].name \
		if action.actor_index >= 0 and action.actor_index < acting_units.size() else ""
	var target_name: String = target_units[action.target_index].name \
		if action.target_index >= 0 and action.target_index < target_units.size() else ""
	if action.kind == BattleTypes.BattleActionKind.TACTIC and action.failed:
		var tactic = database.tactic(action.data_id)
		if tactic != null and not action.text.begins_with(actor_name + "使用"):
			var who := actor_name if target_name.is_empty() else actor_name + "对" + target_name
			var reason: String = action.text.trim_prefix(tactic.name).strip_edges()
			return "%s使用%s。\n%s" % [who, tactic.name, reason]
	if action.kind == BattleTypes.BattleActionKind.ATTACK and action.amount > 0:
		var dialogue = database.dialogue(0x38 if action.critical else 0x37)
		var source = dialogue.text if dialogue != null else null
		if source != null:
			return strip(source.replace("<F5>", actor_name).replace("<F4>", target_name)
				.replace("<F8:49D5>", target_name).replace("<F8:F3D6>", str(action.amount)))
	return action.text if action.text != null else ""


static var _strip_regex: RegEx = null


static func strip(text: String) -> String:
	if _strip_regex == null:
		_strip_regex = RegEx.create_from_string("<[^>]+>")
	return _strip_regex.sub(text, "")


func wrap_text(text: String, width: int) -> Array:
	if database is RomDatabase and not database.revised_dialogues.is_empty():
		# 指令栏宽 193，扣除边距和光标，正文每行至多 18 个全角字。
		return FieldTextLayout.wrap_chinese(strip(text).replace("\r", ""), 18)
	var lines: Array = []
	var line: String = ""
	var used: int = 0
	for character in strip(text).replace("\r", ""):
		if character == "\n":
			lines.append(line)
			line = ""
			used = 0
			continue
		var advance: int = art.advance(character.unicode_at(0))
		if used + advance > width:
			lines.append(line)
			line = ""
			used = 0
		line += character
		used += advance
	if line.length() > 0:
		lines.append(line)
	return lines


func capture_army_state() -> void:
	state.allied_soldiers = counts(engine.allies)
	state.enemy_soldiers = counts(engine.enemies)
	state.allied_alive = living(engine.allies)
	state.enemy_alive = living(engine.enemies)
	state.allied_fallen = fallen(engine.allies)
	state.enemy_fallen = fallen(engine.enemies)
	capture_formation_state()
	for side in 2:
		var down = state.allied_fallen if side == 0 else state.enemy_fallen
		var form: int = state.allied_formation if side == 0 else state.enemy_formation
		for slot in range(down.size()):
			if not down[slot]:
				state.fallen_anchors.set_entry(side, slot, null)
			elif state.fallen_anchors.get_entry(side, slot) == null:
				state.fallen_anchors.set_entry(side, slot,
					[FormationPresentationRules.anchor(side, form, slot, state.total_attack).x, state.total_attack])


func capture_formation_state() -> void:
	set_formation_presentation(0, engine.formation(0), engine.formation_turns(0), engine.formation_gate(0))
	set_formation_presentation(1, engine.formation(1), engine.formation_turns(1),
		engine.formation_gate(1) if engine.formation_gate_known(0) else -1)


func show_formation_event(action) -> void:
	if action.kind == BattleTypes.BattleActionKind.TACTIC and action.side == 0 \
			and action.data_id == FormationRules.IDENTIFY_TACTIC_ID \
			and not action.failed and engine.formation_gate_known(0):
		state.enemy_formation_gate = engine.formation_gate(1)


func set_formation_presentation(side: int, id: int, turns: int, gate: int) -> void:
	if side == 0:
		state.allied_formation = id
		state.allied_formation_turns = turns
		state.allied_formation_gate = gate
	else:
		state.enemy_formation = id
		state.enemy_formation_turns = turns
		state.enemy_formation_gate = gate


func refresh_source_army() -> void:
	capture_army_state()


func army_mask(side: int) -> int:
	var living = state.allied_alive if side == 0 else state.enemy_alive
	var mask: int = 0
	for i in range(living.size()):
		if living[i]:
			mask |= 1 << i
	return mask


static func living(units) -> Array:
	var alive: Array[bool] = []
	alive.resize(units.size())
	for i in range(alive.size()):
		alive[i] = units[i].is_alive
	return alive


static func fallen(units) -> Array:
	var fallen: Array[bool] = []
	fallen.resize(units.size())
	for i in range(fallen.size()):
		fallen[i] = not units[i].is_alive and not units[i].has_fled
	return fallen


static func counts(units) -> Array:
	var counts: Array[int] = []
	counts.resize(units.size())
	for i in range(counts.size()):
		counts[i] = units[i].soldiers
	return counts
