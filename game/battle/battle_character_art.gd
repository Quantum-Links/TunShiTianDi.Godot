class_name BattleCharacterArt
extends RefCounted
## 从角色目录按需加载行军帧和头像。相同资源路径共享 Godot 纹理。

const RESOURCE_FOLDER := "res://assets/resources/SanguowaiArt/"
const SOURCE_SHA256 := "8c2d24803049a9a834a81050137cab17734eec6943e3a3a3ab41946796768c94"
const CHARACTER_COUNT := 240
const CAO_CAO := 0x70
const ZUO_CI_PORTRAIT := "Portraits/portrait_second_57b4e15b062f"
# 默认目录中这五位选用一代。单选二代时恢复原来的二代配色。
const SECOND_PORTRAITS := {
	38: "Portraits/portrait_second_f7458b8f09f5",
	87: "Portraits/portrait_second_0cbad0cefeef",
	102: "Portraits/portrait_second_169a53749349",
	136: "Portraits/portrait_second_0386fb930922",
	204: "Portraits/portrait_second_cc3d07c40dc4",
}
# 平民与通用 NPC 复古像素头像（CRT 版统一对话头像布局）
const NPC_PORTRAITS := {
	0x01: "Portraits/Npc/npc_guard_grey",
	0x02: "Portraits/Npc/npc_guard_grey",
	0x03: "Portraits/Npc/npc_guard_grey",
	0x04: "Portraits/Npc/npc_guard_red",
	0x05: "Portraits/Npc/npc_guard_grey",
	0x55: "Portraits/portrait_second_e3b6b53cf536",
	0x56: "Portraits/portrait_second_e3b6b53cf536",
	0xB3: "Portraits/Npc/npc_farmer",
	0xB4: "Portraits/Npc/npc_guard_grey",
	0xD9: "Portraits/Npc/npc_merchant",
	0xDA: "Portraits/Npc/npc_shopkeeper",
	0xDB: "Portraits/Npc/npc_elder",
	0xDC: "Portraits/Npc/npc_official",
	0xDD: "Portraits/Npc/npc_official",
	0xDE: "Portraits/Npc/npc_elder",
	0xDF: "Portraits/Npc/npc_farmer",
	0xE0: "Portraits/Npc/npc_grandma",
	0xE1: "Portraits/Npc/npc_girl",
	0xE2: "Portraits/Npc/npc_guard_red",
	0xE3: "Portraits/Npc/npc_boy",
	0xE4: "Portraits/Npc/npc_boy",
	0xE5: "Portraits/Npc/npc_woman",
	0xE6: "Portraits/Npc/npc_woman",
	0xE7: "Portraits/Npc/npc_mother",
	0xE8: "Portraits/Npc/npc_mother",
	0xE9: "Portraits/Npc/npc_taoqian",
	0xEA: "Portraits/Npc/npc_emperor",
	0xEB: "Portraits/Npc/npc_horse",
	0xEC: "Portraits/Npc/npc_tiger",
	0xED: "Portraits/Npc/npc_elder",
	0xEE: "Portraits/Npc/npc_guard_red",
	0xEF: "Portraits/Npc/npc_guard_grey",
}

class Entry:
	var id: int = 0
	var walking: String = ""
	var field_walking: String = ""
	var portrait: String = ""
	var full_size_portrait: String = ""
	var mobile_battle_colors = null
	var walking_source_id: int = -1

	static func from_dict(d: Dictionary) -> Entry:
		var v := Entry.new()
		v.id = int(d.get("id", 0))
		v.walking = str(d.get("walking", ""))
		v.field_walking = str(d.get("fieldWalking", ""))
		v.portrait = str(d.get("portrait", ""))
		v.full_size_portrait = str(d.get("fullSizePortrait", ""))
		var colors: Variant = d.get("mobileBattleColors", null)
		if colors is Array:
			var arr: Array[int] = []
			for c in colors:
				arr.append(int(c))
			v.mobile_battle_colors = arr
		return v

class Catalog:
	var schema_version: int = 0
	var source_sha256: String = ""
	var entries = null

	static func from_dict(d: Dictionary) -> Catalog:
		var v := Catalog.new()
		v.schema_version = int(d.get("schemaVersion", 0))
		v.source_sha256 = str(d.get("sourceSha256", ""))
		var raw: Variant = d.get("entries", null)
		if raw is Array:
			var arr: Array[Entry] = []
			for e in raw:
				arr.append(Entry.from_dict(e) if e is Dictionary else null)
			v.entries = arr
		return v

static var shared_catalog = null
static var png_cache: Dictionary = {}

static func read_catalog():
	if shared_catalog != null:
		return shared_catalog
	var text := FileAccess.get_file_as_string(RESOURCE_FOLDER + "characters.json")
	var parsed: Variant = JSON.parse_string(text)
	var catalog = Catalog.from_dict(parsed) if parsed is Dictionary else null
	if catalog == null or catalog.schema_version != 1 or catalog.source_sha256 != SOURCE_SHA256 or \
		catalog.entries == null or catalog.entries.size() != CHARACTER_COUNT:
		push_error("Invalid Sanguowai character art manifest.")
		return null
	for id in CHARACTER_COUNT:
		var entry = catalog.entries[id]
		if entry == null or entry.id != id or entry.walking == "":
			push_error("Missing Sanguowai walking art for " + "%02X" % id)
			return null
		var npc: bool = entry.walking.begins_with("walk_n")
		var prefix: int = 6 if npc else 5
		var suffix: String = entry.walking.substr(prefix)
		if not entry.walking.begins_with("walk_") or entry.walking.length() != prefix + 2 or \
			not suffix.is_valid_hex_number(false) or suffix.hex_to_int() > 255:
			push_error("Invalid walking resource: " + entry.walking)
			return null
		# NPC sheets have their own ID space. Officer FF is an actual battle body.
		entry.walking_source_id = -1 if npc else suffix.hex_to_int()
	shared_catalog = catalog
	return catalog

static func battle_source_id(id: int) -> int:
	var catalog = read_catalog()
	if catalog == null:
		return -1
	return catalog.entries[clampi(id, 0, CHARACTER_COUNT - 1)].walking_source_id

var database: RomDatabase
var entries = null
var _host := Entry.from_dict({"id": TimeRift.LIN_KE_SI, "walking": "walk_lin_ke_si",
		"portrait": "Portraits/portrait_lin_ke_si"})
var cache: Dictionary = {}
var _mirrored_pairs: Dictionary = {}
var _fallen_frames: Dictionary[PixelImage, PixelImage] = {}

var walking: Array[PixelImage] = []
var field_walking: Array[PixelImage] = []
var portraits: Array[PixelImage] = []
var full_size_portraits: Array[PixelImage] = []
var _first_atlas: Image
var _first_portraits := {}
var battle_colors = []

func _init(database: RomDatabase) -> void:
	self.database = database
	var catalog = read_catalog()
	if catalog == null:
		return
	entries = catalog.entries
	walking.resize(CHARACTER_COUNT)
	field_walking.resize(CHARACTER_COUNT)
	portraits.resize(CHARACTER_COUNT)
	full_size_portraits.resize(CHARACTER_COUNT)
	battle_colors.resize(CHARACTER_COUNT)
	for id in entries.size():
		var colors = entries[id].mobile_battle_colors
		if colors != null and colors.size() == 3:
			var arr: Array[Color] = []
			for color in colors:
				arr.append(Color8((color >> 16) & 0xFF, (color >> 8) & 0xFF, color & 0xFF, 255))
			battle_colors[id] = arr

func walk(id: int) -> PixelImage:
	id = clampi(id, 0, CHARACTER_COUNT - 1)
	if walking[id] == null:
		walking[id] = ActorColors.variant(id, false)
		if walking[id] == null:
			walking[id] = load_data(entries[id].walking, 96, 16)
	return walking[id]

func field_entry(id: int) -> Entry:
	return _host if id == TimeRift.LIN_KE_SI else entries[clampi(id, 0, CHARACTER_COUNT - 1)]


func field_walk(id: int) -> PixelImage:
	if id == TimeRift.LIN_KE_SI:
		return load_data(_host.walking, 96, 16)
	id = clampi(id, 0, CHARACTER_COUNT - 1)
	if entries[id].field_walking == "":
		return walk(id)
	if field_walking[id] == null:
		field_walking[id] = ActorColors.variant(id, true)
		if field_walking[id] == null:
			field_walking[id] = load_data(entries[id].field_walking, 96, 16)
	return field_walking[id]

## 正面或背面两步完全一样的图集用水平镜像交替，忽略透明像素中的颜色。
func frame_pair_duplicated(sheet: PixelImage, frame: int) -> bool:
	if sheet == null or frame % 2 != 1 or sheet.height < 16 or sheet.width < (frame + 1) * 16:
		return false
	var key := [sheet, frame]
	if _mirrored_pairs.has(key):
		return _mirrored_pairs[key]
	var pixels := sheet.pixels
	for y in 16:
		var start := y * sheet.width + (frame - 1) * 16
		for x in 16:
			var a := pixels[start + x]
			var b := pixels[start + 16 + x]
			if (a.a8 != 0 or b.a8 != 0) and not a.is_equal_approx(b):
				_mirrored_pairs[key] = false
				return false
	_mirrored_pairs[key] = true
	return true


## 没有专用倒地动作时，把正面帧顺时针旋转并贴齐脚下基线。
func fallen_frame(walking_sheet: PixelImage) -> PixelImage:
	if _fallen_frames.has(walking_sheet):
		return _fallen_frames[walking_sheet]
	var pixels := walking_sheet.pixels
	var last_column := 0
	for y in 16:
		for x in 16:
			if pixels[y * walking_sheet.width + x].a8 != 0:
				last_column = maxi(last_column, x)
	var rotated := PixelImage.transparent_pixels(16 * 16)
	for y in 16:
		for x in range(last_column + 1):
			rotated[(15 - last_column + x) * 16 + 15 - y] = pixels[y * walking_sheet.width + x]
	var result := PixelImage.from_sprite_pixels(16, 16, rotated)
	_fallen_frames[walking_sheet] = result
	return result


func get_battle_colors(id: int) -> Variant:  # Array[Color] 或 null
	if id < 0 or id >= CHARACTER_COUNT:
		return null
	return battle_colors[id]

func _alternate_portrait(id: int, large: bool) -> PixelImage:
	match GameplaySettings.portrait_style():
		GameplaySettings.PortraitStyle.FIRST:
			# 一代图集中的曹操误用了关兴的脸，大小头像都沿用目录中的二代图。
			if id == CAO_CAO:
				return null
			if not _first_portraits.has(id):
				if _first_atlas == null:
					_first_atlas = preload("res://assets/resources/SanguowaiArt/Portraits/fc1_atlas.png").get_image()
				var cell := Vector2i(id % 16, id >> 4) * 48
				var image := _first_atlas.get_region(Rect2i(cell, Vector2i(48, 48)))
				image.convert(Image.FORMAT_RGBA8)
				var pixels := build_pixels_parallel(image.get_data(), 48, 48)
				_first_portraits[id] = PixelImage.from_pixels(48, 48, pixels, null, ImageTexture.create_from_image(image))
			return _first_portraits[id]
		GameplaySettings.PortraitStyle.SECOND:
			if SECOND_PORTRAITS.has(id):
				var path: String = SECOND_PORTRAITS[id]
				return load_data(path + "_native", 96, 96) if large else load_data(path, 48, 48)
	return null


func portrait(id: int) -> PixelImage:
	if id == ZuoCiTrial.SPEAKER_ID:
		return load_data(ZUO_CI_PORTRAIT, 48, 48)
	if id == TimeRift.LIN_KE_SI:
		return load_data(_host.portrait, 48, 48)
	if id < 0 or id >= CHARACTER_COUNT:
		return null
	if NPC_PORTRAITS.has(id):
		if portraits[id] == null:
			portraits[id] = load_data(NPC_PORTRAITS[id], 48, 48)
		return portraits[id]
	var character = database.character(id)
	if character == null or not character.has_portrait:
		return null
	var alt := _alternate_portrait(id, false)
	if alt != null:
		return alt
	if portraits[id] == null:
		portraits[id] = load_data(entries[id].portrait, 48, 48)
	return portraits[id]

func full_size_portrait(id: int) -> PixelImage:
	if id == ZuoCiTrial.SPEAKER_ID:
		return load_data(ZUO_CI_PORTRAIT + "_native", 96, 96)
	if id == TimeRift.LIN_KE_SI:
		return portrait(id)
	if id < 0 or id >= CHARACTER_COUNT:
		return null
	if NPC_PORTRAITS.has(id):
		if full_size_portraits[id] == null:
			full_size_portraits[id] = load_data(NPC_PORTRAITS[id] + "_native", 96, 96)
		return full_size_portraits[id]
	var character = database.character(id)
	if character == null or not character.has_portrait:
		return null
	var alt := _alternate_portrait(id, true)
	if alt != null:
		return alt
	if full_size_portraits[id] == null:
		full_size_portraits[id] = portrait(id) if entries[id].full_size_portrait == "" \
			else load_data(entries[id].full_size_portrait, 96, 96)
	return full_size_portraits[id]

func load_data(resource: String, width: int, height: int) -> PixelImage:
	if resource == "":
		push_error("A Sanguowai character art entry is empty.")
		return null
	var image: PixelImage = cache.get(resource)
	if image == null:
		image = BattleCharacterArt.load_png(RESOURCE_FOLDER + resource + ".png")
		if image == null:
			push_error("Unreadable Sanguowai character texture: " + resource)
			return null
		cache[resource] = image
	if image.width != width or image.height != height:
		push_error("Wrong Sanguowai character texture dimensions: " + resource)
		return null
	return image

## 场景、目录和旧版像素采样共用 Godot 导入的同一张纹理。
static func load_png(path: String) -> PixelImage:
	if png_cache.has(path):
		return png_cache[path]
	var texture := ResourceLoader.load(path) as Texture2D if ResourceLoader.exists(path) else null
	var img := texture.get_image() if texture != null else null
	if img == null:
		img = Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
			return null
		texture = ImageTexture.create_from_image(img)
	if img.is_compressed() and img.decompress() != OK:
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var pixels: Array = build_pixels_parallel(data, w, h)
	var image := PixelImage.from_pixels(w, h, pixels, null, texture)
	png_cache[path] = image
	return image

## 是秒级 hitch（开场首帧实测 maxft 1527ms）。分块投 WorkerThreadPool：
## 线程间零共享可变状态——data 按块 slice（native 拷贝，无 packed 数组跨线程
## 引用计数竞态）、每块独享输出 Array；main 只 native append_array 合并。
static func build_pixels_parallel(data: PackedByteArray, w: int, h: int) -> Array:
	var count: int = w * h
	var pixels: Array = []
	pixels.resize(count)
	var chunk_size: int = 131072
	if count <= 65536:
		var at := 0
		for i in count:
			pixels[i] = Color8(data[at], data[at + 1], data[at + 2], data[at + 3])
			at += 4
		return pixels
	var chunks: Array = []
	var tasks: Array[int] = []
	var start := 0
	while start < count:
		var to: int = mini(start + chunk_size, count)
		var out: Array = []
		out.resize(to - start)
		chunks.append(out)
		tasks.append(WorkerThreadPool.add_task(
			Callable(BattleCharacterArt, "_convert_chunk").bind(data.slice(start * 4, to * 4), out),
			false, "png-pixels"))
		start = to
	for t in tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	pixels.clear()
	for c in chunks:
		pixels.append_array(c)
	return pixels

static func _convert_chunk(data: PackedByteArray, out: Array) -> void:
	var at := 0
	for i in out.size():
		out[i] = Color8(data[at], data[at + 1], data[at + 2], data[at + 3])
		at += 4
