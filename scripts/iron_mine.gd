class_name IronMineSystem
extends Node3D
## Iron ore outcrops, mine ghost preview, 5-stage build, and passive iron extraction.

const TerrainFitScript := preload("res://scripts/terrain_fit.gd")

signal build_progressed(progress: float, stage: int)
signal build_completed
signal iron_extracted(total_iron: int)
signal extract_progressed(progress: float)

const MINE_WOOD_COST: int = 80
const MINE_BUILD_TIME: float = 8.0
const EXTRACT_INTERVAL: float = 8.0

enum State { PLOT, PLACING, BUILDING, PAUSED_BUILD, BUILT }

var state: State = State.PLOT
var working: bool = false
var iron_count: int = 0
var placement_valid: bool = false
var placement_reason: String = ""
var nearest_ore_distance: float = 999.0

var _world: DesertWorld
var _fx: GameFx
var _clusters: Array[Dictionary] = []
var _ghost: Node3D
var _ghost_mats: Array[StandardMaterial3D] = []
var _mine: Node3D
var _stage_nodes: Array[Node3D] = []
var _lamp_mat: StandardMaterial3D
var _mine_smoke: CPUParticles3D
var _interior_light: OmniLight3D
var _lantern_light: OmniLight3D
var _mining_camera: Camera3D
var _mine_pos: Vector3 = Vector3.ZERO
var _mine_rot_y: float = 0.0
var _mine_fit: Dictionary = {}
var _ghost_fit: Dictionary = {}
var _foundation: MeshInstance3D
var _ghost_foundation: MeshInstance3D

var _build_elapsed: float = 0.0
var _extract_timer: float = 0.0
var _ember_timer: float = 0.0
var _rng := RandomNumberGenerator.new()


func setup(world: DesertWorld, fx: GameFx) -> void:
	_world = world
	_fx = fx


func _ready() -> void:
	_rng.seed = 45197
	if _world != null:
		_build_ore_outcrops()
	_build_ghost_and_mine()


func _process(delta: float) -> void:
	if state == State.BUILT and working:
		_ember_timer -= delta
		if _ember_timer <= 0.0:
			_ember_timer = _rng.randf_range(0.45, 0.95)
			if _fx != null:
				_fx.spawn_flash(get_entrance_point(), 0.28, Color.html("#ffa45a"))

		_extract_timer += delta
		if _extract_timer >= EXTRACT_INTERVAL:
			_extract_timer -= EXTRACT_INTERVAL
			iron_count += 1
			var sp := get_entrance_point() + Vector3(0.0, 0.6, 0.0)
			if _fx != null:
				_fx.spawn_sparks(sp, 10, 0.3, Color.html("#ffc06a"))
			Sfx.play_clank(sp)
			iron_extracted.emit(iron_count)
		extract_progressed.emit(clampf(_extract_timer / EXTRACT_INTERVAL, 0.0, 1.0))


func advance_build(delta: float) -> bool:
	if state != State.BUILDING:
		return false
	_build_elapsed = minf(MINE_BUILD_TIME, _build_elapsed + delta)
	var p := _build_elapsed / MINE_BUILD_TIME
	var stage := mini(4, int(p * 5.0))
	_apply_build_stage(stage, p)
	build_progressed.emit(p, stage + 1)

	if p >= 1.0:
		state = State.BUILT
		_apply_build_stage(5, 1.0)
		_add_mine_collider()
		if _fx != null:
			_fx.spawn_dust(_mine_pos, 1.6)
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
	return clampf(_build_elapsed / MINE_BUILD_TIME, 0.0, 1.0)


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
	return TerrainFitScript.footprint_info(_world, Vector3(px, 0.0, pz), rot, Vector2(-2.75, -1.9), Vector2(2.75, 3.8), 4, 4)


func _fit_foundation_mesh(mesh_instance: MeshInstance3D, fit: Dictionary, base_y: float) -> void:
	if mesh_instance == null:
		return
	TerrainFitScript.shape_foundation_mesh(mesh_instance, fit, base_y, Vector2(0.0, 0.95), Vector2(5.4, 5.6), 0.05)


## Height the foundation platform adds for workers standing on the mine pad
## (-INF when the position is outside it or the mine is not complete).
func get_walk_height(pos: Vector3) -> float:
	if state != State.BUILT or _mine == null:
		return -INF
	var local := _mine.to_local(pos)
	if local.x >= -2.65 and local.x <= 2.65 and local.z >= -1.8 and local.z <= 3.7:
		return _mine_pos.y + 0.05
	return -INF


func update_preview(player_pos: Vector3, forward_dir: Vector3) -> void:
	if state != State.PLACING or _world == null:
		return
	var flat_dir := Vector3(forward_dir.x, 0.0, forward_dir.z).normalized()
	if flat_dir.length_squared() < 0.01:
		flat_dir = Vector3(0.0, 0.0, 1.0)
	var px := player_pos.x + flat_dir.x * 7.5
	var pz := player_pos.z + flat_dir.z * 7.5
	var rot_y := atan2(-flat_dir.x, -flat_dir.z)
	_ghost_fit = _fit_at(px, pz, rot_y)
	var py: float = float(_ghost_fit.get("base_y", _world.height_at(px, pz)))
	_ghost.global_position = Vector3(px, py, pz)
	_ghost.rotation.y = rot_y
	_fit_foundation_mesh(_ghost_foundation, _ghost_fit, py)

	var nearest := 999.0
	for c in _clusters:
		var d := Vector2(px - float(c["x"]), pz - float(c["z"])).length()
		if d < nearest:
			nearest = d
	nearest_ore_distance = nearest

	var r := Vector2(px, pz).length()
	var slope := absf(_world.height_at(px + 2.5, pz) - _world.height_at(px - 2.5, pz)) + absf(_world.height_at(px, pz + 2.5) - _world.height_at(px, pz - 2.5))
	placement_valid = true
	placement_reason = ""
	if r < 14.5:
		placement_valid = false
		placement_reason = "خارج از محدوده‌ی قرارگاه بسازید"
	elif _world.track_distance(px, pz) < 4.5:
		placement_valid = false
		placement_reason = "روی جاده‌ی تدارکاتی قابل ساخت نیست"
	elif nearest > 16.0:
		placement_valid = false
		placement_reason = "نزدیک یک منبع سنگ آهن بروید (%d متر)" % roundi(nearest)
	elif slope > 2.8:
		placement_valid = false
		placement_reason = "زمین این نقطه شیب زیادی دارد"

	var col := Color.html("#54e08a") if placement_valid else Color.html("#ff5a4a")
	for mat in _ghost_mats:
		mat.albedo_color = Color(col.r, col.g, col.b, 0.36)
		mat.emission = col


func confirm_placement(wood_available: int) -> bool:
	if state != State.PLACING or not placement_valid or wood_available < MINE_WOOD_COST:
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
		_fx.spawn_dust(_mine_pos, 1.1)
	return true


func is_near_mine(pos: Vector3, radius: float = 7.2) -> bool:
	if state != State.BUILT:
		return false
	return Vector2(pos.x - _mine_pos.x, pos.z - _mine_pos.z).length() < radius


func is_near_paused_mine(pos: Vector3, radius: float = 7.5) -> bool:
	if state != State.PAUSED_BUILD:
		return false
	return Vector2(pos.x - _mine_pos.x, pos.z - _mine_pos.z).length() < radius


func get_mine_position() -> Vector3:
	return _mine_pos


func get_save_data() -> Dictionary:
	return {
		"state": int(state),
		"working": working,
		"iron_count": iron_count,
		"build_elapsed": _build_elapsed,
		"pos": [_mine_pos.x, _mine_pos.y, _mine_pos.z],
		"rot": _mine_rot_y,
	}


func restore(data: Dictionary) -> void:
	var old_collider := _mine.get_node_or_null("MineCollider")
	if old_collider != null:
		old_collider.free()
	var arr: Array = data.get("pos", [_mine_pos.x, _mine_pos.y, _mine_pos.z])
	if arr.size() >= 3:
		_mine_pos = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	_mine_rot_y = float(data.get("rot", _mine_rot_y))
	_build_elapsed = clampf(float(data.get("build_elapsed", 0.0)), 0.0, MINE_BUILD_TIME)
	iron_count = maxi(0, int(data.get("iron_count", 0)))
	state = int(data.get("state", 0))
	working = false
	if _lamp_mat != null:
		_lamp_mat.emission_energy_multiplier = 0.0
	if _interior_light != null:
		_interior_light.visible = false
	if _lantern_light != null:
		_lantern_light.visible = false
	if _mine_smoke != null:
		_mine_smoke.emitting = false
	_extract_timer = 0.0
	_ember_timer = 0.0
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
		_add_mine_collider()
	elif state == State.BUILDING or state == State.PAUSED_BUILD:
		var p := clampf(_build_elapsed / MINE_BUILD_TIME, 0.0, 1.0)
		var stage := mini(4, int(p * 5.0))
		_apply_build_stage(stage, p)
		if p >= 1.0:
			state = State.BUILT
			_add_mine_collider()
	else:
		_mine.visible = false
	if state == State.BUILT and bool(data.get("working", false)):
		toggle_working()


func get_build_work_spot() -> Vector3:
	var wp := _mine.to_global(Vector3(-1.85, 0.0, 3.15))
	var wy := _world.height_at(wp.x, wp.z) if _world != null else _mine_pos.y
	return Vector3(wp.x, maxf(wy, _mine_pos.y) + 0.05, wp.z)


func toggle_working() -> bool:
	if state != State.BUILT:
		return false
	working = not working
	if _lamp_mat != null:
		_lamp_mat.emission_energy_multiplier = 4.2 if working else 0.0
	if _interior_light != null:
		_interior_light.visible = working
	if _lantern_light != null:
		_lantern_light.visible = working
	if _mine_smoke != null:
		_mine_smoke.emitting = working
	if not working:
		extract_progressed.emit(0.0)
	Sfx.play_clank(_mine_pos)
	return working


func set_mining_camera_active(active: bool) -> void:
	if _mining_camera == null:
		return
	if active and _mine != null:
		_mining_camera.position = Vector3(4.2, 4.1, 9.6)
		_mining_camera.look_at(_mine.to_global(Vector3(0.2, 2.6, -0.2)), Vector3.UP)
	_mining_camera.current = active


func get_entrance_point() -> Vector3:
	return _mine_pos + Vector3(sin(_mine_rot_y) * 2.2, 1.3, cos(_mine_rot_y) * 2.2)


func get_work_position(slot: int) -> Vector3:
	## Two miners can work at the left/right sections of the entrance.
	if _mine == null:
		return _mine_pos
	var forward := Vector3(sin(_mine_rot_y), 0.0, cos(_mine_rot_y))
	var lateral := Vector3(cos(_mine_rot_y), 0.0, -sin(_mine_rot_y))
	var side := -1.35 if slot % 2 == 0 else 1.35
	var pos := _mine_pos + forward * 3.2 + lateral * side
	pos.y = _mine_pos.y + 0.05
	return pos


func _build_ore_outcrops() -> void:
	var rock_mesh_a := DesertWorld.make_craggy_rock_mesh(41)
	var rock_mesh_b := DesertWorld.make_craggy_rock_mesh(73)

	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color.html("#2a2622")
	dark_mat.roughness = 0.86
	dark_mat.metallic = 0.16

	var rust_mat := StandardMaterial3D.new()
	rust_mat.albedo_color = Color.html("#a65028")
	rust_mat.roughness = 0.42
	rust_mat.metallic = 0.62
	rust_mat.emission_enabled = true
	rust_mat.emission = Color.html("#3a1204")
	rust_mat.emission_energy_multiplier = 0.55

	var spots := [
		Vector2(-58.0, 34.0),
		Vector2(-46.0, -62.0),
		Vector2(62.0, -40.0),
		Vector2(76.0, 12.0),
		Vector2(-24.0, 44.0),
		Vector2(36.0, -48.0),
		Vector2(-300.0, -160.0),
		Vector2(-190.0, -300.0),
		Vector2(-355.0, -250.0),
	]
	for spot in spots:
		if _world.track_distance(spot.x, spot.y) < 6.0:
			continue
		var cx: float = spot.x
		var cz: float = spot.y
		var cy := _world.height_at(cx, cz)
		_clusters.append({"x": cx, "z": cz, "y": cy})

		for i in 10:
			var ang := _rng.randf_range(0.0, TAU)
			var rr := _rng.randf_range(2.2, 8.5)
			var rx := cx + cos(ang) * rr
			var rz := cz + sin(ang) * rr
			var bs := _rng.randf_range(0.7, 1.75)
			var mi := MeshInstance3D.new()
			mi.mesh = rock_mesh_a if (i % 2 == 0) else rock_mesh_b
			mi.material_override = dark_mat
			mi.position = Vector3(rx, _world.height_at(rx, rz) + bs * 0.24, rz)
			mi.rotation = Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(0.0, TAU), _rng.randf_range(-0.3, 0.3))
			mi.scale = Vector3(bs * _rng.randf_range(0.85, 1.35), bs * _rng.randf_range(0.6, 1.15), bs * _rng.randf_range(0.85, 1.35))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mi)

			if _rng.randf() < 0.65:
				var vein := MeshInstance3D.new()
				vein.mesh = rock_mesh_b
				vein.material_override = rust_mat
				vein.position = mi.position + Vector3(_rng.randf_range(-0.35, 0.35), bs * 0.28, _rng.randf_range(-0.35, 0.35))
				vein.rotation = Vector3(_rng.randf_range(-0.5, 0.5), _rng.randf_range(0.0, TAU), _rng.randf_range(-0.5, 0.5))
				vein.scale = Vector3.ONE * bs * _rng.randf_range(0.32, 0.52)
				add_child(vein)

		var lbl := Label3D.new()
		lbl.text = "منبع آهن"
		lbl.font_size = 54
		lbl.pixel_size = 0.014
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.modulate = Color.html("#ffe4bb")
		lbl.outline_modulate = Color.html("#1a120a")
		lbl.outline_size = 10
		lbl.position = Vector3(cx, cy + 4.8, cz)
		add_child(lbl)


func _build_ghost_and_mine() -> void:
	var wood := _make_mat("#745232", 0.9, 0.0)
	var wood_dark := _make_mat("#4e3520", 0.92, 0.0)
	var stone := _make_mat("#594f46", 0.95, 0.05)
	var stone_dark := _make_mat("#3b342e", 0.96, 0.05)
	var iron := _make_mat("#474d54", 0.45, 0.78)
	var rust := _make_mat("#a45228", 0.48, 0.55)
	var cloth := _make_mat("#b53728", 0.9, 0.0)
	_lamp_mat = _make_mat("#ffb85c", 0.35, 0.0)
	_lamp_mat.emission_enabled = true
	_lamp_mat.emission = Color.html("#ff9638")
	_lamp_mat.emission_energy_multiplier = 0.0

	_mine = Node3D.new()
	_mine.name = "IronMine"
	_mine.visible = false
	add_child(_mine)

	# Stage 0: Scaffold
	var scaffold := Node3D.new()
	for sx in [-2.65, 2.65]:
		for sz in [-1.55, 1.55]:
			_add_box(scaffold, wood, Vector3(0.12, 3.5, 0.12), Vector3(sx, 1.75, sz))
	for y in [1.0, 2.2, 3.3]:
		_add_box(scaffold, wood, Vector3(5.3, 0.08, 0.08), Vector3(0.0, y, 1.55))
		_add_box(scaffold, wood, Vector3(5.3, 0.08, 0.08), Vector3(0.0, y, -1.55))
	_mine.add_child(scaffold)
	_stage_nodes.append(scaffold)

	# Stage 1: Rails & Cart
	var rails := Node3D.new()
	for i in 6:
		_add_box(rails, wood, Vector3(1.68, 0.09, 0.24), Vector3(0.0, 0.08, 0.55 + i * 0.6))
	_add_box(rails, iron, Vector3(0.09, 0.07, 3.35), Vector3(-0.54, 0.16, 2.0))
	_add_box(rails, iron, Vector3(0.09, 0.07, 3.35), Vector3(0.54, 0.16, 2.0))
	_add_box(rails, wood_dark, Vector3(1.08, 0.58, 0.88), Vector3(0.0, 0.71, 2.35))
	_add_box(rails, iron, Vector3(1.13, 0.1, 0.92), Vector3(0.0, 0.98, 2.35))
	_mine.add_child(rails)
	_stage_nodes.append(rails)

	# Stage 2: Rocky Mound & Tunnel
	var mound := Node3D.new()
	var rock_a := DesertWorld.make_craggy_rock_mesh(111)
	var rock_b := DesertWorld.make_craggy_rock_mesh(223)
	_add_mesh(mound, stone_dark, rock_a, Vector3(0.0, 1.1, -0.8), Vector3(2.3, 2.0, 2.0), Vector3(0.05, 0.4, -0.05))
	_add_mesh(mound, stone, rock_b, Vector3(-1.85, 1.0, -0.1), Vector3(1.5, 1.9, 1.65), Vector3(0.1, 1.1, 0.08))
	_add_mesh(mound, stone, rock_a, Vector3(1.85, 0.95, -0.1), Vector3(1.55, 1.85, 1.6), Vector3(-0.08, -0.9, -0.1))
	_add_mesh(mound, stone, rock_b, Vector3(0.0, 2.35, -0.25), Vector3(2.4, 1.1, 1.9), Vector3(0.12, 0.25, 0.0))
	_add_mesh(mound, rust, rock_b, Vector3(-1.5, 1.25, 0.72), Vector3(0.45, 0.42, 0.44), Vector3(0.4, 0.7, 0.2))
	_add_mesh(mound, rust, rock_a, Vector3(1.5, 1.05, 0.72), Vector3(0.45, 0.42, 0.44), Vector3(-0.3, 1.5, -0.2))
	_add_box(mound, wood_dark, Vector3(1.5, 0.08, 2.5), Vector3(0.0, 0.07, -0.7))
	_mine.add_child(mound)
	_stage_nodes.append(mound)

	# Stage 3: Roof, Chimney & Banner
	var roof := Node3D.new()
	_add_box(roof, wood_dark, Vector3(2.35, 0.18, 3.5), Vector3(-0.94, 3.52, -0.15), Vector3(0.0, 0.0, 0.55))
	_add_box(roof, wood_dark, Vector3(2.35, 0.18, 3.5), Vector3(0.94, 3.52, -0.15), Vector3(0.0, 0.0, -0.55))
	_add_box(roof, wood, Vector3(0.28, 0.26, 3.62), Vector3(0.0, 4.05, -0.15))
	_add_box(roof, iron, Vector3(0.32, 0.9, 0.32), Vector3(1.35, 4.35, -0.9))
	_add_box(roof, cloth, Vector3(0.78, 0.9, 0.08), Vector3(0.0, 3.35, 1.57))
	_mine.add_child(roof)
	_stage_nodes.append(roof)

	# Stage 4: Lantern Posts & Sign
	var props := Node3D.new()
	_add_box(props, wood_dark, Vector3(0.16, 2.3, 0.16), Vector3(2.25, 1.15, 1.1))
	_add_box(props, wood, Vector3(0.72, 0.13, 0.16), Vector3(2.0, 2.27, 1.1))
	_add_box(props, _lamp_mat, Vector3(0.26, 0.28, 0.23), Vector3(1.76, 2.0, 1.1))
	_add_box(props, _lamp_mat, Vector3(0.22, 0.24, 0.22), Vector3(-1.72, 1.96, 1.04))
	_add_box(props, wood_dark, Vector3(0.14, 1.6, 0.14), Vector3(-2.35, 0.8, 1.55))
	_add_box(props, wood, Vector3(1.3, 0.82, 0.1), Vector3(-2.35, 1.45, 1.55))
	_mine.add_child(props)
	_stage_nodes.append(props)

	_mine_smoke = CPUParticles3D.new()
	_mine_smoke.amount = 34
	_mine_smoke.lifetime = 3.6
	_mine_smoke.direction = Vector3.UP
	_mine_smoke.spread = 24.0
	_mine_smoke.initial_velocity_min = 1.4
	_mine_smoke.initial_velocity_max = 2.9
	_mine_smoke.scale_amount_min = 1.2
	_mine_smoke.scale_amount_max = 3.2
	var sm_quad := QuadMesh.new()
	sm_quad.size = Vector2(1.3, 1.3)
	var sm_mat := StandardMaterial3D.new()
	sm_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm_mat.albedo_color = Color(0.36, 0.32, 0.30, 0.78)
	sm_mat.albedo_texture = GameFx.smoke_texture()
	sm_quad.material = sm_mat
	_mine_smoke.mesh = sm_quad
	_mine_smoke.position = Vector3(1.35, 4.9, -0.9)
	_mine_smoke.emitting = false
	_mine.add_child(_mine_smoke)

	# Terrain-conforming foundation skirt (fitted on placement / restore).
	_foundation = TerrainFitScript.make_foundation_mesh(_mine, "TerrainFoundation", stone, Vector2(5.4, 5.6))

	# Ghost preview silhouette (duplicated before attaching lights and camera)
	_ghost = _mine.duplicate()
	_ghost.name = "IronMineGhost"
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

	_interior_light = OmniLight3D.new()
	_interior_light.light_color = Color.html("#ff9638")
	_interior_light.light_energy = 5.2
	_interior_light.omni_range = 14.0
	_interior_light.position = Vector3(0.0, 1.75, 0.55)
	_interior_light.visible = false
	_mine.add_child(_interior_light)

	_lantern_light = OmniLight3D.new()
	_lantern_light.light_color = Color.html("#ffc270")
	_lantern_light.light_energy = 3.0
	_lantern_light.omni_range = 10.0
	_lantern_light.position = Vector3(1.75, 2.15, 1.35)
	_lantern_light.visible = false
	_mine.add_child(_lantern_light)

	_mining_camera = Camera3D.new()
	_mining_camera.name = "MiningExteriorCamera"
	_mining_camera.fov = 48.0
	_mining_camera.far = 520.0
	_mining_camera.position = Vector3(3.6, 5.2, 7.8)
	_mine.add_child(_mining_camera)


func _apply_ghost_material(node: Node, mat: StandardMaterial3D) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif node is CPUParticles3D:
		(node as CPUParticles3D).emitting = false
		(node as CPUParticles3D).visible = false
	for child in node.get_children():
		_apply_ghost_material(child, mat)


func _apply_build_stage(stage: int, progress: float) -> void:
	if _stage_nodes.size() < 5:
		return
	_stage_nodes[0].visible = stage < 5
	for i in range(1, 5):
		_stage_nodes[i].visible = stage >= i
	_mine.scale.y = lerpf(0.75, 1.0, progress)


func _add_mine_collider() -> void:
	if _mine.get_node_or_null("MineCollider") != null:
		return
	var body := StaticBody3D.new()
	body.name = "MineCollider"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var bottom := minf(0.0, TerrainFitScript.foundation_bottom_y(_mine_fit, _mine_pos.y))
	var top := 3.6
	box.size = Vector3(5.6, top - bottom, 4.2)
	cs.shape = box
	cs.position = Vector3(0.0, (top + bottom) * 0.5, 0.0)
	body.add_child(cs)
	_mine.add_child(body)


func _add_box(parent: Node3D, mat: StandardMaterial3D, sz: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)


func _add_mesh(parent: Node3D, mat: StandardMaterial3D, mesh_res: Mesh, pos: Vector3, sc: Vector3, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh_res
	mi.material_override = mat
	mi.position = pos
	mi.scale = sc
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)


func _make_mat(hex: String, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.html(hex)
	m.roughness = rough
	m.metallic = metal
	return m
