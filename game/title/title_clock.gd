extends RefCounted
class_name TitleClock

const ACTION_NONE: int = 0
const ACTION_RECORDS: int = 1
const ACTION_RETURN_TO_TITLE: int = 2

var data = null
var frame: int = 0
var loops: int = 0


func _init(source) -> void:
	data = source
	restart(true)


func restart(first_boot: bool) -> void:
	frame = 0 if first_boot else (data.loop_start_frame if data != null else 0)
	if first_boot:
		loops = 0


func input_kind(frame: int) -> int:
	if data == null:
		return 0
	for window in data.input_windows:
		if frame >= window.start_frame and frame <= window.end_frame:
			return window.kind
	return 0


func tick(new_start: bool, held_start: bool) -> Array:
	frame += 1
	if data == null:
		return [ACTION_NONE, -1]
	if frame >= data.loop_end_frame:
		frame = data.loop_start_frame
		loops += 1
	var music: int = -1
	for request in data.music_requests:
		if request.frame == frame:
			music = request.id
	var kind: int = input_kind(frame)
	if kind == 1 and new_start:
		var prev_frame: int = frame
		frame = data.title_wait_start_frame
		if music < 0:
			for request in data.music_requests:
				if request.frame > prev_frame and request.frame <= frame:
					music = request.id
		return [ACTION_NONE, music]
	if (kind == 2 or (frame >= 148 and frame < data.attract_start_frame)) and new_start:
		return [ACTION_RECORDS, music]
	if kind == 3 and held_start:
		return [ACTION_RETURN_TO_TITLE, music]
	return [ACTION_NONE, music]
