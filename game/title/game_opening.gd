class_name GameOpening
extends RefCounted
## 推进标题、待机和新游戏时间轴，画面由 TitleScene 和 OpeningScene 显示。


static func enter_original_title(app, first_boot: bool) -> void:
	app.cancel_field_talk()
	app.cancel_source_npc_motion()
	app.cancel_flood_plan()
	app.cancel_field_quake()
	app.cancel_guan_zhang_departure()
	app.cancel_lu_bu_departure()
	app.cancel_records()
	app.cancel_bohai_bridge_pass()
	if app.title_view == null:
		app.title_view = TitleView.new(app.art)
	if app.title_clock == null:
		app.title_clock = TitleClock.new(app.title_view.data)
	else:
		app.title_clock.restart(first_boot)
	app.title_accumulator = 0
	app.title_start_pressed = false
	app.title_music = -1 if first_boot else app.audio_player.current_music
	app.menu = null
	app.dialogue = null
	app.opening_oath_scene = false
	app.mode = ScreenMode.TITLE


## 首次进入先播原版 FC 标题画面与 music_22 前奏，按键后进入选档。
static func enter_main_menu(app) -> void:
	enter_original_title(app, true)


## 启动页（boot.gd）已播完原版扫描线开场，交接后从徽标定格帧直接淡入副标题并无缝续播前奏，避免重播两遍。
static func finish_boot_title_scan(app, boot_audio = null) -> void:
	if app.mode != ScreenMode.TITLE or app.title_clock == null or app.title_clock.data == null:
		return
	app.title_clock.frame = 188
	app.title_accumulator = 0.0
	app.title_music = SoundRules.TITLE_MUSIC
	if boot_audio != null and boot_audio.current_music == SoundRules.TITLE_MUSIC:
		var intro_playing: bool = boot_audio.introduction != null and boot_audio.introduction.playing
		var loop_playing: bool = boot_audio.looping != null and boot_audio.looping.playing
		if intro_playing:
			var pos: float = boot_audio.introduction.get_playback_position()
			app.audio_player.play(SoundRules.TITLE_MUSIC, pos, false)
			boot_audio.stop_music()
			return
		if loop_playing:
			var pos: float = boot_audio.looping.get_playback_position()
			app.audio_player.play(SoundRules.TITLE_MUSIC, pos, true)
			boot_audio.stop_music()
			return
	app.audio_player.restart_track(SoundRules.TITLE_MUSIC)


static func restart_title(app) -> void:
	enter_original_title(app, false)


## 从行军菜单回到主界面，不写入存档。
static func return_from_field(app) -> void:
	app.input_menu = null
	app.field_overview_menu = null
	app.field_item_list = Callable()
	app.field_key_wait_completed = Callable()
	app.story_queue.clear()
	app.story_actions_completed = Callable()
	app.starting_house_music = false
	app.current_item = 0
	app.selected_member = 0
	app.state = null
	enter_main_menu(app)


static func update_original_title(app, delta_time: float, new_start: bool, held_start: bool) -> void:
	app.title_start_pressed = app.title_start_pressed or new_start
	app.title_accumulator += minf(0.25, delta_time) * 60.0
	while app.title_accumulator >= 1.0 and app.mode == ScreenMode.TITLE:
		app.title_accumulator -= 1.0
		var result: Array = app.title_clock.tick(app.title_start_pressed, held_start)
		app.title_start_pressed = false
		var music: int = result[1]
		if music >= 0:
			app.title_music = music
			app.audio_player.restart_track(music)
		var action: int = result[0]
		if action == TitleClock.ACTION_RECORDS:
			app.show_records()
			return
		if action == TitleClock.ACTION_RETURN_TO_TITLE:
			return_from_original_attract(app)
			return


static func return_from_original_attract(app) -> void:
	app.transition_music_held = true
	app.transition_music = app.audio_player.current_music
	#The source request reaches the next display tick before its
	#first changed palette. Keep that tick, then four10-tick stages.
	var stages: Array = []
	var head = GameTransitions.VisualStage.new()
	head.frames = 1
	stages.append(head)
	GameTransitions.add_screen_fade(app, stages, true, false, 10)
	app.begin_visual_transition(stages, Callable(app, "restart_title"))


static func begin_original_new_game_opening(app) -> void:
	app.new_game_opening_frame = 0
	app.new_game_opening_accumulator = 0
	app.menu = null
	app.dialogue = null
	app.opening_oath_scene = false
	app.mode = ScreenMode.OPENING


static func update_original_new_game_opening(app, delta_time: float) -> void:
	app.new_game_opening_accumulator += minf(0.25, delta_time) * 60.0
	while app.new_game_opening_accumulator >= 1.0 and app.mode == ScreenMode.OPENING:
		app.new_game_opening_accumulator -= 1.0
		app.new_game_opening_frame += 1
		if app.new_game_opening_frame < OpeningRules.TOTAL_FRAMES:
			continue
		var sha: String = "" if app.database.translation_sha256 == null else String(app.database.translation_sha256)
		app.queue_actions(CampaignContracts.InitialGameSetup.opening(sha != ""))


static func validation_original_title_frame(app) -> int:
	return 0 if app.title_clock == null else app.title_clock.frame


static func validation_original_title_loops(app) -> int:
	return 0 if app.title_clock == null else app.title_clock.loops


static func validation_original_title_active(app) -> bool:
	return app.mode == ScreenMode.TITLE


static func validation_original_title_input_kind(app) -> int:
	return 0 if app.title_clock == null else app.title_clock.input_kind(app.title_clock.frame)


static func validation_restart_original_title(app, first_boot: bool) -> void:
	enter_original_title(app, first_boot)


static func validation_tick_original_title(app, delta_time: float, new_start: bool, held_start: bool) -> void:
	update_original_title(app, delta_time, new_start, held_start)


static func validation_new_game_opening_active(app) -> bool:
	return app.mode == ScreenMode.OPENING


static func validation_new_game_opening_frame(app) -> int:
	return app.new_game_opening_frame
