class_name WallSystem
extends Node3D

const WallDefinitionScript := preload("res://scripts/wall_definition.gd")
## Two-click wall planning, modular projects, worker assignment and save data.

signal plan_changed
signal project_changed

const WallProjectScript := preload("res://scripts/wall_project.gd")
const NpcPathServiceScript := preload("res://scripts/npc_path_service.gd")
const TerrainFitScript := preload("res://scripts/terrain_fit.gd")
const MIN_LENGTH := 4.0
const MAX_LENGTH := 100.0
const SNAP_DISTANCE := 2.8
const HOVER_LENGTH := 6.0

enum PlanState { IDLE, START, END, CONFIRM }

var plan_state: PlanState = PlanState.IDLE
var tier_index: int = 0
var plan_valid: bool = false
var plan_reason: String = ""
var plan_start := Vector3.ZERO
var plan_end := Vector3.ZERO
var projects: Array = []
var selected_project: int = 0

var _world: DesertWorld
var _clock
var _base
var _main
var _preview: Node3D
var _preview_mat: StandardMaterial3D
var _preview_mat_bad: StandardMaterial3D
var _preview_mesh: BoxMesh
var _preview_edge_mat: StandardMaterial3D
var _preview_edges: Array[MeshInstance3D] = []
var _preview_slices: Array[MeshInstance3D] = []
var _plan_slope_report: Dictionary = {}
var _start_marker: Node3D
var _start_mat: StandardMaterial3D
var _extra_avoid: Array[Vector3] = []


func setup(world: DesertWorld, clock, base, main) -> void:
	_world = world
	_clock = clock
	_base = base
	_main = main


func start_placing(tier: int) -> void:
	tier_index = clampi(tier, 0, WallDefinitionScript.tier_count() - 1)
	plan_state = PlanState.START
	plan_valid = false
	plan_reason = "روی زمین کلیک کنید: نقطه شروع دیوار"
	plan_start = Vector3.ZERO
	plan_end = Vector3.ZERO
	_clear_preview()
	_clear_start_marker()
	plan_changed.emit()


func cancel_planning() -> void:
	plan_state = PlanState.IDLE
	plan_valid = false
	plan_reason = ""
	_clear_preview()
	_clear_start_marker()
	plan_changed.emit()


func handle_click(point: Vector3) -> void:
	match plan_state:
		PlanState.START:
			plan_start = _snap_wall_point(point)
			_create_start_marker(plan_start)
			plan_state = PlanState.END
			plan_reason = "حرکت کنید و کلیک دوم: نقطه پایان دیوار"
		PlanState.END:
			plan_end = _snap_wall_point(point)
			plan_state = PlanState.CONFIRM
			_update_plan_preview()
			_update_start_marker_color(plan_valid)
		PlanState.CONFIRM:
			if plan_valid:
				confirm_plan()
		PlanState.IDLE:
			pass


func update_aim(point: Vector3, facing: Vector3 = Vector3.ZERO) -> void:
	match plan_state:
		PlanState.START:
			# Hover ghost: sits under the aim point and extends along the player's
			# facing direction until the first click fixes the wall start.
			plan_start = _snap_wall_point(point)
			var dir := Vector3(facing.x, 0.0, facing.z)
			if dir.length_squared() < 0.01:
				dir = Vector3.FORWARD
			plan_end = plan_start + dir.normalized() * HOVER_LENGTH
			plan_end.y = _world.height_at(plan_end.x, plan_end.z) if _world != null else plan_end.y
			_update_plan_preview()
		PlanState.END:
			plan_end = _snap_wall_point(point)
			_update_plan_preview()
			_update_start_marker_color(plan_valid)
		PlanState.CONFIRM:
			if not plan_valid:
				plan_end = _snap_wall_point(point)
				_update_plan_preview()
				_update_start_marker_color(plan_valid)


func confirm_plan() -> bool:
	if plan_state != PlanState.CONFIRM or not plan_valid:
		return false
	if _main != null and not _main.has_stone_for_wall(1):
		_main.hud.show_toast("برای شروع دیوار حداقل یک واحد سنگ لازم است")
		return false
	var project = WallProjectScript.new()
	project.name = "WallProject%d" % (projects.size() + 1)
	add_child(project)
	var id := projects.size()
	project.configure(self, id, plan_start, plan_end, tier_index)
	project.completed.connect(_on_project_completed.bind(project))
	projects.append(project)
	selected_project = projects.size() - 1
	_clear_preview()
	_clear_start_marker()
	plan_state = PlanState.IDLE
	plan_valid = false
	plan_reason = ""
	project_changed.emit()
	if _main != null:
		_main.hud.show_toast("پروژه دیوار ثبت شد؛ از منوی Esc کارگر اعزام کنید")
	return true


func _update_plan_preview() -> void:
	if _start_marker != null and is_instance_valid(_start_marker):
		_start_marker.global_position = plan_start
	plan_valid = false
	plan_reason = ""
	_plan_slope_report = {}
	var length := _length()
	if length < 0.01:
		_clear_preview()
		return
	if _world != null and length > 0.05:
		_plan_slope_report = TerrainFitScript.wall_slope_report(_world, plan_start, plan_end)
	if length < MIN_LENGTH:
		plan_reason = "دیوار باید حداقل ۴ متر طول داشته باشد"
	elif length > MAX_LENGTH:
		plan_reason = "حداکثر طول دیوار ۱۰۰ متر است"
	elif _world != null:
		plan_reason = _validate_plan()
	plan_valid = plan_reason == "" and _world != null
	if plan_valid:
		plan_reason = "مسیر قابل ساخت است"
	_build_preview()


func _validate_plan() -> String:
	var length := _length()
	# Any 1 m stretch of the wall line steeper than 45 degrees is invalid.
	if _plan_slope_report.is_empty():
		_plan_slope_report = TerrainFitScript.wall_slope_report(_world, plan_start, plan_end)
	if not bool(_plan_slope_report.get("valid", true)):
		return "شیب زمین در بخشی از مسیر بیش از ۴۵ درجه است"
	var samples := maxi(2, ceili(length / 1.5))
	for i in samples + 1:
		var t := float(i) / float(samples)
		var p := plan_start.lerp(plan_end, t)
		if _world.track_distance(p.x, p.z) < 2.6:
			return "دیوار روی جاده قرار نمی‌گیرد"
		for tree in _world.trees:
			var tp: Vector3 = tree["pos"]
			if Vector2(tp.x - p.x, tp.z - p.z).length() < 1.35:
				return "درخت یا صخره در مسیر دیوار است"
		for obstacle in _world.rock_obstacles:
			var ox := float(obstacle["x"])
			var oz := float(obstacle["z"])
			if Vector2(ox - p.x, oz - p.z).length() < 1.2:
				return "صخره در مسیر دیوار است"
		for avoid in _extra_avoid:
			if Vector2(avoid.x - p.x, avoid.z - p.z).length() < 2.0:
				return "دیوار با ساختمان موجود برخورد دارد"
	for project in projects:
		if _point_near_project(plan_start, project) or _point_near_project(plan_end, project):
			continue
		if _segment_near_line(project.start_pos, project.end_pos, plan_start, plan_end, float(project.tier["thickness"]) * 0.5 + 0.35):
			return "دیوار با پروژه‌ی دیوار دیگری برخورد دارد"
	return ""


func _snap_wall_point(point: Vector3) -> Vector3:
	var best := point
	var best_dist := SNAP_DISTANCE
	for project in projects:
		var a := Vector2(project.start_pos.x, project.start_pos.z)
		var b := Vector2(project.end_pos.x, project.end_pos.z)
		var q := Vector2(point.x, point.z)
		var closest := Geometry2D.get_closest_point_to_segment(q, a, b)
		var d := q.distance_to(closest)
		if d < best_dist:
			best_dist = d
			best = Vector3(closest.x, 0.0, closest.y)
			best.y = _world.height_at(best.x, best.z) if _world != null else point.y
	return best


func _point_near_project(point: Vector3, project) -> bool:
	var a := Vector2(project.start_pos.x, project.start_pos.z)
	var b := Vector2(project.end_pos.x, project.end_pos.z)
	var q := Vector2(point.x, point.z)
	var closest := Geometry2D.get_closest_point_to_segment(q, a, b)
	return q.distance_to(closest) < float(project.tier["thickness"]) * 0.5 + 1.0


func _create_start_marker(point: Vector3) -> void:
	_clear_start_marker()
	_start_marker = Node3D.new()
	_start_marker.name = "WallStartMarker"
	add_child(_start_marker)
	_start_marker.global_position = point
	_start_mat = StandardMaterial3D.new()
	_start_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_start_mat.albedo_color = Color(0.33, 0.88, 0.54, 0.42)
	_start_mat.emission_enabled = true
	_start_mat.emission = Color.html("#54e08a")
	_start_mat.emission_energy_multiplier = 0.78
	_start_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pillar := CylinderMesh.new()
	pillar.top_radius = 0.06
	pillar.bottom_radius = 0.13
	pillar.height = 2.5
	pillar.radial_segments = 12
	var mesh := MeshInstance3D.new()
	mesh.mesh = pillar
	mesh.material_override = _start_mat
	mesh.position.y = 1.25
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_start_marker.add_child(mesh)
	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = 0.62
	ring_mesh.bottom_radius = 0.62
	ring_mesh.height = 0.055
	ring_mesh.radial_segments = 28
	var ring := MeshInstance3D.new()
	ring.mesh = ring_mesh
	ring.material_override = _start_mat
	ring.position.y = 0.04
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_start_marker.add_child(ring)
	var label := Label3D.new()
	label.text = "شروع دیوار"
	label.font = load("res://fonts/Vazirmatn-Bold.ttf") as Font
	label.font_size = 42
	label.pixel_size = 0.009
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color.html("#d9ffe7")
	label.outline_modulate = Color.html("#153222")
	label.outline_size = 8
	label.position.y = 2.8
	_start_marker.add_child(label)


func _update_start_marker_color(valid: bool) -> void:
	if _start_mat == null:
		return
	var col := Color.html("#54e08a") if valid else Color.html("#ff5142")
	_start_mat.albedo_color = Color(col.r, col.g, col.b, 0.42)
	_start_mat.emission = col


func _clear_start_marker() -> void:
	if _start_marker != null and is_instance_valid(_start_marker):
		_start_marker.queue_free()
	_start_marker = null
	_start_mat = null


func _make_preview_material(color: Color, energy: float = 0.35) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission_energy_multiplier = energy
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(color.r, color.g, color.b, 0.28)
	mat.emission = color
	return mat


func _build_preview() -> void:
	if _preview == null or not is_instance_valid(_preview):
		_preview = Node3D.new()
		_preview.name = "WallPreview"
		add_child(_preview)
		_preview_mat = _make_preview_material(Color.html("#54e08a"))
		_preview_mat_bad = _make_preview_material(Color.html("#ff4b3a"))
		_preview_edge_mat = _make_preview_material(Color.html("#54e08a"), 0.6)
		_preview_mesh = BoxMesh.new()
		_preview_slices.clear()
	for slice in _preview_slices:
		if is_instance_valid(slice):
			slice.queue_free()
	_preview_slices.clear()
	var dir := Vector3(plan_end.x - plan_start.x, 0.0, plan_end.z - plan_start.z)
	var length := dir.length()
	if length < 0.05:
		return
	dir = dir / length
	_preview.global_position = plan_start
	_preview.rotation.y = atan2(-dir.z, dir.x)
	var tier := WallDefinitionScript.get_tier(tier_index)
	var height := float(tier["height"])
	var thickness := float(tier["thickness"])
	var half_t := thickness * 0.5 + 0.09
	var cols := maxi(1, ceili(length / 1.5))
	var col_w := length / float(cols)
	var normal := Vector3(-dir.z, 0.0, dir.x)
	var start_y := plan_start.y
	if _world != null:
		start_y = _world.height_at(plan_start.x, plan_start.z)
	var bad_ranges: Array = _plan_slope_report.get("bad_ranges", [])
	var only_slope_bad := not plan_valid and not bad_ranges.is_empty()
	for i in cols:
		var x0 := float(i) * col_w
		var x1 := x0 + col_w
		var xc := (x0 + x1) * 0.5
		var hi := -INF
		var lo := INF
		for sx in [x0, xc, x1]:
			for sz in [-half_t, 0.0, half_t]:
				var wx: float = plan_start.x + dir.x * float(sx) + normal.x * float(sz)
				var wz: float = plan_start.z + dir.z * float(sx) + normal.z * float(sz)
				var h: float = TerrainFitScript.height_at(_world, wx, wz)
				hi = maxf(hi, h)
				lo = minf(lo, h)
		var base := hi + 0.02 - start_y
		var bottom := lo - start_y - 0.25
		var col_bad := not plan_valid
		if only_slope_bad:
			col_bad = false
			for r in bad_ranges:
				if x1 > float(r[0]) - 0.001 and x0 < float(r[1]) + 0.001:
					col_bad = true
					break
		var mat := _preview_mat_bad if col_bad else _preview_mat
		# Wall body slice.
		var body := MeshInstance3D.new()
		body.name = "SliceBody%d" % i
		var body_box := BoxMesh.new()
		body_box.size = Vector3(col_w * 0.99, height, thickness)
		body.mesh = body_box
		body.material_override = mat
		body.position = Vector3(xc, base + height * 0.5, 0.0)
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_preview.add_child(body)
		_preview_slices.append(body)
		# Foundation skirt slice filling down to the local ground.
		var skirt := MeshInstance3D.new()
		skirt.name = "SliceSkirt%d" % i
		var skirt_box := BoxMesh.new()
		skirt_box.size = Vector3(col_w * 0.99, maxf(0.06, base - bottom), thickness + 0.18)
		skirt.mesh = skirt_box
		skirt.material_override = mat
		skirt.position = Vector3(xc, (base + bottom) * 0.5, 0.0)
		skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_preview.add_child(skirt)
		_preview_slices.append(skirt)


func _clear_preview() -> void:
	if _preview != null and is_instance_valid(_preview):
		_preview.queue_free()
	_preview = null
	_preview_mat = null
	_preview_mat_bad = null
	_preview_mesh = null
	_preview_edge_mat = null
	_preview_edges.clear()
	_preview_slices.clear()


func _length() -> float:
	return Vector2(plan_end.x - plan_start.x, plan_end.z - plan_start.z).length()


func get_plan_info() -> String:
	if plan_state == PlanState.IDLE:
		return ""
	var length := _length()
	var tier := WallDefinitionScript.get_tier(tier_index)
	var workers := WallDefinitionScript.max_workers(length)
	var stone := WallDefinitionScript.stone_cost(length, tier_index)
	var hours := WallDefinitionScript.required_work(length, tier_index) / float(maxi(1, workers))
	return "%s  •  طول %.1f متر  •  سنگ %d  •  کارگر %d  •  زمان %.1f ساعت" % [String(tier["name"]), length, stone, workers, hours]


func assign_workers(project_index: int) -> int:
	if project_index < 0 or project_index >= projects.size():
		return 0
	var project = projects[project_index]
	_prune_project_workers(project, project_index)
	if project.complete or project.paused:
		return 0
	var max_slots: int = project.get_worker_slots()
	var count: int = project.workers.size()
	for npc in _base.get_villagers():
		if count >= max_slots:
			break
		if project.workers.has(npc._index):
			continue
		if not npc.can_accept_wall_task():
			continue
		var slot: int = count
		var pos: Vector3 = project.get_slot_position(slot, max_slots)
		var face: Vector3 = project.get_face_position(slot)
		if npc.command_wall(self, project_index, slot, pos, face):
			project.workers.append(npc._index)
			count += 1
	project_changed.emit()
	return count


func _prune_project_workers(project, project_index: int) -> void:
	if _base == null:
		return
	var villagers: Array = _base.get_villagers()
	var kept: Array[int] = []
	for idx in project.workers:
		if idx >= 0 and idx < villagers.size():
			var npc = villagers[idx]
			if npc.task == "wall" and npc._wall_project == project_index:
				kept.append(idx)
	project.workers = kept


func stop_project_workers(project_index: int) -> void:
	if project_index < 0 or project_index >= projects.size():
		return
	var project = projects[project_index]
	for idx in project.workers:
		if _base != null and idx >= 0 and idx < _base.get_villagers().size():
			_base.get_villagers()[idx].stop_wall_task()
	project.workers.clear()


func set_project_paused(project_index: int, value: bool) -> void:
	if project_index < 0 or project_index >= projects.size():
		return
	var project = projects[project_index]
	project.paused = value
	if value:
		project.paused_reason = "توقف دستی"
	else:
		project.paused_reason = ""
	project_changed.emit()


func cancel_project(project_index: int) -> void:
	if project_index < 0 or project_index >= projects.size():
		return
	var project = projects[project_index]
	stop_project_workers(project_index)
	project.queue_free()
	projects.remove_at(project_index)
	selected_project = clampi(selected_project, 0, maxi(0, projects.size() - 1))
	for i in projects.size():
		projects[i].project_id = i
	project_changed.emit()


func spend_stone(amount: int) -> bool:
	if amount <= 0:
		return true
	if _main == null or not _main.has_stone_for_wall(amount):
		return false
	_main.consume_stone_for_wall(amount)
	return true


func get_project_face_point(project_index: int, slot: int) -> Vector3:
	if project_index < 0 or project_index >= projects.size():
		return Vector3.ZERO
	return projects[project_index].get_face_position(slot)


func get_selected_project_index() -> int:
	if projects.is_empty():
		return -1
	selected_project = clampi(selected_project, 0, projects.size() - 1)
	return selected_project


func get_first_incomplete_project() -> int:
	for i in projects.size():
		if not projects[i].complete:
			return i
	return -1


func select_next_project() -> void:
	if projects.is_empty():
		selected_project = 0
		return
	selected_project = (get_selected_project_index() + 1) % projects.size()
	project_changed.emit()


func get_project_summary(project_index: int) -> Dictionary:
	if project_index < 0 or project_index >= projects.size():
		return {}
	var project = projects[project_index]
	_prune_project_workers(project, project_index)
	var active: int = project.get_active_workers(_base.get_villagers()) if _base != null else 0
	return {
		"name": String(project.tier["name"]),
		"tier": project.tier_index + 1,
		"length": project.length,
		"progress": project.progress,
		"phase": WallDefinitionScript.phase_name(project.progress),
		"workers": project.workers.size(),
		"active_workers": active,
		"max_workers": project.get_worker_slots(),
		"remaining": project.get_estimated_remaining(active),
		"status": "تکمیل" if project.complete else ("متوقف" if project.paused else ("در حال ساخت" if project.progress > 0.0 else "در انتظار کارگر")),
		"paused_reason": project.paused_reason,
		"complete": project.complete,
		"paused": project.paused,
	}


func _process(delta: float) -> void:
	if projects.is_empty() or _clock == null or _base == null:
		return
	var hours: float = _clock.game_hours_for(delta)
	for project in projects:
		project.tick(hours, _base.get_villagers())


func _on_project_completed(project) -> void:
	for idx in project.workers:
		if _base != null and idx >= 0 and idx < _base.get_villagers().size():
			_base.get_villagers()[idx].stop_wall_task()
	project.workers.clear()
	if _main != null:
		_main.hud.show_toast("دیوار %s تکمیل شد" % String(project.tier["name"]))
	project_changed.emit()


func plan_npc_route(from: Vector3, route: Array) -> Array:
	if route.is_empty():
		return route
	var obstacles := _path_obstacles()
	if obstacles.is_empty():
		return route
	var out: Array = []
	var current := from
	for target in route:
		var leg: Array = NpcPathServiceScript.predict(current, target, obstacles, _world)
		if leg.is_empty():
			# Fallback detour around wall ends. Only accepted when the result is
			# provably clear; otherwise return [] so the villager waits or the
			# task board picks another reachable target instead of ramming a wall.
			leg = _detour_segment(current, target)
			leg.append(target)
			if not NpcPathServiceScript.route_clear(current, leg, obstacles):
				return []
		for point in leg:
			if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.08:
				out.append(point)
		if not out.is_empty():
			current = out[out.size() - 1]
	return out


## True while the whole remaining route stays clear of every solid wall and
## parked vehicle the NPC capsule could hit.
func is_route_clear(from: Vector3, route: Array) -> bool:
	if route.is_empty():
		return true
	var obstacles := _path_obstacles()
	if obstacles.is_empty():
		return true
	return NpcPathServiceScript.route_clear(from, route, obstacles)


## Shortest navigable flat path length (INF when no safe route exists).
func path_cost(from: Vector3, target: Vector3) -> float:
	var obstacles := _path_obstacles()
	if obstacles.is_empty():
		return Vector2(target.x - from.x, target.z - from.z).length()
	return NpcPathServiceScript.travel_distance(from, target, obstacles, _world)


## Built wall projects plus ground-level parked vehicles (helicopter when it is
## not on a roof, and the tank). All are plain {a, b, half_width} blockers for
## the grid A*, so villagers walk around parked vehicles instead of sliding on
## their colliders.
func _path_obstacles() -> Array:
	var out: Array = []
	for project in projects:
		if project != null:
			out.append(project)
	if _main == null:
		return out
	var heli = _main.helicopter
	if heli != null and heli._collision_shape != null and not bool(heli._collision_shape.disabled):
		var hpos: Vector3 = heli.global_position
		var ground_y: float = _world.height_at(hpos.x, hpos.z) if _world != null else hpos.y
		if hpos.y - ground_y < 4.5:
			var hf: Vector3 = heli.get_forward()
			out.append({
				"a": Vector2(hpos.x - hf.x * 5.4, hpos.z - hf.z * 5.4),
				"b": Vector2(hpos.x + hf.x * 5.4, hpos.z + hf.z * 5.4),
				"half_width": 2.9,
			})
	var tank = _main.tank
	if tank != null and tank._collision_shape != null and not bool(tank._collision_shape.disabled):
		var tpos: Vector3 = tank.global_position
		var tf: Vector3 = tank.get_forward()
		out.append({
			"a": Vector2(tpos.x - tf.x * 2.8, tpos.z - tf.z * 2.8),
			"b": Vector2(tpos.x + tf.x * 2.8, tpos.z + tf.z * 2.8),
			"half_width": 1.8,
		})
	return out


func detour_route(points: Array) -> Array:
	## Inserts waypoints around built wall segments so villager paths do not cross walls.
	if points.size() < 2 or projects.is_empty():
		return points
	var out: Array = [points[0]]
	for i in range(1, points.size()):
		var a: Vector3 = out[out.size() - 1]
		var b: Vector3 = points[i]
		var detours := _detour_segment(a, b)
		for p in detours:
			out.append(p)
		out.append(b)
	return out


func _detour_segment(a: Vector3, b: Vector3) -> Array:
	var result: Array = []
	var current := a
	for attempt in 3:
		var hit := false
		for project in projects:
			if project.get_built_height() < 0.4:
				continue
			var p1 := Vector2(project.start_pos.x, project.start_pos.z)
			var p2 := Vector2(project.end_pos.x, project.end_pos.z)
			var q1 := Vector2(current.x, current.z)
			var q2 := Vector2(b.x, b.z)
			var cross: Variant = Geometry2D.segment_intersects_segment(q1, q2, p1, p2)
			if cross == null:
				continue
			var start_d := current.distance_to(project.start_pos)
			var end_d := current.distance_to(project.end_pos)
			var endpoint: Vector3 = project.start_pos if start_d <= end_d else project.end_pos
			var normal := Vector3(-project.dir.z, 0.0, project.dir.x).normalized()
			var side := signf((current - endpoint).dot(normal))
			if absf(side) < 0.01:
				side = 1.0
			var detour := endpoint + normal * side * (float(project.tier["thickness"]) * 0.5 + 1.35)
			detour.y = _world.height_at(detour.x, detour.z) if _world != null else endpoint.y
			result.append(detour)
			current = detour
			hit = true
			break
		if not hit:
			break
	return result


func get_save_data() -> Array:
	var out: Array = []
	for project in projects:
		out.append(project.get_save_data())
	return out


func restore(data: Array) -> void:
	for project in projects:
		if is_instance_valid(project):
			project.queue_free()
	projects.clear()
	for raw in data:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw
		var s: Array = entry.get("start", [0.0, 0.0, 0.0])
		var e: Array = entry.get("end", [0.0, 0.0, 5.0])
		var start := Vector3(float(s[0]), float(s[1]), float(s[2]))
		var end := Vector3(float(e[0]), float(e[1]), float(e[2]))
		var project = WallProjectScript.new()
		project.name = "WallProject%d" % (projects.size() + 1)
		add_child(project)
		var id := projects.size()
		project.configure(self, id, start, end, int(entry.get("tier", 0)))
		project.load_data(entry)
		project.completed.connect(_on_project_completed.bind(project))
		projects.append(project)
		for slot in project.workers.size():
			var idx: int = project.workers[slot]
			if _base != null and idx >= 0 and idx < _base.get_villagers().size():
				var pos: Vector3 = project.get_slot_position(slot, project.get_worker_slots())
				var face: Vector3 = project.get_face_position(slot)
				_base.get_villagers()[idx].command_wall(self, id, slot, pos, face)
	selected_project = maxi(0, get_first_incomplete_project())
	project_changed.emit()


func set_extra_avoid(points: Array[Vector3]) -> void:
	_extra_avoid = points


func _segment_near_line(a1: Vector3, a2: Vector3, b1: Vector3, b2: Vector3, radius: float) -> bool:
	var samples := 8
	for i in samples + 1:
		var p := a1.lerp(a2, float(i) / float(samples))
		var closest := Geometry3D.get_closest_point_to_segment(p, b1, b2)
		if Vector2(p.x - closest.x, p.z - closest.z).length() < radius:
			return true
	return false
