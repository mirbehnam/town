class_name StoneMineSystem
extends Node3D
## Advanced open-air stone quarry: placement ghost, 5-stage build, two NPC faces,
## a player cutting bench and a detailed stone-cutting workshop.

const TerrainFitScript := preload("res://scripts/terrain_fit.gd")

signal build_progressed(progress: float, stage: int)
signal build_completed
signal stone_extracted(total_stone: int)
signal cut_progressed(progress: float)

const WOOD_COST: int = 100
const IRON_COST: int = 10
const MONEY_COST: int = 500_000
const BUILD_TIME: float = 12.0
const PLAYER_CUT_TIME: float = 8.0
const NPC_SLOTS: int = 2

enum State { PLOT, PLACING, BUILDING, PAUSED_BUILD, BUILT }

var state: State = State.PLOT
var working: bool = false
var stone_count: int = 0
var placement_valid: bool = false
var placement_reason: String = ""
var avoid_positions: Array[Vector3] = []
var nearest_stone_distance: float = 999.0

var _world: DesertWorld
var _fx: GameFx
var _ghost: Node3D
var _ghost_mats: Array[StandardMaterial3D] = []
var _mine: Node3D
var _stage_nodes: Array[Node3D] = []
var _mine_pos: Vector3 = Vector3.ZERO
var _mine_rot_y: float = 0.0
var _mine_fit: Dictionary = {}
var _ghost_fit: Dictionary = {}
var _foundation: MeshInstance3D
var _ghost_foundation: MeshInstance3D
var _build_elapsed: float = 0.0
var _cut_timer: float = 0.0
var _time: float = 0.0
var _slot_active: Array[bool] = [false, false]
var _stone_clusters: Array[Dictionary] = []

var _lamp_mat: StandardMaterial3D
var _saw_blade: Node3D
var _crane_top: Node3D
var _hook: Node3D
var _face_dust: Array[CPUParticles3D] = []
var _saw_dust: CPUParticles3D
var _work_light: OmniLight3D
var _lantern_light: OmniLight3D


func setup(world: DesertWorld, fx: GameFx) -> void:
	_world = world
	_fx = fx


func _ready() -> void:
	_build_stone_outcrops()
	_build_ghost_and_mine()


func _process(delta: float) -> void:
	_time += delta
	if _crane_top != null:
		_crane_top.rotation.z = sin(_time * 0.65) * 0.018
	if _hook != null:
		_hook.position.y = -2.1 + sin(_time * 1.3) * 0.08
	var any_active := working
	for active in _slot_active:
		any_active = any_active or active
	if _saw_blade != null and any_active:
		_saw_blade.rotation.x += delta * 8.5
	if _saw_dust != null:
		_saw_dust.emitting = working
	for i in _face_dust.size():
		_face_dust[i].emitting = _slot_active[i]

	if state == State.BUILT and working:
		_cut_timer += delta
		cut_progressed.emit(clampf(_cut_timer / PLAYER_CUT_TIME, 0.0, 1.0))
		if _cut_timer >= PLAYER_CUT_TIME:
			_cut_timer -= PLAYER_CUT_TIME
			stone_count += 1
			var tip := _to_global_point(Vector3(-2.55, 1.1, 0.0))
			if _fx != null:
				_fx.spawn_sparks(tip, 9, 0.24, Color.html("#d8c7a8"))
				_fx.spawn_dust(tip, 0.45)
			Sfx.play_clank(tip)
			stone_extracted.emit(stone_count)


func start_placing() -> void:
	if state != State.PLOT:
		return
	state = State.PLACING
	_ghost.visible = true


func cancel_placing() -> void:
	if state != State.PLACING:
		return
	state = State.PLOT
	_ghost.visible = false


func _fit_at(px: float, pz: float, rot: float) -> Dictionary:
	return TerrainFitScript.footprint_info(_world, Vector3(px, 0.0, pz), rot, Vector2(-4.35, -4.35), Vector2(4.35, 5.35), 5, 5)


func _fit_foundation_mesh(mesh_instance: MeshInstance3D, fit: Dictionary, base_y: float) -> void:
	if mesh_instance == null:
		return
	TerrainFitScript.shape_foundation_mesh(mesh_instance, fit, base_y, Vector2(0.0, 0.5), Vector2(8.4, 9.4), 0.06)


## Height of the quarry terrace floor for workers standing inside its footprint
## (-INF when outside or not complete).
func get_walk_height(pos: Vector3) -> float:
	if state != State.BUILT or _mine == null:
		return -INF
	var local := _mine.to_local(pos)
	if absf(local.x) <= 4.1 and local.z >= -4.1 and local.z <= 4.1:
		return _mine_pos.y + 0.24
	return -INF


func update_preview(player_pos: Vector3, forward_dir: Vector3) -> void:
	if state != State.PLACING or _world == null:
		return
	var flat_dir := Vector3(forward_dir.x, 0.0, forward_dir.z).normalized()
	if flat_dir.length_squared() < 0.01:
		flat_dir = Vector3(0.0, 0.0, 1.0)
	var px := player_pos.x + flat_dir.x * 8.5
	var pz := player_pos.z + flat_dir.z * 8.5
	var rot_y := atan2(-flat_dir.x, -flat_dir.z)
	_ghost_fit = _fit_at(px, pz, rot_y)
	var py: float = float(_ghost_fit.get("base_y", _world.height_at(px, pz)))
	_ghost.global_position = Vector3(px, py, pz)
	_ghost.rotation.y = rot_y
	_fit_foundation_mesh(_ghost_foundation, _ghost_fit, py)

	var r := Vector2(px, pz).length()
	var slope := absf(_world.height_at(px + 3.6, pz) - _world.height_at(px - 3.6, pz)) + absf(_world.height_at(px, pz + 3.6) - _world.height_at(px, pz - 3.6))
	placement_valid = true
	placement_reason = ""
	if r < 18.0:
		placement_valid = false
		placement_reason = "برای معدن سنگ از قرارگاه دورتر شوید"
	elif _world.track_distance(px, pz) < 5.0:
		placement_valid = false
		placement_reason = "روی جاده یا نزدیک آن نمی‌توان معدن ساخت"
	elif slope > 3.2:
		placement_valid = false
		placement_reason = "زمین برای کارگاه سنگ زیاد ناهموار است"
	else:
		nearest_stone_distance = 999.0
		for cluster in _stone_clusters:
			var d := Vector2(px - float(cluster["x"]), pz - float(cluster["z"])).length()
			nearest_stone_distance = minf(nearest_stone_distance, d)
		if nearest_stone_distance > 16.0:
			placement_valid = false
			placement_reason = "معدن سنگ فقط نزدیک صخره‌های سنگی ساخته می‌شود (%d متر دورتر)" % roundi(nearest_stone_distance)
		for point in avoid_positions:
			if Vector2(point.x - px, point.z - pz).length() < 9.0:
				placement_valid = false
				placement_reason = "با پایگاه، معدن یا انبار موجود خیلی نزدیک است"
				break
		if placement_valid:
			for tree in _world.trees:
				var tp: Vector3 = tree["pos"]
				if Vector2(tp.x - px, tp.z - pz).length() < 5.2:
					placement_valid = false
					placement_reason = "درخت‌های اطراف جای کافی برای کارگاه نمی‌گذارند"
					break
	var col := Color.html("#54e08a") if placement_valid else Color.html("#ff5a4a")
	for mat in _ghost_mats:
		mat.albedo_color = Color(col.r, col.g, col.b, 0.36)
		mat.emission = col


func confirm_placement(wood_available: int, iron_available: int, money_available: int) -> bool:
	if state != State.PLACING or not placement_valid:
		return false
	if wood_available < WOOD_COST or iron_available < IRON_COST or money_available < MONEY_COST:
		return false
	var fit := _ghost_fit
	if fit.is_empty():
		fit = _fit_at(_ghost.global_position.x, _ghost.global_position.z, _ghost.rotation.y)
	_mine_fit = fit.duplicate()
	var base_y: float = float(fit.get("base_y", _ghost.global_position.y))
	_mine_pos = Vector3(_ghost.global_position.x, base_y, _ghost.global_position.z)
	_mine_rot_y = _ghost.rotation.y
	_ghost.visible = false
	_mine.global_position = _mine_pos
	_mine.rotation.y = _mine_rot_y
	_mine.visible = true
	_fit_foundation_mesh(_foundation, _mine_fit, base_y)
	_build_elapsed = 0.0
	state = State.BUILDING
	_apply_build_stage(0, 0.0)
	Sfx.play_axe_hit(_mine_pos)
	if _fx != null:
		_fx.spawn_dust(_mine_pos, 1.4)
	return true


func advance_build(delta: float) -> bool:
	if state != State.BUILDING:
		return false
	_build_elapsed = minf(BUILD_TIME, _build_elapsed + delta)
	var p := _build_elapsed / BUILD_TIME
	var stage := mini(4, int(p * 5.0))
	_apply_build_stage(stage, p)
	build_progressed.emit(p, stage + 1)
	if p >= 1.0:
		state = State.BUILT
		_apply_build_stage(5, 1.0)
		_add_collider()
		if _fx != null:
			_fx.spawn_dust(_mine_pos, 2.0)
		Sfx.play_repair_complete()
		build_completed.emit()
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


func get_mine_position() -> Vector3:
	return _mine_pos


func get_build_work_spot() -> Vector3:
	var wp := _to_global_point(Vector3(-3.2, 0.0, 4.8))
	wp.y = _world.height_at(wp.x, wp.z) if _world != null else _mine_pos.y
	return wp


func get_player_work_spot() -> Vector3:
	var wp := _to_global_point(Vector3(-2.7, 0.0, 1.25))
	wp.y = _world.height_at(wp.x, wp.z) if _world != null else _mine_pos.y
	return wp


func get_player_facing() -> Vector3:
	return _to_global_point(Vector3(-2.7, 1.0, -0.5))


func is_near_mine(pos: Vector3, radius: float = 8.0) -> bool:
	if state != State.BUILT:
		return false
	return Vector2(pos.x - _mine_pos.x, pos.z - _mine_pos.z).length() < radius


func is_near_paused_mine(pos: Vector3, radius: float = 8.5) -> bool:
	if state != State.PAUSED_BUILD:
		return false
	return Vector2(pos.x - _mine_pos.x, pos.z - _mine_pos.z).length() < radius


func is_near_cutting_station(pos: Vector3, radius: float = 3.8) -> bool:
	if state != State.BUILT:
		return false
	return pos.distance_to(get_player_work_spot()) < radius


func toggle_working() -> bool:
	if state != State.BUILT:
		return false
	working = not working
	if not working:
		_cut_timer = 0.0
		cut_progressed.emit(0.0)
	return working


func stop_working() -> void:
	if not working:
		return
	working = false
	_cut_timer = 0.0
	cut_progressed.emit(0.0)


func get_work_position(slot: int) -> Vector3:
	var local := Vector3(-2.25, 0.0, 0.35) if slot % 2 == 0 else Vector3(2.25, 0.0, 0.35)
	var pos := _to_global_point(local)
	pos.y = _world.height_at(pos.x, pos.z) if _world != null else _mine_pos.y
	return pos


func get_work_facing(slot: int) -> Vector3:
	var local := Vector3(-2.25, 1.0, -2.7) if slot % 2 == 0 else Vector3(2.25, 1.0, -2.7)
	return _to_global_point(local)


func set_slot_active(slot: int, active: bool) -> void:
	if slot < 0 or slot >= _slot_active.size():
		return
	_slot_active[slot] = active
	if _face_dust.size() > slot:
		_face_dust[slot].emitting = active


func get_save_data() -> Dictionary:
	return {
		"state": int(state),
		"build_elapsed": _build_elapsed,
		"stone_count": stone_count,
		"working": false,
		"pos": [_mine_pos.x, _mine_pos.y, _mine_pos.z],
		"rot": _mine_rot_y,
	}


func restore(data: Dictionary) -> void:
	var old_collider := _mine.get_node_or_null("StoneMineCollider")
	if old_collider != null:
		old_collider.free()
	var arr: Array = data.get("pos", [_mine_pos.x, _mine_pos.y, _mine_pos.z])
	if arr.size() >= 3:
		_mine_pos = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	_mine_rot_y = float(data.get("rot", _mine_rot_y))
	_build_elapsed = clampf(float(data.get("build_elapsed", 0.0)), 0.0, BUILD_TIME)
	stone_count = maxi(0, int(data.get("stone_count", 0)))
	state = int(data.get("state", 0))
	working = false
	_cut_timer = 0.0
	if _ghost != null:
		_ghost.visible = false
	if state == State.PLOT:
		_mine.visible = false
		return
	_mine_fit = _fit_at(_mine_pos.x, _mine_pos.z, _mine_rot_y)
	var base_y: float = float(_mine_fit.get("base_y", _mine_pos.y))
	_mine_pos.y = base_y
	_mine.global_position = _mine_pos
	_mine.rotation.y = _mine_rot_y
	_mine.visible = true
	_fit_foundation_mesh(_foundation, _mine_fit, base_y)
	if state == State.BUILT:
		_apply_build_stage(5, 1.0)
		_add_collider()
	elif state == State.BUILDING or state == State.PAUSED_BUILD:
		var p := clampf(_build_elapsed / BUILD_TIME, 0.0, 1.0)
		var stage := mini(4, int(p * 5.0))
		_apply_build_stage(stage, p)
		if p >= 1.0:
			state = State.BUILT
			_add_collider()
	else:
		_mine.visible = false


func _build_stone_outcrops() -> void:
	if _world == null:
		return
	var rock_a := DesertWorld.make_craggy_rock_mesh(521)
	var rock_b := DesertWorld.make_craggy_rock_mesh(607)
	var pale := _mat("#c9bda9", 0.95, 0.02)
	var pale_dark := _mat("#9a8c79", 0.96, 0.02)
	var chalk := _mat("#e0d6c5", 0.9, 0.0)
	var spots := [
		Vector2(62.0, 1.0), Vector2(-54.0, 38.0), Vector2(-68.0, -26.0),
		Vector2(44.0, -58.0), Vector2(24.0, 66.0), Vector2(-22.0, -72.0),
		Vector2(48.0, -16.0), Vector2(-46.0, -10.0), Vector2(34.0, 30.0), Vector2(-30.0, 34.0),
		Vector2(-315.0, -205.0), Vector2(-205.0, -310.0), Vector2(-350.0, -285.0),
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 91841
	for spot in spots:
		if _world.track_distance(spot.x, spot.y) < 6.0:
			continue
		var cx: float = spot.x
		var cz: float = spot.y
		var cy := _world.height_at(cx, cz)
		_stone_clusters.append({"x": cx, "z": cz, "y": cy})
		for i in 9:
			var ang := rng.randf_range(0.0, TAU)
			var rr := rng.randf_range(1.8, 7.0)
			var rx := cx + cos(ang) * rr
			var rz := cz + sin(ang) * rr
			var bs := rng.randf_range(0.8, 2.2)
			_add_mesh(self, pale if i % 2 == 0 else pale_dark, rock_a if i % 2 == 0 else rock_b, Vector3(rx, _world.height_at(rx, rz) + bs * 0.22, rz), Vector3(bs, bs * rng.randf_range(0.7, 1.3), bs), Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.0, TAU), rng.randf_range(-0.2, 0.2)))
			if rng.randf() < 0.45:
				_add_mesh(self, chalk, rock_b, Vector3(rx + rng.randf_range(-0.4, 0.4), _world.height_at(rx, rz) + bs * 0.55, rz + rng.randf_range(-0.4, 0.4)), Vector3.ONE * bs * 0.3, Vector3(0.3, rng.randf_range(0.0, TAU), 0.2))
		var lbl := Label3D.new()
		lbl.text = "منبع سنگ"
		lbl.font = load("res://fonts/Vazirmatn-Bold.ttf") as Font
		lbl.font_size = 52
		lbl.pixel_size = 0.013
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.modulate = Color.html("#fff0d0")
		lbl.outline_modulate = Color.html("#20180f")
		lbl.outline_size = 10
		lbl.position = Vector3(cx, cy + 4.2, cz)
		add_child(lbl)


func _build_ghost_and_mine() -> void:
	var limestone := _mat("#c8bca8", 0.93, 0.02)
	var limestone_dark := _mat("#8c8070", 0.96, 0.03)
	var stone_edge := _mat("#a99a86", 0.84, 0.08)
	var timber := _mat("#6d4b2c", 0.9, 0.0)
	var timber_dark := _mat("#49321d", 0.94, 0.0)
	var iron := _mat("#444c52", 0.45, 0.72)
	var rust := _mat("#9c522d", 0.55, 0.5)
	var canvas := _mat("#b4402f", 0.9, 0.0)
	_lamp_mat = _mat("#ffbd68", 0.4, 0.0)
	_lamp_mat.emission_enabled = true
	_lamp_mat.emission = Color.html("#ff9d42")
	_lamp_mat.emission_energy_multiplier = 1.4

	_mine = Node3D.new()
	_mine.name = "StoneMine"
	_mine.visible = false
	add_child(_mine)

	# Stage 0: survey stakes, rope and a small planning table.
	var survey := Node3D.new()
	for x in [-3.6, 3.6]:
		for z in [-3.6, 3.6]:
			_add_box(survey, timber_dark, Vector3(0.12, 1.4, 0.12), Vector3(x, 0.7, z))
	for x in [-3.6, 3.6]:
		_add_box(survey, _rope_mat(), Vector3(0.035, 0.035, 7.25), Vector3(x, 0.82, 0.0))
	for z in [-3.6, 3.6]:
		_add_box(survey, _rope_mat(), Vector3(7.25, 0.035, 0.035), Vector3(0.0, 0.82, z))
	_add_box(survey, timber, Vector3(1.5, 0.1, 0.85), Vector3(-2.9, 0.85, 3.4))
	for dx in [-0.55, 0.55]:
		_add_box(survey, timber_dark, Vector3(0.08, 0.75, 0.08), Vector3(-2.9 + dx, 0.45, 3.4))
	_add_box(survey, canvas, Vector3(0.48, 0.34, 0.05), Vector3(-2.9, 1.12, 3.4))
	_mine.add_child(survey)
	_stage_nodes.append(survey)

	# Stage 1: terraced stone floor, retaining walls, ramp and rough quarry faces.
	var terraces := Node3D.new()
	_add_box(terraces, limestone_dark, Vector3(8.2, 0.24, 8.2), Vector3(0.0, 0.12, 0.0))
	_add_box(terraces, stone_edge, Vector3(8.4, 0.12, 0.5), Vector3(0.0, 0.28, -4.0))
	_add_box(terraces, stone_edge, Vector3(0.5, 0.12, 8.4), Vector3(-4.0, 0.28, 0.0))
	_add_box(terraces, stone_edge, Vector3(0.5, 0.12, 8.4), Vector3(4.0, 0.28, 0.0))
	_add_box(terraces, limestone, Vector3(7.4, 0.7, 0.55), Vector3(0.0, 0.55, -3.55))
	for x in [-3.4, 3.4]:
		_add_box(terraces, limestone, Vector3(0.55, 0.55, 6.6), Vector3(x, 0.5, 0.0))
	_add_box(terraces, limestone_dark, Vector3(3.8, 0.12, 1.35), Vector3(0.0, 0.24, 4.7), Vector3(-0.12, 0.0, 0.0))
	var rock_a := DesertWorld.make_craggy_rock_mesh(311)
	var rock_b := DesertWorld.make_craggy_rock_mesh(419)
	_add_mesh(terraces, limestone_dark, rock_a, Vector3(-2.35, 1.4, -2.75), Vector3(1.9, 2.2, 1.4), Vector3(0.0, 0.3, 0.0))
	_add_mesh(terraces, limestone, rock_b, Vector3(2.35, 1.4, -2.75), Vector3(1.9, 2.2, 1.4), Vector3(0.0, -0.4, 0.0))
	_add_mesh(terraces, limestone, rock_b, Vector3(0.0, 1.3, -3.2), Vector3(1.2, 1.6, 1.0), Vector3(0.0, 1.0, 0.0))
	for i in 5:
		var ang := float(i) * 1.31
		_add_mesh(terraces, limestone_dark, rock_a, Vector3(cos(ang) * 4.6, 0.3, 3.3 + sin(ang) * 0.5), Vector3(0.45, 0.35, 0.4), Vector3(0.0, ang, 0.0))
	_mine.add_child(terraces)
	_stage_nodes.append(terraces)

	# Stage 2: cutting shed, saw bench and tool rack.
	var shed := Node3D.new()
	for x in [-3.85, -1.55]:
		for z in [-1.55, 1.4]:
			_add_box(shed, timber, Vector3(0.16, 2.8, 0.16), Vector3(x, 1.4, z))
	for z in [-1.55, 1.4]:
		_add_box(shed, timber_dark, Vector3(2.55, 0.13, 0.16), Vector3(-2.7, 2.8, z))
	for x in [-3.85, -1.55]:
		_add_box(shed, timber_dark, Vector3(0.16, 0.13, 3.05), Vector3(x, 2.8, -0.08))
	_add_box(shed, timber, Vector3(2.2, 0.12, 0.9), Vector3(-2.7, 0.92, 0.7))
	for dx in [-0.8, 0.8]:
		for dz in [-0.3, 0.3]:
			_add_box(shed, timber_dark, Vector3(0.09, 0.8, 0.09), Vector3(-2.7 + dx, 0.45, 0.7 + dz))
	_saw_blade = Node3D.new()
	_saw_blade.position = Vector3(-2.7, 1.08, 0.7)
	shed.add_child(_saw_blade)
	var blade := CylinderMesh.new()
	blade.top_radius = 0.42
	blade.bottom_radius = 0.42
	blade.height = 0.06
	blade.radial_segments = 20
	var blade_mi := MeshInstance3D.new()
	blade_mi.mesh = blade
	blade_mi.material_override = rust
	blade_mi.rotation.z = PI * 0.5
	blade_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_saw_blade.add_child(blade_mi)
	_add_box(shed, timber_dark, Vector3(0.13, 1.5, 0.13), Vector3(-1.8, 1.35, 1.85))
	_add_box(shed, timber, Vector3(1.0, 0.08, 0.08), Vector3(-2.3, 1.85, 1.85))
	for i in 3:
		_add_box(shed, iron, Vector3(0.06, 0.42, 0.06), Vector3(-2.55 + float(i) * 0.18, 1.25, 1.85), Vector3(0.2, 0.0, 0.0))
	_mine.add_child(shed)
	_stage_nodes.append(shed)

	# Stage 3: A-frame crane, rails, cart and stone blocks.
	var crane := Node3D.new()
	for x in [-1.35, 1.35]:
		_add_box(crane, timber, Vector3(0.18, 3.6, 0.18), Vector3(x, 1.8, -0.9), Vector3(0.0, 0.0, -0.18 if x < 0.0 else 0.18))
	_add_box(crane, timber_dark, Vector3(3.0, 0.2, 0.2), Vector3(0.0, 3.5, -0.9))
	_add_box(crane, timber, Vector3(0.16, 2.3, 0.16), Vector3(1.9, 1.15, 1.6))
	_add_box(crane, timber_dark, Vector3(0.16, 0.2, 2.9), Vector3(1.9, 2.25, 0.5))
	_crane_top = Node3D.new()
	_crane_top.position = Vector3(0.0, 3.52, -0.9)
	crane.add_child(_crane_top)
	_add_box(_crane_top, iron, Vector3(0.55, 0.22, 0.22), Vector3(0.0, 0.0, 0.0))
	var pulley := CylinderMesh.new()
	pulley.top_radius = 0.2
	pulley.bottom_radius = 0.2
	pulley.height = 0.12
	pulley.radial_segments = 14
	var pulley_mi := MeshInstance3D.new()
	pulley_mi.mesh = pulley
	pulley_mi.material_override = iron
	pulley_mi.rotation.z = PI * 0.5
	pulley_mi.position = Vector3(0.0, 0.0, 0.0)
	_crane_top.add_child(pulley_mi)
	_add_box(crane, _rope_mat(), Vector3(0.045, 2.35, 0.045), Vector3(0.0, 2.25, -0.9))
	_hook = Node3D.new()
	_hook.position = Vector3(0.0, -2.1, -0.9)
	crane.add_child(_hook)
	_add_box(_hook, iron, Vector3(0.18, 0.42, 0.18), Vector3(0.0, 0.0, 0.0))
	_add_box(_hook, iron, Vector3(0.45, 0.1, 0.1), Vector3(0.0, -0.2, 0.0))
	_add_box(crane, stone_edge, Vector3(0.62, 0.34, 0.46), Vector3(0.0, 1.0, -0.9))
	for z in [1.2, 1.8, 2.4, 3.0]:
		_add_box(crane, iron, Vector3(0.07, 0.06, 0.55), Vector3(1.9, 0.18, z))
		_add_box(crane, iron, Vector3(0.07, 0.06, 0.55), Vector3(2.55, 0.18, z))
	_add_box(crane, timber_dark, Vector3(0.9, 0.6, 1.0), Vector3(2.2, 0.52, 2.7))
	for i in 3:
		_add_box(crane, stone_edge, Vector3(0.5, 0.32, 0.4), Vector3(2.2 + (float(i) - 1.0) * 0.18, 0.9, 2.7))
	_mine.add_child(crane)
	_stage_nodes.append(crane)

	# Stage 4: roof, awning, lamps, sign, pallets and finishing props.
	var finish := Node3D.new()
	_add_box(finish, iron, Vector3(2.75, 0.12, 3.3), Vector3(-2.7, 2.95, -0.08), Vector3(0.0, 0.0, -0.05))
	_add_box(finish, canvas, Vector3(2.35, 0.06, 1.4), Vector3(-2.7, 2.25, 2.3), Vector3(0.12, 0.0, 0.0))
	for x in [-3.65, -1.75]:
		_add_box(finish, timber_dark, Vector3(0.08, 1.75, 0.08), Vector3(x, 1.0, 2.95))
	_add_box(finish, timber, Vector3(0.18, 2.1, 0.18), Vector3(3.8, 1.05, -2.6))
	_add_box(finish, timber, Vector3(1.6, 0.13, 0.16), Vector3(3.05, 2.05, -2.6))
	_add_box(finish, _lamp_mat, Vector3(0.3, 0.34, 0.28), Vector3(2.3, 1.78, -2.6))
	_add_box(finish, _lamp_mat, Vector3(0.26, 0.34, 0.28), Vector3(-1.2, 1.8, 2.0))
	_add_box(finish, timber_dark, Vector3(0.13, 1.5, 0.13), Vector3(-4.0, 0.75, 2.2))
	_add_box(finish, timber, Vector3(1.35, 0.8, 0.09), Vector3(-4.0, 1.35, 2.2))
	_add_box(finish, timber_dark, Vector3(0.14, 2.2, 0.14), Vector3(4.05, 1.1, 3.4))
	_add_box(finish, timber, Vector3(1.45, 0.62, 0.12), Vector3(4.05, 2.2, 3.4))
	for i in 4:
		var x := 1.25 + float(i) * 0.7
		_add_box(finish, stone_edge, Vector3(0.58, 0.36, 0.44), Vector3(x, 0.45, 3.5), Vector3(0.0, float(i) * 0.12, 0.0))
		for j in 2:
			_add_box(finish, limestone, Vector3(0.54, 0.32, 0.42), Vector3(x + 0.04 * float(j), 0.78 + float(j) * 0.32, 3.5), Vector3(0.0, float(i) * 0.12 + 0.1, 0.0))
	var plaque := Label3D.new()
	plaque.text = "معدن سنگ"
	plaque.font = load("res://fonts/Vazirmatn-Bold.ttf") as Font
	plaque.font_size = 48
	plaque.pixel_size = 0.006
	plaque.modulate = Color.html("#fff0c9")
	plaque.outline_modulate = Color.html("#281b10")
	plaque.outline_size = 10
	plaque.position = Vector3(4.05, 2.2, 3.47)
	finish.add_child(plaque)
	_mine.add_child(finish)
	_stage_nodes.append(finish)

	# Dust emitters at both cutting faces and the saw bench.
	for i in NPC_SLOTS:
		var dust := _make_dust(0.9)
		dust.position = Vector3(-2.25 if i == 0 else 2.25, 0.8, 0.35)
		_mine.add_child(dust)
		_face_dust.append(dust)
	_saw_dust = _make_dust(0.7)
	_saw_dust.position = Vector3(-2.7, 1.0, 0.75)
	_mine.add_child(_saw_dust)
	_saw_dust.emitting = false

	_work_light = OmniLight3D.new()
	_work_light.light_color = Color.html("#ffc16a")
	_work_light.light_energy = 1.6
	_work_light.omni_range = 9.0
	_work_light.position = Vector3(-2.7, 2.4, 0.4)
	_work_light.shadow_enabled = false
	_mine.add_child(_work_light)
	_lantern_light = OmniLight3D.new()
	_lantern_light.light_color = Color.html("#ffd29a")
	_lantern_light.light_energy = 2.0
	_lantern_light.omni_range = 8.0
	_lantern_light.position = Vector3(3.2, 2.1, -2.2)
	_lantern_light.shadow_enabled = false
	_mine.add_child(_lantern_light)

	# Terrain-conforming foundation skirt (fitted on placement / restore).
	_foundation = TerrainFitScript.make_foundation_mesh(_mine, "TerrainFoundation", limestone_dark, Vector2(8.4, 9.4))

	# Ghost silhouette before runtime lights/particles are duplicated.
	_ghost = _mine.duplicate()
	_ghost.name = "StoneMineGhost"
	_ghost.visible = false
	add_child(_ghost)
	_ghost_foundation = _ghost.get_node_or_null("TerrainFoundation") as MeshInstance3D
	if _ghost_foundation != null and _ghost_foundation.mesh is BoxMesh:
		_ghost_foundation.mesh = (_ghost_foundation.mesh as BoxMesh).duplicate()
	var g_mat := StandardMaterial3D.new()
	g_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g_mat.albedo_color = Color(0.33, 0.88, 0.54, 0.36)
	g_mat.emission_enabled = true
	g_mat.emission = Color.html("#54e08a")
	g_mat.emission_energy_multiplier = 0.6
	g_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_mats.append(g_mat)
	_apply_ghost_material(_ghost, g_mat)


func _apply_build_stage(stage: int, progress: float) -> void:
	if _stage_nodes.size() < 5:
		return
	_stage_nodes[0].visible = stage < 5
	for i in range(1, 5):
		_stage_nodes[i].visible = stage >= i
	_mine.scale.y = lerpf(0.78, 1.0, progress)


func _add_collider() -> void:
	if _mine.get_node_or_null("StoneMineCollider") != null:
		return
	var body := StaticBody3D.new()
	body.name = "StoneMineCollider"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var bottom := minf(0.0, TerrainFitScript.foundation_bottom_y(_mine_fit, _mine_pos.y))
	var top := 3.2
	box.size = Vector3(8.0, top - bottom, 2.1)
	cs.shape = box
	cs.position = Vector3(0.0, (top + bottom) * 0.5, -2.9)
	body.add_child(cs)
	var shed := CollisionShape3D.new()
	var shed_box := BoxShape3D.new()
	shed_box.size = Vector3(2.4, 2.8 - bottom, 1.4)
	shed.shape = shed_box
	shed.position = Vector3(-2.7, (2.8 + bottom) * 0.5, -0.8)
	body.add_child(shed)
	_mine.add_child(body)


func _apply_ghost_material(node: Node, mat: StandardMaterial3D) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif node is CPUParticles3D:
		(node as CPUParticles3D).emitting = false
		(node as CPUParticles3D).visible = false
	elif node is OmniLight3D:
		(node as OmniLight3D).visible = false
	elif node is Label3D:
		(node as Label3D).visible = false
	for child in node.get_children():
		_apply_ghost_material(child, mat)


func _to_global_point(local: Vector3) -> Vector3:
	return _mine.to_global(local) if _mine != null else _mine_pos + local


func _add_box(parent: Node3D, mat: StandardMaterial3D, size: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _add_mesh(parent: Node3D, mat: StandardMaterial3D, mesh_res: Mesh, pos: Vector3, sc: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh_res
	mi.material_override = mat
	mi.position = pos
	mi.scale = sc
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _mat(color: String, rough: float, metal: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html(color)
	mat.roughness = rough
	mat.metallic = metal
	return mat


func _rope_mat() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html("#b8a47e")
	mat.roughness = 0.95
	return mat


func _block_mesh() -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = Vector3(0.62, 0.34, 0.46)
	return bm


func _make_dust(size: float) -> CPUParticles3D:
	var dust := CPUParticles3D.new()
	dust.amount = 18
	dust.lifetime = 1.6
	dust.direction = Vector3.UP
	dust.spread = 38.0
	dust.initial_velocity_min = 0.5
	dust.initial_velocity_max = 1.3
	dust.scale_amount_min = 0.2 * size
	dust.scale_amount_max = 0.6 * size
	var quad := QuadMesh.new()
	quad.size = Vector2(0.7, 0.7)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(0.72, 0.66, 0.56, 0.45)
	mat.albedo_texture = GameFx.smoke_texture()
	quad.material = mat
	dust.mesh = quad
	dust.emitting = false
	return dust
