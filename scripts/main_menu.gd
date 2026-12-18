extends CanvasLayer
## Stronghold-Crusader-inspired main menu: parchment/stone/gold theme, animated
## 3D castle backdrop (camera lives in main.gd), single-player and LAN flows.
## LAN panel lets host/join pick a castle-site ID 1..5; the selected site's
## default castle is built for each player once the network game starts.

const MenuArtScript := preload("res://scripts/menu_art.gd")

var _main = null
var _root: Control
var _main_panel: PanelContainer
var _lan_panel: PanelContainer
var _settings_panel: PanelContainer
var _help_panel: PanelContainer
var _buttons: Dictionary = {}
var _site_buttons: Dictionary = {}
var _site_group := ButtonGroup.new()
var _mode_group := ButtonGroup.new()
var _mode_host_btn: Button
var _mode_join_btn: Button
var _join_row: HBoxContainer
var _address_edit: LineEdit
var _port_edit: LineEdit
var _lan_status: Label
var _lan_action_btn: Button
var _selected_site_label: Label
var _selected_site_id: int = 1
var _mode_host: bool = true
var _continue_btn: Button
var _sound_btn: Button
var _fullscreen_btn: Button
var _help_label: Label
var _font_bold: Font
var _font_regular: Font
var _hover_style: StyleBoxFlat
var _normal_style: StyleBoxFlat
var _accent_style: StyleBoxFlat
var _accent_hover_style: StyleBoxFlat
var _open_subpanel: String = ""


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_font_bold = load("res://fonts/Vazirmatn-Bold.ttf") as Font
	_font_regular = load("res://fonts/Vazirmatn-Regular.ttf") as Font
	if _font_bold == null:
		_font_bold = ThemeDB.fallback_font
	if _font_regular == null:
		_font_regular = _font_bold
	_build_styles()
	_build_ui()


func _make_style(bg: Color, border: Color, border_w: int = 2, radius: int = 8, shadow: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 16.0
	s.content_margin_right = 16.0
	s.content_margin_top = 8.0
	s.content_margin_bottom = 8.0
	if shadow > 0:
		s.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
		s.shadow_size = shadow
		s.shadow_offset = Vector2(0.0, 3.0)
	return s


func _build_styles() -> void:
	var gold := Color(0.82, 0.65, 0.36)
	_normal_style = _make_style(Color(0.20, 0.12, 0.07, 0.95), Color(0.55, 0.40, 0.21, 0.95), 2, 8, 0)
	_hover_style = _make_style(Color(0.33, 0.21, 0.11, 0.98), gold, 2, 8, 0)
	_accent_style = _make_style(Color(0.46, 0.28, 0.12, 0.98), Color(0.98, 0.82, 0.46), 2, 8, 0)
	_accent_hover_style = _make_style(Color(0.58, 0.36, 0.15, 1.0), Color(1.0, 0.90, 0.58), 2, 8, 0)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.layout_direction = Control.LAYOUT_DIRECTION_RTL
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var backdrop := MenuArtScript.new()
	backdrop.name = "BackdropArt"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(backdrop)

	# Footer strip (always visible).
	var footer := PanelContainer.new()
	footer.add_theme_stylebox_override("panel", _make_style(Color(0.08, 0.045, 0.02, 0.72), Color(0.55, 0.40, 0.21, 0.6), 1, 0))
	footer.anchor_left = 0.0
	footer.anchor_right = 1.0
	footer.anchor_top = 1.0
	footer.anchor_bottom = 1.0
	footer.offset_top = -44.0
	footer.offset_bottom = -16.0
	footer.offset_left = 26.0
	footer.offset_right = -26.0
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(footer)
	var footer_label := _label("ZPU-4 • قلعه‌های صحرا • نسخه‌ی LAN و قلعه‌گاه‌های ۱ تا ۵", 14, Color(0.88, 0.78, 0.58), false)
	footer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(footer_label)

	# Right-side main menu panel.
	_main_panel = _make_frame_panel()
	_main_panel.anchor_left = 1.0
	_main_panel.anchor_right = 1.0
	_main_panel.anchor_top = 0.5
	_main_panel.anchor_bottom = 0.5
	_main_panel.offset_left = -494.0
	_main_panel.offset_right = -48.0
	_main_panel.offset_top = -392.0
	_main_panel.offset_bottom = 392.0
	_root.add_child(_main_panel)
	_build_main_panel()

	_lan_panel = _build_lan_panel()
	_root.add_child(_lan_panel)
	_settings_panel = _build_settings_panel()
	_root.add_child(_settings_panel)
	_help_panel = _build_help_panel()
	_root.add_child(_help_panel)
	_show_subpanel("")


func _make_frame_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.16, 0.10, 0.06, 0.93)
	frame.border_color = Color(0.78, 0.61, 0.34, 0.98)
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(14)
	frame.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	frame.shadow_size = 14
	frame.shadow_offset = Vector2(0.0, 5.0)
	frame.content_margin_left = 26.0
	frame.content_margin_right = 26.0
	frame.content_margin_top = 20.0
	frame.content_margin_bottom = 20.0
	panel.add_theme_stylebox_override("panel", frame)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	return panel


func _position_subpanel(panel: PanelContainer, width: float, height: float) -> void:
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -width * 0.5
	panel.offset_right = width * 0.5
	panel.offset_top = -height * 0.5
	panel.offset_bottom = height * 0.5
	panel.visible = false


func _label(text: String, font_size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font_bold if bold else _font_regular)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_button(text: String, action_id: String = "", accent: bool = false, min_h: float = 50.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0.0, min_h)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", _font_bold)
	b.add_theme_font_size_override("font_size", 20 if min_h >= 46.0 else 16)
	b.add_theme_color_override("font_color", Color(0.97, 0.89, 0.68))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.82))
	b.add_theme_color_override("font_pressed_color", Color(1.0, 0.90, 0.62))
	b.add_theme_color_override("font_focus_color", Color(1.0, 0.96, 0.82))
	b.add_theme_color_override("font_disabled_color", Color(0.62, 0.55, 0.45, 0.75))
	b.add_theme_stylebox_override("normal", _accent_style if accent else _normal_style)
	b.add_theme_stylebox_override("hover", _accent_hover_style if accent else _hover_style)
	b.add_theme_stylebox_override("pressed", _accent_style)
	b.add_theme_stylebox_override("focus", _accent_hover_style if accent else _hover_style)
	b.add_theme_stylebox_override("disabled", _make_style(Color(0.13, 0.09, 0.06, 0.75), Color(0.35, 0.28, 0.20, 0.6), 1, 8))
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			b.add_theme_stylebox_override("normal", _accent_hover_style if accent else _hover_style)
	)
	b.mouse_exited.connect(func() -> void:
		b.add_theme_stylebox_override("normal", _accent_style if accent else _normal_style)
	)
	if action_id != "":
		_buttons[action_id] = b
	return b


func _build_main_panel() -> void:
	var vbox := VBoxContainer.new()
	vbox.layout_direction = Control.LAYOUT_DIRECTION_RTL
	vbox.add_theme_constant_override("separation", 10)
	_main_panel.add_child(vbox)

	var crest := MenuArtScript.new()
	crest.name = "Crest"
	crest.crest_mode = true
	crest.custom_minimum_size = Vector2(150.0, 132.0)
	crest.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(crest)

	var title := _label("ZPU-4", 46, Color(0.98, 0.84, 0.52), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var subtitle := _label("پدافند صحرایی • نبردهای صلیبی", 21, Color(0.96, 0.88, 0.70), true)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)
	var tagline := _label("قلعه بساز، از سرزمینت دفاع کن، در LAN با دوستت بجنگ یا هم‌پیمان شو", 13, Color(0.82, 0.74, 0.58))
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(tagline)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0.0, 2.0)
	sep.color = Color(0.72, 0.56, 0.30, 0.75)
	vbox.add_child(sep)

	var list := VBoxContainer.new()
	list.layout_direction = Control.LAYOUT_DIRECTION_RTL
	list.add_theme_constant_override("separation", 9)
	vbox.add_child(list)
	var btn_new := _make_button("بازی جدید", "new_game", true)
	btn_new.pressed.connect(func() -> void:
		Sfx.play_click()
		_press_new_game()
	)
	list.add_child(btn_new)
	_continue_btn = _make_button("ادامه‌ی بازی", "continue_game")
	_continue_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		_press_continue()
	)
	list.add_child(_continue_btn)
	var btn_lan := _make_button("بازی شبکه‌ای (LAN)", "lan")
	btn_lan.pressed.connect(func() -> void:
		Sfx.play_click()
		open_lan_panel()
	)
	list.add_child(btn_lan)
	var btn_settings := _make_button("تنظیمات", "settings")
	btn_settings.pressed.connect(func() -> void:
		Sfx.play_click()
		open_settings_panel()
	)
	list.add_child(btn_settings)
	var btn_help := _make_button("راهنما", "help")
	btn_help.pressed.connect(func() -> void:
		Sfx.play_click()
		open_help_panel()
	)
	list.add_child(btn_help)
	var btn_quit := _make_button("خروج", "quit")
	btn_quit.pressed.connect(func() -> void:
		Sfx.play_click()
		get_tree().quit()
	)
	list.add_child(btn_quit)

	var status := _label("", 12, Color(0.80, 0.69, 0.50))
	status.name = "SaveStatus"
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)


func _back_button(parent: Control) -> Button:
	var back := _make_button("بازگشت", "back", false, 44.0)
	back.pressed.connect(func() -> void:
		Sfx.play_click()
		_show_subpanel("")
	)
	parent.add_child(back)
	return back


func _build_lan_panel() -> PanelContainer:
	var panel := _make_frame_panel()
	_position_subpanel(panel, 640.0, 600.0)
	var vbox := VBoxContainer.new()
	vbox.layout_direction = Control.LAYOUT_DIRECTION_RTL
	vbox.add_theme_constant_override("separation", 9)
	panel.add_child(vbox)

	var title := _label("بازی شبکه‌ای محلی (LAN)", 29, Color(0.98, 0.84, 0.52), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var hint := _label(
		"در بازی LAN هر بازیکن یکی از پنج قلعه‌گاه را انتخاب می‌کند؛ با شروع بازی، قلعه‌ی پیش‌فرض او در همان نقطه با شناسه‌ی انتخاب‌شده ساخته می‌شود. در بازی تک‌نفره این فضاها خالی می‌مانند.",
		14, Color(0.86, 0.79, 0.64)
	)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	var mode_row := HBoxContainer.new()
	mode_row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	mode_row.add_theme_constant_override("separation", 8)
	vbox.add_child(mode_row)
	_mode_host_btn = _make_button("میزبانی بازی (Host)", "", false, 44.0)
	_mode_host_btn.toggle_mode = true
	_mode_host_btn.button_group = _mode_group
	_mode_host_btn.button_pressed = true
	_mode_host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_host_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		set_lan_mode_host(true)
	)
	mode_row.add_child(_mode_host_btn)
	_mode_join_btn = _make_button("پیوستن به میزبان (Join)", "", false, 44.0)
	_mode_join_btn.toggle_mode = true
	_mode_join_btn.button_group = _mode_group
	_mode_join_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_join_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		set_lan_mode_host(false)
	)
	mode_row.add_child(_mode_join_btn)

	var site_title := _label("انتخاب مکان خالی و شناسه‌ی قلعه‌گاه (Site ID):", 16, Color(0.96, 0.86, 0.65), true)
	vbox.add_child(site_title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.layout_direction = Control.LAYOUT_DIRECTION_RTL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	vbox.add_child(grid)
	var sites: Array = []
	if _main != null and _main.world != null:
		sites = _main.world.get_castle_sites()
	if sites.is_empty():
		sites = [
			{"id": 1, "name": "قلعه‌گاه ۱ — شرق"}, {"id": 2, "name": "قلعه‌گاه ۲ — جنوب"},
			{"id": 3, "name": "قلعه‌گاه ۳ — غرب"}, {"id": 4, "name": "قلعه‌گاه ۴ — شمال‌غرب"},
			{"id": 5, "name": "قلعه‌گاه ۵ — شمال‌شرق"},
		]
	for site in sites:
		var sid := int(site["id"])
		var b := _make_button(String(site["name"]), "", false, 46.0)
		b.toggle_mode = true
		b.button_group = _site_group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_pressed = sid == _selected_site_id
		b.pressed.connect(_on_site_button_pressed.bind(sid))
		grid.add_child(b)
		_site_buttons[sid] = b
	# Add an empty spacer cell so the 5 site cards align nicely in two columns.
	if sites.size() % 2 == 1:
		var spacer := Control.new()
		spacer.custom_minimum_size = Vector2(0.0, 46.0)
		grid.add_child(spacer)
	_selected_site_label = _label("شناسه‌ی انتخاب‌شده: ۱", 15, Color(0.98, 0.84, 0.52), true)
	_selected_site_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_selected_site_label)

	_join_row = HBoxContainer.new()
	_join_row.name = "JoinRow"
	_join_row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	_join_row.add_theme_constant_override("separation", 8)
	vbox.add_child(_join_row)
	var addr_label := _label("نشانی میزبان:", 15, Color(0.92, 0.84, 0.68))
	_join_row.add_child(addr_label)
	_address_edit = _line_edit("127.0.0.1", 190.0)
	_join_row.add_child(_address_edit)
	var port_label := _label("درگاه:", 15, Color(0.92, 0.84, 0.68))
	_join_row.add_child(port_label)
	_port_edit = _line_edit("7777", 96.0)
	_join_row.add_child(_port_edit)

	_lan_action_btn = _make_button("ایجاد بازی و ساخت قلعه‌ی من", "", true, 52.0)
	_lan_action_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		_press_lan_action()
	)
	vbox.add_child(_lan_action_btn)
	_lan_status = _label("", 14, Color(0.96, 0.78, 0.48))
	_lan_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lan_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_lan_status)
	_back_button(vbox)
	_refresh_lan_controls()
	return panel


func _line_edit(text_value: String, min_w: float) -> LineEdit:
	var edit := LineEdit.new()
	edit.text = text_value
	edit.custom_minimum_size = Vector2(min_w, 42.0)
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.add_theme_font_override("font", _font_bold)
	edit.add_theme_font_size_override("font_size", 17)
	edit.add_theme_color_override("font_color", Color(0.96, 0.91, 0.80))
	edit.add_theme_color_override("caret_color", Color(1.0, 0.85, 0.5))
	var normal := _make_style(Color(0.10, 0.07, 0.05, 0.95), Color(0.55, 0.42, 0.24), 1, 6)
	edit.add_theme_stylebox_override("normal", normal)
	var focus := _make_style(Color(0.12, 0.08, 0.05, 0.98), Color(0.98, 0.82, 0.46), 2, 6)
	edit.add_theme_stylebox_override("focus", focus)
	return edit


func _build_settings_panel() -> PanelContainer:
	var panel := _make_frame_panel()
	_position_subpanel(panel, 520.0, 330.0)
	var vbox := VBoxContainer.new()
	vbox.layout_direction = Control.LAYOUT_DIRECTION_RTL
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	var title := _label("تنظیمات", 28, Color(0.98, 0.84, 0.52), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	_sound_btn = _make_button("", "", false, 48.0)
	_sound_btn.pressed.connect(func() -> void:
		var muted := not Sfx.is_muted()
		Sfx.set_muted(muted)
		if _main != null and _main.hud != null:
			_main.hud.set_muted(muted)
		_refresh_settings_buttons()
		if not muted:
			Sfx.play_click()
	)
	vbox.add_child(_sound_btn)
	_fullscreen_btn = _make_button("", "", false, 48.0)
	_fullscreen_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		if DisplayServer.get_name() == "headless":
			return
		var mode := DisplayServer.window_get_mode()
		if mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_refresh_settings_buttons()
	)
	vbox.add_child(_fullscreen_btn)
	var note := _label("نقشه‌ی بزرگ ۴۰۸۰×۴۰۸۰ متر با زمین چندلایه و پنج قلعه‌گاه خالی برای بازی شبکه‌ای بهینه شده است.", 13, Color(0.82, 0.74, 0.58))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(note)
	_back_button(vbox)
	_refresh_settings_buttons()
	return panel


func _build_help_panel() -> PanelContainer:
	var panel := _make_frame_panel()
	_position_subpanel(panel, 620.0, 540.0)
	var vbox := VBoxContainer.new()
	vbox.layout_direction = Control.LAYOUT_DIRECTION_RTL
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)
	var title := _label("راهنمای بازی", 28, Color(0.98, 0.84, 0.52), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	_help_label = _label(
		"کنترل‌ها:\n"
		+ "WASD حرکت  •  Shift دویدن  •  Space پرش\n"
		+ "E سوار ضدهوایی / ورود به معدن / پله و نردبان  •  کلیک شلیک\n"
		+ "R قطع درخت / تعمیر  •  F گفتگو و فرمان / ذخیره در انبار / سوار هلیکوپتر و تانک\n"
		+ "V کف انبار  •  B معدن آهن  •  N معدن سنگ  •  K نقشه‌ی دیوار  •  M صدا  •  Esc منوی توقف\n\n"
		+ "بازی شبکه‌ای محلی (LAN):\n"
		+ "از منوی اصلی «بازی شبکه‌ای (LAN)» را باز کنید، یکی از پنج شناسه‌ی قلعه‌گاه (۱ تا ۵) را انتخاب کنید و میزبانی کنید یا به نشانی میزبان بپیوندید (درگاه پیش‌فرض ۷۷۷۷).\n"
		+ "میزبان و بازیکن دوم هر کدام قلعه‌ی پیش‌فرض خود را در قلعه‌گاه انتخاب‌شده می‌سازند؛ اگر هر دو یک شناسه را انتخاب کنند، میزبان یک قلعه‌گاه خالی دیگر را برای بازیکن دوم در نظر می‌گیرد.\n"
		+ "در بازی تک‌نفره، هر پنج قلعه‌گاه خالی و دست‌نخورده باقی می‌مانند.",
		15, Color(0.93, 0.87, 0.74)
	)
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_help_label)
	_back_button(vbox)
	return panel


func _refresh_settings_buttons() -> void:
	if _sound_btn != null:
		_sound_btn.text = "صدا: %s" % ("خاموش" if Sfx.is_muted() else "روشن")
	if _fullscreen_btn != null:
		var full := false
		if DisplayServer.get_name() != "headless":
			full = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		_fullscreen_btn.text = "نمایش: %s" % ("تمام‌صفحه" if full else "پنجره‌ای")


func _refresh_lan_controls() -> void:
	if _mode_host_btn != null:
		_mode_host_btn.button_pressed = _mode_host
	if _mode_join_btn != null:
		_mode_join_btn.button_pressed = not _mode_host
	if _join_row != null:
		_join_row.visible = not _mode_host
	if _lan_action_btn != null:
		_lan_action_btn.text = "ایجاد بازی و ساخت قلعه‌ی من (میزبان)" if _mode_host else "اتصال به میزبان و ساخت قلعه‌ی من"
	if _selected_site_label != null:
		var site_name := ""
		if _main != null and _main.world != null:
			var site: Dictionary = _main.world.get_castle_site_by_id(_selected_site_id)
			site_name = String(site.get("name", ""))
		_selected_site_label.text = "شناسه‌ی انتخاب‌شده: %s%s" % [_fa(str(_selected_site_id)), (" — " + site_name) if site_name != "" else ""]
	for id in _site_buttons:
		var b: Button = _site_buttons[id]
		b.button_pressed = int(id) == _selected_site_id


func _refresh_continue() -> void:
	if _continue_btn == null or _main == null:
		return
	var has_save := FileAccess.file_exists(String(_main.save_path))
	_continue_btn.disabled = not has_save
	var status: Label = null
	for child in _main_panel.find_children("*", "Label", true, false):
		if (child as Label).name == "SaveStatus":
			status = child as Label
			break
	if status != null:
		status.text = "ذخیره‌ی بازی یافت شد — می‌توانید ادامه دهید" if has_save else "برای شروع، «بازی جدید» را انتخاب کنید"


func _fa(value: String) -> String:
	var digits := {
		"0": "۰", "1": "۱", "2": "۲", "3": "۳", "4": "۴",
		"5": "۵", "6": "۶", "7": "۷", "8": "۸", "9": "۹",
	}
	var out := ""
	for ch in value:
		out += String(digits.get(ch, ch))
	return out


func attach(main_ref) -> void:
	_main = main_ref


func open() -> void:
	visible = true
	_refresh_continue()
	_refresh_lan_controls()
	_refresh_settings_buttons()
	_show_subpanel("")
	if _buttons.has("new_game"):
		(_buttons["new_game"] as Button).grab_focus()


func close_menu() -> void:
	visible = false
	_lan_status.text = ""
	_show_subpanel("")


func is_open() -> bool:
	return visible


func _show_subpanel(which: String) -> void:
	_open_subpanel = which
	if _main_panel != null:
		_main_panel.visible = which == ""
	if _lan_panel != null:
		_lan_panel.visible = which == "lan"
	if _settings_panel != null:
		_settings_panel.visible = which == "settings"
	if _help_panel != null:
		_help_panel.visible = which == "help"


func open_lan_panel() -> void:
	_show_subpanel("lan")
	_lan_status.text = ""
	_refresh_lan_controls()


func open_settings_panel() -> void:
	_show_subpanel("settings")
	_refresh_settings_buttons()


func open_help_panel() -> void:
	_show_subpanel("help")


func get_open_subpanel() -> String:
	return _open_subpanel


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		if _open_subpanel != "":
			_show_subpanel("")
			get_viewport().set_input_as_handled()
		else:
			get_viewport().set_input_as_handled()


func _press_new_game() -> void:
	if _main != null:
		_main._start_game_from_menu()


func _press_continue() -> void:
	if _main != null:
		_main._continue_from_menu()


func _on_site_button_pressed(site_id: int) -> void:
	Sfx.play_click()
	select_site(site_id)


func select_site(site_id: int) -> void:
	_selected_site_id = clampi(site_id, 1, 5)
	_refresh_lan_controls()


func get_selected_site_id() -> int:
	return _selected_site_id


func set_lan_mode_host(value: bool) -> void:
	_mode_host = value
	_refresh_lan_controls()


func is_lan_mode_host() -> bool:
	return _mode_host


func get_button(action_id: String) -> Button:
	return _buttons.get(action_id, null)


func get_site_button(site_id: int) -> Button:
	return _site_buttons.get(site_id, null)


func get_site_button_count() -> int:
	return _site_buttons.size()


func _press_lan_action() -> void:
	if _main == null:
		return
	var port := 7777
	if _port_edit != null:
		var p := int(_port_edit.text.strip_edges())
		if p > 0 and p < 65536:
			port = p
	var ok := false
	if _mode_host:
		ok = bool(_main.start_lan_host(port, _selected_site_id))
		if not ok:
			_lan_status.text = "باز کردن درگاه %d ناموفق بود — درگاه دیگری امتحان کنید." % port
	else:
		var address := "127.0.0.1"
		if _address_edit != null and _address_edit.text.strip_edges() != "":
			address = _address_edit.text.strip_edges()
		ok = bool(_main.start_lan_join(address, port, _selected_site_id))
		if not ok:
			_lan_status.text = "اتصال به %s:%d ناموفق بود." % [address, port]
		else:
			_lan_status.text = "در حال اتصال به %s:%d…" % [address, port]
	if ok and _mode_host:
		_lan_status.text = ""


func set_lan_fields(address: String, port_text: String) -> void:
	if _address_edit != null:
		_address_edit.text = address
	if _port_edit != null:
		_port_edit.text = port_text
