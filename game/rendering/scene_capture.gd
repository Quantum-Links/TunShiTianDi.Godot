class_name SceneCapture
extends RefCounted
## 每张快照只绘制一次。保留 SubViewport 的纹理直到最后一段转场用完它。
## 和实时帧共享关卡、动画、字体等资源，快照中的控件与相机各自独立。

## 不能用 preload。编译脚本的线程持有 GDScript 缓存锁并等待场景，加载该场景的线程
## 又要等同一把锁来读取场景里的脚本，启动时会卡在标题图。主场景就绪后再载入。
static var _battle_scene: PackedScene
static var _encounter_hud: PackedScene
static var _ui_scene: PackedScene

var viewport: SubViewport
var width: int
var ratio: float
var _battle: BattleScene
var _hud: UiScene


## 启动时载入并保留引用，首次转场不必再读盘。
static func prepare_scenes() -> void:
	if _battle_scene != null:
		return
	_battle_scene = load("res://game/battle/battle.tscn")
	_encounter_hud = load("res://game/ui/encounter_hud.tscn")
	_ui_scene = load("res://game/ui/ui_scene.tscn")


func _init(app: GameApplication, canvas_width: int, transparent := false) -> void:
	prepare_scenes()
	width = canvas_width
	var window := GameDisplay.render_size()
	var display := GameDisplay.frame_rect(window.x, window.y)
	ratio = display.size.y / 240.0
	viewport = SubViewport.new()
	viewport.name = "FrozenFrame"
	viewport.transparent_bg = transparent
	viewport.size = Vector2i(roundi(canvas_width * ratio), roundi(240 * ratio))
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	app.transition_scene.add_child(viewport)
	viewport.canvas_transform = Transform2D(0.0, (Vector2(viewport.size) - Vector2(window)) * 0.5)
	if not transparent:
		var fill := ColorRect.new()
		fill.name = "Black"
		fill.color = Color.BLACK
		fill.position = -viewport.canvas_transform.origin
		fill.size = viewport.size
		viewport.add_child(fill)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(viewport) and not viewport.is_queued_for_deletion():
		viewport.queue_free()


func texture() -> Texture2D:
	return viewport.get_texture()


## 普通遇敌与战后返回期间，主地图只会停在一个位置。沿用主视口的图层，
## 仅重画最后半步和相机，保留当前裁剪、景深和人物脚下的阴影。
func freeze_world(app: GameApplication) -> void:
	var world := app.world_scene
	app.prepare_field_windows()
	world.set_native_active(false)
	world.render(app.state, app.visual_x, app.visual_y, app.clock,
			clampf(app.movement, 0.0, 1.0) if app.moving else 1.0, app.moving, width)
	world.freeze_frame()
	var display := world.get_node("Display") as Sprite2D
	var image := Sprite2D.new()
	image.centered = display.centered
	image.texture = display.texture
	image.material = display.material
	image.texture_filter = display.texture_filter
	image.transform = world.transform * display.transform
	viewport.add_child(image)


## 擦除阶段不再需要带人物的画面。地表、照明和时间都保持在触发遇敌的那一帧。
func hide_party(world: WorldScene) -> void:
	for actor in world.actor_pool:
		actor.hide()
	world.hd_field.canvas.hide_unused(0)
	world.hd_field.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func render_world(app: GameApplication, include_party: bool) -> void:
	var world: WorldScene = load("res://game/world/world.tscn").instantiate()
	world.use_stitched_maps = app.world_scene.use_stitched_maps
	viewport.add_child(world)
	world.setup(app.world_view, app.world_scene.backdrop)
	world.render(app.state, app.visual_x, app.visual_y, app.clock,
			clampf(app.movement, 0.0, 1.0) if app.moving else 1.0,
			app.moving, width, include_party)
	world.set_native_active(true)
	world.freeze_frame()


func render_actors(app: GameApplication) -> void:
	var poses := []
	var pad := GameDisplay.art_padding(width, ratio)
	var projection := HdProjection.new()
	var field := app.world_scene.hd_field
	var origin := HdProjection.camera_origin(Vector2(app.visual_x, app.visual_y), width, pad, StitchedMap.DETAIL)
	var ink: ShaderMaterial
	if field != null and app.world_scene.backdrop != null:
		projection.configure(app.state.place, app.navigation.category(app.state.place), Vector2i(width, 240) + pad * 2)
		origin.y -= projection.lift
		ink = field.actor_snapshot(app.state.place, projection, origin, app.clock)
	app.world_view.collect_actors(width, app.state, app.visual_x, app.visual_y,
			clampf(app.movement, 0.0, 1.0) if app.moving else 1.0, poses, ratio, projection)
	var root := Node2D.new()
	root.name = "Actors"
	viewport.add_child(root)
	GameDisplay.apply_canvas_layout(root, width, true)
	for pose in poses:
		var actor := WorldScene.new_actor()
		root.add_child(actor)
		var id := clampi(pose.id, 0, BattleCharacterArt.CHARACTER_COUNT - 1)
		actor.field_material = ink if not pose.bed else null
		actor.set_world_actor(app.art.characters.entries[id], pose)
		if projection.extent == Vector2.ZERO:
			actor.position = Vector2(pose.x + 8, pose.y + 8)
		else:
			var point: Vector2 = pose.world_position.snappedf(1.0 / StitchedMap.DETAIL)
			projection.pose(actor, point + Vector2(8, 8), origin, root.scale.x)
			actor.position -= origin + Vector2(pad)


## 野战淡入只用两军读数，剧情与通用快照仍保留完整窗口。
func prepare_encounter() -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_prepare_battle()
	_hud = _encounter_hud.instantiate()
	viewport.add_child(_hud)


func _prepare_battle() -> void:
	_battle = _battle_scene.instantiate()
	viewport.add_child(_battle)
	_battle.setup()
	_battle.set_native_active(true)


func render_game(app: GameApplication, retain_opacity: bool, background_only := false) -> void:
	app.prepare_field_windows()
	if app.mode == ScreenMode.TITLE and not app.records_active:
		var title: TitleScene = load("res://game/title/title.tscn").instantiate()
		viewport.add_child(title)
		title.present(app.title_view, app.title_clock.frame, app.title_accumulator)
		return
	if app.uses_extended_world():
		render_world(app, not (background_only or app.capture_world_background_only))
		if background_only:
			return
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	if app.hud_section() == &"BattleHud" and _battle == null:
		_prepare_battle()
	if app.mode == ScreenMode.OPENING or app.opening_oath_scene:
		var opening: OpeningScene = load("res://game/title/opening.tscn").instantiate()
		viewport.add_child(opening)
		opening.setup(app)
		opening.set_native_active(true)
		var window := GameDisplay.render_size()
		opening.present(GameDisplay.frame_rect(window.x, window.y).position, ratio, app.opening_oath_scene)
	if _hud == null:
		_hud = _ui_scene.instantiate()
		viewport.add_child(_hud)
	_hud.frozen = not retain_opacity
	if retain_opacity:
		_hud._windows = app.ui_scene._windows.duplicate()
	app.update_hud(_hud, _battle, background_only)
	if _battle != null and _battle.has_backdrop and _battle.terrain_image.visible:
		_battle.battlefield.render_target_update_mode = SubViewport.UPDATE_ONCE
