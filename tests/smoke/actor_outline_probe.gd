## 窗口模式下逐像素检查外描边。左右相邻帧全实色，中间帧留有透明缺口。
extends SceneTree

const SIZE := Vector2i(80, 80)
const FRAME := Rect2i(0, 0, 16, 16)


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("需要窗口模式读取角色精灵和地图画布。")
		quit(1)
		return
	_run.call_deferred()


func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var sheet := Image.create_empty(48, 16, false, Image.FORMAT_RGBA8)
	sheet.fill(Color.WHITE)
	sheet.fill_rect(Rect2i(16, 3, 5, 7), Color.TRANSPARENT)
	sheet.fill_rect(Rect2i(28, 10, 1, 2), Color.TRANSPARENT)
	var pose := AtlasTexture.new()
	pose.atlas = ImageTexture.create_from_image(sheet)
	pose.region = Rect2(16, 0, 16, 16)
	var canvas := SubViewport.new()
	canvas.name = "Actor2D"
	canvas.size = SIZE
	canvas.transparent_bg = true
	canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(canvas)
	var actor := WorldScene.new_actor()
	canvas.add_child(actor)
	actor._show_frame(pose)
	actor.position = Vector2(40, 40)
	actor.scale = Vector2.ONE * 4

	var field: HdField = load("res://game/world/hd2d/canvas_field.tscn").instantiate()
	root.add_child(field)
	field.transparent_bg = true
	field.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	field.canvas.ground.hide()
	# 隐藏光照图的显示精灵，保留角色外侧的透明像素。
	field.canvas.lit_surface.hide()
	field.frame_ground(SIZE)
	var actors := Node2D.new()
	actors.name = "Actors"
	field.canvas.add_child(actors)
	var figure: FieldActor = WorldScene.new_actor()
	actors.add_child(figure)
	figure._show_frame(pose)
	figure.position = Vector2(40, 40)
	var failures := 0
	for flip in 4:
		actor.flip_h = (flip & 1) != 0
		actor.flip_v = (flip & 2) != 0
		figure.flip_h = actor.flip_h
		figure.flip_v = actor.flip_v
		# 用地图的实际四倍缩放和镜头偏移，关闭落地影以单测轮廓。
		field.canvas.present(Vector2(30, 30), Vector2.ZERO, [figure], 0.0)
		field.canvas.hide_unused(0)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		for view in [canvas, field]:
			var actual: Image = view.get_texture().get_image()
			var errors := 0
			for y in SIZE.y:
				for x in SIZE.x:
					var p := Vector2i(SIZE.x - 1 - x if actor.flip_h else x, SIZE.y - 1 - y if actor.flip_v else y)
					var expected := _expected(sheet, p / 4 - Vector2i(2, 2))
					var color := actual.get_pixel(x, y)
					if color.a8 != expected.a8 or (expected.a8 > 0 and not color.is_equal_approx(expected)):
						errors += 1
			print(view.name, " flip=", flip, " mismatches=", errors)
			failures += errors
	failures += await _check_pillow(canvas, actor, pose, sheet)
	canvas.queue_free()
	failures += await _check_motion(field, figure)
	failures += await _check_battle_frames()
	print("Actor outline failures=", failures)
	quit(0 if failures == 0 else 1)


## 卧床帧的透明留白随翻转换边，直接核对上屏像素，防止节点存在却看不到人。
func _check_pillow(canvas: SubViewport, actor: FieldActor, pose: AtlasTexture, sheet: Image) -> int:
	var frames := SpriteFrames.new()
	frames.add_animation(&"down")
	frames.add_frame(&"down", pose)
	actor.sprite_frames = FieldActor._pillow_pose(frames)
	actor.rotation = PI * 0.5
	actor.flip_v = true
	actor.set_pose(2, 0, false)
	await RenderingServer.frame_post_draw
	var image := canvas.get_texture().get_image()
	var head := sheet.duplicate() as Image
	head.fill_rect(Rect2i(16, 8, 16, 8), Color.TRANSPARENT)
	var errors := 0
	for y in SIZE.y:
		for x in SIZE.x:
			var expected := _expected(head, Vector2i(y, x) / 4 - Vector2i(2, 2))
			var color := image.get_pixel(x, y)
			if color.a8 != expected.a8 or (expected.a8 > 0 and not color.is_equal_approx(expected)):
				errors += 1
	print("Pillow mismatches=", errors)
	return errors


## 固定同一帧，仅移动相机或武将。裁去平移造成的透明留边后，逐字节比较轮廓和填色。
func _check_motion(field: HdField, figure: FieldActor) -> int:
	var logical := Vector2i(96, GameDisplay.LOGICAL_HEIGHT)
	field.aim(127, 5, logical)
	figure.field_material = field.canvas.actor_material
	figure.flip_v = false
	figure.set_pose(2, 0, false)
	var target := Vector2(6048, 6220 + field.projection.lift - 1)
	var view := SubViewport.new()
	view.disable_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.snap_2d_transforms_to_pixel = true
	view.snap_2d_vertices_to_pixel = true
	root.add_child(view)
	var battle: BattleScene = load("res://game/battle/battle.tscn").instantiate()
	view.add_child(battle)
	battle.setup()
	battle.set_native_active(true)
	var unit := battle.unit(0, 0)
	var entry := {"id": 166, "walking": "walk_01", "field_walking": ""}
	var frame: AtlasTexture = load("res://assets/characters/walk_01.tres").get_frame_texture("down", 0)
	var failures := 0
	for height: int in [540, 720, 900, 960, 1000, 1016, 1024, 1032, 1056, 1080, 1200, 1440]:
		var ratio := float(height) / GameDisplay.LOGICAL_HEIGHT
		var scale := GameDisplay.art_scale(ratio)
		var half := Vector2i(roundi(48 * ratio), roundi(32 * ratio))
		view.size = Vector2i(half.x * 2, half.y)
		var reference: Array[Image] = []
		for i in 16:
			var origin := Vector2(6000 + i * 0.5, 6100)
			field.projection.pose(figure, target, origin, scale)
			field.present(logical * StitchedMap.DETAIL, origin, [figure], 0.0, scale)
			field.canvas.hide_unused(0)
			# 同一张行走图分别走战斗站姿、攻击帧的两种定位方式。
			battle.begin(Vector2(-0.4, 0), ratio, logical.x)
			unit.body.scale = Vector2.ONE * battle.art_factor
			unit.pose(entry, Vector2i(12 + i, 8), 2, 0, Color.WHITE, 1)
			battle.place_sprite("Actor", frame.atlas, frame.region, Vector2i(60 + i, 8),
				false, false, Color.WHITE, 2)
			battle.finish()
			await RenderingServer.frame_post_draw
			if i == 0:
				await RenderingServer.frame_post_draw
				if field.size != Vector2i((Vector2(logical) * scale).round()):
					failures += 1
			var shot := view.get_texture().get_image()
			var areas: Array[Image] = [field.get_texture().get_image(),
				shot.get_region(Rect2i(Vector2i.ZERO, half)),
				shot.get_region(Rect2i(Vector2i(half.x, 0), half))]
			for j in areas.size():
				var bounds := areas[j].get_used_rect()
				var image := areas[j].get_region(bounds) if bounds.has_area() else Image.new()
				if i == 0:
					reference.append(image)
				if image.is_empty() or image.get_size() != reference[j].get_size() \
						or image.get_data() != reference[j].get_data():
					printerr("Outline changed ", ["field", "stance", "attack"][j], " height=", height, " step=", i)
					failures += 1
	return failures


## 倒地和武器使用运行时拼出的独立贴图，与站姿图集的尺寸、原点不同。
## 每轮都复用同十个节点，先读无描边的实机帧，再按屏幕位置核对每个像素。
func _check_battle_frames() -> int:
	var view := SubViewport.new()
	view.size = Vector2i(256, 96)
	view.disable_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var battle: BattleScene = load("res://game/battle/battle.tscn").instantiate()
	var ui: UiScene = load("res://game/ui/ui_scene.tscn").instantiate()
	view.add_child(battle)
	view.add_child(ui)
	battle.setup()
	battle.set_native_active(true)
	var db := RomDatabase.load_game()
	var art := RomArt.new(db)
	var attacks := BattleAttackArt.get_shared()
	var ids := [168, 169, 170, 215, 65, 112, 181, 48, 211, 136]
	var failures := 0
	for pose in 4:
		var bare: Image
		var first: Image
		for step in 4:
			GameplaySettings.settings.actor_outline = step % 2 == 1
			ui.begin(256, &"BattleHud", battle)
			battle.begin(Vector2.ZERO, 1.0, 256)
			for slot in ids.size():
				var id: int = ids[slot]
				var side := int(slot >= 5)
				var point := Vector2i(19 + slot % 5 * 50, 21 + side * 48)
				if pose == 3:
					art.fallen_battle_character(ui, id, side, point)
				else:
					ui.draw_layer = "Battle Weapon"
					var unit := BattleTypes.BattleUnit.new()
					unit.id = id
					var clip := attacks.weapon_clip(unit)
					# 部分武器只有两段动作，第三次读最后一帧。
					var age := mini(pose, clip.poses.size() - 1) * (clip.frames_per_pose + 1)
					attacks.draw_weapon(ui, unit, side, point, age, art.character_battle_colors(id))
			ui.finish()
			await RenderingServer.frame_post_draw
			var image := view.get_texture().get_image()
			if step == 0:
				bare = image
			elif step == 1:
				first = image
				var errors := _battle_pixels(bare, image)
				print("Battle pose=", pose, " sprites=", battle.used_sprites, " mismatches=", errors)
				failures += errors
			elif image.get_data() != (bare if step == 2 else first).get_data():
				printerr("Battle changed after toggle, pose=", pose, " step=", step)
				failures += 1
			if battle.used_sprites != ids.size():
				failures += 1
	view.queue_free()
	return failures


func _battle_pixels(bare: Image, outlined: Image) -> int:
	var errors := 0
	var visible := PackedInt32Array()
	visible.resize(10)
	for y in bare.get_height():
		for x in bare.get_width():
			var color := bare.get_pixel(x, y)
			if color.a8 != 0:
				if color != Color.BLACK:
					visible[mini(x / 50, 4) + (y / 48) * 5] += 1
			else:
				for row in range(maxi(y - 1, 0), mini(y + 2, bare.get_height())):
					for col in range(maxi(x - 1, 0), mini(x + 2, bare.get_width())):
						if bare.get_pixel(col, row).a8 != 0:
							color = ActorOutline.INK
			if outlined.get_pixel(x, y) != color:
				errors += 1
	return errors + visible.count(0)


func _inside(sheet: Image, p: Vector2i) -> bool:
	return FRAME.has_point(p) and sheet.get_pixel(16 + p.x, p.y).a8 > 0


func _expected(sheet: Image, p: Vector2i) -> Color:
	if _inside(sheet, p):
		return Color.WHITE
	for y in range(-1, 2):
		for x in range(-1, 2):
			if _inside(sheet, p + Vector2i(x, y)):
				return ActorOutline.INK
	return Color.TRANSPARENT
