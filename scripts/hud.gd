class_name GameHUD
extends CanvasLayer

const LaptopShopScript := preload("res://scripts/laptop_ui.gd")
const TacticalMapScript := preload("res://scripts/tactical_map.gd")
const BuildMenuScript := preload("res://scripts/build_menu.gd")
const BuildCatalogScript := preload("res://scripts/build_catalog.gd")

signal resume_requested
signal mine_build_requested
signal stone_mine_build_requested
signal warehouse_build_requested
signal save_requested
signal load_requested
signal mute_toggled
signal debug_speed_cycle_requested
signal debug_npc_inside_requested
signal debug_door_lock_requested
signal wall_panel_requested
signal wall_plan_requested(tier: int)
signal wall_assign_requested
signal wall_pause_requested
signal wall_cancel_requested
signal wall_next_project_requested
signal cold_storage_build_requested
signal build_action_requested(item_id: String)
signal net_host_requested
signal net_join_requested(address: String, port: int)

const PERSIAN_DIGITS := {
	"0": "۰", "1": "۱", "2": "۲", "3": "۳", "4": "۴",
	"5": "۵", "6": "۶", "7": "۷", "8": "۸", "9": "۹",
}

var _root: Control
var _score_label: Label
var _kills_label: Label
var _wood_label: Label
var _iron_label: Label
var _stone_label: Label
var _meat_label: Label
var _cold_label: Label
var _money_label: Label
var _clock_label: Label
var _mine_label: Label
var _stone_mine_label: Label
var _warehouse_label: Label
var _prompt_panel: PanelContainer
var _prompt_label: Label
var _npc_panel: PanelContainer
var _npc_title: Label
var _npc_body: Label
var _action_panel: PanelContainer
var _action_label: Label
var _action_bar: ProgressBar
var _action_fill: StyleBoxFlat
var _warning: Label
var _toast: Label
var _toast_tween: Tween
var _persistent_warning: String = ""
var _reticle: Control
var _overlay: Control
var _overlay_title: Label
var _overlay_body: Label
var _overlay_hint: Label
var _pause_ui: Control
var _build_menu
var _net_join_panel: PanelContainer
var _net_join_address: LineEdit
var _net_join_port: LineEdit
var _right_panel: PanelContainer
var _pause_card: PanelContainer # legacy probe: always null; the build dock replaced it
var _wall_panel: PanelContainer
var _wall_info: Label
var _wall_pause_btn: Button
var _mine_panel: PanelContainer
var _mine_panel_info: Label
var _mine_build_btn: Button
var _mute_label: Label
var _minimap_panel: PanelContainer
var _minimap
var _tank_panel: PanelContainer
var _tank_bar: ProgressBar
var _tank_fill: StyleBoxFlat
var _tank_value_label: Label
var _tank_state_label: Label
var _tank_bar_requested: bool = false
var _heli_panel: PanelContainer
var _heli_title_label: Label
var _heli_speed_label: Label
var _heli_altitude_label: Label
var _heli_vertical_label: Label
var _heli_state_label: Label
var _heli_bar: ProgressBar
var _heli_fill: StyleBoxFlat
var _heli_value_label: Label
var _heli_requested: bool = false
var _map_panel: PanelContainer
var _strategic_map
var _map_markers: Array[Vector3] = []
var _main_ref
var _vignette_mat: ShaderMaterial
var _damage: float = 0.0
var _heat_overheated: bool = false
var _wood_cached: int = 0
var _iron_cached: int = 0
var _wood_total_cached: int = 0
var _iron_total_cached: int = 0
var _stone_total_cached: int = 0
var _meat_total_cached: int = 0
var _money_cached: int = 0
var _mine_state_cached: int = 0
var _font_regular: Font
var _font_bold: Font
var _laptop


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS

	_font_regular = load("res://fonts/Vazirmatn-Regular.ttf") as Font
	_font_bold = load("res://fonts/Vazirmatn-Bold.ttf") as Font
	if _font_regular == null:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Vazirmatn", "Vazir", "Segoe UI", "Tahoma"])
		sys.allow_system_fallback = true
		_font_regular = sys
	if _font_bold == null:
		_font_bold = _font_regular

	var theme := Theme.new()
	theme.default_font = _font_regular
	theme.default_font_size = 16
	_root = Control.new()
	_root.name = "HUDRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = theme
	add_child(_root)

	_build_vignette()
	_build_right_panel()
	_build_minimap()
	_build_tank_bar()
	_build_heli_flight_bar()
	_build_warning()
	_build_toast()
	_build_prompt()
	_build_npc_dialogue()
	_build_action_bar()
	_build_reticle()
	_build_overlay()
	_build_pause_ui()

	set_stats(0, 0)
	set_resources(0, 0, 0)
	set_money(0)
	set_gun_health(100.0)
	set_player_health(100.0)
	set_heat(0.0, false)


func _build_vignette() -> void:
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = load("res://scripts/vignette.gdshader")
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = _vignette_mat
	_root.add_child(rect)


func _build_right_panel() -> void:
	var panel := _make_panel()
	_right_panel = panel
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -344.0
	panel.offset_right = -22.0
	panel.offset_top = 294.0
	_root.add_child(panel)

	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	var title := _make_label("پدافند صحرایی ZPU-4", 20, Color(1.0, 0.86, 0.55), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(title)

	_clock_label = _make_label("روز ۱  •  ساعت ۱۶:۳۰", 15, Color(0.82, 0.88, 1.0))
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_clock_label)

	_wood_label = _make_label("🪵  ۰", 17, Color(0.9, 0.82, 0.62))
	_wood_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_wood_label)

	_iron_label = _make_label("⛓️  ۰", 17, Color(0.82, 0.88, 0.94))
	_iron_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_iron_label)

	_stone_label = _make_label("🪨  ۰", 17, Color(0.86, 0.82, 0.72))
	_stone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_stone_label)

	_meat_label = _make_label("🥩  ۰", 17, Color(0.95, 0.72, 0.68))
	_meat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_meat_label)

	_cold_label = _make_label("🧊 سردخانه: ساخته نشده", 12, Color(0.72, 0.86, 0.86))
	_cold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_cold_label)

	_money_label = _make_label("کیف پول  ۰ تومان", 15, Color(0.96, 0.84, 0.52))
	_money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_money_label)

	_mine_label = _make_label("B ساخت معدن آهن (۸۰ چوب)", 13, Color(0.75, 0.82, 0.78))
	_mine_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_mine_label)

	_stone_mine_label = _make_label("N ساخت معدن سنگ", 13, Color(0.84, 0.82, 0.78))
	_stone_mine_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_stone_mine_label)

	_warehouse_label = _make_label("انبارها  ۰  •  V ساخت کف انبار (رایگان)", 13, Color(0.78, 0.9, 0.8))
	_warehouse_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_warehouse_label)

	_mute_label = _make_label("", 13, Color(1.0, 0.62, 0.4))
	_mute_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_mute_label)


func _build_minimap() -> void:
	_minimap_panel = _make_panel(0.72)
	_minimap_panel.anchor_left = 1.0
	_minimap_panel.anchor_right = 1.0
	_minimap_panel.offset_left = -268.0
	_minimap_panel.offset_right = -22.0
	_minimap_panel.offset_top = 20.0
	_minimap_panel.offset_bottom = 278.0
	_minimap_panel.visible = false
	_root.add_child(_minimap_panel)

	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 4)
	_minimap_panel.add_child(box)

	var head := HBoxContainer.new()
	head.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_child(head)
	var title := _make_label("نقشه‌ی عملیات", 14, Color(1.0, 0.86, 0.55), true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(title)
	var live := _make_label("زنده", 11, Color(0.6, 0.86, 0.65))
	head.add_child(live)

	_minimap = TacticalMapScript.new()
	_minimap.custom_minimum_size = Vector2(210.0, 210.0)
	_minimap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_minimap.set_mode(0)
	box.add_child(_minimap)


func _build_tank_bar() -> void:
	_tank_panel = _make_panel(0.82)
	_tank_panel.anchor_left = 0.5
	_tank_panel.anchor_right = 0.5
	_tank_panel.anchor_top = 1.0
	_tank_panel.anchor_bottom = 1.0
	_tank_panel.offset_left = -215.0
	_tank_panel.offset_right = 215.0
	_tank_panel.offset_top = -224.0
	_tank_panel.offset_bottom = -166.0
	_tank_panel.visible = false
	_tank_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tank_panel)

	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 5)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tank_panel.add_child(box)

	var head := HBoxContainer.new()
	head.layout_direction = Control.LAYOUT_DIRECTION_RTL
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	var title := _make_label("🛡️ تانک کرار", 15, Color(1.0, 0.87, 0.56), true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(title)
	_tank_state_label = _make_label("زره", 11, Color(0.82, 0.86, 0.8))
	head.add_child(_tank_state_label)
	_tank_value_label = _make_label("٪۱۰۰", 14, Color(0.78, 0.94, 0.78), true)
	head.add_child(_tank_value_label)

	_tank_bar = ProgressBar.new()
	_tank_bar.custom_minimum_size = Vector2(406.0, 13.0)
	_tank_bar.min_value = 0.0
	_tank_bar.max_value = 500.0
	_tank_bar.value = 500.0
	_tank_bar.show_percentage = false
	_tank_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.03, 0.03, 0.88)
	bg.set_corner_radius_all(6)
	_tank_fill = StyleBoxFlat.new()
	_tank_fill.bg_color = Color.html("#5fd48a")
	_tank_fill.set_corner_radius_all(6)
	_tank_bar.add_theme_stylebox_override("background", bg)
	_tank_bar.add_theme_stylebox_override("fill", _tank_fill)
	_tank_bar.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_tank_bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	box.add_child(_tank_bar)


## Tank armour line: shown while driving or standing next to the tank. The
## fill colour runs green -> amber -> red and the label shows the percentage.
func set_tank_health(visible_value: bool, value: float, maximum: float = 500.0) -> void:
	_tank_bar_requested = visible_value
	if _tank_bar == null:
		return
	var max_value := maxf(maximum, 1.0)
	var clamped := clampf(value, 0.0, max_value)
	_tank_bar.max_value = max_value
	_tank_bar.value = clamped
	var ratio := clamped / max_value
	if _tank_value_label != null:
		_tank_value_label.text = "٪" + _fa(str(roundi(ratio * 100.0)))
	if _tank_state_label != null:
		if clamped <= 0.0:
			_tank_state_label.text = "از کار افتاده"
		elif ratio < 0.25:
			_tank_state_label.text = "بحرانی"
		elif ratio < 0.55:
			_tank_state_label.text = "آسیب‌دیده"
		else:
			_tank_state_label.text = "زره"
	if _tank_fill != null:
		if ratio > 0.55:
			_tank_fill.bg_color = Color.html("#5fd48a")
		elif ratio > 0.25:
			_tank_fill.bg_color = Color.html("#e8b94f")
		else:
			_tank_fill.bg_color = Color.html("#e0604a")
	_refresh_tank_bar_visibility()


func _refresh_tank_bar_visibility() -> void:
	if _tank_panel == null:
		return
	var blocked := false
	if _pause_ui != null and _pause_ui.visible:
		blocked = true
	if is_laptop_open():
		blocked = true
	_tank_panel.visible = _tank_bar_requested and not blocked


func _build_heli_flight_bar() -> void:
	_heli_panel = _make_panel(0.82)
	_heli_panel.anchor_left = 0.5
	_heli_panel.anchor_right = 0.5
	_heli_panel.anchor_top = 1.0
	_heli_panel.anchor_bottom = 1.0
	_heli_panel.offset_left = -250.0
	_heli_panel.offset_right = 250.0
	_heli_panel.offset_top = -250.0
	_heli_panel.offset_bottom = -166.0
	_heli_panel.visible = false
	_heli_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_heli_panel)

	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 3)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heli_panel.add_child(box)

	var head := HBoxContainer.new()
	head.layout_direction = Control.LAYOUT_DIRECTION_RTL
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	_heli_title_label = _make_label("پرواز هلیکوپتر", 15, Color(0.55, 0.87, 1.0), true)
	_heli_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heli_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(_heli_title_label)
	_heli_value_label = _make_label("٪۱۰۰", 14, Color(0.78, 0.94, 0.78), true)
	head.add_child(_heli_value_label)

	var row := HBoxContainer.new()
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	_heli_speed_label = _make_label("سرعت ۰", 12, Color(0.9, 0.92, 0.84))
	row.add_child(_heli_speed_label)
	_heli_altitude_label = _make_label("ارتفاع ۰", 12, Color(0.9, 0.92, 0.84))
	row.add_child(_heli_altitude_label)
	_heli_vertical_label = _make_label("عمودی ۰", 12, Color(0.9, 0.92, 0.84))
	row.add_child(_heli_vertical_label)

	_heli_bar = ProgressBar.new()
	_heli_bar.custom_minimum_size = Vector2(466.0, 11.0)
	_heli_bar.min_value = 0.0
	_heli_bar.max_value = 100.0
	_heli_bar.value = 100.0
	_heli_bar.show_percentage = false
	_heli_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var heli_bg := StyleBoxFlat.new()
	heli_bg.bg_color = Color(0.03, 0.03, 0.03, 0.88)
	heli_bg.set_corner_radius_all(5)
	_heli_fill = StyleBoxFlat.new()
	_heli_fill.bg_color = Color.html("#5fd4c8")
	_heli_fill.set_corner_radius_all(5)
	_heli_bar.add_theme_stylebox_override("background", heli_bg)
	_heli_bar.add_theme_stylebox_override("fill", _heli_fill)
	_heli_bar.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_heli_bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	box.add_child(_heli_bar)

	_heli_state_label = _make_label("آماده‌ی پرواز", 11, Color(0.82, 0.88, 0.86))
	_heli_state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_heli_state_label)


## Heli flight strip: shown only while piloting. Speed is m/s, altitude is
## metres above the landing surface, vertical speed is m/s (negative = sink).
func set_heli_flight(visible_value: bool, health: float = 100.0, speed: float = 0.0, vertical_speed: float = 0.0, clearance: float = 0.0, hover_on: bool = false, camera_mode: int = 0, light_on: bool = true, boosting: bool = false, vrs_active: bool = false, ground_effect: float = 0.0, etl: float = 0.0) -> void:
	_heli_requested = visible_value
	if _heli_panel == null:
		return
	var clamped_health := clampf(health, 0.0, 100.0)
	if _heli_bar != null:
		_heli_bar.value = clamped_health
	if _heli_value_label != null:
		_heli_value_label.text = "٪" + _fa(str(roundi(clamped_health)))
	if _heli_fill != null:
		if clamped_health > 55.0:
			_heli_fill.bg_color = Color.html("#5fd4c8")
		elif clamped_health > 25.0:
			_heli_fill.bg_color = Color.html("#e8b94f")
		else:
			_heli_fill.bg_color = Color.html("#e0604a")
	if _heli_speed_label != null:
		_heli_speed_label.text = "سرعت " + _fa(str(roundi(speed))) + " م/ث"
	if _heli_altitude_label != null:
		_heli_altitude_label.text = "ارتفاع " + _fa(str(roundi(clearance))) + " م"
	if _heli_vertical_label != null:
		var sign := "+" if vertical_speed > 0.05 else ""
		_heli_vertical_label.text = "عمودی " + sign + _fa(str(roundi(vertical_speed))) + " م/ث"
	if _heli_state_label != null:
		var parts: Array[String] = []
		if vrs_active:
			parts.append("⚠ گرداب روتور (VRS)")
		if boosting:
			parts.append("بوست روشن")
		if hover_on:
			parts.append("هاور")
		if ground_effect > 0.25:
			parts.append("اثر زمینی")
		if etl > 0.45:
			parts.append("لیفت انتقالی")
		parts.append("دوربین " + ["تعقیب", "نزدیک", "سینمایی"][clampi(camera_mode, 0, 2)])
		parts.append("نور " + ("روشن" if light_on else "خاموش"))
		if clamped_health <= 0.0:
			parts = ["در حال سقوط"]
		_heli_state_label.text = "  •  ".join(parts)
	_refresh_heli_bar_visibility()


func _refresh_heli_bar_visibility() -> void:
	if _heli_panel == null:
		return
	var blocked := false
	if _pause_ui != null and _pause_ui.visible:
		blocked = true
	if is_laptop_open():
		blocked = true
	_heli_panel.visible = _heli_requested and not blocked


func _build_warning() -> void:
	_warning = _make_label("", 24, Color(1.0, 0.42, 0.28))
	_warning.anchor_left = 0.5
	_warning.anchor_right = 0.5
	_warning.anchor_top = 0.0
	_warning.anchor_bottom = 0.0
	_warning.offset_left = -400.0
	_warning.offset_right = 400.0
	_warning.offset_top = 128.0
	_warning.offset_bottom = 168.0
	_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning.visible = false
	_root.add_child(_warning)


func _build_toast() -> void:
	_toast = _make_label("", 21, Color(1.0, 0.9, 0.72))
	_toast.anchor_left = 0.5
	_toast.anchor_right = 0.5
	_toast.anchor_top = 0.0
	_toast.anchor_bottom = 0.0
	_toast.offset_left = -500.0
	_toast.offset_right = 500.0
	_toast.offset_top = 176.0
	_toast.offset_bottom = 220.0
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast.visible = false
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toast)


func _build_prompt() -> void:
	_prompt_panel = _make_panel(0.72)
	_prompt_panel.anchor_left = 0.0
	_prompt_panel.anchor_right = 0.0
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = 24.0
	_prompt_panel.offset_right = 664.0
	_prompt_panel.offset_top = -98.0
	_prompt_panel.offset_bottom = -32.0
	_prompt_panel.visible = false
	_root.add_child(_prompt_panel)

	_prompt_label = _make_label("", 19, Color(1.0, 0.91, 0.76))
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_panel.add_child(_prompt_label)


func _build_npc_dialogue() -> void:
	_npc_panel = _make_panel(0.84)
	_npc_panel.anchor_left = 0.5
	_npc_panel.anchor_right = 0.5
	_npc_panel.anchor_top = 1.0
	_npc_panel.anchor_bottom = 1.0
	_npc_panel.offset_left = -470.0
	_npc_panel.offset_right = 470.0
	_npc_panel.offset_top = -420.0
	_npc_panel.offset_bottom = -172.0
	_npc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_npc_panel.visible = false
	_root.add_child(_npc_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_npc_panel.add_child(box)
	_npc_title = _make_label("", 18, Color(1.0, 0.86, 0.52), true)
	_npc_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_npc_title)
	_npc_body = _make_label("", 15, Color(0.93, 0.93, 0.88))
	_npc_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_npc_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_npc_body.custom_minimum_size = Vector2(0.0, 150.0)
	box.add_child(_npc_body)


func show_npc_dialogue(npc_name: String, body: String) -> void:
	if _npc_panel == null:
		return
	_npc_title.text = "💬  گفتگو با " + npc_name
	_npc_body.text = body
	_npc_panel.visible = true


func set_npc_dialogue_body(body: String) -> void:
	if _npc_body != null:
		_npc_body.text = body


func hide_npc_dialogue() -> void:
	if _npc_panel != null:
		_npc_panel.visible = false


func _build_action_bar() -> void:
	_action_panel = _make_panel(0.76)
	_action_panel.anchor_left = 0.5
	_action_panel.anchor_right = 0.5
	_action_panel.anchor_top = 1.0
	_action_panel.anchor_bottom = 1.0
	_action_panel.offset_left = -180.0
	_action_panel.offset_right = 180.0
	_action_panel.offset_top = -152.0
	_action_panel.offset_bottom = -96.0
	_action_panel.visible = false
	_root.add_child(_action_panel)

	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 6)
	_action_panel.add_child(box)

	_action_label = _make_label("", 15, Color(1.0, 0.92, 0.76), true)
	_action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_action_label)

	_action_bar = ProgressBar.new()
	_action_bar.custom_minimum_size = Vector2(316.0, 10.0)
	_action_bar.max_value = 100.0
	_action_bar.value = 0.0
	_action_bar.show_percentage = false
	_action_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.03, 0.03, 0.85)
	bg.set_corner_radius_all(5)
	_action_fill = StyleBoxFlat.new()
	_action_fill.bg_color = Color(1.0, 0.74, 0.34)
	_action_fill.set_corner_radius_all(5)
	_action_bar.add_theme_stylebox_override("background", bg)
	_action_bar.add_theme_stylebox_override("fill", _action_fill)
	_action_bar.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_action_bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	box.add_child(_action_bar)


func _build_reticle() -> void:
	_reticle = Control.new()
	_reticle.size = Vector2(52.0, 52.0)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.visible = false
	_root.add_child(_reticle)

	var color := Color(1.0, 0.93, 0.75, 0.95)
	var shadow := Color(0.0, 0.0, 0.0, 0.55)

	var pieces := [
		[Rect2(25.0, 2.0, 2.0, 12.0), color],
		[Rect2(25.0, 38.0, 2.0, 12.0), color],
		[Rect2(2.0, 25.0, 12.0, 2.0), color],
		[Rect2(38.0, 25.0, 12.0, 2.0), color],
		[Rect2(23.0, 23.0, 6.0, 6.0), Color(1.0, 0.5, 0.25, 0.95)],
	]
	for piece in pieces:
		var back := ColorRect.new()
		back.color = shadow
		back.position = (piece[0] as Rect2).position + Vector2(-1, -1)
		back.size = (piece[0] as Rect2).size + Vector2(2, 2)
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reticle.add_child(back)

		var rect := ColorRect.new()
		rect.color = piece[1]
		rect.position = (piece[0] as Rect2).position
		rect.size = (piece[0] as Rect2).size
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reticle.add_child(rect)


func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_overlay)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.035, 0.03, 0.62)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(backdrop)

	var center := VBoxContainer.new()
	center.anchor_left = 0.5
	center.anchor_right = 0.5
	center.anchor_top = 0.5
	center.anchor_bottom = 0.5
	center.offset_left = -520.0
	center.offset_right = 520.0
	center.offset_top = -280.0
	center.offset_bottom = 280.0
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 18)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.layout_direction = Control.LAYOUT_DIRECTION_RTL
	_overlay.add_child(center)

	_overlay_title = _make_label("", 62, Color(1.0, 0.87, 0.58), true)
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_overlay_title)

	_overlay_body = _make_label("", 18, Color(0.94, 0.92, 0.87))
	_overlay_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	center.add_child(_overlay_body)

	_overlay_hint = _make_label("", 22, Color(1.0, 0.72, 0.35), true)
	_overlay_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_overlay_hint)

	var pulse := create_tween().set_loops()
	pulse.tween_property(_overlay_hint, "modulate:a", 0.35, 1.1)
	pulse.tween_property(_overlay_hint, "modulate:a", 1.0, 1.1)


func _make_panel(alpha: float = 0.55) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.045, alpha)
	style.set_corner_radius_all(12)
	style.border_color = Color(1.0, 0.8, 0.5, 0.14)
	style.set_border_width_all(1)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	style.shadow_color = Color(0, 0, 0, 0.3)
	style.shadow_size = 8
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _make_label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	if bold and _font_bold != null:
		label.add_theme_font_override("font", _font_bold)
	elif _font_regular != null:
		label.add_theme_font_override("font", _font_regular)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.02, 0.85))
	label.add_theme_constant_override("outline_size", maxi(4, size / 5))
	label.text_direction = Control.TEXT_DIRECTION_RTL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _fa(value: String) -> String:
	var out := ""
	for character in value:
		out += PERSIAN_DIGITS.get(character, character)
	return out


func set_gun_health(_value: float) -> void:
	## The health bars are intentionally gone; damage still drives gameplay and
	## the vignette warning. The minimap occupies their old HUD priority.
	pass


func set_heat(_value: float, overheated: bool) -> void:
	_heat_overheated = overheated
	_refresh_warning()


func set_player_health(_value: float) -> void:
	pass


func set_stats(_score: int, _kills: int) -> void:
	## Score and kills are intentionally not shown in the right resource panel.
	pass


func set_resources(wood: int, iron: int, _stone: int = 0) -> void:
	_wood_cached = wood
	_iron_cached = iron
	_refresh_mine_panel()


func set_resource_totals(wood: int, iron: int, stone: int, meat: int = 0) -> void:
	## Stronghold-style resource bar: one icon and one aggregate stock number.
	_wood_total_cached = wood
	_iron_total_cached = iron
	_stone_total_cached = stone
	_meat_total_cached = meat
	if _wood_label != null:
		_wood_label.text = "🪵  " + format_number(wood)
	if _iron_label != null:
		_iron_label.text = "⛓️  " + format_number(iron)
	if _stone_label != null:
		_stone_label.text = "🪨  " + format_number(stone)
	if _meat_label != null:
		_meat_label.text = "🥩  " + format_number(meat)
	_refresh_mine_panel()
	_refresh_build_header()


func set_cold_storage_status(text: String) -> void:
	if _cold_label != null:
		_cold_label.text = "🧊 " + text


func set_mine_state(state_idx: int) -> void:
	_mine_state_cached = state_idx
	_refresh_mine_panel()


func set_mine_status(text: String) -> void:
	if _mine_label != null:
		_mine_label.text = text


func set_stone_mine_status(text: String) -> void:
	if _stone_mine_label != null:
		_stone_mine_label.text = text


func set_warehouse_count(count: int) -> void:
	if _warehouse_label != null:
		_warehouse_label.text = "انبارها  " + _fa(str(count)) + "  •  V ساخت کف انبار (رایگان)"


func set_warehouse_status(text: String) -> void:
	if _warehouse_label != null:
		_warehouse_label.text = text


func set_money(value: int) -> void:
	_money_cached = value
	if _money_label != null:
		_money_label.text = "کیف پول  " + format_money(value) + " تومان"
	_refresh_build_header()


func set_clock(hour: int, minute: int, day: int) -> void:
	if _clock_label == null:
		return
	_clock_label.text = "روز " + _fa(str(maxi(1, day))) + "  •  ساعت " + _fa("%02d:%02d" % [hour, minute])


func set_debug_speed(value: float) -> void:
	if _build_menu != null:
		_build_menu.set_debug_speed(value)


func set_debug_status(text: String) -> void:
	if _build_menu != null:
		_build_menu.set_debug_status(text)


func set_debug_door_locked(locked: bool) -> void:
	if _build_menu != null:
		_build_menu.set_debug_door_locked(locked)


func set_save_status(text: String, error: bool = false) -> void:
	if _build_menu != null:
		_build_menu.set_notice(text, error)


func format_number(value: int) -> String:
	var raw := str(absi(value))
	var grouped := ""
	var count := 0
	for i in range(raw.length() - 1, -1, -1):
		grouped = raw.substr(i, 1) + grouped
		count += 1
		if count % 3 == 0 and i > 0:
			grouped = "٬" + grouped
	return _fa(grouped)


func format_money(value: int) -> String:
	return format_number(value)


func get_font_regular() -> Font:
	return _font_regular


func get_font_bold() -> Font:
	return _font_bold


func setup_laptop(main_ref: Node) -> void:
	if _laptop != null:
		return
	_laptop = LaptopShopScript.new()
	_laptop.name = "LaptopShop"
	_root.add_child(_laptop)
	_laptop.setup(main_ref, self)
	_laptop.closed.connect(_on_laptop_closed)


func open_laptop() -> void:
	if _laptop == null:
		return
	_laptop.open()
	if _pause_ui != null:
		_pause_ui.visible = false
	if _minimap_panel != null:
		_minimap_panel.visible = false
	if _right_panel != null:
		_right_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_laptop() -> void:
	if _laptop != null:
		_laptop.close_silent()
	if _pause_ui != null:
		_pause_ui.visible = true
	if _build_menu != null:
		_build_menu.set_main_visible(true)


func is_laptop_open() -> bool:
	return _laptop != null and _laptop.visible


func refresh_laptop() -> void:
	if _laptop != null:
		_laptop.refresh()


func _on_laptop_closed() -> void:
	close_laptop()


func set_action_progress(active: bool, title: String = "", progress: float = 0.0, fill_color: Color = Color(1.0, 0.74, 0.34)) -> void:
	if _action_panel == null:
		return
	_action_panel.visible = active
	if active:
		_action_label.text = title
		_action_bar.value = clampf(progress * 100.0, 0.0, 100.0)
		_action_fill.bg_color = fill_color


func set_prompt(text: String) -> void:
	_prompt_label.text = text
	_prompt_panel.visible = text != ""


func set_persistent_warning(text: String) -> void:
	_persistent_warning = text
	_refresh_warning()


func show_toast(text: String, duration: float = 2.8) -> void:
	if _toast == null:
		return
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.text = text
	_toast.visible = true
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(duration)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.45)
	_toast_tween.tween_callback(_toast.hide)


func _refresh_warning() -> void:
	if _heat_overheated:
		_warning.text = "اضافه‌گرما — تا خنک شدن صبر کنید"
		_warning.visible = true
	elif _persistent_warning != "":
		_warning.text = _persistent_warning
		_warning.visible = true
	else:
		_warning.visible = false


func set_crosshair(visible_value: bool) -> void:
	_reticle.visible = visible_value


func set_reticle_position(screen_position: Vector2) -> void:
	_reticle.position = screen_position - _reticle.size * 0.5


func set_muted(value: bool) -> void:
	if _mute_label != null:
		_mute_label.text = "صدا قطع است" if value else ""
	if _build_menu != null:
		_build_menu.set_muted(value)


func flash_damage() -> void:
	_damage = minf(1.0, _damage + 0.5)


func _build_pause_ui() -> void:
	_pause_ui = Control.new()
	_pause_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_ui.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_ui.visible = false
	_root.add_child(_pause_ui)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.025, 0.03, 0.04, 0.66)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_ui.add_child(scrim)

	_build_menu = BuildMenuScript.new()
	_build_menu.name = "BuildMenu"
	_build_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_menu.visible = false
	_pause_ui.add_child(_build_menu)
	_build_menu.build_action_requested.connect(func(item_id: String) -> void:
		build_action_requested.emit(item_id)
	)
	_build_menu.utility_requested.connect(_on_build_menu_utility)
	_build_menu.blocked_requested.connect(func(reason: String) -> void:
		show_toast(reason)
	)
	_build_menu.resume_requested.connect(func() -> void:
		Sfx.play_click()
		resume_requested.emit()
	)

	_build_wall_panel()
	_build_mine_panel()
	_build_map_panel()
	_build_net_join_panel()


func _build_mine_panel() -> void:
	_mine_panel = _make_panel(0.9)
	_mine_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_mine_panel.anchor_left = 0.5
	_mine_panel.anchor_right = 0.5
	_mine_panel.anchor_top = 0.5
	_mine_panel.anchor_bottom = 0.5
	_mine_panel.offset_left = -240.0
	_mine_panel.offset_right = 240.0
	_mine_panel.offset_top = -205.0
	_mine_panel.offset_bottom = 205.0
	_mine_panel.visible = false
	_pause_ui.add_child(_mine_panel)

	var mbox := VBoxContainer.new()
	mbox.layout_direction = Control.LAYOUT_DIRECTION_RTL
	mbox.add_theme_constant_override("separation", 10)
	_mine_panel.add_child(mbox)

	var mhead := HBoxContainer.new()
	mhead.layout_direction = Control.LAYOUT_DIRECTION_RTL
	mbox.add_child(mhead)

	var mtitle := _make_label("🔨  منبع آهن (تأسیسات قرارگاه)", 21, Color(1.0, 0.86, 0.55), true)
	mtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mhead.add_child(mtitle)

	var close_btn := _make_button("×", Color(0.24, 0.22, 0.2, 0.9), Color(0.95, 0.92, 0.88))
	close_btn.custom_minimum_size = Vector2(36.0, 32.0)
	close_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		_toggle_mine_panel(false)
	)
	mhead.add_child(close_btn)

	var mdesc := _make_label("سنگ‌آهن را از دل کوه بیرون بکشید و هر ۸ ثانیه ۱ آهن تولید کنید. کوله پشتی حداکثر ۱۰ آهن جا می‌دهد؛ برای ادامه، آهن را در انبار ذخیره کنید.", 14, Color(0.86, 0.88, 0.9))
	mdesc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mbox.add_child(mdesc)

	var mstats := _make_label("هزینه‌ی ساخت: ۸۰ چوب    •    زمان ساخت: ۸ ثانیه", 15, Color.html("#ffc773"), true)
	mstats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mbox.add_child(mstats)

	var stages_text := "۱. پی‌کنی و پایه‌های چوبی   •   ۲. ریل‌گذاری و واگن معدن\n۳. دهانه‌ی سنگی و رگه‌های آهن   •   ۴. سقف و دودکش\n۵. تابلو، فانوس و آماده‌سازی"
	var mstages := _make_label(stages_text, 13, Color(0.76, 0.8, 0.84))
	mstages.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mbox.add_child(mstages)

	_mine_panel_info = _make_label("", 14, Color(1.0, 0.65, 0.48))
	_mine_panel_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mine_panel_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mbox.add_child(_mine_panel_info)

	_mine_build_btn = _make_button("انتخاب موقعیت و ساخت", Color.html("#54e08a"), Color(0.05, 0.1, 0.07))
	_mine_build_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		_toggle_mine_panel(false)
		mine_build_requested.emit()
	)
	mbox.add_child(_mine_build_btn)


func _build_map_panel() -> void:
	_map_panel = _make_panel(0.94)
	_map_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_panel.anchor_left = 0.0
	_map_panel.anchor_right = 1.0
	_map_panel.anchor_top = 0.0
	_map_panel.anchor_bottom = 1.0
	_map_panel.offset_left = 42.0
	_map_panel.offset_right = -42.0
	_map_panel.offset_top = 42.0
	_map_panel.offset_bottom = -42.0
	_map_panel.visible = false
	_pause_ui.add_child(_map_panel)

	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 8)
	_map_panel.add_child(box)

	var head := HBoxContainer.new()
	head.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_child(head)
	var title := _make_label("🗺️  نقشه‌ی تاکتیکی صحرا", 24, Color(1.0, 0.87, 0.58), true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(title)
	var full_btn := _make_button("کل نقشه", Color(0.16, 0.2, 0.22, 0.95), Color(0.9, 0.95, 1.0))
	full_btn.custom_minimum_size = Vector2(94.0, 34.0)
	full_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		_strategic_map.show_full_map()
	)
	head.add_child(full_btn)
	var close_btn := _make_button("بازگشت", Color(0.22, 0.2, 0.18, 0.95), Color(0.96, 0.92, 0.86))
	close_btn.custom_minimum_size = Vector2(112.0, 34.0)
	close_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		hide_map_panel()
	)
	head.add_child(close_btn)

	var hint := _make_label("کشیدن با کلیک چپ: جابه‌جایی  •  چرخ ماوس: بزرگ‌نمایی  •  کلیک چپ: گذاشتن نشانه  •  راست‌کلیک: حذف نشانه  •  WASD / کلیدهای جهت: حرکت", 13, Color(0.82, 0.84, 0.82))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	_strategic_map = TacticalMapScript.new()
	_strategic_map.custom_minimum_size = Vector2(0.0, 560.0)
	_strategic_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_strategic_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_strategic_map.set_mode(1)
	box.add_child(_strategic_map)

	var foot := HBoxContainer.new()
	foot.layout_direction = Control.LAYOUT_DIRECTION_RTL
	foot.add_theme_constant_override("separation", 8)
	box.add_child(foot)
	var zoom_in := _make_button("بزرگ‌نمایی +", Color(0.16, 0.2, 0.24, 0.95), Color(0.9, 0.95, 1.0))
	zoom_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_in.pressed.connect(func() -> void:
		Sfx.play_click()
		_strategic_map.zoom_by(0.78)
	)
	foot.add_child(zoom_in)
	var zoom_out := _make_button("کوچک‌نمایی −", Color(0.16, 0.2, 0.24, 0.95), Color(0.9, 0.95, 1.0))
	zoom_out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	zoom_out.pressed.connect(func() -> void:
		Sfx.play_click()
		_strategic_map.zoom_by(1.28)
	)
	foot.add_child(zoom_out)
	var center_btn := _make_button("مرکز روی سرباز", Color(0.18, 0.24, 0.18, 0.95), Color(0.9, 1.0, 0.88))
	center_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		_strategic_map.set_view_to_player()
	)
	foot.add_child(center_btn)
	var clear_btn := _make_button("پاک کردن نشانه‌ها", Color(0.28, 0.18, 0.14, 0.95), Color(1.0, 0.86, 0.74))
	clear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		_map_markers.clear()
		_strategic_map.queue_redraw()
	)
	foot.add_child(clear_btn)


func _build_net_join_panel() -> void:
	_net_join_panel = _make_panel(0.95)
	_net_join_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_net_join_panel.anchor_left = 0.5
	_net_join_panel.anchor_right = 0.5
	_net_join_panel.anchor_top = 0.5
	_net_join_panel.anchor_bottom = 0.5
	_net_join_panel.offset_left = -230.0
	_net_join_panel.offset_right = 230.0
	_net_join_panel.offset_top = -150.0
	_net_join_panel.offset_bottom = 150.0
	_net_join_panel.visible = false
	_pause_ui.add_child(_net_join_panel)

	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 10)
	_net_join_panel.add_child(box)

	var title := _make_label("پیوستن به بازی شبکه", 22, Color(1.0, 0.87, 0.58), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var hint := _make_label("نشانی میزبان را روی شبکه‌ی محلی وارد کنید (درگاه پیش‌فرض ۷۷۷۷).", 13, Color(0.85, 0.87, 0.88))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	_net_join_address = _net_line_edit("127.0.0.1", "نشانی میزبان")
	box.add_child(_net_join_address)
	_net_join_port = _net_line_edit("7777", "درگاه")
	box.add_child(_net_join_port)

	var row := HBoxContainer.new()
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	var connect_btn := _make_button("اتصال", Color.html("#54e08a"), Color(0.05, 0.1, 0.07))
	connect_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	connect_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		var address := _net_join_address.text.strip_edges()
		if address == "":
			address = "127.0.0.1"
		var port := int(_net_join_port.text.strip_edges())
		hide_net_join_panel()
		net_join_requested.emit(address, port if port > 0 else 7777)
	)
	row.add_child(connect_btn)
	var cancel_btn := _make_button("انصراف", Color(0.3, 0.18, 0.14, 0.95), Color(1.0, 0.88, 0.8))
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		hide_net_join_panel()
	)
	row.add_child(cancel_btn)


func _net_line_edit(placeholder: String, tooltip: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.text = placeholder
	edit.tooltip_text = tooltip
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.custom_minimum_size = Vector2(0.0, 44.0)
	if _font_bold != null:
		edit.add_theme_font_override("font", _font_bold)
	edit.add_theme_font_size_override("font_size", 17)
	edit.add_theme_color_override("font_color", Color(0.95, 0.93, 0.88))
	edit.add_theme_color_override("font_unselected_color", Color(0.7, 0.7, 0.68))
	edit.add_theme_color_override("caret_color", Color(1.0, 0.85, 0.5))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.08, 0.09, 0.1, 0.95)
	normal.set_corner_radius_all(10)
	normal.border_color = Color(1.0, 1.0, 1.0, 0.2)
	normal.set_border_width_all(1)
	edit.add_theme_stylebox_override("normal", normal)
	var focus_style := normal.duplicate() as StyleBoxFlat
	focus_style.border_color = Color.html("#ffc773")
	edit.add_theme_stylebox_override("focus", focus_style)
	return edit


func show_net_join_panel() -> void:
	if _net_join_panel == null:
		return
	if _build_menu != null:
		_build_menu.set_main_visible(false)
	_net_join_panel.visible = true
	if _net_join_address != null:
		_net_join_address.grab_focus()
		_net_join_address.select_all()


func hide_net_join_panel() -> void:
	if _net_join_panel != null:
		_net_join_panel.visible = false
	if _build_menu != null:
		_build_menu.set_main_visible(true)


func show_map_panel() -> void:
	if _map_panel == null:
		return
	if _build_menu != null:
		_build_menu.set_main_visible(false)
	if _mine_panel != null:
		_mine_panel.visible = false
	if _wall_panel != null:
		_wall_panel.visible = false
	_map_panel.visible = true
	if _minimap_panel != null:
		_minimap_panel.visible = false
	if _strategic_map != null:
		_strategic_map.open_map()


func hide_map_panel() -> void:
	if _map_panel == null:
		return
	_map_panel.visible = false
	if _build_menu != null:
		_build_menu.set_main_visible(true)
	if _strategic_map != null:
		_strategic_map.close_map()


func setup_map(main_ref) -> void:
	_main_ref = main_ref
	if _minimap != null:
		_minimap.setup(main_ref)
		_minimap.set_marker_store(_map_markers)
	if _strategic_map != null:
		_strategic_map.setup(main_ref)
		_strategic_map.set_marker_store(_map_markers)


func setup_build_menu(main_ref) -> void:
	_main_ref = main_ref
	if _build_menu == null:
		return
	_build_menu.setup(BuildCatalogScript.new(), Callable(main_ref, "get_build_menu_state"))
	_refresh_build_header()
	_build_menu.set_muted(Sfx.is_muted())
	_build_menu.set_debug_speed(1.0)


func refresh_build_menu() -> void:
	if _build_menu != null:
		_build_menu.refresh()


func _refresh_build_header() -> void:
	if _build_menu == null:
		return
	_build_menu.set_header(_money_cached, _wood_total_cached, _iron_total_cached, _stone_total_cached, _meat_total_cached)


func _on_build_menu_utility(utility_id: String) -> void:
	match utility_id:
		"map":
			show_map_panel()
		"laptop":
			open_laptop()
		"save":
			save_requested.emit()
		"load":
			load_requested.emit()
		"sound":
			mute_toggled.emit()
		"debug_speed":
			debug_speed_cycle_requested.emit()
		"debug_door":
			debug_door_lock_requested.emit()
		"debug_inside":
			debug_npc_inside_requested.emit()
		"host":
			net_host_requested.emit()
		"join":
			show_net_join_panel()


func _input(event: InputEvent) -> void:
	if _map_panel != null and _map_panel.visible and event.is_action_pressed("ui_cancel"):
		hide_map_panel()
		get_viewport().set_input_as_handled()


func _build_wall_panel() -> void:
	_wall_panel = _make_panel(0.92)
	_wall_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_wall_panel.anchor_left = 0.5
	_wall_panel.anchor_right = 0.5
	_wall_panel.anchor_top = 0.5
	_wall_panel.anchor_bottom = 0.5
	_wall_panel.offset_left = -265.0
	_wall_panel.offset_right = 265.0
	_wall_panel.offset_top = -265.0
	_wall_panel.offset_bottom = 265.0
	_wall_panel.visible = false
	_pause_ui.add_child(_wall_panel)
	var box := VBoxContainer.new()
	box.layout_direction = Control.LAYOUT_DIRECTION_RTL
	box.add_theme_constant_override("separation", 9)
	_wall_panel.add_child(box)
	var title := _make_label("سیستم ساخت دیوار", 24, Color(1.0, 0.88, 0.62), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_wall_info = _make_label("", 13, Color(0.9, 0.9, 0.85))
	_wall_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wall_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_wall_info)
	var next_project := _make_button("پروژه‌ی بعدی", Color(0.2, 0.24, 0.3, 0.95), Color(0.9, 0.94, 1.0))
	next_project.pressed.connect(func() -> void:
		Sfx.play_click()
		wall_next_project_requested.emit()
	)
	box.add_child(next_project)
	var tier_row := HBoxContainer.new()
	tier_row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	tier_row.add_theme_constant_override("separation", 6)
	box.add_child(tier_row)
	for tier in [1, 2, 3]:
		var b := _make_button("سطح %s" % _fa(str(tier)), Color(0.18, 0.25, 0.22, 0.95), Color(0.92, 0.98, 0.9))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_wall_tier_pressed.bind(tier))
		tier_row.add_child(b)
	var action_row := HBoxContainer.new()
	action_row.layout_direction = Control.LAYOUT_DIRECTION_RTL
	action_row.add_theme_constant_override("separation", 6)
	box.add_child(action_row)
	var assign := _make_button("اعزام کارگر", Color(0.16, 0.28, 0.22, 0.95), Color(0.9, 0.98, 0.9))
	assign.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	assign.pressed.connect(func() -> void:
		Sfx.play_click()
		wall_assign_requested.emit()
	)
	action_row.add_child(assign)
	_wall_pause_btn = _make_button("توقف ساخت", Color(0.22, 0.23, 0.28, 0.95), Color(0.94, 0.94, 1.0))
	_wall_pause_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wall_pause_btn.pressed.connect(func() -> void:
		Sfx.play_click()
		wall_pause_requested.emit()
	)
	action_row.add_child(_wall_pause_btn)
	var cancel := _make_button("لغو پروژه", Color(0.3, 0.16, 0.14, 0.95), Color(1.0, 0.88, 0.82))
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(func() -> void:
		Sfx.play_click()
		wall_cancel_requested.emit()
	)
	action_row.add_child(cancel)
	var close := _make_button("بستن پنل", Color(0.22, 0.22, 0.22, 0.95), Color(0.95, 0.95, 0.95))
	close.pressed.connect(func() -> void:
		Sfx.play_click()
		hide_wall_panel()
	)
	box.add_child(close)


func _on_wall_tier_pressed(tier: int) -> void:
	Sfx.play_click()
	wall_plan_requested.emit(tier)


func show_wall_panel() -> void:
	if _wall_panel == null:
		_build_wall_panel()
	if _build_menu != null:
		_build_menu.set_main_visible(false)
	_wall_panel.visible = true


func hide_wall_panel() -> void:
	if _wall_panel != null:
		_wall_panel.visible = false
	if _build_menu != null:
		_build_menu.set_main_visible(true)


func set_wall_info(text: String) -> void:
	if _wall_info != null:
		_wall_info.text = text


func set_wall_paused(paused: bool) -> void:
	if _wall_pause_btn != null:
		_wall_pause_btn.text = "ادامه ساخت" if paused else "توقف ساخت"


func _make_button(label_text: String, bg_color: Color, text_color: Color) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0.0, 44.0)
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	if _font_bold != null:
		btn.add_theme_font_override("font", _font_bold)
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", text_color)
	btn.add_theme_color_override("font_hover_color", text_color)
	btn.add_theme_color_override("font_pressed_color", text_color)
	btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.56, 0.58))

	var normal := StyleBoxFlat.new()
	normal.bg_color = bg_color
	normal.set_corner_radius_all(10)
	normal.border_color = Color(1.0, 1.0, 1.0, 0.16)
	normal.set_border_width_all(1)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg_color.lightened(0.12)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.16, 0.17, 0.19, 0.75)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("disabled", disabled)
	return btn


func _toggle_mine_panel(open: bool) -> void:
	if _mine_panel == null:
		return
	_mine_panel.visible = open
	if _build_menu != null:
		_build_menu.set_main_visible(not open)
	if open:
		_refresh_mine_panel()


func is_mine_panel_open() -> bool:
	return _mine_panel != null and _mine_panel.visible


func close_mine_panel() -> void:
	_toggle_mine_panel(false)


func _refresh_mine_panel() -> void:
	if _mine_build_btn == null or _mine_panel_info == null:
		return
	if _mine_state_cached == 2:
		_mine_build_btn.text = "در حال ساخت معدن…"
		_mine_build_btn.disabled = true
		_mine_panel_info.text = "معدن در حال ساخت با چکش است."
	elif _mine_state_cached == 3:
		_mine_build_btn.text = "ساخت معدن نیمه‌کاره"
		_mine_build_btn.disabled = true
		_mine_panel_info.text = "ساخت موقتاً متوقف شده — کنار معدن کلید R یا E را بزنید تا از همان درصد ادامه یابد."
	elif _mine_state_cached == 4:
		_mine_build_btn.text = "✓ منبع آهن ساخته شد"
		_mine_build_btn.disabled = true
		_mine_panel_info.text = "کنار معدن دکمه‌ی E را بزنید تا وارد معدن شوید و استخراج آغاز شود."
	elif _wood_total_cached < 80:
		_mine_build_btn.text = "چوب کافی نیست"
		_mine_build_btn.disabled = true
		_mine_panel_info.text = "%s چوب دیگر لازم دارید — نزدیک درخت‌ها کلید R را بزنید." % _fa(str(80 - _wood_total_cached))
	else:
		_mine_build_btn.text = "انتخاب موقعیت و ساخت"
		_mine_build_btn.disabled = false
		_mine_panel_info.text = "ساخت فقط نزدیک رخنمون‌های «منبع آهن» مجاز است؛ پیش‌نمایش سبز یعنی جای درست."


func _close_laptop_silent() -> void:
	if _laptop != null:
		_laptop.close_silent()


func show_intro() -> void:
	_close_laptop_silent()
	hide_npc_dialogue()
	_overlay.visible = true
	if _pause_ui != null:
		_pause_ui.visible = false
	if _build_menu != null:
		_build_menu.close_instant()
	if _minimap_panel != null:
		_minimap_panel.visible = false
	_overlay_title.text = "پدافند صحرایی ZPU-4"
	_overlay_body.text = (
		"از قرارگاه در برابر جنگنده‌های دشمن دفاع کنید.\n\n"
		+ "WASD حرکت  •  Shift دویدن  •  Space پرش\n"
		+ "E سوار ضدهوایی / ورود به معدن  •  کلیک شلیک  •  R قطع درخت / تعمیر\n"
		+ "F کنار هلیکوپتر: پرواز (WASD + Space/C)  •  V ساخت کف انبار (رایگان)  •  B ساخت معدن آهن  •  M صدا"
	)
	_overlay_hint.text = "برای شروع کلیک کنید"


func show_pause() -> void:
	_close_laptop_silent()
	hide_npc_dialogue()
	_overlay.visible = false
	if _tank_panel != null:
		_tank_panel.visible = false
	if _heli_panel != null:
		_heli_panel.visible = false
	if _minimap_panel != null:
		_minimap_panel.visible = false
	if _right_panel != null:
		_right_panel.visible = false
	if _map_panel != null:
		_map_panel.visible = false
	if _mine_panel != null:
		_mine_panel.visible = false
	if _wall_panel != null:
		_wall_panel.visible = false
	if _net_join_panel != null:
		_net_join_panel.visible = false
	if _strategic_map != null:
		_strategic_map.close_map()
	if _pause_ui != null:
		_pause_ui.visible = true
	if _build_menu != null:
		_build_menu.open()


func show_game_over(score: int, kills: int) -> void:
	_close_laptop_silent()
	hide_npc_dialogue()
	_overlay.visible = true
	if _tank_panel != null:
		_tank_panel.visible = false
	if _heli_panel != null:
		_heli_panel.visible = false
	if _pause_ui != null:
		_pause_ui.visible = false
	if _build_menu != null:
		_build_menu.close_instant()
	if _minimap_panel != null:
		_minimap_panel.visible = false
	if _map_panel != null:
		_map_panel.visible = false
	_overlay_title.text = "شکست"
	_overlay_body.text = "امتیاز نهایی  " + _fa(str(score)) + "\nسرنگونی  " + _fa(str(kills))
	_overlay_hint.text = "برای شروع دوباره کلیک کنید"


func hide_overlay() -> void:
	_close_laptop_silent()
	hide_npc_dialogue()
	_overlay.visible = false
	if _pause_ui != null:
		_pause_ui.visible = false
	if _map_panel != null:
		_map_panel.visible = false
	if _mine_panel != null:
		_mine_panel.visible = false
	if _wall_panel != null:
		_wall_panel.visible = false
	if _build_menu != null:
		_build_menu.close_instant()
	if _right_panel != null:
		_right_panel.visible = true
	if _minimap_panel != null:
		_minimap_panel.visible = true


func _process(delta: float) -> void:
	if _damage > 0.0:
		_damage = maxf(0.0, _damage - delta * 0.55)
	_vignette_mat.set_shader_parameter("damage", _damage)
	_refresh_tank_bar_visibility()
	_refresh_heli_bar_visibility()
