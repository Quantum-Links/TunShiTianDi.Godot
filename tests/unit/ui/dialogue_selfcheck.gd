extends SceneTree

const RomDatabaseScript := preload("res://game/data/rom_database.gd")
const GameStateScript := preload("res://game/state/game_state.gd")
const CampaignRuntimeScript := preload("res://game/story/campaign_runtime.gd")
const Contracts := preload("res://game/story/campaign_contracts.gd")
const RomArtScript := preload("res://game/rendering/rom_art.gd")
const RomTextFormatterScript := preload("res://game/ui/rom_text_formatter.gd")
const DialoguePanelScript := preload("res://game/ui/dialogue_panel.gd")
const PixelScreenScript := preload("res://tests/reference/pixel_screen.gd")
const WaitRules := preload("res://game/ui/dialogue_wait_rules.gd")
const DialogueMod := preload("res://game/ui/game_dialogue.gd")
const FieldTalkMod := preload("res://game/ui/game_field_talk.gd")

var _fails := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  ok  ", label)
	else:
		_fails += 1
		printerr("  FAIL ", label)


class FakeAudio extends RefCounted:
	var effect_calls: Array = []
	var current_music: int = 7
	func effect(id: int) -> void:
		effect_calls.append(id)


# 菜单和对话的回调会引用宿主。由场景树统一释放，避免循环持有整份数据库。
class FakeApp extends Node:
	var mode: int = 0  # ScreenMode.Title
	var database = null
	var art = null
	var text_formatter = null
	var campaign = null
	var world_actors = null
	var party_trail = null
	var world_view = null
	var audio_player = null
	var state = null
	var menu = null
	var dialogue = null
	var battle = null
	var battle_controller = null
	var opening_oath_scene: bool = false
	var speaker_id: int = -1
	var talking_npc_local_x = null
	var current_item: int = 0
	var clock: float = 0.0
	var field_overview_menu = null
	var story_queue: Array = []
	var unhandled_callbacks: Dictionary = {}
	var wait_remaining: float = 0.0
	var wait_interrupt: int = 0
	var wait_complete: int = 0
	var story_actions_completed: Callable = Callable()
	var field_dialogue_wait: int = 0
	var field_dialogue_delay_frames: int = 0
	var field_dialogue_delay_accumulator: float = 0.0
	var field_prompt_ticks: int = 0
	var field_prompt_accumulator: float = 0.0
	var field_talk_phase: int = 0
	var field_talk_owner = null
	var field_talk_campaign = null
	var field_talk_actors = null
	var field_talk_actor = null
	var field_talk_caller = null
	var field_talk_last_menu = null
	var field_talk_caller_retained: bool = false
	var field_talk_body = null
	var field_talk_actions = null
	var field_talk_key_completed: Callable = Callable()
	var field_talk_redraw_completed: Callable = Callable()
	var field_talk_generation: int = 0
	var field_talk_pending: int = 0
	var field_talk_place: int = 0
	var field_talk_body_key_completed: Callable = Callable()
	var field_talk_body_key_delay: int = 0
	var field_talk_body_key_accumulator: float = 0.0
	var field_talk_body_wait: int = 0
	var field_talk_body_deadline: int = 0
	var field_talk_body_late_completed: Callable = Callable()
	var field_talk_transferred = null
	var text_speed_raw: int = 2
	var bohai_bridge_generation: int = 0
	var kong_ming_generation: int = 0
	var field_key_wait_completed: Callable = Callable()
	var visual_stages = null
	var visual_completed: Callable = Callable()
	var transition_music_held: bool = false
	var transition_music: int = -1
	var held_dialogue_buttons: int = 0
	var fresh_dialogue_buttons: int = 0
	var frame_elapsed: float = 1.0 / 60.0
	# core 本体方法桩（真实现属主 core 批；stubs_RTC.md §B）
	var return_to_world_calls: int = 0
	var reset_world_visuals_calls: int = 0
	func return_to_world() -> void:
		return_to_world_calls += 1
		dialogue = null
		mode = DialogueMod.ScreenMode.WORLD
	func reset_world_visuals(_initial_formation: bool = false) -> void:
		reset_world_visuals_calls += 1


func _make_app(db) -> FakeApp:
	var app := FakeApp.new()
	root.add_child(app)
	app.database = db
	app.state = GameStateScript.new_game(false)
	app.campaign = CampaignRuntimeScript.new(db)
	app.art = RomArtScript.new(db)
	app.text_formatter = RomTextFormatterScript.new(db)
	app.audio_player = FakeAudio.new()
	app.mode = DialogueMod.ScreenMode.WORLD
	return app


## 用 dialogue 文本走「源流」：Format → ReferenceFieldLayout → Say 同款面板构造
## + SetSourcePageContinuations，返回 panel。
func _typed_panel(app, id: int, completion: Callable):
	var source = app.database.dialogue(id)
	var context = DialogueMod.create_rom_dialogue_context(app, id)
	var visible: String = DialogueMod.format_rom_text(app, source, context)
	var layout = app.database.reference_field_layout(id, visible)
	var panel = DialoguePanelScript.new(layout.text, -1, completion, app.text_formatter,
		false, Callable(), false, 2)
	panel.set_source_page_continuations(layout.continue_pages)
	return [visible, layout, panel]


## 镜像面板 _init 的 rstrip/分段 + SetSourcePageContinuations 的尾随空页回填。
func _expected_pages(fmt, text: String, continuations) -> Array:
	var trimmed: String = text.rstrip("\f")
	var trailing: int = text.length() - trimmed.length()
	var segments: Array = [""] if trimmed == "" else trimmed.split("\f", true)
	var pages: Array = []
	for segment in segments:
		pages.append("\n".join(fmt.wrap_text(segment, 144)))
	for t in trailing:  # 尾随 \f 回填空页（dialogue_panel.gd L85-87）
		pages.append("")
	var result: Array = [pages[0]]
	var previous: String = pages[0]
	for i in range(1, pages.size()):
		if continuations != null and continuations.size() == pages.size() - 1 and continuations[i - 1]:
			var lines: Array = previous.split("\n", true)
			var first: int = maxi(0, lines.size() - 3)
			previous = "\n".join(lines.slice(first, lines.size())) + "\n" + pages[i]
		else:
			previous = pages[i]
		result.append(previous)
	return result


func _check_instant_input(app: FakeApp) -> void:
	var saved = GameplaySettings.settings
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	GameplaySettings.settings.instant_dialogue = true
	var dt := 1.0 / 60.0
	var finished := [0]
	DialogueMod.say(app, "甲\f乙", -1, func(): finished[0] += 1, false, false,
		WaitRules.DialogueWait.HELD_AB_WITH_DELAY)
	app.dialogue.set_source_page_continuations([false])
	DialogueMod.tick_original_reference_dialogue(app, dt, 0x80, 0)
	_check(app.dialogue.current == "甲", "开窗的按键不会跳过首屏")
	DialogueMod.tick_original_reference_dialogue(app, dt, 0x80, 0x80)
	_check(app.dialogue.current == "乙" and app.field_dialogue_delay_frames == 0, "瞬间确认当帧翻页")
	DialogueMod.tick_original_reference_dialogue(app, dt, 0x80, 0)
	_check(finished[0] == 0, "长按不跳过下一页")
	DialogueMod.tick_original_reference_dialogue(app, dt, 0x40, 0x40)
	_check(finished[0] == 0, "取消键不翻页")
	DialogueMod.tick_original_reference_dialogue(app, dt, 0x80, 0x80)
	_check(finished[0] == 1 and app.audio_player.effect_calls.size() == 2, "瞬间末页保留确认音并立即完成")

	var talk := FieldTalkMod.FieldTalkContinuation.new()
	talk.owner = app.state
	talk.campaign = app.campaign
	talk.place = app.state.place
	talk.slot = -1
	talk.actions = {}
	FieldTalkMod.restore_original_field_talk_continuation(app, talk)
	FieldTalkMod.wait_original_field_talk_body(app, func(): finished[0] += 1)
	app.held_dialogue_buttons = 0x80
	FieldTalkMod.update_original_field_talk(app, dt)
	_check(finished[0] == 1, "剧情等待新按键")
	app.fresh_dialogue_buttons = 0x80
	FieldTalkMod.update_original_field_talk(app, dt)
	_check(finished[0] == 2 and app.field_talk_body_key_delay == 0, "剧情确认当帧交回控制权")
	FieldTalkMod.finish_original_field_talk(app)
	FieldTalkMod.sample_original_field_talk_buttons(app)
	FieldTalkMod.update_original_field_talk(app, dt)
	_check(app.field_talk_phase == FieldTalkMod.FieldTalkPhase.NONE and app.mode == DialogueMod.ScreenMode.WORLD
		and app.dialogue == null and app.visual_stages == null and not app.field_key_wait_completed.is_valid(),
		"瞬间关窗直接回到地图，释放对话且不进入逐行重绘")
	GameplaySettings.settings = saved


func _initialize() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	GameplaySettings.settings.font_scale_percent = 120
	GameplaySettings.settings.dialogue_font_scale_percent = 120
	var db = RomDatabaseScript.load_data()
	_check(db != null and db.data != null, "RomDatabase.Load()")
	_check_instant_input(_make_app(db))
	var app := _make_app(db)
	var fmt = app.text_formatter
	var k := Contracts.CampaignActionKind

	var sounds := [0]
	var finished := [0]
	var fast := DialoguePanelScript.new("甲乙丙", -1, Callable(), fmt, false, Callable(), false, 0)
	fast.tick(TextSpeedRules.glyph_frames(0, fmt.advance("甲".unicode_at(0))) / 60.0)
	_check(fast.revealed == 1 and fast.is_typing, "正常沿用原快档首字时间")
	var instant := DialoguePanelScript.new("甲\n乙\f丙\f丁", -1, func(): finished[0] += 1,
			fmt, false, func(): sounds[0] += 1, false, 0)
	instant.show_instantly()
	instant.set_source_page_continuations([true, false])
	instant.reveal_source_prefix(1)
	instant.tick(0.0)
	_check(not instant.is_typing and instant.current == "甲\n乙" and finished[0] == 0, "瞬间首屏完整且不跳页")
	instant.continue_page()
	_check(not instant.is_typing and instant.current == "甲\n乙\n丙", "瞬间续页保留前文")
	instant.continue_page()
	_check(not instant.is_typing and instant.current == "丁" and finished[0] == 0, "瞬间翻页替换正文")
	instant.continue_page()
	instant.continue_page()
	_check(finished[0] == 1 and sounds[0] == 0, "瞬间只完成一次且不叠放逐字音")

	# ===== 1) DialoguePanel 构造/几何基线 =====
	var legacy := DialoguePanelScript.new("", -1, Callable(), fmt, false, Callable(), false, 2)
	_check(legacy.current == "" and legacy.parts.is_empty(),
		"构造：\"\" → 单一空页（C# \"\".Split==[\"\"]：Current=\"\" 而非兜底「……」）")
	_check(not legacy.is_typing and legacy.is_last_page and not legacy.completed,
		"构造：单空页 IsTyping=false、IsLastPage=true、completed=false")
	var scale1920 := DialoguePanelScript.field_scale(1920)
	var scale256 := DialoguePanelScript.field_scale(256)
	_check(scale256 > 0.0 and scale1920 > scale256, "FieldScale 单调（1920>256，均>0）")
	var frame := DialoguePanelScript.field_frame(256)
	_check(frame.size.x > 0 and frame.size.y > 0 and legacy.actor_window_bounds == frame,
		"ActorWindowBounds == FieldFrame(256)（值等）")
	var choice := DialoguePanelScript.field_choice_bounds(256)
	_check(choice.size.x > 0 and choice.size.y > 0, "FieldChoiceBounds 尺寸>0")
	var portrait_panel := DialoguePanelScript.new("测试", -1, Callable(), fmt, true, Callable(), false, 2)
	_check(portrait_panel.field_portrait_bounds != null and portrait_panel.field_portrait_bounds.size.x > 0,
		"portrait=true → FieldPortraitBounds 非空")
	_check(legacy.field_portrait_bounds == null, "portrait=false → FieldPortraitBounds null")

	# ===== 2) #129（陶谦，5 次 \f）恒等投影 + 分页（TX 已证 6 页） =====
	var prepared = _typed_panel(app, 129, Callable())
	var visible: String = prepared[0]
	var layout = prepared[1]
	var panel = prepared[2]
	var want129 := "玄德啊，听著！\n当今黄巾作乱\n民不聊生\f既然你身上\n流著皇室的血\n就应当平定乱世" + \
		"\f由此向西不远处\n有座陶谦大人的\n城池\f听说那里正在招募\n讨伐黄巾贼的\n义军" + \
		"\f你们也加入义军\n和陶谦大人\n并肩作战吧\f"
	_check(visible == want129 and fmt.diagnostics.size() == 0, "Format(#129) 恒等投影（与 TX 基线全等）")
	_check(layout != null and layout.continue_pages.size() == 5, "ReferenceFieldLayout(#129)：5 个 \\f 断点")
	_check(panel.has_source_page_controls, "SetSourcePageContinuations 生效（HasSourcePageControls）")
	var expected: Array = _expected_pages(fmt, layout.text, layout.continue_pages)
	_check(expected.size() == 6, "#129 分页=6 页（TX 已证：5 正文段 + 尾随 \\f 页）")
	_check(panel.current == expected[0] and panel.current.count("\n") >= 2,
		"首页 = Wrap(part,144) 拼接（FA/FB 换行生效，≥2 行）")

	# ===== 3) 逐字推进节拍：字符进度单调 + FA/FB 换行 8 帧节拍 =====
	var cadence := DialoguePanelScript.new("AB\nCD", -1, Callable(), fmt, false, Callable(), false, 2)
	var revealed_trace: Array = []  # 节拍：TextSpeedRules.GlyphFrames(2,16)=6 帧/字
	var monotonic := true
	for frame_index in 40:
		cadence.tick(1.0 / 60.0)
		if not revealed_trace.is_empty() and cadence.revealed < revealed_trace[revealed_trace.size() - 1]:
			monotonic = false
		revealed_trace.append(cadence.revealed)
	_check(monotonic, "Tick 字符进度单调不减（40 帧）")
	# GlyphFrames(raw2,16)=6 帧/字；'\n'=newlineFrames=8：cum A=6 B=12 LF=20。
	# 用 ±2 帧窗口断言（dt=1/60 浮点累加与 6/60 的末位舍入不可比 ulp 级相等）。
	_check(revealed_trace[17] == 2 and revealed_trace[21] == 3,
		"换行符按 newlineFrames=8 帧节拍揭示（18 帧仍 2 字，22 帧已 3 字）")
	_check(cadence.revealed == 5 and not cadence.is_typing and not cadence.completed,
		"打完后 completed=false（automaticCompletion=false 不自动完成，C# 分支一致）")
	cadence.continue_page()
	_check(cadence.completed, "末页 Continue → completed=true")

	var visits: Array = [panel.current]
	var guard := 0
	while not panel.is_last_page and guard < 20:
		guard += 1
		var frame_guard := 0
		while panel.is_typing and frame_guard < 20000:
			frame_guard += 1
			panel.tick(1.0 / 60.0)
		panel.continue_page()
		visits.append(panel.current)
	_check(visits.size() == 6, "#129 推进恰访问 6 页（含尾随 \\f 页）")
	var pages_match := true
	for i in range(6):
		if visits[i] != expected[i]:
			pages_match = false
	_check(pages_match, "每页 Current 与 C# Continue 复刻逐页全等（FC/FD append/换行）")
	_check(not panel.completed, "6 页走完仍 completed=false（尾随页仍需确认，C# 一致）")

	# ===== 5) TickOriginalReferenceDialogue（HeldABWithDelay）到完成的分支面 =====
	var app2 := _make_app(db)
	var completion_calls := [0]
	var prepared2 = _typed_panel(app2, 129, func() -> void: completion_calls[0] += 1; app2.mode = DialogueMod.ScreenMode.WORLD)
	var panel2 = prepared2[2]
	app2.dialogue = panel2
	app2.field_dialogue_wait = WaitRules.DialogueWait.HELD_AB_WITH_DELAY
	app2.mode = DialogueMod.ScreenMode.DIALOGUE
	_check(DialogueMod.tick_original_reference_dialogue(app2, 1.0 / 60.0, 0, 0),
		"TickOriginalReferenceDialogue：HasSourcePageControls → true")
	var legacy_no_controls := DialoguePanelScript.new("x", -1, Callable(), fmt, false, Callable(), false, 2)
	app2.dialogue = legacy_no_controls
	_check(not DialogueMod.tick_original_reference_dialogue(app2, 1.0 / 60.0, 0, 0),
		"无源页控件 → false（C# 早退分支）")
	app2.dialogue = panel2
	var page := 1
	var confirmations: Array = []
	guard = 0
	while page <= 6 and guard < 40:
		guard += 1
		var frames := 0
		while panel2.is_typing and frames < 20000:
			frames += 1
			DialogueMod.tick_original_reference_dialogue(app2, 1.0 / 60.0, 0, 0)
		if not panel2.is_last_page:
			DialogueMod.tick_original_reference_dialogue(app2, 1.0 / 60.0, 0, 0)
			_check(panel2.source_held_confirmation and app2.field_prompt_ticks > 0,
				"页 %d 打完进入提示态：SourceHeldConfirmation + ticks>0" % page)
			var ticks_before: int = app2.field_prompt_ticks
			DialogueMod.tick_original_reference_dialogue(app2, 1.0 / 60.0, 0xC0, 0xC0)
			_check(app2.field_dialogue_delay_frames == WaitRules.CONFIRMATION_FRAMES
				and app2.field_prompt_ticks == 0
				and app2.audio_player.effect_calls[app2.audio_player.effect_calls.size() - 1] == WaitRules.CONFIRMATION_EFFECT,
				"页 %d 确认：ConfirmationFrames=10 + Effect(0x0A) + ticks 复位（延迟分支）" % page)
			confirmations.append(ticks_before > 0)
			for wait_frame in 12:
				DialogueMod.tick_original_reference_dialogue(app2, 1.0 / 60.0, 0, 0)
			page += 1
		else:
			# 末页：HeldABWithDelay → Delays=true → 仍走延迟分支（非立即 Continue）。
			var effects_before: int = app2.audio_player.effect_calls.size()
			DialogueMod.tick_original_reference_dialogue(app2, 1.0 / 60.0, 0xC0, 0xC0)
			_check(app2.field_dialogue_delay_frames == WaitRules.CONFIRMATION_FRAMES
				and app2.audio_player.effect_calls.size() == effects_before + 1,
				"末页确认：HeldABWithDelay 延迟分支（与 C# !last||Delays 判定一致）")
			for wait_frame in 12:
				DialogueMod.tick_original_reference_dialogue(app2, 1.0 / 60.0, 0, 0)
			page += 1
	_check(panel2.completed and completion_calls[0] == 1,
		"完成后 completed=true 且 completion 恰一次（状态位与 C# 分支一致）")
	_check(app2.mode == DialogueMod.ScreenMode.WORLD, "completion 回调驱动分支（假 completion 置 World）生效")
	_check(app2.audio_player.effect_calls.size() == 6, "6 页各一次 ConfirmationEffect(0x0A)")

	# ===== 6) Say/QueueActions/FinishStoryActions 假 app 冒烟 =====
	app.field_dialogue_wait = 99
	var say_done := [0]
	DialogueMod.say(app, "测试文本", -1, func() -> void: say_done[0] += 1)
	_check(app.dialogue != null and app.mode == DialogueMod.ScreenMode.DIALOGUE
		and app.field_dialogue_wait == 0 and app.field_dialogue_delay_frames == 0
		and app.field_dialogue_delay_accumulator == 0.0,
		"Say：面板+Dialogue 态+等待字段按源复位")
	_check(app.dialogue.text_speed_raw == app.text_speed_raw and not app.dialogue.automatic_completion,
		"Say：textSpeedRaw 接线 originalTextSpeedRaw、automatic=false")
	var gold_before: int = app.state.gold
	DialogueMod.queue_actions(app, [Contracts.CampaignAction.new(k.GIVE_GOLD, 0, 100)])
	_check(app.state.gold == (gold_before + 100) & 0xFFFFFF and app.mode == DialogueMod.ScreenMode.WORLD
		and app.return_to_world_calls == 1,
		"QueueActions→PumpActions：GiveGold&0xFFFFFF + mode=World + 排空后 FinishStoryActions→ReturnToWorld（源 L281）")
	var pending_probe := [0]
	var phase_before: int = app.state.story_phase
	DialogueMod.run_story_actions_then(app, [Contracts.CampaignAction.new(k.SET_CHAPTER, 0, 5)],
		func() -> void: pending_probe[0] += 1)
	_check(app.state.story_phase == 6 and pending_probe[0] == 1
		and not app.story_actions_completed.is_valid() and app.return_to_world_calls == 1,
		"RunStoryActionsThen：SetChapter=value+1 + continuation 队列排空后触发、一次即焚、不 ReturnToWorld（源 L317-320）")
	DialogueMod.finish_story_actions(app)
	_check(pending_probe[0] == 1 and app.return_to_world_calls == 2,
		"再 FinishStoryActions：无 continuation → Resume/Finish 均 false → ReturnToWorld")

	# ===== 7) GameFieldTalk 无主状态面 + continuation 恢复链 =====
	_check(not FieldTalkMod.is_original_field_talk_owner(app), "无主：IsOriginalFieldTalkOwner=false")
	FieldTalkMod.sample_original_field_talk_buttons(app)
	_check(app.field_talk_pending == 0, "Sample：非等待 → pending=0")
	_check(not FieldTalkMod.is_field_talk_ui_visible(app), "UI 可见性：无主 false")
	_check(not FieldTalkMod.finish_original_field_talk(app), "Finish：无主 false")
	_check(not FieldTalkMod.update_original_field_talk(app, 1.0 / 60.0), "Update：None 相位 false")
	app.dialogue = null
	_check(not FieldTalkMod.wait_original_field_talk_body(app, Callable()), "Wait：无主无印出正文 → false")
	_check(FieldTalkMod.capture_original_field_talk_continuation(app) == null, "Capture：None 相位且无 transferred → null")
	_check(FieldTalkMod.resume_original_field_talk_action(app, Contracts.CampaignAction.new(k.SHOW_DIALOGUE, 1)),
		"Resume action：None 相位 → true（放行）")
	# continuation 恢复链（Slot=-1 免 worldActors）
	var cont = FieldTalkMod.FieldTalkContinuation.new()
	cont.owner = app.state
	cont.campaign = app.campaign
	var keep = [Contracts.CampaignAction.new(k.SHOW_DIALOGUE, 2)]
	cont.actions = {keep[0]: true}  # 队列放同一引用 3 份（Dict-as-set 键去重→全命中）
	cont.place = app.state.place
	cont.slot = -1
	cont.general_id = -1
	_check(FieldTalkMod.is_current_original_field_talk_continuation(app, cont), "IsCurrent continuation")
	app.story_queue = [keep[0], keep[0], keep[0]]
	FieldTalkMod.discard_original_field_talk_continuation(app, cont)
	_check(app.story_queue.is_empty(), "Discard：过滤保序（全部命中→清空）")
	_check(FieldTalkMod.restore_original_field_talk_continuation(app, cont), "Restore：true")
	_check(app.field_talk_phase == FieldTalkMod.FieldTalkPhase.BODY and app.field_talk_owner == app.state
		and FieldTalkMod.is_original_field_talk_owner(app), "Restore 后有主（Body 相位）")
	FieldTalkMod.remember_original_field_talk_actions(app, keep)
	_check(app.field_talk_actions.has(keep[0]), "Remember actions：HashSet 面按引用命中")
	_check(FieldTalkMod.finish_original_field_talk(app), "Finish：Body→FinalKey true")
	_check(app.mode == DialogueMod.ScreenMode.WAITING and app.field_key_wait_completed == app.field_talk_key_completed,
		"FinalKey：Waiting + fieldKeyWaitCompleted 绑定")
	_check(FieldTalkMod.update_original_field_talk(app, 1.0 / 60.0), "Update：FinalKey 等待 → true")
	FieldTalkMod.release_field_talk(app)
	_check(not FieldTalkMod.update_original_field_talk(app, 1.0 / 60.0), "Release 后 Update → false")
	_check(FieldTalkMod.restore_original_field_talk_continuation(app, cont), "Restore（BodyKey 用例前重建有主）")
	# BodyKey 非延迟（FreshAB）接受分支
	var accepted := [0]
	app.field_talk_phase = FieldTalkMod.FieldTalkPhase.BODY_KEY
	app.field_talk_body_wait = WaitRules.DialogueWait.FRESH_AB
	app.fresh_dialogue_buttons = 0xC0
	app.held_dialogue_buttons = 0xC0
	FieldTalkMod.sample_original_field_talk_buttons(app)
	_check(app.field_talk_pending == 0xC0, "FreshAB 采样 mask=0xC0")
	app.field_talk_body_key_completed = func() -> void: accepted[0] += 1
	_check(FieldTalkMod.update_original_field_talk(app, 1.0 / 60.0), "Update：BodyKey FreshAB → true")
	_check(accepted[0] == 1 and app.field_talk_phase == FieldTalkMod.FieldTalkPhase.BODY
		and app.mode == DialogueMod.ScreenMode.DIALOGUE, "FreshAB 接受：回调+回 Body/Dialogue（Accepts fresh&ABMask）")
	# BodyKey 延迟（HeldABWithDelay）轮询 + Accept + deadline 到期
	app.field_talk_phase = FieldTalkMod.FieldTalkPhase.BODY_KEY
	app.field_talk_body_wait = WaitRules.DialogueWait.HELD_AB_WITH_DELAY
	app.held_dialogue_buttons = 0xC0
	FieldTalkMod.accept_original_field_talk_body(app)
	_check(app.field_talk_body_key_delay == 10, "Accept：延迟 10 帧（ConfirmationFrames 真值）")
	var late_fired := [0]
	app.field_talk_body_deadline = 1
	app.field_talk_body_late_completed = func() -> void: late_fired[0] += 1
	app.held_dialogue_buttons = 0x08
	app.field_talk_body_key_accumulator = 0.0
	app.field_talk_body_key_delay = 0
	FieldTalkMod.update_original_field_talk(app, 1.0 / 60.0)
	_check(app.field_talk_body_deadline == 0 and app.field_talk_body_key_completed == app.field_talk_body_late_completed,
		"deadline--：到期切换 BodyKeyCompleted=LateCompleted")
	FieldTalkMod.release_field_talk(app)

	# ===== 8) DialoguePanel 绘制命令数>0（正文行/提示箭头/无头像不画名） =====
	# 用「打完字的 #129 面板」（3 行正文）作夹具；源语义：SpeakerName 仅在
	# portrait=true 分支绘制（L220-223），无头像面板画名 = 零差异。
	var screen := PixelScreenScript.new()
	var draw_panel = _typed_panel(app, 129, Callable())[2]  # 全新 #129 面板：Current=首页 3 行正文
	draw_panel.source_record_window = true
	draw_panel.source_held_confirmation = true
	draw_panel.source_confirmation_ticks = 0
	draw_panel.complete_typing_for_validation()
	var art = app.art
	draw_panel.draw(screen, art, 0.0)
	var plain_commands: int = screen.commands.size()
	_check(plain_commands >= 4, "DialoguePanel.Draw 命令数>0：框+3 正文行+提示（%d 条）" % plain_commands)
	var screen_name := PixelScreenScript.new()
	draw_panel.speaker_name = "陶谦"
	draw_panel.draw(screen_name, art, 0.0)
	_check(screen_name.commands.size() == plain_commands,
		"portrait=false → SpeakerName 不入画（源：名仅随头像分支绘制）")
	draw_panel.speaker_name = null
	draw_panel.source_held_confirmation = false
	var screen_no_prompt := PixelScreenScript.new()
	draw_panel.draw(screen_no_prompt, art, 0.0)  # 源窗口+确认关 → 无提示
	_check(screen_no_prompt.commands.size() < plain_commands and screen_no_prompt.commands.size() >= 4,
		"提示箭头随 SourceHeldConfirmation 增删（%d < %d）" % [screen_no_prompt.commands.size(), plain_commands])
	draw_panel.source_record_window = false
	var screen3 := PixelScreenScript.new()
	draw_panel.draw(screen3, art, 1.0)  # 非源窗口分支：clock=1.0 → (int(2)&1)==0 闪烁亮
	_check(screen3.commands.size() == plain_commands, "非源窗口闪烁亮提示：帧对齐命令数与源窗口提示一致")

	print("SMOKE RTC %s（fails=%d）" % ["OK" if _fails == 0 else "FAIL", _fails])
	# 退出前释放本脚本长期持有的实例/静态（RomArt 页纹理、静态 RegEx），
	# 对齐基线自检的干净退出（避免 RID/resources still-in-use 收尾 ERROR）。
	app.art = null
	app2.art = null
	app2.dialogue = null
	app = null
	app2 = null
	DialogueMod._developer_token_regex = null
	UiSkin.right_cursor = null
	quit(0 if _fails == 0 else 1)
