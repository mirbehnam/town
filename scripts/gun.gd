class_name ZpuGun
extends Node3D
## ZPU-4 anti-aircraft mount: turret aiming, quadruple fire, heat, damage and repair.

signal shot_fired(origin: Vector3, direction: Vector3)
signal health_changed(value: float)
signal heat_changed(value: float, overheated: bool)
signal repair_changed(active: bool, progress: float)
signal destroyed
signal gunner_changed(name: String)

const MAX_HEALTH: float = 100.0
const MAX_HEAT: float = 100.0
const REPAIR_TIME: float = 15.0
const FOCUS_DISTANCE: float = 92.0

var health: float = MAX_HEALTH
var heat: float = 0.0
var overheated: bool = false
var mounted: bool = false
var repairing: bool = false
var external_hammer: bool = false
var destroyed_flag: bool = false

var elevation_degrees: float = 6.0

var _model: Node3D
var _turret: Node3D
var _elevation: Node3D
var _camera_rig: Node3D
var _camera: Camera3D
var _gunner: SoldierRig
var _muzzle_nodes: Array[Node3D] = []
var _muzzle_flashes: Array[MeshInstance3D] = []
var _heat_materials: Array[StandardMaterial3D] = []
var _smoke: GPUParticles3D
var _fire: GPUParticles3D
var _muzzle_light: OmniLight3D
var _heat_light: OmniLight3D
var _elev_base_z: float = 0.0
var _steam_timer: float = 0.0
var _fx: GameFx

var _fire_cooldown: float = 0.0
var _heat_lock: float = 0.0
var _flash_time: float = 0.0
var _aim_time: float = 0.0
var _fire_anim_time: float = 0.0
var _recoil: float = 0.0
var _shake: float = 0.0
var _repair_elapsed: float = 0.0
var _repair_start_health: float = 0.0
var _ui_timer: float = 0.0
var _last_shot_anim: float = 0.0
var _time: float = 0.0
var _muzzle_origin := Vector3.ZERO


func _ready() -> void:
	var packed := load("res://models/aa_gun_zpu4.glb") as PackedScene
	_model = packed.instantiate()
	_model.name = "GunModel"
	add_child(_model)

	_turret = _model.get_node_or_null("ZPU4_AA_Gun/AA_Turret") as Node3D
	_elevation = _model.get_node_or_null("ZPU4_AA_Gun/AA_Turret/AA_Elevation") as Node3D
	if _turret == null or _elevation == null:
		push_error("ZpuGun: turret nodes missing")
		return

	_turret.rotation.y = 0.0
	_elevation.rotation.x = -deg_to_rad(elevation_degrees)
	_elev_base_z = _elevation.position.z

	_prepare_materials(_model)
	_prepare_barrels()
	_build_camera()
	_build_gunner()
	_build_damage_fx()


func set_fx(fx_node: GameFx) -> void:
	_fx = fx_node

	health_changed.emit(health)
	heat_changed.emit(heat, false)


func _prepare_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var key := mi.name.to_lower()
		for surface in mi.mesh.get_surface_count():
			var base := mi.get_active_material(surface)
			var mat: StandardMaterial3D
			if base is StandardMaterial3D:
				mat = (base as StandardMaterial3D).duplicate() as StandardMaterial3D
			else:
				mat = StandardMaterial3D.new()
			var mat_name := mat.resource_name.to_lower()
			if mat_name.contains("khaki"):
				mat.albedo_color = Color.html("#625e3e")
				mat.metallic = 0.16
				mat.roughness = 0.72
			elif mat_name.contains("chrome"):
				mat.albedo_color = Color.html("#c3bfb3")
				mat.metallic = 1.0
				mat.roughness = 0.22
			elif mat_name.contains("gunmetal"):
				mat.albedo_color = Color.html("#333739")
				mat.metallic = 0.9
				mat.roughness = 0.4
			elif mat_name.contains("rubber"):
				mat.albedo_color = Color.html("#171614")
				mat.metallic = 0.0
				mat.roughness = 0.95
			elif key.contains("tire") or key.contains("tread"):
				mat.albedo_color = Color.html("#171614")
				mat.metallic = 0.0
				mat.roughness = 0.95
			elif key.contains("hub") or key.contains("rim") or key.contains("axle"):
				mat.albedo_color = Color.html("#c3bfb3")
				mat.metallic = 0.95
				mat.roughness = 0.24
			elif key.contains("barrel") or key.contains("receiver") or key.contains("jacket") or key.contains("flashhider") or key.contains("sight"):
				mat.albedo_color = Color.html("#333739")
				mat.metallic = 0.9
				mat.roughness = 0.4
			elif key.contains("wheel"):
				mat.albedo_color = Color.html("#555136")
				mat.metallic = 0.16
				mat.roughness = 0.72
			else:
				mat.albedo_color = Color.html("#625e3e")
				mat.metallic = 0.16
				mat.roughness = 0.72
			mi.set_surface_override_material(surface, mat)
	for child in node.get_children():
		_prepare_materials(child)


func _prepare_barrels() -> void:
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flash_mat.albedo_color = Color(1.0, 0.78, 0.38, 0.95)
	flash_mat.albedo_texture = GameFx.fireball_texture()
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.65, 0.24)
	flash_mat.emission_energy_multiplier = 5.5
	flash_mat.disable_receive_shadows = true

	var streak_quad := QuadMesh.new()
	streak_quad.size = Vector2(0.46, 0.85)
	streak_quad.material = flash_mat
	var flare_quad := QuadMesh.new()
	flare_quad.size = Vector2(0.58, 0.58)
	flare_quad.material = flash_mat

	for i in 4:
		var fh := _model.find_child("Gun_FlashHider_%d" % i, true, false) as Node3D
		if fh == null:
			continue
		_muzzle_nodes.append(fh)

		var flash_root := Node3D.new()
		flash_root.position = Vector3(0.0, 0.0, 0.24)
		flash_root.visible = false

		var plane_a := MeshInstance3D.new()
		plane_a.mesh = streak_quad
		plane_a.rotation.x = PI * 0.5
		plane_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash_root.add_child(plane_a)

		var plane_b := MeshInstance3D.new()
		plane_b.mesh = streak_quad
		plane_b.rotation = Vector3(PI * 0.5, 0.0, PI * 0.5)
		plane_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash_root.add_child(plane_b)

		var flare := MeshInstance3D.new()
		flare.mesh = flare_quad
		flare.position = Vector3(0.0, 0.0, -0.1)
		flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash_root.add_child(flare)

		fh.add_child(flash_root)
		_muzzle_flashes.append(plane_a)
		flash_root.set_meta("root", true)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color.html("#ffb066")
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 24.0
	_muzzle_light.shadow_enabled = false
	_muzzle_light.position = Vector3(0.0, 0.4, 2.2)
	_elevation.add_child(_muzzle_light)

	_heat_light = OmniLight3D.new()
	_heat_light.light_color = Color.html("#ff3a12")
	_heat_light.light_energy = 0.0
	_heat_light.omni_range = 14.0
	_heat_light.shadow_enabled = false
	_heat_light.position = Vector3(0.0, 0.3, 1.5)
	_elevation.add_child(_heat_light)

	for mesh_name in ["Gun_Barrel_%d", "Gun_Jacket_%d", "Gun_FlashHider_%d"]:
		for i in 4:
			var mi := _model.find_child(mesh_name % i, true, false) as MeshInstance3D
			if mi == null:
				continue
			for surface in mi.mesh.get_surface_count():
				var base := mi.get_active_material(surface) as StandardMaterial3D
				if base == null:
					continue
				var hot := base.duplicate() as StandardMaterial3D
				hot.emission_enabled = true
				hot.emission = Color(1.0, 0.18, 0.02)
				hot.emission_energy_multiplier = 0.0
				mi.set_surface_override_material(surface, hot)
				_heat_materials.append(hot)


func _build_camera() -> void:
	_camera_rig = Node3D.new()
	_camera_rig.name = "GunCameraRig"
	_camera_rig.position = Vector3(1.55, 3.15, -6.4)
	_turret.add_child(_camera_rig)

	_camera = Camera3D.new()
	_camera.name = "GunCamera"
	_camera.rotation.y = PI
	_camera.fov = 62.0
	_camera.near = 0.1
	_camera.far = 1600.0
	_camera.current = false
	_camera_rig.add_child(_camera)


func _build_gunner() -> void:
	var seat := Node3D.new()
	seat.name = "GunnerSeat"
	seat.position = Vector3(0.0, 0.04, -0.5)
	_turret.add_child(seat)

	_gunner = SoldierRig.new()
	_gunner.name = "Gunner"
	seat.add_child(_gunner)
	_gunner.show_model(false)
	_gunner.process_mode = Node.PROCESS_MODE_DISABLED


func _build_damage_fx() -> void:
	var smoke_mat := ParticleProcessMaterial.new()
	smoke_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	smoke_mat.emission_sphere_radius = 0.35
	smoke_mat.direction = Vector3.UP
	smoke_mat.spread = 22.0
	smoke_mat.initial_velocity_min = 0.5
	smoke_mat.initial_velocity_max = 1.4
	smoke_mat.gravity = Vector3(0.35, 0.4, 0.15)
	smoke_mat.scale_min = 0.6
	smoke_mat.scale_max = 1.6
	smoke_mat.color = Color(0.16, 0.14, 0.12, 0.45)
	smoke_mat.lifetime_randomness = 0.4

	var smoke_quad := QuadMesh.new()
	smoke_quad.size = Vector2(0.85, 0.85)
	var smoke_draw := StandardMaterial3D.new()
	smoke_draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_draw.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smoke_draw.albedo_color = Color(0.24, 0.22, 0.2, 0.65)
	smoke_draw.albedo_texture = GameFx.smoke_texture()
	smoke_draw.vertex_color_use_as_albedo = true
	smoke_draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_quad.material = smoke_draw

	_smoke = GPUParticles3D.new()
	_smoke.amount = 26
	_smoke.lifetime = 2.4
	_smoke.process_material = smoke_mat
	_smoke.draw_pass_1 = smoke_quad
	_smoke.position = Vector3(0.0, 1.1, -0.1)
	_smoke.emitting = false
	_turret.add_child(_smoke)

	var fire_mat := smoke_mat.duplicate() as ParticleProcessMaterial
	fire_mat.color = Color(1.0, 0.45, 0.1, 0.8)
	fire_mat.initial_velocity_min = 0.6
	fire_mat.initial_velocity_max = 1.8
	fire_mat.scale_min = 0.35
	fire_mat.scale_max = 0.8

	var fire_quad := QuadMesh.new()
	fire_quad.size = Vector2(0.65, 0.65)
	var fire_draw := StandardMaterial3D.new()
	fire_draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fire_draw.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fire_draw.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fire_draw.albedo_color = Color(1.0, 0.55, 0.18, 0.85)
	fire_draw.albedo_texture = GameFx.fireball_texture()
	fire_draw.vertex_color_use_as_albedo = true
	fire_draw.emission_enabled = true
	fire_draw.emission = Color(1.0, 0.35, 0.08)
	fire_draw.emission_energy_multiplier = 3.2
	fire_draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire_quad.material = fire_draw

	_fire = GPUParticles3D.new()
	_fire.amount = 20
	_fire.lifetime = 0.9
	_fire.process_material = fire_mat
	_fire.draw_pass_1 = fire_quad
	_fire.position = Vector3(0.0, 0.9, -0.1)
	_fire.emitting = false
	_turret.add_child(_fire)


func set_camera_active(value: bool) -> void:
	if _camera != null:
		_camera.current = value


func get_camera() -> Camera3D:
	return _camera


func is_near(world_position: Vector3, radius: float = 11.6) -> bool:
	return Vector2(world_position.x, world_position.z).length() < radius


func set_mounted(value: bool, show_gunner: bool = true) -> void:
	mounted = value
	if _gunner != null:
		_gunner.show_model(value and show_gunner)
		_gunner.process_mode = Node.PROCESS_MODE_INHERIT if value else Node.PROCESS_MODE_DISABLED
		if value:
			_gunner.play_loop("GunnerSit", 0.9)
	if not value:
		overheated = false


func add_shake(amount: float) -> void:
	_shake = minf(1.0, _shake + amount)


func aim(dx: float, dy: float) -> void:
	if not mounted or destroyed_flag:
		return
	var speed := 1.0
	if health < 30.0:
		speed = 0.4 + 0.6 * clampf(health / 30.0, 0.0, 1.0)
	_turret.rotation.y -= dx * 0.0024 * speed
	elevation_degrees = clampf(elevation_degrees - dy * rad_to_deg(0.0024) * speed, -4.0, 82.0)
	_elevation.rotation.x = -deg_to_rad(elevation_degrees)
	_aim_time = 0.22


func try_fire() -> bool:
	if not mounted or destroyed_flag or overheated or _fire_cooldown > 0.0:
		return false
	if _muzzle_nodes.is_empty():
		return false

	_fire_cooldown = 0.11
	var low := 0.0
	if health < 30.0:
		low = (30.0 - health) / 30.0
		_fire_cooldown += low * 0.1

	var spread := 0.0011 + low * 0.02
	var focus := _elevation.global_position + _elevation.global_basis.z.normalized() * FOCUS_DISTANCE

	for muzzle in _muzzle_nodes:
		var origin := muzzle.global_position
		var direction := (focus - origin).normalized()
		direction.x += randf_range(-0.5, 0.5) * spread
		direction.y += randf_range(-0.5, 0.5) * spread
		direction.z += randf_range(-0.5, 0.5) * spread
		direction = direction.normalized()
		shot_fired.emit(origin + direction * 0.25, direction)

	heat = minf(MAX_HEAT, heat + 3.4)
	_heat_lock = 0.2
	if heat >= MAX_HEAT:
		overheated = true
		heat_changed.emit(heat, true)

	for idx in _muzzle_flashes.size():
		var flash_root := _muzzle_flashes[idx].get_parent() as Node3D
		if flash_root != null:
			flash_root.visible = true
			flash_root.rotation.z = randf_range(0.0, TAU)
			flash_root.scale = Vector3.ONE * randf_range(0.85, 1.35)
		if _fx != null and idx % 2 == 0 and idx < _muzzle_nodes.size():
			var mp := _muzzle_nodes[idx].global_position
			var fwd := _elevation.global_basis.z.normalized()
			_fx.spawn_muzzle_smoke(mp + fwd * 0.25, fwd * 2.4 + Vector3(randf_range(-0.3, 0.3), 0.75, randf_range(-0.3, 0.3)), 0.45)
	if _muzzle_light != null:
		_muzzle_light.light_energy = 8.5
	_flash_time = 0.048
	_fire_anim_time = 0.35
	_recoil = minf(1.0, _recoil + 0.6)
	_shake = minf(1.0, _shake + 0.095)
	Sfx.play_gunshot(global_position)

	if randf() < 0.5:
		var casing_pos := _turret.global_position + Vector3(randf_range(-0.4, 0.4), 1.0, randf_range(-0.3, 0.3))
		Sfx.play_shell(casing_pos)
	return true


func begin_repair(use_external_hammer: bool = false) -> void:
	if repairing or health >= 99.5:
		return
	repairing = true
	external_hammer = use_external_hammer
	_repair_start_health = health
	_repair_elapsed = 0.0
	repair_changed.emit(true, 0.0)
	Sfx.play_clank(global_position)


func cancel_repair() -> void:
	if not repairing:
		return
	repairing = false
	external_hammer = false
	repair_changed.emit(false, clampf(_repair_elapsed / REPAIR_TIME, 0.0, 1.0))


func apply_damage(amount: float) -> void:
	if repairing or health <= 0.0:
		return
	health = maxf(0.0, health - amount)
	health_changed.emit(health)
	_shake = minf(1.0, _shake + 0.18)
	if health <= 0.0:
		destroyed_flag = true
		overheated = false
		if _smoke != null:
			_smoke.emitting = true
		if _fire != null:
			_fire.emitting = true
		destroyed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not mounted or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		aim(motion.relative.x, motion.relative.y)


func _process(delta: float) -> void:
	_time += delta
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	_aim_time = maxf(0.0, _aim_time - delta)
	_fire_anim_time = maxf(0.0, _fire_anim_time - delta)
	_recoil = move_toward(_recoil, 0.0, delta * 9.0)
	_shake = move_toward(_shake, 0.0, delta * 2.4)
	if _elevation != null:
		_elevation.position.z = _elev_base_z - _recoil * 0.065

	if _muzzle_light != null and _muzzle_light.light_energy > 0.0:
		_muzzle_light.light_energy = maxf(0.0, _muzzle_light.light_energy - delta * 140.0)

	if _flash_time > 0.0:
		_flash_time -= delta
		if _flash_time <= 0.0:
			for flash in _muzzle_flashes:
				var flash_root := flash.get_parent() as Node3D
				if flash_root != null:
					flash_root.visible = false

	var cooling := 22.0 if overheated else 14.0
	_heat_lock = maxf(0.0, _heat_lock - delta)
	if _heat_lock <= 0.0:
		heat = maxf(0.0, heat - cooling * delta)
	if overheated and heat <= 32.0:
		overheated = false
		heat_changed.emit(heat, false)

	_ui_timer -= delta
	if _ui_timer <= 0.0:
		_ui_timer = 0.08
		heat_changed.emit(heat, overheated)

	if repairing:
		_repair_elapsed += delta
		var p := clampf(_repair_elapsed / REPAIR_TIME, 0.0, 1.0)
		health = lerpf(_repair_start_health, MAX_HEALTH, p)
		repair_changed.emit(true, p)
		health_changed.emit(health)
		_shake = minf(1.0, _shake + delta * 0.35)
		if not external_hammer and fmod(_repair_elapsed, 0.85) < delta:
			Sfx.play_clank(global_position + Vector3(0, 1.0, 0))
		if p >= 1.0:
			repairing = false
			external_hammer = false
			health = MAX_HEALTH
			destroyed_flag = false
			repair_changed.emit(false, 1.0)
			health_changed.emit(health)
			if _smoke != null:
				_smoke.emitting = false
			if _fire != null:
				_fire.emitting = false
			Sfx.play_clank(global_position + Vector3(0, 1.0, 0))

	var glow := heat / MAX_HEAT
	var heat_mult := glow * glow * 3.1 + ((0.55 + 0.55 * sin(_time * 10.0)) if overheated else 0.0)
	for mat in _heat_materials:
		mat.emission_energy_multiplier = heat_mult
	if _heat_light != null:
		_heat_light.light_energy = (glow * glow * 3.8 + ((1.4 + 0.7 * sin(_time * 9.0)) if overheated else 0.0)) if glow > 0.2 else 0.0
	if heat > 72.0 and _fx != null:
		_steam_timer -= delta
		if _steam_timer <= 0.0:
			_steam_timer = 0.14
			for muzzle in _muzzle_nodes:
				_fx.spawn_muzzle_smoke(muzzle.global_position, Vector3(randf_range(-0.3, 0.3), 1.3 + randf() * 0.9, randf_range(-0.3, 0.3)), 0.38)

	if _smoke != null:
		_smoke.emitting = destroyed_flag or health < 68.0
	if _fire != null:
		_fire.emitting = destroyed_flag or health < 32.0

	if mounted and _gunner != null:
		if _fire_anim_time > 0.0:
			_gunner.play_loop("GunnerFire", 1.1)
		elif _aim_time > 0.0:
			_gunner.play_loop("GunnerMove", 1.2)
		else:
			_gunner.play_loop("GunnerSit", 0.9)

	if not mounted or destroyed_flag:
		return

	if _camera_rig != null:
		var pitch := 0.14 - deg_to_rad(elevation_degrees) * 0.55
		_camera_rig.rotation.x = lerp_angle(_camera_rig.rotation.x, pitch, 1.0 - exp(-10.0 * delta))
		_camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.12
		_camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.12

	if _gunner != null:
		if _fire_anim_time > 0.0:
			_gunner.play_loop("GunnerFire", 1.25)
		elif _aim_time > 0.0:
			_gunner.play_loop("GunnerMove", 1.35)
		else:
			_gunner.play_loop("GunnerSit", 0.9)


func muzzle_focus_point() -> Vector3:
	if _elevation == null:
		return global_position
	return _elevation.global_position + _elevation.global_basis.z.normalized() * FOCUS_DISTANCE
