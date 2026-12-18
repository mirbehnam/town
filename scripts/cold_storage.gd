class_name ColdStorageSystem
extends Node3D
## A buildable cold storage that holds meat brought back by hunters.

const TerrainFitScript := preload("res://scripts/terrain_fit.gd")

signal build_progressed(progress: float, stage: int)
signal build_completed
signal meat_changed(total: int)

const COST_WOOD := 100
const COST_MONEY := 1_000_000
const BUILD_TIME := 8.0
const CAPACITY := 500
const PLACE_AHEAD := 7.5
const BASE_MIN_DIST := 12.0
const BASE_MAX_DIST := 65.0
const TRACK_CLEARANCE := 4.5
const MAX_SLOPE := 1.6
const MAX_RADIUS := 1900.0

enum State { IDLE, PLACING, BUILDING, BUILT }

var state: State = State.IDLE
var built: bool = false
var meat: int = 0
var placement_valid: bool = false
var placement_reason: String = ""
var site_position := Vector3.ZERO
var site_rotation: float = 0.0
var build_elapsed: float = 0.0

var _world: DesertWorld
var _fx: GameFx
var _base
var _ghost: Node3D
var _ghost_mat: StandardMaterial3D
var _ghost_foundation: MeshInstance3D
var _preview_fit: Dictionary = {}
var _site_fit: Dictionary = {}
var _foundation_skirt: MeshInstance3D
var _site: Node3D
var _foundation_stage: Node3D
var _walls_stage: Node3D
var _roof_stage: Node3D
var _props_stage: Node3D
var _site_body: StaticBody3D
var _extra_avoid: Array[Vector3] = []
var _mat_stone: StandardMaterial3D
var _mat_stone_dark: StandardMaterial3D
var _mat_wood: StandardMaterial3D
var _mat_roof: StandardMaterial3D
var _mat_roof_dark: StandardMaterial3D
var _mat_ice: StandardMaterial3D
var _mat_meat: StandardMaterial3D
var _mat_dark: StandardMaterial3D


func setup(world: DesertWorld, fx: GameFx, base) -> void:
	_world = world
	_fx = fx
	_base = base


func _ready() -> void:
	_make_materials()
	_build_ghost()
	set_process(true)


func _process(delta: float) -> void:
	if state != State.BUILDING:
		return
	build_elapsed = minf(BUILD_TIME, build_elapsed + delta)
	var progress := build_elapsed / BUILD_TIME
	_refresh_stages(progress)
	build_progressed.emit(progress, _stage_for(progress))
	if build_elapsed >= BUILD_TIME:
		state = State.BUILT
		built = true
		if _site_body != null:
			_site_body.collision_layer = 1
		_refresh_stages(1.0)
		build_completed.emit()


func start_placing() -> bool:
	if built or state == State.PLACING or state == State.BUILDING:
		return false
	state = State.PLACING
	placement_valid = false
	placement_reason = "زمین صاف نزدیک پایگاه را انتخاب کنید"
	_ghost.visible = true
	return true


func cancel_placing() -> void:
	if state != State.PLACING:
		return
	state = State.IDLE
	_ghost.visible = false
	placement_valid = false
	placement_reason = ""


func set_extra_avoid(points: Array[Vector3]) -> void:
	_extra_avoid = points


func _fit_at(x: float, z: float, rot: float) -> Dictionary:
	return TerrainFitScript.footprint_info(_world, Vector3(x, 0.0, z), rot, Vector2(-3.3, -2.8), Vector2(3.3, 3.3), 4, 4)


func update_preview(player_pos: Vector3, forward_dir: Vector3) -> void:
	if state != State.PLACING:
		return
	var flat := Vector3(forward_dir.x, 0.0, forward_dir.z)
	if flat.length_squared() < 0.01:
		flat = Vector3(0.0, 0.0, 1.0)
	flat = flat.normalized()
	var x := player_pos.x + flat.x * PLACE_AHEAD
	var z := player_pos.z + flat.z * PLACE_AHEAD
	var rot := atan2(flat.x, flat.z)
	_preview_fit = _fit_at(x, z, rot)
	var y: float = float(_preview_fit.get("base_y", _world.height_at(x, z) if _world != null else player_pos.y))
	_ghost.global_position = Vector3(x, y, z)
	_ghost.rotation.y = rot
	if _ghost_foundation != null:
		TerrainFitScript.shape_foundation_mesh(_ghost_foundation, _preview_fit, y, Vector2(0.0, 0.1), Vector2(6.3, 4.9), 0.02)
	_evaluate_site(x, z)
	_update_ghost_color()


func confirm_placement() -> bool:
	if state != State.PLACING or not placement_valid:
		return false
	var fit := _preview_fit
	if fit.is_empty():
		fit = _fit_at(_ghost.global_position.x, _ghost.global_position.z, _ghost.rotation.y)
	var base_y: float = float(fit.get("base_y", _ghost.global_position.y))
	site_position = Vector3(_ghost.global_position.x, base_y, _ghost.global_position.z)
	site_rotation = _ghost.rotation.y
	_site_fit = fit.duplicate()
	_ghost.visible = false
	state = State.BUILDING
	build_elapsed = 0.0
	_build_site()
	_refresh_stages(0.0)
	return true


func is_built() -> bool:
	return built


func get_meat() -> int:
	return meat


func get_capacity() -> int:
	return CAPACITY


func get_free_capacity() -> int:
	return maxi(0, CAPACITY - meat)


func deposit_meat(amount: int) -> int:
	if not built:
		return 0
	var accepted := mini(maxi(0, amount), get_free_capacity())
	if accepted <= 0:
		return 0
	meat += accepted
	meat_changed.emit(meat)
	return accepted


func get_deposit_position(index: int) -> Vector3:
	if _site == null:
		return site_position
	var offsets := [-1.7, 1.7, -3.1, 3.1]
	var local_x: float = float(offsets[index % offsets.size()])
	var point := _site.to_global(Vector3(local_x, 0.0, 3.4))
	point.y = _world.height_at(point.x, point.z) if _world != null else point.y
	return point


func get_status_text() -> String:
	if built:
		return "گوشت %s / %s" % [_fa(str(meat)), _fa(str(CAPACITY))]
	if state == State.BUILDING:
		return "در حال ساخت: %s%%" % _fa(str(roundi(build_elapsed / BUILD_TIME * 100.0)))
	if state == State.PLACING:
		return "در حال انتخاب موقعیت"
	return "ساخته نشده"


func get_save_data() -> Dictionary:
	return {
		"built": built,
		"state": int(state),
		"pos": [site_position.x, site_position.y, site_position.z],
		"rot": site_rotation,
		"build_elapsed": build_elapsed,
		"meat": meat,
	}


func restore(data: Dictionary) -> void:
	if data.is_empty():
		_clear_site()
		return
	meat = maxi(0, mini(CAPACITY, int(data.get("meat", 0))))
	var arr: Array = data.get("pos", [0.0, 0.0, 0.0])
	site_position = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	site_rotation = float(data.get("rot", 0.0))
	build_elapsed = clampf(float(data.get("build_elapsed", 0.0)), 0.0, BUILD_TIME)
	built = bool(data.get("built", false))
	var saved_state := int(data.get("state", State.IDLE))
	if built or saved_state == State.BUILDING or build_elapsed > 0.0:
		_build_site()
		if built:
			state = State.BUILT
			build_elapsed = BUILD_TIME
			if _site_body != null:
				_site_body.collision_layer = 1
			_refresh_stages(1.0)
		else:
			state = State.BUILDING
			_refresh_stages(build_elapsed / BUILD_TIME)
	else:
		_clear_site()
	meat_changed.emit(meat)


func _clear_site() -> void:
	built = false
	state = State.IDLE
	meat = 0
	build_elapsed = 0.0
	placement_valid = false
	if _ghost != null:
		_ghost.visible = false
	if _site != null and is_instance_valid(_site):
		_site.queue_free()
	_site = null
	_foundation_stage = null
	_foundation_skirt = null
	_walls_stage = null
	_roof_stage = null
	_props_stage = null
	_site_body = null
	meat_changed.emit(0)


func _make_materials() -> void:
	_mat_stone = _mat("#b5a48a", 0.94, 0.02)
	_mat_stone_dark = _mat("#7d6c57", 0.96, 0.02)
	_mat_wood = _mat("#6a482a", 0.9, 0.0)
	_mat_roof = _mat("#d8e1dd", 0.7, 0.05)
	_mat_roof_dark = _mat("#8aa4a0", 0.75, 0.05)
	_mat_ice = _mat("#bfe3e4", 0.35, 0.02)
	_mat_meat = _mat("#a83a32", 0.72, 0.0)
	_mat_dark = _mat("#3e3328", 0.95, 0.0)


func _build_ghost() -> void:
	_ghost = Node3D.new()
	_ghost.name = "ColdStorageGhost"
	add_child(_ghost)
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_mat.albedo_color = Color(0.33, 0.88, 0.54, 0.28)
	_ghost_mat.emission_enabled = true
	_ghost_mat.emission = Color.html("#54e08a")
	var box := BoxMesh.new()
	box.size = Vector3(6.0, 3.0, 4.6)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = _ghost_mat
	mi.position.y = 1.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.add_child(mi)
	_ghost_foundation = TerrainFitScript.make_foundation_mesh(_ghost, "GhostFoundation", _ghost_mat, Vector2(6.3, 4.9))
	_ghost_foundation.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.visible = false


func _update_ghost_color() -> void:
	if _ghost_mat == null:
		return
	var color := Color.html("#54e08a") if placement_valid else Color.html("#ff5142")
	_ghost_mat.albedo_color = Color(color.r, color.g, color.b, 0.28)
	_ghost_mat.emission = color


func _evaluate_site(x: float, z: float) -> void:
	placement_valid = false
	placement_reason = ""
	if _world == null:
		return
	if _base == null or not _base.built:
		placement_reason = "اول پایگاه را بسازید"
		return
	var base_pos: Vector3 = _base.get_site_position()
	var base_dist := Vector2(base_pos.x - x, base_pos.z - z).length()
	if base_dist < BASE_MIN_DIST:
		placement_reason = "سردخانه خیلی نزدیک پایگاه است"
		return
	if base_dist > BASE_MAX_DIST:
		placement_reason = "سردخانه باید نزدیک پایگاه باشد"
		return
	if Vector2(x, z).length() > MAX_RADIUS:
		placement_reason = "خارج از محدوده‌ی ساخت"
		return
	if _world.track_distance(x, z) < TRACK_CLEARANCE:
		placement_reason = "سردخانه روی جاده قرار نمی‌گیرد"
		return
	var h := _world.height_at(x, z)
	var hs := [
		_world.height_at(x + 3.0, z), _world.height_at(x - 3.0, z),
		_world.height_at(x, z + 3.0), _world.height_at(x, z - 3.0),
	]
	var lo := h
	var hi := h
	for value in hs:
		lo = minf(lo, float(value))
		hi = maxf(hi, float(value))
	if hi - lo > MAX_SLOPE:
		placement_reason = "زمین برای سردخانه صاف نیست"
		return
	for tree in _world.trees:
		var tp: Vector3 = tree["pos"]
		if Vector2(tp.x - x, tp.z - z).length() < 4.0:
			placement_reason = "درخت در مسیر سردخانه است"
			return
	for rock in _world.rock_obstacles:
		if Vector2(float(rock["x"]) - x, float(rock["z"]) - z).length() < 4.0:
			placement_reason = "صخره در مسیر سردخانه است"
			return
	for point in _extra_avoid:
		if Vector2(point.x - x, point.z - z).length() < 9.0:
			placement_reason = "با ساختمان دیگری برخورد دارد"
			return
	placement_valid = true
	placement_reason = "محل سردخانه مناسب است"


func _build_site() -> void:
	if _site != null:
		return
	if _world == null:
		return
	_site = Node3D.new()
	_site.name = "ColdStorage"
	add_child(_site)
	_site_fit = _fit_at(site_position.x, site_position.z, site_rotation)
	var base_y: float = float(_site_fit.get("base_y", _world.height_at(site_position.x, site_position.z)))
	site_position.y = base_y
	_site.global_position = Vector3(site_position.x, base_y, site_position.z)
	_site.rotation.y = site_rotation

	_foundation_stage = Node3D.new()
	_foundation_stage.name = "Foundation"
	_site.add_child(_foundation_stage)
	_add_box(_foundation_stage, Vector3(6.4, 0.3, 5.0), Vector3(0.0, 0.15, 0.0), _mat_stone_dark)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(_foundation_stage, Vector3(0.5, 0.45, 0.5), Vector3(sx * 2.7, 0.22, sz * 2.0), _mat_stone)
	_foundation_skirt = TerrainFitScript.make_foundation_mesh(_foundation_stage, "TerrainFoundation", _mat_stone_dark, Vector2(6.3, 4.9))
	TerrainFitScript.shape_foundation_mesh(_foundation_skirt, _site_fit, base_y, Vector2(0.0, 0.1), Vector2(6.3, 4.9), 0.06)

	_walls_stage = Node3D.new()
	_walls_stage.name = "Walls"
	_walls_stage.position.y = 0.3
	_site.add_child(_walls_stage)
	_add_box(_walls_stage, Vector3(6.0, 2.5, 0.28), Vector3(0.0, 1.25, -2.2), _mat_stone)
	_add_box(_walls_stage, Vector3(0.28, 2.5, 4.4), Vector3(-2.86, 1.25, 0.0), _mat_stone)
	_add_box(_walls_stage, Vector3(0.28, 2.5, 4.4), Vector3(2.86, 1.25, 0.0), _mat_stone)
	_add_box(_walls_stage, Vector3(2.1, 2.5, 0.28), Vector3(-1.95, 1.25, 2.2), _mat_stone)
	_add_box(_walls_stage, Vector3(2.1, 2.5, 0.28), Vector3(1.95, 1.25, 2.2), _mat_stone)
	_add_box(_walls_stage, Vector3(1.8, 0.55, 0.28), Vector3(0.0, 2.25, 2.2), _mat_stone)
	for i in 3:
		_add_box(_walls_stage, Vector3(0.12, 2.5, 0.06), Vector3(-2.95 + float(i) * 2.95, 1.25, 2.35), _mat_wood)

	_roof_stage = Node3D.new()
	_roof_stage.name = "Roof"
	_site.add_child(_roof_stage)
	_add_box(_roof_stage, Vector3(6.6, 0.26, 5.2), Vector3(0.0, 2.96, 0.0), _mat_roof)
	_add_box(_roof_stage, Vector3(6.2, 0.12, 0.18), Vector3(0.0, 3.1, -2.55), _mat_roof_dark)
	for i in 3:
		_add_box(_roof_stage, Vector3(0.16, 0.16, 5.0), Vector3(-2.2 + float(i) * 2.2, 3.12, 0.0), _mat_roof_dark)
	_add_box(_roof_stage, Vector3(0.38, 1.2, 0.38), Vector3(1.8, 3.65, -1.2), _mat_stone_dark)
	_add_box(_roof_stage, Vector3(0.55, 0.12, 0.55), Vector3(1.8, 4.28, -1.2), _mat_roof_dark)

	_props_stage = Node3D.new()
	_props_stage.name = "Props"
	_site.add_child(_props_stage)
	_add_box(_props_stage, Vector3(1.45, 2.1, 0.12), Vector3(0.0, 1.35, 2.36), _mat_wood)
	_add_box(_props_stage, Vector3(0.12, 0.12, 0.18), Vector3(0.55, 1.35, 2.45), _mat_meat)
	for sx in [-1.0, 1.0]:
		_add_box(_props_stage, Vector3(0.6, 0.55, 0.6), Vector3(sx * 2.35, 0.58, 3.0), _mat_ice)
		_add_box(_props_stage, Vector3(0.32, 0.16, 0.32), Vector3(sx * 2.35, 0.9, 3.0), _mat_roof)
		_add_box(_props_stage, Vector3(0.7, 0.42, 0.7), Vector3(sx * 2.65, 0.55, -1.9), _mat_wood)
	# Hanging meat in front of the cold room.
	for i in 3:
		var x := -1.25 + float(i) * 1.25
		_add_box(_props_stage, Vector3(0.06, 0.7, 0.06), Vector3(x, 2.55, 3.15), _mat_dark)
		_add_box(_props_stage, Vector3(0.36, 0.7, 0.22), Vector3(x, 2.0, 3.15), _mat_meat)
	# A few cold blocks along the front edge.
	for i in 4:
		_add_box(_props_stage, Vector3(0.45, 0.28, 0.38), Vector3(-1.8 + float(i) * 1.2, 0.14, 2.9), _mat_ice if i % 2 == 0 else _mat_roof)

	_site_body = StaticBody3D.new()
	_site_body.name = "ColdStorageBody"
	_site_body.collision_layer = 0
	_site_body.collision_mask = 0
	_site_body.position.y = 1.5
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6.0, 3.0, 4.4)
	cs.shape = shape
	_site_body.add_child(cs)
	var fcs := CollisionShape3D.new()
	var fshape := BoxShape3D.new()
	var bottom: float = TerrainFitScript.foundation_bottom_y(_site_fit, base_y)
	var top: float = 0.05
	if bottom > top - 0.06:
		bottom = top - 0.06
	fshape.size = Vector3(6.2, maxf(0.08, top - bottom), 4.8)
	fcs.shape = fshape
	fcs.position = Vector3(0.0, (top + bottom) * 0.5 - 1.5, 0.0)
	_site_body.add_child(fcs)
	_site.add_child(_site_body)
	_refresh_stages(0.0)


func _refresh_stages(progress: float) -> void:
	if _foundation_stage != null:
		_foundation_stage.visible = progress > 0.02
	if _walls_stage != null:
		var wall_t := clampf((progress - 0.18) / 0.36, 0.0, 1.0)
		_walls_stage.visible = wall_t > 0.01
		_walls_stage.scale = Vector3(1.0, maxf(0.08, wall_t), 1.0)
	if _roof_stage != null:
		_roof_stage.visible = progress >= 0.58
	if _props_stage != null:
		_props_stage.visible = progress >= 0.82
	if _site_body != null:
		_site_body.collision_layer = 1 if built else 0


func _stage_for(progress: float) -> int:
	if progress >= 0.82:
		return 3
	if progress >= 0.58:
		return 2
	if progress >= 0.18:
		return 1
	return 0


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _mat(color: String, rough: float, metal: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html(color)
	mat.roughness = rough
	mat.metallic = metal
	return mat


func _fa(value: String) -> String:
	var digits := {
		"0": "۰", "1": "۱", "2": "۲", "3": "۳", "4": "۴",
		"5": "۵", "6": "۶", "7": "۷", "8": "۸", "9": "۹",
	}
	var out := ""
	for character in value:
		out += String(digits.get(character, character))
	return out

