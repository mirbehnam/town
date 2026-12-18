class_name WarehouseSystem
extends Node3D
## Crusader-Kings-style warehouse plots.
## Each warehouse is a raised mosaic floor tile. The first tile is free-placed;
## every later tile snaps to a free edge-adjacent cell of the existing grid and
## may be rotated in 90-degree steps.

const TerrainFitScript := preload("res://scripts/terrain_fit.gd")

signal build_progressed(progress: float, stage: int)
signal build_completed(total: int)

const BUILD_TIME: float = 3.0
const TILE_SIZE: float = 5.0
const TILE_HEIGHT: float = 0.3
const STORAGE_CAPACITY: int = 360
const QUARTER_COUNT: int = 4
const QUARTER_CAPACITY: int = 90
const MAX_RESOURCE_TYPE: int = 2
const PLACE_AHEAD: float = 7.5
const BASE_MIN_RADIUS: float = 14.5
const MAX_MAP_RADIUS: float = 1900.0
const TRACK_CLEARANCE: float = 4.5
const MAX_SLOPE: float = 2.8

enum State { IDLE, PLACING, BUILDING, PAUSED_BUILD }

var state: State = State.IDLE
var placement_valid: bool = false
var placement_reason: String = ""
var warehouses: Array[Dictionary] = []

var _world: DesertWorld
var _fx: GameFx
var _mine: IronMineSystem
var _ghost: Node3D
var _ghost_mat: StandardMaterial3D
var _site: Node3D
var _site_stages: Array[Node3D] = []
var _site_pos := Vector3.ZERO
var _site_rot: float = 0.0
var _site_fit: Dictionary = {}
var _preview_fit: Dictionary = {}
var _build_elapsed: float = 0.0
var _cells_root: Node3D
var _cell_mat: StandardMaterial3D
var _mosaic_tex: ImageTexture
var _mosaic_mat: StandardMaterial3D

var _mat_stone_dark: StandardMaterial3D
var _mat_stone: StandardMaterial3D
var _mat_trim: StandardMaterial3D
var _mat_gold: StandardMaterial3D
var _mat_quarter_line: StandardMaterial3D
var _mat_log_a: StandardMaterial3D
var _mat_log_b: StandardMaterial3D
var _mat_ingot: StandardMaterial3D
var _mat_ingot_rust: StandardMaterial3D
var _mat_stone_block_a: StandardMaterial3D
var _mat_stone_block_b: StandardMaterial3D
var _mat_wood: StandardMaterial3D
var _mat_rope: StandardMaterial3D
var _mat_dirt: StandardMaterial3D
var _log_mesh: CylinderMesh
var _ingot_mesh: BoxMesh
var _stone_block_mesh: BoxMesh


func setup(world: DesertWorld, fx: GameFx, mine: IronMineSystem) -> void:
	_world = world
	_fx = fx
	_mine = mine


func _ready() -> void:
	_make_materials()
	_build_ghost()
	_cells_root = Node3D.new()
	_cells_root.name = "WarehouseAdjacentCells"
	_cells_root.visible = false
	add_child(_cells_root)


func _make_materials() -> void:
	_mat_stone_dark = _make_mat("#6f5e49", 0.95, 0.02)
	_mat_stone = _make_mat("#9c8666", 0.92, 0.03)
	_mat_trim = _make_mat("#b99a63", 0.75, 0.18)
	_mat_gold = _make_mat("#d3ad52", 0.42, 0.65)
	_mat_quarter_line = _make_mat("#6b4a2a", 0.55, 0.45)
	_mat_wood = _make_mat("#6d4b2d", 0.9, 0.0)
	_mat_rope = _make_mat("#b5a17c", 0.95, 0.0)
	_mat_dirt = _make_mat("#7a5c3e", 0.98, 0.0)

	_mat_log_a = _make_mat("#6e4b2c", 0.88, 0.0)
	_mat_log_b = _make_mat("#815a35", 0.9, 0.0)
	_mat_ingot = _make_mat("#9aa0a6", 0.55, 0.25)
	_mat_ingot_rust = _make_mat("#8b5a3c", 0.65, 0.15)
	_mat_stone_block_a = _make_mat("#b8ae9e", 0.94, 0.02)
	_mat_stone_block_b = _make_mat("#9a8f7f", 0.96, 0.02)

	_log_mesh = CylinderMesh.new()
	_log_mesh.top_radius = 0.17
	_log_mesh.bottom_radius = 0.17
	_log_mesh.height = 1.55
	_log_mesh.radial_segments = 12
	_log_mesh.rings = 1

	_ingot_mesh = BoxMesh.new()
	_ingot_mesh.size = Vector3(0.95, 0.2, 0.4)

	_stone_block_mesh = BoxMesh.new()
	_stone_block_mesh.size = Vector3(0.62, 0.34, 0.46)

	_mosaic_tex = _make_mosaic_texture()
	_mosaic_mat = StandardMaterial3D.new()
	_mosaic_mat.albedo_texture = _mosaic_tex
	_mosaic_mat.albedo_color = Color(1.0, 1.0, 1.0)
	_mosaic_mat.roughness = 0.62
	_mosaic_mat.metallic = 0.08

	var cell_tex := _make_cell_texture()
	_cell_mat = StandardMaterial3D.new()
	_cell_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cell_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_cell_mat.albedo_texture = cell_tex
	_cell_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.6)
	_cell_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cell_mat.disable_receive_shadows = true


func start_placing() -> void:
	if state != State.IDLE:
		return
	state = State.PLACING
	placement_valid = false
	placement_reason = ""
	_ghost.visible = true
	_cells_root.visible = not warehouses.is_empty()
	if not warehouses.is_empty():
		_refresh_adjacent_cells()


func cancel_placing() -> void:
	if state != State.PLACING:
		return
	state = State.IDLE
	_ghost.visible = false
	_cells_root.visible = false
	placement_valid = false
	placement_reason = ""


func update_preview(player_pos: Vector3, forward_dir: Vector3) -> void:
	if state != State.PLACING:
		return

	var flat_dir := Vector3(forward_dir.x, 0.0, forward_dir.z)
	if flat_dir.length_squared() < 0.01:
		flat_dir = Vector3(0.0, 0.0, 1.0)
	flat_dir = flat_dir.normalized()

	var aim_x := player_pos.x + flat_dir.x * PLACE_AHEAD
	var aim_z := player_pos.z + flat_dir.z * PLACE_AHEAD
	var rot := _snap_angle(atan2(flat_dir.x, flat_dir.z))

	if warehouses.is_empty():
		_place_ghost(aim_x, aim_z, rot)
		_evaluate_site(aim_x, aim_z)
	else:
		var cells := _collect_adjacent_cells()
		var best_valid := Vector2(INF, INF)
		var best_valid_dist := INF
		var best_any := Vector2(INF, INF)
		var best_any_dist := INF
		for cell in cells:
			var dist := Vector2(cell.x - aim_x, cell.y - aim_z).length_squared()
			if dist < best_any_dist:
				best_any = cell
				best_any_dist = dist
			if _site_reason(cell.x, cell.y) == "" and dist < best_valid_dist:
				best_valid = cell
				best_valid_dist = dist

		if best_valid.x != INF:
			_place_ghost(best_valid.x, best_valid.y, rot)
			_evaluate_site(best_valid.x, best_valid.y)
		elif best_any.x != INF:
			_place_ghost(best_any.x, best_any.y, rot)
			_evaluate_site(best_any.x, best_any.y)
		else:
			_place_ghost(aim_x, aim_z, rot)
			placement_valid = false
			placement_reason = "کنار انبارها جای خالی نیست"

	_apply_ghost_color()


## Direct placement helper (also used by the automated tests).
func update_preview_at(px: float, pz: float, rot_y: float = 0.0) -> void:
	if state != State.PLACING:
		return
	var rot := _snap_angle(rot_y)
	_place_ghost(px, pz, rot)
	if warehouses.is_empty():
		_evaluate_site(px, pz)
	elif not _is_adjacent_free(px, pz):
		placement_valid = false
		placement_reason = "فقط کنار انبارهای ساخته‌شده بسازید"
	else:
		_evaluate_site(px, pz)
	_apply_ghost_color()


func _fit_for(px: float, pz: float, rot: float) -> Dictionary:
	var half := TILE_SIZE * 0.5
	return TerrainFitScript.footprint_info(_world, Vector3(px, 0.0, pz), rot, Vector2(-half, -half), Vector2(half, half), 4, 4)


func _place_ghost(px: float, pz: float, rot: float) -> void:
	_preview_fit = _fit_for(px, pz, rot)
	var base_y: float = float(_preview_fit.get("base_y", _world.height_at(px, pz) if _world != null else 0.0))
	_ghost.global_position = Vector3(px, base_y, pz)
	_ghost.rotation.y = rot
	var skirt := _ghost.get_node_or_null("TerrainFoundation") as MeshInstance3D
	if skirt != null:
		TerrainFitScript.shape_foundation_mesh(skirt, _preview_fit, base_y, Vector2.ZERO, Vector2(TILE_SIZE - 0.14, TILE_SIZE - 0.14), 0.09)


func _apply_ghost_color() -> void:
	var col := Color.html("#54e08a") if placement_valid else Color.html("#ff5a4a")
	_ghost_mat.albedo_color = Color(col.r, col.g, col.b, 0.36)
	_ghost_mat.emission = col


func _evaluate_site(px: float, pz: float) -> void:
	placement_reason = _site_reason(px, pz)
	placement_valid = placement_reason == ""


func _site_reason(px: float, pz: float) -> String:
	var py := _world.height_at(px, pz)
	var r := Vector2(px, pz).length()
	var slope := (
		absf(_world.height_at(px + 2.5, pz) - _world.height_at(px - 2.5, pz))
		+ absf(_world.height_at(px, pz + 2.5) - _world.height_at(px, pz - 2.5))
	)

	if r < BASE_MIN_RADIUS:
		return "خارج از محدوده‌ی قرارگاه بسازید"
	if r > MAX_MAP_RADIUS:
		return "از محدوده‌ی نقشه خارج است"
	if _world.track_distance(px, pz) < TRACK_CLEARANCE:
		return "روی جاده‌ی تدارکاتی قابل ساخت نیست"
	if slope > MAX_SLOPE:
		return "زمین این نقطه شیب زیادی دارد"
	if _is_blocked(px, pz, py):
		return "اینجا مانع یا سازه‌ی دیگری هست"
	return ""


func _is_blocked(px: float, pz: float, py: float) -> bool:
	for m in _world.mesa_colliders:
		var mx: float = m["x"]
		var mz: float = m["z"]
		var mr: float = m["r"]
		if Vector2(px - mx, pz - mz).length() < mr + 4.0:
			return true

	if not _world.find_nearest_standing_tree(Vector3(px, py, pz), 5.4).is_empty():
		return true

	for rock in _world.rock_obstacles:
		var rx: float = rock["x"]
		var rz: float = rock["z"]
		var rr: float = rock["r"]
		if Vector2(px - rx, pz - rz).length() < rr + 2.8:
			return true

	if _mine != null and _mine.state != IronMineSystem.State.PLOT:
		var mp := _mine.get_mine_position()
		if Vector2(px - mp.x, pz - mp.z).length() < 7.5:
			return true

	for entry in warehouses:
		var wp: Vector3 = entry["pos"]
		if Vector2(px - wp.x, pz - wp.z).length() < TILE_SIZE * 0.5:
			return true

	return false


func _collect_adjacent_cells() -> Array[Vector2]:
	var cells: Array[Vector2] = []
	var seen := {}
	for entry in warehouses:
		var wp: Vector3 = entry["pos"]
		var offsets := [
			Vector2(TILE_SIZE, 0.0), Vector2(-TILE_SIZE, 0.0),
			Vector2(0.0, TILE_SIZE), Vector2(0.0, -TILE_SIZE),
		]
		for off in offsets:
			var cx: float = wp.x + off.x
			var cz: float = wp.z + off.y
			var key := Vector2i(roundi(cx * 100.0), roundi(cz * 100.0))
			if seen.has(key):
				continue
			seen[key] = true
			var occupied := false
			for other in warehouses:
				var op: Vector3 = other["pos"]
				if Vector2(cx - op.x, cz - op.z).length() < TILE_SIZE * 0.5:
					occupied = true
					break
			if not occupied:
				cells.append(Vector2(cx, cz))
	return cells


func _is_adjacent_free(px: float, pz: float) -> bool:
	var adjacent := false
	for entry in warehouses:
		var wp: Vector3 = entry["pos"]
		var dx := absf(px - wp.x)
		var dz := absf(pz - wp.z)
		if (absf(dx - TILE_SIZE) < 0.25 and dz < 0.25) or (absf(dz - TILE_SIZE) < 0.25 and dx < 0.25):
			adjacent = true
		if dx < 0.5 and dz < 0.5:
			return false
	if not adjacent:
		return false
	return true


func confirm_placement() -> bool:
	if state != State.PLACING or not placement_valid:
		return false

	var fit := _preview_fit
	if fit.is_empty():
		fit = _fit_for(_ghost.global_position.x, _ghost.global_position.z, _ghost.rotation.y)
	var base_y: float = float(fit.get("base_y", _ghost.global_position.y))
	_site_fit = fit.duplicate()
	_site_pos = Vector3(_ghost.global_position.x, base_y, _ghost.global_position.z)
	_site_rot = _ghost.rotation.y
	_ghost.visible = false
	_cells_root.visible = false

	var built := _make_model()
	_site = built["node"] as Node3D
	_site_stages.clear()
	for entry in built["stages"] as Array:
		_site_stages.append(entry as Node3D)
	_site.name = "Warehouse_%d" % (warehouses.size() + 1)
	_site.position = _site_pos
	_site.rotation.y = _site_rot
	add_child(_site)
	var skirt := _site.get_node_or_null("TerrainFoundation") as MeshInstance3D
	var bottom := 0.0
	if skirt != null:
		bottom = TerrainFitScript.shape_foundation_mesh(skirt, _site_fit, base_y, Vector2.ZERO, Vector2(TILE_SIZE - 0.14, TILE_SIZE - 0.14), 0.09)
	_site.set_meta("foundation_bottom", bottom)

	_build_elapsed = 0.0
	state = State.BUILDING
	_apply_build_stage(0)
	Sfx.play_axe_hit(_site_pos)
	if _fx != null:
		_fx.spawn_dust(_site_pos, 1.3)
	return true


func advance_build(delta: float) -> bool:
	if state != State.BUILDING:
		return false
	_build_elapsed = minf(BUILD_TIME, _build_elapsed + delta)
	var p := _build_elapsed / BUILD_TIME
	var stage := mini(4, int(p * 5.0))
	_apply_build_stage(stage)
	build_progressed.emit(p, stage + 1)

	if p >= 1.0:
		_apply_build_stage(5)
		_add_site_collider(_site)
		var quarters: Array[Dictionary] = []
		for q in QUARTER_COUNT:
			quarters.append({"type": -1, "amount": 0})
		warehouses.append({"pos": _site_pos, "node": _site, "rot": _site_rot, "quarters": quarters})
		_refresh_warehouse_cargo(warehouses.size() - 1)
		state = State.IDLE
		if _fx != null:
			_fx.spawn_dust(_site_pos, 1.8)
		Sfx.play_repair_complete()
		build_completed.emit(warehouses.size())
		_site = null
		_site_stages.clear()
		return true
	return false


func pause_building() -> void:
	if state == State.BUILDING:
		state = State.PAUSED_BUILD


func resume_building() -> bool:
	if state != State.PAUSED_BUILD:
		return false
	state = State.BUILDING
	return true


func get_build_progress() -> float:
	return clampf(_build_elapsed / BUILD_TIME, 0.0, 1.0)


func get_site_position() -> Vector3:
	return _site_pos


func get_preview_position() -> Vector3:
	return _ghost.global_position


func get_preview_rotation() -> float:
	return _ghost.rotation.y


func get_build_work_spot() -> Vector3:
	var local := Vector3(0.0, 0.0, TILE_SIZE * 0.5 + 1.15)
	var rotated := Basis(Vector3.UP, _site_rot) * local
	var wp := _site_pos + rotated
	var wy := _world.height_at(wp.x, wp.z)
	return Vector3(wp.x, wy + 0.05, wp.z)


func is_near_paused_site(pos: Vector3, radius: float = 7.5) -> bool:
	if state != State.PAUSED_BUILD:
		return false
	return Vector2(pos.x - _site_pos.x, pos.z - _site_pos.z).length() < radius


func get_count() -> int:
	return warehouses.size()


func get_save_data() -> Array:
	var out: Array = []
	for w in warehouses:
		var pos: Vector3 = w["pos"]
		var quarter_data: Array = []
		for q in w["quarters"] as Array:
			quarter_data.append({"type": int(q["type"]), "amount": int(q["amount"])})
		out.append({
			"pos": [pos.x, pos.y, pos.z],
			"rot": float(w["rot"]),
			"quarters": quarter_data,
		})
	return out


func restore(data: Array) -> void:
	for w in warehouses:
		var old_node: Node = w.get("node")
		if old_node != null and is_instance_valid(old_node):
			old_node.free()
	warehouses.clear()
	state = State.IDLE
	if _site != null and is_instance_valid(_site):
		_site.free()
	_site = null
	_site_stages.clear()
	_build_elapsed = 0.0
	if _ghost != null:
		_ghost.visible = false
	if _cells_root != null:
		_cells_root.visible = false
	for entry in data:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var arr: Array = entry.get("pos", [0.0, 0.0, 0.0])
		if arr.size() < 3:
			continue
		var pos := Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		var rot := float(entry.get("rot", 0.0))
		var quarters: Array = []
		var raw_quarters: Array = entry.get("quarters", [])
		for raw in raw_quarters:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var type_idx := int(raw.get("type", -1))
			var amount := clampi(int(raw.get("amount", 0)), 0, QUARTER_CAPACITY)
			if type_idx < 0 or type_idx > MAX_RESOURCE_TYPE:
				type_idx = -1
				amount = 0
			quarters.append({"type": type_idx, "amount": amount})
		while quarters.size() < QUARTER_COUNT:
			quarters.append({"type": -1, "amount": 0})
		if quarters.size() > QUARTER_COUNT:
			quarters.resize(QUARTER_COUNT)
		_add_built_warehouse(pos, rot, quarters)


func _add_built_warehouse(pos: Vector3, rot: float, quarters: Array) -> void:
	var fit := _fit_for(pos.x, pos.z, rot)
	var base_y: float = float(fit.get("base_y", pos.y))
	var fitted_pos := Vector3(pos.x, base_y, pos.z)
	var built := _make_model()
	var site := built["node"] as Node3D
	_site = site
	_site_stages.clear()
	for entry in built["stages"] as Array:
		_site_stages.append(entry as Node3D)
	site.name = "Warehouse_%d" % (warehouses.size() + 1)
	site.position = fitted_pos
	site.rotation.y = rot
	add_child(site)
	var skirt := site.get_node_or_null("TerrainFoundation") as MeshInstance3D
	var bottom := 0.0
	if skirt != null:
		bottom = TerrainFitScript.shape_foundation_mesh(skirt, fit, base_y, Vector2.ZERO, Vector2(TILE_SIZE - 0.14, TILE_SIZE - 0.14), 0.09)
	site.set_meta("foundation_bottom", bottom)
	_apply_build_stage(5)
	_add_site_collider(site)
	warehouses.append({"pos": fitted_pos, "node": site, "rot": rot, "quarters": quarters})
	_refresh_warehouse_cargo(warehouses.size() - 1)
	_site = null
	_site_stages.clear()


func get_capacity() -> int:
	return STORAGE_CAPACITY


func get_quarter_capacity() -> int:
	return QUARTER_CAPACITY


func get_type_label(type_idx: int) -> String:
	match type_idx:
		0:
			return "چوب"
		1:
			return "آهن"
		2:
			return "سنگ"
	return "نامشخص"


func get_quarter_data(index: int) -> Array:
	if index < 0 or index >= warehouses.size():
		return []
	return warehouses[index]["quarters"] as Array


func get_type_total(index: int, type_idx: int) -> int:
	if index < 0 or index >= warehouses.size():
		return 0
	var total := 0
	for q in warehouses[index]["quarters"] as Array:
		if int(q["type"]) == type_idx:
			total += int(q["amount"])
	return total


func get_free_capacity(type_idx: int) -> int:
	var free := 0
	for i in warehouses.size():
		free += get_free_capacity_in(i, type_idx)
	return free


func get_free_capacity_in(index: int, type_idx: int) -> int:
	if index < 0 or index >= warehouses.size():
		return 0
	var free := 0
	for q in warehouses[index]["quarters"] as Array:
		var qtype := int(q["type"])
		if qtype == type_idx:
			free += maxi(0, QUARTER_CAPACITY - int(q["amount"]))
		elif qtype == -1:
			free += QUARTER_CAPACITY
	return free


func find_storage_target(pos: Vector3, type_idx: int) -> int:
	var best := -1
	var best_dist := INF
	for i in warehouses.size():
		if get_free_capacity_in(i, type_idx) <= 0:
			continue
		var wp: Vector3 = warehouses[i]["pos"]
		var d := Vector2(wp.x - pos.x, wp.z - pos.z).length()
		if d < best_dist:
			best_dist = d
			best = i
	return best


func get_warehouse_position(index: int) -> Vector3:
	if index < 0 or index >= warehouses.size():
		return Vector3.ZERO
	var wp: Vector3 = warehouses[index]["pos"]
	return wp


func get_total_stored(index: int) -> int:
	if index < 0 or index >= warehouses.size():
		return 0
	var total := 0
	for q in warehouses[index]["quarters"] as Array:
		total += int(q["amount"])
	return total


func get_empty_quarters(index: int) -> int:
	if index < 0 or index >= warehouses.size():
		return 0
	var count := 0
	for q in warehouses[index]["quarters"] as Array:
		if int(q["type"]) == -1 or int(q["amount"]) == 0:
			count += 1
	return count


func get_storage_summary(index: int) -> String:
	if index < 0 or index >= warehouses.size():
		return ""
	var wood := get_type_total(index, 0)
	var iron := get_type_total(index, 1)
	var stone := get_type_total(index, 2)
	var empty := get_empty_quarters(index)
	return "چوب %s • آهن %s • سنگ %s • %s خالی" % [_fa(str(wood)), _fa(str(iron)), _fa(str(stone)), _fa(str(empty))]


func deposit_resource(index: int, type_idx: int, amount: int) -> int:
	if index < 0 or index >= warehouses.size() or amount <= 0 or (type_idx < 0 or type_idx > MAX_RESOURCE_TYPE):
		return 0
	var quarters := warehouses[index]["quarters"] as Array
	var remaining := amount

	for q in quarters:
		if remaining <= 0:
			break
		if int(q["type"]) == type_idx:
			var space: int = QUARTER_CAPACITY - int(q["amount"])
			if space > 0:
				var take := mini(remaining, space)
				q["amount"] = int(q["amount"]) + take
				remaining -= take

	for q in quarters:
		if remaining <= 0:
			break
		if int(q["type"]) == -1 or int(q["amount"]) == 0:
			q["type"] = type_idx
			var take := mini(remaining, QUARTER_CAPACITY)
			q["amount"] = take
			remaining -= take

	var accepted := amount - remaining
	if accepted > 0:
		_refresh_warehouse_cargo(index)
	return accepted


func withdraw_resource(index: int, type_idx: int, amount: int) -> int:
	if index < 0 or index >= warehouses.size() or amount <= 0 or (type_idx < 0 or type_idx > MAX_RESOURCE_TYPE):
		return 0
	var quarters := warehouses[index]["quarters"] as Array
	var remaining := amount
	for q in quarters:
		if remaining <= 0:
			break
		if int(q["type"]) != type_idx:
			continue
		var stored := int(q["amount"])
		var take := mini(remaining, stored)
		q["amount"] = stored - take
		remaining -= take
		if int(q["amount"]) == 0:
			q["type"] = -1
	var taken := amount - remaining
	if taken > 0:
		_refresh_warehouse_cargo(index)
	return taken


func find_near_warehouse(pos: Vector3, radius: float = 6.4) -> int:
	var best := -1
	var best_dist := radius
	for i in warehouses.size():
		var wp: Vector3 = warehouses[i]["pos"]
		var d := Vector2(pos.x - wp.x, pos.z - wp.z).length()
		if d < best_dist:
			best_dist = d
			best = i
	return best


func _apply_build_stage(stage: int) -> void:
	if _site_stages.size() < 5 or _site == null:
		return
	_site_stages[0].visible = stage < 5
	for i in range(1, 5):
		_site_stages[i].visible = stage >= i


func _add_site_collider(site: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var bottom := minf(0.0, float(site.get_meta("foundation_bottom", 0.0)))
	var top := TILE_HEIGHT + 0.02
	box.size = Vector3(TILE_SIZE, top - bottom, TILE_SIZE)
	cs.shape = box
	cs.position = Vector3(0.0, (top + bottom) * 0.5, 0.0)
	body.add_child(cs)
	site.add_child(body)


func _refresh_warehouse_cargo(index: int) -> void:
	if index < 0 or index >= warehouses.size():
		return
	var site: Node3D = warehouses[index]["node"]
	if site == null or not is_instance_valid(site):
		return
	var old := site.get_node_or_null("Cargo")
	if old != null:
		old.free()
	var cargo := Node3D.new()
	cargo.name = "Cargo"
	site.add_child(cargo)

	var quarters: Array = warehouses[index]["quarters"]
	for i in quarters.size():
		var q: Dictionary = quarters[i]
		var amount := int(q["amount"])
		var type_idx := int(q["type"])
		if amount <= 0 or type_idx == -1:
			continue
		var cx := -1.2 if i % 2 == 0 else 1.2
		var cz := -1.2 if i < 2 else 1.2
		_build_pile(cargo, Vector3(cx, TILE_HEIGHT + 0.01, cz), type_idx, amount)


func _build_pile(parent: Node3D, center: Vector3, type_idx: int, amount: int) -> void:
	var offsets: Array[Vector3] = []
	if type_idx == 0:
		var count := clampi(ceili(float(amount) / 15.0), 1, 6)
		offsets = _log_offsets(count)
		for i in offsets.size():
			var mi := MeshInstance3D.new()
			mi.mesh = _log_mesh
			mi.material_override = _mat_log_a if i % 2 == 0 else _mat_log_b
			mi.rotation.z = PI * 0.5
			mi.position = center + offsets[i]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			parent.add_child(mi)
	elif type_idx == 2:
		var count := clampi(ceili(float(amount) / 8.0), 1, 12)
		offsets = _stone_offsets(count)
		for i in offsets.size():
			var mi := MeshInstance3D.new()
			mi.mesh = _stone_block_mesh
			mi.material_override = _mat_stone_block_a if i % 2 == 0 else _mat_stone_block_b
			mi.position = center + offsets[i]
			mi.rotation.y = float(i % 3) * 0.18
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			parent.add_child(mi)
	else:
		var count := clampi(ceili(float(amount) / 9.0), 1, 10)
		offsets = _ingot_offsets(count)
		for i in offsets.size():
			var mi := MeshInstance3D.new()
			mi.mesh = _ingot_mesh
			mi.material_override = _mat_ingot if i % 3 != 2 else _mat_ingot_rust
			mi.position = center + offsets[i]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			parent.add_child(mi)


func _log_offsets(count: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var half_h := 0.17
	var layer_h := 0.34
	if count <= 1:
		out.append(Vector3(0.0, half_h, 0.0))
		return out
	if count == 2:
		out.append(Vector3(0.0, half_h, -0.18))
		out.append(Vector3(0.0, half_h, 0.18))
		return out
	# Bottom row of three for 3..6 logs.
	out.append(Vector3(0.0, half_h, -0.36))
	out.append(Vector3(0.0, half_h, 0.0))
	out.append(Vector3(0.0, half_h, 0.36))
	if count == 3:
		# Small pyramid: 2 bottom + 1 top reads better than a flat row.
		out.clear()
		out.append(Vector3(0.0, half_h, -0.18))
		out.append(Vector3(0.0, half_h, 0.18))
		out.append(Vector3(0.0, half_h + layer_h, 0.0))
		return out
	if count == 4:
		out.append(Vector3(0.0, half_h + layer_h, 0.0))
	elif count == 5:
		out.append(Vector3(0.0, half_h + layer_h, -0.18))
		out.append(Vector3(0.0, half_h + layer_h, 0.18))
	else:
		out.append(Vector3(0.0, half_h + layer_h, -0.18))
		out.append(Vector3(0.0, half_h + layer_h, 0.18))
		out.append(Vector3(0.0, half_h + layer_h * 2.0, 0.0))
	return out


func _stone_offsets(count: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var spacing := 0.68
	var layer_h := 0.36
	var per_layer := 3 if count >= 3 else count
	var remaining := count
	var layer := 0
	while remaining > 0:
		var place := mini(remaining, per_layer)
		var start := -float(place - 1) * spacing * 0.5
		for i in place:
			out.append(Vector3(start + float(i) * spacing, 0.17 + float(layer) * layer_h, 0.0))
		remaining -= place
		layer += 1
		if layer > 0:
			per_layer = maxi(1, per_layer - 1)
	return out


func _ingot_offsets(count: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var half_h := 0.1
	var layer_h := 0.2
	var spacing := 0.44
	var base_count := 1
	if count >= 7:
		base_count = 4
	elif count >= 4:
		base_count = 3
	elif count >= 2:
		base_count = 2

	var remaining := count
	var layer := 0
	var layer_count := base_count
	while remaining > 0 and layer_count > 0:
		var place := mini(remaining, layer_count)
		var start := -float(place - 1) * spacing * 0.5
		for i in place:
			out.append(Vector3(0.0, half_h + float(layer) * layer_h, start + float(i) * spacing))
		remaining -= place
		layer += 1
		layer_count -= 1
	return out


func _build_ghost() -> void:
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.albedo_color = Color(0.33, 0.88, 0.54, 0.36)
	_ghost_mat.emission_enabled = true
	_ghost_mat.emission = Color.html("#54e08a")
	_ghost_mat.emission_energy_multiplier = 0.6
	_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var built := _make_model()
	_ghost = built["node"] as Node3D
	_ghost.name = "WarehouseGhost"
	var ghost_stages: Array = built["stages"]
	for i in ghost_stages.size():
		(ghost_stages[i] as Node3D).visible = i > 0
	_ghost.visible = false
	add_child(_ghost)
	_apply_ghost_material(_ghost)


func _apply_ghost_material(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = _ghost_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif node is Light3D or node is CPUParticles3D:
		(node as Node3D).visible = false
	for child in node.get_children():
		_apply_ghost_material(child)


func _refresh_adjacent_cells() -> void:
	for child in _cells_root.get_children():
		child.queue_free()

	for cell in _collect_adjacent_cells():
		var x := cell.x
		var z := cell.y
		var half := TILE_SIZE * 0.5
		var cell_fit := TerrainFitScript.footprint_info(_world, Vector3(x, 0.0, z), 0.0, Vector2(-half, -half), Vector2(half, half), 3, 3)
		var y: float = float(cell_fit.get("base_y", _world.height_at(x, z)))
		var quad := QuadMesh.new()
		quad.size = Vector2(TILE_SIZE, TILE_SIZE)
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = _cell_mat
		mi.position = Vector3(x, y + 0.06, z)
		mi.rotation.x = -PI * 0.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cells_root.add_child(mi)

	_cells_root.visible = not warehouses.is_empty()


func _make_model() -> Dictionary:
	var root := Node3D.new()
	var stages: Array[Node3D] = []
	var s := TILE_SIZE
	var half := s * 0.5

	# Terrain-conforming foundation skirt (fitted whenever the floor is placed).
	TerrainFitScript.make_foundation_mesh(root, "TerrainFoundation", _mat_stone_dark, Vector2(s - 0.14, s - 0.14))

	# Stage 0: layout stakes, rope lines and a dirt pad.
	var outline := Node3D.new()
	outline.name = "Layout"
	for sx in [-half + 0.16, half - 0.16]:
		for sz in [-half + 0.16, half - 0.16]:
			_add_box(outline, _mat_wood, Vector3(0.1, 0.9, 0.1), Vector3(sx, 0.45, sz))
	for sz in [-half + 0.16, half - 0.16]:
		_add_box(outline, _mat_rope, Vector3(s - 0.3, 0.035, 0.035), Vector3(0.0, 0.08, sz))
	for sx in [-half + 0.16, half - 0.16]:
		_add_box(outline, _mat_rope, Vector3(0.035, 0.035, s - 0.3), Vector3(sx, 0.08, 0.0))
	_add_box(outline, _mat_dirt, Vector3(s - 0.5, 0.04, s - 0.5), Vector3(0.0, 0.02, 0.0))
	root.add_child(outline)
	stages.append(outline)

	# Stage 1: foundation slab.
	var foundation := Node3D.new()
	foundation.name = "Foundation"
	_add_box(foundation, _mat_stone_dark, Vector3(s, 0.14, s), Vector3(0.0, 0.07, 0.0))
	root.add_child(foundation)
	stages.append(foundation)

	# Stage 2: raised platform body.
	var body := Node3D.new()
	body.name = "Platform"
	_add_box(body, _mat_stone, Vector3(s - 0.1, 0.16, s - 0.1), Vector3(0.0, 0.22, 0.0))
	root.add_child(body)
	stages.append(body)

	# Stage 3: mosaic surface and border trim.
	var mosaic := Node3D.new()
	mosaic.name = "Mosaic"
	var plane := PlaneMesh.new()
	plane.size = Vector2(s - 0.5, s - 0.5)
	plane.material = _mosaic_mat
	var mosaic_mesh := MeshInstance3D.new()
	mosaic_mesh.mesh = plane
	mosaic_mesh.position = Vector3(0.0, TILE_HEIGHT + 0.004, 0.0)
	mosaic_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mosaic.add_child(mosaic_mesh)

	_add_box(mosaic, _mat_trim, Vector3(s - 0.1, 0.045, 0.2), Vector3(0.0, TILE_HEIGHT + 0.012, half - 0.15))
	_add_box(mosaic, _mat_trim, Vector3(s - 0.1, 0.045, 0.2), Vector3(0.0, TILE_HEIGHT + 0.012, -half + 0.15))
	_add_box(mosaic, _mat_trim, Vector3(0.2, 0.045, s - 0.5), Vector3(half - 0.15, TILE_HEIGHT + 0.012, 0.0))
	_add_box(mosaic, _mat_trim, Vector3(0.2, 0.045, s - 0.5), Vector3(-half + 0.15, TILE_HEIGHT + 0.012, 0.0))
	_add_box(mosaic, _mat_quarter_line, Vector3(s - 0.55, 0.012, 0.045), Vector3(0.0, TILE_HEIGHT + 0.012, 0.0))
	_add_box(mosaic, _mat_quarter_line, Vector3(0.045, 0.012, s - 0.55), Vector3(0.0, TILE_HEIGHT + 0.012, 0.0))
	root.add_child(mosaic)
	stages.append(mosaic)

	# Stage 4: gilded corner inlays.
	var finish := Node3D.new()
	finish.name = "Inlays"
	for sx in [-half + 0.62, half - 0.62]:
		for sz in [-half + 0.62, half - 0.62]:
			_add_box(finish, _mat_gold, Vector3(0.42, 0.02, 0.42), Vector3(sx, TILE_HEIGHT + 0.021, sz), Vector3(0.0, PI * 0.25, 0.0))
	root.add_child(finish)
	stages.append(finish)

	return {"node": root, "stages": stages}


func _make_mosaic_texture() -> ImageTexture:
	var size := 512
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var grout := Color.html("#5d4b39")
	img.fill(grout)
	var palette := [
		Color.html("#b45a3c"), Color.html("#d3a15b"), Color.html("#2f6f72"),
		Color.html("#34597e"), Color.html("#e2cfaa"), Color.html("#8e3f2c"),
		Color.html("#c9b07a"), Color.html("#456f58"),
	]
	var cell := 32
	var cells := size / cell
	var grout_px := 3

	for y in size:
		for x in size:
			var col := grout
			var band := 26
			var in_border := x < band or x >= size - band or y < band or y >= size - band
			if in_border:
				var stripe := ((x / 16) + (y / 16)) % 2
				col = Color.html("#cfae6a") if stripe == 0 else Color.html("#7b3b2a")
				if x < 8 or x >= size - 8 or y < 8 or y >= size - 8:
					col = Color.html("#4b3527")
			else:
				var cx := size / 2
				var cy := size / 2
				var md := absi(x - cx) + absi(y - cy)
				if md < 92:
					if md > 72:
						col = Color.html("#e0bf68")
					elif md > 62:
						col = Color.html("#7b3b2a")
					else:
						col = Color.html("#2f5b86") if ((x / 10 + y / 10) % 2 == 0) else Color.html("#e7d7b2")
				else:
					var gx := x / cell
					var gy := y / cell
					if x % cell < grout_px or y % cell < grout_px:
						col = grout
					else:
						var idx := (gx * 5 + gy * 3 + (gx * gy) % 4) % palette.size()
						col = palette[idx]
						var shade := 0.94 + 0.06 * float((gx * 7 + gy * 11) % 5) / 4.0
						col = Color(col.r * shade, col.g * shade, col.b * shade, 1.0)
			img.set_pixel(x, y, col)

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _make_cell_texture() -> ImageTexture:
	var size := 128
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var c := Color(0.3, 0.8, 0.48, 0.95)
	for i in 5:
		img.fill_rect(Rect2i(i, i, size - i * 2, 1), c)
		img.fill_rect(Rect2i(i, size - 1 - i, size - i * 2, 1), c)
		img.fill_rect(Rect2i(i, i, 1, size - i * 2), c)
		img.fill_rect(Rect2i(size - 1 - i, i, 1, size - i * 2), c)
	for corner in [Vector2i(5, 5), Vector2i(size - 17, 5), Vector2i(5, size - 17), Vector2i(size - 17, size - 17)]:
		img.fill_rect(Rect2i(corner.x, corner.y, 12, 3), c)
		img.fill_rect(Rect2i(corner.x, corner.y, 3, 12), c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _snap_angle(angle: float) -> float:
	var step := PI * 0.5
	return round(angle / step) * step


func _make_mat(hex: String, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.html(hex)
	m.roughness = rough
	m.metallic = metal
	return m


func _add_box(parent: Node3D, mat: StandardMaterial3D, sz: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _fa(value: String) -> String:
	const DIGITS := {
		"0": "۰", "1": "۱", "2": "۲", "3": "۳", "4": "۴",
		"5": "۵", "6": "۶", "7": "۷", "8": "۸", "9": "۹",
	}
	var out := ""
	for c in value:
		out += DIGITS.get(c, c)
	return out
