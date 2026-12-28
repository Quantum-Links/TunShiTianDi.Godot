## 野外设置写入 user://GameplaySettings.json，所有存档共用。
class_name GameplaySettings
extends RefCounted


const REWARD_MULTIPLIERS: Array = [1, 0, 2, 4, 8]
enum PortraitStyle { DEFAULT, FIRST, SECOND }
enum Language { SIMPLIFIED, TRADITIONAL }
enum VirtualButtons { OFF, AUTO, ON }


class SettingsData extends RefCounted:
	var instant_dialogue: bool = false
	var input_memory: bool = false
	var skip_random_encounters: bool = false
	var no_food_consumption: bool = false
	var walk_through_walls: bool = false
	var pixel_font: bool = true
	var portrait_style := PortraitStyle.DEFAULT
	var language := GameplaySettings.default_language()
	var crt_filter: bool = false
	var hd2d_perspective: bool = true
	var handheld_mode: bool = false
	var actor_outline: bool = true
	var virtual_buttons := VirtualButtons.AUTO
	var swap_touch_ab: bool = false
	## Show the fixed direction pad instead of steering by sliding anywhere on the screen.
	var touch_pad: bool = true
	var input_bindings: Dictionary = {}
	var master_volume := 4
	var fullscreen := true
	var fc_bgm: bool = true
	var experience_multiplier: int = 1
	var gold_multiplier: int = 1

	func to_dict() -> Dictionary:
		return {"instantDialogue": instant_dialogue,
			"inputMemory": input_memory,
			"skipRandomEncounters": skip_random_encounters,
			"noFoodConsumption": no_food_consumption,
			"walkThroughWalls": walk_through_walls,
			"pixelFont": pixel_font,
			"portraitStyle": portrait_style,
			"language": language,
			"crtFilter": crt_filter,
			"hd2dPerspective": hd2d_perspective,
			"handheldMode": handheld_mode,
			"actorOutline": actor_outline,
			"virtualButtons": virtual_buttons,
			"swapTouchAB": swap_touch_ab,
			"touchPad": touch_pad,
			"inputBindings": input_bindings,
			"masterVolumeStep": master_volume,
			"fullscreen": fullscreen,
			"fcBgm": fc_bgm,
			"experienceMultiplier": experience_multiplier,
			"goldMultiplier": gold_multiplier}

	## 旧版设置只覆盖已保存的字段，新选项沿用默认值。
	func overwrite(d: Dictionary) -> void:
		if d.has("instantDialogue"):
			instant_dialogue = JsonFields.saved_flag(d["instantDialogue"])
		if d.has("inputMemory"):
			input_memory = JsonFields.saved_flag(d["inputMemory"])
		if d.has("skipRandomEncounters"):
			skip_random_encounters = JsonFields.saved_flag(d["skipRandomEncounters"])
		if d.has("noFoodConsumption"):
			no_food_consumption = JsonFields.saved_flag(d["noFoodConsumption"])
		if d.has("walkThroughWalls"):
			walk_through_walls = JsonFields.saved_flag(d["walkThroughWalls"])
		if d.has("pixelFont"):
			pixel_font = JsonFields.saved_flag(d["pixelFont"], pixel_font)
		var style = d.get("portraitStyle")
		if (style is int or style is float) and int(style) in PortraitStyle.values():
			portrait_style = int(style) as PortraitStyle
		var saved_language = d.get("language")
		if (saved_language is int or saved_language is float) and int(saved_language) in Language.values():
			language = int(saved_language) as Language
		if d.has("crtFilter"):
			crt_filter = JsonFields.saved_flag(d["crtFilter"])
		if d.has("hd2dPerspective"):
			hd2d_perspective = JsonFields.saved_flag(d["hd2dPerspective"], hd2d_perspective)
		if d.has("handheldMode"):
			handheld_mode = JsonFields.saved_flag(d["handheldMode"])
		if d.has("actorOutline"):
			actor_outline = JsonFields.saved_flag(d["actorOutline"], actor_outline)
		if d.has("virtualButtons"):
			var saved_virtual = d["virtualButtons"]
			if saved_virtual is bool:
				virtual_buttons = VirtualButtons.ON if saved_virtual else VirtualButtons.OFF
			elif (saved_virtual is int or saved_virtual is float) and int(saved_virtual) in VirtualButtons.values():
				virtual_buttons = int(saved_virtual) as VirtualButtons
		if d.has("swapTouchAB"):
			swap_touch_ab = JsonFields.saved_flag(d["swapTouchAB"])
		if d.has("touchPad"):
			touch_pad = JsonFields.saved_flag(d["touchPad"], touch_pad)
		if d.get("inputBindings") is Dictionary:
			input_bindings = d["inputBindings"]
		var step = d.get("masterVolumeStep")
		if step is int or step is float:
			master_volume = clampi(int(step), 0, 4)
		if d.has("fullscreen"):
			fullscreen = JsonFields.saved_flag(d["fullscreen"], fullscreen)
		if d.has("fcBgm"):
			fc_bgm = JsonFields.saved_flag(d["fcBgm"], fc_bgm)
		if JsonFields.is_integer(d.get("experienceMultiplier")):
			experience_multiplier = int(d["experienceMultiplier"])
		if JsonFields.is_integer(d.get("goldMultiplier")):
			gold_multiplier = int(d["goldMultiplier"])


static var settings = null


## 测试用独立文件，避免切换开关时覆盖玩家设置。
static var settings_path := "user://GameplaySettings.json":
	set(value):
		if value != settings_path:
			settings = null
			settings_path = value


static func _current():
	if settings == null:
		settings = _load()
	return settings


static func skip_random_encounters() -> bool:
	return bool(_current().skip_random_encounters)


static func no_food_consumption() -> bool:
	return _current().no_food_consumption


static func walk_through_walls() -> bool:
	return _current().walk_through_walls


static func instant_dialogue() -> bool:
	return _current().instant_dialogue


static func input_memory() -> bool:
	return _current().input_memory


static func remembered_selection(previous: int) -> int:
	return previous if input_memory() else 0


static func portrait_style() -> PortraitStyle:
	return _current().portrait_style


static func set_portrait_style(value: int) -> void:
	_update_settings(func(data): data.portrait_style = value as PortraitStyle)


static func language() -> Language:
	return _current().language


static func set_language(value: int) -> void:
	_update_settings(func(data): data.language = value as Language)


## 设置菜单要进游戏后才打得开，标题和开场先按系统语言决定。台湾、香港、澳门用繁体。
static func default_language(locale := TranslationServer.get_locale()) -> Language:
	var parts := locale.replace("-", "_").split("_")
	if parts[0] != "zh" or parts.has("Hans"):
		return Language.SIMPLIFIED
	for region in ["Hant", "TW", "HK", "MO"]:
		if parts.has(region):
			return Language.TRADITIONAL
	return Language.SIMPLIFIED


static func pixel_font() -> bool:
	return _current().pixel_font


static func crt_filter() -> bool:
	return _current().crt_filter


static func hd2d_perspective() -> bool:
	return _current().hd2d_perspective


static func handheld_mode() -> bool:
	return _current().handheld_mode


static func actor_outline() -> bool:
	return _current().actor_outline


static func virtual_buttons() -> VirtualButtons:
	return _current().virtual_buttons


static func swap_touch_ab() -> bool:
	return _current().swap_touch_ab


static func touch_pad() -> bool:
	return _current().touch_pad


static func input_bindings() -> Dictionary:
	return _current().input_bindings


static func master_volume() -> int:
	return _current().master_volume


static func set_master_volume(step: int) -> void:
	_update_settings(func(data): data.master_volume = clampi(step, 0, 4))
	apply_volume()


static func apply_volume() -> void:
	var step := master_volume()
	AudioServer.set_bus_volume_db(0, linear_to_db(step * 0.25) if step > 0 else -80.0)
	AudioServer.set_bus_mute(0, step == 0)


static func fullscreen() -> bool:
	return _current().fullscreen


static func set_fullscreen(enabled: bool) -> void:
	_update_settings(func(data): data.fullscreen = enabled)


static func fc_bgm() -> bool:
	return _current().fc_bgm


static func experience_multiplier() -> int:
	return int(_current().experience_multiplier)


static func gold_multiplier() -> int:
	return int(_current().gold_multiplier)


static func set_skip_random_encounters(skip: bool) -> void:
	_update_settings(func(data): data.skip_random_encounters = skip)


static func set_no_food_consumption(enabled: bool) -> void:
	_update_settings(func(data): data.no_food_consumption = enabled)


static func set_walk_through_walls(enabled: bool) -> void:
	_update_settings(func(data): data.walk_through_walls = enabled)


static func set_instant_dialogue(enabled: bool) -> void:
	_update_settings(func(data): data.instant_dialogue = enabled)


static func set_input_memory(enabled: bool) -> void:
	_update_settings(func(data): data.input_memory = enabled)


static func set_pixel_font(enabled: bool) -> void:
	_update_settings(func(data): data.pixel_font = enabled)


static func set_crt_filter(enabled: bool) -> void:
	_update_settings(func(data): data.crt_filter = enabled)


static func set_hd2d_perspective(enabled: bool) -> void:
	_update_settings(func(data): data.hd2d_perspective = enabled)


static func set_handheld_mode(enabled: bool) -> void:
	_update_settings(func(data): data.handheld_mode = enabled)


static func set_actor_outline(enabled: bool) -> void:
	_update_settings(func(data): data.actor_outline = enabled)


static func set_virtual_buttons(value) -> void:
	var mode: VirtualButtons
	if value is bool:
		mode = VirtualButtons.ON if value else VirtualButtons.OFF
	elif (value is int or value is float) and int(value) in VirtualButtons.values():
		mode = int(value) as VirtualButtons
	else:
		mode = VirtualButtons.AUTO
	_update_settings(func(data): data.virtual_buttons = mode)


static func set_touch_pad(enabled: bool) -> void:
	_update_settings(func(data): data.touch_pad = enabled)


static func set_input_bindings(bindings: Dictionary, swap_ab: bool) -> void:
	_update_settings(func(data):
		data.input_bindings = bindings
		data.swap_touch_ab = swap_ab)


static func set_fc_bgm(enabled: bool) -> void:
	_update_settings(func(data): data.fc_bgm = enabled)


static func set_experience_multiplier(multiplier: int) -> void:
	_update_settings(func(data): data.experience_multiplier = _valid_multiplier(multiplier))


static func set_gold_multiplier(multiplier: int) -> void:
	_update_settings(func(data): data.gold_multiplier = _valid_multiplier(multiplier))


static func _valid_multiplier(multiplier: int) -> int:
	return multiplier if REWARD_MULTIPLIERS.find(multiplier) >= 0 else 1


static func _load():
	var data := SettingsData.new()
	var path := settings_path
	if FileAccess.file_exists(path):
		var read := SaveFiles.read_text(path)
		if not read[0]:
			push_warning(str(read[2]))
			return data
		var parsed: Variant = JSON.parse_string(read[1])
		if parsed is Dictionary:
			data.overwrite(parsed)
	data.experience_multiplier = _valid_multiplier(data.experience_multiplier)
	data.gold_multiplier = _valid_multiplier(data.gold_multiplier)
	return data


static func _update_settings(update: Callable) -> void:
	# 连续修改沿用当前生效的整份配置，避免一次读取失败重置其他选项。
	var data = _current()
	update.call(data)
	var path := settings_path
	var temporary := path + "." + SaveFiles.new_id() + ".tmp"
	if not SaveFiles.ensure_directory(path.get_base_dir()):
		push_warning("Could not create settings directory: " + path)
		return
	var bytes := JSON.stringify(data.to_dict()).to_utf8_buffer()
	if not SaveFiles.write_bytes(temporary, bytes) or not SaveFiles.replace(temporary, path):
		push_warning("Could not save gameplay settings: " + path)
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(temporary)


## 奖励提示只显示实际入账的数额。
static func boosted_reward(base_reward: int, multiplier: int, current: int, cap: int) -> int:
	var remaining: int = maxi(0, cap - maxi(0, current))
	return mini(remaining, maxi(0, base_reward) * multiplier)
