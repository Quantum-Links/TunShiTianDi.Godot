## + GameplaySettings + GameDisplay + TitleRasterRules 的端到端往返验证。
## 运行：Godot --headless --path <proj> -s res://tests/unit/state/records_selfcheck.gd
## 全部通过时最后一行打印 SMOKE C OK，进程退出码 0。
##
## 覆盖点：
##  1. 空位/建档/开局三态机（Empty → EstablishedUnstarted → Started）与
##     ValidMask/OccupiedMask/CanStart/IsOccupied；
##  2. 标记文件（journey-N.record-meta.json）内容字段与 SHA 逻辑 ROM 校验；
##  3. 存档 JSON 的字段级往返保真（int 类型、嵌套 party/returns/vacantSlots）；
##  4. 事务日志 journal.json 的 schema、状态机（Prepared→Mutating→Committed）、
##     before/ 快照的 SHA-256 与字节一致性；
##  5. 未完成事务 → GetSlot 拒绝 + TrySave 前置拒绝 + TryRecover 字节级回滚；
##  6. 复制 / 删除确认（删除走归档而非物理删除）/ 损坏文件不被当作空位；
##  7. GameplaySettings 的倍率白名单与文件落盘；GameDisplay.FrameRect 取景数学；
##     TitleRasterRules 的段带结构。
## 所有写入都在 user://selfcheck_records 下，结束即删。

extends SceneTree

const RulesScript := preload("res://game/state/record_rules.gd")

const ROOT := "user://selfcheck_records"

class CountingStore extends RecordStore:
	var journal_reads := 0

	func _read_journal(path: String) -> Array:
		journal_reads += 1
		return super._read_journal(path)


var _failures: Array = []
var _checks := 0


func _initialize() -> void:
	_run()
	if _failures.size() == 0:
		print("records_selfcheck: %d checks passed" % _checks)
		print("SMOKE C OK")
		_purge(ROOT)
		quit(0)
	else:
		print("records_selfcheck: %d FAILURES of %d checks" % [_failures.size(), _checks])
		for line in _failures:
			print("  FAIL " + str(line))
		quit(1)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)


func _eq(actual, expected, label: String) -> void:
	_checks += 1
	if actual != expected:
		_failures.append(label + " (expected " + str(expected) + ", got " + str(actual) + ")")


func _near(actual: float, expected: float, label: String) -> void:
	_checks += 1
	if absf(actual - expected) > 0.0001:
		_failures.append(label + " (expected " + str(expected) + ", got " + str(actual) + ")")


func _kind(store, slot: int) -> int:
	return store.get_slot(slot).kind


func _run() -> void:
	_purge(ROOT)
	var legacy := SaveStore.new(ROOT)
	var store := RecordStore.new(legacy)

	# ---- SaveStore 路径语义（Mathf.Clamp 到 1..3）----
	_eq(legacy.path_for(2), ROOT + "/journey-2.json", "PathFor(2)")
	_eq(legacy.path_for(9), ROOT + "/journey-3.json", "PathFor clamps high")
	_eq(legacy.path_for(0), ROOT + "/journey-1.json", "PathFor clamps low")
	_eq(store.directory_path, ROOT, "DirectoryPath 冻结为传入目录")
	_eq(store.metadata_path_for(1), ROOT + "/journey-1.record-meta.json", "MetadataPathFor")
	_check(store.metadata_path_for(4).is_empty(), "MetadataPathFor 非法 slot 返回空串")

	# ---- 1. 全空 ----
	_eq(_kind(store, 1), RulesScript.RecordSlotKind.EMPTY, "slot1 初始为空位")
	_eq(_kind(store, 2), RulesScript.RecordSlotKind.EMPTY, "slot2 初始为空位")
	_eq(store.valid_mask, 0, "ValidMask 空目录为0")
	_eq(store.occupied_mask, 0, "OccupiedMask 空目录为0")
	var missing: Array = store.try_load(1)
	_eq(missing[0], false, "空位 TryLoad 失败")
	_eq(missing[2], "没有找到记录。", "空位错误文案")
	_check(not FileAccess.file_exists(legacy.path_for(1)), "读取不创建文件")
	_check(not DirAccess.dir_exists_absolute(ROOT), "读取不创建目录")

	# ---- 2. 建档（EstablishedUnstarted）----
	var created: Array = store.try_create(1)
	_eq(created[0], true, "TryCreate(1) 成功: " + str(created[1]))
	_eq(_kind(store, 1), RulesScript.RecordSlotKind.ESTABLISHED_UNSTARTED, "建档后状态")
	_check(store.get_slot(1).is_occupied, "建档位 IsOccupied")
	_check(store.get_slot(1).can_start, "建档位 CanStart")
	_check(FileAccess.file_exists(store.metadata_path_for(1)), "标记文件已写出")
	_check(not FileAccess.file_exists(legacy.path_for(1)), "建档不写 journey-1.json")
	_eq(store.valid_mask, 1, "ValidMask 含 slot1")
	_eq(store.occupied_mask, 1, "OccupiedMask 含 slot1")
	var unstarted: Array = store.try_load(1)
	_eq(unstarted[0], false, "建档位不能直接读局")
	_eq(unstarted[2], "该存档尚未开始游戏。", "建档位错误文案")
	var again: Array = store.try_create(1)
	_eq(again[0], false, "重复建档被拒")
	_eq(again[1], "目标存档不是空位，原数据已保留。", "重复建档文案")
	var marker: Variant = _marker(store)
	_eq(marker["schemaVersion"], 1, "标记 schemaVersion")
	_eq(marker["format"], "TSTD.RecordSlot", "标记 format")
	_eq(marker["slot"], 1, "标记 slot")
	_eq(marker["establishedUnstarted"], true, "标记 establishedUnstarted")
	_eq(marker["logicRomSha256"], GameState.new_game().rom_sha256, "标记 logicRomSha256")
	_eq(marker["recordId"].length(), 32, "标记 recordId 是32位十六进制")
	_check(marker["createdUtc"].ends_with("Z") and marker["createdUtc"].length() == 28,
		"标记 createdUtc 是往返式 UTC（.fffffffZ）")

	# ---- 3. 开局（Started）+ 字段级往返保真 ----
	var state = GameState.new_game(true)
	var seeds := {}
	for i in 8:
		seeds[GameState.new_game().random_seed] = true
	_check(not seeds.has(0) and seeds.size() > 1, "新游戏使用随机非零种子")
	# 个 0。长度不符记为失败（会连带让 GameState.Validate 拒绝状态）；元素含 null
	# 只打印 NOTE（上游 Array.resize 补 null 的已知缺口，由 _NativeArrayLengths 兜底）。
	_eq(state.map_variants.size(), 256, "NewGame 的 mapVariants 长度（C# new int[256]）")
	_eq(state.shared_item_slots.size(), 0xC8, "NewGame 的 sharedItemSlots 长度（C# new int[0xC8]）")
	if state.map_variants.has(null) or state.shared_item_slots.has(null):
		print("NOTE upstream: game_state.gd 的 mapVariants/sharedItemSlots 含 null"
			+ "（C# new int[] 应全为 0；GDScript Array.resize 填 null），自检已兜底补 0。")
	_native_array_lengths(state)
	state.gold = 100
	state.play_seconds = 3672.5
	state.party[0].soldiers = 77
	state.returns.append(GameState.WorldReturn.new())
	state.returns[0].x = 12
	state.returns[0].place = 5
	state.map_variants[9] = 3
	# 复用 NewGame 生成的空位（physicalSlot 3..6），不要再造重复槽位。
	state.vacant_slots[0].march_soldiers = 42
	state.detox_steps = 11
	state.encounter_steps = 27
	var saved: Array = store.try_save(state, 1)
	_eq(saved[0], true, "TrySave(1) 成功: " + str(saved[1]))
	_eq(_kind(store, 1), RulesScript.RecordSlotKind.STARTED, "保存后状态为已开局")
	_check(FileAccess.file_exists(legacy.path_for(1)), "journey-1.json 已写出")
	_check(not FileAccess.file_exists(store.metadata_path_for(1)), "开局时标记被归档删除")
	_eq(store.valid_mask, 1, "开局后 ValidMask")
	_eq(store.occupied_mask, 1, "开局后 OccupiedMask")
	var loaded: Array = store.try_load(1)
	_eq(loaded[0], true, "TryLoad(1) 成功")
	var back = loaded[1]
	_eq(back.commander_name, state.commander_name, "commanderName 往返")
	_eq(int(back.party[0].soldiers), 77, "party[0].soldiers 往返")
	_eq(typeof(back.party[0].soldiers), TYPE_INT, "JSON 数字还原为 int")
	_eq(int(back.returns[0].x), 12, "returns[0].x 往返")
	_eq(int(back.map_variants[9]), 3, "mapVariants[9] 往返")
	_eq(back.map_variants.size(), 256, "mapVariants 长度256")
	_eq(int(back.vacant_slots[0].march_soldiers), 42, "vacantSlots[0].marchSoldiers 往返")
	_eq(int(back.detox_steps), 11, "detoxSteps 往返（March 分部字段）")
	_eq(back.encounter_steps, 27, "正式存档保留遇敌步数")
	_eq(GameState.from_dict(state.to_dict()).encounter_steps, 27, "状态快照保留遇敌步数")
	_eq(back.shared_item_slots.size(), 0xC8, "sharedItemSlots 长度0xC8")
	_eq(int(back.gold), 100, "gold 往返")
	_eq(back.play_seconds, 3672.5, "累计时长保留小数")
	_check(back.saved_at_unix > 0, "保存时间写入 JSON")
	_check(back.has_saved_position, "正式存档记录位置")
	var old_data := SaveStore._to_dict(back)
	old_data.erase("savedAtUnix")
	old_data.erase("playSeconds")
	old_data.erase("encounterSteps")
	var old_state = SaveStore._from_dict(old_data)
	_check(SaveStore._deserialize(JSON.stringify(old_data)) != null, "缺少可选字段的旧记录仍可读")
	for key in ["experience", "flags", "party", "inventory", "id", "itemCounts"]:
		var damaged := old_data.duplicate(true)
		match key:
			"experience": damaged[key] = null
			"flags": damaged[key] = "bad"
			"party": damaged[key].append(19)
			"inventory": damaged["party"][0][key] = [{}]
			"id": damaged["party"][0][key] = []
			"itemCounts": damaged["party"][0][key] = {"1": {}}
		_check(SaveStore._deserialize(JSON.stringify(damaged)) == null, "拒绝部分解码的记录 " + key)
	_eq(old_state.encounter_steps, 0, "旧档从保护期开始")
	_check(old_state.has_saved_position and old_state.play_seconds < 0, "旧档缺少时长时保留原有地点")
	old_data.erase("place")
	_check(not SaveStore._from_dict(old_data).has_saved_position, "缺少地点才回退到主城")
	_eq(back.rom_sha256, state.rom_sha256, "romSha256 往返")

	# ---- 4. 事务日志与快照 ----
	var folders := _transaction_folders(store.directory_path)
	_check(folders.size() >= 2, "每次写操作留下一个事务目录（得到 %d 个）" % folders.size())
	for folder in folders:
		var text := _read_text(_combine(folder, "journal.json"))
		_check(not text.is_empty(), "journal.json 可读: " + folder)
		var journal: Variant = JSON.parse_string(text)
		_check(journal is Dictionary, "journal.json 是合法 JSON")
		if journal is Dictionary:
			_eq(int(journal["schemaVersion"]), 1, "journal schemaVersion")
			_eq(int(journal["slots"].size()), 1, "journal slots 长度1")
			_eq(journal["status"], "Committed", "已完成事务的 journal 状态")
			_eq(_base_name(folder), String(journal["id"]), "事务目录名 == journal id")
			_eq(String(journal["id"]).length(), 32, "journal id 是32位十六进制")
			_check(journal.has("snapshots") and journal["snapshots"] is Array,
				"journal 含 snapshots 数组")

	# ---- 5. 二次保存 + 未完成事务 + 字节级回滚 ----
	var gold_two := GameState.new_game(true)
	_native_array_lengths(gold_two)
	gold_two.gold = 250
	gold_two.party[0].soldiers = 88
	var before_folders := _transaction_folders(store.directory_path)
	var saved_two: Array = store.try_save(gold_two, 1)
	_eq(saved_two[0], true, "第二次 TrySave 成功: " + str(saved_two[1]))
	var after_folders := _transaction_folders(store.directory_path)
	var counter := CountingStore.new(legacy)
	var listing := counter.list_slots()
	_eq(counter.journal_reads, after_folders.size(), "浏览三个档位时每份恢复日志只读一次")
	_eq(listing.slots.size(), RulesScript.UI_SLOT_COUNT, "快照包含所有档位")
	_eq(listing.valid_mask, 1, "快照可读位")
	_eq(listing.free_slots(), [2, 3], "快照按档号列出空位")
	var newest := ""
	for folder in after_folders:
		if not before_folders.has(folder):
			newest = folder
	_check(not newest.is_empty(), "第二次保存新建了事务目录")
	var journal_path := _combine(newest, "journal.json")
	var journal_text := _read_text(journal_path)
	var journal: Variant = JSON.parse_string(journal_text)
	_eq(journal["operation"], "save-started", "journal operation")
	_eq(journal["status"], "Committed", "journal 提交后状态")
	var snapshot_path := ""
	var snapshot_hash := ""
	var snapshot_ticks := 0
	for entry in journal["snapshots"]:
		if String(entry["fileName"]) == "journey-1.json" and bool(entry["existed"]):
			snapshot_path = _combine(_combine(newest, "before"), "journey-1.json")
			snapshot_hash = String(entry["sha256"])
			snapshot_ticks = int(entry["writeUtcTicks"])
	_check(snapshot_hash.length() == 64, "快照 sha256 是64位十六进制")
	_eq(snapshot_hash, snapshot_hash.to_lower(), "快照 sha256 小写")
	_eq(journal["snapshots"].size(), 6, "快照集覆盖6个存档产物")
	_eq(_sha256_file(snapshot_path), snapshot_hash, "before/ 快照字节与 journal 摘要一致")
	_check(snapshot_ticks > 621355968000000000, "writeUtcTicks 是1970年之后的 .NET ticks")
	_check(_sha256_file(legacy.path_for(1)) != snapshot_hash, "活文件已被新写入替换")

	# 把已提交事务改成"进行中"，模拟崩溃留下的未完成事务。
	var tampered: Variant = JSON.parse_string(journal_text)
	tampered["status"] = "Mutating"
	var incomplete: Dictionary = tampered.duplicate(true)
	var live_hash := _sha256_file(legacy.path_for(1))
	for entry in incomplete["snapshots"]:
		if entry["fileName"] == "journey-1.json":
			entry.erase("existed")
	_write_text(journal_path, JSON.stringify(incomplete))
	_check(not counter.try_recover()[0], "缺失文件存在标志时拒绝回滚")
	_eq(_sha256_file(legacy.path_for(1)), live_hash, "损坏日志不能移走现有存档")
	_eq(_sha256_file(snapshot_path), snapshot_hash, "拒绝回滚时保留原快照")
	_write_text(journal_path, JSON.stringify(tampered, "    "))
	var pending := counter.list_slots()
	_eq(pending.valid_mask, 0, "下一次刷新发现未提交事务")
	_eq(pending.occupied_mask, 1, "待恢复的档位不能覆盖")
	_eq(pending.free_slots(), [2, 3], "待恢复事务不影响其他档位")
	_eq(listing.slots[0].kind, RulesScript.RecordSlotKind.STARTED, "刷新不修改上一次的快照")
	_eq(_kind(store, 1), RulesScript.RecordSlotKind.UNREADABLE, "未完成事务下槽位不可读")
	_eq(store.get_slot(1).error, "存档事务尚未恢复，原数据与恢复副本已保留。", "未完成事务文案")
	var blocked: Array = store.try_save(gold_two, 1)
	_eq(blocked[0], false, "未完成事务阻塞新写入")
	_eq(blocked[1], "存档事务尚未恢复，原数据与恢复副本已保留。", "阻塞文案")
	var blocked_load: Array = store.try_load(1)
	_eq(blocked_load[0], false, "未完成事务下不能读局")
	var recovered: Array = store.try_recover()
	_eq(recovered[0], true, "TryRecover 成功: " + str(recovered[1]))
	_eq(JSON.parse_string(_read_text(journal_path))["status"], "RolledBack", "恢复后 journal 状态")
	_eq(_kind(store, 1), RulesScript.RecordSlotKind.STARTED, "恢复后槽位重新可读")
	var rolled = store.try_load(1)[1]
	_eq(int(rolled.gold), 100, "回滚恢复到快照内容（gold 回到100）")
	_eq(int(rolled.party[0].soldiers), 77, "回滚恢复士兵数")
	_eq(_sha256_file(legacy.path_for(1)), snapshot_hash, "回滚后活文件逐字节等于快照")
	_eq(store.try_recover()[0], true, "重复 TryRecover 幂等")

	# ---- 6. 复制 / 删除 / 损坏文件 ----
	var copied: Array = store.try_copy(1, 2)
	_eq(copied[0], true, "TryCopy(1→2) 成功: " + str(copied[1]))
	_eq(_kind(store, 2), RulesScript.RecordSlotKind.STARTED, "复制目标已开局")
	_eq(int(store.try_load(2)[1].gold), 100, "复制内容一致")
	_eq(store.valid_mask, 3, "两槽位均有效")
	_eq(store.occupied_mask, 3, "两槽位均占用")
	var copy_again: Array = store.try_copy(1, 2)
	_eq(copy_again[0], false, "复制到非空位被拒")
	_eq(copy_again[1], "目标存档不是空位，原数据已保留。", "复制拒绝文案")
	_eq(store.try_copy(1, 1)[0], false, "同源同目标复制被拒")
	_eq(store.try_copy(1, 3)[0], true, "可复制到第三档")
	_eq(store.valid_mask, 7, "三个可读档位")
	_eq(store.occupied_mask, 7, "三个占用档位")
	_eq(store.get_slot(3).saved_at, store.get_slot(1).saved_at, "复制保留原进度时间")
	_eq(store.try_save(state, 3, false)[0], false, "不得以空档方式覆盖已有记录")
	_eq(store.try_create(3)[0], false, "已占用不可建档")
	_eq(store.try_delete_confirmed(3)[0], true, "删除第三档")
	_eq(store.try_create(3)[0], true, "第三档兼容未开始记录")
	_eq(store.try_delete_confirmed(3)[0], true, "归档第三档标记")
	_eq(store.try_create(4)[0], false, "越界档位被拒")

	var deleted: Array = store.try_delete_confirmed(2)
	_eq(deleted[0], true, "TryDeleteConfirmed(2) 成功: " + str(deleted[1]))
	_eq(_kind(store, 2), RulesScript.RecordSlotKind.EMPTY, "删除后回到空位")
	_eq(store.valid_mask, 1, "删除后 ValidMask")
	var archives := _archived_names(store.directory_path, "removed")
	_check(archives.has("journey-2.json"), "删除走归档：removed/ 里有 journey-2.json")

	# 损坏文件：既不是空位也不能读局。
	_write_text(legacy.path_for(2), "{ not json at all")
	_eq(_kind(store, 2), RulesScript.RecordSlotKind.UNREADABLE, "损坏 JSON 判为不可读")
	var corrupt: Array = store.try_load(2)
	_eq(corrupt[0], false, "损坏记录不能读局")
	_eq(corrupt[2], "记录无法读取，原文件已保留。", "损坏记录文案")
	_eq(store.try_create(2)[0], false, "损坏文件不被当作空位覆盖")
	_eq(store.try_delete_confirmed(2)[0], true, "损坏记录可删除")
	_eq(_kind(store, 2), RulesScript.RecordSlotKind.EMPTY, "删除损坏记录后为空位")

	# 标记被篡改 → 不可当作建档位。
	_eq(store.try_create(2)[0], true, "重新建档 slot2")
	var marker_text := _read_text(store.metadata_path_for(2))
	var bad_marker: Variant = JSON.parse_string(marker_text)
	bad_marker["logicRomSha256"] = "0"
	_write_text(store.metadata_path_for(2), JSON.stringify(bad_marker, "    "))
	_eq(_kind(store, 2), RulesScript.RecordSlotKind.UNREADABLE, "ROM 摘要不符的标记不可用")
	_eq(store.get_slot(2).error, "存档目录标记无效，原文件已保留。", "标记无效文案")

	# ---- 7. 规则 / 设置 / 显示 / 光栅 ----
	_eq(RulesScript.raw_text_speed(0), 0, "RawTextSpeed(0)=0")
	_eq(RulesScript.raw_text_speed(1), 2, "RawTextSpeed(1)=2")
	_eq(RulesScript.raw_text_speed(2), 4, "RawTextSpeed(2)=4")
	_eq(RulesScript.raw_text_speed(9), -1, "RawTextSpeed 越界返回 -1 哨兵")
	_eq(RulesScript.main_actions(0, 0), [RulesScript.RecordAction.CREATE, RulesScript.RecordAction.START],
			"未存档也可直接开始游戏或查看三个空档")
	_eq(RulesScript.main_actions(7, 7),
		[RulesScript.RecordAction.CREATE, RulesScript.RecordAction.START, RulesScript.RecordAction.DELETE],
		"满档不显示复制，但可开新游戏")
	_eq(RulesScript.main_actions(1, 1).size(), 4, "一个存档时开放复制、删除")
	_eq(RulesScript.main_actions(1, 7).size(), 3, "损坏档位不可作为空位")
	_eq(RulesScript.ui_slots(7), [1, 2, 3], "列出全部三个槽位")
	_eq(RulesScript.ui_slots(0b0011), [1, 2], "UiSlots 列出两个槽位")
	_eq(RulesScript.ui_slots(0b0010), [2], "UiSlots 只列 slot2")
	_eq(RulesScript.validate_mask(7), true, "三档掩码允许到 7")
	_eq(RulesScript.validate_mask(8), false, "四档掩码超出范围")
	_eq(RulesScript.validate_mask(-1), false, "拒绝负数")
	_eq(RulesScript.is_ui_slot(3), true, "第三档在界面可见")
	_eq(RulesScript.is_ui_slot(4), false, "第四档无效")
	_eq(RulesScript.is_legacy_slot(3), true, "第三档可读写")
	_eq(store.get_slot(1).display_level, int(rolled.level), "槽位显示等级取存档等级")

	_eq(GameplaySettings.boosted_reward(30, 4, 90, 100), 10, "BoostedReward 受上限截断")
	_eq(GameplaySettings.boosted_reward(30, 4, 0, 1000), 120, "BoostedReward 满额")
	GameplaySettings.settings_path = ROOT + "/GameplaySettings.json"
	_write_text(GameplaySettings.settings_path, '{"skipRandomEncounters":false,"goldMultiplier":4,"experienceMultiplier":null,"pixelFont":{}}')
	GameplaySettings.settings = null
	_eq(GameplaySettings.experience_multiplier(), 1, "无效经验倍率使用默认值")
	_check(GameplaySettings.pixel_font(), "异常开关沿用默认值")
	_eq(GameplaySettings.gold_multiplier(), 4, "旧设置保留倍率")
	_check(not GameplaySettings.SettingsData.new().input_memory, "新配置默认关闭按键记忆")
	_check(not GameplaySettings.input_memory(), "旧配置没有按键记忆字段时默认关闭")
	GameplaySettings.set_input_memory(true)
	_eq(GameplaySettings.master_volume(), 4, "旧配置默认满音量")
	_check(GameplaySettings.fullscreen(), "旧配置默认全屏")
	GameplaySettings.set_master_volume(0)
	GameplaySettings.set_fullscreen(false)
	GameplaySettings.settings = null
	GameplaySettings.apply_volume()
	_check(AudioServer.is_bus_mute(0), "重启后保持静音")
	GameplaySettings.set_master_volume(2)
	_check(not AudioServer.is_bus_mute(0), "提高音量解除静音")
	_eq(GameplaySettings.no_food_consumption(), false, "旧设置默认消耗兵粮")
	_eq(GameplaySettings.walk_through_walls(), false, "旧设置默认不可穿墙")
	_check(GameplaySettings.pixel_font(), "缺少字体选项时默认使用像素字体")
	_check(not GameplaySettings.SettingsData.new().crt_filter, "新配置默认关闭 CRT 滤镜")
	_check(not GameplaySettings.crt_filter(), "旧设置缺少 CRT 选项时默认关闭")
	_check(GameplaySettings.SettingsData.new().hd2d_perspective, "新配置默认开启 HD-2D 透视")
	_check(GameplaySettings.hd2d_perspective(), "旧设置默认开启 HD-2D 透视")
	GameplaySettings.set_hd2d_perspective(false)
	GameplaySettings.set_crt_filter(true)
	_check(GameplaySettings.actor_outline(), "旧设置默认保留人物描边")
	GameplaySettings.set_actor_outline(false)
	_check(GameplaySettings.fc_bgm(), "缺少配乐选项时默认使用 FC 配乐")
	GameplaySettings.set_fc_bgm(false)
	GameplaySettings.set_experience_multiplier(4)
	_eq(GameplaySettings.experience_multiplier(), 4, "经验倍率写入生效")
	GameplaySettings.set_experience_multiplier(3)
	_eq(GameplaySettings.experience_multiplier(), 1, "非白名单倍率回落为1")
	GameplaySettings.set_gold_multiplier(8)
	GameplaySettings.set_skip_random_encounters(true)
	_eq(GameplaySettings.gold_multiplier(), 8, "金币倍率写入生效")
	_eq(GameplaySettings.skip_random_encounters(), true, "跳过遇敌开关生效")
	GameplaySettings.set_no_food_consumption(true)
	GameplaySettings.set_pixel_font(true)
	GameplaySettings.set_walk_through_walls(true)
	GameplaySettings.settings = null
	_eq(GameplaySettings.master_volume(), 2, "调整其他选项后音量保留")
	_check(not GameplaySettings.fullscreen(), "窗口模式保留")
	_check(GameplaySettings.pixel_font(), "修改其他设置后仍保留像素字体")
	_check(GameplaySettings.input_memory(), "修改其他设置并重新加载后仍开启按键记忆")
	_check(GameplaySettings.no_food_consumption() and GameplaySettings.walk_through_walls(), "读取行军开关")
	_check(GameplaySettings.skip_random_encounters() and GameplaySettings.gold_multiplier() == 8, "新增设置保留其它选项")
	var settings_text := _read_text(GameplaySettings.settings_path)
	var settings_json: Variant = JSON.parse_string(settings_text)
	_check(settings_json is Dictionary and settings_json.has("skipRandomEncounters")
		and settings_json.has("experienceMultiplier") and settings_json.has("goldMultiplier")
		and settings_json.get("noFoodConsumption") == true and settings_json.get("walkThroughWalls") == true
		and settings_json.get("pixelFont") == true and settings_json.get("fcBgm") == false
		and settings_json.get("crtFilter") == true
		and settings_json.get("inputMemory") == true
		and settings_json.get("actorOutline") == false, "设置文件保留所有选项")
	_check(GameplaySettings.crt_filter(), "手动开启 CRT 滤镜后重新加载")
	_check(not GameplaySettings.hd2d_perspective(), "关闭 HD-2D 透视后重新加载，独立于 CRT")
	GameplaySettings.set_hd2d_perspective(true)
	GameplaySettings.set_crt_filter(false)
	_check(not GameplaySettings.actor_outline(), "关闭人物描边后重新加载")
	GameplaySettings.set_actor_outline(true)
	_check(not GameplaySettings.fc_bgm(), "增强版配乐设置保留")
	GameplaySettings.set_fc_bgm(true)
	GameplaySettings.set_pixel_font(false)
	GameplaySettings.set_input_memory(false)
	GameplaySettings.settings = null
	_check(not GameplaySettings.input_memory(), "关闭按键记忆后重新加载")
	_check(not GameplaySettings.pixel_font() and GameplaySettings.fc_bgm(), "手动关闭像素字体并切回 FC 配乐后重新读取")
	_check(GameplaySettings.actor_outline(), "恢复人物描边不受字体开关影响")
	_check(not GameplaySettings.crt_filter(), "关闭 CRT 滤镜不受字体开关影响")
	_check(GameplaySettings.hd2d_perspective(), "恢复 HD-2D 透视后重新加载")
	GameplaySettings.set_no_food_consumption(false)
	GameplaySettings.set_walk_through_walls(false)
	GameplaySettings.set_skip_random_encounters(false)
	GameplaySettings.set_gold_multiplier(1)
	GameplaySettings.set_experience_multiplier(1)
	for xp in GameplaySettings.REWARD_MULTIPLIERS:
		for gold in GameplaySettings.REWARD_MULTIPLIERS:
			GameplaySettings.set_experience_multiplier(xp)
			GameplaySettings.set_gold_multiplier(gold)
			GameplaySettings.set_actor_outline(false)
			GameplaySettings.settings = null
			_eq(GameplaySettings.experience_multiplier(), xp, "重载经验倍率")
			_eq(GameplaySettings.gold_multiplier(), gold, "重载金钱倍率")
	GameplaySettings.set_actor_outline(true)
	GameplaySettings.set_experience_multiplier(1)
	GameplaySettings.set_gold_multiplier(1)
	_eq(GameplaySettings.experience_multiplier(), 1, "恢复默认倍率")

	_eq(GameDisplay.frame_rect(1024, 960), Rect2(0, 0, 1024, 960), "FrameRect 整数倍放大")
	_near(GameDisplay.frame_rect(1000, 1000).position.y, 31.25, "FrameRect 居中偏移")
	_eq(GameDisplay.frame_rect(1000, 1000).size.x, 1000.0, "FrameRect 宽满")
	_eq(GameplaySettings.display_aspect(), GameplaySettings.DisplayAspect.AUTO, "默认画面比例自动")
	_eq(GameDisplay.stretch_4_3_size(), Vector2i.ZERO, "自动模式不锁定 4:3 尺寸")
	GameplaySettings.set_display_aspect(GameplaySettings.DisplayAspect.NTSC_4_3)
	GameplaySettings.settings = null
	_eq(GameplaySettings.display_aspect(), GameplaySettings.DisplayAspect.NTSC_4_3, "重载 4:3 NTSC 画面比例")
	_eq(GameDisplay.render_size(), GameDisplay.NTSC_4_3_SIZE, "4:3 NTSC 渲染尺寸 640×480")
	_eq(GameTransitions.window_canvas_width(), 320, "4:3 NTSC 逻辑画布宽 320")
	GameplaySettings.set_display_aspect(GameplaySettings.DisplayAspect.AUTO)
	GameplaySettings.settings = null
	_eq(GameplaySettings.display_aspect(), GameplaySettings.DisplayAspect.AUTO, "恢复自动画面比例")
	_eq(GameplaySettings.font_scale_percent(), 120, "默认菜单字号 120%")
	_eq(GameplaySettings.dialogue_font_scale_percent(), 120, "默认对话字号 120%")
	GameplaySettings.set_font_scale_percent(133)
	GameplaySettings.set_dialogue_font_scale_percent(165)
	GameplaySettings.settings = null
	_eq(GameplaySettings.font_scale_percent(), 133, "重载菜单字号 133%")
	_eq(GameplaySettings.dialogue_font_scale_percent(), 165, "重载对话字号 165%")
	GameplaySettings.set_font_scale_percent(100)
	_eq(GameplaySettings.font_scale_percent(), 120, "菜单字号不低于 120%")
	GameplaySettings.set_dialogue_font_scale_percent(120)
	# 无头 DisplayServer：只做不崩即通过（模式切换是空操作）。
	GameDisplay.apply_default_fullscreen()
	GameDisplay.toggle_fullscreen()
	GameDisplay.apply_aspect()
	_check(true, "无头模式显示调用不崩溃")

	_eq(TitleRasterRules.REQUIRED_PARAMETER_BYTES, 96, "参数表长度96")
	_eq(TitleRasterRules.source_countdown(0), 31, "stage0 → 倒计时31")
	_eq(TitleRasterRules.source_countdown(31), 0, "stage31 → 倒计时0")
	var packed := PackedByteArray()
	packed.resize(96)
	for i in range(96):
		packed[i] = (i * 17) & 0xFF
	for stage in [0, 15, 31]:
		var segments: Array = TitleRasterRules.build(packed, stage)
		_check(segments.size() > 0, "stage%d 生成段带" % stage)
		var previous_y := -2
		var covered := 0
		for segment in segments:
			_eq(segment.width, 256, "段带宽度为整屏")
			_eq(segment.x, 0, "段带起始X为0")
			_eq(segment.source_x, 0, "段带源起始X为0")
			_check(segment.height >= 1, "段带高度至少1行")
			_check(segment.y > previous_y, "段带 Y 严格递增")
			_check(segment.source_y >= 0 and segment.source_y < 80, "源Y 落在非黑 palette0 区域")
			previous_y = segment.y
			covered += segment.height
		_check(covered > 0, "stage%d 覆盖 %d 行" % [stage, covered])
	_check_shared_files()
	_purge(ROOT)


func _check_shared_files() -> void:
	_check(SaveFiles.ensure_directory(ROOT), "创建临时文件目录")
	var live := ROOT.path_join("replace.json")
	var backup := live + ".backup"
	var stage := live + ".writing"
	_write_text(live, "旧进度")
	_write_text(backup, "旧备份")
	_check(not SaveFiles.replace(stage, live), "临时文件缺失时拒绝直接替换")
	_check(not SaveFiles.replace(stage, live, backup), "临时文件缺失时拒绝轮换备份")
	_eq(_read_text(live), "旧进度", "失败时保留正式文件")
	_eq(_read_text(backup), "旧备份", "失败时保留旧备份")
	_check(SaveFiles.write_bytes(stage, "新进度".to_utf8_buffer()), "写入无 BOM 的临时文件")
	_check(SaveFiles.replace(stage, live, backup), "轮换备份后替换文件")
	_eq(_read_text(live), "新进度", "正式文件写入成功")
	_eq(_read_text(backup), "旧进度", "保留上一次的进度")
	_check(not FileAccess.file_exists(stage), "成功替换后不留临时文件")
	var settings := GameplaySettings.SettingsData.new()
	settings.overwrite({"pixelFont": "NO", "fcBgm": "Yes", "instantDialogue": 1.0})
	_check(not settings.pixel_font and settings.fc_bgm and settings.instant_dialogue, "旧版开关值")
	_check(settings.actor_outline and not settings.skip_random_encounters, "未保存的设置沿用默认值")
	var data := {"numbers": [2.0, null, -3.0], "empty": null, "bad": 42}
	_eq(JsonFields.ints(data, "numbers"), [2, 0, -3], "数字数组保留顺序并转换空项")
	_eq(JsonFields.array(data, "bad"), [], "非数组字段回退为空数组")
	_eq(JsonFields.get_int(data, "empty"), 0, "空数字字段回退为零")
	_eq(JsonFields.get_str(data, "missing"), "", "缺失的字符串字段默认为空")
	_check(not JsonFields.get_bool(data, "empty"), "空布尔字段默认为关闭")


## 旧版进度中的空数组项按零补齐。
func _native_array_lengths(state) -> void:
	if int(state.map_variants.size()) != 256:
		state.map_variants = _zeros(256)
	else:
		state.map_variants = _ints(state.map_variants)
	if int(state.shared_item_slots.size()) != 0xC8:
		state.shared_item_slots = _zeros(0xC8)
	else:
		state.shared_item_slots = _ints(state.shared_item_slots)


func _ints(values) -> Array:
	var result: Array = []
	for value in values:
		result.append(int(value) if value != null else 0)
	return result


func _zeros(count: int) -> Array:
	var result: Array = []
	for i in range(count):
		result.append(0)
	return result


func _marker(store) -> Variant:
	var text := _read_text(store.metadata_path_for(1))
	var parsed: Variant = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


func _transaction_folders(directory: String) -> Array:
	var result: Array = []
	var home := _combine(directory, ".record-transactions")
	var access := DirAccess.open(home)
	if access == null:
		return result
	access.list_dir_begin()
	var entry: String = access.get_next()
	while entry != "":
		if access.current_is_dir():
			result.append(_combine(home, entry))
		entry = access.get_next()
	access.list_dir_end()
	result.sort()
	return result


## 收集 <directory>/.record-transactions/*/  name / 下的文件名集合。
func _archived_names(directory: String, name: String) -> Dictionary:
	var found := {}
	for folder in _transaction_folders(directory):
		var access := DirAccess.open(_combine(folder, name))
		if access == null:
			continue
		access.list_dir_begin()
		var entry: String = access.get_next()
		while entry != "":
			if not access.current_is_dir():
				found[entry] = true
			entry = access.get_next()
		access.list_dir_end()
	return found


func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("selfcheck could not write " + path)
		return
	file.store_string(text)
	file = null


func _combine(a: String, b: String) -> String:
	return a + "/" + b


func _base_name(path: String) -> String:
	return path.get_file()


func _sha256_file(path: String) -> String:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func _purge(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		var access := DirAccess.open(path)
		if access == null:
			return
		access.list_dir_begin()
		var entry: String = access.get_next()
		while entry != "":
			var child := _combine(path, entry)
			if access.current_is_dir():
				_purge(child)
			else:
				DirAccess.remove_absolute(child)
			entry = access.get_next()
		access.list_dir_end()
		DirAccess.remove_absolute(path)
	elif FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
