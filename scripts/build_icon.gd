class_name BuildIcon
extends Control
## Small procedural icon set for the build menu. No external textures required.

var icon_name: String = "wall"
var accent: Color = Color.html("#e3b45f")
var line_color: Color = Color.html("#f6e8c8")
var show_disc: bool = true
var disc_alpha: float = 0.14


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_icon(name: String, color: Color = Color.html("#e3b45f"), line: Color = Color.html("#f6e8c8")) -> void:
	icon_name = name
	accent = color
	line_color = line
	queue_redraw()


func _draw() -> void:
	var m := minf(size.x, size.y)
	if m <= 1.0:
		return
	var ox := (size.x - m) * 0.5
	var oy := (size.y - m) * 0.5
	var center := Vector2(size.x * 0.5, size.y * 0.5)
	if show_disc:
		draw_circle(center, m * 0.47, Color(accent.r, accent.g, accent.b, disc_alpha))
		draw_arc(center, m * 0.47, 0.0, TAU, 40, Color(accent.r, accent.g, accent.b, 0.45), maxf(1.0, m * 0.018), true)
	var lw := maxf(1.4, m * 0.045)
	match icon_name:
		"wall", "wall1", "wall2", "wall3":
			_draw_wall(ox, oy, m, lw, icon_name == "wall3", icon_name == "wall2")
		"wall_manage":
			_draw_wall(ox, oy, m * 0.92 - m * 0.04, lw * 0.85, false, false)
			_draw_gear(Vector2(ox + m * 0.78, oy + m * 0.78), m * 0.16, lw * 0.8)
		"food":
			_draw_meat(ox + m * 0.08, oy + m * 0.09, m * 0.78, lw)
			_draw_snowflake(Vector2(ox + m * 0.78, oy + m * 0.2), m * 0.12, lw * 0.75)
		"cold":
			_draw_cold_box(ox, oy, m, lw)
		"mine", "iron_mine":
			_draw_pickaxe(ox, oy, m, lw)
			_draw_ore(ox, oy, m, lw)
		"stone_mine":
			_draw_pickaxe(ox, oy, m * 0.92, lw)
			_draw_stone_blocks(ox + m * 0.42, oy + m * 0.48, m * 0.45, lw)
		"warehouse":
			_draw_warehouse(ox, oy, m, lw)
		"base":
			_draw_house(ox, oy, m, lw)
		"laptop":
			_draw_laptop(ox, oy, m, lw)
		"map":
			_draw_map(ox, oy, m, lw)
		"save":
			_draw_save(ox, oy, m, lw)
		"load":
			_draw_folder(ox, oy, m, lw)
		"host":
			_draw_host_tower(ox, oy, m, lw)
		"join":
			_draw_join_door(ox, oy, m, lw)
		"sound":
			_draw_speaker(ox, oy, m, lw, false)
		"mute":
			_draw_speaker(ox, oy, m, lw, true)
		"gear":
			_draw_gear(Vector2(size.x * 0.5, size.y * 0.5), m * 0.34, lw)
		"speed":
			_draw_speed(ox, oy, m, lw)
		"door":
			_draw_door(ox, oy, m, lw)
		"inside":
			_draw_house(ox, oy, m * 0.9, lw * 0.9)
			draw_circle(Vector2(ox + m * 0.36, oy + m * 0.58), m * 0.055, line_color)
			draw_circle(Vector2(ox + m * 0.58, oy + m * 0.58), m * 0.055, line_color)
		"wood":
			_draw_wood(ox, oy, m, lw)
		"iron":
			_draw_ingot(ox, oy, m, lw)
		"stone":
			_draw_stone_blocks(ox, oy, m, lw)
		"meat":
			_draw_meat(ox, oy, m, lw)
		"money":
			_draw_coin(ox, oy, m, lw)
		"info":
			draw_circle(center, m * 0.38, Color(accent.r, accent.g, accent.b, 0.2))
			draw_arc(center, m * 0.38, 0.0, TAU, 30, accent, lw, true)
			draw_line(center + Vector2(0.0, -m * 0.1), center + Vector2(0.0, -m * 0.18), line_color, lw, true)
			draw_line(center + Vector2(0.0, m * 0.02), center + Vector2(0.0, m * 0.22), line_color, lw, true)
		_:
			draw_circle(center, m * 0.22, accent)
			draw_arc(center, m * 0.34, 0.0, TAU, 30, line_color, lw, true)


func _p(ox: float, oy: float, m: float, x: float, y: float) -> Vector2:
	return Vector2(ox + x * m, oy + y * m)


func _draw_wall(ox: float, oy: float, m: float, lw: float, battlement: bool, thick: bool) -> void:
	var top := 0.24 if battlement else 0.32
	var bottom := 0.8
	var left := 0.14 if not thick else 0.1
	var right := 0.86 if not thick else 0.9
	if battlement:
		for i in 4:
			var x0 := left + (right - left) * float(i) / 4.0 + 0.012
			var x1 := left + (right - left) * float(i + 1) / 4.0 - 0.012
			draw_rect(Rect2(_p(ox, oy, m, x0, 0.14), _p(ox, oy, m, x1, top + 0.06) - _p(ox, oy, m, x0, 0.14)), Color(accent.r, accent.g, accent.b, 0.35))
			draw_rect(Rect2(_p(ox, oy, m, x0, 0.14), _p(ox, oy, m, x1, top + 0.06) - _p(ox, oy, m, x0, 0.14)), accent, false, lw)
	draw_rect(Rect2(_p(ox, oy, m, left, top), _p(ox, oy, m, right, bottom) - _p(ox, oy, m, left, top)), Color(accent.r, accent.g, accent.b, 0.18))
	draw_rect(Rect2(_p(ox, oy, m, left, top), _p(ox, oy, m, right, bottom) - _p(ox, oy, m, left, top)), accent, false, lw)
	for row in 3:
		var y := lerpf(top, bottom, float(row) / 3.0)
		draw_line(_p(ox, oy, m, left, y), _p(ox, oy, m, right, y), line_color, lw * 0.7, true)
		var cols := 3 if row % 2 == 0 else 2
		for col in range(1, cols + 1):
			var x := lerpf(left, right, float(col) / float(cols + 1))
			draw_line(_p(ox, oy, m, x, y), _p(ox, oy, m, x, y + (bottom - top) / 3.0), line_color, lw * 0.7, true)


func _draw_meat(ox: float, oy: float, m: float, lw: float) -> void:
	var c := _p(ox, oy, m, 0.48, 0.5)
	draw_circle(c + Vector2(-m * 0.05, 0.0), m * 0.22, Color(accent.r, accent.g, accent.b, 0.35))
	draw_arc(c + Vector2(-m * 0.05, 0.0), m * 0.22, 0.0, TAU, 28, accent, lw, true)
	draw_line(_p(ox, oy, m, 0.62, 0.62), _p(ox, oy, m, 0.82, 0.82), line_color, lw * 1.4, true)
	draw_circle(_p(ox, oy, m, 0.84, 0.83), m * 0.06, line_color)
	draw_circle(_p(ox, oy, m, 0.8, 0.88), m * 0.045, line_color)


func _draw_snowflake(center: Vector2, radius: float, lw: float) -> void:
	for i in 3:
		var ang := float(i) * PI / 3.0
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(center - dir * radius, center + dir * radius, line_color, lw, true)
		draw_line(center + dir * radius * 0.55, center + dir.rotated(0.7) * radius * 0.82, line_color, lw * 0.7, true)
		draw_line(center - dir * radius * 0.55, center - dir.rotated(0.7) * radius * 0.82, line_color, lw * 0.7, true)


func _draw_cold_box(ox: float, oy: float, m: float, lw: float) -> void:
	var r := Rect2(_p(ox, oy, m, 0.2, 0.38), _p(ox, oy, m, 0.8, 0.82) - _p(ox, oy, m, 0.2, 0.38))
	draw_rect(r, Color(accent.r, accent.g, accent.b, 0.2))
	draw_rect(r, accent, false, lw)
	draw_line(_p(ox, oy, m, 0.2, 0.52), _p(ox, oy, m, 0.8, 0.52), line_color, lw * 0.8, true)
	_draw_snowflake(_p(ox, oy, m, 0.5, 0.68), m * 0.13, lw * 0.8)
	draw_line(_p(ox, oy, m, 0.34, 0.28), _p(ox, oy, m, 0.66, 0.28), line_color, lw, true)


func _draw_pickaxe(ox: float, oy: float, m: float, lw: float) -> void:
	draw_line(_p(ox, oy, m, 0.25, 0.78), _p(ox, oy, m, 0.7, 0.26), line_color, lw * 1.7, true)
	var p0 := _p(ox, oy, m, 0.58, 0.24)
	var p1 := _p(ox, oy, m, 0.78, 0.16)
	var p2 := _p(ox, oy, m, 0.86, 0.36)
	draw_polyline(PackedVector2Array([p0, p1, p2]), accent, lw * 1.8, true)
	draw_line(_p(ox, oy, m, 0.52, 0.3), _p(ox, oy, m, 0.72, 0.44), accent, lw * 1.3, true)


func _draw_ore(ox: float, oy: float, m: float, lw: float) -> void:
	for i in 3:
		var c := _p(ox, oy, m, 0.26 + float(i) * 0.13, 0.74 + float(i % 2) * 0.06)
		draw_circle(c, m * 0.045, accent)
		draw_arc(c, m * 0.045, 0.0, TAU, 14, line_color, lw * 0.5, true)


func _draw_stone_blocks(ox: float, oy: float, m: float, lw: float) -> void:
	for row in 2:
		for col in 2:
			var x := 0.2 + float(col) * 0.3 + (0.1 if row == 1 else 0.0)
			var y := 0.48 + float(row) * 0.24
			var r := Rect2(_p(ox, oy, m, x, y), _p(ox, oy, m, x + 0.24, y + 0.2) - _p(ox, oy, m, x, y))
			draw_rect(r, Color(accent.r, accent.g, accent.b, 0.25))
			draw_rect(r, accent, false, lw * 0.8)


func _draw_warehouse(ox: float, oy: float, m: float, lw: float) -> void:
	var body := Rect2(_p(ox, oy, m, 0.2, 0.38), _p(ox, oy, m, 0.8, 0.82) - _p(ox, oy, m, 0.2, 0.38))
	draw_rect(body, Color(accent.r, accent.g, accent.b, 0.18))
	draw_rect(body, accent, false, lw)
	var roof := PackedVector2Array([
		_p(ox, oy, m, 0.14, 0.4), _p(ox, oy, m, 0.5, 0.2), _p(ox, oy, m, 0.86, 0.4),
	])
	draw_polyline(roof, line_color, lw * 1.2, true)
	draw_line(_p(ox, oy, m, 0.36, 0.55), _p(ox, oy, m, 0.64, 0.55), line_color, lw, true)
	draw_line(_p(ox, oy, m, 0.36, 0.68), _p(ox, oy, m, 0.64, 0.68), line_color, lw, true)


func _draw_house(ox: float, oy: float, m: float, lw: float) -> void:
	var body := Rect2(_p(ox, oy, m, 0.28, 0.42), _p(ox, oy, m, 0.72, 0.82) - _p(ox, oy, m, 0.28, 0.42))
	draw_rect(body, Color(accent.r, accent.g, accent.b, 0.18))
	draw_rect(body, accent, false, lw)
	var roof := PackedVector2Array([
		_p(ox, oy, m, 0.18, 0.44), _p(ox, oy, m, 0.5, 0.18), _p(ox, oy, m, 0.82, 0.44),
	])
	draw_polyline(roof, line_color, lw * 1.3, true)
	draw_rect(Rect2(_p(ox, oy, m, 0.44, 0.62), _p(ox, oy, m, 0.56, 0.82) - _p(ox, oy, m, 0.44, 0.62)), line_color, false, lw * 0.8)
	draw_rect(Rect2(_p(ox, oy, m, 0.34, 0.5), _p(ox, oy, m, 0.42, 0.58) - _p(ox, oy, m, 0.34, 0.5)), accent, true)
	draw_rect(Rect2(_p(ox, oy, m, 0.58, 0.5), _p(ox, oy, m, 0.66, 0.58) - _p(ox, oy, m, 0.58, 0.5)), accent, true)


func _draw_laptop(ox: float, oy: float, m: float, lw: float) -> void:
	var screen := Rect2(_p(ox, oy, m, 0.24, 0.2), _p(ox, oy, m, 0.76, 0.6) - _p(ox, oy, m, 0.24, 0.2))
	draw_rect(screen, Color(accent.r, accent.g, accent.b, 0.18))
	draw_rect(screen, accent, false, lw)
	draw_rect(Rect2(_p(ox, oy, m, 0.31, 0.27), _p(ox, oy, m, 0.69, 0.52) - _p(ox, oy, m, 0.31, 0.27)), line_color, false, lw * 0.6)
	draw_line(_p(ox, oy, m, 0.12, 0.72), _p(ox, oy, m, 0.88, 0.72), accent, lw * 1.4, true)
	draw_line(_p(ox, oy, m, 0.2, 0.66), _p(ox, oy, m, 0.8, 0.66), line_color, lw, true)


func _draw_map(ox: float, oy: float, m: float, lw: float) -> void:
	var paper := PackedVector2Array([
		_p(ox, oy, m, 0.14, 0.28), _p(ox, oy, m, 0.38, 0.2), _p(ox, oy, m, 0.62, 0.3),
		_p(ox, oy, m, 0.86, 0.22), _p(ox, oy, m, 0.86, 0.72), _p(ox, oy, m, 0.62, 0.8),
		_p(ox, oy, m, 0.38, 0.7), _p(ox, oy, m, 0.14, 0.78),
	])
	draw_colored_polygon(paper, Color(accent.r, accent.g, accent.b, 0.16))
	draw_polyline(PackedVector2Array([paper[0], paper[1], paper[2], paper[3], paper[4], paper[5], paper[6], paper[7], paper[0]]), accent, lw, true)
	draw_line(_p(ox, oy, m, 0.38, 0.2), _p(ox, oy, m, 0.38, 0.7), line_color, lw * 0.6, true)
	draw_line(_p(ox, oy, m, 0.62, 0.3), _p(ox, oy, m, 0.62, 0.8), line_color, lw * 0.6, true)
	draw_circle(_p(ox, oy, m, 0.5, 0.48), m * 0.055, line_color)


func _draw_save(ox: float, oy: float, m: float, lw: float) -> void:
	var body := Rect2(_p(ox, oy, m, 0.2, 0.22), _p(ox, oy, m, 0.8, 0.8) - _p(ox, oy, m, 0.2, 0.22))
	draw_rect(body, Color(accent.r, accent.g, accent.b, 0.18))
	draw_rect(body, accent, false, lw)
	draw_rect(Rect2(_p(ox, oy, m, 0.33, 0.22), _p(ox, oy, m, 0.67, 0.45) - _p(ox, oy, m, 0.33, 0.22)), line_color, false, lw * 0.8)
	draw_rect(Rect2(_p(ox, oy, m, 0.3, 0.55), _p(ox, oy, m, 0.7, 0.8) - _p(ox, oy, m, 0.3, 0.55)), accent, false, lw * 0.8)


func _draw_folder(ox: float, oy: float, m: float, lw: float) -> void:
	var body := PackedVector2Array([
		_p(ox, oy, m, 0.18, 0.34), _p(ox, oy, m, 0.44, 0.34), _p(ox, oy, m, 0.5, 0.43),
		_p(ox, oy, m, 0.82, 0.43), _p(ox, oy, m, 0.82, 0.76), _p(ox, oy, m, 0.18, 0.76),
	])
	draw_colored_polygon(body, Color(accent.r, accent.g, accent.b, 0.18))
	draw_polyline(PackedVector2Array([body[0], body[1], body[2], body[3], body[4], body[5], body[0]]), accent, lw, true)
	draw_line(_p(ox, oy, m, 0.4, 0.58), _p(ox, oy, m, 0.66, 0.58), line_color, lw, true)
	draw_line(_p(ox, oy, m, 0.6, 0.5), _p(ox, oy, m, 0.68, 0.58), line_color, lw, true)
	draw_line(_p(ox, oy, m, 0.6, 0.66), _p(ox, oy, m, 0.68, 0.58), line_color, lw, true)


func _draw_host_tower(ox: float, oy: float, m: float, lw: float) -> void:
	var mast_base := _p(ox, oy, m, 0.42, 0.82)
	var mast_top := _p(ox, oy, m, 0.42, 0.3)
	draw_line(mast_top, mast_base, accent, lw * 1.4, true)
	draw_line(_p(ox, oy, m, 0.3, 0.82), _p(ox, oy, m, 0.42, 0.55), accent, lw, true)
	draw_line(_p(ox, oy, m, 0.54, 0.82), _p(ox, oy, m, 0.42, 0.55), accent, lw, true)
	draw_line(_p(ox, oy, m, 0.34, 0.68), _p(ox, oy, m, 0.5, 0.68), line_color, lw * 0.8, true)
	draw_circle(mast_top, m * 0.05, accent)
	for i in 2:
		var r := m * (0.13 + float(i) * 0.1)
		draw_arc(Vector2(mast_top.x, mast_top.y) + Vector2(m * 0.1, -m * 0.02), r, -0.9, 0.9, 14, line_color, lw * 0.8, true)


func _draw_join_door(ox: float, oy: float, m: float, lw: float) -> void:
	var door := Rect2(_p(ox, oy, m, 0.3, 0.18), _p(ox, oy, m, 0.78, 0.82) - _p(ox, oy, m, 0.3, 0.18))
	draw_rect(door, Color(accent.r, accent.g, accent.b, 0.16))
	draw_rect(door, accent, false, lw)
	draw_line(_p(ox, oy, m, 0.16, 0.5), _p(ox, oy, m, 0.52, 0.5), line_color, lw * 1.5, true)
	var tip := _p(ox, oy, m, 0.56, 0.5)
	draw_line(tip, _p(ox, oy, m, 0.42, 0.36), line_color, lw * 1.5, true)
	draw_line(tip, _p(ox, oy, m, 0.42, 0.64), line_color, lw * 1.5, true)
	draw_circle(_p(ox, oy, m, 0.68, 0.52), m * 0.04, line_color)


func _draw_speaker(ox: float, oy: float, m: float, lw: float, muted: bool) -> void:
	var box := PackedVector2Array([
		_p(ox, oy, m, 0.2, 0.4), _p(ox, oy, m, 0.34, 0.4), _p(ox, oy, m, 0.48, 0.28),
		_p(ox, oy, m, 0.48, 0.72), _p(ox, oy, m, 0.34, 0.6), _p(ox, oy, m, 0.2, 0.6),
	])
	draw_colored_polygon(box, Color(accent.r, accent.g, accent.b, 0.25))
	draw_polyline(PackedVector2Array([box[0], box[1], box[2], box[3], box[4], box[5], box[0]]), accent, lw, true)
	if muted:
		draw_line(_p(ox, oy, m, 0.58, 0.38), _p(ox, oy, m, 0.82, 0.62), line_color, lw * 1.4, true)
		draw_line(_p(ox, oy, m, 0.82, 0.38), _p(ox, oy, m, 0.58, 0.62), line_color, lw * 1.4, true)
	else:
		for i in 2:
			draw_arc(_p(ox, oy, m, 0.5, 0.5), m * (0.16 + float(i) * 0.11), -0.85, 0.85, 16, line_color, lw * 0.8, true)


func _draw_gear(center: Vector2, radius: float, lw: float) -> void:
	draw_arc(center, radius * 0.58, 0.0, TAU, 28, accent, lw, true)
	draw_circle(center, radius * 0.18, accent)
	for i in 8:
		var ang := TAU * float(i) / 8.0
		var a := center + Vector2(cos(ang), sin(ang)) * radius * 0.62
		var b := center + Vector2(cos(ang), sin(ang)) * radius
		draw_line(a, b, accent, lw * 1.5, true)


func _draw_speed(ox: float, oy: float, m: float, lw: float) -> void:
	for i in 2:
		var x := 0.28 + float(i) * 0.22
		var chevron := PackedVector2Array([
			_p(ox, oy, m, x, 0.3), _p(ox, oy, m, x + 0.26, 0.5), _p(ox, oy, m, x, 0.7),
		])
		draw_polyline(chevron, accent if i == 0 else line_color, lw * 1.6, true)


func _draw_door(ox: float, oy: float, m: float, lw: float) -> void:
	var door := Rect2(_p(ox, oy, m, 0.3, 0.24), _p(ox, oy, m, 0.7, 0.8) - _p(ox, oy, m, 0.3, 0.24))
	draw_rect(door, Color(accent.r, accent.g, accent.b, 0.18))
	draw_rect(door, accent, false, lw)
	draw_circle(_p(ox, oy, m, 0.62, 0.55), m * 0.04, line_color)
	draw_arc(_p(ox, oy, m, 0.46, 0.5), m * 0.08, 0.0, TAU, 12, line_color, lw * 0.8, true)


func _draw_wood(ox: float, oy: float, m: float, lw: float) -> void:
	for i in 3:
		var y := 0.4 + float(i) * 0.16
		draw_line(_p(ox, oy, m, 0.2, y), _p(ox, oy, m, 0.8, y), accent, lw * 2.0, true)
		draw_circle(_p(ox, oy, m, 0.8, y), m * 0.055, line_color)
		draw_arc(_p(ox, oy, m, 0.8, y), m * 0.055, 0.0, TAU, 12, accent, lw * 0.5, true)


func _draw_ingot(ox: float, oy: float, m: float, lw: float) -> void:
	for i in 2:
		var y := 0.5 + float(i) * 0.16
		var r := Rect2(_p(ox, oy, m, 0.24 + float(i) * 0.08, y), _p(ox, oy, m, 0.72 + float(i) * 0.04, y + 0.12) - _p(ox, oy, m, 0.24 + float(i) * 0.08, y))
		draw_rect(r, Color(accent.r, accent.g, accent.b, 0.22))
		draw_rect(r, accent, false, lw * 0.8)


func _draw_coin(ox: float, oy: float, m: float, lw: float) -> void:
	var c := _p(ox, oy, m, 0.5, 0.5)
	draw_circle(c, m * 0.3, Color(accent.r, accent.g, accent.b, 0.25))
	draw_arc(c, m * 0.3, 0.0, TAU, 28, accent, lw, true)
	draw_line(c + Vector2(0.0, -m * 0.14), c + Vector2(0.0, m * 0.14), line_color, lw, true)
	draw_line(c + Vector2(-m * 0.1, -m * 0.07), c + Vector2(m * 0.1, -m * 0.07), line_color, lw, true)
	draw_line(c + Vector2(-m * 0.1, m * 0.07), c + Vector2(m * 0.1, m * 0.07), line_color, lw, true)
