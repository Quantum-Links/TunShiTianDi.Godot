extends SceneTree


var _fails := 0
var _checks := 0


func _ok(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("  ok  " + what)
	else:
		_fails += 1
		printerr("FAIL: " + what)


func _make_engine(db) -> Array:
	var enemies = EncounterRules.build_party(db, 1, 2, [20261204])
	var allies = EncounterRules.build_party(db, 1, 2, [987654321])
	var engine = BattleEngine.new(allies, enemies, 1337)
	engine.database = db
	return [engine, allies]


func _label_center_y(label: Label) -> float:
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	if GameplaySettings.pixel_font():
		return label.position.y + size * label.scale.y * 0.5
	return label.position.y + font.get_ascent(size) - 0.38 * size


func _check_shared_gauge(app: GameApplication, view: BattleView) -> void:
	var guan = BattleLoadout.from_character(app.database, 0xA9, 40)
	var zhang = BattleLoadout.from_character(app.database, 0xAA, 40)
	var zhou = BattleLoadout.from_character(app.database, 0x66, 40, true)
	guan.max_soldiers = 2000
	zhang.max_soldiers = 1000
	zhou.max_soldiers = 12000
	var battle := BattleEngine.new([guan, zhang], [zhou])
	var state := BattleViewState.new()
	state.phase = BattlePhase.FIRST_COMMAND
	state.allied_soldiers = [1600, 1000]
	state.enemy_soldiers = [1600]
	var ui := app.ui_scene
	var scene := app.battle_scene
	for terrain in [BattleBackdrop.BackdropTerrain.PLAINS, BattleBackdrop.BackdropTerrain.WATER]:
		state.backdrop = terrain
		ui.begin(428, &"BattleHud", scene)
		view.draw(ui, battle, state)
		ui.finish()
		var allied := scene.unit(0, 0).bar
		var enemy := scene.unit(1, 0).bar
		_ok(allied.value == 40 and enemy.value == 40 and scene.unit(0, 1).bar.value == 25,
				"兵力条采用当前演出兵数，敌将上限不影响刻度")
		var plain: bool = terrain == BattleBackdrop.BackdropTerrain.PLAINS
		var expected_ally := BattleGauge.TERRAIN_COLOR if plain else BattleGauge.ALLY_TIER_COLORS[1]
		var expected_enemy := BattleGauge.ENEMY_TIER_COLORS[1] if plain else BattleGauge.TERRAIN_COLOR
		_ok(allied.material.get_shader_parameter("ink") == expected_ally
				and enemy.material.get_shader_parameter("ink") == expected_enemy,
				"重用战斗节点时关羽和周瑜分别在平地和水面显示黄条")
	# 相同画面重画时不应反复隐藏角色，清空一帧时仍要让所有部件退场。
	var unit := scene.unit(0, 0)
	var changes := [0]
	var record := func(): changes[0] += 1
	for part in [unit.body, unit.readout, unit.bar]:
		part.visibility_changed.connect(record)
	ui.begin(428, &"BattleHud", scene)
	view.draw(ui, battle, state)
	ui.finish()
	_ok(changes[0] == 0 and unit.body.visible and unit.readout.visible and unit.bar.visible,
			"战场重复绘制保持常驻部件可见")
	for part in [unit.body, unit.readout, unit.bar]:
		part.visibility_changed.disconnect(record)
	ui.begin(428, &"BattleHud", scene)
	ui.finish()
	_ok(not unit.body.visible and not unit.readout.visible and not unit.bar.visible,
			"清空战场时不残留上一帧的武将和读数")


func _check_silence(app: GameApplication, view: BattleView) -> void:
	var allies := []
	for id in [0xA8, 0xA9, 0xAA, 0xB0, 0xD7]:
		allies.append(BattleLoadout.from_character(app.database, id, 48))
	var battle := BattleEngine.new(allies, [BattleLoadout.from_character(app.database, 0x70, 48, true)])
	var state := BattleViewState.new()
	state.backdrop = BattleBackdrop.BackdropTerrain.PLAINS
	state.phase = BattlePhase.ACTION
	state.allied_formation = FormationRules.FormationId.SILENCE
	state.action = BattleTypes.BattleEvent.new()
	state.action.kind = BattleTypes.BattleActionKind.FORMATION
	state.action.has_formation_change = true
	state.formation_move_frames = 209
	var ui := app.ui_scene
	var scene := app.battle_scene
	for beat in [[0, false], [20, true], [39, false], [207, false], [209, false], [210, false], [211, true]]:
		state.formation_move_frame = beat[0]
		if beat[0] == 209:
			state.action.has_formation_change = false
			state.action.kind = BattleTypes.BattleActionKind.ATTACK
			state.action.target_side = 1
			state.action.has_target_life = true
			state.action.target_alive = true
			state.action.amount = 10
			state.action_progress = 0.4
		elif beat[0] == 210:
			state.action.side = 1
			state.action.target_side = 0
		elif beat[0] == 211:
			state.phase = BattlePhase.FIRST_COMMAND
			state.allied_formation = FormationRules.FormationId.SCATTER
		ui.begin(428, &"BattleHud", scene)
		view.draw(ui, battle, state)
		ui.finish()
		var correct := scene.unit(1, 0).body.visible
		for slot in allies.size():
			var unit := scene.unit(0, slot)
			correct = correct and unit.body.visible == beat[1] and unit.readout.visible and unit.bar.visible
		_ok(correct, "静寂阵五人同步显隐，保留兵力栏和对方小人 %d" % beat[0])


func _check_full_ranks(app: GameApplication, view: BattleView) -> void:
	var allies := []
	var enemies := []
	for id in [0xA8, 0xA9, 0xAA, 0xB0, 0xD7]:
		allies.append(BattleLoadout.from_character(app.database, id, 40))
	for id in [0x70, 0x71, 0x78, 0x83, 0x88]:
		enemies.append(BattleLoadout.from_character(app.database, id, 40, true))
	for army in [allies, enemies]:
		army[4].max_soldiers = 65535
		army[4].soldiers = 65535
	var battle := BattleEngine.new(allies, enemies)
	battle.database = app.database
	var ui := app.ui_scene
	var scene := app.battle_scene
	var state := BattleViewState.new()
	state.phase = BattlePhase.FIRST_COMMAND
	var pixel := GameplaySettings.pixel_font()
	for terrain in BattleBackdrop.TERRAIN_COUNT:
		state.backdrop = terrain
		for spec in [[256, 4.0], [428, 3.0], [428, 4.5], [428, 6.0]]:
			var width: int = spec[0]
			var ratio: float = spec[1]
			var hd := ratio == 4.5
			ui.begin(width, &"BattleHud", scene)
			ui.ratio = ratio
			scene.begin(ui.position, ratio, width)
			view.draw(ui, battle, state)
			ui.finish()
			var tag := "%s %d x%s %s " % [BattleBackdrop.TERRAIN_NAMES[terrain], width, ratio, "pixel" if pixel else "serif"]
			var dot := GameDisplay.art_scale(ratio) if pixel else 1.0
			var points := roundi((10 if hd else 9) * ratio)
			var count_size := (12 if hd else 10) if pixel else points
			# 字形中心最多偏移半个像素格，普通字体按屏幕像素对齐。
			var tolerance := dot * 0.5
			if hd:
				var backdrop := BattleBackdrop.panorama(terrain)
				var coverage := Rect2()
				if scene.terrain_image.is_visible_in_tree():
					coverage = scene.terrain_image.transform * scene.terrain_image.get_rect()
				for sprite: Sprite2D in scene.get_node("SpriteRoot").get_children():
					if sprite.visible and sprite.texture == backdrop.source_texture:
						var tile := Rect2(sprite.position + sprite.offset * sprite.scale,
								sprite.region_rect.size * sprite.scale)
						coverage = coverage.merge(tile) if coverage.has_area() else tile
				_ok(coverage.grow(0.001).encloses(Rect2(0, 0, width, GameDisplay.LOGICAL_HEIGHT)),
						tag + "extended terrain covers the frame")
			var dock := BattleView.battle_dock_bounds(ui)
			for side in 2:
				var first := scene.unit(side, 0).body.position.y - 8.0
				# 以调整后最高的背景边界校验所有阵位，人物坐标不能随背景移动。
				var upper_gap := first + 8.0 * (1.0 - scene.art_factor) - 34 * scene.art_factor
				var last_end := 0
				var clear := true
				var aligned := true
				for index in FormationRules.SLOT_COUNT:
					var unit := scene.unit(side, index)
					var top := roundi(unit.body.position.y) - 8
					var bar_top := roundi(unit.bar.position.y)
					var height := roundi(unit.bar.size.y * unit.bar.scale.y)
					clear = clear and unit.body.visible and unit.bar.visible \
							and top == 39 + index * 28 and top >= last_end + 4 \
							and bar_top + height == top + 24 and height == (8 if hd else 7) \
							and is_equal_approx(unit.body.global_scale.x, 4.0 if hd else ratio) \
							and roundi(absf(unit.bar.size.x * unit.bar.scale.x)) == (52 if hd else 50)
					var officer: Label = unit.readout.get_node("OfficerName")
					var count: Label = unit.readout.get_node("TroopCount")
					var bar_center := bar_top + height * 0.5
					aligned = aligned and count.get_theme_font_size("font_size") == count_size \
							and officer.scale.y >= dot - 0.01 \
							and absf(_label_center_y(officer) - unit.body.position.y * ui.ratio) <= tolerance + officer.scale.y * 0.5
					if pixel:
						# 点阵数字的可见笔画从第 2 格开始，上下边应与兵力条完全一致。
						var ink_top := count.position.y + 2.0 * count.scale.y
						var ink_height := (8.0 if hd else 7.0) * count.scale.y
						aligned = aligned and count.get_theme_font("font") == PixelUiFont.font_for(count_size) \
								and is_equal_approx(ink_top, bar_top * ratio) \
								and is_equal_approx(ink_height, height * ratio)
					else:
						aligned = aligned and absf(_label_center_y(count) - bar_center * ui.ratio) <= tolerance \
								and absf(count_size * 0.77 - height * ratio) <= 2.0
					last_end = bar_top + height
				_ok(aligned, tag + "name on actor and count on gauge, side %d" % side)
				var portrait := BattleView.battle_portrait_bounds(ui, side)
				var lower_gap := mini(dock.position.y, portrait.position.y) - last_end
				_ok(clear and upper_gap >= 5.0 and lower_gap == 6,
						tag + "fixed rows clear terrain and controls, side %d" % side)
			_ok(dock.end.y <= GameDisplay.LOGICAL_HEIGHT and
					BattleView.battle_message_bounds(ui, false).size.y == dock.size.y and
					BattleView.battle_message_bounds(ui, true).position.y == dock.position.y,
					tag + "command and message area")


func _check_target_hand(app: GameApplication, view: BattleView) -> void:
	var team := []
	for id in [0xA8, 0xA9, 0xAA]:
		team.append(BattleLoadout.from_character(app.database, id, 40))
	var battle := BattleEngine.new(team, [BattleLoadout.from_character(app.database, 0x70, 40, true)])
	battle.database = app.database
	var ui := app.ui_scene
	var scene := app.battle_scene
	var state := BattleViewState.new()
	state.backdrop = BattleBackdrop.BackdropTerrain.HILLS
	for side in 2:
		state.phase = BattlePhase.ALLY_TARGET if side == 0 else BattlePhase.ENEMY_TARGET
		state.selected_target = 2 if side == 0 else 0
		ui.begin(428, &"BattleHud", scene)
		ui.ratio = 4.5
		ui.section.begin(ui.ratio)
		scene.begin(ui.position, ui.ratio, 428)
		view.draw(ui, battle, state)
		ui.finish()
		var leader := scene.unit(0, 0).body
		_ok(leader.position.y == 47 and leader.position.y == scene.unit(1, 0).body.position.y
				and scene.unit(0, 2).body.position.y == 103,
				"three vs one keeps the same slots as five vs five")
		var center := scene.unit(side, state.selected_target).body.position * ui.ratio
		var found := false
		for hand: TextureRect in ui.section.find_children("*", "TextureRect", false, false):
			if hand.visible and hand.texture == UiSkin.BATTLE_TARGET:
				var offset := hand.position + hand.size * 0.5 - center
				found = hand.size.is_equal_approx(Vector2(64, 64)) and hand.flip_h == (side == 0) \
						and offset.is_equal_approx(Vector2(76 if side == 0 else -76, 0))
		_ok(found, "target hand follows actor scale and faces side %d" % side)


func _check_hit_numbers(app: GameApplication, view: BattleView, engine: BattleEngine) -> void:
	var state := BattleViewState.new()
	state.backdrop = BattleBackdrop.BackdropTerrain.PLAINS
	state.phase = BattlePhase.FIELD
	var ui := app.ui_scene
	var scene := app.battle_scene
	var left := scene.unit(0, 0).hit_number
	var right := scene.unit(1, 0).hit_number
	view.show_hit_number(state, 0, 0, -125)
	view.show_hit_number(state, 1, 0, 320)
	var y := 0.0
	for frame in [0, 8, 16, 40]:
		for hit in state.hit_numbers:
			hit.age = float(frame)
		state.advance_hit_numbers(0)
		ui.begin(428, &"BattleHud", scene)
		view.draw(ui, engine, state)
		ui.finish()
		if frame == 0:
			y = left.position.y
			_ok(left.visible and left.text == "+125" and left.modulate.g > left.modulate.r, "兵力恢复为绿色正数")
			_ok(right.visible and right.text == "320" and right.modulate.r > right.modulate.g, "损兵为红色")
			_ok(left.position.x > scene.unit(0, 0).body.position.x and
				right.position.x + right.size.x * right.scale.x < scene.unit(1, 0).body.position.x,
				"两军飘字分别位于面朝方向")
		elif frame == 8:
			_ok(left.position.y < y and right.position.y == left.position.y, "同时起跳")
		elif frame == 16:
			_ok(left.position.y == y, "回落")
		else:
			_ok(not left.visible and not right.visible and state.hit_numbers.is_empty(), "数字消失")


func _initialize() -> void:
	_run.call_deferred()


func _check_unreadable_sheet(scene: BattleScene) -> void:
	# 占位纹理有尺寸但没有 CPU 图像，模拟设备无法回读。不能整张图集贴上屏。
	var source := PlaceholderTexture2D.new()
	source.size = Vector2(96, 16)
	var pose := AtlasTexture.new()
	pose.atlas = source
	pose.region = Rect2(16, 0, 16, 16)
	var actor := WorldScene.ACTOR_SCENE.instantiate() as FieldActor
	actor._show_frame(pose)
	_ok(actor.texture == source and actor.region_enabled and actor.region_rect == pose.region
			and actor.offset == Vector2(-8, -8), "unreadable walk sheet uses original source region")
	actor.free()
	scene.begin(Vector2.ZERO, 1.0, 256)
	scene.place_sprite("Actor", source, pose.region, Vector2i(30, 12), true, false, Color.WHITE, 1)
	scene.finish()
	var sprite: Sprite2D = scene.get_node("SpriteRoot").get_child(0)
	_ok(sprite.texture == source and sprite.region_enabled and sprite.region_rect == pose.region
			and sprite.flip_h and sprite.offset == Vector2.ZERO and sprite.material == null,
			"unreadable battle sheet keeps original pose and facing")


func _run() -> void:
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var app: GameApplication = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	var pair := _make_engine(app.database)
	var engine = pair[0]
	var view := BattleView.new(app.database, app.art)
	var scene := app.battle_scene
	var ui := app.ui_scene
	scene.set_native_active(true)
	ui.set_native_active(true)
	const Terrain = BattleBackdrop.BackdropTerrain
	for spec in [[BattlePhase.FIRST_COMMAND, Terrain.PLAINS, 428],
			[BattlePhase.MESSAGE, Terrain.WATER, 428],
			[BattlePhase.FIRST_COMMAND, Terrain.HILLS, 256],
			[BattlePhase.FIRST_COMMAND, Terrain.NONE, 428]]:
		var state := BattleViewState.new()
		state.phase = spec[0]
		state.backdrop = spec[1]
		if state.phase == BattlePhase.MESSAGE:
			state.message = "火计发动"
			state.speaker_id = engine.allies[0].id
			state.message_side = 0
		var width: int = spec[2]
		var source := PixelScreen.new(width, width > 256)
		source.rasterize = false
		view.draw(source, engine, state)
		ui.begin(width, &"BattleHud", scene)
		# 逐精灵对比使用和旧画布一致的视野。上面的满编用例另测扩展视野。
		ui.ratio = 4.0
		scene.begin(ui.position, ui.ratio, width)
		view.draw(ui, engine, state)
		ui.finish()
		var tag := "phase %d terrain %d width %d " % spec
		_ok(scene.position.is_equal_approx(ui.position) and scene.scale.x == ui.ratio, tag + "layout")
		_ok(scene.has_backdrop == (spec[1] != Terrain.NONE), tag + "panorama")
		var sprites := []
		var labels := []
		var bars := []
		var native_ground := DisplayServer.get_name() != "headless"
		if native_ground:
			var ground := scene.battlefield
			if spec[1] == Terrain.NONE:
				_ok(not scene.terrain_image.visible and (ground == null or
						ground.render_target_update_mode == SubViewport.UPDATE_DISABLED), tag + "hide panorama")
			else:
				_ok(ground != null and ground.terrain == spec[1] and scene.terrain_image.is_visible_in_tree()
						and ground.render_target_update_mode == SubViewport.UPDATE_ALWAYS
						and scene.terrain_image.texture == ground.get_texture()
						and ground.landscape.get_shader_parameter("panorama") == BattleBackdrop.panorama(spec[1]).source_texture,
						tag + "native panorama source")
		for node in scene.find_children("*", "CanvasItem", true, false):
			# 原生地形在独立视口合成，包含足影和粒子；仅对比主画布上的精灵。
			if node == scene.terrain_image or node.get_viewport() != scene.get_viewport():
				continue
			if not node.is_visible_in_tree():
				continue
			if node is Sprite2D or node is AnimatedSprite2D:
				sprites.append(node)
			if node is Label:
				labels.append(node.text)
			if node is TextureProgressBar:
				bars.append(node)
		for node in ui.find_children("*", "Label", true, false):
			if node.is_visible_in_tree():
				labels.append(node.text)
		sprites.sort_custom(func(a,b): return a.z_index < b.z_index)
		var expected := []
		var expected_text := []
		var expected_bars := 0
		for c in source.commands:
			if native_ground and c.layer == BattleBackdrop.DRAW_LAYER:
				continue
			if c.texture != null and scene.accepts(c.layer):
				expected.append(c)
			if c.text != "":
				expected_text.append(c.text)
			if c.layer == "Battle Readout" and c.texture != null:
				expected_bars += 1
		labels.sort()
		expected_text.sort()
		_ok(labels == expected_text, tag + "all readouts and controls")
		_ok(expected_bars == bars.size(), tag + "native strength bars")
		_ok(sprites.size() == expected.size(), tag + "all actors and background strips")
		for i in mini(sprites.size(), expected.size()):
			var c = expected[i]
			var node = sprites[i]
			var origin: Vector2 = node.position
			if node is FieldActor:
				origin -= Vector2(8, 8)
				var region := Rect2i(c.source_x, c.source_y, 16, 16)
				var expected_frame: Image = c.texture.get_image().get_region(region)
				var actual: Image = node.current_texture().get_image()
				_ok(actual.get_size() == region.size and actual.get_data() == expected_frame.get_data(),
						tag + "original walk frame")
				_ok(node.current_texture().atlas == c.texture and node.current_texture().region == Rect2(region)
						and not node.region_enabled and node.offset == Vector2(-9, -9)
						and _check_ink(node.texture, expected_frame), tag + "outlined walk frame")
			else:
				origin += node.offset * node.scale
				_ok(node.texture == c.texture and node.region_rect == Rect2(c.source_x,c.source_y,c.width,c.height), tag + "source")
			_ok(origin == Vector2(c.x,c.y) and node.flip_h == c.flip_x, tag + "position and facing")
			_ok(node.modulate.is_equal_approx(c.color), tag + "tint")
		source.dispose()
	_check_shared_gauge(app, view)
	_check_silence(app, view)
	for pixel in [false, true]:
		GameplaySettings.settings.pixel_font = pixel
		_check_full_ranks(app, view)
		_check_hit_numbers(app, view, engine)
	_check_target_hand(app, view)
	# 两侧兵力条只绘制原分格，不在填充区域外围铺黑底。
	for side in 2:
		var unit := scene.unit(side, 0)
		_ok(not unit.has_node("Outline"), "no gauge outline")
		for spec in [[640, 64], [100, 10], [31, 4], [1, 1], [0, 0]]:
			var troops: int = spec[0]
			unit.reset()
			unit.show_strength("兵士", troops, BattleGauge.fill(troops, 0), side == 1, PaletteDisplay.color(0x28),
				Rect2(0, 0, 48, 14), 11, Rect2(0, 16, 48, 12), 9,
				Rect2i(50, 16, 50, 8), 1.0, 1)
			_ok(unit.bar.visible == (troops > 0), "troops %d visible" % troops)
			if troops > 0:
				var mode := TextureProgressBar.FILL_LEFT_TO_RIGHT if side == 1 else TextureProgressBar.FILL_RIGHT_TO_LEFT
				_ok(unit.bar.position == Vector2(100, 16) and unit.bar.fill_mode == mode
						and unit.bar.max_value == 64 and unit.bar.value == spec[1]
						and unit.bar.material.get_shader_parameter("ink") == PaletteDisplay.color(0x28),
						"troops %d alignment, length and terrain color" % troops)
	var tex: PixelImage = app.art.characters.walk(engine.allies[0].id)
	var transposed := TransposedTexture.variant(tex.source_texture)
	for outlined in [true, false, true]:
		GameplaySettings.settings.actor_outline = outlined
		ui.begin(256, &"BattleHud", scene)
		ui.draw_layer = "Actor"
		ui.blit(tex,0,0,16,16,66,44,true,null,true)
		ui.blit(tex,80,0,16,16,90,44,false,null,true)
		ui.finish()
		_ok(scene.used_sprites == 2, "two transposed sprites")
		for i in 2:
			var sprite: Sprite2D = scene.get_node("SpriteRoot").get_child(i)
			var region := Rect2(0, 80 * i, 16, 16)
			_ok(sprite.region_rect == region and sprite.flip_v == (i == 0) and not sprite.flip_h,
					"transposed region and facing")
			if outlined:
				_ok(not sprite.region_enabled and sprite.offset == Vector2(-9, -9)
						and _check_ink(sprite.texture, transposed.get_image().get_region(Rect2i(region))),
						"outlined transposed frame")
			else:
				_ok(sprite.region_enabled and sprite.texture == transposed and sprite.offset == Vector2.ZERO
						and sprite.texture.get_size() == Vector2(16, 96), "original transposed sheet")
	_ok(not scene.unit(0,0).body.is_visible_in_tree(), "unused actors invisible")
	_check_unreadable_sheet(scene)
	scene.set_native_active(false)
	_ok(not scene.is_visible_in_tree(), "disabled battle")
	print("SMOKE NATIVE-BATTLE ", "OK" if _fails == 0 else "FAIL", " CHECKS=", _checks, " FAILS=", _fails)
	quit(0 if _fails == 0 else 1)


## 独立按八邻域计算期望颜色，连同四侧新增的透明留白逐点核对。
func _check_ink(texture: Texture2D, source: Image) -> bool:
	var image := texture.get_image()
	var bounds := Rect2i(Vector2i.ZERO, source.get_size())
	if image.get_size() != bounds.size + Vector2i(2, 2):
		return false
	for y in image.get_height():
		for x in image.get_width():
			var p := Vector2i(x - 1, y - 1)
			var expected := source.get_pixelv(p) if bounds.has_point(p) else Color.TRANSPARENT
			if expected.a8 == 0:
				expected = Color(0, 0, 0, 0)
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						var neighbor := p + Vector2i(dx, dy)
						if bounds.has_point(neighbor) and source.get_pixelv(neighbor).a8 != 0:
							expected = ActorOutline.INK
			if image.get_pixel(x, y) != expected:
				return false
	return true
