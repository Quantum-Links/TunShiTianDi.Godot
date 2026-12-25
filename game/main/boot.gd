extends Node2D
## 只加载原版扫描参数和标题贴图，避免首帧依赖游戏主场景。
const MAIN := "res://game/main/main.tscn"
const CARD := preload("res://assets/resources/Opening/title_card.png")
const RASTER := preload("res://game/title/title_raster_rules.gd")
var stages := []
var stage := 0
var elapsed := 0.0
var pending := false
var _boot_audio: GameAudio = null


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		get_tree().call_deferred("change_scene_to_file", MAIN)
		return
	Engine.max_fps = 60
	z_index = 4096
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var params := FileAccess.get_file_as_bytes("res://assets/resources/Opening/title_scan_params.bytes")
	for i in RASTER.STAGE_COUNT:
		stages.append(RASTER.build(params, i))
	_fit()
	get_viewport().size_changed.connect(_fit)
	await RenderingServer.frame_post_draw
	if not ("--hd2d-tour" in OS.get_cmdline_user_args() or "--hd2d-tour" in OS.get_cmdline_args()):
		GameplaySettings.apply_volume()
		_boot_audio = GameAudio.new()
		add_child(_boot_audio)
		_boot_audio.restart_track(SoundRules.TITLE_MUSIC)
	pending = ResourceLoader.load_threaded_request(MAIN, "PackedScene") == OK
	if not pending:
		get_tree().call_deferred("change_scene_to_file", MAIN)


func _fit() -> void:
	var size := get_viewport_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return
	scale = Vector2.ONE * minf(size.x / 256.0, size.y / 240.0)
	position = (size - scale * Vector2(256, 240)) * 0.5
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(-position / scale, get_viewport_rect().size / scale), Color.BLACK)
	if stage >= stages.size():
		draw_texture_rect_region(CARD, Rect2(8, 8, 240, 88), Rect2(8, 8, 240, 88))
		return
	for part in stages[stage]:
		var box := Rect2i(part.x, part.y, part.width, mini(part.height, 96 - part.source_y))
		var clip := box.intersection(Rect2i(8, 8, 240, 224))
		if clip.has_area():
			var source := Vector2i(part.source_x, part.source_y) + clip.position - box.position
			draw_texture_rect_region(CARD, Rect2(clip), Rect2(source, clip.size))


func _process(delta: float) -> void:
	elapsed += delta
	var next := mini(stages.size(), int(elapsed * 60.0 / RASTER.TICKS_PER_STAGE))
	if stage != next:
		stage = next
		queue_redraw()
	if not pending or stage < stages.size():
		return
	var status := ResourceLoader.load_threaded_get_status(MAIN)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	pending = false
	set_process(false)
	var scene: PackedScene
	if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		scene = ResourceLoader.load_threaded_get(MAIN) as PackedScene
	if scene == null:
		get_tree().change_scene_to_file(MAIN)
		return
	var tree := get_tree()
	var app := scene.instantiate()
	app.process_mode = Node.PROCESS_MODE_DISABLED
	tree.root.add_child(app)
	tree.current_scene = app
	if app.database != null and (app.records_active or app.mode == ScreenMode.TITLE):
		for index in app.warmup_count():
			await tree.process_frame
			app.warm_scene(index)
		await tree.process_frame
		app.finish_warmup()
	if app.mode == ScreenMode.TITLE:
		GameOpening.finish_boot_title_scan(app, _boot_audio)
	elif _boot_audio != null:
		_boot_audio.stop_music()
	app.process_mode = Node.PROCESS_MODE_INHERIT
	app.late_update()
	await RenderingServer.frame_post_draw
	queue_free()


func _exit_tree() -> void:
	if _boot_audio != null:
		_boot_audio.stop_music()
	if pending:
		ResourceLoader.load_threaded_get(MAIN)
