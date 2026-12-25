class_name DisplayText
extends RefCounted
## 原始文字一律是简体。画到画面前才按语言设置转成台湾繁体，游戏逻辑和存档不受影响。
## 同一段文字只能转一次。逐字显示要先转整页再截取，否则已出现的字会变。

const TABLE := "res://assets/resources/Localization/zh_hant.json"
const CACHE_LIMIT := 2048

static var _phrases: Dictionary = {}
static var _characters: Dictionary = {}
## 每个开头字对应的最长词组长度，没有词组的字不必截取子字符串。
static var _longest: Dictionary = {}
static var _cache: Dictionary = {}


static func localize(text: String) -> String:
	if GameplaySettings.language() != GameplaySettings.Language.TRADITIONAL:
		return text
	var known = _cache.get(text)
	if known == null:
		if _cache.size() >= CACHE_LIMIT:
			_cache.clear()
		known = to_traditional(text)
		_cache[text] = known
	return known


## 换行与续行缩进只影响排版，转换时跳过，完成后放回原位。转换前后长度相同。
static func to_traditional(text: String) -> String:
	if not text.contains("\n"):
		return _convert(text)
	var body := ""
	var kept := PackedInt32Array()
	var after_break := false
	for i in text.length():
		var glyph := text[i]
		after_break = glyph == "\n" or (after_break and (glyph == " " or glyph == "　"))
		if not after_break:
			body += glyph
			kept.append(i)
	var converted := _convert(body)
	var result := text
	for i in kept.size():
		if converted[i] != body[i]:
			result[kept[i]] = converted[i]
	return result


static func _convert(text: String) -> String:
	if _characters.is_empty():
		_load()
	var result := ""
	var i := 0
	while i < text.length():
		var glyph := text[i]
		var hit = null
		var size := mini(_longest.get(glyph, 1), text.length() - i)
		while size > 1:
			hit = _phrases.get(text.substr(i, size))
			if hit != null:
				break
			size -= 1
		if hit == null:
			size = 1
			hit = _characters.get(glyph, glyph)
		result += hit
		i += size
	return result


static func _load() -> void:
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
	_characters = table["characters"]
	_phrases = table["phrases"]
	for phrase: String in _phrases:
		_longest[phrase[0]] = maxi(_longest.get(phrase[0], 1), phrase.length())
