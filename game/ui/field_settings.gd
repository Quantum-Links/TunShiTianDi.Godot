class_name FieldSettings
extends RefCounted
## 设置只分两层。首页列出各组内容，进入一组后沿用行内调节和菜单按键。


class Link extends MenuEntry:
	var summary: String

	func _init(label: String, detail: String, open: Callable) -> void:
		summary = detail
		super(label, open)


## 设置行就地更新，键盘、手柄和触屏共用同一套方向键处理。
class Option extends MenuEntry:
	var caption: String
	var hint := ""
	var choices: Array
	# 也能从菜单外改变的选项（如双指恢复虚拟键）实时读取当前值。
	var read_index: Callable
	var index: int:
		get: return int(read_index.call()) if read_index.is_valid() else index
	var apply_value: Callable
	var value_text: String:
		get: return str(choices[index])

	func _init(label: String, options: Array, current: int, setter: Callable) -> void:
		caption = label
		choices = options
		index = current
		apply_value = setter
		super(caption + "　" + value_text, advance)

	# 确认键保留单键轮换，方向键的边界和两侧箭头共用同一判定。
	func advance() -> void:
		_set_choice((index + 1) % choices.size())

	func can_adjust(direction: int) -> bool:
		return index + direction >= 0 and index + direction < choices.size()

	func adjust(direction: int) -> bool:
		if not can_adjust(direction):
			return false
		_set_choice(index + direction)
		return true

	func _set_choice(next: int) -> void:
		index = next
		apply_value.call(next)
		menu_label = caption + "　" + value_text


static func _toggle(label: String, enabled: bool, setter: Callable) -> Option:
	return Option.new(label, ["关闭", "开启"], int(enabled),
			func(index: int): setter.call(index == 1))


static func _reward(label: String, getter: Callable, setter: Callable) -> Option:
	var levels := GameplaySettings.REWARD_MULTIPLIERS.duplicate()
	levels.sort()
	var labels := levels.map(func(n): return str(n) + "倍")
	var option := Option.new(label, labels, levels.find(getter.call()),
			func(index: int): setter.call(levels[index]))
	option.read_index = func(): return levels.find(getter.call())
	return option


static func show(app, selection := 0) -> void:
	var common := "文字、音量、音乐、按键记忆、语言"
	var display := "字体、头像、描边、CRT、HD-2D"
	var mapping := "键盘、手柄"
	if GameDisplay.touch_enabled:
		common = "文字、音量、音乐、按键记忆、虚拟键、语言"
		mapping += "、触屏按键"
	if GameDisplay.can_toggle_fullscreen():
		display += "、全屏"
	var entries := [
		Link.new("常用设置", common, _show_common.bind(app)),
		Link.new("画面设置", display, _show_display.bind(app)),
		Link.new("游戏辅助", "遇敌、经验、金钱、兵粮、穿墙", _show_assists.bind(app)),
		Link.new("按键映射", mapping, _show_mapping.bind(app)),
		Link.new("返回标题界面", "未保存的进度会丢失", GameOpening.return_from_field.bind(app)),
	]
	var back := GameMenus.show_commands.bind(app, GameMenus.FieldCommand.SETTINGS)
	GameMenus.show_field_utility_menu(app, "设置", entries, back, GameMenus.FieldCommand.SETTINGS)
	app.menu.selection = clampi(GameplaySettings.remembered_selection(selection), 0, entries.size() - 1)


static func _show_group(app, entries: Array) -> void:
	var index: int = app.menu.selection
	var title: String = app.menu.entries[index].menu_label
	GameMenus.show_field_utility_menu(app, title, entries, show.bind(app, index), GameMenus.FieldCommand.SETTINGS)


static func _show_common(app) -> void:
	var volume := GameplaySettings.master_volume()
	var entries := [
		Option.new("文字速度", ["正常", "瞬间"], int(GameplaySettings.instant_dialogue()),
				func(i: int): GameplaySettings.set_instant_dialogue(i == 1)),
		Option.new("音量", ["0%", "25%", "50%", "75%", "100%"], volume,
				GameplaySettings.set_master_volume),
		Option.new("背景音乐", ["FC版", "增强版"], int(not GameplaySettings.fc_bgm()),
				func(i: int): GameplaySettings.set_fc_bgm(i == 0)),
		_toggle("按键记忆", GameplaySettings.input_memory(), GameplaySettings.set_input_memory),
	]
	if GameDisplay.touch_enabled:
		var virtual_keys := Option.new("虚拟按键", ["关闭", "自动", "开启"],
				GameplaySettings.virtual_buttons(), func(i: int):
			GameplaySettings.set_virtual_buttons(i)
			app.touch_controls.refresh_controls())
		virtual_keys.read_index = GameplaySettings.virtual_buttons
		virtual_keys.hint = "关闭后双指轻点屏幕即可恢复"
		entries.append(virtual_keys)
	entries.append(Option.new("语言", ["简体中文", "繁體中文"], GameplaySettings.language(), GameplaySettings.set_language))
	_show_group(app, entries)


static func _show_display(app) -> void:
	var entries := [
		_toggle("像素字体", GameplaySettings.pixel_font(), GameplaySettings.set_pixel_font),
		Option.new("武将头像", ["默认", "一代", "二代"], GameplaySettings.portrait_style(), GameplaySettings.set_portrait_style),
		_toggle("人物描边", GameplaySettings.actor_outline(), GameplaySettings.set_actor_outline),
		_toggle("CRT滤镜", GameplaySettings.crt_filter(), GameplaySettings.set_crt_filter),
		_toggle("HD-2D透视", GameplaySettings.hd2d_perspective(), GameplaySettings.set_hd2d_perspective),
	]
	if not GameDisplay.touch_enabled:
		entries.append(_toggle("掌机性能模式", GameplaySettings.handheld_mode(), GameplaySettings.set_handheld_mode))
	if GameDisplay.can_toggle_fullscreen():
		entries.append(MenuEntry.new(_screen_label(), _toggle_screen.bind(app)))
	_show_group(app, entries)


static func _screen_label() -> String:
	return "切换到窗口" if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN else "切换到全屏"


static func _toggle_screen(app) -> void:
	GameDisplay.toggle_fullscreen()
	app.menu.entries[app.menu.selection].menu_label = _screen_label()


static func _show_assists(app) -> void:
	_show_group(app, [
		_toggle("随机遇敌", not GameplaySettings.skip_random_encounters(),
				func(enabled: bool): GameplaySettings.set_skip_random_encounters(not enabled)),
		_reward("战斗经验", GameplaySettings.experience_multiplier, GameplaySettings.set_experience_multiplier),
		_reward("战斗金钱", GameplaySettings.gold_multiplier, GameplaySettings.set_gold_multiplier),
		_toggle("兵粮不消耗", GameplaySettings.no_food_consumption(), GameplaySettings.set_no_food_consumption),
		_toggle("穿墙", GameplaySettings.walk_through_walls(), GameplaySettings.set_walk_through_walls),
	])


static func _show_mapping(app) -> void:
	app.menu = InputMappingMenu.new(app.touch_controls, show.bind(app, app.menu.selection))
	GameFieldOverview.present_field_list(app, GameMenus.FieldCommand.SETTINGS)
