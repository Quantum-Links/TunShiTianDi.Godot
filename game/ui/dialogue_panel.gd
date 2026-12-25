class_name DialoguePanel
extends RefCounted
## 对话分页、逐字显示和等待输入。野外对话框随当前画布宽度调整位置。

var parts: Array = []  # Queue<string>：每页已 Wrap 拼 "\n" 的文本
var completion: Callable = Callable()
var glyph_sound: Callable = Callable()
var portrait: bool = false
var automatic_completion: bool = false
var formatter: RomTextFormatter = null
var text_speed_raw: int = 0
var instant_text := false
var newline_frames: int = 8
var completed: bool = false
var speaker: int = 0
var speaker_name = null
var field_canvas_width: int = GameDisplay.LOGICAL_WIDTH
static var field_name_color := Color8(226, 226, 226, 255)
const FIELD_BODY_LINE_HEIGHT: float = 129.33 * 42.0 / 90.0

# Source record-officer body: its finalD442 has no generic footer
# prompt. Other existing field/CG dialogue callers keep their style.
var source_record_window: bool = false
# Legacy opt-in retained for callers without typed source controls.
# Source field consumers configure FC/FD individually below.
var source_retain_page_rows: bool = false
var source_page_continuations = null  # Array[bool] 或 null（HasSourcePageControls 判据）
var source_trailing_pages: int = 0
var _wrapped_breaks: Array[int] = []

var source_held_confirmation: bool = false
# Some original callers own their final D456 delay themselves.
var source_final_held_confirmation: bool = false
var source_confirmation_ticks: int = 0
var page_hold := DialogueWaitRules.PageHold.new()
var current: String = ""
var revealed: int = 0
var elapsed: float = 0.0

var has_source_page_controls: bool:
	get: return source_page_continuations != null

func set_source_page_continuations(continuations) -> void:
	# 姓名和数值代入后产生的额外分页只换页，不继承原稿下一段的续行标记。
	if continuations != null and not _wrapped_breaks.is_empty():
		continuations = continuations.duplicate()
		for index in _wrapped_breaks:
			continuations.insert(index, false)
	# The legacy constructor trims terminal form feeds. In a typed
	# source stream they are real FC/FD waits, even with no following
	# visible glyph, so restore those empty continuation parts.
	if continuations != null and continuations.size() == parts.size() + source_trailing_pages:
		while source_trailing_pages > 0:
			parts.append("")
			source_trailing_pages -= 1
	if continuations == null or continuations.size() != parts.size():
		push_error("ArgumentException: Source field page count mismatch. (continuations)")
		return
	source_page_continuations = continuations.duplicate()

var is_typing: bool:
	get: return revealed < current.length()

var is_last_page: bool:
	get: return parts.size() == 0

var actor_window_bounds: Rect2i:
	get: return field_frame(field_canvas_width)

var field_portrait_bounds:
	get:
		return field_profile(field_frame(field_canvas_width), field_scale(field_canvas_width)) if portrait else null

# Dialogue Panel's CanvasScaler matches width and height against 1920×1080 with a 0.2 height weight.
static func field_scale(canvas_width: int) -> float:
	canvas_width = GameDisplay.hud_width(canvas_width)
	if GameDisplay.touch_enabled or GameDisplay.is_stretch_4_3():
		return minf(0.25, (canvas_width - 8.0) / 1400.0)
	return GameDisplay.LOGICAL_HEIGHT / 1080.0 * pow(float(canvas_width) / (float(GameDisplay.LOGICAL_HEIGHT) * (1920.0 / 1080.0)), 0.8)

static func field_profile(frame: Rect2i, scale: float) -> Rect2i:
	var size := mini(62, roundi(288.0 * scale))
	var name_h := maxi(14, roundi(10.0 * GameplaySettings.font_scale()) + 3)
	return Rect2i(frame.position.x + 6, frame.end.y - name_h - 4 - size, size, size)


static func _body_size(scale: float) -> int:
	var points := roundi(42.0 * scale)
	return maxi(10, points)


static func _wrap_columns(has_portrait: bool) -> int:
	var canvas_w := 320 if GameDisplay.is_stretch_4_3() else GameTransitions.window_canvas_width()
	if canvas_w <= 0:
		canvas_w = 320
	var scale := field_scale(canvas_w)
	var frame := field_frame(canvas_w)
	var left := (field_profile(frame, scale).end.x + 6) if has_portrait else (frame.position.x + 8)
	var avail := float(frame.end.x - left - 6)
	var char_w := float(_body_size(scale)) * GameplaySettings.dialogue_font_scale()
	return maxi(10, floori(avail / maxf(1.0, char_w)))


static func _line_height(scale: float) -> int:
	var base := roundi(FIELD_BODY_LINE_HEIGHT * scale)
	if GameplaySettings.pixel_font():
		base = maxi(10, base)
	var scaled := ceili(float(_body_size(scale)) * GameplaySettings.dialogue_font_scale() * 1.16)
	return maxi(base, scaled)


static func field_frame(canvas_width: int) -> Rect2i:
	canvas_width = GameDisplay.hud_width(canvas_width)
	var scale := field_scale(canvas_width)
	var width := roundi(1400.0 * scale)
	var height := roundi(240.0 * scale)
	if GameplaySettings.pixel_font():
		# 按完整一行预留当前对话字号对应的列数。逐字显示期间字号保持不变。
		var advance := PixelUiFont.full_width(_body_size(scale)) * GameplaySettings.dialogue_font_scale()
		var portrait_line := roundi(295.0 * scale) + ceili(maxi(10, floori(24.0 / GameplaySettings.dialogue_font_scale())) * advance)
		var plain_line := roundi(35.0 * scale) + ceili(maxi(10, floori(30.0 / GameplaySettings.dialogue_font_scale())) * advance)
		var needed := maxi(portrait_line, plain_line) + roundi(45.0 * scale)
		width = maxi(width, mini(canvas_width - 4, needed))
		height = maxi(height, 42)
	height = mini(84, maxi(height, 3 * _line_height(scale) + 10))
	var bottom: int = GameDisplay.LOGICAL_HEIGHT - roundi(13.0 * scale)
	@warning_ignore("integer_division")
	return Rect2i((GameDisplay.LOGICAL_WIDTH - width) / 2, bottom - height, width, height)

static func draw_field_frame(screen) -> void:
	UiSkin.frame(screen, field_frame(screen.canvas_width))

static func field_choice_bounds(canvas_width: int) -> Rect2i:
	var frame := field_frame(canvas_width)
	var scale := field_scale(canvas_width)
	var w := maxi(58, roundi(265.0 * scale))
	var h := maxi(46, roundi(2.0 * 10.0 * GameplaySettings.font_scale() * 1.48) + 12)
	return Rect2i(frame.end.x - w, frame.position.y - h - 2, w, h)

static func _is_white_space(unicode: int) -> bool:
	if unicode >= 9 and unicode <= 13:
		return true
	if unicode == 32 or unicode == 0x85 or unicode == 0xA0 or unicode == 0x1680:
		return true
	if unicode >= 0x2000 and unicode <= 0x200A:
		return true
	return unicode == 0x2028 or unicode == 0x2029 or unicode == 0x202F or unicode == 0x205F or unicode == 0x3000

func _init(text, speaker: int, completion_: Callable, formatter_: RomTextFormatter,
	portrait_: bool, glyph_sound_: Callable, automatic_completion_: bool = false,
	text_speed_raw_: int = TextSpeedRules.DEFAULT_RAW, newline_frames_: int = 8) -> void:
	formatter = formatter_
	text_speed_raw = TextSpeedRules.validate_raw(text_speed_raw_)
	if newline_frames_ < 0:
		push_error("ArgumentOutOfRangeException: newlineFrames")
	newline_frames = newline_frames_
	completion = completion_
	portrait = portrait_
	glyph_sound = glyph_sound_
	self.speaker = speaker
	automatic_completion = automatic_completion_
	var normalized: String = "" if text == null else text
	var trimmed: String = normalized.rstrip("\f")
	source_trailing_pages = normalized.length() - trimmed.length()
	var segments: Array = [""] if trimmed == "" else trimmed.split("\f", true)
	for part in segments:
		if formatter.database is RomDatabase and not formatter.database.revised_dialogues.is_empty():
			# 按当前对话字号动态折行，字号加大时自动分页不溢出。
			var lines := FieldTextLayout.wrap_chinese(part, _wrap_columns(portrait))
			for first in range(0, lines.size(), 3):
				if first > 0:
					_wrapped_breaks.append(parts.size() - 1)
				parts.append("\n".join(lines.slice(first, first + 3)))
		else:
			parts.append("\n".join(formatter.wrap_text(part, 144)))
	if parts.is_empty():
		parts.append("……")
	current = parts.pop_front()

func show_instantly() -> void:
	instant_text = true
	reveal_source_prefix(0)


func tick(delta_time: float) -> void:
	elapsed += delta_time
	while is_typing:
		var next: int = current.unicode_at(revealed)
		var delay: float = float(newline_frames) / 60.0 if next == 10 else \
			float(TextSpeedRules.glyph_frames(text_speed_raw, formatter.advance(next), next == 32)) / 60.0
		if elapsed < delay:
			break
		elapsed -= delay
		revealed += 1
		if not _is_white_space(next) and glyph_sound.is_valid():
			glyph_sound.call()
	if not is_typing and parts.size() == 0 and automatic_completion and not completed:
		completed = true
		if completion.is_valid():
			completion.call()

func complete_typing_for_validation() -> void:
	revealed = current.length()
	elapsed = 0.0

# Source append callers retain printed rows and reveal only new text.
func reveal_source_prefix(count: int) -> void:
	# 商店和剧情会在构造面板后补设上一页保留的字数。
	revealed = current.length() if instant_text else clampi(count, 0, current.length())
	elapsed = 0.0

func continue_page() -> void:
	if is_typing or completed:
		return
	if parts.size() != 0:
		page_hold.elapsed = 0.0
		var next: String = parts.pop_front()
		var append: bool = source_page_continuations.pop_front() if source_page_continuations != null else source_retain_page_rows
		if append:
			var lines: Array = current.split("\n", true)
			var first: int = maxi(0, lines.size() - 3)
			var prefix: String = "\n".join(lines.slice(first, lines.size()))
			current = prefix + "\n" + next
			# The joining newline is already revealed. The source
			# renderer holds old rows until the first new glyph.
			reveal_source_prefix(prefix.length() + 1)
		else:
			current = next
			reveal_source_prefix(0)
	else:
		completed = true
		if completion.is_valid():
			completion.call()

func draw(screen, art: RomArt, clock: float) -> void:
	# 对话作为菜单背景时，画完后把后续选项交还给原界面。
	var previous: HudSection = screen.section if screen is UiScene else null
	if screen is UiScene:
		screen.use_section(&"DialogueBox")
		if not portrait or speaker_name == null or speaker_name.is_empty():
			screen.section.reserve("Label")
		if not portrait:
			screen.section.reserve("TextureRect")
	var scale := field_scale(screen.canvas_width)
	var frame := field_frame(screen.canvas_width)
	UiSkin.frame(screen, frame)
	var profile_box := field_profile(frame, scale)
	if portrait:
		UiSkin.framed_portrait(screen, art, speaker, profile_box, true)
		if speaker_name != null and not speaker_name.is_empty():
			# 说话人名紧贴放大头像正下方，字号按菜单字号折算以匹配视觉比例。
			var name_pt := maxi(8, roundi(10.0 * GameplaySettings.font_scale() / maxf(1.0, GameplaySettings.dialogue_font_scale())))
			var name_y := profile_box.end.y + 1
			var name_h := maxi(10, frame.end.y - name_y - 3)
			UiSkin.text(screen, speaker_name, profile_box.position.x - 2, name_y,
				profile_box.size.x + 4, name_h, name_pt, field_name_color,
				HORIZONTAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_CENTER)

	# 先转整页再截取，已出现的字才不会因为后文而改变。
	var page := DisplayText.localize(current)
	var visible: String = page.substr(0, mini(revealed, page.length()))
	if source_record_window and revealed < current.length() and visible.ends_with("\n"):
		visible = visible.substr(0, visible.length() - 1)
	var lines: Array = visible.split("\n", true)
	var first: int = maxi(0, lines.size() - 3)
	var left: int = (profile_box.end.x + 6) if portrait else (frame.position.x + 8)
	var width: int = frame.end.x - left - 6
	var line_height := _line_height(scale)
	var font_size := _body_size(scale)
	# 预留三行，短对白同样从首行开始。
	var top := UiSkin.centered_rows_top(frame, 3, line_height)
	if screen is UiScene:
		screen.section.dialogue_page = page
	for i in range(first, lines.size()):
		UiSkin.text(screen, lines[i], left, top + (i - first) * line_height,
			width, line_height, font_size, null, HORIZONTAL_ALIGNMENT_LEFT, VERTICAL_ALIGNMENT_CENTER)
	if screen is UiScene:
		screen.section.dialogue_page = ""

	var show_prompt: bool = (source_held_confirmation and (source_confirmation_ticks & 16) == 0) if source_record_window \
		else (not is_typing and (int(clock * 2.0) & 1) == 0)
	if show_prompt:
		UiSkin.get_down_cursor(screen, Rect2i(frame.end.x - roundi(84.0 * scale),
			frame.end.y - roundi(38.0 * scale), roundi(34.0 * scale), roundi(20.0 * scale)))
	if previous != null:
		screen.section = previous
