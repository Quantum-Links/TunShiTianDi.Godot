## 野外设置写入 user://GameplaySettings.json，所有存档共用。
class_name GameplaySettings
extends RefCounted


const REWARD_MULTIPLIERS: Array = [1, 0, 2, 4, 8]
const FONT_SCALE_MIN := 120
const FONT_SCALE_DEFAULT := 137
const FONT_SCALE_MAX := 180
const DIALOGUE_FONT_SCALE_MIN := 120
const DIALOGUE_FONT_SCALE_DEFAULT := 160
const DIALOGUE_FONT_SCALE_MAX := 200
enum PortraitStyle { DEFAULT, FIRST, SECOND }
enum Language { SIMPLIFIED, TRADITIONAL }
enum DisplayAspect { AUTO, NTSC_4_3 }
enum BattleZoom { STANDARD, LARGE, CLOSEUP }
const BATTLE_ZOOM_FACTORS: Array[float] = [1.0, 1.25, 1.45]


class SettingsData extends RefCounted:
	var instant_dialogue: bool = false
	var input_memory: bool = false
	var skip_random_encounters: bool = false
	var no_food_consumption: bool = false
	var walk_through_walls: bool = false
	var pixel_font: bool = false
	var portrait_style := PortraitStyle.DEFAULT
	var language := GameplaySettings.default_language()
	var display_aspect := DisplayAspect.AUTO
	var font_scale_percent := FONT_SCALE_DEFAULT
	var dialogue_font_scale_percent := DIALOGUE_FONT_SCALE_DEFAULT
	var battle_zoom := BattleZoom.CLOSEUP
	var crt_filter: bool = false
	var hd2d_perspective: bool = true
	var actor_outline: bool = true
	var virtual_buttons: bool = true
	var swap_touch_ab: bool = false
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
			"displayAspect": display_aspect,
			"fontScalePercent": font_scale_percent,
			"dialogueFontScalePercent": dialogue_font_scale_percent,
			"battleZoom": battle_zoom,
			"crtFilter": crt_filter,
			"hd2dPerspective": hd2d_perspective,
			"actorOutline": actor_outline,
			"virtualButtons": virtual_buttons,
			"swapTouchAB": swap_touch_ab,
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
		var aspect = d.get("displayAspect")
		if aspect is int or aspect is float:
			var aspect_int := int(aspect)
			display_aspect = DisplayAspect.NTSC_4_3 if aspect_int >= 1 else DisplayAspect.AUTO
		var fscale = d.get("fontScalePercent")
		if fscale is int or fscale is float:
			font_scale_percent = clampi(int(fscale), FONT_SCALE_MIN, FONT_SCALE_MAX)
		var dfscale = d.get("dialogueFontScalePercent")
		if dfscale is int or dfscale is float:
			dialogue_font_scale_percent = clampi(int(dfscale), DIALOGUE_FONT_SCALE_MIN, DIALOGUE_FONT_SCALE_MAX)
		var bzoom = d.get("battleZoom")
		if (bzoom is int or bzoom is float) and int(bzoom) in BattleZoom.values():
			battle_zoom = int(bzoom) as BattleZoom
		if d.has("crtFilter"):
			crt_filter = JsonFields.saved_flag(d["crtFilter"])
		if d.has("hd2dPerspective"):
			hd2d_perspective = JsonFields.saved_flag(d["hd2dPerspective"], hd2d_perspective)
		if d.has("actorOutline"):
			actor_outline = JsonFields.saved_flag(d["actorOutline"], actor_outline)
		if d.has("virtualButtons"):
			virtual_buttons = JsonFields.saved_flag(d["virtualButtons"], virtual_buttons)
		if d.has("swapTouchAB"):
			swap_touch_ab = JsonFields.saved_flag(d["swapTouchAB"])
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


static func display_aspect() -> DisplayAspect:
	return _current().display_aspect


static func set_display_aspect(value: int) -> void:
	var aspect := DisplayAspect.NTSC_4_3 if value >= 1 else DisplayAspect.AUTO
	_update_settings(func(data): data.display_aspect = aspect)


static func font_scale_percent() -> int:
	return int(_current().font_scale_percent)


static func font_scale() -> float:
	return float(font_scale_percent()) / 100.0


static func set_font_scale_percent(percent: int) -> void:
	var clamped := clampi(percent, FONT_SCALE_MIN, FONT_SCALE_MAX)
	_update_settings(func(data): data.font_scale_percent = clamped)


static func dialogue_font_scale_percent() -> int:
	return int(_current().dialogue_font_scale_percent)


static func dialogue_font_scale() -> float:
	return float(dialogue_font_scale_percent()) / 100.0


static func set_dialogue_font_scale_percent(percent: int) -> void:
	var clamped := clampi(percent, DIALOGUE_FONT_SCALE_MIN, DIALOGUE_FONT_SCALE_MAX)
	_update_settings(func(data): data.dialogue_font_scale_percent = clamped)


static func battle_zoom() -> BattleZoom:
	return _current().battle_zoom


static func battle_zoom_factor() -> float:
	var idx := clampi(int(_current().battle_zoom), 0, BATTLE_ZOOM_FACTORS.size() - 1)
	return BATTLE_ZOOM_FACTORS[idx]


static func set_battle_zoom(value: int) -> void:
	var clamped := clampi(value, 0, BATTLE_ZOOM_FACTORS.size() - 1) as BattleZoom
	_update_settings(func(data): data.battle_zoom = clamped)


static func pixel_font() -> bool:
	return _current().pixel_font


static func crt_filter() -> bool:
	return _current().crt_filter


static func hd2d_perspective() -> bool:
	return _current().hd2d_perspective


static func actor_outline() -> bool:
	return _current().actor_outline


static func virtual_buttons() -> bool:
	return _current().virtual_buttons


static func swap_touch_ab() -> bool:
	return _current().swap_touch_ab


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


static func set_actor_outline(enabled: bool) -> void:
	_update_settings(func(data): data.actor_outline = enabled)


static func set_virtual_buttons(enabled: bool) -> void:
	_update_settings(func(data): data.virtual_buttons = enabled)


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
