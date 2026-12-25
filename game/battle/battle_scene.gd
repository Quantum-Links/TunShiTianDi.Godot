class_name BattleScene
extends Node2D
## 两军按阵位绑定 BattleUnitView，战斗动画只更新本帧涉及的单位和特效。

const SPRITE_LAYERS := ["Actor", "Battle Effect", "Battle Weapon"]

@export var unit_scene: PackedScene

## 首次绘制全景时再创建战场视口，标题和行走期间不占用战场显存。
@export var canvas_scene: PackedScene
@export_group("F6 战斗预览")
@export_enum("平原", "丘陵", "树林", "水面", "山口", "城池", "山寨", "洞窟") var preview_terrain: int = BattleBackdrop.BackdropTerrain.PLAINS
@export var preview_message := ""

var active := false
var has_backdrop := false
# 阵位和读数固定在 UI 坐标上。战斗图像围绕各自的锚点缩放。
var art_factor := 1.0
var art_anchor := Vector2.ZERO
var used_sprites := 0
var _pool: Array[Sprite2D] = []
var _formations := [{}, {}]
var battlefield: HdBattlefield
var snowfall := 0.0
@onready var terrain_image: Sprite2D = $Terrain


func _ready() -> void:
	if get_tree().current_scene == self:
		_preview.call_deferred()
	else:
		hide()


func _preview() -> void:
	setup()
	set_native_active(true)
	var db: RomDatabase = RomDatabase.load_game()
	var allies = EncounterRules.build_party(db, 1, 2, [20261204])
	var enemies = EncounterRules.build_party(db, 1, 2, [987654321])
	var battle := BattleEngine.new(allies, enemies, 1337)
	battle.database = db
	var state := BattleViewState.new()
	state.phase = BattlePhase.FIRST_COMMAND if preview_message.is_empty() else BattlePhase.MESSAGE
	state.message = preview_message
	state.speaker_id = allies[0].id
	state.backdrop = preview_terrain
	var hud: UiScene = load("res://game/ui/ui_scene.tscn").instantiate()
	get_parent().add_child(hud)
	hud.begin(GameTransitions.window_canvas_width(), &"BattleHud", self)
	BattleView.new(db, RomArt.new(db)).draw(hud, battle, state)
	hud.finish()


func setup() -> void:
	for side in 2:
		for child in get_child(side).get_children():
			if child is BattleUnitView:
				child.position -= Vector2(child.get_meta("reference_position", Vector2.ZERO))
				_formations[side][child.get_index()] = child


func set_native_active(value: bool) -> void:
	active = value
	visible = value
	if not value and battlefield != null:
		battlefield.render_target_update_mode = SubViewport.UPDATE_DISABLED


func show_panorama(kind: int, panorama: Texture2D, width: int, pad: Vector2i, order: int) -> void:
	if battlefield == null:
		battlefield = canvas_scene.instantiate()
		add_child(battlefield)
		battlefield.attach_display(terrain_image)
	has_backdrop = true
	terrain_image.z_index = order
	terrain_image.position = Vector2(width * 0.5 - (width * 0.5 + pad.x) * art_factor, 0)
	if art_factor > 1.0:
		# 战斗镜头放大时保持上方树林/城墙地平线构图，同时把战场拉近。
		terrain_image.position.y = minf(0.0, -pad.y * art_factor - (art_factor - 1.0) * 14.0)
	elif GameDisplay.touch_enabled:
		terrain_image.position.y = 120.0 - (120.0 + pad.y) * art_factor
	terrain_image.scale = Vector2.ONE * (art_factor / StitchedMap.DETAIL)
	terrain_image.show()
	battlefield.show_ground(kind, panorama, Vector2i(width, GameDisplay.LOGICAL_HEIGHT) + pad * 2, snowfall)


func contact(center: Vector2, fallen := false) -> void:
	if has_backdrop and terrain_image != null and terrain_image.visible:
		battlefield.contact((center - terrain_image.position) / art_factor + Vector2(0, 7.5), fallen)


func begin(origin: Vector2, ratio: float, width: int) -> void:
	position = origin
	scale = Vector2.ONE * ratio
	art_factor = (GameDisplay.art_scale(ratio) / ratio) * GameplaySettings.battle_zoom_factor()
	art_anchor = Vector2(width * 0.5, 0.0)
	has_backdrop = false
	used_sprites = 0


func unit(side: int, slot: int) -> BattleUnitView:
	if not _formations[side].has(slot):
		var actor := unit_scene.instantiate() as BattleUnitView
		actor.name = "Officer%d" % (slot + 1)
		get_child(side).add_child(actor)
		_formations[side][slot] = actor
	return _formations[side][slot]


func art_position(point: Vector2) -> Vector2:
	return art_anchor + (point - art_anchor) * art_factor


func accepts(layer: String) -> bool:
	return layer == BattleBackdrop.DRAW_LAYER or SPRITE_LAYERS.has(layer)


func place_sprite(layer: String, texture: Texture2D, source: Rect2, point: Vector2i,
		mirror: bool, transpose: bool, tint: Color, order: int) -> void:
	if used_sprites == _pool.size():
		var item := Sprite2D.new()
		item.centered = false
		item.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		item.name = "Sprite%d" % (used_sprites + 1)
		$SpriteRoot.add_child(item)
		_pool.append(item)
	var node := _pool[used_sprites]
	used_sprites += 1
	# 池内同一节点下一帧可能改画地形或特效，必须同时恢复源区域和偏移。
	var outlined := (layer == "Actor" or layer == "Battle Weapon") and GameplaySettings.actor_outline()
	var sheet := TransposedTexture.variant(texture) if transpose else texture
	node.region_rect = Rect2(source.position.y, source.position.x, source.size.y, source.size.x) if transpose else source
	var bordered := ActorOutline.frame(sheet, Rect2i(node.region_rect)) if outlined else null
	node.region_enabled = bordered == null
	node.material = ActorOutline.SNAP if bordered != null else null
	node.texture = bordered if bordered != null else sheet
	node.scale = (source.size / node.region_rect.size if transpose else Vector2.ONE) * art_factor
	node.z_index = order
	if bordered != null:
		# 与站姿一样围绕角色中心取整，不再依赖每个节点传递的着色器参数。
		node.position = art_position(Vector2(point) + source.size * 0.5)
		node.offset = -node.texture.get_size() * 0.5
	elif layer == BattleBackdrop.DRAW_LAYER:
		# 所有分片共用一个变换，避免像素吸附分别取整后留下缝隙。
		has_backdrop = true
		node.position = art_anchor
		node.offset = Vector2(point) - art_anchor
	else:
		node.position = art_position(point)
		node.offset = Vector2.ZERO
	node.flip_h = mirror and not transpose
	node.flip_v = mirror and transpose
	node.modulate = tint
	node.show()


func finish() -> void:
	for team: Dictionary in _formations:
		for slot in team:
			var unit_view: BattleUnitView = team[slot]
			unit_view.finish_frame()
	if battlefield != null:
		if has_backdrop and terrain_image.visible:
			battlefield.finish_frame()
		else:
			terrain_image.hide()
			battlefield.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for i in range(used_sprites, _pool.size()):
		_pool[i].hide()
