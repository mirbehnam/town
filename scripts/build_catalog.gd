class_name BuildCatalog
extends RefCounted
## Pure data for the bottom build menu. No UI and no gameplay state lives here.

const CATEGORIES := [
	{"id": "walls", "title": "دیوار", "icon": "wall", "hint": "سه سطح دیوار و مدیریت پروژه‌ها"},
	{"id": "food", "title": "غذا", "icon": "food", "hint": "سردخانه و ذخیره‌ی گوشت"},
	{"id": "mines", "title": "معدن و انبار", "icon": "mine", "hint": "معدن آهن، معدن سنگ و انبار"},
	{"id": "base", "title": "پایگاه", "icon": "base", "hint": "ساخت و مدیریت پایگاه"},
]

const ITEMS := [
	{
		"id": "wall_t1",
		"category": "walls",
		"title": "دیوار سنگی معمولی",
		"description": "دیوار سریع و اقتصادی برای دفاع اولیه.",
		"icon": "wall1",
	},
	{
		"id": "wall_t2",
		"category": "walls",
		"title": "دیوار سنگی مستحکم",
		"description": "بدنه‌ی ضخیم‌تر با مقاومت و ارتفاع بیشتر.",
		"icon": "wall2",
	},
	{
		"id": "wall_t3",
		"category": "walls",
		"title": "دیوار دفاعی پیشرفته",
		"description": "سنگین‌ترین دیوار؛ مناسب خط مقدم و برجک.",
		"icon": "wall3",
	},
	{
		"id": "wall_manage",
		"category": "walls",
		"title": "مدیریت دیوارها",
		"description": "پروژه‌ها، کارگران، پیشرفت و توقف ساخت.",
		"icon": "wall_manage",
	},
	{
		"id": "cold_storage",
		"category": "food",
		"title": "سردخانه",
		"description": "گوشت شکار را نگه می‌دارد؛ شکار بدون آن ممکن نیست.",
		"icon": "cold",
	},
	{
		"id": "iron_mine",
		"category": "mines",
		"title": "معدن آهن",
		"description": "استخراج آهن برای دیوار، معدن سنگ و فروش.",
		"icon": "iron_mine",
	},
	{
		"id": "stone_mine",
		"category": "mines",
		"title": "معدن سنگ",
		"description": "کارگاه تراش سنگ برای دیوارها و ساخت‌وساز.",
		"icon": "stone_mine",
	},
	{
		"id": "warehouse",
		"category": "mines",
		"title": "انبار",
		"description": "کف موزاییکی جدید برای افزایش ظرفیت ذخیره.",
		"icon": "warehouse",
	},
	{
		"id": "base",
		"category": "base",
		"title": "پایگاه دوطبقه",
		"description": "خانه، حیاط، پشت‌بام و محل زندگی چهار کارگر.",
		"icon": "base",
	},
	{
		"id": "laptop_base",
		"category": "base",
		"title": "دفتر و فروشگاه",
		"description": "لپ‌تاپ مدیریت پایگاه، فروشگاه و منابع.",
		"icon": "laptop",
	},
]


static func categories() -> Array:
	return CATEGORIES


static func items() -> Array:
	return ITEMS


static func items_in(category_id: String) -> Array:
	var out: Array = []
	for item in ITEMS:
		if String(item["category"]) == category_id:
			out.append(item)
	return out


static func get_item(item_id: String) -> Dictionary:
	for item in ITEMS:
		if String(item["id"]) == item_id:
			return item
	return {}
