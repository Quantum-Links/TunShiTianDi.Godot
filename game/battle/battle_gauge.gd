class_name BattleGauge
extends RefCounted
## FC 二代战场兵力条。敌我共用我方出战队列的刻度，部将和装备详情仍按个人上限显示。

const STEPS := 64
const TROOPS_PER_STEP := [10, 40, 100, 200, 300, 400]
const TERRAIN_INK := 0x28
const TERRAIN_COLOR := Color8(255, 214, 72)
const ALLY_TIER_COLORS: Array[Color] = [
	Color8(242, 186, 68),   # 0: 暖金橘（取代刺眼荧光粉）
	Color8(72, 206, 178),   # 1: 翠玉青
	Color8(88, 172, 245),   # 2: 晴空蓝
	Color8(248, 148, 56),   # 3: 琥珀橙
	Color8(196, 138, 248),  # 4: 紫金
	Color8(255, 238, 168),  # 5: 耀白金
]
const ENEMY_TIER_COLORS: Array[Color] = [
	Color8(228, 66, 66),    # 0: 绯红（敌我一眼分明）
	Color8(232, 92, 68),    # 1: 朱红
	Color8(216, 56, 78),    # 2: 深绯
	Color8(240, 112, 72),   # 3: 炽橙红
	Color8(204, 62, 104),   # 4: 绛红
	Color8(255, 84, 84),    # 5: 烈焰红
]


## $A0B6 扫描出战槽的兵力上限。战损和阵亡不会让其他人的兵力条突然变长。
static func army_peak(allies: Array) -> int:
	var peak := 0
	for unit in allies:
		peak = maxi(peak, unit.max_soldiers)
	return peak


static func tier(peak: int) -> int:
	if peak < 500:
		return 0
	if peak <= 2000:
		return 1
	if peak <= 5000:
		return 2
	if peak <= 10000:
		return 3
	if peak <= 15000:
		return 4
	return 5


## $E3AE 向上取整。超过二代最后一档的 25,600 兵时，以出战最高上限铺满 64 格。
static func fill(soldiers: int, scale_tier: int, peak: int = 0) -> int:
	var capacity := maxi(STEPS * TROOPS_PER_STEP[scale_tier], peak)
	@warning_ignore("integer_division")
	return mini(STEPS, (maxi(0, soldiers) * STEPS + capacity - 1) / capacity)


## $9493 只给擅长当前战场的武将换黄色。山口、城池和临水判定都不代替战场类型。
static func ink_index(officer_id: int, terrain: int, enemy: bool, scale_tier: int) -> int:
	if BattleRules.has_terrain_advantage(officer_id, terrain):
		return TERRAIN_INK
	return (0x21 if enemy else 0x25) + scale_tier


static func display_color(officer_id: int, terrain: int, enemy: bool, scale_tier: int) -> Color:
	if BattleRules.has_terrain_advantage(officer_id, terrain):
		return TERRAIN_COLOR
	var palette := ENEMY_TIER_COLORS if enemy else ALLY_TIER_COLORS
	return palette[clampi(scale_tier, 0, palette.size() - 1)]
