## 整理稿按语意分行、分页。原始对白仍按 FA/FB/FC/FD 解析续行与等待。

class_name FieldTextLayout
extends RefCounted

var text: String = ""
var continue_pages: Array[bool] = []
var terminal_wait := false


func _init(text: String, continuations: Array[bool]) -> void:
	self.text = text
	continue_pages = continuations


static func from_revised(formatted: String, wait_at_end: bool) -> FieldTextLayout:
	var pages: Array[bool] = []
	pages.resize(formatted.count("\f"))
	pages.fill(false)
	var layout := FieldTextLayout.new(formatted, pages)
	layout.terminal_wait = wait_at_end
	return layout


## 手工断句优先。代入姓名、价格等以后若超宽，尽量从后半行的句读处断开。
static func wrap_chinese(body: String, columns: int) -> Array[String]:
	var lines: Array[String] = []
	for row in body.split("\n"):
		var rest := row
		while rest.length() > columns:
			var split_at := 0
			for i in range(columns, 0, -1):
				var prev := rest[i - 1]
				var next := rest[i]
				if "“‘「『（《【".contains(prev) or "，。！？、：；”’」』）》】…".contains(next):
					continue
				if prev.is_valid_int() and (next.is_valid_int() or "金点级名个万點級個萬".contains(next)):
					continue
				if split_at == 0:
					split_at = i
				if i * 2 < columns:
					break
				if "，。！？：；、”」』".contains(prev):
					split_at = i
					break
			if split_at == 0:
				split_at = columns
			lines.append(rest.left(split_at))
			rest = rest.substr(split_at)
		lines.append(rest)
	return lines


static func from_reference(formatted: String, raw):
	if raw == null:
		push_error("ArgumentNullException: raw")
		return null
	var breaks: Array[int] = []
	var i := 0
	while i < raw.size():
		var code: int = raw[i] & 255
		# A Chinese glyph's second byte is data, even when it equals
		# FA/FB/FC/FD. Inline helpers similarly own their operands.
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
			breaks.append(code)
		i += 1
	var text := ""
	var pages: Array[bool] = []
	var next := 0
	for j in range(formatted.length()):
		var glyph: int = formatted.unicode_at(j)
		if glyph != 10 and glyph != 12:
			text += formatted[j]
			continue
		if next >= breaks.size():
			push_error("Reference field break count mismatch.")
			return null
		var break_code: int = breaks[next]
		next += 1
		if (glyph == 10) != (break_code == 0xFA or break_code == 0xFB):
			push_error("Reference field break kind mismatch.")
			return null
		text += formatted[j]
		if break_code == 0xFA or break_code == 0xFC:
			text += " "
		if glyph == 12:
			pages.append(break_code == 0xFC)
	if next != breaks.size():
		push_error("Unmapped reference field breaks.")
		return null
	return new(text, pages)
