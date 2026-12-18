extends Control
## Full-screen in-game laptop with a small fake website and a resource shop.

signal closed

const SITE_BG := Color(0.956, 0.933, 0.885)
const CARD_BG := Color(1.0, 0.988, 0.952)
const INK := Color(0.11, 0.15, 0.13)
const MUTED := Color(0.39, 0.43, 0.40)
const ACCENT := Color(0.10, 0.43, 0.31)
const ACCENT_DARK := Color(0.06, 0.29, 0.21)
const ORANGE := Color(0.82, 0.42, 0.16)
const LINE := Color(0.84, 0.80, 0.71)
const CHROME_BG := Color(0.10, 0.11, 0.14)
const CHROME_LINE := Color(0.20, 0.22, 0.27)
const BROWSER_BG := Color(0.055, 0.065, 0.085)
const BROWSER_LINE := Color(0.20, 0.23, 0.29)

var _main
var _hud

var _browser: PanelContainer
var _home_page: Control
var _shop_page: Control
var _sell_panel: Control
var _buy_panel: Control
var _sell_tab: Button
var _buy_tab: Button
var _header_money_label: Label
var _home_money_label: Label
var _shop_money_label: Label
var _base_page: Control
var _base_wood_label: Label
var _base_money_label: Label
var _base_state_label: Label
var _base_build_btn: Button
var _base_open: bool = false
var _status_label: Label
var _shop_open: bool = false
var _sell_rows: Array[Dictionary] = []
var _buy_rows: Array[Dictionary] = []
var _sell_qty: Array[int] = [1, 1, 1]
var _buy_qty: Array[int] = [1, 1, 1]


func setup(main_ref: Node, hud_ref: CanvasLayer) -> void:
	_main = main_ref
	_hud = hud_ref
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	refresh()


func open() -> void:
	visible = true
	_show_home()
	refresh()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_silent() -> void:
	visible = false


func close() -> void:
	close_silent()
	closed.emit()


func is_shop_open() -> bool:
	return _shop_open


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		if _shop_open:
			_show_home()
		else:
			close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.015, 0.02, 0.025, 0.9)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	_browser = _panel(BROWSER_BG, BROWSER_LINE, 18, 0, 1, 20)
	_browser.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_browser.offset_left = 42.0
	_browser.offset_right = -42.0
	_browser.offset_top = 26.0
	_browser.offset_bottom = -26.0
	_browser.clip_contents = true
	add_child(_browser)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_browser.add_child(column)

	column.add_child(_build_browser_chrome())

	var site := _panel(SITE_BG, SITE_BG, 0, 0, 0)
	site.size_flags_vertical = Control.SIZE_EXPAND_FILL
	site.mouse_filter = Control.MOUSE_FILTER_STOP
	column.add_child(site)

	var site_column := VBoxContainer.new()
	site_column.add_theme_constant_override("separation", 0)
	site_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	site.add_child(site_column)
	site_column.add_child(_build_site_header())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	site_column.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 34)
	margin.add_theme_constant_override("margin_right", 34)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 30)
	scroll.add_child(margin)

	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages.add_theme_constant_override("separation", 0)
	margin.add_child(pages)
	_home_page = _build_home_page()
	_shop_page = _build_shop_page()
	_base_page = _build_base_page()
	pages.add_child(_home_page)
	pages.add_child(_shop_page)
	pages.add_child(_base_page)


func _build_browser_chrome() -> Control:
	var chrome := _panel(CHROME_BG, CHROME_LINE, 0, 0, 0)
	chrome.custom_minimum_size = Vector2(0.0, 54.0)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	chrome.add_child(margin)

	var bar := HBoxContainer.new()
	bar.layout_direction = Control.LAYOUT_DIRECTION_LTR
	bar.add_theme_constant_override("separation", 10)
	margin.add_child(bar)

	var dots := HBoxContainer.new()
	dots.add_theme_constant_override("separation", 6)
	dots.alignment = BoxContainer.ALIGNMENT_CENTER
	dots.add_child(_dot(Color(0.95, 0.32, 0.28)))
	dots.add_child(_dot(Color(0.96, 0.72, 0.25)))
	dots.add_child(_dot(Color(0.32, 0.78, 0.38)))
	bar.add_child(dots)

	var tab := _panel(Color(0.18, 0.20, 0.24), Color(0.18, 0.20, 0.24), 8, 10, 0)
	tab.custom_minimum_size = Vector2(210.0, 34.0)
	var tab_label := _label("فروشگاه قرارگاه  ×", 13, Color(0.9, 0.92, 0.96))
	tab_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tab_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tab.add_child(tab_label)
	bar.add_child(tab)

	var address := _panel(Color(0.06, 0.07, 0.09), Color(0.16, 0.18, 0.22), 8, 10, 1)
	address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	address.custom_minimum_size = Vector2(0.0, 34.0)
	var address_row := HBoxContainer.new()
	address_row.layout_direction = Control.LAYOUT_DIRECTION_LTR
	address_row.add_theme_constant_override("separation", 8)
	address.add_child(address_row)
	address_row.add_child(_label("🔒", 13, Color(0.52, 0.78, 0.63)))
	var url := _label("https://zpu4-shop.ir", 13, Color(0.72, 0.76, 0.82))
	url.text_direction = Control.TEXT_DIRECTION_LTR
	url.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	address_row.add_child(url)
	bar.add_child(address)

	var close_btn := _button("×", Color(0.25, 0.27, 0.32), Color(0.95, 0.95, 0.95), 20, 32)
	close_btn.custom_minimum_size = Vector2(34.0, 32.0)
	close_btn.pressed.connect(_request_close)
	bar.add_child(close_btn)
	return chrome


func _build_site_header() -> Control:
	var header := _panel(ACCENT, Color(0.05, 0.24, 0.17), 0, 0, 0)
	header.custom_minimum_size = Vector2(0.0, 74.0)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	header.add_child(margin)

	var row := HBoxContainer.new()
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 24)
	margin.add_child(row)

	var brand := VBoxContainer.new()
	brand.add_theme_constant_override("separation", 0)
	brand.custom_minimum_size = Vector2(190.0, 0.0)
	var brand_title := _label("ZPU-4 MARKET", 20, Color(1.0, 0.94, 0.78), true)
	brand_title.text_direction = Control.TEXT_DIRECTION_LTR
	brand.add_child(brand_title)
	brand.add_child(_label("بازار منابع قرارگاه", 12, Color(0.82, 0.93, 0.84)))
	row.add_child(brand)

	var nav := HBoxContainer.new()
	nav.layout_direction = Control.LAYOUT_DIRECTION_RTL
	nav.add_theme_constant_override("separation", 6)
	nav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(nav)

	var home_btn := _nav_button("خانه", _show_home)
	nav.add_child(home_btn)
	var shop_btn := _nav_button("فروشگاه", _open_shop)
	nav.add_child(shop_btn)
	nav.add_child(_nav_button("بیس", _open_base_page))
	nav.add_child(_nav_button("راهنما", _show_help))

	_header_money_label = _label("کیف پول: ۰ تومان", 14, Color(1.0, 0.9, 0.62), true)
	_header_money_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_header_money_label.custom_minimum_size = Vector2(220.0, 0.0)
	row.add_child(_header_money_label)
	return header


func _build_home_page() -> Control:
	var page := VBoxContainer.new()
	page.name = "HomePage"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.layout_direction = Control.LAYOUT_DIRECTION_RTL
	page.add_theme_constant_override("separation", 20)

	var hero := _panel(ACCENT_DARK, Color(0.04, 0.22, 0.16), 18, 32, 1, 12)
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(hero)

	var hero_box := VBoxContainer.new()
	hero_box.add_theme_constant_override("separation", 8)
	hero.add_child(hero_box)
	hero_box.add_child(_label("پورتال اقتصادی قرارگاه", 13, Color(0.72, 0.91, 0.78), true))
	hero_box.add_child(_label("بازار منابع و انبار", 34, Color(1.0, 0.95, 0.81), true))

	var hero_desc := _label("چوب و آهن انبار را به تومان تبدیل کنید، منابع مورد نیاز کوله پشتی را بخرید و موجودی خود را مدیریت کنید.", 15, Color(0.82, 0.9, 0.84))
	hero_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hero_box.add_child(hero_desc)

	var hero_row := HBoxContainer.new()
	hero_row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	hero_row.add_theme_constant_override("separation", 16)
	hero_box.add_child(hero_row)
	var enter_btn := _button("ورود به فروشگاه", Color(1.0, 0.77, 0.38), Color(0.12, 0.09, 0.04), 16, 42)
	enter_btn.pressed.connect(_open_shop)
	hero_row.add_child(enter_btn)
	var wallet := _label("موجودی کیف پول: ۰ تومان", 14, Color(0.9, 0.93, 0.85))
	wallet.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_home_money_label = wallet
	hero_row.add_child(wallet)

	var cards := HBoxContainer.new()
	cards.layout_direction = Control.LAYOUT_DIRECTION_RTL
	cards.add_theme_constant_override("separation", 16)
	page.add_child(cards)

	var shop_card := _make_home_card("🛒", "فروشگاه", "خرید و فروش چوب و آهن، مشاهده‌ی موجودی انبار و کیف پول.", true)
	shop_card.gui_input.connect(_on_shop_card_input)
	cards.add_child(shop_card)

	var news_card := _make_home_card("📰", "اخبار قرارگاه", "گزارش‌های پشتیبانی و اطلاعیه‌های اقتصادی قرارگاه.", false)
	cards.add_child(news_card)

	var help_card := _make_home_card("❓", "پشتیبانی", "راهنمای خرید، فروش و انتقال منابع بین انبار و کوله پشتی.", false)
	cards.add_child(help_card)

	var base_banner := _panel(ACCENT_DARK, Color(0.04, 0.23, 0.16), 16, 20, 1, 8)
	base_banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(base_banner)
	var banner_row := HBoxContainer.new()
	banner_row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	banner_row.add_theme_constant_override("separation", 18)
	base_banner.add_child(banner_row)
	var banner_icon := _label("🏠", 38, Color(1.0, 0.9, 0.66))
	banner_row.add_child(banner_icon)
	var banner_info := VBoxContainer.new()
	banner_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner_info.add_theme_constant_override("separation", 3)
	banner_row.add_child(banner_info)
	banner_info.add_child(_label("پایگاه دوطبقه‌ی قرارگاه", 21, Color(1.0, 0.95, 0.82), true))
	banner_info.add_child(_label("خانه‌ی دوطبقه با درب باز، داخل قابل ورود، پله به طبقه دوم و راه‌پله‌ی پشت‌بام؛ آتش و چهار هم‌صحبت در حیاط.", 13, Color(0.83, 0.92, 0.84)))
	banner_info.add_child(_label("هزینه: ۱۰۰ چوب + ۲٬۰۰۰٬۰۰۰ تومان", 13, Color(1.0, 0.82, 0.48), true))
	var banner_btn := _button("ساخت بیس", Color(0.96, 0.68, 0.3), Color(0.13, 0.09, 0.04), 15, 42)
	banner_btn.pressed.connect(_open_base_page)
	banner_row.add_child(banner_btn)

	var notice := _panel(CARD_BG, LINE, 12, 18, 1, 0)
	notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(notice)
	var notice_box := VBoxContainer.new()
	notice_box.add_theme_constant_override("separation", 4)
	notice.add_child(notice_box)
	notice_box.add_child(_label("نکته‌ی بازار", 14, ACCENT_DARK, true))
	notice_box.add_child(_label("برای ورود به فروشگاه، روی کارت «فروشگاه» دوبار کلیک کنید یا از دکمه‌ی بالای همین صفحه استفاده کنید. قیمت‌ها به تومان است.", 13, MUTED))

	page.add_child(_label("© قرارگاه ZPU-4 • بازار منابع • پشتیبانی ۲۴ ساعته", 12, MUTED))
	return page


func _make_home_card(icon: String, title: String, desc: String, clickable: bool) -> PanelContainer:
	var card := _panel(CARD_BG, LINE, 14, 18, 1, 4)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0.0, 170.0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP if clickable else Control.MOUSE_FILTER_IGNORE
	if clickable:
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.mouse_entered.connect(func() -> void: card.modulate = Color(1.04, 1.04, 1.04))
		card.mouse_exited.connect(func() -> void: card.modulate = Color.WHITE)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)
	var icon_label := _label(icon, 30, ACCENT)
	box.add_child(icon_label)
	box.add_child(_label(title, 20, INK, true))
	var desc_label := _label(desc, 13, MUTED)
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(desc_label)
	if clickable:
		box.add_child(_label("دوبار کلیک کنید  ←", 13, ORANGE, true))
	return card


func _build_base_page() -> Control:
	var page := VBoxContainer.new()
	page.name = "BasePage"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.layout_direction = Control.LAYOUT_DIRECTION_RTL
	page.add_theme_constant_override("separation", 14)
	page.visible = false

	var top := HBoxContainer.new()
	top.layout_direction = Control.LAYOUT_DIRECTION_RTL
	top.add_theme_constant_override("separation", 12)
	page.add_child(top)
	var back := _button("بازگشت به خانه", Color(0.90, 0.87, 0.79), INK, 14, 38)
	back.pressed.connect(_show_home)
	top.add_child(back)
	var title := _label("ساخت پایگاه", 30, INK, true)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_base_money_label = _label("کیف پول: ۰ تومان", 15, ACCENT_DARK, true)
	_base_money_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(_base_money_label)

	var desc := _label("یک خانه‌ی دوطبقه برای قرارگاه بسازید. درب خانه باز می‌ماند، داخل و طبقه‌ی دوم قابل ورود است و با نردبان به پشت‌بام می‌رسید. در حیاط، آتش روشن و چهار هم‌صحبت نشسته‌اند.", 14, MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(desc)

	var hero := _panel(ACCENT_DARK, Color(0.04, 0.23, 0.16), 18, 26, 1, 10)
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(hero)
	var hero_row := HBoxContainer.new()
	hero_row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	hero_row.add_theme_constant_override("separation", 22)
	hero.add_child(hero_row)
	var house_icon := _label("🏡", 62, Color(1.0, 0.9, 0.66))
	hero_row.add_child(house_icon)
	var hero_info := VBoxContainer.new()
	hero_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_info.add_theme_constant_override("separation", 4)
	hero_row.add_child(hero_info)
	hero_info.add_child(_label("پایگاه دوطبقه‌ی ZPU-4", 24, Color(1.0, 0.95, 0.82), true))
	hero_info.add_child(_label("دو طبقه • درب باز • داخل و پشت‌بام قابل دسترسی", 15, Color(0.84, 0.93, 0.86)))
	hero_info.add_child(_label("هزینه‌ی ساخت: ۱۰۰ چوب + ۲٬۰۰۰٬۰۰۰ تومان", 15, Color(1.0, 0.83, 0.5), true))
	hero_info.add_child(_label("آتش روشن و چهار NPC با لباس عادی در حیاط جلو", 13, Color(0.78, 0.88, 0.8)))

	var features := _panel(CARD_BG, LINE, 12, 18, 1, 0)
	features.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(features)
	var feature_box := VBoxContainer.new()
	feature_box.add_theme_constant_override("separation", 5)
	features.add_child(feature_box)
	feature_box.add_child(_label("امکانات پایگاه", 15, ACCENT_DARK, true))
	feature_box.add_child(_label("• درب ورودی باز و فضای داخلی با میز، صندلی و نور گرم", 13, MUTED))
	feature_box.add_child(_label("• پله‌ی داخلی به طبقه‌ی دوم و اتاق خواب", 13, MUTED))
	feature_box.add_child(_label("• نردبان و دریچه‌ی پشت‌بام؛ با E بالا/پایین بروید", 13, MUTED))
	feature_box.add_child(_label("• حیاط با آتش، نیمکت و چهار هم‌صحبت که با هم گفتگو می‌کنند", 13, MUTED))

	var resources := _panel(Color(0.98, 0.95, 0.88), LINE, 12, 18, 1, 0)
	resources.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(resources)
	var res_box := VBoxContainer.new()
	res_box.add_theme_constant_override("separation", 6)
	resources.add_child(res_box)
	_base_wood_label = _label("چوب در دسترس: ۰ / ۱۰۰", 16, INK, true)
	res_box.add_child(_base_wood_label)
	res_box.add_child(_label("چوب از کوله پشتی و همه‌ی انبارها حساب می‌شود.", 13, MUTED))
	res_box.add_child(_label("پول از کیف پول کسر می‌شود؛ برای تأمین پول از فروشگاه منابع استفاده کنید.", 13, MUTED))
	_base_build_btn = _button("ساخت بیس", ACCENT, Color.WHITE, 17, 48)
	_base_build_btn.custom_minimum_size = Vector2(240.0, 48.0)
	_base_build_btn.pressed.connect(_on_build_base)
	res_box.add_child(_base_build_btn)
	_base_state_label = _label("", 14, ACCENT_DARK)
	_base_state_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	res_box.add_child(_base_state_label)

	page.add_child(_label("محل ساخت به‌صورت خودکار نزدیک قرارگاه انتخاب می‌شود تا زمین صاف و فضای کافی داشته باشد.", 12, MUTED))
	return page


func _open_base_page() -> void:
	_base_open = true
	_home_page.visible = false
	_shop_page.visible = false
	_base_page.visible = true
	refresh()


func _on_build_base() -> void:
	var result: Dictionary = _main.build_base()
	if bool(result.get("built", false)):
		_set_base_status("پایگاه ساخته شد! از درب باز وارد شوید و با نردبان به پشت‌بام بروید.", true)
	else:
		match String(result.get("reason", "")):
			"wood":
				_set_base_status("۱۰۰ چوب لازم است؛ منابع انبار و کوله پشتی را جمع کنید.", false)
			"money":
				_set_base_status("۲٬۰۰۰٬۰۰۰ تومان لازم است؛ از فروشگاه منابع بفروشید.", false)
			"already":
				_set_base_status("پایگاه قبلاً ساخته شده است.", true)
			_:
				_set_base_status("ساخت پایگاه انجام نشد.", false)
	refresh()


func _set_base_status(text: String, good: bool) -> void:
	if _base_state_label == null:
		return
	_base_state_label.text = text
	_base_state_label.add_theme_color_override("font_color", ACCENT_DARK if good else Color(0.65, 0.16, 0.12))


func _build_shop_page() -> Control:
	var page := VBoxContainer.new()
	page.name = "ShopPage"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.layout_direction = Control.LAYOUT_DIRECTION_RTL
	page.add_theme_constant_override("separation", 14)
	page.visible = false

	var top := HBoxContainer.new()
	top.layout_direction = Control.LAYOUT_DIRECTION_RTL
	top.add_theme_constant_override("separation", 12)
	page.add_child(top)
	var back := _button("بازگشت به خانه", Color(0.90, 0.87, 0.79), INK, 14, 38)
	back.pressed.connect(_show_home)
	top.add_child(back)
	var title := _label("فروشگاه منابع", 30, INK, true)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_shop_money_label = _label("کیف پول: ۰ تومان", 15, ACCENT_DARK, true)
	_shop_money_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(_shop_money_label)

	var desc := _label("خرید و فروش منابع ذخیره‌شده در انبارهای قرارگاه. فروش از موجودی انبار کسر می‌شود و خرید به کوله پشتی اضافه می‌شود.", 14, MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(desc)

	var tabs := HBoxContainer.new()
	tabs.layout_direction = Control.LAYOUT_DIRECTION_RTL
	tabs.add_theme_constant_override("separation", 8)
	page.add_child(tabs)
	_sell_tab = _button("فروش", ACCENT, Color.WHITE, 16, 40)
	_sell_tab.pressed.connect(_set_shop_tab.bind(true))
	tabs.add_child(_sell_tab)
	_buy_tab = _button("خرید", Color(0.90, 0.87, 0.79), INK, 16, 40)
	_buy_tab.pressed.connect(_set_shop_tab.bind(false))
	tabs.add_child(_buy_tab)

	_sell_panel = _build_resource_panel(false)
	_buy_panel = _build_resource_panel(true)
	page.add_child(_sell_panel)
	page.add_child(_buy_panel)

	_status_label = _label("", 15, ACCENT_DARK)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(0.0, 26.0)
	page.add_child(_status_label)

	page.add_child(_label("قیمت فروش چوب: هر واحد ۱۰۰٬۰۰۰ تومان • قیمت خرید چوب: هر واحد ۱۵۰٬۰۰۰ تومان", 12, MUTED))
	page.add_child(_label("قیمت فروش آهن: هر واحد ۵۰۰٬۰۰۰ تومان • قیمت خرید آهن: هر واحد ۷۰۰٬۰۰۰ تومان", 12, MUTED))
	return page


func _build_resource_panel(is_buy: bool) -> Control:
	var panel := VBoxContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 10)
	var info := _label(
		"خرید به کوله پشتی اضافه می‌شود؛ سقف کوله پشتی ۹۰ چوب و ۱۰ آهن است. برای خرید سریع روی ردیف منبع کلیک کنید." if is_buy
		else "موجودی تمام انبارها در این جدول نمایش داده می‌شود. برای فروش سریع روی ردیف منبع کلیک کنید یا از دکمه‌ی «فروش همه» استفاده کنید. اگر انبار خالی است، ابتدا با F منابع کوله پشتی را ذخیره کنید.",
		13, MUTED
	)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(info)
	for type_idx in [0, 1, 2]:
		var row := _make_resource_row(type_idx, is_buy)
		if is_buy:
			_buy_rows.append(row)
		else:
			_sell_rows.append(row)
		panel.add_child(row["node"])
	return panel


func _make_resource_row(type_idx: int, is_buy: bool) -> Dictionary:
	var card := _panel(CARD_BG, LINE, 12, 16, 1, 0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.gui_input.connect(_on_resource_row_input.bind(type_idx, is_buy))
	var row := HBoxContainer.new()
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)

	var icon := _label("🪵" if type_idx == 0 else ("⛓️" if type_idx == 1 else "🧱"), 28, ORANGE if type_idx == 0 else (Color(0.35, 0.49, 0.63) if type_idx == 1 else Color(0.58, 0.53, 0.45)))
	icon.custom_minimum_size = Vector2(48.0, 0.0)
	icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(icon)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)
	var name_label := _label("چوب" if type_idx == 0 else ("آهن" if type_idx == 1 else "سنگ ساختمانی"), 20, INK, true)
	info.add_child(name_label)
	var stock_label := _label("", 13, MUTED)
	info.add_child(stock_label)
	var price_label := _label("", 13, ACCENT_DARK)
	info.add_child(price_label)
	var value_label: Label = null
	if not is_buy:
		value_label = _label("", 12, MUTED)
		info.add_child(value_label)

	var qty_box := VBoxContainer.new()
	qty_box.custom_minimum_size = Vector2(132.0, 0.0)
	qty_box.add_theme_constant_override("separation", 3)
	qty_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(qty_box)
	qty_box.add_child(_label("تعداد", 12, MUTED))
	var qty_row := HBoxContainer.new()
	qty_row.add_theme_constant_override("separation", 4)
	qty_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qty_box.add_child(qty_row)
	var minus := _button("−", Color(0.90, 0.87, 0.79), INK, 18, 32)
	minus.custom_minimum_size = Vector2(34.0, 32.0)
	minus.pressed.connect(_on_qty_minus.bind(type_idx, is_buy))
	qty_row.add_child(minus)
	var qty_label := _label("۱", 17, INK, true)
	qty_label.custom_minimum_size = Vector2(38.0, 32.0)
	qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	qty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	qty_row.add_child(qty_label)
	var plus := _button("+", Color(0.90, 0.87, 0.79), INK, 18, 32)
	plus.custom_minimum_size = Vector2(34.0, 32.0)
	plus.pressed.connect(_on_qty_plus.bind(type_idx, is_buy))
	qty_row.add_child(plus)

	var total_box := VBoxContainer.new()
	total_box.custom_minimum_size = Vector2(190.0, 0.0)
	total_box.add_theme_constant_override("separation", 3)
	total_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(total_box)
	total_box.add_child(_label("جمع کل", 12, MUTED))
	var total_label := _label("", 17, ACCENT_DARK, true)
	total_box.add_child(total_label)

	var action_box := VBoxContainer.new()
	action_box.custom_minimum_size = Vector2(118.0, 0.0)
	action_box.add_theme_constant_override("separation", 5)
	action_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(action_box)
	var action := _button("خرید" if is_buy else "فروش", ACCENT if is_buy else ORANGE, Color.WHITE, 15, 38)
	action.custom_minimum_size = Vector2(110.0, 38.0)
	action.pressed.connect(_on_action.bind(type_idx, is_buy))
	action_box.add_child(action)
	var all_btn: Button = null
	if not is_buy:
		all_btn = _button("فروش همه", Color(0.93, 0.90, 0.83), INK, 12, 28)
		all_btn.custom_minimum_size = Vector2(110.0, 28.0)
		all_btn.pressed.connect(_on_sell_all.bind(type_idx))
		action_box.add_child(all_btn)

	return {
		"node": card,
		"type": type_idx,
		"stock": stock_label,
		"price": price_label,
		"value": value_label,
		"qty": qty_label,
		"total": total_label,
		"action": action,
		"all": all_btn,
		"minus": minus,
		"plus": plus,
	}


func _on_shop_card_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed and mouse.double_click:
			_open_shop()
			accept_event()


func _on_resource_row_input(event: InputEvent, type_idx: int, is_buy: bool) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed and not mouse.double_click:
			_on_action(type_idx, is_buy)
			accept_event()


func _open_shop() -> void:
	_shop_open = true
	_base_open = false
	_home_page.visible = false
	_shop_page.visible = true
	_base_page.visible = false
	_set_shop_tab(true)


func _show_home() -> void:
	_shop_open = false
	_base_open = false
	_home_page.visible = true
	_shop_page.visible = false
	if _base_page != null:
		_base_page.visible = false
	refresh()


func _show_help() -> void:
	_open_shop()
	_set_status("راهنما: برای فروش، منابع داخل انبار را انتخاب کنید. خرید به کوله پشتی اضافه می‌شود و سقف آن ۹۰ چوب و ۱۰ آهن است.", true)


func _set_shop_tab(sell: bool) -> void:
	_sell_panel.visible = sell
	_buy_panel.visible = not sell
	_set_tab_style(sell)
	refresh()


func _set_tab_style(sell: bool) -> void:
	if _sell_tab == null or _buy_tab == null:
		return
	_style_tab(_sell_tab, sell)
	_style_tab(_buy_tab, not sell)


func _style_tab(btn: Button, active: bool) -> void:
	var bg := ACCENT if active else Color(0.90, 0.87, 0.79)
	var fg := Color.WHITE if active else INK
	var normal := _button_style(bg)
	var hover := _button_style(bg.lightened(0.08))
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg)
	btn.add_theme_color_override("font_pressed_color", fg)


func _on_qty_minus(type_idx: int, is_buy: bool) -> void:
	_change_qty(type_idx, is_buy, -1)


func _on_qty_plus(type_idx: int, is_buy: bool) -> void:
	_change_qty(type_idx, is_buy, 1)


func _change_qty(type_idx: int, is_buy: bool, delta: int) -> void:
	var max_qty := _max_qty(type_idx, is_buy)
	var arr := _buy_qty if is_buy else _sell_qty
	var current := arr[type_idx]
	if max_qty <= 0:
		arr[type_idx] = 0
	else:
		arr[type_idx] = clampi(current + delta, 1, max_qty)
	refresh()


func _max_qty(type_idx: int, is_buy: bool) -> int:
	if is_buy:
		var price: int = int(_main.get_buy_price(type_idx))
		return mini(int(_main.get_backpack_space(type_idx)), int(_main.get_money()) / price)
	return int(_main.get_stored_stock(type_idx))


func _on_action(type_idx: int, is_buy: bool) -> void:
	if is_buy:
		_do_buy(type_idx, _buy_qty[type_idx])
	else:
		_do_sell(type_idx, _sell_qty[type_idx])


func _on_sell_all(type_idx: int) -> void:
	_do_sell(type_idx, int(_main.get_stored_stock(type_idx)))


func _do_sell(type_idx: int, qty: int) -> void:
	var result: Dictionary = _main.sell_stored_resource(type_idx, qty)
	if result["sold"] <= 0:
		_set_status("موجودی انبار برای فروش کافی نیست.", false)
		refresh()
		return
	_sell_qty[type_idx] = 1
	_set_status("%s واحد %s فروخته شد — %s تومان" % [
		_hud.format_number(result["sold"]),
		_type_name(type_idx),
		_hud.format_money(result["total"]),
	], true)
	refresh()


func _do_buy(type_idx: int, qty: int) -> void:
	var result: Dictionary = _main.buy_resource(type_idx, qty)
	if result["bought"] <= 0:
		if result["reason"] == "full":
			_set_status("کوله پشتی پر است؛ ابتدا بار را در انبار خالی کنید.", false)
		else:
			_set_status("کیف پول کافی نیست.", false)
		refresh()
		return
	_buy_qty[type_idx] = 1
	_set_status("%s واحد %s خریداری شد — %s تومان" % [
		_hud.format_number(result["bought"]),
		_type_name(type_idx),
		_hud.format_money(result["total"]),
	], true)
	refresh()


func refresh() -> void:
	if _main == null or _header_money_label == null:
		return
	var money := int(_main.get_money())
	var money_text: String = "کیف پول: " + _hud.format_money(money) + " تومان"
	_header_money_label.text = money_text
	if _home_money_label != null:
		_home_money_label.text = "موجودی کیف پول: " + _hud.format_money(money) + " تومان"
	if _shop_money_label != null:
		_shop_money_label.text = money_text
	if _base_money_label != null:
		_base_money_label.text = money_text
	if _base_wood_label != null:
		var total_wood := int(_main.get_total_wood())
		var base_built := bool(_main.is_base_built())
		_base_wood_label.text = "چوب در دسترس: " + _hud.format_number(total_wood) + " / ۱۰۰"
		if base_built:
			_base_build_btn.text = "✓ پایگاه ساخته شد"
			_base_build_btn.disabled = true
			if _base_state_label.text == "":
				_base_state_label.text = "پایگاه ساخته شده است؛ به سمت نزدیک قرارگاه بروید."
		elif total_wood < 100:
			_base_build_btn.text = "چوب کافی نیست"
			_base_build_btn.disabled = true
		elif money < 2_000_000:
			_base_build_btn.text = "پول کافی نیست"
			_base_build_btn.disabled = true
		else:
			_base_build_btn.text = "ساخت بیس"
			_base_build_btn.disabled = false

	for row in _sell_rows:
		var type_idx := int(row["type"])
		var stock := int(_main.get_stored_stock(type_idx))
		var price := int(_main.get_sell_price(type_idx))
		var qty: int = _sell_qty[type_idx]
		if stock <= 0:
			qty = 0
		else:
			qty = clampi(qty, 1, stock)
		_sell_qty[type_idx] = qty
		(row["stock"] as Label).text = "موجودی انبار: " + _hud.format_number(stock)
		(row["price"] as Label).text = "قیمت هر واحد: " + _hud.format_money(price) + " تومان"
		var value_label := row["value"] as Label
		if value_label != null:
			value_label.text = "ارزش کل موجودی: " + _hud.format_money(stock * price) + " تومان"
		(row["qty"] as Label).text = _hud.format_number(qty)
		(row["total"] as Label).text = _hud.format_money(qty * price) + " تومان"
		(row["action"] as Button).disabled = qty <= 0
		(row["minus"] as Button).disabled = qty <= 1
		(row["plus"] as Button).disabled = qty >= stock
		var all_btn := row["all"] as Button
		if all_btn != null:
			all_btn.disabled = stock <= 0

	for row in _buy_rows:
		var type_idx := int(row["type"])
		var price := int(_main.get_buy_price(type_idx))
		var space := int(_main.get_backpack_space(type_idx))
		var affordable := money / price
		var max_qty := mini(space, affordable)
		var qty: int = _buy_qty[type_idx]
		if max_qty <= 0:
			qty = 0
		else:
			qty = clampi(qty, 1, max_qty)
		_buy_qty[type_idx] = qty
		(row["stock"] as Label).text = "فضای کوله پشتی: " + _hud.format_number(space)
		(row["price"] as Label).text = "قیمت خرید هر واحد: " + _hud.format_money(price) + " تومان"
		(row["qty"] as Label).text = _hud.format_number(qty)
		(row["total"] as Label).text = _hud.format_money(qty * price) + " تومان"
		(row["action"] as Button).disabled = qty <= 0
		(row["minus"] as Button).disabled = qty <= 1
		(row["plus"] as Button).disabled = qty >= max_qty


func _set_status(text: String, good: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", ACCENT_DARK if good else Color(0.65, 0.16, 0.12))


func _request_close() -> void:
	close()


func _type_name(type_idx: int) -> String:
	return "چوب" if type_idx == 0 else "آهن"


func _nav_button(text: String, callback: Callable) -> Button:
	var btn := _button(text, Color(1.0, 1.0, 1.0, 0.12), Color(0.95, 0.97, 0.92), 14, 36)
	btn.custom_minimum_size = Vector2(86.0, 36.0)
	btn.pressed.connect(callback)
	return btn


func _dot(color: Color) -> Control:
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(12.0, 12.0)
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(6)
	dot.add_theme_stylebox_override("panel", style)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return dot


func _panel(bg: Color, border: Color, radius: int, margin: int, border_width: int, shadow: int = 0) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin
	style.content_margin_right = margin
	style.content_margin_top = margin
	style.content_margin_bottom = margin
	if shadow > 0:
		style.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
		style.shadow_size = shadow
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	var font: Font = _hud.get_font_bold() if bold else _hud.get_font_regular()
	if font != null:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.text_direction = Control.TEXT_DIRECTION_RTL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _button(text: String, bg: Color, fg: Color, font_size: int = 16, min_height: float = 42.0) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0.0, min_height)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var font: Font = _hud.get_font_bold()
	if font != null:
		button.add_theme_font_override("font", font)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", fg)
	button.add_theme_color_override("font_hover_color", fg)
	button.add_theme_color_override("font_pressed_color", fg)
	button.add_theme_color_override("font_disabled_color", Color(0.48, 0.49, 0.47))
	button.add_theme_stylebox_override("normal", _button_style(bg))
	button.add_theme_stylebox_override("hover", _button_style(bg.lightened(0.1)))
	button.add_theme_stylebox_override("pressed", _button_style(bg.darkened(0.08)))
	button.add_theme_stylebox_override("disabled", _button_style(Color(0.84, 0.82, 0.77)))
	return button


func _button_style(bg: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(8)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style
