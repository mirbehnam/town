class_name BuildMenu
extends Control
## Bottom build dock used by the paused Esc menu. Pure UI: gameplay state comes
## through a Callable provider, actions leave through signals.

signal build_action_requested(item_id: String)
signal utility_requested(utility_id: String)
signal blocked_requested(reason: String)
signal resume_requested

const BuildIconScript := preload("res://scripts/build_icon.gd")
const BuildCatalogScript := preload("res://scripts/build_catalog.gd")
const GOLD := Color(0.89, 0.706, 0.373)
const GOLD_SOFT := Color(0.941, 0.831, 0.604)
const TEAL := Color(0.412, 0.780, 0.741)
const RED := Color(0.937, 0.416, 0.345)
const GREEN := Color(0.471, 0.820, 0.541)
const INK := Color(0.949, 0.910, 0.831)
const MUTED := Color(0.663, 0.608, 0.518)
const PANEL := Color(0.045, 0.05, 0.05, 0.97)
const PANEL_2 := Color(0.075, 0.078, 0.072, 0.98)
const PANEL_3 := Color(0.11, 0.105, 0.09, 0.98)
const BORDER := Color(0.55, 0.43, 0.24, 0.9)
const BORDER_SOFT := Color(0.55, 0.43, 0.24, 0.38)
const PERSIAN_DIGITS := {
	"0": "۰", "1": "۱", "2": "۲", "3": "۳", "4": "۴",
	"5": "۵", "6": "۶", "7": "۷", "8": "۸", "9": "۹",
}

var _catalog
var _provider: Callable
var _font_regular: Font
var _font_bold: Font
var _categories: Array = []
var _items: Array = []
var _cards: Dictionary = {}
var _tabs: Dictionary = {}
var _pages: Dictionary = {}
var _current_category: String = "walls"
var _tab_indicator: ColorRect
var _tab_wrap: Control
var _tab_bar: HBoxContainer
var _top_bar: PanelContainer
var _dock: PanelContainer
var _page_area: Control
var _notice: Label
var _debug_panel: PanelContainer
var _debug_speed_label: Label
var _debug_door_label: Label
var _debug_status_label: Label
var _debug_button: Button
var _sound_button: Button
var _money_label: Label
var _resource_labels: Dictionary = {}
var _widgets_built: bool = false
var _refresh_timer: float = 0.0
var _open_tween: Tween
var _tab_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	visible = false
	set_process(true)


func setup(catalog, provider: Callable) -> void:
	_catalog = catalog
	_provider = provider
	_categories = catalog.categories()
	_items = catalog.items()
	if not _widgets_built:
		_build_widgets()
		_widgets_built = true
	_select_category("walls", false)
	refresh()


func open() -> void:
	if not _widgets_built:
		return
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_main_visible(true)
	_debug_panel.visible = false
	refresh()
	_play_open_animation()
	_stagger_page(_pages[_current_category])
	grab_focus()


func close_instant() -> void:
	if _open_tween != null and _open_tween.is_valid():
		_open_tween.kill()
	visible = false
	_debug_panel.visible = false


func set_main_visible(value: bool) -> void:
	if _top_bar == null or _dock == null:
		return
	_top_bar.visible = value
	_dock.visible = value
	if not value:
		_debug_panel.visible = false
	elif value:
		refresh()


func refresh() -> void:
	if not _widgets_built:
		return
	_refresh_timer = 0.0
	for item in _items:
		_update_card(String(item["id"]), _state_for(String(item["id"])))
	_move_tab_indicator()


func set_header(money: int, wood: int, iron: int, stone: int, meat: int) -> void:
	if not _widgets_built:
		return
	if _money_label != null:
		_money_label.text = _format(money) + " تومان"
	for key in [["wood", wood], ["iron", iron], ["stone", stone], ["meat", meat]]:
		var label: Label = _resource_labels.get(String(key[0]))
		if label != null:
			label.text = _format(int(key[1]))


func set_notice(text: String, error: bool = false) -> void:
	if _notice == null:
		return
	_notice.text = text
	_notice.add_theme_color_override("font_color", RED if error else MUTED)
	_notice.visible = text != ""


func set_muted(value: bool) -> void:
	if _sound_button == null:
		return
	var icon := _sound_button.get_node_or_null("Icon") as BuildIcon
	if icon != null:
		icon.set_icon("mute" if value else "sound", RED if value else GOLD)
	_sound_button.tooltip_text = "صدا خاموش" if value else "صدا روشن"


func set_debug_speed(value: float) -> void:
	if _debug_speed_label != null:
		_debug_speed_label.text = "سرعت بازی: %s×" % _fa(_format_speed(value))


func set_debug_door_locked(locked: bool) -> void:
	if _debug_door_label != null:
		_debug_door_label.text = "در خانه: قفل" if locked else "در خانه: باز"


func set_debug_status(text: String) -> void:
	if _debug_status_label != null:
		_debug_status_label.text = text


func get_current_category() -> String:
	return _current_category


func get_visible_item_ids() -> Array:
	var out: Array = []
	for item in _items:
		if String(item["category"]) == _current_category:
			out.append(String(item["id"]))
	return out


func get_card_state(item_id: String) -> Dictionary:
	var entry: Dictionary = _cards.get(item_id, {})
	return entry.get("state", {})


func select_category(category_id: String, animate: bool = true) -> void:
	_select_category(category_id, animate)


func activate_item(item_id: String) -> void:
	_activate(item_id)


func _process(delta: float) -> void:
	if not visible or _dock == null or not _dock.visible:
		return
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = 0.35
		for item in _items:
			_update_card(String(item["id"]), _state_for(String(item["id"])))


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		if key == KEY_LEFT or key == KEY_A:
			_cycle_category(-1)
			accept_event()
		elif key == KEY_RIGHT or key == KEY_D:
			_cycle_category(1)
			accept_event()
		elif key == KEY_DOWN or key == KEY_S:
			_focus_first_card()
			accept_event()
		elif key == KEY_UP or key == KEY_W:
			_focus_active_tab()
			accept_event()


func _build_widgets() -> void:
	_font_regular = load("res://fonts/Vazirmatn-Regular.ttf") as Font
	_font_bold = load("res://fonts/Vazirmatn-Bold.ttf") as Font
	if _font_regular == null:
		_font_regular = ThemeDB.fallback_font
	if _font_bold == null:
		_font_bold = _font_regular
	_build_top_bar()
	_build_dock()
	_build_debug_panel()


func _build_top_bar() -> void:
	_top_bar = PanelContainer.new()
	_top_bar.name = "TopBar"
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.offset_left = 20.0
	_top_bar.offset_right = -20.0
	_top_bar.offset_top = 18.0
	_top_bar.offset_bottom = 88.0
	_top_bar.add_theme_stylebox_override("panel", _style(PANEL, BORDER_SOFT, 1, 12, 14, 10))
	add_child(_top_bar)
	var row := HBoxContainer.new()
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	_top_bar.add_child(row)

	var resume := _button("ادامه‌ی بازی  ▶", GOLD, Color(0.08, 0.06, 0.03), 15, 44)
	resume.custom_minimum_size = Vector2(168.0, 44.0)
	resume.pressed.connect(func() -> void:
		Sfx.play_click()
		resume_requested.emit()
	)
	row.add_child(resume)

	var title := _label("فرماندهی و ساخت", 22, GOLD_SOFT, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(title)

	var header_gap := Control.new()
	header_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(header_gap)

	_money_label = _label("۰ تومان", 15, GOLD, true)
	_money_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_make_chip("money", _money_label))

	for key in ["wood", "iron", "stone", "meat"]:
		var label := _label("۰", 14, INK, true)
		_resource_labels[key] = label
		row.add_child(_make_chip(key, label))

	row.add_child(_separator())
	_add_utility(row, "map", "نقشه‌ی تاکتیکی", "map")
	_add_utility(row, "laptop", "لپ‌تاپ و فروشگاه", "laptop")
	_add_utility(row, "save", "ذخیره", "save")
	_add_utility(row, "load", "بارگذاری", "load")
	_add_utility(row, "host", "میزبان شبکه — بازیکن دوم", "host")
	_add_utility(row, "join", "پیوستن به بازی شبکه", "join")
	_sound_button = _add_utility(row, "sound", "صدا", "sound")
	_debug_button = _add_utility(row, "gear", "ابزار دیباگ", "debug", false)
	_debug_button.pressed.connect(func() -> void:
		Sfx.play_click()
		_debug_panel.visible = not _debug_panel.visible
	)


func _build_dock() -> void:
	_dock = PanelContainer.new()
	_dock.name = "BuildDock"
	_dock.anchor_left = 0.0
	_dock.anchor_right = 1.0
	_dock.anchor_top = 1.0
	_dock.anchor_bottom = 1.0
	_dock.offset_left = 20.0
	_dock.offset_right = -20.0
	_dock.offset_top = -370.0
	_dock.offset_bottom = -16.0
	_dock.pivot_offset = Vector2(900.0, 350.0)
	_dock.add_theme_stylebox_override("panel", _style(PANEL, BORDER, 1, 16, 16, 12))
	add_child(_dock)
	var col := VBoxContainer.new()
	col.layout_direction = Control.LAYOUT_DIRECTION_RTL
	col.add_theme_constant_override("separation", 8)
	_dock.add_child(col)

	_tab_wrap = Control.new()
	_tab_wrap.custom_minimum_size = Vector2(0.0, 54.0)
	_tab_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_tab_wrap)
	_tab_wrap.resized.connect(_move_tab_indicator)
	_tab_bar = HBoxContainer.new()
	_tab_bar.layout_direction = Control.LAYOUT_DIRECTION_RTL
	_tab_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_tab_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tab_bar.add_theme_constant_override("separation", 8)
	_tab_bar.sort_children.connect(func() -> void: call_deferred("_move_tab_indicator"))
	_tab_wrap.add_child(_tab_bar)
	for category in _categories:
		var button := _make_tab(category)
		_tab_bar.add_child(button)
		_tabs[String(category["id"])] = button
	_tab_indicator = ColorRect.new()
	_tab_indicator.name = "TabIndicator"
	_tab_indicator.color = GOLD
	_tab_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tab_indicator.position = Vector2(0.0, 50.0)
	_tab_indicator.size = Vector2(120.0, 3.0)
	_tab_wrap.add_child(_tab_indicator)

	var page_frame := PanelContainer.new()
	page_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_frame.add_theme_stylebox_override("panel", _style(PANEL_2, BORDER_SOFT, 1, 12, 10, 8))
	col.add_child(page_frame)
	var grid := TextureRect.new()
	grid.name = "BlueprintGrid"
	grid.texture = _make_grid_texture()
	grid.stretch_mode = TextureRect.STRETCH_TILE
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.modulate = Color(1.0, 1.0, 1.0, 0.18)
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_frame.add_child(grid)
	_page_area = Control.new()
	_page_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_frame.add_child(_page_area)
	for category in _categories:
		var page := HBoxContainer.new()
		page.layout_direction = Control.LAYOUT_DIRECTION_RTL
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		page.add_theme_constant_override("separation", 12)
		page.alignment = BoxContainer.ALIGNMENT_CENTER
		page.mouse_filter = Control.MOUSE_FILTER_IGNORE
		page.visible = false
		_page_area.add_child(page)
		_pages[String(category["id"])] = page
		for item in _catalog.items_in(String(category["id"])):
			var card := _make_card(item)
			page.add_child(card)

	var footer := HBoxContainer.new()
	footer.layout_direction = Control.LAYOUT_DIRECTION_RTL
	footer.add_theme_constant_override("separation", 12)
	col.add_child(footer)
	_notice = _label("", 12, MUTED)
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	footer.add_child(_notice)
	var hint := _label("Esc ادامه  •  A/D تب  •  Enter انتخاب", 11, Color(MUTED.r, MUTED.g, MUTED.b, 0.8))
	footer.add_child(hint)


func _build_debug_panel() -> void:
	_debug_panel = PanelContainer.new()
	_debug_panel.name = "DebugPanel"
	_debug_panel.anchor_left = 1.0
	_debug_panel.anchor_right = 1.0
	_debug_panel.offset_left = -342.0
	_debug_panel.offset_right = -20.0
	_debug_panel.offset_top = 96.0
	_debug_panel.visible = false
	_debug_panel.add_theme_stylebox_override("panel", _style(PANEL, BORDER, 1, 12, 12, 10))
	add_child(_debug_panel)
	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 7)
	_debug_panel.add_child(box)
	var title := _label("ابزار دیباگ", 15, TEAL, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(title)
	_debug_speed_label = _label("سرعت بازی: ۱×", 12, INK)
	_debug_door_label = _label("در خانه: باز", 12, INK)
	_debug_status_label = _label("", 11, MUTED)
	for label in [_debug_speed_label, _debug_door_label, _debug_status_label]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		box.add_child(label)
	var actions := HBoxContainer.new()
	actions.layout_direction = Control.LAYOUT_DIRECTION_RTL
	actions.add_theme_constant_override("separation", 6)
	box.add_child(actions)
	var speed := _button("⏩ سرعت", PANEL_3, INK, 12, 32)
	speed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed.pressed.connect(func() -> void: utility_requested.emit("debug_speed"))
	actions.add_child(speed)
	var door := _button("🔒 درب", PANEL_3, INK, 12, 32)
	door.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	door.pressed.connect(func() -> void: utility_requested.emit("debug_door"))
	actions.add_child(door)
	var inside := _button("🏠 داخل", PANEL_3, INK, 12, 32)
	inside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inside.pressed.connect(func() -> void: utility_requested.emit("debug_inside"))
	actions.add_child(inside)


func _make_tab(category: Dictionary) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(164.0, 48.0)
	button.flat = false
	button.text = ""
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_stylebox_override("normal", _style(Color(0.1, 0.1, 0.09, 0.55), Color(0.4, 0.33, 0.2, 0.4), 1, 10, 10, 6))
	button.add_theme_stylebox_override("hover", _style(Color(0.16, 0.14, 0.1, 0.9), GOLD, 1, 10, 10, 6))
	button.add_theme_stylebox_override("pressed", _style(Color(0.2, 0.17, 0.1, 0.96), GOLD, 1.5, 10, 10, 6))
	button.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), GOLD, 1.5, 10, 10, 6))
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10.0
	row.offset_right = -10.0
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)
	var icon := BuildIconScript.new()
	icon.custom_minimum_size = Vector2(26.0, 26.0)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.set_icon(String(category["icon"]), GOLD)
	row.add_child(icon)
	var label := _label(String(category["title"]), 14, INK, true)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(label)
	button.tooltip_text = String(category.get("hint", ""))
	button.set_meta("icon", icon)
	button.set_meta("label", label)
	button.pressed.connect(func() -> void:
		Sfx.play_click()
		_select_category(String(category["id"]), true)
	)
	return button


func _make_card(item: Dictionary) -> Button:
	var card := Button.new()
	card.custom_minimum_size = Vector2(318.0, 198.0)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.text = ""
	card.focus_mode = Control.FOCUS_ALL
	card.clip_contents = true
	card.add_theme_stylebox_override("normal", _style(Color(0.075, 0.075, 0.068, 0.98), Color(0.4, 0.34, 0.23, 0.55), 1, 12, 0, 0))
	card.add_theme_stylebox_override("hover", _style(Color(0.11, 0.1, 0.08, 0.99), GOLD, 1.5, 12, 0, 0))
	card.add_theme_stylebox_override("pressed", _style(Color(0.14, 0.12, 0.08, 1.0), GOLD, 2, 12, 0, 0))
	card.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), GOLD, 1.5, 12, 0, 0))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.offset_left = 13.0
	margin.offset_right = -13.0
	margin.offset_top = 11.0
	margin.offset_bottom = -10.0
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)

	var top := HBoxContainer.new()
	top.layout_direction = Control.LAYOUT_DIRECTION_RTL
	top.add_theme_constant_override("separation", 9)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var icon := BuildIconScript.new()
	icon.custom_minimum_size = Vector2(52.0, 52.0)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.set_icon(String(item["icon"]), GOLD)
	top.add_child(icon)
	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 1)
	title_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(title_col)
	var title := _label(String(item["title"]), 16, INK, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	title_col.add_child(title)
	var status := _label("آماده", 11, GOLD)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	title_col.add_child(status)
	var badge_panel := PanelContainer.new()
	badge_panel.add_theme_stylebox_override("panel", _style(Color(0.2, 0.16, 0.08, 0.85), BORDER_SOFT, 1, 8, 7, 3))
	badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(badge_panel)
	var badge := _label("آماده", 10, GOLD_SOFT, true)
	badge_panel.add_child(badge)

	var desc := _label(String(item["description"]), 11, MUTED)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(0.0, 34.0)
	col.add_child(desc)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(spacer)

	var costs := HBoxContainer.new()
	costs.layout_direction = Control.LAYOUT_DIRECTION_RTL
	costs.add_theme_constant_override("separation", 5)
	costs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(costs)
	var cost_slots: Array[Dictionary] = []
	for i in 3:
		var slot := HBoxContainer.new()
		slot.add_theme_constant_override("separation", 3)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.visible = false
		var chip_icon := BuildIconScript.new()
		chip_icon.custom_minimum_size = Vector2(16.0, 16.0)
		chip_icon.show_disc = false
		slot.add_child(chip_icon)
		var chip_label := _label("", 11, INK)
		slot.add_child(chip_label)
		costs.add_child(slot)
		cost_slots.append({"node": slot, "icon": chip_icon, "label": chip_label})

	var progress := ProgressBar.new()
	progress.custom_minimum_size = Vector2(0.0, 6.0)
	progress.max_value = 100.0
	progress.show_percentage = false
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress.visible = false
	progress.add_theme_stylebox_override("background", _style(Color(0.02, 0.02, 0.02, 0.8), Color(0, 0, 0, 0), 0, 4, 0, 0))
	progress.add_theme_stylebox_override("fill", _style(GOLD, Color(0, 0, 0, 0), 0, 4, 0, 0))
	col.add_child(progress)

	var reason := _label("", 10, RED)
	reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reason.visible = false
	col.add_child(reason)

	card.pressed.connect(func() -> void: _activate(String(item["id"])))
	card.mouse_entered.connect(func() -> void: _hover_card(card, icon, true))
	card.mouse_exited.connect(func() -> void: _hover_card(card, icon, false))
	card.button_down.connect(func() -> void: _press_card(card, true))
	card.button_up.connect(func() -> void: _press_card(card, false))
	_cards[String(item["id"])] = {
		"node": card,
		"icon": icon,
		"title": title,
		"status": status,
		"badge_panel": badge_panel,
		"badge": badge,
		"desc": desc,
		"costs": cost_slots,
		"progress": progress,
		"reason": reason,
		"state": {},
	}
	return card


func _update_card(item_id: String, state: Dictionary) -> void:
	var entry: Dictionary = _cards.get(item_id, {})
	if entry.is_empty():
		return
	var enabled := bool(state.get("enabled", true))
	var status := String(state.get("status", "آماده"))
	var badge := String(state.get("badge", status))
	var tone := String(state.get("tone", "gold"))
	var reason := String(state.get("reason", ""))
	var progress := float(state.get("progress", -1.0))
	var detail := String(state.get("detail", ""))
	var costs: Array = state.get("costs", [])
	var color := _tone_color(tone)
	var card: Button = entry["node"]
	var icon: BuildIcon = entry["icon"]
	var status_label: Label = entry["status"]
	var badge_label: Label = entry["badge"]
	var desc: Label = entry["desc"]
	var progress_bar: ProgressBar = entry["progress"]
	var reason_label: Label = entry["reason"]
	var cost_slots: Array = entry["costs"]
	var badge_panel: PanelContainer = entry["badge_panel"]

	card.modulate = Color(1.0, 1.0, 1.0, 0.58 if not enabled else 1.0)
	card.tooltip_text = reason if not enabled else detail
	status_label.text = status
	status_label.add_theme_color_override("font_color", color)
	badge_label.text = badge
	badge_label.add_theme_color_override("font_color", color)
	badge_panel.add_theme_stylebox_override("panel", _style(Color(color.r * 0.16, color.g * 0.16, color.b * 0.16, 0.9), Color(color.r, color.g, color.b, 0.5), 1, 8, 7, 3))
	desc.text = detail if detail != "" else String(_catalog.get_item(item_id).get("description", desc.text))
	icon.set_icon(String(_catalog.get_item(item_id).get("icon", icon.icon_name)), color if enabled else MUTED)
	for i in cost_slots.size():
		var slot: Dictionary = cost_slots[i]
		var node: HBoxContainer = slot["node"]
		if i >= costs.size():
			node.visible = false
			continue
		var cost: Dictionary = costs[i]
		node.visible = true
		var ok := bool(cost.get("ok", true))
		var chip_icon: BuildIcon = slot["icon"]
		var chip_label: Label = slot["label"]
		chip_icon.set_icon(String(cost.get("icon", "stone")), color if ok else RED)
		chip_label.text = _format(int(cost.get("amount", 0))) + String(cost.get("suffix", ""))
		chip_label.add_theme_color_override("font_color", INK if ok else RED)
	if progress >= 0.0:
		progress_bar.visible = true
		progress_bar.value = clampf(progress, 0.0, 1.0) * 100.0
	else:
		progress_bar.visible = false
	if not enabled and reason != "":
		reason_label.visible = true
		reason_label.text = reason
	else:
		reason_label.visible = false
	entry["state"] = state
	_cards[item_id] = entry


func _state_for(item_id: String) -> Dictionary:
	var state: Dictionary = {}
	if _provider.is_valid():
		state = _provider.call(item_id)
	if typeof(state) != TYPE_DICTIONARY:
		state = {}
	if state.is_empty():
		state = {"enabled": true, "status": "آماده", "badge": "آماده", "tone": "gold", "costs": [], "progress": -1.0}
	return state


func _activate(item_id: String) -> void:
	var state := get_card_state(item_id)
	if state.is_empty():
		state = _state_for(item_id)
	if not bool(state.get("enabled", true)):
		var reason := String(state.get("reason", "این ساخت‌وساز در دسترس نیست."))
		blocked_requested.emit(reason)
		return
	Sfx.play_click()
	build_action_requested.emit(item_id)


func _select_category(category_id: String, animate: bool) -> void:
	if not _pages.has(category_id):
		return
	_current_category = category_id
	for key in _pages:
		var page: HBoxContainer = _pages[key]
		page.visible = key == category_id
	for key in _tabs:
		var tab: Button = _tabs[key]
		var active: bool = String(key) == category_id
		var icon: BuildIcon = tab.get_meta("icon")
		var label: Label = tab.get_meta("label")
		if icon != null:
			icon.set_icon(icon.icon_name, GOLD if active else MUTED)
		if label != null:
			label.add_theme_color_override("font_color", GOLD_SOFT if active else MUTED)
		tab.modulate = Color(1.0, 1.0, 1.0, 1.0 if active else 0.82)
	if animate:
		var page: HBoxContainer = _pages[category_id]
		_stagger_page(page)
		var tab: Button = _tabs[category_id]
		tab.pivot_offset = tab.size * 0.5
		var punch := create_tween()
		punch.tween_property(tab, "scale", Vector2(1.055, 1.055), 0.08)
		punch.tween_property(tab, "scale", Vector2.ONE, 0.14)
	_move_tab_indicator()
	call_deferred("_move_tab_indicator")


func _stagger_page(page: HBoxContainer) -> void:
	var delay := 0.0
	for child in page.get_children():
		var card := child as Button
		if card == null:
			continue
		var target := 1.0
		var card_id := _card_id_for_node(card)
		if card_id != "" and not bool(get_card_state(card_id).get("enabled", true)):
			target = 0.58
		card.modulate.a = 0.0
		var tween := create_tween()
		tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tween.tween_interval(delay)
		tween.tween_property(card, "modulate:a", target, 0.2)
		delay += 0.04


func _cycle_category(direction: int) -> void:
	var index := 0
	for i in _categories.size():
		if String(_categories[i]["id"]) == _current_category:
			index = i
			break
	index = posmod(index + direction, _categories.size())
	select_category(String(_categories[index]["id"]), true)


func _move_tab_indicator() -> void:
	if _tab_indicator == null or not _tabs.has(_current_category):
		return
	var button: Button = _tabs[_current_category]
	var x := button.get_global_rect().position.x - _tab_wrap.get_global_rect().position.x
	var width := button.size.x
	_tab_indicator.color = GOLD
	if _tab_tween != null and _tab_tween.is_valid():
		_tab_tween.kill()
	_tab_tween = create_tween()
	_tab_tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_tab_tween.tween_property(_tab_indicator, "position:x", x, 0.2)
	_tab_tween.parallel().tween_property(_tab_indicator, "size:x", width, 0.2)


func _focus_first_card() -> void:
	if _pages.is_empty():
		return
	var page: HBoxContainer = _pages.get(_current_category)
	if page == null or page.get_child_count() == 0:
		return
	var first: Button = page.get_child(0)
	first.grab_focus()


func _focus_active_tab() -> void:
	var tab: Button = _tabs.get(_current_category)
	if tab != null:
		tab.grab_focus()


func _hover_card(card: Button, icon: BuildIcon, entering: bool) -> void:
	if not bool(get_card_state(_card_id_for_node(card)).get("enabled", true)):
		return
	var tween := create_tween()
	tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(card, "scale", Vector2(1.018, 1.018) if entering else Vector2.ONE, 0.12)
	var icon_tween := create_tween()
	icon_tween.tween_property(icon, "scale", Vector2(1.08, 1.08) if entering else Vector2.ONE, 0.12)


func _press_card(card: Button, down: bool) -> void:
	var tween := create_tween()
	tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(card, "scale", Vector2(0.985, 0.985) if down else Vector2.ONE, 0.07)


func _card_id_for_node(card: Button) -> String:
	for id in _cards:
		if _cards[id]["node"] == card:
			return String(id)
	return ""


func _play_open_animation() -> void:
	if _open_tween != null and _open_tween.is_valid():
		_open_tween.kill()
	_top_bar.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_dock.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_dock.scale = Vector2(0.985, 0.965)
	_open_tween = create_tween()
	_open_tween.set_parallel(true)
	_open_tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_open_tween.tween_property(_top_bar, "modulate:a", 1.0, 0.18)
	_open_tween.tween_property(_dock, "modulate:a", 1.0, 0.24)
	_open_tween.tween_property(_dock, "scale", Vector2.ONE, 0.26)


func _add_utility(row: HBoxContainer, icon_id: String, tooltip: String, utility_id: String, connect_action: bool = true) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(40.0, 40.0)
	button.flat = false
	button.text = ""
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_stylebox_override("normal", _style(Color(0.11, 0.11, 0.1, 0.92), BORDER_SOFT, 1, 9, 0, 0))
	button.add_theme_stylebox_override("hover", _style(Color(0.19, 0.16, 0.1, 0.98), GOLD, 1, 9, 0, 0))
	button.add_theme_stylebox_override("pressed", _style(Color(0.24, 0.19, 0.1, 1.0), GOLD, 1.5, 9, 0, 0))
	button.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), GOLD, 1.5, 9, 0, 0))
	var icon := BuildIconScript.new()
	icon.name = "Icon"
	icon.custom_minimum_size = Vector2(22.0, 22.0)
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 9.0
	icon.offset_right = -9.0
	icon.offset_top = 9.0
	icon.offset_bottom = -9.0
	icon.set_icon(icon_id, GOLD if utility_id != "debug" else TEAL)
	button.add_child(icon)
	if connect_action:
		button.pressed.connect(func() -> void:
			Sfx.play_click()
			utility_requested.emit(utility_id)
		)
	row.add_child(button)
	return button


func _make_chip(icon_id: String, label: Label) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.09, 0.075, 0.9), BORDER_SOFT, 1, 8, 7, 3))
	var row := HBoxContainer.new()
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var icon := BuildIconScript.new()
	icon.custom_minimum_size = Vector2(15.0, 15.0)
	icon.show_disc = false
	icon.set_icon(icon_id, GOLD if icon_id == "money" else TEAL)
	row.add_child(icon)
	row.add_child(label)
	return panel


func _label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", _font_bold if bold else _font_regular)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.015, 0.9))
	label.add_theme_constant_override("outline_size", maxi(3, size / 6))
	label.text_direction = Control.TEXT_DIRECTION_RTL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _button(text: String, bg: Color, fg: Color, font_size: int, height: int) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0.0, float(height))
	button.add_theme_font_override("font", _font_bold)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", fg)
	button.add_theme_color_override("font_hover_color", fg)
	button.add_theme_color_override("font_pressed_color", fg)
	button.add_theme_stylebox_override("normal", _style(bg, BORDER, 1, 9, 10, 4))
	button.add_theme_stylebox_override("hover", _style(bg.lightened(0.1), GOLD, 1.2, 9, 10, 4))
	button.add_theme_stylebox_override("pressed", _style(bg.darkened(0.08), GOLD, 1.5, 9, 10, 4))
	button.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), GOLD, 1.5, 9, 10, 4))
	return button


func _style(bg: Color, border: Color, width: int, radius: int, margin_h: int, margin_v: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = float(margin_h)
	style.content_margin_right = float(margin_h)
	style.content_margin_top = float(margin_v)
	style.content_margin_bottom = float(margin_v)
	return style


func _tone_color(tone: String) -> Color:
	match tone:
		"green":
			return GREEN
		"teal":
			return TEAL
		"red":
			return RED
		"muted":
			return MUTED
		_:
			return GOLD


func _make_grid_texture() -> ImageTexture:
	var img := Image.create_empty(48, 48, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for i in 48:
		img.set_pixel(i, 0, Color(0.55, 0.43, 0.24, 0.18))
		img.set_pixel(0, i, Color(0.55, 0.43, 0.24, 0.18))
	img.set_pixel(24, 24, Color(0.55, 0.43, 0.24, 0.22))
	return ImageTexture.create_from_image(img)


func _separator() -> Control:
	var sep := Control.new()
	sep.custom_minimum_size = Vector2(1.0, 26.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line := ColorRect.new()
	line.color = BORDER_SOFT
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_top = 4.0
	line.offset_bottom = -4.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sep.add_child(line)
	return sep


func _format(value: int) -> String:
	var raw := str(absi(value))
	var out := ""
	var count := 0
	for i in range(raw.length() - 1, -1, -1):
		out = raw[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "٬" + out
	if value < 0:
		out = "-" + out
	return _fa(out)


func _format_speed(value: float) -> String:
	if absf(value - roundf(value)) < 0.01:
		return str(roundi(value))
	return "%.1f" % value


func _fa(value: String) -> String:
	var out := ""
	for character in value:
		out += String(PERSIAN_DIGITS.get(character, character))
	return out
