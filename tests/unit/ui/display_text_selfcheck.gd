extends SceneTree
## 繁体显示：对照表、设置读写、分页与续行、字体缺字。
## 案例由 tools/zh_hant/build_table.py 产生，已和 OpenCC 逐条比对过。

const CASES := "res://tests/fixtures/zh_hant_cases.json"
const FONTS := ["res://assets/ui/pixel/grid_8.otf", "res://assets/ui/pixel/grid_10.otf",
	"res://assets/ui/pixel/grid_12.otf", "res://assets/ui/tstd_serif.otf"]

var _fails := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  ok  ", label)
	else:
		_fails += 1
		printerr("  FAIL ", label)


## 只列前几条，避免一个错误洗掉整份记录。
func _none(bad: Array, label: String) -> void:
	_check(bad.is_empty(), label if bad.is_empty() else "%s，%d 处不符：%s" % [label, bad.size(), bad.slice(0, 5)])


func _initialize() -> void:
	var cases: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	_conversion(cases)
	_settings()
	_dialogue_pages()
	_glyphs(cases)
	print("SMOKE DISPLAY TEXT %s FAILS=%d" % ["OK" if _fails == 0 else "FAILED", _fails])
	quit(0 if _fails == 0 else 1)


func _conversion(cases: Dictionary) -> void:
	_check(cases.size() > 4000, "已加载案例：%d 条" % cases.size())
	var wrong := []
	var resized := []
	for source: String in cases:
		var shown := DisplayText.to_traditional(source)
		if shown != cases[source]:
			wrong.append([source, shown, cases[source]])
		if shown.length() != source.length():
			resized.append(source)
	_none(wrong, "转换结果与对照表工具相同")
	_none(resized, "转换前后长度相同")
	_check(DisplayText.to_traditional("家\n　伙") == "傢\n　伙" and DisplayText.to_traditional("家") == "家",
			"词组跨行仍按上下文转换，缩进保留")
	_check(DisplayText.to_traditional("Lv.12 ▲") == "Lv.12 ▲", "没有中文的文字不变")


func _settings() -> void:
	var expected := {"zh_TW": 1, "zh_HK": 1, "zh_MO": 1, "zh_Hant": 1, "zh_Hant_TW": 1, "zh-TW": 1,
		"zh_CN": 0, "zh_Hans_HK": 0, "zh_SG": 0, "zh": 0, "en_US": 0, "ja_JP": 0}
	_none(expected.keys().filter(func(key): return GameplaySettings.default_language(key) != expected[key]),
			"默认语言按系统语言决定")

	GameplaySettings.settings_path = "user://DisplayTextCheck.json"
	var stored := {"pixelFont": false}
	var reload := func() -> void:
		var file := FileAccess.open(GameplaySettings.settings_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(stored))
		file.close()
		GameplaySettings.settings = null
	reload.call()
	_check(GameplaySettings.language() == GameplaySettings.default_language() and not GameplaySettings.pixel_font(),
			"旧设置文件没有语言字段时用默认值，其他字段照读")
	for broken in ["1", 7, -1, null, {}]:
		stored = {"language": broken}
		reload.call()
		_check(GameplaySettings.language() == GameplaySettings.default_language(), "语言字段损坏时用默认值：%s" % [broken])

	for language: int in GameplaySettings.Language.values():
		GameplaySettings.set_language(language)
		var shown := DisplayText.localize("设置")
		_check(shown == ["设置", "設定"][language], "切换后立即生效：" + shown)
		GameplaySettings.settings = null
		_check(GameplaySettings.language() == language, "重新读档后仍记得语言 %d" % language)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameplaySettings.settings_path))


## 对白逐页转换，续行时旧行会和新文字相接。两者都不能让字改变，否则画面上会跳字。
func _dialogue_pages() -> void:
	var db = RomDatabase.load_data()
	SongUiFont.database = db
	var formatter := RomTextFormatter.new(db)
	var split := []
	var jumped := []
	var joins := 0
	for id: int in db.dialogues:
		var visible: String = formatter.format(db.dialogue(id), null)
		var layout = db.reference_field_layout(id, visible)
		var text: String = visible if layout == null else layout.text
		var whole := _bare(DisplayText.to_traditional(text))
		for portrait: bool in [false, true]:
			var panel := DialoguePanel.new(text, 0, Callable(), formatter, portrait, Callable())
			if layout != null:
				panel.set_source_page_continuations(layout.continue_pages)
			var pages := DisplayText.to_traditional(panel.current)
			for part: String in panel.parts:
				pages += DisplayText.to_traditional(part)
			if not whole.is_empty() and _bare(pages) != whole:
				split.append("%03X" % id)
			while not panel.completed:
				panel.complete_typing_for_validation()
				var before := panel.current
				panel.continue_page()
				if not panel.completed and panel.revealed > 0:
					joins += 1
					if _tail(DisplayText.to_traditional(before)) != DisplayText.to_traditional(panel.current).left(panel.revealed - 1):
						jumped.append("%03X" % id)
		# 战斗窗口每行 144 像素，三行一页。
		var battle := ""
		var shown := ""
		for part in text.split("\f"):
			var lines: Array = formatter.wrap_text(part, 144)
			for first in range(0, lines.size(), 3):
				var page := "\n".join(lines.slice(first, first + 3))
				battle += DisplayText.to_traditional(page)
				if not shown.is_empty():
					joins += 1
					var kept := _tail(shown)
					if _tail(DisplayText.to_traditional(shown)) != DisplayText.to_traditional(kept + "\n" + page).left(kept.length()):
						jumped.append("%03X" % id)
					page = kept + "\n" + page
				shown = page
		if _bare(battle) != whole:
			split.append("%03X 战斗" % id)
	_none(split, "对白逐页转换与整段转换相同")
	_check(joins > 500, "已检查的续行接点：%d 处" % joins)
	_none(jumped, "续行时已显示的字不变")


func _bare(text: String) -> String:
	for blank in ["\n", "\f", " ", "　"]:
		text = text.replace(blank, "")
	return text


func _tail(text: String) -> String:
	var lines := text.split("\n")
	return "\n".join(lines.slice(maxi(0, lines.size() - 3)))


func _glyphs(cases: Dictionary) -> void:
	var needed := {}
	for source: String in cases:
		for glyph in source + cases[source]:
			if glyph.unicode_at(0) >= 0x3400 and glyph.unicode_at(0) <= 0x9FFF:
				needed[glyph] = true
	for path: String in FONTS:
		var font: FontFile = load(path)
		_none(needed.keys().filter(func(glyph: String): return not font.has_char(glyph.unicode_at(0))),
				"%s 简繁 %d 个汉字都有字形" % [path.get_file(), needed.size()])
