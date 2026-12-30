extends Node2D
class_name WorldScene
## 世界场景用固定地表和动态 TileMapLayer 铺图，Sprite2D 在世界坐标中移动，Camera2D 跟随队长。
## 地图细节在四倍分辨率的 SubViewport 绘制，逻辑坐标和人物步长保持不变。
## TileMapLayer 分别处理可编辑地块、动态水面、岸线和帐篷外土地。
## 使用左上角锚点的相机，避免像素移动时出现半格偏移。

## 往返城门时只保留上次看见的格子。相机、人物、粒子和动态光照仍按当前帧更新。
class TileWindow:
	var key: Array
	var area: Rect2i
	var phase: int
	var layers: Array[PackedByteArray] = []
	var blocks: Dictionary[Vector2i, int]
	var resolved: Dictionary[Vector2i, Vector2i]
	var water: Dictionary[Vector2i, Vector3i]


const MAX_WINDOWS := 4
const TILE_PIXELS: int = 16
const WATER_PIXELS: int = 8
const VIEW_HEIGHT: int = 240
const ACTOR_Z_BASE: int = 100
const WATER_FRAMES := preload("res://game/world/hd2d/water_frames.gdshader")

## TileSet 源索引约定：地图 = category(0..6)，7 = 楼桑地图替换，8 = 剧情山脊；
## 水 = 0 常规 / 1 楼桑 / 2 阴影；岸线 = 0 旧岸线 / 1 二代岸线。
const LOUSANG_MAP_SOURCE: int = 7
const RIDGE_MAP_SOURCE := 8
const LOUSANG_WATER_SOURCE: int = 1

# 仅供离线图块比对测试使用。游戏始终用拼接地图。
var use_stitched_maps := true
@export var canvas_scene: PackedScene
@export_group("F6 地图预览")
@export_range(0, 127) var preview_place := 127
@export var preview_cell := Vector2i(384, 385)
var hd_field: HdField
var _blocks: Dictionary[Vector2i, int] = {}
## 缓存可见区和岸线外沿一圈的最终地块与帐边偏移，随剧情、开箱和地形修订一起失效。
var _resolved: Dictionary[Vector2i, Vector2i] = {}
var backdrop: StitchedMap
var _detail := 1
var world_view: WorldView = null
var database: RomDatabase = null
var art: RomArt = null

var viewport: SubViewport = null
var world_root: Node2D = null
var map_layer: TileMapLayer = null
var water_layer: TileMapLayer = null
var _bank_water: TileMapLayer
var _bank_quarters := {}
var shore_layer: TileMapLayer = null
var soil_layer: TileMapLayer = null
var actors_root: Node2D = null
var camera: Camera2D = null

var map_tileset: TileSet = null
var water_tileset: TileSet = null
var shore_tileset: TileSet = null
var soil_tileset: TileSet = null

static var _actor_scene: PackedScene
var actor_pool: Array[FieldActor] = []
var _actor_draws: Array = []  # WorldActorDraw（collect_actors 复用缓冲）
var _windows: Dictionary[int, TileWindow] = {}
var _map_key: Array = []
var _map_area := Rect2i()
var _water_phase := -1
var _water_material: ShaderMaterial
const UNDER_BANK := -1
var _water_cells: Dictionary[Vector2i, Vector3i] = {}  # 水格 → (图源、图集行、-1 岸下 / 0 明水 / 1 岸影)
var _canvas_width: int = GameDisplay.LOGICAL_WIDTH
var _brightness: float = 1.0
var _native_active: bool = false
var _tilesets_ready: bool = false
# 重建计数（自检/诊断用：键控门控生效时保持低位）。
var map_rebuilds: int = 0
var water_rebuilds: int = 0


## 首次使用时载入。脚本 preload 带脚本的场景会让后台加载偶发死锁，见 SceneCapture。
static func new_actor() -> FieldActor:
	if _actor_scene == null:
		_actor_scene = load("res://game/world/field_actor.tscn")
	return _actor_scene.instantiate() as FieldActor


func request_world_map() -> void:
	if use_stitched_maps:
		var stitched: StitchedMap = $WorldViewport/WorldRoot/StitchedMap
		stitched.request_world_map()


## 装配依赖并搭节点树（测试可离树调用；无需 _ready）。
func setup(world_view_: WorldView, source: StitchedMap = null) -> void:
	world_view = world_view_
	database = world_view_.database
	art = world_view_.art
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	viewport = $WorldViewport
	viewport.disable_3d = true
	world_root = $WorldViewport/WorldRoot
	map_layer = $WorldViewport/WorldRoot/MapLayer
	water_layer = $WorldViewport/WorldRoot/WaterLayer
	_bank_water = $WorldViewport/WorldRoot/BankWater
	shore_layer = $WorldViewport/WorldRoot/ShoreLayer
	soil_layer = $WorldViewport/WorldRoot/SoilLayer
	actors_root = $WorldViewport/WorldRoot/Actors
	camera = $WorldViewport/WorldRoot/WorldCamera
	var stitched: StitchedMap = $WorldViewport/WorldRoot/StitchedMap
	if use_stitched_maps and stitched.setup(source):
		backdrop = stitched
		_bank_quarters = stitched.get_node("PlaceGround").tile_set.get_meta(&"bank_quarters", {})
		if source == null:
			database.terrain = stitched
		_detail = StitchedMap.DETAIL
		viewport.size = Vector2i(_canvas_width, VIEW_HEIGHT) * _detail
		camera.zoom = Vector2.ONE * _detail
		# 坐标由四倍视口对齐，不能提前把走路进度舍入到整格原图像素。
		viewport.snap_2d_transforms_to_pixel = false
		$Display.scale = Vector2.ONE / _detail
	actors_root.hide()
	if is_inside_tree() and DisplayServer.get_name() != "headless":
		hd_field = canvas_scene.instantiate()
		add_child(hd_field)
		hd_field.attach_display($Display)
		actors_root.reparent(hd_field.canvas, false)
		actors_root.show()
		# 子视口先于父视口绘制，保证移动的首帧就按本帧底图照明，快照也只需一次绘制。
		viewport.reparent(hd_field.canvas.light_map, false)
		hd_field.bind_ground(viewport.get_texture())
		# 快照与实时地图各用自己的相位，过门时互不影响。
		if backdrop != null and not art.prefer_true_color:
			_water_material = ShaderMaterial.new()
			_water_material.shader = WATER_FRAMES
			water_layer.material = _water_material
			_bank_water.material = _water_material
	if camera.is_inside_tree():
		camera.make_current()
	visible = false


func _ready() -> void:
	if get_tree().current_scene == self:
		request_world_map()
		var db: RomDatabase = RomDatabase.load_game()
		var trail := PartyTrail.new()
		var actors := WorldActors.new(db, trail)
		var state := GameState.new_game()
		state.place = preview_place
		state.x = preview_cell.x
		state.y = preview_cell.y
		trail.reset(state)
		actors.enter_scene(state, CampaignRuntime.new(db))
		setup(WorldView.new(db, WorldNavigation.new(db), RomArt.new(db), actors, trail))
		set_native_active(true)
		render(state, state.x * 16, ViewportRules.tile_y_to_pixel_y(state.y), 0, 1.0, false,
				GameTransitions.window_canvas_width())
	if camera != null:
		camera.make_current()


## 常规世界帧的唯一开关：非过渡、非记录、有 state 且无战斗时接管世界呈现。
func set_native_active(active: bool) -> void:
	if _native_active == active:
		return
	_native_active = active
	visible = active
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if hd_field != null:
		hd_field.render_target_update_mode = viewport.render_target_update_mode
		if active and backdrop != null:
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func freeze_frame() -> void:
	camera.force_update_scroll()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	if hd_field != null:
		hd_field.render_target_update_mode = SubViewport.UPDATE_ONCE


func set_brightness(brightness: float) -> void:
	_brightness = brightness
	modulate = Color(brightness, brightness, brightness, 1.0)


func canvas_width() -> int:
	return _canvas_width


# ─── 每帧渲染（与 WorldView.Draw 同参数的原生替身）───────────────────────────
func render(state, visual_x: float, visual_y: float, clock: float,
		step_progress: float, moving: bool, canvas_width: int, draw_actors: bool = true,
		poses: Variant = null, fill_uncovered: bool = false) -> void:
	if world_view == null:
		return
	_canvas_width = canvas_width
	var ui_scale := GameDisplay.apply_canvas_layout(self, canvas_width, true)
	var padding := GameDisplay.art_padding(canvas_width, ui_scale)
	var extent := Vector2i(canvas_width, VIEW_HEIGHT) + padding * 2
	var resized := viewport.size != extent * _detail
	if resized:
		viewport.size = extent * _detail
	$Display.position = -Vector2(padding)
	if not _tilesets_ready:
		_build_tilesets()
		_tilesets_ready = true

	# 镜头和角色对齐到同一输出像素，宽屏扩展不改变角色的世界坐标。
	var origin := HdProjection.camera_origin(Vector2(visual_x, visual_y), canvas_width, padding, _detail)
	if hd_field != null and backdrop != null:
		hd_field.aim(state.place, world_view.navigation.category(state.place), extent)
		origin.y -= hd_field.projection.lift
	var first_x := floori(origin.x / float(TILE_PIXELS))
	var first_y := floori(origin.y / float(TILE_PIXELS))
	var columns := ceili(extent.x / float(TILE_PIXELS)) + 1
	var rows := ceili(extent.y / float(TILE_PIXELS)) + 2
	var moved := camera.position != origin
	if moved:
		camera.position = origin

	var previous_key := _map_key
	var previous_phase := _water_phase
	_render_tiles(state, first_x, first_y, columns, rows, int(clock * 60.0), fill_uncovered)
	_render_actors(state, visual_x, visual_y, step_progress, canvas_width, draw_actors, poses, ui_scale)
	if hd_field != null and backdrop != null:
		# 只有底图可以复用。云影、波光、演员和粒子由独立的画布逐帧合成。
		var new_water := previous_phase != _water_phase and not _water_cells.is_empty()
		if _native_active and (moved or resized or previous_key != _map_key or new_water):
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		hd_field.sync_tiles(_water_cells, _blocks, _map_area, _map_key, backdrop, state, map_layer)
		hd_field.present(viewport.size, origin, actor_pool, clock, scale.x)
		$Display.scale = Vector2.ONE / scale.x


func _render_tiles(state, first_x: int, first_y: int, columns: int, rows: int, frame: int, fill_uncovered: bool) -> void:
	var category: int = world_view.navigation.category(state.place)
	var lousang := art.uses_lousang_art(state.place, category)
	var scenery := world_view.scenery_for(state.place, category)
	var opened: int = ChestMapRules.opened_mask(state, state.place)
	var phase := WorldVisualRules.water_phase(frame)
	var area := Rect2i(first_x, first_y, columns, rows)
	if hd_field != null and backdrop != null:
		# 保留画外仍能投影的物件。城镇殿顶的影子最远约两格，其余场景一格。
		area = area.grow(2 if category == 5 else 1)
	var region := scenery.visibility_region(state, category) if scenery != null and not fill_uncovered else 0
	var key: Array = [state.place, category, region, state.map_variants.hash(), opened, fill_uncovered,
			backdrop.revision if backdrop != null else 0,
			scenery.get_instance_id() if scenery != null else -1]
	var switched := not _map_key.is_empty() and int(_map_key[0]) != int(state.place)
	if switched and backdrop != null and database.terrain == backdrop:
		_switch_window(key, area)
	var changed := key != _map_key
	var shared := Rect2i() if changed else _map_area.intersection(area)
	var rebuild := not shared.has_area()
	var phase_changed := phase != _water_phase
	_water_phase = phase
	if rebuild:
		map_rebuilds += 1
		map_layer.clear()
		water_layer.clear()
		_bank_water.clear()
		shore_layer.clear()
		soil_layer.clear()
		_water_cells.clear()
		_blocks.clear()
		_resolved.clear()
	elif area != _map_area:
		for strip in _outside_strips(_map_area, shared):
			_erase_strip(strip)
		for strip in _outside_strips(_map_area.grow(1), shared.grow(1)):
			for y in range(strip.position.y, strip.end.y):
				for x in range(strip.position.x, strip.end.x):
					_resolved.erase(Vector2i(x, y))
	if phase_changed or rebuild or (switched and _water_material != null):
		water_rebuilds += 1
		if _water_material != null:
			_water_material.set_shader_parameter("frame_offset", phase / 8.0)
		else:
			for cell: Vector2i in _water_cells:
				var entry := _water_cells[cell]
				var layer := _bank_water if entry.z == UNDER_BANK else water_layer
				layer.set_cell(cell, entry.x, Vector2i(phase, entry.y))
	if not switched and not rebuild and area == _map_area:
		return
	_map_key = key
	_map_area = area
	var ridges: bool = map_tileset.has_source(RIDGE_MAP_SOURCE) and (
			(state.place == 0 and backdrop != null) or state.place in [32, 33, 40, 84, 88, 103])
	if backdrop != null:
		backdrop.show_area(state.place, area.grow(int(ridges)))
	for strip in _outside_strips(area, shared):
		_paint_strip(state, category, lousang, scenery, opened, strip, fill_uncovered, ridges)


## 缓存只在主地图上使用，转场快照不会挤掉地点。按完整的地图键验证
## 剧情变体、宝箱状态和编辑版本，返回点变化时沿用滚动逻辑补齐新露出的边缘。
func _switch_window(key: Array, area: Rect2i) -> void:
	var next: TileWindow = _windows.get(key[0])
	_windows.erase(key[0])
	var previous := TileWindow.new()
	previous.key = _map_key
	previous.area = _map_area
	previous.phase = _water_phase
	previous.blocks = _blocks
	previous.resolved = _resolved
	previous.water = _water_cells
	var layers: Array[TileMapLayer] = [map_layer, water_layer, _bank_water, shore_layer, soil_layer]
	for layer in layers:
		previous.layers.append(layer.tile_map_data)
	if _windows.size() >= MAX_WINDOWS:
		_windows.erase(_windows.keys().front())
	_windows[_map_key[0]] = previous

	if next == null or next.key != key or not next.area.intersects(area):
		_blocks = {}
		_resolved = {}
		_water_cells = {}
		return
	_map_key = next.key
	_map_area = next.area
	_water_phase = next.phase
	_blocks = next.blocks
	_resolved = next.resolved
	_water_cells = next.water
	for i in layers.size():
		layers[i].tile_map_data = next.layers[i]


## 左右两列包含四角，上下两行只取中段，斜向换格时每格也只处理一次。
static func _outside_strips(area: Rect2i, shared: Rect2i) -> Array[Rect2i]:
	if not shared.has_area():
		return [area]
	var strips: Array[Rect2i] = []
	if area.position.x < shared.position.x:
		strips.append(Rect2i(area.position.x, area.position.y, shared.position.x - area.position.x, area.size.y))
	if area.end.x > shared.end.x:
		strips.append(Rect2i(shared.end.x, area.position.y, area.end.x - shared.end.x, area.size.y))
	if area.position.y < shared.position.y:
		strips.append(Rect2i(shared.position.x, area.position.y, shared.size.x, shared.position.y - area.position.y))
	if area.end.y > shared.end.y:
		strips.append(Rect2i(shared.position.x, shared.end.y, shared.size.x, area.end.y - shared.end.y))
	return strips


func _erase_strip(area: Rect2i) -> void:
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var tile := Vector2i(x, y)
			_blocks.erase(tile)
			map_layer.erase_cell(tile)
			shore_layer.erase_cell(tile)
			soil_layer.erase_cell(Vector2i(x * 2, y))
			soil_layer.erase_cell(Vector2i(x * 2 + 1, y))
			for q in 4:
				var cell := tile * 2 + Vector2i(q & 1, q >> 1)
				if _water_cells.erase(cell):
					water_layer.erase_cell(cell)
					_bank_water.erase_cell(cell)


func _set_water(cell: Vector2i, source: int, row: int, under_bank := false) -> void:
	_water_cells[cell] = Vector3i(source, row, UNDER_BANK if under_bank else 0)
	var layer := _bank_water if under_bank else water_layer
	layer.set_cell(cell, source, Vector2i(0 if _water_material != null else _water_phase, row))


## y 是当前行的存储坐标。原始图块只查一次，再按编辑、补景和剧情的顺序处理。
func _resolve_tile(state, tile: Vector2i, y: int, category: int, scenery: MapSceneryRules, opened: int,
		fill_uncovered: bool, layout: PlaceTerrain) -> Vector2i:
	var place: int = state.place
	var flags = state.map_variants
	if fill_uncovered:
		return Vector2i(database.rom_block_at(tile.x, y, category, flags, place, opened), -1)
	if scenery == null:
		return Vector2i(database.block_at(tile.x, y, category, flags, place, opened), -1)
	if layout != null:
		var edited := layout.edited_block(tile)
		if edited >= 0:
			return Vector2i(RomDatabase.resolve_chest(edited, place, tile.x, y, opened), -1)
	var raw := database.rom_block_at(tile.x, y, category, flags)
	var result := scenery.try_get_block(place, category, tile.x, tile.y, flags, raw, state.x, state.y)
	if result[0]:
		return Vector2i(RomDatabase.resolve_chest(result[1], place, tile.x, y, opened), -1)
	return Vector2i(database.field_block(raw, tile.x, y, category, flags, place, opened),
			scenery.tent_soil_offset(place, raw))


func _paint_strip(state, category: int, lousang: bool, scenery: MapSceneryRules,
		opened: int, area: Rect2i, fill_uncovered: bool, ridges: bool) -> void:
	var terrain_map := database.terrain.layout_for(state.place) if is_instance_valid(database.terrain) else null
	var first_x := area.position.x
	var first_y := area.position.y
	var columns := area.size.x
	var rows := area.size.y
	# 四周多读一圈。相机滚动时，画面边缘的水格也能读到四周岸线。
	var water_borders: bool = category in [2, 5, 6] or state.place == 17
	var banks := water_borders and not art.prefer_true_color and shore_tileset.has_source(1)
	var world_edges := category == 0 and art.banks != null and shore_tileset.has_source(1)
	var reconnect := {}
	var terrain := WorldVisualRules.WORLD_PEAKS if category == 0 else MapSceneryRules.TOWN_PEAKS
	if state.place == 33:
		terrain = [MapSceneryRules.WORLD_FOREST]
	var world_covers := {}
	var pad := int(banks or ridges or world_edges)
	var stride := columns + 2
	var town_banks := banks and category == 5 and not lousang
	var island := Rect2i()
	# 独立视图和主视图从同一份地形判断宫苑占地。
	if town_banks and is_instance_valid(database.terrain):
		var layout := terrain_map
		if layout != null and not layout.pages.is_empty():
			var page: TerrainPage = layout.pages[0]
			island = WorldVisualRules.palace_island(page.baked, page.bounds.size.x)
			island.position += page.bounds.position
	var land_banks: bool = backdrop != null and (lousang or island.has_area() or state.place == 96 \
			or TimeRiftMap.is_pass(state.place))
	var ids := PackedByteArray()
	if pad > 0:
		ids.resize(stride * (rows + 2))
	for row in range(-pad, rows + pad):
		var continuous_y: int = first_y + row
		var encoded_y: int = ViewportRules.continuous_tile_y_to_encoded_tile_y(continuous_y)
		for column in range(-pad, columns + pad):
			var x: int = first_x + column
			var tile := Vector2i(x, continuous_y)
			if not _resolved.has(tile):
				_resolved[tile] = _resolve_tile(state, tile, encoded_y, category, scenery, opened, fill_uncovered, terrain_map)
			var resolved := _resolved[tile]
			var block := resolved.x
			# 城外墙脚的雪地属于原始地图，补山只改变绘制，不写回烘焙地块。
			if state.place == 103 and block == MapSceneryRules.TOWN_SNOW and scenery != null \
					and scenery.guangzong_hills(tile):
				block = MapSceneryRules.TOWN_MOUNTAIN
			var soil_offset := resolved.y
			var base := backdrop.block_at(tile) if backdrop != null else -1
			if pad > 0:
				var neighbor := block
				if town_banks and block == 0x2f:
					neighbor = WorldVisualRules.shore_neighbor(block, tile, island, state.place)
				ids[(row + 1) * stride + column + 1] = neighbor
				# 小场景按最终轮廓接合山脊和林带，大地图只重画剧情变化附近的山坡。
				if ridges and state.place != 0 and block in terrain:
					reconnect[tile] = true
				elif ridges and base != block and (base in terrain or block in terrain):
					for delta in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
						reconnect[tile + delta] = true
				if row < 0 or column < 0 or row >= rows or column >= columns:
					continue
			# 箱底只铺当地地面。合盖和开盖都走前景，镂空处不会透出上一个状态。
			if hd_field != null:
				_blocks[tile] = block
			if base != block or WorldVisualRules.is_chest(category, block):
				var map_source := LOUSANG_MAP_SOURCE if lousang else category
				if map_tileset.get_source_count() > map_source:
					map_layer.set_cell(tile, map_source, Vector2i(block & 15, block >> 4))
			# 水象限（掩码位 0..3 = TL/TR/BL/BR 8px 象限）。
			var bank := art.world_bank(category, block)
			if world_edges and (bank or (base != block and block in WorldVisualRules.WORLD_SNOW_TILES)):
				world_covers[(row + 1) * stride + column + 1] = bank
			var mask := 15 if bank else WorldVisualRules.water_mask(category, block)
			var under_bank := land_banks and mask == 0 and base == block
			if under_bank:
				mask = _bank_quarters.get(backdrop.atlas_coords(tile), 0)
			if mask != 0:
				var water_source := LOUSANG_WATER_SOURCE if lousang else 0
				if water_tileset.get_source_count() > water_source:
					for quadrant in 4:
						if (mask & (1 << quadrant)) == 0:
							continue
						var cell := Vector2i(x * 2 + (quadrant & 1), continuous_y * 2 + (quadrant >> 1))
						var water_id := 0x40 if under_bank else block
						_set_water(cell, water_source, art.water_row(category, water_id, quadrant, lousang), under_bank)
			if not banks and lousang and mask == 15 and art.lousang_shore != null:
				# 楼桑 8px 动画岸线（仅全水格，在水面上逐边叠放）。
				var edges: int = world_view.shore_edges(state, x, continuous_y, category, opened)
				if edges != 0 and shore_tileset.get_source_count() > 0:
					shore_layer.set_cell(Vector2i(x, continuous_y), 0, Vector2i(edges, 0))
			if soil_offset >= 0:
				var side: int = soil_offset / 8
				var pass_soil := MapSceneryRules.PASS_SOIL
				if soil_tileset.get_source_count() > 0:
					soil_layer.set_cell(Vector2i(x * 2 + side, continuous_y), 0,
							Vector2i((pass_soil & 15) * 2 + side, pass_soil >> 4))

	# 等四周地形取齐再选草岸或雪岸，避免动态水层把底图的雪边盖回绿色。
	for i: int in world_covers:
		var code := WorldVisualRules.world_snow_cover(ids, i, stride)
		if not code:
			code = world_covers[i]
		if code:
			var cell := Vector2i(first_x + i % stride - 1, first_y + i / stride - 1)
			shore_layer.set_cell(cell, 1, WorldVisualRules.shore_coords(code))

	# 剧情变化也会改变相邻格的山坡走向。使用最终地块（含屏外一圈）重接洞口和山脊。
	for tile: Vector2i in reconnect:
		var pos := tile - Vector2i(first_x, first_y)
		if pos.x < 0 or pos.y < 0 or pos.x >= columns or pos.y >= rows:
			continue
		var i := (pos.y + 1) * stride + pos.x + 1
		if ids[i] not in terrain:
			continue
		var links := int(ids[i - 1] in terrain) | (int(ids[i + 1] in terrain) << 1) \
				| (int(ids[i - stride] in terrain) << 2) | (int(ids[i + stride] in terrain) << 3)
		map_layer.set_cell(tile, RIDGE_MAP_SOURCE, WorldVisualRules.landscape_coords(state.place, ids[i], links))

	if banks:
		var banks_atlas := shore_tileset.get_source(1) as TileSetAtlasSource
		for row in rows:
			for column in columns:
				var i := (row + 1) * stride + column + 1
				if lousang and ids[i] in [MapSceneryRules.VILLAGE_EARTH, MapSceneryRules.VILLAGE_EARTH + 1]:
					# 楼桑村河岸在陆地格里。向外接河时让坡脚下方也能看到流动的水。
					var bank := WorldVisualRules.land_bank_at(state.place, ids, i, stride)
					if bank in [4, 8]:
						var bank_tile := Vector2i(first_x + column, first_y + row)
						map_layer.set_cell(bank_tile, RIDGE_MAP_SOURCE, Vector2i(bank, WorldVisualRules.VILLAGE_BANK_ROW))
						var row_offset := 0 if bank == 4 else 2
						for q in range(row_offset, row_offset + 2):
							var cell := bank_tile * 2 + Vector2i(q & 1, q >> 1)
							_set_water(cell, LOUSANG_WATER_SOURCE, art.water_row(category, 0x40, q, true), true)
				if WorldVisualRules.water_mask(category, ids[i]) != 15:
					continue
				var edges := WorldVisualRules.shore_mask(ids, i, stride, state.place if category in [5, 6] else -1)
				if edges == 0:
					continue
				var tile := Vector2i(first_x + column, first_y + row)
				var coords := WorldVisualRules.shore_coords(edges)
				if banks_atlas.has_tile(coords):
					shore_layer.set_cell(tile, 1, coords)
				var shade := WorldVisualRules.water_shadow_mask(edges)
				if state.place != PlaceMap.LOU_SANG_PLACE:
					if ids[i] != WorldVisualRules.CAVE_WATER:
						continue
					# 只把岩壁投影延入水中。普通岸线由着色器按轮廓计算，保持水纹相位。
					shade = (3 if ids[i - stride] in WorldVisualRules.CAVE_STONE else 0) \
							| (5 if ids[i - 1] in WorldVisualRules.CAVE_STONE else 0)
				for q in 4:
					if shade & (1 << q):
						var cell := tile * 2 + Vector2i(q & 1, q >> 1)
						_water_cells[cell].z = 1


func _render_actors(state, visual_x: float, visual_y: float, step_progress: float,
		canvas_width: int, draw_actors: bool,
		poses: Variant, ui_scale: float) -> void:
	var projection := hd_field.projection if hd_field != null and backdrop != null else null
	var upright := projection != null and projection.lens != HdProjection.FLAT
	var draws := _actor_draws
	if poses != null:
		# 结局的演员由导演表持有，不混入实时缓冲，以免下一帧改写剧情站位。
		draws = poses
	elif draw_actors:
		world_view.collect_actors(canvas_width, state, visual_x, visual_y, step_progress,
				draws, ui_scale, projection, true)
	else:
		draws.clear()
	# 相机已包含宽屏两侧的偏移量，演员使用世界坐标。
	var used := 0
	for i in draws.size():
		var draw: WorldActorDraw = draws[i]
		var sprite := _actor_sprite(used)
		used += 1
		sprite.field_material = hd_field.canvas.actor_material if upright and not draw.bed else null
		sprite.set_world_actor(art.characters.field_entry(draw.id), draw)
		# 16×16 的精灵以中心定位，人物不需要先减去再加回相机偏移。
		var pos := (draw.world_position * _detail).round() / _detail
		if projection != null:
			projection.pose(sprite, pos + Vector2(8, 8), camera.position, scale.x)
		else:
			sprite.position = pos + Vector2(8, 8)
			sprite.scale = Vector2.ONE
		sprite.z_index = i
		sprite.visible = true
	for i in range(used, actor_pool.size()):
		actor_pool[i].visible = false


func visible_actor_count() -> int:
	var count := 0
	for actor in actor_pool:
		if actor.visible and actor.current_texture() != null:
			count += 1
	return count


func terrain_cell_count() -> int:
	var count := 0
	for layer in [map_layer, water_layer, _bank_water, shore_layer, soil_layer]:
		count += layer.get_used_cells().size()
	return count


func has_terrain() -> bool:
	return (backdrop != null and backdrop.has_visible_pages()) or terrain_cell_count() > 0


func _actor_sprite(index: int) -> FieldActor:
	while actor_pool.size() <= index:
		var sprite := new_actor()
		sprite.name = "Leader" if index == 0 else "Actor%d" % index
		actors_root.add_child(sprite)
		actor_pool.append(sprite)
	return actor_pool[index]


# ─── TileSet 加载（assets/tilesets/*.tres，由 tools/bake_tilesets.gd 生成）────────
func _build_tilesets() -> void:
	map_tileset = map_layer.tile_set
	water_tileset = water_layer.tile_set
	soil_tileset = soil_layer.tile_set
	shore_tileset = shore_layer.tile_set
	if art.prefer_true_color:
		_apply_true_color_textures()
	map_layer.tile_set = map_tileset
	water_layer.tile_set = water_tileset
	_bank_water.tile_set = water_tileset
	soil_layer.tile_set = soil_tileset
	shore_layer.tile_set = shore_tileset


## --enhanced-colors 模式：TrueColor 图集替换烘焙 .tres 里的默认纹理。
## TileSet 是共享资源，复制后再换，避免污染缓存副本。
func _apply_true_color_textures() -> void:
	map_tileset = map_tileset.duplicate(true)
	water_tileset = water_tileset.duplicate(true)
	soil_tileset = soil_tileset.duplicate(true)
	var root := "res://assets/resources/Rom/TrueColor/"
	for category in 7:
		var path := root + "maps_" + str(category) + ".png"
		if ResourceLoader.exists(path) and map_tileset.get_source_count() > category:
			var source: TileSetAtlasSource = map_tileset.get_source(category)
			if source != null:
				source.texture = load(path)
	if art.water != null and water_tileset.has_source(0):
		var wsource: TileSetAtlasSource = water_tileset.get_source(0)
		if wsource != null:
			wsource.texture = art.water.source_texture
	var soil_path := root + "maps_4.png"
	if ResourceLoader.exists(soil_path) and soil_tileset.get_source_count() > 0:
		var ssource: TileSetAtlasSource = soil_tileset.get_source(0)
		if ssource != null:
			ssource.texture = load(soil_path)
