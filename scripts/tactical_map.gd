extends Control
## Shared minimap / tactical map renderer.
## MINIMAP follows the player, rotates so the soldier faces up, and replaces the
## old health bars. STRATEGIC is the big paused map with pan, zoom and markers.

const IronMineScript := preload("res://scripts/iron_mine.gd")
const StoneMineScript := preload("res://scripts/stone_mine_system.gd")

enum Mode { MINIMAP, STRATEGIC }

const MINIMAP_RANGE := 105.0
const MINIMAP_OVERDRAW := 1.5
const MIN_VIEW := 120.0
const MAX_VIEW := 4400.0
const DEFAULT_VIEW := 720.0
const MAX_MARKERS := 24

var mode: int = Mode.MINIMAP
var markers: Array = []

var _main
var _world
var _player
var _font: Font
var _view_center := Vector2.ZERO
var _view_width: float = DEFAULT_VIEW
var _dragging: bool = false
var _drag_last := Vector2.ZERO
var _drag_moved: float = 0.0


func _ready() -> void:
	clip_contents = true
	set_mode(mode)
	set_process(true)


func setup(main_ref) -> void:
	_main = main_ref
	_world = main_ref.world
	_player = main_ref.player
	_font = load("res://fonts/Vazirmatn-Bold.ttf") as Font
	if _font == null:
		_font = ThemeDB.fallback_font
	var focus := _focus_position()
	_view_center = Vector2(focus.x, focus.z)
	queue_redraw()


func set_mode(new_mode: int) -> void:
	mode = new_mode
	if mode == Mode.STRATEGIC:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_CROSS
	else:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_ARROW
	queue_redraw()


func set_marker_store(store: Array) -> void:
	markers = store
	queue_redraw()


func _process(_delta: float) -> void:
	if mode == Mode.MINIMAP and is_visible_in_tree():
		queue_redraw()


func open_map() -> void:
	_view_center = Vector2(_focus_position().x, _focus_position().z)
	_clamp_view_center()
	grab_focus()
	queue_redraw()


func close_map() -> void:
	_dragging = false
	release_focus()


func set_view_to_player() -> void:
	var focus := _focus_position()
	_view_center = Vector2(focus.x, focus.z)
	_view_width = DEFAULT_VIEW
	_clamp_view_center()
	queue_redraw()


func show_full_map() -> void:
	_view_center = Vector2.ZERO
	_view_width = maxf(MAX_VIEW, float(_world.SIZE) * 1.05)
	_clamp_view_center()
	queue_redraw()


func zoom_by(factor: float, anchor: Vector2 = Vector2.INF) -> void:
	if anchor == Vector2.INF:
		anchor = size * 0.5
	var before := _screen_to_world(anchor)
	_view_width = clampf(_view_width * factor, MIN_VIEW, MAX_VIEW)
	var after := _screen_to_world(anchor)
	_view_center += before - after
	_clamp_view_center()
	queue_redraw()


func add_marker_world(pos: Vector3) -> void:
	if _world == null:
		return
	var x := clampf(pos.x, -float(_world.SIZE) * 0.5, float(_world.SIZE) * 0.5)
	var z := clampf(pos.z, -float(_world.SIZE) * 0.5, float(_world.SIZE) * 0.5)
	var y: float = _world.height_at(x, z)
	if markers.size() >= MAX_MARKERS:
		markers.pop_front()
	markers.append(Vector3(x, y, z))
	queue_redraw()


func clear_markers() -> void:
	markers.clear()
	queue_redraw()


func get_marker_count() -> int:
	return markers.size()


func get_view_width() -> float:
	return _view_width


func get_view_center() -> Vector2:
	return _view_center


func _gui_input(event: InputEvent) -> void:
	if mode != Mode.STRATEGIC:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_by(0.82, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_by(1.22, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_last = mb.position
				_drag_moved = 0.0
				grab_focus()
			else:
				if _dragging and _drag_moved < 7.0:
					_place_marker_at(mb.position)
				_dragging = false
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_remove_marker_at(mb.position)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var motion := event as InputEventMouseMotion
		if (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_dragging = false
			return
		var delta := motion.position - _drag_last
		_drag_last = motion.position
		_drag_moved += delta.length()
		var px_per_m := size.x / maxf(1.0, _view_width)
		_view_center -= Vector2(delta.x, delta.y) / px_per_m
		_clamp_view_center()
		queue_redraw()
		accept_event()
	elif event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		var pan := Vector2.ZERO
		if key.keycode == KEY_LEFT or key.keycode == KEY_A:
			pan.x = -1.0
		elif key.keycode == KEY_RIGHT or key.keycode == KEY_D:
			pan.x = 1.0
		elif key.keycode == KEY_UP or key.keycode == KEY_W:
			pan.y = -1.0
		elif key.keycode == KEY_DOWN or key.keycode == KEY_S:
			pan.y = 1.0
		elif key.keycode == KEY_EQUAL or key.keycode == KEY_PLUS:
			zoom_by(0.82)
			accept_event()
			return
		elif key.keycode == KEY_MINUS:
			zoom_by(1.22)
			accept_event()
			return
		if pan != Vector2.ZERO:
			var px_per_m := size.x / maxf(1.0, _view_width)
			_view_center += pan * 48.0 / px_per_m
			_clamp_view_center()
			queue_redraw()
			accept_event()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, Color(0.035, 0.04, 0.045, 1.0))
	if _world == null or _world.map_texture == null or _world.map_texture_size <= 0:
		_draw_placeholder(rect)
		return
	if mode == Mode.MINIMAP:
		_draw_minimap(rect)
	else:
		_draw_strategic(rect)


func _draw_placeholder(rect: Rect2) -> void:
	draw_rect(rect, Color(0.04, 0.05, 0.05, 1.0))
	if _font != null:
		var text := "نقشه در حال آماده‌سازی…"
		var pos := Vector2(rect.size.x * 0.5 - 70.0, rect.size.y * 0.5)
		draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.85, 0.82, 0.7))


func _draw_minimap(rect: Rect2) -> void:
	var focus := _focus_position()
	var half := float(_world.SIZE) * 0.5
	var src_half := MINIMAP_RANGE * MINIMAP_OVERDRAW
	var u0 := clampf((focus.x - src_half + half) / float(_world.SIZE), 0.0, 1.0)
	var u1 := clampf((focus.x + src_half + half) / float(_world.SIZE), 0.0, 1.0)
	var v0 := clampf((focus.z - src_half + half) / float(_world.SIZE), 0.0, 1.0)
	var v1 := clampf((focus.z + src_half + half) / float(_world.SIZE), 0.0, 1.0)
	var tex_size := float(_world.map_texture_size)
	var src := Rect2(u0 * tex_size, v0 * tex_size, (u1 - u0) * tex_size, (v1 - v0) * tex_size)
	var draw_size := rect.size * MINIMAP_OVERDRAW
	var center := rect.get_center()
	var rot := _minimap_rotation()
	draw_set_transform(center, rot, Vector2.ONE)
	draw_texture_rect_region(_world.map_texture, Rect2(-draw_size * 0.5, draw_size), src, Color.WHITE)
	var px_per_m := rect.size.x / (MINIMAP_RANGE * 2.0)
	for mesa in _world.mesa_colliders:
		var rel := Vector2((float(mesa["x"]) - focus.x) * px_per_m, (float(mesa["z"]) - focus.z) * px_per_m)
		var radius := float(mesa["r"]) * px_per_m
		if rel.length() - radius > MINIMAP_RANGE * MINIMAP_OVERDRAW:
			continue
		draw_circle(rel, radius, Color(0.3, 0.21, 0.13, 0.55))
		draw_circle(rel, radius * 0.58, Color(0.47, 0.34, 0.21, 0.55))
	_draw_entities(Vector2.ZERO, Vector2(focus.x, focus.z), px_per_m, false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_minimap_overlay(rect, rot)


func _draw_strategic(rect: Rect2) -> void:
	var px_per_m := rect.size.x / maxf(1.0, _view_width)
	var view_h := rect.size.y / px_per_m
	var view_world := Rect2(_view_center.x - _view_width * 0.5, _view_center.y - view_h * 0.5, _view_width, view_h)
	var half := float(_world.SIZE) * 0.5
	var map_rect := Rect2(-half, -half, float(_world.SIZE), float(_world.SIZE))
	var clipped := view_world.intersection(map_rect)
	if clipped.size.x > 0.0 and clipped.size.y > 0.0:
		var tex_size := float(_world.map_texture_size)
		var src := Rect2(
			(clipped.position.x + half) / float(_world.SIZE) * tex_size,
			(clipped.position.y + half) / float(_world.SIZE) * tex_size,
			clipped.size.x / float(_world.SIZE) * tex_size,
			clipped.size.y / float(_world.SIZE) * tex_size
		)
		var dest := Rect2((clipped.position - view_world.position) * px_per_m, clipped.size * px_per_m)
		draw_texture_rect_region(_world.map_texture, dest, src, Color.WHITE)
	_draw_grid(rect, view_world, px_per_m)
	_draw_track(rect, view_world, px_per_m)
	_draw_mesas(rect, view_world, px_per_m)
	_draw_entities(rect.get_center(), _view_center, px_per_m, true)
	_draw_scale(rect, px_per_m)
	_draw_compass(rect)
	draw_rect(rect.grow(-1.0), Color(0.9, 0.72, 0.4, 0.45), false, 2.0)


func _draw_grid(rect: Rect2, view_world: Rect2, px_per_m: float) -> void:
	var step := 100.0
	if _view_width > 900.0:
		step = 200.0
	elif _view_width < 330.0:
		step = 50.0
	var color := Color(0.08, 0.07, 0.05, 0.2)
	var start_x: float = ceil(view_world.position.x / step) * step
	var x: float = start_x
	while x <= view_world.end.x:
		var sx: float = (x - view_world.position.x) * px_per_m
		draw_line(Vector2(sx, 0.0), Vector2(sx, rect.size.y), color, 1.0)
		x += step
	var start_z: float = ceil(view_world.position.y / step) * step
	var z: float = start_z
	while z <= view_world.end.y:
		var sy: float = (z - view_world.position.y) * px_per_m
		draw_line(Vector2(0.0, sy), Vector2(rect.size.x, sy), color, 1.0)
		z += step


func _draw_track(rect: Rect2, view_world: Rect2, px_per_m: float) -> void:
	var points: Array = _world.TRACK_POINTS
	if points.size() < 2:
		return
	var first: Vector2 = points[0]
	var previous := _world_to_screen(first, view_world, px_per_m)
	for i in range(1, points.size()):
		var point: Vector2 = points[i]
		var current := _world_to_screen(point, view_world, px_per_m)
		draw_line(previous, current, Color(0.38, 0.26, 0.14, 0.55), 3.0, true)
		previous = current


func _draw_mesas(rect: Rect2, view_world: Rect2, px_per_m: float) -> void:
	for mesa in _world.mesa_colliders:
		var mp := _world_to_screen(Vector2(float(mesa["x"]), float(mesa["z"])), view_world, px_per_m)
		var radius := float(mesa["r"]) * px_per_m
		if mp.x + radius < -20.0 or mp.y + radius < -20.0 or mp.x - radius > rect.size.x + 20.0 or mp.y - radius > rect.size.y + 20.0:
			continue
		draw_circle(mp, radius, Color(0.3, 0.21, 0.13, 0.55))
		draw_circle(mp, radius * 0.58, Color(0.47, 0.34, 0.21, 0.55))


func _draw_entities(origin: Vector2, focus: Vector2, px_per_m: float, labels: bool) -> void:
	if _main == null:
		return
	var base_built: bool = bool(_main.base_system.built)
	if base_built:
		var base_pos: Vector3 = _main.base_system.get_site_position()
		var bp := _screen(origin, focus, px_per_m, base_pos)
		_draw_square(bp, 9.0, Color(0.18, 0.62, 0.28, 0.95), Color(0.86, 1.0, 0.84, 0.95))
		if labels:
			_draw_label(bp + Vector2(12.0, -10.0), "پایگاه", Color(0.86, 1.0, 0.84))
	for i in _main.warehouse_system.get_count():
		var wpos: Vector3 = _main.warehouse_system.get_warehouse_position(i)
		var wp := _screen(origin, focus, px_per_m, wpos)
		_draw_square(wp, 5.0, Color(0.48, 0.33, 0.18, 0.95), Color(0.94, 0.8, 0.52, 0.9))
	if _main.mine_system.state == IronMineScript.State.BUILT:
		var ipos: Vector3 = _main.mine_system.get_mine_position()
		var ip := _screen(origin, focus, px_per_m, ipos)
		draw_circle(ip, 7.0, Color(0.9, 0.42, 0.12, 0.95))
		draw_circle(ip, 3.0, Color(0.18, 0.12, 0.08, 0.95))
		if labels:
			_draw_label(ip + Vector2(11.0, -9.0), "معدن آهن", Color(1.0, 0.7, 0.36))
	if _main.stone_mine_system.state == StoneMineScript.State.BUILT:
		var spos: Vector3 = _main.stone_mine_system.get_mine_position()
		var sp := _screen(origin, focus, px_per_m, spos)
		_draw_square(sp, 7.0, Color(0.72, 0.68, 0.58, 0.95), Color(0.98, 0.94, 0.82, 0.95))
		if labels:
			_draw_label(sp + Vector2(11.0, -9.0), "معدن سنگ", Color(0.98, 0.94, 0.82))
	if _main.cold_storage != null and _main.cold_storage.is_built():
		var cold_pos: Vector3 = _main.cold_storage.site_position
		var cold := _screen(origin, focus, px_per_m, cold_pos)
		_draw_square(cold, 7.0, Color(0.28, 0.62, 0.74, 0.95), Color(0.86, 0.97, 1.0, 0.95))
		if labels:
			_draw_label(cold + Vector2(11.0, -9.0), "سردخانه", Color(0.86, 0.97, 1.0))
	var iron_clusters: Array = _main.mine_system._clusters
	for cluster in iron_clusters:
		var cp := _screen(origin, focus, px_per_m, Vector3(float(cluster["x"]), 0.0, float(cluster["z"])))
		draw_circle(cp, 2.2, Color(0.88, 0.42, 0.14, 0.55))
	var stone_clusters: Array = _main.stone_mine_system._stone_clusters
	for cluster in stone_clusters:
		var cp := _screen(origin, focus, px_per_m, Vector3(float(cluster["x"]), 0.0, float(cluster["z"])))
		draw_circle(cp, 2.2, Color(0.9, 0.84, 0.68, 0.5))
	for entry in _world.trees:
		if String(entry["state"]) != "standing":
			continue
		var tp: Vector3 = entry["pos"]
		var tsp := _screen(origin, focus, px_per_m, tp)
		if _offscreen(tsp):
			continue
		draw_circle(tsp, 2.0, Color(0.22, 0.4, 0.18, 0.75))
	for project in _main.wall_system.projects:
		var a: Vector3 = project.start_pos
		var b: Vector3 = project.end_pos
		var pa := _screen(origin, focus, px_per_m, a)
		var pb := _screen(origin, focus, px_per_m, b)
		var color := Color(0.78, 0.72, 0.55, 0.95) if project.complete else Color(0.7, 0.5, 0.28, 0.85)
		draw_line(pa, pb, Color(0.08, 0.07, 0.05, 0.8), 7.0, true)
		draw_line(pa, pb, color, 3.5, true)
	if base_built:
		var villagers: Array = _main.base_system.get_villagers()
		for npc in villagers:
			var np := _screen(origin, focus, px_per_m, npc.global_position)
			draw_circle(np, 2.8, Color(0.35, 0.9, 0.95, 0.95))
			draw_arc(np, 3.6, 0.0, TAU, 12, Color(0.03, 0.12, 0.14, 0.9), 1.0, true)
	if _main.animal_manager != null:
		var animals: Array = _main.animal_manager.get_animals()
		for animal in animals:
			if not is_instance_valid(animal) or not animal.is_alive():
				continue
			var ap := _screen(origin, focus, px_per_m, animal.global_position)
			if _offscreen(ap):
				continue
			draw_circle(ap, 2.2, Color(0.72, 0.48, 0.24, 0.92))
	var gun_pos: Vector3 = _main.gun.global_position
	var gp := _screen(origin, focus, px_per_m, gun_pos)
	_draw_cross(gp, 7.0, Color(1.0, 0.8, 0.24, 0.95))
	if labels:
		_draw_label(gp + Vector2(10.0, 14.0), "ضدهوایی", Color(1.0, 0.88, 0.52))
	if _main.helicopter != null:
		var heli_pos: Vector3 = _main.helicopter.global_position
		var hp := _screen(origin, focus, px_per_m, heli_pos)
		if not _offscreen(hp):
			var heli_fwd: Vector3 = _main.helicopter.get_forward()
			var heli_dir := Vector2(heli_fwd.x, heli_fwd.z).normalized()
			if heli_dir.length_squared() < 0.01:
				heli_dir = Vector2(0.0, -1.0)
			_draw_triangle(hp, heli_dir, 8.0, Color(0.55, 0.95, 0.9, 0.95))
			draw_circle(hp, 2.2, Color(0.95, 1.0, 0.98, 0.95))
			if labels:
				_draw_label(hp + Vector2(11.0, -10.0), "هلیکوپتر", Color(0.7, 1.0, 0.95))
	if _main.tank != null:
		var tank_pos: Vector3 = _main.tank.global_position
		var tp := _screen(origin, focus, px_per_m, tank_pos)
		if not _offscreen(tp):
			var tank_fwd: Vector3 = _main.tank.get_forward()
			var tank_dir := Vector2(tank_fwd.x, tank_fwd.z).normalized()
			if tank_dir.length_squared() < 0.01:
				tank_dir = Vector2(0.0, -1.0)
			var tank_col := Color(0.82, 0.72, 0.34, 0.95) if float(_main.tank.health) > 0.0 else Color(0.5, 0.42, 0.36, 0.95)
			_draw_square(tp, 5.5, tank_col, Color(0.98, 0.94, 0.78, 0.95))
			draw_line(tp, tp + tank_dir * 11.0, tank_col, 2.4)
			if labels:
				_draw_label(tp + Vector2(11.0, -10.0), "تانک کرار", Color(1.0, 0.9, 0.6))
	for plane in _main.planes:
		if not bool(plane.alive) or bool(plane.dying):
			continue
		var pp := _screen(origin, focus, px_per_m, plane.global_position)
		var fwd: Vector3 = plane.forward
		var dir := Vector2(fwd.x, fwd.z).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector2(0.0, -1.0)
		_draw_triangle(pp, dir, 7.0, Color(1.0, 0.25, 0.18, 0.95))
	var second: Vector3 = _world.get_second_castle_site()
	var sp2 := _screen(origin, focus, px_per_m, second)
	var second_radius := 48.0 * px_per_m
	_draw_dashed_circle(sp2, second_radius, Color(0.95, 0.78, 0.35, 0.7), 1.8)
	if labels:
		_draw_label(sp2 + Vector2(second_radius * 0.72, -second_radius * 0.72), "محوطه‌ی قلعه‌ی دوم", Color(1.0, 0.86, 0.5))
	if mode == Mode.STRATEGIC:
		var ppos: Vector3 = _focus_position()
		var pp2 := _screen(origin, focus, px_per_m, ppos)
		var fwd2: Vector3 = _player_forward()
		var dir2 := Vector2(fwd2.x, fwd2.z).normalized()
		if dir2.length_squared() < 0.01:
			dir2 = Vector2(0.0, -1.0)
		_draw_player_arrow(pp2, dir2, 1.0)
		_draw_label(pp2 + Vector2(12.0, -12.0), "سرباز", Color(0.9, 0.96, 1.0))
	for i in markers.size():
		var marker: Vector3 = markers[i]
		var mp := _screen(origin, focus, px_per_m, marker)
		if mode == Mode.MINIMAP and not is_marker_in_minimap_range(marker):
			_draw_minimap_edge_marker(mp)
		else:
			_draw_pin(mp, i + 1)


func _draw_minimap_overlay(rect: Rect2, rot: float) -> void:
	var center := rect.get_center()
	var arrow := PackedVector2Array([
		center + Vector2(0.0, -10.0),
		center + Vector2(-7.5, 8.0),
		center + Vector2(0.0, 4.0),
		center + Vector2(7.5, 8.0),
	])
	draw_colored_polygon(arrow, Color(0.98, 0.98, 0.92, 0.98))
	draw_polyline(arrow, Color(0.04, 0.06, 0.05, 0.95), 1.6, true)
	var north := Vector2(0.0, -1.0).rotated(rot)
	var npos := center + north * (rect.size.x * 0.5 - 19.0)
	if _font != null:
		draw_string_outline(_font, npos + Vector2(-5.0, 5.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color(0.02, 0.03, 0.02, 0.9))
		draw_string(_font, npos + Vector2(-5.0, 5.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.9, 0.62))
	draw_rect(Rect2(Vector2.ZERO, rect.size).grow(-1.0), Color(0.95, 0.72, 0.35, 0.55), false, 2.0)
	draw_rect(Rect2(Vector2.ZERO, rect.size).grow(-5.0), Color(0.02, 0.03, 0.03, 0.42), false, 1.0)
	draw_circle(center, 2.0, Color(0.95, 0.95, 0.86, 0.7))


func _draw_scale(rect: Rect2, px_per_m: float) -> void:
	if _font == null:
		return
	var meters := 50.0
	for candidate in [50.0, 100.0, 200.0, 400.0, 800.0]:
		if candidate * px_per_m <= 180.0:
			meters = candidate
	var length := meters * px_per_m
	var start := Vector2(22.0, rect.size.y - 26.0)
	draw_line(start, start + Vector2(length, 0.0), Color(0.95, 0.92, 0.78, 0.9), 2.0, true)
	draw_line(start, start + Vector2(0.0, -5.0), Color(0.95, 0.92, 0.78, 0.9), 2.0, true)
	draw_line(start + Vector2(length, 0.0), start + Vector2(length, -5.0), Color(0.95, 0.92, 0.78, 0.9), 2.0, true)
	var text := "%s متر" % _fa(str(int(meters)))
	draw_string_outline(_font, start + Vector2(0.0, 18.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0.02, 0.03, 0.02, 0.9))
	draw_string(_font, start + Vector2(0.0, 18.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.95, 0.92, 0.78))


func _draw_compass(rect: Rect2) -> void:
	if _font == null:
		return
	var pos := Vector2(rect.size.x - 34.0, 28.0)
	draw_circle(pos + Vector2(0.0, -8.0), 15.0, Color(0.04, 0.05, 0.04, 0.72))
	draw_arc(pos + Vector2(0.0, -8.0), 15.0, 0.0, TAU, 28, Color(0.95, 0.74, 0.36, 0.7), 1.5, true)
	draw_line(pos + Vector2(0.0, 2.0), pos + Vector2(0.0, -16.0), Color(0.98, 0.86, 0.56, 0.95), 2.0)
	draw_colored_polygon(PackedVector2Array([pos + Vector2(0.0, -20.0), pos + Vector2(-4.0, -12.0), pos + Vector2(4.0, -12.0)]), Color(0.98, 0.86, 0.56, 0.95))
	draw_string(_font, pos + Vector2(-5.0, 18.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.98, 0.88, 0.64))


func _draw_label(pos: Vector2, text: String, color: Color) -> void:
	if _font == null:
		return
	draw_string_outline(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color(0.02, 0.03, 0.02, 0.9))
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)


func _draw_square(center: Vector2, half: float, fill: Color, border: Color) -> void:
	var rect := Rect2(center - Vector2(half, half), Vector2(half * 2.0, half * 2.0))
	draw_rect(rect, fill, true)
	draw_rect(rect, border, false, 1.5)


func _draw_cross(center: Vector2, half: float, color: Color) -> void:
	draw_line(center + Vector2(-half, 0.0), center + Vector2(half, 0.0), color, 2.2, true)
	draw_line(center + Vector2(0.0, -half), center + Vector2(0.0, half), color, 2.2, true)


func _draw_triangle(center: Vector2, direction: Vector2, size_value: float, color: Color) -> void:
	var dir := direction.normalized()
	var side := Vector2(-dir.y, dir.x)
	var points := PackedVector2Array([
		center + dir * size_value,
		center - dir * size_value * 0.6 + side * size_value * 0.7,
		center - dir * size_value * 0.6 - side * size_value * 0.7,
	])
	draw_colored_polygon(points, color)


func _draw_player_arrow(center: Vector2, direction: Vector2, scale_value: float) -> void:
	var dir := direction.normalized()
	var side := Vector2(-dir.y, dir.x)
	var points := PackedVector2Array([
		center + dir * 12.0 * scale_value,
		center - dir * 7.0 * scale_value + side * 8.0 * scale_value,
		center - dir * 3.0 * scale_value,
		center - dir * 7.0 * scale_value - side * 8.0 * scale_value,
	])
	draw_colored_polygon(points, Color(0.98, 0.98, 0.92, 0.98))
	draw_polyline(points, Color(0.03, 0.05, 0.04, 0.95), 1.8, true)


func _draw_pin(center: Vector2, number_value: int) -> void:
	var top := center + Vector2(0.0, -13.0)
	draw_line(center, top, Color(0.04, 0.03, 0.02, 0.9), 3.0, true)
	draw_circle(top, 8.0, Color(0.98, 0.68, 0.18, 0.98))
	draw_arc(top, 8.0, 0.0, TAU, 20, Color(0.1, 0.07, 0.03, 0.95), 1.5, true)
	if _font != null:
		var text := _fa(str(number_value))
		draw_string(_font, top + Vector2(-4.0, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.08, 0.06, 0.03))


## GTA-style edge marker: out-of-range pins become direction arrows pinned to the
## minimap rim, so the player still sees where the marker is without a pin.
func _draw_minimap_edge_marker(center: Vector2) -> void:
	var dir := center.normalized()
	if dir.length_squared() < 0.0001:
		dir = Vector2(0.0, -1.0)
	var edge := minf(size.x, size.y) * 0.5 - 18.0
	var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.006)
	var tip := dir * edge
	var base := tip - dir * 14.0
	var side := Vector2(-dir.y, dir.x)
	var points := PackedVector2Array([
		tip,
		base + side * 7.5,
		base - dir * 2.0,
		base - side * 7.5,
	])
	var outline := PackedVector2Array([tip, base + side * 7.5, base - dir * 2.0, base - side * 7.5, tip])
	draw_circle(base - dir * 1.0, 10.0, Color(0.98, 0.72, 0.24, 0.10 + pulse * 0.14))
	draw_colored_polygon(points, Color(0.98, 0.78, 0.32, 0.94))
	draw_polyline(outline, Color(0.14, 0.08, 0.02, 0.95), 1.4, true)


func is_marker_in_minimap_range(pos: Vector3) -> bool:
	var focus := _focus_position()
	return Vector2(pos.x - focus.x, pos.z - focus.z).length() <= MINIMAP_RANGE


func _draw_dashed_circle(center: Vector2, radius: float, color: Color, width: float) -> void:
	if radius < 3.0:
		return
	var segments := 32
	for i in segments:
		if i % 2 == 0:
			var a0 := TAU * float(i) / float(segments)
			var a1 := TAU * float(i + 1) / float(segments)
			draw_arc(center, radius, a0, a1, 3, color, width, true)


func _screen(origin: Vector2, focus: Vector2, px_per_m: float, pos: Vector3) -> Vector2:
	return origin + Vector2((pos.x - focus.x) * px_per_m, (pos.z - focus.y) * px_per_m)


func _offscreen(pos: Vector2) -> bool:
	return pos.x < -40.0 or pos.y < -40.0 or pos.x > size.x + 40.0 or pos.y > size.y + 40.0


func _world_to_screen(pos: Vector2, view_world: Rect2, px_per_m: float) -> Vector2:
	return (pos - view_world.position) * px_per_m


func _screen_to_world(screen: Vector2) -> Vector2:
	var px_per_m := size.x / maxf(1.0, _view_width)
	var view_h := size.y / px_per_m
	var view_origin := _view_center - Vector2(_view_width * 0.5, view_h * 0.5)
	return view_origin + screen / px_per_m


func _place_marker_at(screen: Vector2) -> void:
	var world_pos := _screen_to_world(screen)
	var half := float(_world.SIZE) * 0.5
	if absf(world_pos.x) > half or absf(world_pos.y) > half:
		return
	add_marker_world(Vector3(world_pos.x, 0.0, world_pos.y))


func _remove_marker_at(screen: Vector2) -> void:
	var px_per_m := size.x / maxf(1.0, _view_width)
	var view_h := size.y / px_per_m
	var view_world := Rect2(_view_center.x - _view_width * 0.5, _view_center.y - view_h * 0.5, _view_width, view_h)
	var best := -1
	var best_dist := 20.0
	for i in markers.size():
		var marker: Vector3 = markers[i]
		var mp := _world_to_screen(Vector2(marker.x, marker.z), view_world, px_per_m)
		var d := mp.distance_to(screen)
		if d < best_dist:
			best_dist = d
			best = i
	if best >= 0:
		markers.remove_at(best)
		queue_redraw()


func _clamp_view_center() -> void:
	if size.x <= 1.0 or size.y <= 1.0 or _world == null:
		return
	var half := float(_world.SIZE) * 0.5
	var px_per_m := size.x / maxf(1.0, _view_width)
	var view_h := size.y / px_per_m
	if _view_width >= float(_world.SIZE):
		_view_center.x = 0.0
	else:
		_view_center.x = clampf(_view_center.x, -half + _view_width * 0.5, half - _view_width * 0.5)
	if view_h >= float(_world.SIZE):
		_view_center.y = 0.0
	else:
		_view_center.y = clampf(_view_center.y, -half + view_h * 0.5, half - view_h * 0.5)


func _focus_position() -> Vector3:
	if _player != null and _player.active:
		return _player.global_position
	if _main != null and _main.gun != null:
		return _main.gun.global_position
	if _player != null:
		return _player.global_position
	return Vector3.ZERO


func _player_forward() -> Vector3:
	if _player != null:
		return _player.get_forward_direction()
	return Vector3(0.0, 0.0, -1.0)


func _minimap_rotation() -> float:
	var fwd := _player_forward()
	return -atan2(fwd.x, -fwd.z)


func _fa(value: String) -> String:
	var digits := {
		"0": "۰", "1": "۱", "2": "۲", "3": "۳", "4": "۴",
		"5": "۵", "6": "۶", "7": "۷", "8": "۸", "9": "۹",
	}
	var out := ""
	for character in value:
		out += String(digits.get(character, character))
	return out


