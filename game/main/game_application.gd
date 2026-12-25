class_name GameApplication
extends Node
## 管理剧情、地图和战斗之间的切换。显示入口只负责调度主场景中的常驻节点。

const GameProgressionScript := preload("res://game/state/game_progression.gd")
const GameShopsScript := preload("res://game/ui/game_shops.gd")
const GameFormationScript := preload("res://game/battle/game_formation.gd")
const GameRosterScript := preload("res://game/ui/game_roster.gd")
const GameOfficerSheetScript := preload("res://game/ui/game_officer_sheet.gd")

enum FieldInteraction { NONE, CHEST, TALK, SEARCH, ENTER }

var mode: int = ScreenMode.TITLE
var database: RomDatabase = null
var art: RomArt = null
var text_formatter: RomTextFormatter = null
@onready var world_scene: WorldScene = $WorldScene
@onready var battle_scene: BattleScene = $BattleScene
@onready var title_scene: TitleScene = $TitleScene
@onready var ending_scene: EndingScene = $EndingScene
@onready var opening_scene: OpeningScene = $OpeningScene
@onready var ui_scene: UiScene = $UiControls
@onready var touch_controls: TouchControls = $TouchControls
@onready var crt_layer: CanvasLayer = $CrtLayer
@onready var transition_scene: TransitionScene = $TransitionLayer
var navigation: WorldNavigation = null
var world_view: WorldView = null
var party_trail: PartyTrail = null
var world_actors: WorldActors = null
var campaign: CampaignRuntime = null
var saves: SaveStore = null
@onready var audio_player: GameAudio = $Audio
var state: GameState = null
var menu: MenuPanel = null
var statistics_back = Callable()
var dialogue = null
var opening_oath_scene: bool = false
var starting_house_music: bool = false
var visual_x: float = 0.0
var visual_y: float = 0.0
var move_from_x: float = 0.0
var move_from_y: float = 0.0
var movement: float = 0.0
var walk_frame_accumulator: float = 0.0
var _previous_field_delta := 0.0
var _last_walk_delta := 0.0
var _field_refresh_active := false
var _menu_on_landing := false
var _confirm_on_landing := false
var _rift_blocked_direction := -1
var moving: bool = false
var repeat_at: float = 0.0
var fatal_error = null
var active_slot: int = 1
var speaker_id: int = -1
var talking_npc_local_x = null
var current_item: int = 0
var selected_member: int = 0
var clock: float = 0.0
var capture_world_background_only: bool = false

const CONFIRM_BUTTON := 0x80
const CANCEL_BUTTON := 0x40
const START_BUTTON := 0x10
const MENU_BUTTON := 0x100
var held_field_buttons: int = 0
var held_dialogue_buttons: int = 0
var fresh_dialogue_buttons: int = 0
var validation_field_buttons: int = -1
var validation_dialogue_buttons: int = -1
var dialogue_input_filter: Callable
var story_actions_completed = Callable()
var story_queue: Array = []
var field_dialogue_wait: int = 0
var field_dialogue_delay_frames: int = 0
var field_dialogue_delay_accumulator: float = 0.0
var title_music: int = -1
var records_active: bool = false
var ending_active: bool = false
var transition_music_held: bool = false
var transition_music: int = 0
var battle = null
var battle_controller = null
var battle_menu_active: bool = false
var bohai_bridge_body = null
var zhou_cang_body = null
var field_talk_body = null
var field_key_wait_completed = Callable()
var march_fourteen_handled: bool = false
var march_step_behavior: int = -1

# Original4F is session zero-page state, outside the9F63 save block.
# Keep old GameState JSON and save-slot identities unchanged.
var text_speed_raw: int = 0

const SMOKE_DRIVERS: Dictionary = {
	"--native-smoke": "native_smoke_driver",
	"--display-smoke": "native_display_smoke",
	"--restoration-smoke": "native_restoration_smoke",
	"--search-smoke": "native_search_smoke",
	"--ending-smoke": "native_ending_smoke",
	"--opening-smoke": "native_opening_smoke",
}


func _has_command_line_arg(argument: String) -> bool:
	return argument in OS.get_cmdline_user_args() or argument in OS.get_cmdline_args()


## 在启动层下分帧提交真实视口，复用地点图页、建筑高度、镜头和着色器。
## 使用独立状态和临时演员，不读写存档或玩家的剧情标志。
const WARMUP_CELLS := [
	Vector3i(311, 121, 0), Vector3i(28, 130, 126), Vector3i(66, 54, 4),
	Vector3i(380, 377, PlaceMap.LOU_SANG_PLACE), Vector3i(454, 18, 5),
]


func warmup_count() -> int:
	return WARMUP_CELLS.size() + 1


func warm_scene(stage: int) -> void:
	if world_scene.hd_field == null:
		return
	var width := GameTransitions.window_canvas_width()
	if stage == WARMUP_CELLS.size():
		var kind := BattleBackdrop.BackdropTerrain.PLAINS
		var panorama := BattleBackdrop._panorama_texture(kind)
		if panorama != null:
			battle_scene.show_panorama(kind, panorama, width, Vector2i.ZERO, 0)
			battle_scene.battlefield.render_target_update_mode = SubViewport.UPDATE_ONCE
		return
	var cell: Vector3i = WARMUP_CELLS[stage]
	var preview := GameState.new_game(true)
	preview.x = cell.x
	preview.y = cell.y
	preview.place = cell.z
	var x := cell.x * 16
	var y := ViewportRules.tile_y_to_pixel_y(cell.y)
	var poses := []
	if cell.z == PlaceMap.LOU_SANG_PLACE:
		var trail := PartyTrail.new()
		trail.reset(preview, true)
		var actors := WorldActors.new(database, trail)
		actors.enter_scene(preview, CampaignRuntime.new(database))
		var view := WorldView.new(database, navigation, art, actors, trail)
		view.collect_actors(width, preview, x, y, 1.0, poses, world_scene.scale.x)
	world_scene.render(preview, x, y, 0.0, 1.0, false, width, false, poses)
	world_scene.freeze_frame()


func finish_warmup() -> void:
	world_scene.set_native_active(false)
	battle_scene.set_native_active(false)


func _ready() -> void:
	if _has_command_line_arg("--hd2d-tour"):
		GameplaySettings.settings_path = "user://HD2DPreview/GameplaySettings.json"
		GameplaySettings.settings = null
	GameplaySettings.apply_volume()
	GameDisplay.restore_mode()
	GameDisplay.apply_aspect()
	Engine.max_fps = 60
	get_viewport().disable_3d = true
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		get_window().focus_entered.connect(_sync_field_refresh)
	world_scene.request_world_map()
	database = RomDatabase.load_game()
	if database == null:
		fatal_error = "RomDatabase.Load() failed (see errors above)"
		push_error(fatal_error)
		return
	art = RomArt.new(database)
	text_formatter = RomTextFormatter.new(database)
	navigation = WorldNavigation.new(database)
	campaign = CampaignRuntime.new(database)
	navigation.is_visible = func(npc) -> bool: return state != null and campaign.npc_visible(npc, state)
	party_trail = PartyTrail.new()
	world_actors = WorldActors.new(database, party_trail)
	navigation.lookup_npc = world_actors.npc_at
	world_view = WorldView.new(database, navigation, art, world_actors, party_trail)
	world_scene.setup(world_view)
	battle_scene.setup()
	opening_scene.setup(self)
	if _has_command_line_arg("--hd2d-tour"):
		start_village_preview()
	else:
		saves = SaveStore.new("user://Records")
		GameOpening.enter_main_menu(self)
	InputBindings.apply_saved()
	touch_controls.refresh_controls()
	print("Godot loaded ROM data " + str(database.data.source_sha256))
	for flag in SMOKE_DRIVERS.keys():
		if _has_command_line_arg(flag):
			push_warning("冒烟驱动为 SceneTree 形态，请用 -s 运行: res://tests/smoke/" + SMOKE_DRIVERS[flag] + ".gd")


## 独立试玩入口。预览的手动存档和偏好设置与正式游戏分开。
func start_village_preview() -> void:
	field_command_cursor = 0
	saves = SaveStore.new("user://HD2DPreview/Records")
	state = GameState.new_game(true)
	# 跳过家中开场，保留村庄通往大地图的返回点。
	state.returns.pop_back()
	state.place = PlaceMap.LOU_SANG_PLACE
	state.x = 384
	state.y = 385
	state.direction = 1
	starting_house_music = false
	reset_world_visuals(true)
	return_to_world()


var frame_elapsed: float:
	get:
		return get_process_delta_time()


func _process(_delta: float) -> void:
	update()
	if _field_refresh_active != (mode == ScreenMode.WORLD):
		_sync_field_refresh()
	late_update()


func _input(event: InputEvent) -> void:
	if menu is InputMappingMenu and menu.listening:
		menu.capture(event)


## 只有自由行走需要额外的显示帧。切换场景时丢弃上一格的插值。
func _sync_field_refresh() -> void:
	_field_refresh_active = mode == ScreenMode.WORLD
	_reset_walk_clock()
	var limit := 60
	if _field_refresh_active and not GameDisplay.touch_enabled and DisplayServer.get_name() != "headless":
		limit = maxi(limit, roundi(DisplayServer.screen_get_refresh_rate(get_window().current_screen)))
	Engine.max_fps = limit


func _reset_walk_clock() -> void:
	walk_frame_accumulator = 0.0
	_previous_field_delta = 0.0
	_last_walk_delta = 0.0
	_menu_on_landing = false
	_confirm_on_landing = false


func _field_motion_delta(delta: float) -> float:
	# 切回地图的耗时可能在下一帧才上报。丢弃突发卡顿，持续低帧率仍按实际时间走。
	var previous := _previous_field_delta
	_previous_field_delta = minf(delta, 1.0 / 15.0)
	if previous == 0.0:
		return minf(delta, 1.0 / 60.0)
	var normal := maxf(previous, 1.0 / 60.0)
	return normal if delta > normal * 2.0 else _previous_field_delta


func update() -> void:
	if fatal_error != null or database == null:
		return
	var source_buttons: int = GameLuoGate.sample_field_buttons(self, dialogue_input_filter)
	GameBohaiBridgePass.sample_original_bohai_bridge_buttons(self, source_buttons)
	GameGuanZhangDeparture.sample_original_guan_zhang_buttons(self)
	clock += frame_elapsed
	if _rift_blocked_direction >= 0 and read_walking_direction() != _rift_blocked_direction:
		_rift_blocked_direction = -1
	if state != null and not records_active and mode != ScreenMode.TITLE:
		state.play_seconds = maxf(0.0, state.play_seconds) + frame_elapsed
	GameRecordOfficer.update_record_officer_cursor(self, frame_elapsed)
	GameKongMing.update_original_kong_ming_menu(self, frame_elapsed)
	if GameSearch.update_search_delay(self, frame_elapsed):
		return
	if mode == ScreenMode.ENDING:
		GameEnding.update_ending(self, frame_elapsed, TransitionRules.STORY_BLACK_FRAMES)
		return
	if mode == ScreenMode.OPENING:
		GameOpening.update_original_new_game_opening(self, frame_elapsed)
		return
	var confirm: bool = (fresh_dialogue_buttons & CONFIRM_BUTTON) != 0
	var cancel: bool = (fresh_dialogue_buttons & CANCEL_BUTTON) != 0
	var menu_btn: bool = (fresh_dialogue_buttons & MENU_BUTTON) != 0
	if mode == ScreenMode.TRANSITION:
		GameTransitions.update_visual_transition(self, frame_elapsed)
		return
	if menu is RecordPanel and GameMenus.update_original_menu_input(self, frame_elapsed):
		return
	if GameSpecialBattles.update_special_battle(self, frame_elapsed):
		return
	if GameZhouCang.update_original_zhou_cang(self, frame_elapsed):
		return
	if mode == ScreenMode.TITLE:
		var start_buttons: int = CONFIRM_BUTTON | START_BUTTON
		GameOpening.update_original_title(self, frame_elapsed, (fresh_dialogue_buttons & start_buttons) != 0, (held_dialogue_buttons & start_buttons) != 0)
		return
	if mode == ScreenMode.DIALOGUE:
		if GameKongMing.update_original_kong_ming_dialogue(self, frame_elapsed):
			return
		tick_field_dialogue_input(frame_elapsed, held_dialogue_buttons, fresh_dialogue_buttons)
		return
	if mode == ScreenMode.STATISTICS:
		GameOfficerSheet.update_officer_sheet(self, fresh_dialogue_buttons)
		return
	if mode == ScreenMode.WAITING:
		if GameGuanZhangDeparture.update_original_guan_zhang_departure(self, frame_elapsed):
			return
		if GameFieldQuake.update_original_field_quake(self):
			return
		if GameScriptedNpcMotion.update_source_npc_motion(self, frame_elapsed):
			return
		if GameFloodPlan.update_original_flood_plan(self, frame_elapsed):
			return
		if GameFieldTalk.update_original_field_talk(self, frame_elapsed):
			return
		if GameBohaiBridgePass.update_original_bohai_bridge_pass(self, frame_elapsed):
			return
		if GameFieldRedraw.update_source_field_key_wait(self):
			return
		if GameKongMing.update_original_kong_ming_wait(self, frame_elapsed):
			return
		world_actors.tick_scripted(frame_elapsed, state, campaign)
		GameDialogue.update_wait(self, confirm or cancel)
		return
	if mode == ScreenMode.MENU:
		if GameKongMing.update_original_kong_ming_question_input(self):
			return
		if GameMenus.update_original_menu_input(self, frame_elapsed):
			return
		var direction: int = read_direction(true)
		var moved: bool = menu.show_cursor and (direction == 0 or direction == 2 or (not menu.fc_layout and direction >= 0))
		if moved:
			audio_player.effect(SoundRules.effect(SoundRules.SoundCue.MENU_MOVE))
		if direction == 0 or (not menu.fc_layout and direction == 3):
			menu.move(-1)
		if direction == 2 or (not menu.fc_layout and direction == 1):
			menu.move(1)
		if confirm and menu.entries.size() != 0:
			audio_player.effect(SoundRules.effect(SoundRules.SoundCue.CONFIRM))
			menu.entries[menu.selection].selected.call()
		elif (cancel or (menu_btn and menu == field_overview_menu)) and menu.back.is_valid():
			audio_player.effect(SoundRules.effect(SoundRules.SoundCue.CONFIRM))
			menu.back.call()
		return
	if mode == ScreenMode.BATTLE:
		GameBattle.update_battle(self, confirm, cancel)
		return
	var field_delta := _field_motion_delta(frame_elapsed)
	world_actors.tick(field_delta, state, campaign)
	walk_frame_accumulator += field_delta * 60.0
	var walk_ticks: int = floori(walk_frame_accumulator)
	walk_frame_accumulator -= walk_ticks
	if moving:
		# 松开方向后按菜单或确认，等当前格结算结束再响应，过门或遇敌时清除。
		if menu_btn and read_walking_direction() < 0:
			_menu_on_landing = true
		elif confirm and read_walking_direction() < 0:
			_confirm_on_landing = true
		advance_world_movement(walk_ticks)
		return
	menu_btn = menu_btn or _menu_on_landing
	confirm = confirm or _confirm_on_landing
	_menu_on_landing = false
	_confirm_on_landing = false
	if walk_ticks > 0:
		_last_walk_delta = 0.0
		GameLuoGate.poll_original_luo_gate(self, GameLuoGate.consume_field_new_buttons(self))
		if mode != ScreenMode.WORLD:
			return
	# 三角(fc_menu) 随时开菜单；A(fc_confirm) 优先对话/调查/开箱/进门，无目标时开菜单；B(fc_cancel) 纯取消。
	if menu_btn:
		party_trail.advance_gait(walk_ticks, 0)
		GameMenus.show_commands(self)
		return
	if confirm:
		if try_field_interaction():
			if moving:
				advance_world_movement(walk_ticks)
			else:
				party_trail.advance_gait(walk_ticks, 0)
			return
		party_trail.advance_gait(walk_ticks, 0)
		GameMenus.show_commands(self)
		return
	# 额外的显示帧不能提前开始下一格，否则转弯时会覆盖队尾的上一段路径。
	if walk_ticks == 0 and Engine.max_fps > 60:
		return
	var heading: int = read_walking_direction()
	if heading >= 0 and move_direction(heading) and moving:
		advance_world_movement(walk_ticks)
	elif mode == ScreenMode.WORLD:
		party_trail.advance_gait(walk_ticks, 0)


func tick_field_dialogue(delta_time: float, advance: bool) -> void:
	tick_field_dialogue_input(delta_time, 0xC0 if advance else 0, 0xC0 if advance else 0)


func tick_field_dialogue_input(delta_time: float, held: int, fresh: int) -> void:
	if mode != ScreenMode.DIALOGUE or dialogue == null:
		return
	# 宝箱的两页之间需要先结算，分别由两个面板显示。末页和选项不产生连按。
	if not dialogue.is_typing and (dialogue.source_final_held_confirmation \
			or (dialogue.instant_text and not dialogue.is_last_page)):
		fresh |= dialogue.page_hold.repeat_button(delta_time, held)
	if GameDialogue.tick_original_reference_dialogue(self, delta_time, held, fresh):
		return
	var active_dialogue = dialogue
	active_dialogue.tick(delta_time)
	if mode != ScreenMode.DIALOGUE or dialogue != active_dialogue:
		return
	if GameDialogue.tick_page_delay(self, active_dialogue, delta_time):
		return
	# 瞬间出字时，打开对话的同一次按键不能顺带翻过第一页。
	if active_dialogue.instant_text:
		held &= fresh
	if active_dialogue.is_typing or not DialogueWaitRules.accepts(field_dialogue_wait, active_dialogue.is_last_page, held, fresh):
		return
	if DialogueWaitRules.delays(field_dialogue_wait, active_dialogue.is_last_page):
		GameDialogue.confirm_page(self, active_dialogue)
	else:
		active_dialogue.continue_page()


func read_walking_direction() -> int:
	return FieldInputRules.direction(held_field_buttons)


func advance_world_movement(ticks: int) -> void:
	# F30E ordinarily selects2px. F225 can clear the pixel delta when
	# the speed item expires at14px, leaving two final1px ticks.
	var tick := 0
	while tick < ticks and mode == ScreenMode.WORLD:
		_last_walk_delta = 0.0
		var new_buttons: int = GameLuoGate.consume_field_new_buttons(self)
		if not moving:
			GameLuoGate.poll_original_luo_gate(self, new_buttons)
			var direction: int = read_walking_direction()
			if direction < 0 or not move_direction(direction) or not moving:
				if mode == ScreenMode.WORLD:
					party_trail.advance_gait(ticks - tick, 0)
				break
		if not march_fourteen_handled and roundi(movement * 16) == 14 \
				and GameFieldMarch.process_march_at_fourteen_pixels(self):
			break
		var pixels_per_tick: int = GameMarch.pixels_per_frame(state)
		# Count the first and last pixels of the tile on the same clock as the gait.
		party_trail.advance_gait(1, pixels_per_tick)
		var previous_progress := movement
		movement = minf(1, movement + pixels_per_tick / 16.0)
		_last_walk_delta = movement - previous_progress
		visual_x = lerpf(move_from_x, state.x * 16, clampf(movement, 0.0, 1.0))
		visual_y = lerpf(move_from_y, ViewportRules.tile_y_to_pixel_y(state.y), clampf(movement, 0.0, 1.0))
		if movement >= 1:
			moving = false
			visual_x = state.x * 16
			visual_y = ViewportRules.tile_y_to_pixel_y(state.y)
			var landing := Vector3i(state.x, state.y, state.place)
			on_step_completed()
			if mode == ScreenMode.WORLD:
				# 低帧率时同一帧会补走多个 tick。剩余输入属于原地图，留到下一帧再采样。
				if landing != Vector3i(state.x, state.y, state.place):
					_last_walk_delta = 0.0
					_menu_on_landing = false
					break
				GameLuoGate.poll_original_luo_gate(self, new_buttons)
				if _menu_on_landing:
					break
		tick += 1


func read_direction(repeat: bool) -> int:
	if repeat and Time.get_ticks_msec() / 1000.0 < repeat_at:
		return -1
	var direction: int = 0 if (held_field_buttons & FieldInputRules.UP) != 0 \
		else 1 if (held_field_buttons & FieldInputRules.RIGHT) != 0 \
		else 2 if (held_field_buttons & FieldInputRules.DOWN) != 0 \
		else 3 if (held_field_buttons & FieldInputRules.LEFT) != 0 else -1
	if repeat and direction >= 0:
		repeat_at = Time.get_ticks_msec() / 1000.0 + \
			(float(FieldMenuRules.HELD_DIRECTION_REPEAT_FRAMES) / 60.0 \
				if mode == ScreenMode.MENU and menu != null and menu.fc_layout else 0.15)
	return direction


func move_direction(direction: int) -> bool:
	if state == null or moving or mode != ScreenMode.WORLD:
		return false
	state.direction = direction & 3
	GameMarch.begin_direction_input(state)
	var facing = facing_tile()
	var x: int = facing[0]
	var y: int = facing[1]
	if state.rift_stage > 0:
		if TimeRift.approach(self, x, y):
			return true
		return try_begin_world_step(x, y, database.behavior_at(x, y, navigation.category(state.place),
				state.map_variants, state.place, ChestMapRules.opened_mask(state, state.place)))
	var siege: int = SiegeRules.find_triggered_battle(state, database, x, y)
	if siege >= 0:
		GameBattle.start_fixed_battle(self, siege)
		return true
	var behavior: int = database.behavior_at(x, y, navigation.category(state.place),
			state.map_variants, state.place, ChestMapRules.opened_mask(state, state.place))
	if behavior == 7 and state.detox_steps == 0:
		audio_player.effect(0x0E)
		var attrition_completed := func(returned_y): try_begin_world_step(x, y, returned_y)
		GameFieldMarch.start_original_field_attrition(self, attrition_completed)
		return true
	return try_begin_world_step(x, y, behavior)


func try_begin_world_step(x: int, y: int, behavior: int) -> bool:
	# 先判定换场，再检查地形。长按方向关掉对话后，松开或换方向才再次触发。
	if state.rift_stage > 0 and TimeRift.is_transfer(state, x, y):
		if TimeRift.transfer(self, x, y):
			return true
		if _rift_blocked_direction != state.direction:
			if read_walking_direction() == state.direction:
				_rift_blocked_direction = state.direction
			say(TimeRift.SEALED, -1, return_to_world, false, false, DialogueWaitRules.DialogueWait.FRESH_AB)
		return true
	if not navigation.can_enter(state, x, y, GameplaySettings.walk_through_walls()):
		if SoundRules.should_play_blocked_movement(int(clock * 60)):
			audio_player.effect(SoundRules.effect(SoundRules.SoundCue.BLOCKED_MOVEMENT))
		return false
	party_trail.begin_step(state, x, y, state.direction)
	march_fourteen_handled = false
	march_step_behavior = behavior
	move_from_x = state.x * 16
	move_from_y = ViewportRules.tile_y_to_pixel_y(state.y)
	state.x = x
	state.y = y
	movement = 0
	_last_walk_delta = 0.0
	moving = true
	return true


func on_step_completed() -> void:
	state.steps += 1
	if state.detox_steps > 0:
		state.detox_steps -= 1
	var behavior: int = database.behavior_at(state.x, state.y, navigation.category(state.place),
			state.map_variants, state.place, ChestMapRules.opened_mask(state, state.place))
	GameBattle.try_random_encounter(self, GameMarch.effective_encounter_behavior(state, march_step_behavior if march_step_behavior >= 0 else behavior))
	if mode != ScreenMode.WORLD:
		return
	if GameMarch.finish_walking_step(state):
		var expired := func() -> void:
			return_to_world()
			complete_world_step_scene(behavior)
		GameFieldMarch.show_march_effect_expired(self, FieldResourceRules.SMOKE_ITEM, expired)
		return
	complete_world_step_scene(behavior)


func complete_world_step_scene(behavior: int) -> void:
	if state.rift_stage > 0:
		TimeRift.land(self)
		return
	var stairs = WorldTransitionRules.find_stair(database, state.x, state.y, state.place) if behavior == 0x0F else null
	# Ordinary entrances call E495. Stairs select E495/E50D with
	# raw4 bits10/80; returning to the parent always stacks at E50D.
	var spread_party: bool = behavior == 0x0E or (stairs != null and (stairs.raw[4] & 0x90) == 0)
	var changes_scene: bool = (behavior == 0x0E and WorldTransitionRules.entry_for_step(state, database, state.x, state.y) != null) \
		or (behavior == 0x0F and (stairs != null or state.returns.size() > 0))
	if changes_scene:
		var change := func() -> void:
			WorldTransitionRules.try_apply(state, database, behavior)
			starting_house_music = false
			reset_world_visuals(spread_party)
		start_scene_transition(change, behavior == 0x0E or stairs == null)


func begin_new_game() -> void:
	field_command_cursor = 0
	cancel_records()
	GameSpecialBattles.cancel_special_battle(self)
	GameEnding.cancel_ending(self)
	story_actions_completed = Callable()
	story_queue.clear()
	GameSearch.cancel_search(self)
	state = GameState.new_game(true)
	starting_house_music = true
	campaign = CampaignRuntime.new(database)
	visual_x = state.x * 16
	visual_y = ViewportRules.tile_y_to_pixel_y(state.y)
	party_trail.reset(state, true)
	world_actors.enter_scene(state, campaign)
	mode = ScreenMode.WORLD
	moving = false
	_reset_walk_clock()
	GameOpening.begin_original_new_game_opening(self)


func talk() -> void:
	var facing = facing_tile()
	var x: int = facing[0]
	var y: int = facing[1]
	var category: int = navigation.category(state.place)
	var opened: int = ChestMapRules.opened_mask(state, state.place)
	var found = find_talk_target(x, y, category, opened)
	var npc = found[0]
	var speaker_x: int = found[1]
	if npc == null:
		say("那边一个人也没有。", -1, return_to_world)
	else:
		talk_to_npc(npc, speaker_x)


func facing_tile() -> Array:
	return [state.x + WorldNavigation.DELTA_X[state.direction],
		WorldNavigation.neighbor_y(state.y, state.direction)]


func try_field_interaction() -> bool:
	if state.rift_stage > 0:
		var front = facing_tile()
		if TimeRift.approach(self, front[0], front[1]):
			return true
		if state.place == TimeRiftMap.CAVE and state.rift_gate_open and TimeRiftMap.cell(front[0], front[1]) == TimeRiftMap.EXIT:
			return move_direction(state.direction)
	elif CaoCaoTomb.try_enter(self) or CaoCaoTomb.read_altar(self) or GameSearch.try_interact_with_quest_item(self):
		return true
	var resolved = resolve_field_interaction()
	match resolved[0]:
		FieldInteraction.CHEST, FieldInteraction.SEARCH:
			GameSearch.search_at(self, resolved[1], resolved[2])
			return true
		FieldInteraction.TALK:
			talk_to_npc(resolved[3], resolved[1])
			return true
		FieldInteraction.ENTER:
			# Walking preserves siege checks and the normal scene transfer.
			return move_direction(state.direction)
		_:
			return false


func resolve_field_interaction() -> Array:
	var x: int = state.x
	var y: int = state.y
	var npc = null
	var category: int = navigation.category(state.place)
	var opened: int = ChestMapRules.opened_mask(state, state.place)
	if is_unopened_visible_chest(x, y, category, opened):
		return [FieldInteraction.CHEST, x, y, null]
	var facing = facing_tile()
	var front_x: int = facing[0]
	var front_y: int = facing[1]
	var front_exists: bool = WorldNavigation.is_inside_map(front_x, front_y)
	if front_exists and is_unopened_visible_chest(front_x, front_y, category, opened):
		return [FieldInteraction.CHEST, front_x, front_y, null]
	if front_exists:
		var found = find_talk_target(front_x, front_y, category, opened)
		npc = found[0]
		if npc != null:
			return [FieldInteraction.TALK, found[1], y, npc]
	if GameSearch.has_search_tile(self, x, y, true):
		return [FieldInteraction.SEARCH, x, y, null]
	if not front_exists:
		return [FieldInteraction.NONE, x, y, null]
	if state.rift_stage > 0:
		var transfer := TimeRift.is_transfer(state, front_x, front_y)
		return [FieldInteraction.ENTER if transfer else FieldInteraction.NONE, x, y, null]
	var behavior: int = database.behavior_at(front_x, front_y, category, state.map_variants, state.place, opened)
	var entrance: bool = behavior == 0x0E and WorldTransitionRules.entry_for_step(state, database, front_x, front_y) != null
	var stairs: bool = behavior == 0x0F and (WorldTransitionRules.find_stair(database, front_x, front_y, state.place) != null or state.returns.size() > 0)
	return [FieldInteraction.ENTER if entrance or stairs else FieldInteraction.NONE, x, y, null]


func is_unopened_visible_chest(x: int, y: int, category: int, opened: int) -> bool:
	return database.block_at(x, y, category, state.map_variants, state.place, opened) == 1 \
		and bool(GameSearch.has_search_tile(self, x, y, false))


func find_talk_target(x: int, y: int, category: int, opened: int) -> Array:
	if database.behavior_at(x, y, category, state.map_variants, state.place, opened) == 0x16:
		# Original $8000/$F999 searches one more square across a counter.
		x += WorldNavigation.DELTA_X[state.direction]
		y = WorldNavigation.neighbor_y(y, state.direction)
	return [navigation.npc_at(state.place, x, y), x]


func talk_to_npc(npc, x: int) -> void:
	world_actors.face(npc, (state.direction + 2) & 3)
	if CaoCaoTomb.try_talk(self, npc) or TimeRift.try_talk(self, npc):
		return
	if npc.slot == ZuoCiTrial.SLOT and npc.place == state.place:
		talking_npc_local_x = null
		speaker_id = -1
		ZuoCiTrial.talk(self)
		return
	if GuanYuHealing.try_talk(self, npc):
		return
	talking_npc_local_x = x & 15
	speaker_id = npc.general_id
	GameFieldTalk.begin_original_field_talk(self, npc)
	GameDialogue.queue_actions(self, world_actors.interaction(npc, state))


func return_to_world() -> void:
	menu = null
	dialogue = null
	opening_oath_scene = false
	field_key_wait_completed = Callable()
	mode = ScreenMode.WORLD


func reset_world_visuals(initial_formation: bool = false) -> void:
	_rift_blocked_direction = -1
	# GameScriptedNpcMotion / GameFloodPlan / GameFieldTalk / GameBohaiBridgePass /
	cancel_lu_bu_departure()
	cancel_guan_zhang_departure()
	cancel_field_quake()
	cancel_source_npc_motion()
	cancel_flood_plan()
	cancel_field_talk()
	cancel_bohai_bridge_pass()
	cancel_search()
	if navigation.category(state.place) != 2:
		state.field_tactic_cave_entry_warp_id = -1
	state.migrate_legacy_search_progress(database)
	if is_instance_valid(database.terrain) and navigation.category(state.place) == 3:
		database.terrain.restore_palace_position(state)
	_reset_walk_clock()
	visual_x = state.x * 16
	visual_y = ViewportRules.tile_y_to_pixel_y(state.y)
	moving = false
	party_trail.reset(state, initial_formation)
	world_actors.enter_scene(state, campaign)


func late_update() -> void:
	if fatal_error != null or art == null:
		return
	var music: int
	if mode == ScreenMode.TITLE:
		music = title_music
	elif records_active and state == null:
		music = SoundRules.TITLE_MUSIC
	elif records_active or state == null:
		music = SoundRules.RECORD_MENU_MUSIC
	elif battle != null:
		music = battle_music_for_presentation()
	elif starting_house_music and state.place == 5:
		music = SoundRules.RECORD_MENU_MUSIC
	else:
		music = SoundRules.world_music(state, navigation.category(state.place))
	if ending_active:
		music = ending_music_override
	if mode == ScreenMode.TRANSITION and transition_music_held:
		music = transition_music
	if music >= 0:
		audio_player.track(music)
	render_frame()


func battle_has_officer() -> bool:
	if battle != null:
		for enemy in battle.enemies:
			if enemy.id >= 8:
				return true
	return false


func prepare_field_windows() -> void:
	var field_dialogue = presented_field_dialogue()
	if field_dialogue != null:
		field_dialogue.field_canvas_width = wide_canvas_width()
	world_view.field_dialogue_window_bounds = field_dialogue.actor_window_bounds if field_dialogue != null else null
	world_view.field_dialogue_portrait_bounds = field_dialogue.field_portrait_bounds if field_dialogue != null else null
	world_view.actor_window_bounds = dialogue.actor_window_bounds if mode == ScreenMode.DIALOGUE and dialogue != null else null
	world_view.additional_actor_window_bounds = null
	world_view.third_actor_window_bounds = null
	world_view.extra_actor_window_bounds = null
	if menu != null and not shows_field_overview and (mode == ScreenMode.MENU or (mode == ScreenMode.DIALOGUE and menu.retain_during_dialogue)) and menu.fc_layout:
		if mode == ScreenMode.DIALOGUE:
			world_view.additional_actor_window_bounds = menu.actor_window_bounds
		else:
			world_view.actor_window_bounds = menu.actor_window_bounds
			if menu.dialogue_backdrop != null:
				world_view.additional_actor_window_bounds = menu.dialogue_backdrop.actor_window_bounds
	apply_kong_ming_window_bounds()
	apply_zhou_cang_window_bounds()
	apply_bohai_bridge_window_bounds()
	apply_field_talk_window_bounds()
	apply_flood_window_bounds()
	apply_field_quake_window_bounds()
	apply_guan_zhang_window_bounds()
	apply_shop_window_bounds()


func hud_section() -> StringName:
	if records_active:
		return &"Records"
	if viewing_battle_officer() or mode == ScreenMode.STATISTICS:
		return &"OfficerSheet"
	if battle != null and battle_controller != null and (mode == ScreenMode.BATTLE or battle_menu_active):
		return &"BattleHud"
	if shop_session != null:
		return &"Shop"
	return &"Menu"


func draw_overlay(surface) -> void:
	surface.draw_layer = "Menu"
	if is_bohai_bridge_ui_visible():
		GameBohaiBridgePass.draw_original_bohai_bridge_ui(self, surface)
	elif is_guan_zhang_ui_visible():
		GameGuanZhangDeparture.draw_original_guan_zhang_ui(self, surface)
	elif is_zhou_cang_ui_visible():
		GameZhouCang.draw_original_zhou_cang_ui(self, surface)
	elif is_kong_ming_ui_visible():
		GameKongMing.draw_original_kong_ming_ui(self, surface)
	elif is_field_quake_ui_visible():
		GameFieldQuake.draw_original_field_quake_ui(self, surface)
	elif is_flood_ui_visible() or source_npc_motion_keeps_windows:
		GameFloodPlan.draw_original_flood_ui(self, surface)
	elif is_field_talk_ui_visible():
		GameFieldTalk.draw_original_field_talk_ui(self, surface)
	else:
		if menu != null and (mode == ScreenMode.MENU or (mode == ScreenMode.DIALOGUE and menu.retain_during_dialogue)):
			menu.draw(surface, art)
		surface.draw_layer = "Dialogue"
		if mode == ScreenMode.DIALOGUE and dialogue != null:
			dialogue.draw(surface, art, clock)


## 实时显示和转场捕获共用控件布局。每个窗口只绑定当前页面的数据。
func update_hud(hud: UiScene, units: BattleScene, backdrop_only := false) -> void:
	var page := hud_section()
	if units != null and world_scene.hd_field != null:
		var air := world_scene.hd_field.atmosphere
		units.snowfall = air.strength if air.kind == HdAtmosphere.Kind.SNOW else 0.0
	hud.begin(hud_width(), page, units)
	if backdrop_only and units != null:
		BattleBackdrop.draw(hud, battle_controller.presentation.backdrop)
	else:
		if records_active:
			GameRecords.draw_original_records(self, hud)
		elif mode == ScreenMode.STATISTICS:
			GameOfficerSheet.draw_officer_sheet(self, hud)
		elif viewing_battle_officer():
			GameOfficerSheet.draw_selected_enemy(self, hud)
		elif units != null:
			battle_controller.draw(hud)
		draw_overlay(hud)
	hud.finish()


## 画面切换时只更新当前场景，隐藏的页面不参与合成。
func render_frame() -> void:
	crt_layer.visible = GameplaySettings.crt_filter()
	var transition := mode == ScreenMode.TRANSITION
	var ending := mode == ScreenMode.ENDING
	var title := mode == ScreenMode.TITLE and not records_active
	var live := not (transition or ending or title)
	var opening := live and not records_active and (mode == ScreenMode.OPENING or opening_oath_scene)
	var in_battle := live and hud_section() == &"BattleHud"
	if not transition:
		transition_scene.transition_off()
	if not title:
		title_scene.hide()
	if not ending:
		ending_scene.hide()
	opening_scene.set_native_active(opening)
	battle_scene.set_native_active(in_battle)
	if ending:
		GameEnding.render_ending_frame(self)
		return
	var world := live and uses_extended_world()
	world_scene.set_native_active(world)
	ui_scene.set_native_active(live)
	if transition:
		GameTransitions.render_visual_transition(self)
		return
	if title:
		title_scene.present(title_view, title_clock.frame, title_accumulator)
		return
	prepare_field_windows()
	ui_scene.modulate = Color.WHITE
	update_hud(ui_scene, battle_scene if in_battle else null)
	if opening:
		# 结义对白会拓宽界面，插图仍以正中 256 像素画幅为准。
		var origin := ui_scene.position + Vector2(ui_scene.center_offset_x * ui_scene.ratio, 0)
		opening_scene.present(origin, ui_scene.ratio, opening_oath_scene)
	if world:
		world_scene.set_brightness(1.0)
		var progress := clampf(movement, 0.0, 1.0) if moving else 1.0
		var center := Vector2(visual_x, visual_y)
		# 用刚完成的两个逻辑位置插值，落脚后仍显示最后半步，不预测下一格的碰撞。
		if mode == ScreenMode.WORLD and Engine.max_fps > 60 and _last_walk_delta > 0.0:
			progress -= _last_walk_delta * (1.0 - walk_frame_accumulator)
			center = party_trail.pixel_position(state, 0, progress)
		world_scene.render(state, center.x, center.y, clock, progress, moving, wide_canvas_width())


func uses_extended_world() -> bool:
	if mode == ScreenMode.ENDING:
		return ending_shows_world
	return mode == ScreenMode.TRANSITION or (not records_active and state != null \
		and battle == null and not opening_oath_scene and mode != ScreenMode.TITLE \
		and mode != ScreenMode.STATISTICS and mode != ScreenMode.OPENING)


func uses_battle_backdrop() -> bool:
	if battle_controller == null or battle == null:
		return false
	if not (mode == ScreenMode.BATTLE or battle_menu_active):
		return false
	if mode == ScreenMode.TRANSITION or mode == ScreenMode.STATISTICS:
		return false
	if battle_controller.presentation.phase == BattlePhase.STATISTICS:
		return false
	return battle_controller.presentation.backdrop != BattleBackdrop.BackdropTerrain.NONE


func presented_field_dialogue():
	if state == null or battle != null or records_active \
			or mode == ScreenMode.TRANSITION or mode == ScreenMode.STATISTICS \
			or mode == ScreenMode.TITLE or mode == ScreenMode.OPENING or mode == ScreenMode.ENDING:
		return null
	var panel = null
	if is_bohai_bridge_ui_visible():
		panel = bohai_bridge_body
	elif is_guan_zhang_ui_visible():
		panel = dialogue
	elif is_zhou_cang_ui_visible():
		panel = zhou_cang_body
	elif is_kong_ming_ui_visible():
		panel = GameKongMing.original_kong_ming_body(self)
	elif is_field_quake_ui_visible():
		panel = dialogue
	elif is_field_talk_ui_visible():
		panel = dialogue if dialogue != null else field_talk_body
	elif is_flood_ui_visible() or source_npc_motion_keeps_windows:
		panel = (dialogue if dialogue != null else field_talk_body) \
			if bool(GameFieldTalk.is_original_field_talk_owner(self)) else dialogue
	elif mode == ScreenMode.DIALOGUE:
		panel = dialogue
	else:
		panel = (menu.dialogue_backdrop if menu != null else null) if mode == ScreenMode.MENU else null
	return panel


func hud_width() -> int:
	var wide_menu: bool = menu != null and menu.uses_wide_canvas \
		and (mode == ScreenMode.MENU or (mode == ScreenMode.DIALOGUE and menu.retain_during_dialogue))
	if not viewing_battle_officer() and mode != ScreenMode.STATISTICS and not uses_battle_backdrop() \
			and not shows_field_overview and not wide_menu and presented_field_dialogue() == null:
		return 256
	return GameDisplay.hud_width(wide_canvas_width())


## 等待本帧合成完成后再截图。无图形设备的测试直接检查节点状态。
func capture_frame_async(path: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	render_frame()
	await RenderingServer.frame_post_draw
	capture_frame(path)


func capture_frame(path: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty() or image.save_png(path) != OK:
		push_warning("无法保存视口截图 " + path)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		if menu is InputMappingMenu:
			menu.cancel_capture()
	if what == NOTIFICATION_PREDELETE:
		on_destroy()


func on_destroy() -> void:
	# GameScriptedNpcMotion / GameFloodPlan / GameFieldTalk / GameRecords /
	cancel_lu_bu_departure()
	cancel_guan_zhang_departure()
	cancel_field_quake()
	cancel_source_npc_motion()
	cancel_flood_plan()
	cancel_field_talk()
	cancel_records()
	cancel_bohai_bridge_pass()
	visual_stages = null


#     转发器时把 getter 体替换为模块直调（static func 名与属性名同名），
#     不得与本文件重复定义同名成员。───
func wide_canvas_width() -> int:
	var width: Variant = GameTransitions.wide_canvas_width(self)
	return int(width) if width != null and int(width) > 0 else GameDisplay.LOGICAL_WIDTH


var shows_field_overview: bool:
	get:
		return bool(GameMenus.shows_field_overview(self))


var ending_shows_world: bool:
	get:
		return bool(GameEnding.ending_shows_world(self))


var ending_music_override: int:
	get:
		return int(GameEnding.ending_music_override(self))


var transition_brightness: float:
	get:
		return float(GameTransitions.transition_brightness(self))


var source_npc_motion_keeps_windows: bool:
	get:
		return bool(GameScriptedNpcMotion.source_npc_motion_keeps_windows(self))


#     函数体、保持方法名/签名不变）。───

func queue_actions(actions) -> void:
	GameDialogue.queue_actions(self, actions)


func pump_actions() -> void:
	GameDialogue.pump_actions(self)


func format_rom_text(source, context) -> String:
	return String(GameDialogue.format_rom_text(self, source, context))


func say(text, speaker: int, completed: Callable, opening_narration: bool = false,
		automatic_completion: bool = false, wait: int = 0) -> void:
	GameDialogue.say(self, text, speaker, completed, opening_narration, automatic_completion, wait)


func show_records() -> void:
	GameMenus.show_records(self)


func restart_title() -> void:
	GameOpening.restart_title(self)


func battle_music_for_presentation() -> int:
	return int(GameSpecialBattles.battle_music_for_presentation(self))


## GameFieldQuake/GameGuanZhangDeparture/GameLuBuDeparture/GameRecords/
func cancel_field_talk() -> void:
	GameFieldTalk.cancel_field_talk(self)


func cancel_source_npc_motion() -> void:
	GameScriptedNpcMotion.cancel_source_npc_motion(self)


func cancel_flood_plan() -> void:
	GameFloodPlan.cancel_flood_plan(self)


func cancel_field_quake() -> void:
	GameFieldQuake.cancel_field_quake(self)


func cancel_guan_zhang_departure() -> void:
	GameGuanZhangDeparture.cancel_guan_zhang_departure(self)


func cancel_lu_bu_departure() -> void:
	GameLuBuDeparture.cancel_lu_bu_departure(self)


func cancel_records() -> void:
	GameRecords.cancel_records(self)


func cancel_bohai_bridge_pass() -> void:
	GameBohaiBridgePass.cancel_bohai_bridge_pass(self)


func is_kong_ming_ui_visible() -> bool:
	return bool(GameKongMing.is_kong_ming_ui_visible(self))


func is_zhou_cang_ui_visible() -> bool:
	return bool(GameZhouCang.is_zhou_cang_ui_visible(self))


func is_guan_zhang_ui_visible() -> bool:
	return bool(GameGuanZhangDeparture.is_guan_zhang_ui_visible(self))


func is_shop_ui_visible() -> bool:
	return bool(GameShops.is_shop_ui_visible(self))


func is_field_talk_ui_visible() -> bool:
	return bool(GameFieldTalk.is_field_talk_ui_visible(self))


func is_flood_ui_visible() -> bool:
	return bool(GameFloodPlan.is_flood_ui_visible(self))


func is_field_quake_ui_visible() -> bool:
	return bool(GameFieldQuake.is_field_quake_ui_visible(self))


func is_bohai_bridge_ui_visible() -> bool:
	return bool(GameBohaiBridgePass.is_bohai_bridge_ui_visible(self))


## RTD 六连之外的同族两项）。
func apply_bohai_bridge_window_bounds() -> void:
	GameBohaiBridgePass.apply_bohai_bridge_window_bounds(self)


func apply_field_quake_window_bounds() -> void:
	GameFieldQuake.apply_field_quake_window_bounds(self)


func apply_kong_ming_window_bounds() -> void:
	GameKongMing.apply_kong_ming_window_bounds(self)


func apply_zhou_cang_window_bounds() -> void:
	GameZhouCang.apply_zhou_cang_window_bounds(self)


func apply_guan_zhang_window_bounds() -> void:
	GameGuanZhangDeparture.apply_guan_zhang_window_bounds(self)


func apply_shop_window_bounds() -> void:
	GameShops.apply_shop_window_bounds(self)


func apply_field_talk_window_bounds() -> void:
	GameFieldTalk.apply_field_talk_window_bounds(self)


func apply_flood_window_bounds() -> void:
	GameFloodPlan.apply_flood_window_bounds(self)


#     全量扫描补全，与 archive/docs_generated/_rta_field_scan.txt 一一对应）。───

var bohai_bridge_phase: int = 0                        # enum BohaiBridgePhase（0=默认）
var bohai_bridge_owner: GameState = null
var bohai_bridge_campaign: CampaignRuntime = null
var bohai_bridge_actors: WorldActors = null
var bohai_bridge_actor = null                          # NpcMotionState
var bohai_bridge_step = null                           # BohaiBridgeStep
var bohai_bridge_caller: MenuPanel = null
var bohai_bridge_caller_rows = null
var bohai_bridge_caller_retained: bool = false
var bohai_bridge_owned_actions = null
var bohai_bridge_accumulator: float = 0.0
var bohai_bridge_generation: int = 0
var bohai_bridge_key_completed = Callable()
var bohai_bridge_owned_continuation = null
var bohai_bridge_pending_fresh: int = 0
var bohai_bridge_redraw_completed = Callable()
var bohai_bridge_source_held: int = 0
var bohai_bridge_source_previous: int = 0

var ending_data = null                                # EndingData
var ending_render_state: GameState = null
var ending_accumulator: float = 0.0
var ending_prelude_dialogue = null                     # DialoguePanel
var ending_prelude_menu: MenuPanel = null
var ending_logo_card = null                            # PixelImage
var ending_poses = null                               # EndingActorPose[]
var ending_actors: Array = []                         # readonly List<WorldActorDraw>
var ending_stage_entries: Array = []                   # readonly List<string>
var ending_frame: int = 0
var ending_music: int = 0
var ending_scene_index: int = -1
var ending_stage_index: int = -1
var ending_stage_frame: int = 0

var field_talk_phase: int = 0                          # enum FieldTalkPhase
var field_talk_owner: GameState = null
var field_talk_campaign: CampaignRuntime = null
var field_talk_actors: WorldActors = null
var field_talk_place: int = 0
var field_talk_caller = null                           # MenuPanel caller（鸭子传参）
var field_talk_caller_retained: bool = false
var field_talk_actions = null
var field_talk_body_key_completed = Callable()
var field_talk_body_key_delay: int = 0
var field_talk_body_key_accumulator: float = 0.0
var field_talk_body_wait: int = 0                       # enum DialogueWait
var field_talk_body_deadline: int = 0
var field_talk_body_late_completed = Callable()
var field_talk_transferred = 0                         # enum FieldTalkContinuation（模块可赋 null）
var field_talk_key_completed = Callable()
var field_talk_pending: int = 0
var field_talk_redraw_completed = Callable()

var flood_phase: int = 0                              # enum FloodPhase
var flood_owner: GameState = null
var flood_campaign: CampaignRuntime = null
var flood_actors: WorldActors = null
var flood_actor = null                                # NpcMotionState
var flood_return_route: NpcExitRoute
var flood_accumulator: float = 0.0
var flood_frames: int = 0
var flood_transition_completed = Callable()
var flood_generation: int = 0

var source_npc_motion_phase: int = 0                    # enum SourceNpcMotionPhase
var source_npc_motion_owner: GameState = null
var source_npc_motion_actors: WorldActors = null
var source_npc_motion_actor = null                      # NpcMotionState
var source_npc_motion = null
var source_npc_motion_pending: int = 0
var source_npc_motion_accumulator: float = 0.0
var source_npc_motion_completed = Callable()
var source_npc_motion_generation: int = 0
var source_npc_motion_redraw_completed = Callable()

# visualCompleted 已由 RTF1 批前向声明段落地（本文件后部），此处不再重复。
var visual_before = null                              # VisualSnapshot
var visual_background = null
var redraw_before_background = null
var redraw_before_actors = null
var redraw_after_background = null
var redraw_after_actors = null
var visual_stage_index: int = 0
var visual_stage_frame: int = 0
var transition_camera_x: int = 0
var transition_camera_y: int = 0
var visual_frame_accumulator: float = 0.0

var unhandled_callbacks: Dictionary = {}
var wait_remaining: float = 0.0
var wait_interrupt: int = 0
var wait_complete: int = 0
var field_prompt_ticks: int = 0
var field_prompt_accumulator: float = 0.0
var kong_ming_generation: int = 0

var field_item_list = Callable()
var field_item_command: int = 3                        # FieldCommand.Items（enum 序 3）
var field_order = null                                # FieldOrderState
var input_menu: MenuPanel = null
var menu_accumulator: float = 0.0
var menu_pending_buttons: int = 0
var menu_repeat_byte: int = 0

var previous_field_buttons: int = 0
var pending_field_buttons: int = 0
var previous_dialogue_buttons: int = 0

var title_accumulator: float = 0.0
var title_start_pressed: bool = false
var new_game_opening_frame: int = 0
var new_game_opening_accumulator: float = 0.0
var title_view = null                         # TitleView（惰性 new）
var title_clock = null                        # TitleClock（惰性 new）

var record_store = null                       # RecordStore
var record_backing: SaveStore = null
var records_generation: int = 0

var record_officer_generation: int = 0
var record_officer_menu_epoch: int = 0
var record_officer_retained_menu: MenuPanel = null
var record_officer_caller_menu: MenuPanel = null
var record_officer_caller_rows = null
var record_officer_caller_previous_retain: bool = false
var record_officer_caller_previous_content = Callable()
var record_officer_cursor_ticks: int = 0
var record_officer_cursor_accumulator: float = 0.0
var record_officer_cursor_retained: bool = false

# 源败退 aftermath 字段（level_up 模块消费）
var level_up_owner_state: GameState = null
var level_up_owner_battle = null
var level_up_step = null                       # LevelUpStep
var level_up_sequence = null                   # LevelUpSequence
var level_up_messages: int = 0
var level_up_completed = Callable()
var level_up_generation: int = 0
var level_up_message: bool = false
var level_up_prompt_ticks: int = 0
var level_up_prompt_accumulator: float = 0.0
var level_up_wait_accepted: bool = false
var level_up_wait_frames: int = 0
var level_up_wait_accumulator: float = 0.0
var source_aftermath_page_delay: int = 0
var source_aftermath_page_accumulator: float = 0.0
var source_aftermath_message: bool = false
var surrender_generation: int = 0

# ─── RT 波实例方法 shim（tools/rta_method_scan.ps1 全量扫描 34 项；已落地属主

func add_screen_fade(stages: Array, fading_out: bool, after: bool,
		stage_frames: int = 5, enter: Callable = Callable(), update_every_frame: bool = false) -> void:
	GameTransitions.add_screen_fade(self, stages, fading_out, after, stage_frames, enter, update_every_frame)


func begin_confirmed_field_quake() -> void:
	GameFieldQuake.begin_confirmed_field_quake(self)


func begin_visual_transition(stages: Array, completed: Callable, background_snapshot: bool = false) -> void:
	GameTransitions.begin_visual_transition(self, stages, completed, background_snapshot)


func cancel_search() -> void:
	GameSearch.cancel_search(self)


func capture_field_actors_with_third(window, additional_window, third_window, width: int):
	return GameTransitions.capture_field_actors_with_third(self, window, additional_window, third_window, width)


func capture_field_background(content_mode: int, retain_window_appearance: bool = false):
	return GameTransitions.capture_field_background(self, content_mode, retain_window_appearance)


func capture_transition_destination(content_mode: int) -> void:
	GameTransitions.capture_transition_destination(self, content_mode)


func clear_record_officer_caller() -> void:
	GameRecordOfficer.clear_record_officer_caller(self)


func record_directory():
	return GameRecords.record_directory(self)


func configure_confirmation_menu() -> void:
	GameMenus.configure_confirmation_menu(self)


func configure_menu(x: int, y: int, width: int, rows: int) -> void:
	GameMenus.configure_menu(self, x, y, width, rows)


func draw_reference_confirmation(target, owner, selection: int) -> void:
	GameMenus.draw_reference_confirmation(self, target, owner, selection)


func field_members() -> Array:
	return GameMenus.field_members(self)


func field_name(member) -> String:
	return String(GameMenus.field_name(self, member))


func field_names(members: Array) -> Array:
	return GameMenus.field_names(self, members)


func load_record(slot: int) -> void:
	GameMenus.load_record(self, slot)


func show_field_command_menu(selected) -> void:
	GameMenus.show_field_command_menu(self, selected)


func show_menu(title: String, entries: Array, back: Callable) -> void:
	GameMenus.show_menu(self, title, entries, back)


func ui(key: String, fallback: String) -> String:
	return String(GameMenus.ui(self, key, fallback))



func create_rom_dialogue_context(dialogue_id: int):
	return GameDialogue.create_rom_dialogue_context(self, dialogue_id)


func say_reference_field(id: int, context, speaker: int, completed: Callable,
		wait: int = 0, automatic: bool = false) -> void:
	GameDialogue.say_reference_field(self, id, context, speaker, completed, wait, automatic)


func show_field_confirmation(previous, yes: Callable, no: Callable) -> void:
	GameDialogue.show_field_confirmation(self, previous, yes, no)


func forget_field_talk_windows() -> void:
	GameFieldTalk.forget_field_talk_windows(self)


func release_field_talk() -> void:
	GameFieldTalk.release_field_talk(self)


func redraw_source_field(completed: Callable) -> void:
	GameFieldRedraw.redraw_source_field(self, completed)


func redraw_source_field_prepared(completed: Callable, prepare: Callable) -> void:
	GameFieldRedraw.redraw_source_field_prepared(self, completed, prepare)


func show_field_skill_confirmation(question: String, confirm: Callable, back: Callable) -> void:
	GameFieldTactics.show_field_skill_confirmation(self, question, confirm, back)


## 属主批落地/lead 装配后自动接通）。
func present_field_popup(command) -> void:
	GameFieldOverview.present_field_popup(self, command)


func present_field_skills(skills, empty) -> void:
	GameFieldOverview.present_field_skills(self, skills, empty)


func present_field_party_picker(command, team_page: int = -1, roster = null) -> void:
	GameFieldOverview.present_field_party_picker(self, command, team_page, roster)


func run_level_ups(completed: Callable) -> void:
	GameLevelUp.run_level_ups(self, completed)


func tick_source_npc_idle_gait(moving_actor) -> void:
	GameScriptedNpcMotion.tick_source_npc_idle_gait(self, moving_actor)


func start_scene_transition(change_scene: Callable, door_sound: bool) -> void:
	GameTransitions.start_scene_transition(self, change_scene, door_sound)


func set_text_speed(raw: int) -> void:
	text_speed_raw = TextSpeedRules.validate_raw(raw)
	if battle_controller != null:
		battle_controller.text_speed_raw = raw






var is_ready: bool:
	get:
		return database != null and fatal_error == null


var validation_text_speed: int:
	get:
		return text_speed_raw



func recalculate_strategy_capacity() -> void:
	GameProgressionScript.recalculate_strategy_capacity(self)


func apply_experience_total(experience: int, completed: Callable) -> void:
	GameProgressionScript.apply_experience_total(self, experience, completed)


## 调查过程跨越延时、对白和奖励确认，由当前场景保存进度。
var search_transaction = null
var search_after_delay = null
var search_delay_accumulator: float = 0.0
var search_delay_frames: int = 0
var search_final_acknowledge: bool = false
var search_dialogue_ids: Array = []

var field_quake_phase: int = 0
var field_quake_owner = null
var field_quake_campaign = null
var field_quake_actors = null
var field_quake_menu = null
var field_quake_generation: int = 0
var field_quake_variant: int = 0
var field_quake_place: int = 0
var field_quake_silver_key: bool = false
var field_quake_item_physical: int = 0
var field_quake_item_index: int = 0
var field_quake_transition_completed = null

## 剧情回调会检查所属的转场阶段。完成、取消或替换时断开阶段与回调的循环引用。
var visual_stages = null:
	set(value):
		if visual_stages != null and not is_same(visual_stages, value):
			for stage in visual_stages:
				stage.enter = Callable()
		visual_stages = value

var visual_after = null
var visual_completed = null
var battle_defeat_key_wait: bool = false
var field_overview_menu = null
var field_command_cursor := 0


## 不得重复声明字段、不得重复转发（IsOriginalShopUiVisible /

var shop_session = null
var shop_actor_bounds: Array = []

var roster_completed = null
var roster_operation: int = 0
var roster_main_menu = null

var statistics_officer: int = 0
var statistics_reserve: bool = false

#       game_field_talk.gd 已按 app.* 引用这些字段而本体此前未声明，本批补齐，
var field_talk_generation: int = 0
var field_talk_actor = null
var field_talk_last_menu = null


## 既有占位不重复声明：kongMingGeneration（上方 L1331）、zhouCangBody（L171）。

var kong_ming_phase: int = 0
var kong_ming_owner: GameState = null
var kong_ming_campaign: CampaignRuntime = null
var kong_ming_actors: WorldActors = null
var kong_ming_sleeping = null
var kong_ming_standing = null
var kong_ming_interrupt: int = 0
var kong_ming_complete: int = 0
var kong_ming_wait_ticks: int = 0
var kong_ming_input_polls: int = 0
var kong_ming_outer_polls: int = 0
var kong_ming_tick_accumulator: float = 0.0
var kong_ming_source_held: int = 0
var kong_ming_source_fresh: int = 0
var kong_ming_source_previous: int = 0
var kong_ming_pending_fresh: int = 0
var kong_ming_owned_actions = null
var kong_ming_owned_continuation = null
var kong_ming_ui_active: bool = false
var kong_ming_question_active: bool = false
var kong_ming_caller_menu: MenuPanel = null
var kong_ming_question_menu: MenuPanel = null
var kong_ming_caller_rows = null
var kong_ming_caller_selection: int = 0
var kong_ming_question_selection: int = 0
var kong_ming_window_ticks: int = 0
var kong_ming_window_accumulator: float = 0.0
var kong_ming_retained_body = null
var kong_ming_question_repeat_at: int = 0

var zhou_cang_phase: int = 0
var zhou_cang_owner: GameState = null
var zhou_cang_campaign: CampaignRuntime = null
var zhou_cang_actors: WorldActors = null
var zhou_cang_actor = null
var zhou_cang_generation: int = 0
var zhou_cang_held: int = 0
var zhou_cang_fresh: int = 0
var zhou_cang_previous: int = 0
var zhou_cang_pending: int = 0
var zhou_cang_clock_ticks: int = 0
var zhou_cang_repeat_at: int = 0
var zhou_cang_wait_polls: int = 0
var zhou_cang_accumulator: float = 0.0
var zhou_cang_clock_accumulator: float = 0.0
var zhou_cang_ui_active: bool = false
var zhou_cang_caller: MenuPanel = null
var zhou_cang_question: MenuPanel = null
var zhou_cang_caller_rows = null
var zhou_cang_caller_selection: int = 0
var zhou_cang_question_selection: int = 0
var zhou_cang_owned_actions = null
var zhou_cang_owned_continuation = null
var zhou_cang_stages = null


func owns_shop(shop) -> bool:
	return GameShopsScript.owns_shop(self, shop)


func begin_shop(stock_id: int):
	return GameShopsScript.begin_shop(self, stock_id)


func cancel_shops() -> void:
	GameShopsScript.cancel_shops(self)


func open_shop(id: int, supplies: bool) -> void:
	GameShopsScript.open_shop(self, id, supplies)


func show_shop_services(shop) -> void:
	GameShopsScript.show_shop_services(self, shop)


func show_shop_feedback(text) -> void:
	GameShopsScript.show_shop_feedback(self, text)


func open_shop_sale(id: int) -> void:
	GameShopsScript.open_shop_sale(self, id)


func shop_text(shop, id: int, completed: Callable, append: bool = true,
		wait: int = DialogueWaitRules.DialogueWait.AUTOMATIC, context = null) -> void:
	GameShopsScript.shop_text(self, shop, id, completed, append, wait, context)


func finish_shop(shop, id: int) -> void:
	GameShopsScript.finish_shop(self, shop, id)


func shop_menu(shop, template: int, entries: Array, back: Callable, selection: int = 0):
	return GameShopsScript.shop_menu(self, shop, template, entries, back, selection)


func refresh_shop_resources(shop) -> void:
	GameShopsScript.refresh_shop_resources(self, shop)


func show_shop_stock(shop, feedback = null) -> void:
	GameShopsScript.show_shop_stock(self, shop, feedback)


func select_shop_stock(shop, item) -> void:
	GameShopsScript.select_shop_stock(self, shop, item)


func show_shop_recipients(shop, item, feedback = null) -> void:
	GameShopsScript.show_shop_recipients(self, shop, item, feedback)


func buy_shop_item(shop, item, recipient) -> void:
	GameShopsScript.buy_shop_item(self, shop, item, recipient)


func shop_question(shop, yes: Callable, no: Callable) -> void:
	GameShopsScript.shop_question(self, shop, yes, no)


func show_shop_sellers(shop) -> void:
	GameShopsScript.show_shop_sellers(self, shop)


func select_shop_seller(shop, seller) -> void:
	GameShopsScript.select_shop_seller(self, shop, seller)


func show_shop_sale_items(shop, seller) -> void:
	GameShopsScript.show_shop_sale_items(self, shop, seller)


func quote_shop_sale(shop, seller, index: int) -> void:
	GameShopsScript.quote_shop_sale(self, shop, seller, index)


func open_food_shop() -> void:
	GameShopsScript.open_food_shop(self)


func show_food_stock(shop, feedback = null) -> void:
	GameShopsScript.show_food_stock(self, shop, feedback)


func buy_shop_food(shop, selection: int) -> void:
	GameShopsScript.buy_shop_food(self, shop, selection)


func draw_shop_window(target, painter, window) -> void:
	GameShopsScript.draw_shop_window(self, target, painter, window)



func show_field_formations() -> void:
	GameFormationScript.show_field_formations(self)


func field_formation_error(id: int):
	return GameFormationScript.field_formation_error(self, id)


func confirm_field_formation(id: int) -> void:
	GameFormationScript.confirm_field_formation(self, id)


func apply_field_formation(id: int) -> void:
	GameFormationScript.apply_field_formation(self, id)



func show_roster_officer(completed: Callable) -> void:
	GameRosterScript.show_roster_officer(self, completed)


func roster_key(operation: int) -> String:
	return GameRosterScript.roster_key(self, operation)


func complete_roster_officer() -> void:
	GameRosterScript.complete_roster_officer(self)


func cancel_roster_officer() -> void:
	GameRosterScript.cancel_roster_officer(self)


func say_roster(dialogue_id: int, member_id: int, completed: Callable) -> void:
	GameRosterScript.say_roster(self, dialogue_id, member_id, completed)


func begin_roster_operation(operation: int) -> void:
	GameRosterScript.begin_roster_operation(self, operation)


func draw_roster_main(target, painter) -> void:
	GameRosterScript.draw_roster_main(self, target, painter)


func roster_bounds(width: int, count: int, members: bool) -> Rect2i:
	return GameRosterScript.roster_bounds(self, width, count, members)


func configure_roster_list(members: bool, has_next_page: bool) -> void:
	GameRosterScript.configure_roster_list(self, members, has_next_page)


func draw_roster_list(target, owner, members: bool, has_next_page: bool, selection: int) -> void:
	GameRosterScript.draw_roster_list(self, target, owner, members, has_next_page, selection)


func show_roster_reserve_page(page: int, select_arrow: bool) -> void:
	GameRosterScript.show_roster_reserve_page(self, page, select_arrow)


func select_roster_reserve(reserve_index: int) -> void:
	GameRosterScript.select_roster_reserve(self, reserve_index)


func show_roster_dismiss_confirmation(reserve_index: int, id: int) -> void:
	GameRosterScript.show_roster_dismiss_confirmation(self, reserve_index, id)


func show_roster_leave_members() -> void:
	GameRosterScript.show_roster_leave_members(self)


func show_roster_statistics(id: int) -> void:
	GameRosterScript.show_roster_statistics(self, id)



func show_officer_sheet(id: int, reserve: bool, back: Callable) -> void:
	GameOfficerSheetScript.show_officer_sheet(self, id, reserve, back)


func update_officer_sheet(buttons: int) -> void:
	GameOfficerSheetScript.update_officer_sheet(self, buttons)


##  本批让位，消费侧用调用形」——本批落真身转发。）
func viewing_battle_officer() -> bool:
	return GameOfficerSheetScript.viewing_battle_officer(self)


func draw_selected_enemy(target) -> void:
	GameOfficerSheetScript.draw_selected_enemy(self, target)


func draw_officer_sheet(target, enemy = null) -> void:
	GameOfficerSheetScript.draw_officer_sheet(self, target, enemy)


# ══════════════════════════════════════════════════════════════════════════
# sourceAftermathMessage / sourceAftermathPageDelay /
# ──────────────────────────────────────────────────────────────────────────
var battle_id: int = -1
var chained_battle_source: int = -1
var battle_rewards_issued: bool = false

var surrender_active: bool = false
var surrender_retained_body: bool = false
var surrender_index: int = 0
var surrender_general: int = -1
var surrender_quote: int = 0
var surrender_delay_frames: int = 0
var surrender_delay_accumulator: float = 0.0
var source_aftermath_prompt_accumulator: float = 0.0
var surrender_enemy_ids = null
var surrender_menu = null
var surrender_phase: int = 0
var surrender_demand: int = 0

var sima_script_active: bool = false
var sima_music_held: bool = false
var sima_message_direction_confirm: bool = false
var sima_reference_message: bool = false
var sima_music: int = -1
var sima_dialogue_id: int = -1
var sima_line: int = 0
var sima_portrait_side: int = 1
var sima_delay_frames: int = 0
var sima_pending_presses: int = 0
var sima_previous_held_buttons: int = 0
var sima_frame_accumulator: float = 0.0
var sima_delay_completed = Callable()
var sima_counterspell_completed = Callable()
var sima_counterspell = null
var sima_phase: int = 0

var guan_zhang_phase: int = 0                         # enum GameGuanZhangDeparture.GuanZhangPhase.None
var guan_zhang_owner = null                            # GameState
var guan_zhang_campaign = null                         # CampaignRuntime
var guan_zhang_actors = null                           # WorldActors
var guan_zhang_anchor = null                           # NpcMotionState
var guan_zhang_caller = null                           # MenuPanel（鸭子传参）
var guan_zhang_question = null                         # MenuPanel
var guan_zhang_caller_retained: bool = false
var guan_zhang_question_retained: bool = false
var guan_zhang_body = null                             # DialoguePanel
var guan_zhang_reporters: Array = []                   # Array[NpcMotionState]
var guan_zhang_reporter_before: Array = []              # 快照（ScriptSnapshot 副本）
var guan_zhang_transition_completed = null
var guan_zhang_key_completed = null                     # 同上（Update 与 fieldKeyWaitCompleted 比对）
var guan_zhang_motion_completed = null                  # 同上
var guan_zhang_generation: int = 0
var guan_zhang_pending: int = 0
var yuan_shang_return_requested: bool = false
var yuan_shang_victory_context: bool = false
var yuan_shang_speaker_direction: int = 0
var yuan_shang_version: int = 0
var yuan_shang_fresh_pending: int = 0
var yuan_shang_accumulator: float = 0.0
var yuan_shang_sequence = null                         # GameYuanShang17.YuanShangSequence
var yuan_shang_actor = null                            # NpcMotionState
var lu_bu_departure_final_wait: bool = false
var lu_bu_departure_generation: int = 0
var lu_bu_departure_owner = null                        # GameState
var lu_bu_departure_battle = null                       # BattleEngine
var lu_bu_departure_controller = null                   # BattleController
var lu_bu_departure_completed = null
