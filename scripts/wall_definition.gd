class_name WallDefinition
extends RefCounted
## Central balance data for the three wall tiers. All gameplay constants live here.

const MAX_WORKERS_PER_10M: int = 5

const TIERS := [
	{
		"id": 1,
		"name": "دیوار سنگی معمولی",
		"height": 2.45,
		"thickness": 0.58,
		"layers": 5,
		"stone_per_meter": 2.0,
		"work_per_meter": 2.5,
		"max_hp": 650.0,
		"stone_color": "#b9aa94",
		"stone_dark": "#8c7e69",
		"walkable": true,
	},
	{
		"id": 2,
		"name": "دیوار سنگی مستحکم",
		"height": 3.1,
		"thickness": 0.86,
		"layers": 6,
		"stone_per_meter": 3.4,
		"work_per_meter": 3.4,
		"max_hp": 1100.0,
		"stone_color": "#a99a84",
		"stone_dark": "#756958",
		"walkable": true,
	},
	{
		"id": 3,
		"name": "دیوار دفاعی پیشرفته",
		"height": 3.75,
		"thickness": 1.15,
		"layers": 7,
		"stone_per_meter": 5.0,
		"work_per_meter": 4.5,
		"max_hp": 1800.0,
		"stone_color": "#9f917c",
		"stone_dark": "#6b6052",
		"walkable": true,
	},
]

const PHASES := [
	{"name": "آماده‌سازی زمین", "from": 0.0, "to": 0.05},
	{"name": "ساخت فونداسیون", "from": 0.05, "to": 0.20},
	{"name": "سنگ‌چینی لایه‌های اولیه", "from": 0.20, "to": 0.40},
	{"name": "ساخت بدنه اصلی", "from": 0.40, "to": 0.75},
	{"name": "تکمیل سطح فوقانی", "from": 0.75, "to": 0.90},
	{"name": "دندانه‌ها و جزئیات نهایی", "from": 0.90, "to": 1.0},
]


static func get_tier(index: int) -> Dictionary:
	return TIERS[clampi(index, 0, TIERS.size() - 1)]


static func tier_count() -> int:
	return TIERS.size()


static func max_workers(length: float) -> int:
	return maxi(1, ceili(length * 0.5))


static func required_work(length: float, tier_index: int) -> float:
	return maxf(1.0, length * float(get_tier(tier_index)["work_per_meter"]))


static func stone_cost(length: float, tier_index: int) -> int:
	return maxi(1, ceili(length * float(get_tier(tier_index)["stone_per_meter"])))


static func phase_index(progress: float) -> int:
	var p := clampf(progress, 0.0, 1.0)
	for i in PHASES.size():
		var ph: Dictionary = PHASES[i]
		if p < float(ph["to"]) or i == PHASES.size() - 1:
			return i
	return PHASES.size() - 1


static func phase_name(progress: float) -> String:
	return String(PHASES[phase_index(progress)]["name"])
