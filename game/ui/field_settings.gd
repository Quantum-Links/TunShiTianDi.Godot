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
	var display := "字体、大小、头像、缩放、比例"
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
		var virtual_keys := _toggle("虚拟按键", GameplaySettings.virtual_buttons(), func(enabled: bool):
			GameplaySettings.set_virtual_buttons(enabled)
			app.touch_controls.refresh_controls())
		virtual_keys.read_index = GameplaySettings.virtual_buttons
		virtual_keys.hint = "关闭后双指轻点屏幕即可恢复"
		entries.append(virtual_keys)
	entries.append(Option.new("语言", ["简体中文", "繁體中文"], GameplaySettings.language(), GameplaySettings.set_language))
	_show_group(app, entries)


static func _percent_option(caption: String, min_pct: int, max_pct: int, getter: Callable, setter: Callable) -> Option:
	var labels: Array = []
	for pct in range(min_pct, max_pct + 1):
		labels.append("%d%%" % pct)
	var current := int(getter.call()) - min_pct
	var option := Option.new(caption, labels, clampi(current, 0, labels.size() - 1), func(i: int):
		setter.call(min_pct + i))
	option.read_index = func():
		return clampi(int(getter.call()) - min_pct, 0, labels.size() - 1)
	return option


static func _show_display(app) -> void:
	var font_option := Option.new("字体风格", ["黑体", "像素"], int(GameplaySettings.pixel_font()),
			func(i: int): GameplaySettings.set_pixel_font(i == 1))
	font_option.read_index = func(): return int(GameplaySettings.pixel_font())
	var entries := [
		font_option,
		_percent_option("菜单大小", GameplaySettings.FONT_SCALE_MIN, GameplaySettings.FONT_SCALE_MAX,
				GameplaySettings.font_scale_percent, GameplaySettings.set_font_scale_percent),
		_percent_option("对话大小", GameplaySettings.DIALOGUE_FONT_SCALE_MIN, GameplaySettings.DIALOGUE_FONT_SCALE_MAX,
				GameplaySettings.dialogue_font_scale_percent, GameplaySettings.set_dialogue_font_scale_percent),
		Option.new("战斗缩放", ["标准 100%", "放大 125%", "特写 145%"], GameplaySettings.battle_zoom(), GameplaySettings.set_battle_zoom),
		Option.new("武将头像", ["默认", "一代", "二代"], GameplaySettings.portrait_style(), GameplaySettings.set_portrait_style),
		_toggle("人物描边", GameplaySettings.actor_outline(), GameplaySettings.set_actor_outline),
		_toggle("CRT滤镜", GameplaySettings.crt_filter(), GameplaySettings.set_crt_filter),
		_toggle("HD-2D透视", GameplaySettings.hd2d_perspective(), GameplaySettings.set_hd2d_perspective),
		Option.new("画面比例", ["自动", "4:3 NTSC"], GameplaySettings.display_aspect(), func(i: int):
			GameplaySettings.set_display_aspect(i)
			GameDisplay.apply_aspect()
			app.touch_controls.refresh_controls()),
	]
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
