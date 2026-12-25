## D442 和 D44C 检查本帧新按下的按键，D456 检查持续按住的按键。
## 即使末页自动关闭，中途的 FD 分页仍按 D456 等待。
class_name DialogueWaitRules
extends RefCounted

enum DialogueWait {
	LEGACY,
	FRESH_FIELD_BUTTON,
	FRESH_AB,
	HELD_AB_WITH_DELAY,
	AUTOMATIC,
}

const FIELD_MASK := 0x80
const AB_MASK := 0x80
const CONFIRMATION_FRAMES := 10
const CONFIRMATION_EFFECT := 0x0A


## 只在同一段对白还有下一页时计时。翻页后重新计时，松开立即取消。
class PageHold:
	const INTERVAL := 0.35
	const BUTTON_A := 0x80
	var elapsed := 0.0

	func repeat_button(delta: float, held: int) -> int:
		if (held & BUTTON_A) == 0:
			elapsed = 0.0
			return 0
		elapsed += clampf(delta, 0.0, 0.25)
		if elapsed < INTERVAL:
			return 0
		elapsed = 0.0
		return BUTTON_A


static func accepts(wait: int, last_page: bool, held: int, fresh: int) -> bool:
	if wait == DialogueWait.LEGACY:
		return (held & AB_MASK) != 0
	if not last_page or wait == DialogueWait.HELD_AB_WITH_DELAY:
		return (held & AB_MASK) != 0
	if wait == DialogueWait.FRESH_FIELD_BUTTON:
		return (fresh & FIELD_MASK) != 0
	if wait == DialogueWait.FRESH_AB:
		return (fresh & AB_MASK) != 0
	return false


static func delays(wait: int, last_page: bool) -> bool:
	return wait != DialogueWait.LEGACY \
		and ((not last_page) or wait == DialogueWait.HELD_AB_WITH_DELAY)
