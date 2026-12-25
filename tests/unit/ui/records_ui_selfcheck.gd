## 覆盖标题、城市和行军菜单的三档列表、摘要、取消及写入，兼测记录官和剧情 NPC。
## 只操作 user://selfcheck_records_ui，测试结束清理该目录。

extends SceneTree

const Records := preload("res://game/ui/game_records.gd")
const Officer := preload("res://game/ui/game_record_officer.gd")
const Motion := preload("res://game/world/game_scripted_npc_motion.gd")

const ROOT := "user://selfcheck_records_ui"

var _failures: Array = []
var _checks := 0
var _run_finished := false


func _initialize() -> void:
	_purge(ROOT)
	_run()
	if _run_finished and _failures.size() == 0:
		print("records_ui_selfcheck: %d checks passed" % _checks)
		print("SMOKE RTH OK")
		_purge(ROOT)
		quit(0)
	else:
		if not _run_finished:
			print("records_ui_selfcheck: RUN ABORTED BEFORE COMPLETION（_Run 中途中断，判定为失败）")
		print("records_ui_selfcheck: %d FAILURES of %d checks" % [_failures.size(), _checks])
		for line in _failures:
			print("  FAIL " + str(line))
		_purge(ROOT)
		quit(1)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)


func _eq(actual, expected, label: String) -> void:
	_checks += 1
	if actual != expected:
		_failures.append(label + " (expected " + str(expected) + ", got " + str(actual) + ")")


func _purge(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		var dir := DirAccess.open(path)
		if dir != null:
			dir.list_dir_begin()
			var name := dir.get_next()
			while name != "":
				if dir.current_is_dir():
					_purge(path + "/" + name)
				else:
					DirAccess.remove_absolute(path + "/" + name)
				name = dir.get_next()
			dir.list_dir_end()
		DirAccess.remove_absolute(path)


# --------------------------------------------------------------------------- 主流程

func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var database = RomDatabase.load_data()
	_check(database != null, "RomDatabase.Load()")
	if database == null:
		return
	var app := _new_app(database)
	var store = Records.record_directory(app)

	# 标题不再预先创建文件，空位不能当作已开始的进度。
	_eq(Records.validation_original_records_active(app), false, "初始记录界面关闭")
	Records.enter_original_records(app)
	_check(app.records_active and app.mode == ScreenMode.MENU, "进入标题菜单")
	_eq(_labels(app), ["新的游戏", "读取存档"], "没有存档也可直接新游戏")
	_press(app, 1)
	_eq(_labels(app), ["存档 1", "存档 2", "存档 3"], "读档页显示三个位置")
	_eq(app.menu.slots.size(), 3, "三个空位置")
	_eq(app.menu.slots[2].empty_text, "存档为空", "空档文字")
	_press(app, 2)
	_eq(app.menu.selection, 2, "空档确认留在原位")
	_eq(store.occupied_mask, 0, "浏览不建档")
	app.menu.back.call()
	_eq(app.menu.selection, 1, "返回标题读取项")
	var generation_before: int = app.records_generation
	var officer_before: int = app.record_officer_generation
	Records.cancel_records(app)
	_eq(app.records_generation, generation_before + 1, "取消后旧转场失效")
	_eq(app.record_officer_generation, officer_before + 1, "取消后记录官回调失效")
	_check(not app.records_active and app.menu == null, "关闭后释放选档窗口")

	# 旧版建立但未开始的标记可以继续开局。
	_check(store.try_create(2)[0], "兼容旧版空白记录")
	Records.enter_original_records(app)
	_eq(_labels(app), ["新的游戏", "读取存档", "复制存档", "删除存档"], "空位和存档同时存在")
	_press(app, 1)
	_eq(app.menu.selection, 1, "自动选中可开始的记录")
	_eq(app.menu.slots[1].empty_text, "尚未开始游戏", "旧版标记与空档区分")
	_press(app, 1)
	_eq(app.log.back(), "BeginNewGame", "旧版未开始记录进入开场")
	_eq(app.active_slot, 2, "旧标记保留档位")
	_eq(store.occupied_mask, 2, "进入开场不预写文件")
	_eq(RecordPanel.duration(3701.9), "01:01:41", "用时格式")
	_eq(RecordPanel.duration(-1), "--:--:--", "未记录时长")
	_eq(RecordPanel.duration(360001), "100:00:01", "允许超过一百小时")
	Records.cancel_records(app)
	Records.show_load(app)
	var field_empty = app.menu
	_press(app, 0)
	_press(app, 1)
	_check(app.menu == field_empty and not app.records_active and app.mode == ScreenMode.MENU,
			"行军读取空位或未开始记录不会新开游戏")
	_eq(store.occupied_mask, 2, "行军选档不写文件")
	Records.cancel_records(app)

	# --- 4. 记录官条件函数（NewGame 基线已知返回）------------------------------
	_eq(app.state.story_phase, 1, "NewGame 基线 storyPhase=1")
	var court: int = CampaignRuntime.current_court(app.state)
	var call = CourtNoticeRules.project_call(app.state.story_phase, app.state.parent_place,
			court, CampaignRuntime.pending_court(app.state),
			app.state.flag(CampaignContracts.CampaignFlags.story_bit(0x12)))
	_eq(call.first_dialogue, 0x078, "NewGame ProjectCall 首选对白=0x078")
	_eq(call.requires_arrival_fade, false, "NewGame ProjectCall 无到场淡入")
	Officer.show_record_officer(app)
	_eq(_labels(app), [database.ui("save", "存档"), database.ui("call", "呼叫")], "记录官菜单两行")
	_eq(app.configure_calls.back(), [177, 145, 62, 2], "记录官窗口 ConfigureOriginalMenu(177,145,62,2)")
	_eq(app.menu.retain_during_dialogue, true, "记录官窗口 RetainDuringDialogue=true")
	_check(app.menu.content_draw.is_valid(), "记录官窗口 ContentDraw 已挂")
	var flags_before = app.state.flags.duplicate()
	Officer.call_court_officer(app)
	_eq(app.say_reference_calls.back().id, 0x078, "CallCourtOfficer 说 0x078")
	_eq(app.say_reference_calls.back().wait, DialogueWaitRules.DialogueWait.FRESH_FIELD_BUTTON,
			"0x078 用 FreshFieldButton 等待")
	_eq(app.say_reference_calls.back().automatic, false, "0x078 非自动翻页")
	_eq(app.state.flags, flags_before, "同城投靠不写 RelocateCourtActions 旗标")
	Officer.record_officer_say(app, 0x072)
	_eq(app.say_reference_calls.back().id, 0x072, "记录官 0x072 直通 SayReferenceField")
	_eq(app.say_reference_calls.back().wait, DialogueWaitRules.DialogueWait.AUTOMATIC,
			"0x072 用 Automatic 等待")
	# 呼叫者捕获判据：原版 5 项 177,17,62,94 才算战场呼叫者。
	var caller := MenuPanel.new("field", [
		MenuEntry.new("一", Callable()), MenuEntry.new("二", Callable()), MenuEntry.new("三", Callable()),
		MenuEntry.new("四", Callable()), MenuEntry.new("五", Callable())], Callable())
	caller.fc_layout = true
	caller.x = 177
	caller.y = 17
	caller.width = 62
	caller.height = 94
	app.menu = caller
	Officer.capture_record_officer_caller(app)
	_eq(app.record_officer_caller_menu, caller, "原版 5 项呼叫者被捕获")
	_eq(caller.retain_during_dialogue, true, "捕获后 RetainDuringDialogue 置真")
	_eq(app.record_officer_caller_rows, ["一", "二", "三", "四", "五"], "呼叫者行逐字保留")
	var impostor := MenuPanel.new("other", caller.entries.slice(0, 4), Callable())
	impostor.fc_layout = true
	impostor.x = 177
	impostor.y = 17
	impostor.width = 62
	impostor.height = 94
	app.menu = impostor
	Officer.capture_record_officer_caller(app)
	_eq(app.record_officer_caller_menu, null, "条目数≠5 的原版几何面板不捕获")
	_eq(caller.retain_during_dialogue, false, "释放后呼叫者 RetainDuringDialogue 还原")
	_eq(caller.content_draw, Callable(), "释放后呼叫者 ContentDraw 还原")
	var narrow := MenuPanel.new("narrow", caller.entries.duplicate(), Callable())
	narrow.fc_layout = true
	narrow.x = 177
	narrow.y = 17
	narrow.width = 62
	narrow.height = 95
	app.menu = narrow
	Officer.capture_record_officer_caller(app)
	_eq(app.record_officer_caller_menu, null, "Height≠94 不捕获（原版判据逐字）")

	# --- 5. 写槽 → 读回 round-trip（经记录官存档真实链路）-----------------------
	Records.cancel_records(app)
	app.state.chapter = 3
	app.state.gold = 4321
	app.state.level = 7
	app.state.x = 57
	app.state.y = 20
	app.state.place = 0x0B
	app.active_slot = 2
	app.state.experience = 1920
	app.state.food = 8500
	app.state.play_seconds = 4567.5
	app.state.formation.reverse()
	Officer.show_record_officer(app)
	_press(app, 0)
	_eq(app.menu.title, "保存进度", "记录官打开三档保存页")
	_eq(app.menu.selection, 1, "定位当前档位")
	_eq(_labels(app), ["存档 1", "存档 2", "存档 3"], "记录官三个选项")
	_press(app, 1)
	_eq(app.menu.question, "已保存到存档 2。", "记录官直接保存未开始记录")
	_eq(app.menu.slots[1].values, ["1920", "8500", "4321", "01:16:07"], "写后显示新摘要")
	_eq(app.menu.slots[1].party[0][0], app.state.formation[0], "按阵列顺序展示队伍")
	_check(app.menu.slots[1].date.length() == 16, "日期精确到分钟")
	var cave := GameState.new()
	cave.place = 41
	_eq(RecordPanel.location(database, cave), "洞窟", "未命名洞窟显示类别")
	_press(app, 0)
	_eq(app.log.back(), "PumpActions", "确认后继续剧情队列")
	_eq(store.get_slot(2).kind, RecordRules.RecordSlotKind.STARTED, "写槽后槽位为 Started")
	_eq(store.get_slot(2).display_level, 7, "摘要等级取自写回状态")
	var read_back: Array = store.try_load(2)
	_eq(read_back[0], true, "TryLoad(2) 成功")
	_eq(read_back[1].chapter, 3, "读回章节全等")
	_eq(read_back[1].gold, 4321, "读回金币全等")
	_eq(read_back[1].level, 7, "读回等级全等")
	_eq(read_back[1].x, 57, "读回 X 坐标全等")
	_eq(read_back[1].y, 20, "读回 Y 坐标全等")
	_eq(read_back[1].place, 0x0B, "读回地点全等")
	_check(not FileAccess.file_exists(store.metadata_path_for(2)), "开局后 meta 归档（TrySave 移除 marker）")

	# 行军菜单与记录官共享摘要。确认覆盖默认取消，旧回调不能在返回后生效。
	app.state.gold = 9800
	GameMenus.show_field_save(app)
	_eq(app.menu.slots[1].values[2], "4321", "摘要取自磁盘，不显示当前手上金额")
	_press(app, 1)
	_eq(_labels(app), ["覆盖", "取消"], "覆盖二次确认")
	_eq(app.menu.selection, 1, "默认取消")
	var obsolete: Callable = app.menu.entries[0].selected
	_press(app, 1)
	_eq(app.menu.selection, 1, "取消覆盖保留选中行")
	obsolete.call()
	_eq(store.try_load(2)[1].gold, 4321, "取消后旧回调不能写档")
	_press(app, 1)
	_press(app, 0)
	_eq(store.try_load(2)[1].gold, 9800, "明确覆盖后写入新进度")
	_check(FileAccess.file_exists(app.saves.path_for(2) + ".backup"), "旧进度保留备份")
	GameMenus.show_field_save(app)
	_press(app, 2)
	_eq(app.active_slot, 3, "手动切换第三档")
	_eq(store.valid_mask, 6, "第二第三档均有效")
	Records.show_load(app)
	_press(app, 1)
	_eq(_labels(app), ["读取", "取消"], "行军读档提示放弃未保存进度")
	_eq(app.menu.selection, 1, "行军读档默认取消")
	var obsolete_load: Callable = app.menu.entries[0].selected
	app.menu.back.call()
	_eq(app.menu.selection, 1, "关闭提示后保留读档光标")
	var before_load: int = app.log.size()
	obsolete_load.call()
	_eq(app.log.size(), before_load, "已取消的读档回调失效")
	_eq(app.active_slot, 3, "取消后保存档位不变")
	_press(app, 1)
	_press(app, 0)
	_eq(app.log.back(), ["load_record", 2], "行军菜单确认后读取第二档")
	Records.enter_original_records(app)
	_press(app, 1)
	_eq(app.menu.slots[2].values[2], "9800", "开局读取同一摘要")
	_press(app, 2)
	_eq(app.log.back(), ["load_record", 3], "直接读取第三档，无文字速度中间页")

	# 复制只允许写到空位，满档仍可开始新游戏，删除确认默认保留。
	Records.enter_original_records(app)
	_press(app, 2)
	_press(app, 2)
	_eq(app.menu.title, "复制到空位", "进入复制目标页")
	_eq(app.menu.selection, 0, "复制默认指向第一空位")
	_press(app, 1)
	_eq(store.occupied_mask, 6, "不可向已有档位复制")
	_press(app, 0)
	_eq(store.valid_mask, 7, "三个档位都有效")
	_eq(_labels(app), ["新的游戏", "读取存档", "删除存档"], "满档主菜单")
	_press(app, 2)
	_press(app, 1)
	_eq(app.menu.selection, 1, "删除默认取消")
	_press(app, 1)
	_eq(store.valid_mask, 7, "取消删除")
	_press(app, 1)
	_press(app, 0)
	_eq(store.get_slot(2).kind, RecordRules.RecordSlotKind.EMPTY, "删档后槽位回空")
	_eq(store.occupied_mask, 5, "仅删除第二档")
	_check(not FileAccess.file_exists(store.metadata_path_for(2)), "删除标记文件")
	_check(not FileAccess.file_exists(app.saves.path_for(2)), "删除主文件")
	_check(not FileAccess.file_exists(app.saves.path_for(2) + ".backup"), "备份一起归档")

	# --- 8. 冷续档坐标重建（ApplyOriginalRecordResumeLocation）-----------------
	var destination = BattleOpeningRules.DefeatDestination.resolve(
			CampaignRuntime.current_court(app.state),
			app.state.flag(CampaignContracts.CampaignFlags.story_bit(0)))
	Records.apply_original_record_resume_location(app)
	_eq(app.state.place, destination.place, "续档地点 = 朝廷投射点")
	_eq(app.state.x, destination.x, "续档 X")
	_eq(app.state.y, destination.y, "续档 Y")
	_eq(app.state.direction, 0, "冷续档方向源 87=0")
	_eq(app.state.returns.size(), 2, "重建两条 return 记录")
	_eq(app.state.returns[0].place, 0, "第 0 条为大地图返回")
	_eq(app.state.returns[1].place, destination.town_place, "第 1 条为朝廷返回")
	_eq(app.party_trail.resets, 1, "Reset(state,true) 调用一次")

	# --- 9. 脚本 NPC 退场（StartOriginalNpcExit：FreshAB→Redraw→Moving→越界终止）---
	_eq(Motion.owns_source_npc_motion(app), false, "无运动时 OwnsSourceNpcMotion=false")
	var actor = NpcMotionRules.NpcMotionState.new()
	actor.place = app.state.place
	actor.slot = 3
	actor.x = app.state.x + 2
	actor.y = app.state.y
	actor.previous_x = actor.x
	actor.previous_y = actor.y
	actor.direction = 0
	actor.animation_counter = 5
	actor.visible = true
	actor.screen_position_override = false
	actor.screen_tracks_camera = false
	app.world_actors.actors = [actor]
	app.visual_x = 100.0
	app.visual_y = 50.0
	# 目标屏幕字节取初始字节的奇偶异值 → axis==target 永不成立，只能由世界坐标越界终止。
	var start_screen_x: int = Motion._round(actor.pixel_x - app.visual_x + WorldVisualRules.CAMERA_ANCHOR_X)
	Motion.start_original_npc_exit(app, _exit_action(actor.place, actor.slot, 3, (start_screen_x + 1) & 255))
	_eq(Motion.owns_source_npc_motion(app), true, "StartOriginalNpcExit 后持有运动权")
	_eq(app.mode, 4, "运动期间 ScreenMode.Waiting(=4)")
	_eq(actor.scripted, false, "BeginSourceNpcMotion 清 scripted")
	_eq(actor.flags & 0x20, 0, "flags 0x20 已清")
	_eq(app.source_npc_motion_phase, Motion.SourceNpcMotionPhase.FRESH_AB, "脚本退场从 FreshAB 起")
	_eq(Motion.source_npc_motion_keeps_windows(app), true, "FreshAB 期间保留战场窗口")
	Motion.update_source_npc_motion(app, 1.0 / 60.0)
	_eq(app.redraw_requests, 0, "无新按键不触发战场重绘")
	_eq(app.source_npc_motion_phase, Motion.SourceNpcMotionPhase.FRESH_AB, "无新按键停在 FreshAB")
	app.held_dialogue_buttons = 0xC0
	app.fresh_dialogue_buttons = 0xC0
	Motion.update_source_npc_motion(app, 1.0 / 60.0)
	app.held_dialogue_buttons = 0
	app.fresh_dialogue_buttons = 0
	_eq(app.redraw_requests, 1, "新 A/B 触发 RedrawSourceFieldPrepared")
	_eq(app.redraw_wrap_entered, true, "重绘 stage 的 enter 被包裹（先清战场窗口）")
	_eq(app.source_npc_motion_phase, Motion.SourceNpcMotionPhase.MOVING, "重绘完成 → Moving")
	_eq(Motion.source_npc_motion_keeps_windows(app), false, "Moving 后不再保留窗口")
	var frames := 2
	while frames < 400 and app.source_npc_motion_phase != Motion.SourceNpcMotionPhase.NONE:
		frames += 1
		Motion.update_source_npc_motion(app, 1.0 / 60.0)
	_eq(app.source_npc_motion_phase, Motion.SourceNpcMotionPhase.NONE, "世界坐标越界后运动结束")
	_eq(app.world_actors.hidden, [[actor.place, actor.slot]], "完成后 HideActor(place,slot)")
	_eq(app.log.has("PumpActions"), true, "完成后 PumpActions")
	# 8 屏幕像素 tick = 1 格世界坐标；越界判据 X > playerX+8 → 停在 playerX+9。
	_eq(actor.x, app.state.x + 9, "世界坐标逐格推进并在 playerX+9 终止")
	_eq(actor.y, app.state.y, "水平运动不改世界 Y")
	_eq(actor.previous_x, actor.x, "previousX 与 x 同步提交")
	_eq(actor.screen_position_override, true, "完成后落屏幕覆盖")
	_eq(actor.screen_tracks_camera, true, "完成后跟随摄像机")
	_eq(actor.screen_camera_x, app.visual_x, "screenCameraX 记录当前摄像机")
	_eq(actor.direction, WorldTransitionRules.from_nes_direction(3), "方向经 FromNesDirection(NES=3)")
	_eq(app.party_trail.gaits, frames, "每帧推进主角步态（AdvanceVisibleGait）")
	app.world_actors.hidden = []

	# --- 10. Redraw 停等 / 取消语义 / Moving 期间屏幕字节提交 -------------------
	app.defer_redraw = true
	var walker = NpcMotionRules.NpcMotionState.new()
	walker.place = app.state.place
	walker.slot = 4
	walker.x = app.state.x
	walker.y = app.state.y
	walker.direction = 2
	walker.visible = true
	walker.screen_position_override = true
	walker.screen_x = 120
	walker.screen_y = 100
	app.world_actors.actors = [walker]
	Motion.begin_source_npc_motion(app, walker, 1, 116, true, Callable())   # NES 1 = 向下
	_eq(app.source_npc_motion_phase, Motion.SourceNpcMotionPhase.FRESH_AB, "freshAB=true → FreshAB")
	app.fresh_dialogue_buttons = 0xC0
	app.held_dialogue_buttons = 0xC0
	Motion.update_source_npc_motion(app, 1.0 / 60.0)
	app.fresh_dialogue_buttons = 0
	app.held_dialogue_buttons = 0
	_eq(app.source_npc_motion_phase, Motion.SourceNpcMotionPhase.REDRAW, "新按键 → Redraw 停等战场重绘")
	_eq(app.visual_completed, app.source_npc_motion_redraw_completed, "重绘完成回调挂到 visualCompleted")
	Motion.cancel_source_npc_motion(app)
	_eq(app.source_npc_motion_phase, Motion.SourceNpcMotionPhase.NONE, "CancelSourceNpcMotion 释放相位")
	_eq(app.visual_completed.is_valid(), false, "重绘停等被取消 → visualCompleted 清空")
	_eq(app.visual_stages, null, "重绘停等被取消 → visualStages 清空")
	Motion.begin_source_npc_motion(app, walker, 1, 116, false, Callable())  # 直接 Moving
	Motion.update_source_npc_motion(app, 1.0 / 60.0)
	_eq(walker.screen_x, 120, "第 1 帧提交 PresentedX")
	_eq(walker.screen_y, 100, "第 1 帧提交 PresentedY+1（sy 起始为 screenY-1）")
	Motion.update_source_npc_motion(app, 1.0 / 60.0)
	_eq(walker.screen_y, 102, "向下每帧 2 屏幕像素")
	app.world_actors.actors = []             # 部署变更（进场/换图）
	_eq(Motion.update_source_npc_motion(app, 1.0 / 60.0), false, "部署变更后本帧不消耗并自动作废")
	_eq(app.source_npc_motion_phase, Motion.SourceNpcMotionPhase.NONE, "自动 ReleaseSourceNpcMotion")
	app.defer_redraw = false

	# --- 11. 逐字文本 / 数学 helper -------------------------------------------
	_eq(Records.apply_original_record_paragraph_indent(app, 0x071, "甲\n乙\n丙"), "甲\n 乙\n丙",
			"0x071 仅第二段缩进")
	_eq(Records.apply_original_record_paragraph_indent(app, 0x072, "甲\n乙\n丙"), "甲\n 乙\n 丙",
			"0x072 全段缩进")
	_eq(Records.apply_original_record_paragraph_indent(app, 0x073, "甲\n乙"), "甲\n乙", "其他 id 不动")
	_eq(Motion._round(2.5), 2, "Math.Round 银行家舍入 2.5→2")
	_eq(Motion._round(3.5), 4, "Math.Round 银行家舍入 3.5→4")
	_eq(Motion._round(-2.5), -2, "Math.Round 银行家舍入 -2.5→-2")
	_eq(Motion._round(0.2), 0, "Math.Round 0.2→0")

	var scale: float = DialoguePanel.field_scale(256)
	GameplaySettings.settings.pixel_font = true
	var pixel_frame := DialoguePanel.field_frame(256)
	_check(pixel_frame.size.y >= 42, "像素对白为多行文字保留高度")
	_check(pixel_frame.size.x > roundi(1400 * scale) and pixel_frame.size.x <= 252, "像素对白扩宽并保留左右边距")
	GameplaySettings.settings.pixel_font = false
	var frame: Rect2i = DialoguePanel.field_frame(256)
	_eq(pixel_frame.end.y, frame.end.y, "切换字体保持对白框底边不变")
	_eq(frame.size.x, roundi(1400 * scale), "字段框宽 = 1400*FieldScale")
	_check(frame.size.y >= roundi(240 * scale), "字段框高不小于基础值")
	_eq(frame.end.y, PixelScreen.HEIGHT - roundi(13 * scale),
			"字段框贴底 = PixelScreen.Height-13*scale")
	Records.cancel_records(app)
	app.input_menu = null
	app.menu = null
	app.say_reference_calls.clear()
	_run_finished = true


# --------------------------------------------------------------------------- 辅助

func _new_app(database) -> RefCounted:
	var app := FakeApp.new()
	app.database = database
	app.state = GameState.new_game(true)
	app.saves = SaveStore.new(ROOT)
	app.text_speed_raw = TextSpeedRules.DEFAULT_RAW
	return app


func _labels(app) -> Array:
	if app.menu == null:
		return []
	var labels: Array = []
	for entry in app.menu.entries:
		labels.append(entry.menu_label)
	return labels


## 对标题、行军菜单和记录官使用同一输入处理器。
func _press(app, index: int) -> void:
	_check(app.menu != null and index < app.menu.entries.size(), "存在可操作菜单项 %d" % index)
	if app.menu == null or index >= app.menu.entries.size():
		return
	app.menu.selection = index
	app.held_dialogue_buttons = 0x80
	app.fresh_dialogue_buttons = 0x80
	_check(GameMenus.update_original_menu_input(app, 1.0 / 60.0), "存档菜单处理确认键")
	app.held_dialogue_buttons = 0
	app.fresh_dialogue_buttons = 0


func _exit_action(place: int, slot: int, value: int, x: int) -> RefCounted:
	var action := FakeAction.new()
	action.place = place
	action.id = slot
	action.value = value
	action.x = x
	return action


# --------------------------------------------------------------------------- 替身

class FakeAction extends RefCounted:
	var kind: int = 0
	var id: int = 0
	var value: int = 0
	var x: int = 0
	var y: int = 0
	var place: int = 0
	var text: String = ""


class FakeAudio extends RefCounted:
	var effects: Array = []
	var current_music: int = 7

	func effect(id: int) -> void:
		effects.append(id)


class FakeArt extends RefCounted:
	func advance(code: int) -> int:
		return 16


class FakeFormatter extends RefCounted:
	## 每 3 字一行，制造多行提示以覆盖 Join/取行数学（真实实现按 144 像素宽换行）。
	func wrap_text(text: String, _width: int) -> Array:
		var lines: Array = []
		var i := 0
		while i < text.length():
			lines.append(text.substr(i, 3))
			i += 3
		if lines.is_empty():
			lines.append("")
		return lines


class FakeWorldActors extends RefCounted:
	var actors: Array = []
	var hidden: Array = []

	func get_actor(place: int, slot: int):
		for actor in actors:
			if actor.place == place and actor.slot == slot:
				return actor
		return null

	func hide_actor(place: int, slot: int) -> void:
		hidden.append([place, slot])


class FakeTrail extends RefCounted:
	var resets: int = 0
	var gaits: int = 0

	func reset(_state, _initial: bool) -> void:
		resets += 1

	func advance_visible_gait(_state) -> void:
		gaits += 1


class FakeStage extends RefCounted:
	var frames: int = 1
	var black: bool = false
	var after: bool = false
	var enter: Callable = Callable()


class FakeApp extends RefCounted:
	const CONFIRM_BUTTON := 0x80
	const CANCEL_BUTTON := 0x40

	# --- 真实依赖 ---
	var database = null
	var state = null
	var saves = null
	var art = FakeArt.new()
	var text_formatter = FakeFormatter.new()
	var audio_player = FakeAudio.new()
	var world_actors = FakeWorldActors.new()
	var party_trail = FakeTrail.new()

	# --- GameApplication 本体字段（三分部访问的全集）---
	var menu = null
	var dialogue = null
	var mode: int = 0
	var active_slot: int = 0
	var speaker_id: int = 0
	var clock: float = 0.0
	var fresh_dialogue_buttons: int = 0
	var held_dialogue_buttons: int = 0
	var text_speed_raw: int = 2
	var visual_x: float = 0.0
	var visual_y: float = 0.0
	var transition_music_held: bool = false
	var transition_music: int = -1
	var visual_stages = null
	var visual_completed: Callable = Callable()

	var record_store = null
	var record_backing = null
	var records_active: bool = false
	var records_generation: int = 0
	var input_menu = null
	var menu_pending_buttons := 0
	var menu_repeat_byte := 0
	var menu_accumulator := 0.0

	var record_officer_generation: int = 0
	var record_officer_menu_epoch: int = 0
	var record_officer_retained_menu = null
	var record_officer_caller_menu = null
	var record_officer_caller_rows = null
	var record_officer_caller_previous_retain: bool = false
	var record_officer_caller_previous_content: Callable = Callable()
	var record_officer_cursor_ticks: int = 0
	var record_officer_cursor_accumulator: float = 0.0
	var record_officer_cursor_retained: bool = false

	var source_npc_motion_phase: int = 0
	var source_npc_motion_owner = null
	var source_npc_motion_actors = null
	var source_npc_motion_actor = null
	var source_npc_motion = null
	var source_npc_motion_completed: Callable = Callable()
	var source_npc_motion_redraw_completed: Callable = Callable()
	var source_npc_motion_generation: int = 0
	var source_npc_motion_pending: int = 0
	var source_npc_motion_accumulator: float = 0.0

	# --- 兄弟分部替身的调用记录 ---
	var log: Array = []
	var configure_calls: Array = []
	var say_reference_calls: Array = []
	var fade_requests: Array = []
	var transition_runs: int = 0
	var redraw_requests: int = 0
	var redraw_wrap_entered: bool = false
	var defer_redraw: bool = false    # true = 战场重绘不自动完成（测 Redraw 停等）

	func record_directory():
		return GameRecords.record_directory(self)

	func restart_title() -> void:
		log.append("RestartOriginalTitle")

	func clear_record_officer_caller() -> void:
		GameRecordOfficer.clear_record_officer_caller(self)

	func ui(key: String, fallback: String) -> String:
		return database.ui(key, fallback)

	func format_rom_text(dialogue, _context) -> String:
		# 真实实现（game_dialogue.gd 的 FormatRomText）会把参考字段断点原文还原成 \n/\f。
		# 替身按 FieldTextLayout.FromReference 的同一扫描规则补断点，
		var text := "登录记录要在此处。"
		if dialogue == null:
			return text
		var raw = database.get_reference_dialogue_raw(dialogue.id)
		if raw == null:
			return text
		var i := 0
		while i < raw.size():
			var code: int = raw[i] & 255
			if code >= 0x20 and code <= 0x3D:
				i += 2
				continue
			if code == 0xF8 or code == 0xF9:
				i += 3
				continue
			if code == 0xF1 or code == 0xF2:
				i += 2
				continue
			if code >= 0xFA and code <= 0xFD:
				text += "\n" if (code == 0xFA or code == 0xFB) else "\f"
			i += 1
		return text

	func configure_menu(x: int, y: int, width: int, rows: int) -> void:
		configure_calls.append([x, y, width, rows])
		if menu != null:
			menu.x = x
			menu.y = y
			menu.width = width
			menu.height = rows * 16 + 14
			menu.visible_rows = rows
			menu.fc_layout = true
			menu.source_menu = true

	func configure_confirmation_menu() -> void:
		log.append("ConfigureOriginalConfirmationMenu")

	func draw_reference_confirmation(_target, _owner, selection: int) -> void:
		log.append(["draw_reference_confirmation", selection])

	func set_text_speed(raw: int) -> void:
		text_speed_raw = raw
		log.append(["set_text_speed", raw])

	func load_record(slot: int) -> void:
		log.append(["load_record", slot])

	func begin_new_game() -> void:
		log.append("BeginNewGame")

	func return_to_world() -> void:
		log.append("ReturnToWorld")

	func pump_actions() -> void:
		log.append("PumpActions")

	func release_field_talk() -> void:
		log.append("ReleaseOriginalFieldTalk")

	func forget_field_talk_windows() -> void:
		log.append("ForgetOriginalFieldTalkWindows")

	func create_rom_dialogue_context(_id: int):
		return RomTextContext.new()

	func say_reference_field(id: int, _context, _speaker: int, completed: Callable,
			wait: int, automatic: bool) -> void:
		say_reference_calls.append({"id": id, "wait": wait, "automatic": automatic,
			"completed": completed})

	func say(_text, _speaker: int, _completed: Callable, _opening: bool, _auto: bool, _wait: int) -> void:
		log.append(["say", _text])

	func capture_transition_destination(target) -> void:
		log.append(["capture_transition_destination", target])

	func add_screen_fade(stages: Array, fading_out: bool, after: bool, _stage_frames: int = 5) -> void:
		fade_requests.append([fading_out, after, _stage_frames])
		var stage := FakeStage.new()
		stage.after = after
		stages.append(stage)

	func begin_visual_transition(stages: Array, completed: Callable) -> void:
		transition_runs += 1
		for stage in stages:
			if stage.enter.is_valid():
				stage.enter.call()
		if completed.is_valid():
			completed.call()

	func redraw_source_field_prepared(completed: Callable, prepare: Callable) -> void:
		redraw_requests += 1
		var stages: Array = [FakeStage.new()]
		if prepare.is_valid():
			prepare.call(stages)
			redraw_wrap_entered = stages[0].enter.is_valid()
		visual_completed = completed
		visual_stages = stages
		if defer_redraw or not completed.is_valid():
			return          # 停等：由测试自己决定何时完成
		completed.call()
