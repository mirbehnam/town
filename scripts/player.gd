class_name DesertSoldier
extends CharacterBody3D
## Third-person soldier with camera-relative movement, jumping and a mount/dismount hook.

signal died
signal health_changed(value: float)

const MIN_RADIUS: float = 9.6
const MAX_RADIUS: float = 2000.0

@export var walk_speed: float = 3.4
@export var run_speed: float = 6.4
@export var acceleration: float = 28.0
@export var jump_velocity: float = 9.0
@export var gravity: float = 20.0
@export var mouse_sensitivity: float = 0.0024
@export var camera_distance: float = 3.78
@export var camera_height: float = 1.48
@export var shoulder_offset: float = 0.66

const CLIMB_SPEED: float = 1.35
const SPRINT_CAMERA_EXTRA: float = 0.34
const SPRINT_FOV: float = 60.0
const WALK_FOV: float = 56.0
const CHUTE_SINK_SPEED: float = 5.8
const TERMINAL_VELOCITY: float = 55.0
const CHUTE_OPENING_TIME := 0.45
const CHUTE_OPENING_MIN_ALTITUDE := 12.0
const CHUTE_FULL_OPEN_SPEED := 26.0
const CHUTE_PANEL_COUNT := 9

var health: float = 100.0
var active: bool = false
var mounted: bool = false
var busy: bool = false
var alive: bool = true
var carry_fill: float = 0.0
var carry_speed_scale: float = 1.0

var _rig: SoldierRig
var _pivot: Node3D
var _camera: Camera3D
var _cam_len: float = 4.45
var _cam_world_pos: Vector3 = Vector3.ZERO
var _cam_initialized: bool = false
var _yaw: float = 0.0
var _pitch: float = -0.10
var _jump_buffer: float = 0.0
var _coyote: float = 0.0
var _shake: float = 0.0
var _step_timer: float = 0.0
var _spawn: Transform3D
var climbing: bool = false
var parachute_deployed: bool = false
var _climb_path: Array[Vector3] = []
var _climb_distance: float = 0.0
var _climb_duration: float = 0.0
var _climb_elapsed: float = 0.0
var _climb_end_yaw: float = 0.0
var _chute_root: Node3D
var _canopy: MeshInstance3D
var _pilot_chute: MeshInstance3D
var _skirt: MeshInstance3D
var _chute_lines: Array = []
var _canopy_base_scale: Vector3 = Vector3(1.0, 0.36, 1.0)
var _skeleton: Skeleton3D
var _bone_rest_quats: Dictionary = {}
var _chute_anim_paused: bool = false
var _chute_blend: float = 0.0
var _chute_time: float = 0.0
var _chute_sway_roll: float = 0.0
var _chute_sway_pitch: float = 0.0
var _flare: float = 0.0
var _ground_below: float = 999.0
var _airborne: bool = false
var _fall_peak_vy: float = 0.0
var _chute_open_progress: float = 0.0
var _chute_drag: float = 0.0
var _chute_deploy_height: float = 0.0
var _chute_opening_hoist: float = 0.0
var _chute_sway_velocity := Vector2.ZERO
var _chute_forward_speed: float = 0.0
var _chute_lateral_speed: float = 0.0
var _chute_spin: float = 0.0
var _chute_yaw_offset: float = 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 13
	floor_snap_length = 0.45
	floor_max_angle = deg_to_rad(55.0)

	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.72
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	shape.position = Vector3(0.0, 0.86, 0.0)
	add_child(shape)

	_rig = SoldierRig.new()
	_rig.name = "SoldierRig"
	add_child(_rig)
	_build_parachute()
	_yaw = PI

	_pivot = Node3D.new()
	_pivot.name = "CameraPivot"
	_pivot.position = Vector3(0.0, camera_height, 0.0)
	add_child(_pivot)

	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.top_level = true
	_camera.fov = 56.0
	_camera.near = 0.1
	_camera.far = 3600.0
	_pivot.add_child(_camera)

	_spawn = global_transform
	_cam_len = camera_distance


func set_spawn(xform: Transform3D) -> void:
	_spawn = xform
	global_transform = xform
	_cam_initialized = false


func respawn() -> void:
	cancel_climb()
	reset_chute()
	global_transform = _spawn
	velocity = Vector3.ZERO
	health = 100.0
	alive = true
	health_changed.emit(health)


func _build_parachute() -> void:
	# Root pivots at shoulder height so canopy sway reads as a pendulum.
	_chute_root = Node3D.new()
	_chute_root.name = "Parachute"
	_chute_root.visible = false
	_chute_root.position = Vector3(0.0, 1.35, 0.0)
	add_child(_chute_root)

	var canopy_mat := StandardMaterial3D.new()
	canopy_mat.albedo_texture = _make_canopy_texture()
	canopy_mat.roughness = 0.85
	canopy_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var canopy_mesh := SphereMesh.new()
	canopy_mesh.is_hemisphere = true
	canopy_mesh.radius = 1.9
	canopy_mesh.height = 3.8
	canopy_mesh.radial_segments = 24
	canopy_mesh.rings = 12
	canopy_mesh.material = canopy_mat
	_canopy = MeshInstance3D.new()
	_canopy.name = "Canopy"
	_canopy.mesh = canopy_mesh
	_canopy_base_scale = Vector3(1.0, 0.36, 1.0)
	_canopy.scale = _canopy_base_scale * 0.35
	_canopy.position = Vector3(0.0, 2.15, 0.0)
	_canopy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chute_root.add_child(_canopy)

	# A squat pilot-chute/drogue blob that leads the main canopy out.
	var pilot_mat := StandardMaterial3D.new()
	pilot_mat.albedo_color = Color.html("#d8ecff")
	pilot_mat.roughness = 0.9
	pilot_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pilot_mesh := SphereMesh.new()
	pilot_mesh.radius = 0.28
	pilot_mesh.height = 0.56
	pilot_mesh.radial_segments = 12
	pilot_mesh.rings = 6
	_pilot_chute = MeshInstance3D.new()
	_pilot_chute.name = "PilotChute"
	_pilot_chute.mesh = pilot_mesh
	_pilot_chute.material_override = pilot_mat
	_pilot_chute.position = Vector3(0.0, 2.62, 0.0)
	_pilot_chute.scale = Vector3(1.0, 0.72, 1.0)
	_pilot_chute.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chute_root.add_child(_pilot_chute)

	var skirt_mat := StandardMaterial3D.new()
	skirt_mat.albedo_color = Color.html("#c75b32")
	skirt_mat.roughness = 0.9
	skirt_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var skirt_mesh := TorusMesh.new()
	skirt_mesh.inner_radius = 1.74
	skirt_mesh.outer_radius = 1.92
	skirt_mesh.rings = 28
	skirt_mesh.ring_segments = 8
	skirt_mesh.material = skirt_mat
	_skirt = MeshInstance3D.new()
	_skirt.name = "Skirt"
	_skirt.mesh = skirt_mesh
	_skirt.material_override = skirt_mat
	_skirt.position = Vector3(0.0, 1.93, 0.0)
	_skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chute_root.add_child(_skirt)

	var rope_mat := StandardMaterial3D.new()
	rope_mat.albedo_color = Color(0.22, 0.19, 0.15)
	rope_mat.roughness = 0.95
	_chute_lines.clear()
	for i in 8:
		var ang := TAU * float(i) / 8.0 + PI * 0.125
		var rope := MeshInstance3D.new()
		var rope_mesh := CylinderMesh.new()
		rope_mesh.top_radius = 0.012
		rope_mesh.bottom_radius = 0.012
		rope_mesh.height = 2.0
		rope_mesh.radial_segments = 5
		rope_mesh.material = rope_mat
		rope.mesh = rope_mesh
		var top_point := Vector3(cos(ang) * 1.62, 1.88, sin(ang) * 1.62)
		var side := 1.0 if cos(ang) >= 0.0 else -1.0
		var bottom_point := Vector3(side * 0.27, 0.12, sin(ang) * 0.16)
		rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_chute_lines.append({"mesh": rope, "angle": ang, "side": side})
		_chute_root.add_child(rope)

	var riser_mat := StandardMaterial3D.new()
	riser_mat.albedo_color = Color(0.3, 0.26, 0.2)
	riser_mat.roughness = 0.95
	for side_x in [-0.27, 0.27]:
		var riser := MeshInstance3D.new()
		var riser_mesh := BoxMesh.new()
		riser_mesh.size = Vector3(0.055, 0.72, 0.02)
		riser_mesh.material = riser_mat
		riser.mesh = riser_mesh
		riser.position = Vector3(side_x, 0.58, 0.0)
		riser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_chute_root.add_child(riser)
	_update_chute_lines(0.0, 1.0)


func _make_canopy_texture() -> ImageTexture:
	# Alternating orange/cream gore panels with a darker skirt band.
	var img := Image.create_empty(256, 128, false, Image.FORMAT_RGB8)
	var orange := Color.html("#e06a35")
	var cream := Color.html("#f2e3c2")
	var panels := CHUTE_PANEL_COUNT
	for x in 256:
		var panel := int(float(x) / 256.0 * float(panels)) % 2
		var base := orange if panel == 0 else cream
		for y in 128:
			var v := float(y) / 128.0
			var col := base
			if v > 0.82:
				col = base.darkened(0.22)
			elif v < 0.12:
				col = base.lightened(0.08)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _update_chute_lines(open_progress: float, breathe: float) -> void:
	if _chute_root == null or _canopy == null:
		return
	var t := clampf(open_progress, 0.0, 1.0)
	var canopy_scale := _canopy.scale
	var canopy_center: Vector3 = _canopy.position
	for entry in _chute_lines:
		var rope := entry["mesh"] as MeshInstance3D
		if rope == null:
			continue
		var ang := float(entry["angle"])
		var side := float(entry["side"])
		var top_local := Vector3(cos(ang) * 1.62, 1.88, sin(ang) * 1.62)
		var top_point := canopy_center + Vector3(top_local.x * canopy_scale.x, top_local.y * canopy_scale.y * 0.72, top_local.z * canopy_scale.z)
		top_point.y = lerpf(2.42, canopy_center.y - 0.07, t)
		var bottom_point := Vector3(side * 0.27, 0.12, sin(ang) * 0.16)
		rope.scale = Vector3(1.0, 1.0, 1.0)
		rope.position = (top_point + bottom_point) * 0.5
		var dir := (bottom_point - top_point).normalized()
		if dir.length_squared() > 0.001:
			rope.transform.basis = Basis.looking_at(dir, Vector3(cos(ang), 0.0, sin(ang))) * Basis(Vector3.RIGHT, PI * 0.5)
		rope.scale = Vector3(1.0, top_point.distance_to(bottom_point) / 2.0, 1.0)


func deploy_parachute() -> bool:
	if parachute_deployed or mounted or not alive:
		return false
	if is_on_floor() and not _airborne:
		return false
	# The chute begins limp: a pilot chute pulls it out over CHUTE_OPENING_TIME,
	# so a late deploy at speed visibly decelerates instead of snapping to a
	# perfect canopy. It stays usable even when opened very low.
	parachute_deployed = true
	_chute_open_progress = 0.0
	_chute_drag = 0.0
	_chute_deploy_height = global_position.y
	_chute_opening_hoist = 0.0
	_chute_sway_velocity = Vector2.ZERO
	_chute_forward_speed = 0.0
	_chute_lateral_speed = 0.0
	_chute_spin = randf_range(-0.22, 0.22)
	_chute_yaw_offset = 0.0
	if _chute_root != null:
		_chute_root.visible = true
		_chute_root.rotation = Vector3.ZERO
	if _canopy != null:
		_canopy.scale = _canopy_base_scale * 0.35
	if _pilot_chute != null:
		_pilot_chute.visible = true
		_pilot_chute.scale = Vector3(1.0, 0.72, 1.0)
	if _skirt != null:
		_skirt.visible = false
	_update_chute_lines(0.0, 1.0)
	return true


func reset_chute() -> void:
	parachute_deployed = false
	_airborne = false
	_fall_peak_vy = 0.0
	_chute_blend = 0.0
	_chute_open_progress = 0.0
	_chute_drag = 0.0
	_chute_deploy_height = 0.0
	_chute_opening_hoist = 0.0
	_chute_sway_velocity = Vector2.ZERO
	_chute_forward_speed = 0.0
	_chute_lateral_speed = 0.0
	_chute_spin = 0.0
	_chute_yaw_offset = 0.0
	_chute_sway_roll = 0.0
	_chute_sway_pitch = 0.0
	_flare = 0.0
	if _rig != null:
		_rig.rotation.x = 0.0
		_rig.rotation.z = 0.0
		if _chute_anim_paused and _rig._player != null:
			_rig._player.play(_rig._current)
			_chute_anim_paused = false
	if _chute_root != null:
		_chute_root.visible = false
		_chute_root.rotation = Vector3.ZERO


func fall_damage_for(impact_speed: float) -> float:
	var speed := absf(impact_speed)
	if parachute_deployed or speed <= 11.0:
		return 0.0
	if speed <= 22.0:
		return 15.0
	if speed <= 34.0:
		return 45.0
	return 100.0


func set_active(value: bool) -> void:
	active = value


func set_busy(value: bool) -> void:
	busy = value
	if value:
		velocity.x = 0.0
		velocity.z = 0.0


func start_climb(path: Array) -> bool:
	if mounted or busy or not alive or path.size() < 2:
		return false
	_climb_path.clear()
	for point in path:
		_climb_path.append(point as Vector3)
	_climb_distance = 0.0
	for i in range(1, _climb_path.size()):
		_climb_distance += _climb_path[i - 1].distance_to(_climb_path[i])
	if _climb_distance < 0.05:
		return false
	climbing = true
	busy = true
	velocity = Vector3.ZERO
	_climb_elapsed = 0.0
	_climb_duration = maxf(0.6, _climb_distance / CLIMB_SPEED)
	collision_layer = 0
	collision_mask = 0
	var face_dir := Vector3.ZERO
	for i in range(1, _climb_path.size()):
		face_dir = _climb_path[i] - _climb_path[i - 1]
		face_dir.y = 0.0
		if face_dir.length_squared() > 0.001:
			break
	if face_dir.length_squared() > 0.001:
		_climb_end_yaw = atan2(face_dir.x, face_dir.z)
		if _rig != null:
			_rig.rotation.y = _climb_end_yaw
			_rig.play_loop("Walk", 0.45)
	return true


func cancel_climb() -> void:
	if not climbing:
		return
	climbing = false
	busy = false
	collision_layer = 2
	collision_mask = 13
	velocity = Vector3.ZERO
	if _rig != null:
		_rig.set_locomotion(0.0)


func _update_climb(delta: float) -> void:
	_climb_elapsed += delta
	var t := clampf(_climb_elapsed / _climb_duration, 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t)
	var remaining := eased * _climb_distance
	var point := _climb_path[_climb_path.size() - 1]
	for i in range(1, _climb_path.size()):
		var a := _climb_path[i - 1]
		var b := _climb_path[i]
		var seg := a.distance_to(b)
		if remaining <= seg or i == _climb_path.size() - 1:
			var local := clampf(remaining / maxf(seg, 0.001), 0.0, 1.0)
			point = a.lerp(b, local)
			break
		remaining -= seg
	global_position = point
	velocity = Vector3.ZERO
	if t >= 1.0:
		climbing = false
		busy = false
		collision_layer = 2
		collision_mask = 13
		if _rig != null:
			_rig.rotation.y = _climb_end_yaw
			_rig.set_locomotion(0.0)


func face_toward(target: Vector3) -> void:
	if _rig == null:
		return
	var dx := target.x - global_position.x
	var dz := target.z - global_position.z
	if dx * dx + dz * dz > 0.0001:
		_rig.rotation.y = atan2(dx, dz)


func get_forward_direction() -> Vector3:
	return Vector3(-sin(_yaw), 0.0, -cos(_yaw))


func set_mounted(value: bool) -> void:
	if value:
		cancel_climb()
		reset_chute()
	mounted = value
	_rig.show_model(not value)
	collision_layer = 0 if value else 2
	if value:
		velocity = Vector3.ZERO


func get_camera() -> Camera3D:
	return _camera


func get_rig() -> SoldierRig:
	return _rig


func set_carry_load(wood: int, iron: int, stone: int, wood_max: int, iron_max: int, stone_max: int) -> void:
	var wood_fill := clampf(float(wood) / float(maxi(wood_max, 1)), 0.0, 1.0)
	var iron_fill := clampf(float(iron) / float(maxi(iron_max, 1)), 0.0, 1.0)
	var stone_fill := clampf(float(stone) / float(maxi(stone_max, 1)), 0.0, 1.0)
	var fill := maxf(wood_fill, maxf(iron_fill, stone_fill))
	if absf(fill - carry_fill) < 0.0001:
		return
	carry_fill = fill
	# Empty hands move normally; any load costs 10% and a full load costs 30%.
	carry_speed_scale = 1.0 if fill <= 0.0001 else 1.0 - (0.10 + 0.20 * fill)
	if _rig != null:
		_rig.set_backpack_load(fill)


func set_camera_current(value: bool) -> void:
	_camera.current = value


func add_shake(amount: float) -> void:
	_shake = minf(1.0, _shake + amount)


func take_damage(amount: float) -> void:
	if not alive or not active:
		return
	health = maxf(0.0, health - amount)
	health_changed.emit(health)
	add_shake(0.12)
	if health <= 0.0:
		alive = false
		active = false
		Sfx.play_player_death(global_position)
		died.emit()


func _unhandled_input(event: InputEvent) -> void:
	if mounted or climbing or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		_yaw -= motion.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, -1.05, 0.55)


func _process(delta: float) -> void:
	if mounted:
		_cam_initialized = false
		return
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	var sprinting := active and not busy and flat_speed > 3.8
	var wanted_dist := camera_distance + (SPRINT_CAMERA_EXTRA if sprinting else 0.0)
	var wanted_fov := SPRINT_FOV if sprinting else WALK_FOV
	_camera.fov = lerpf(_camera.fov, wanted_fov, 1.0 - exp(-7.0 * delta))

	# Physics interpolation keeps the camera from stepping with the 60 Hz body.
	var origin: Vector3 = _pivot.get_global_transform_interpolated().origin
	var cam_basis := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	var back_dir := cam_basis.z
	var right_dir := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var target_len := wanted_dist
	var desired := origin + back_dir * wanted_dist + right_dir * shoulder_offset

	var query := PhysicsRayQueryParameters3D.create(origin, desired, 9, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		target_len = clampf(origin.distance_to(hit_pos) - 0.35, 1.1, wanted_dist)

	if target_len < _cam_len:
		_cam_len = target_len
	else:
		_cam_len = lerpf(_cam_len, target_len, 1.0 - exp(-7.0 * delta))

	var final_cam := origin + back_dir * _cam_len + right_dir * (shoulder_offset * clampf(_cam_len / wanted_dist, 0.45, 1.0))
	if not _cam_initialized:
		_cam_world_pos = final_cam
		_cam_initialized = true
	else:
		_cam_world_pos = _cam_world_pos.lerp(final_cam, 1.0 - exp(-14.0 * delta))

	var look_target := origin + right_dir * (shoulder_offset * 0.55) - Vector3(sin(_yaw), 0.0, cos(_yaw)) * 1.4
	_camera.global_position = _cam_world_pos
	if _cam_world_pos.distance_to(look_target) > 0.1:
		_camera.look_at(look_target, Vector3.UP)

	_shake = move_toward(_shake, 0.0, delta * 1.6)
	_camera.h_offset = randf_range(-1.0, 1.0) * _shake * 0.16
	_camera.v_offset = randf_range(-1.0, 1.0) * _shake * 0.16
	if _rig != null and not busy and not climbing and not parachute_deployed:
		_rig.set_locomotion(flat_speed)


func _physics_process(delta: float) -> void:
	if mounted:
		return
	if climbing:
		_update_climb(delta)
		return

	if is_on_floor():
		_coyote = 0.12
		velocity.y = -0.5
	else:
		_coyote = maxf(_coyote - delta, 0.0)
		if parachute_deployed:
			_update_ground_probe()
			_update_chute_opening(delta)
			# Drag grows as the canopy inflates: the first moment is a sharp
			# opening shock, then the descent settles to the steady sink.
			var drag_force := _chute_drag * 42.0 * delta
			var sink_target := lerpf(CHUTE_SINK_SPEED, 3.3, _flare)
			velocity.y = move_toward(velocity.y, -sink_target, 20.0 * delta + drag_force)
		else:
			velocity.y = maxf(velocity.y - gravity * delta, -TERMINAL_VELOCITY)
	if velocity.y < _fall_peak_vy and not is_on_floor():
		_fall_peak_vy = velocity.y
	if active and not busy and not is_on_floor() and velocity.y < -2.0 and Input.is_action_just_pressed("jump"):
		deploy_parachute()

	_jump_buffer = maxf(_jump_buffer - delta, 0.0)
	if active and Input.is_action_just_pressed("jump"):
		_jump_buffer = 0.12
	if _jump_buffer > 0.0 and _coyote > 0.0:
		_jump_buffer = 0.0
		_coyote = 0.0
		velocity.y = jump_velocity

	var input_vector := Vector2.ZERO
	if active and not busy:
		input_vector = Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	var yaw_basis := Basis(Vector3.UP, _yaw)
	var direction := yaw_basis * Vector3(input_vector.x, 0.0, input_vector.y)
	if direction.length() > 1.0:
		direction = direction.normalized()

	var sprinting := Input.is_action_pressed("sprint")
	var target_speed := (run_speed if sprinting else walk_speed) * carry_speed_scale
	var control := acceleration if is_on_floor() else acceleration * 0.45
	if parachute_deployed:
		target_speed = 7.0 * _chute_open_progress
		control = lerpf(4.0, 12.0, _chute_open_progress)
		if _chute_open_progress < 1.0:
			# A barely-open canopy still catches the wind, so the soldier
			# drifts with the opening shock instead of steering in mid-air.
			target_speed = 2.0
			control = 3.0
	velocity.x = move_toward(velocity.x, direction.x * target_speed, control * delta)
	velocity.z = move_toward(velocity.z, direction.z * target_speed, control * delta)

	move_and_slide()
	var grounded_now := is_on_floor()
	if grounded_now and _airborne:
		_on_land()
	_airborne = not grounded_now
	if parachute_deployed and not grounded_now:
		_update_chute_motion(delta, input_vector)
	_clamp_radius()

	var flat_spd := Vector2(velocity.x, velocity.z).length()
	if active and not busy and is_on_floor() and flat_spd > 0.8:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = 0.31 if sprinting else 0.48
			Sfx.play_footstep(sprinting)
	else:
		_step_timer = 0.1

	if not busy and direction.length_squared() > 0.02 and _rig != null:
		var target_yaw := atan2(direction.x, direction.z)
		_rig.rotation.y = lerp_angle(_rig.rotation.y, target_yaw, 1.0 - exp(-12.0 * delta))

	if global_position.y < -30.0:
		global_position = _spawn.origin


func _on_land() -> void:
	var impact_speed := absf(_fall_peak_vy)
	var damage := fall_damage_for(impact_speed)
	reset_chute()
	if damage > 0.0 and alive:
		add_shake(clampf(damage / 60.0, 0.15, 0.6))
		take_damage(damage)


func _update_ground_probe() -> void:
	_ground_below = 999.0
	_flare = 0.0
	var origin := global_position + Vector3(0.0, 1.0, 0.0)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + Vector3(0.0, -13.0, 0.0), 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_ground_below = global_position.y - float((hit["position"] as Vector3).y)
		_flare = clampf((6.0 - _ground_below) / 6.0, 0.0, 1.0)


func _update_chute_opening(delta: float) -> void:
	var previous := _chute_open_progress
	_chute_open_progress = clampf(_chute_open_progress + delta / maxf(CHUTE_OPENING_TIME, 0.01), 0.0, 1.0)
	# Opening shock: drag peaks while the panels snap open, then settles.
	var shock := clampf(1.0 - absf(_chute_open_progress - 0.55) / 0.45, 0.0, 1.0)
	_chute_drag = lerpf(_chute_drag, shock, 1.0 - exp(-10.0 * delta)) if _chute_open_progress < 1.0 else 0.0
	_chute_opening_hoist = move_toward(_chute_opening_hoist, 0.85, delta * 2.2)
	if previous < 1.0 and _chute_open_progress >= 1.0:
		_chute_opening_hoist = 1.0
	if _canopy != null:
		var inflate := 0.35 + 0.65 * _chute_open_progress
		var overshoot := 1.0 + 0.12 * sin(_chute_open_progress * PI) * (1.0 - _chute_open_progress)
		var climb := _chute_open_progress * _chute_open_progress * (3.0 - 2.0 * _chute_open_progress)
		_canopy.scale = _canopy_base_scale * Vector3(inflate * overshoot, lerpf(0.55, 1.0, climb) * inflate, inflate * overshoot)
		_canopy.position = Vector3(0.0, lerpf(2.15, 1.95, climb), 0.0)
	if _skirt != null:
		_skirt.visible = _chute_open_progress > 0.35
		_skirt.scale = Vector3.ONE * _chute_open_progress
	if _pilot_chute != null:
		_pilot_chute.visible = _chute_open_progress < 0.92
		var pilot_t := clampf(_chute_open_progress, 0.0, 1.0)
		_pilot_chute.position = Vector3(0.0, lerpf(2.62, 3.05, pilot_t), 0.0)
		_pilot_chute.scale = Vector3.ONE * lerpf(1.0, 0.55, pilot_t) * Vector3(1.0, 0.72, 1.0)
	_update_chute_lines(_chute_open_progress, 1.0)


func _update_chute_motion(delta: float, input_vector: Vector2) -> void:
	_chute_time += delta
	var strafe := input_vector.x
	var fwd_in := -input_vector.y
	# Pendulum sway with real inertia: steering feeds a spring, and a short
	# gentle spin sells the canopy turning under the soldier.
	var target_roll := clampf(-strafe * 0.38 + sin(_chute_time * 1.35) * 0.05, -0.55, 0.55)
	var target_pitch := clampf(fwd_in * 0.16 + sin(_chute_time * 1.05 + 1.2) * 0.045 + _flare * 0.38, -0.5, 0.7)
	var sway_accel := Vector2(target_pitch - _chute_sway_pitch, target_roll - _chute_sway_roll) * 18.0
	_chute_sway_velocity += sway_accel * delta
	_chute_sway_velocity *= exp(-3.2 * delta)
	_chute_sway_pitch += _chute_sway_velocity.x * delta
	_chute_sway_roll += _chute_sway_velocity.y * delta
	_chute_sway_pitch = clampf(_chute_sway_pitch, -0.62, 0.78)
	_chute_sway_roll = clampf(_chute_sway_roll, -0.62, 0.62)
	_chute_yaw_offset += _chute_spin * (1.0 - _chute_open_progress * 0.7) * delta
	_chute_spin = move_toward(_chute_spin, 0.0, 0.18 * delta)
	if _chute_root != null:
		_chute_root.rotation = Vector3(_chute_sway_pitch, _chute_yaw_offset, _chute_sway_roll)
	if _rig != null:
		_rig.rotation.z = -_chute_sway_roll * 0.5
		_rig.rotation.x = -_chute_sway_pitch * 0.45
	# Opening overshoot + gentle breathing while fully inflated.
	if _canopy != null and _chute_open_progress >= 1.0:
		var breathe := 1.0 + 0.02 * sin(_chute_time * 2.3) + _flare * 0.06
		_canopy.scale = _canopy_base_scale * breathe
		_canopy.position = Vector3(0.0, 1.95, 0.0)
	_update_chute_lines(_chute_open_progress, 1.0)
	_apply_parachute_pose(delta)


func _apply_parachute_pose(delta: float) -> void:
	_chute_blend = move_toward(_chute_blend, 1.0 if parachute_deployed else 0.0, delta * 2.8)
	if _chute_blend <= 0.001:
		if _chute_anim_paused and _rig != null and _rig._player != null:
			_rig._player.play(_rig._current)
			_chute_anim_paused = false
		return
	if _rig == null or _rig._player == null:
		return
	if _skeleton == null:
		_skeleton = _rig._find_skeleton(_rig._model)
	if _skeleton == null:
		return
	if _rig._player.is_playing():
		_rig._player.pause()
		_chute_anim_paused = true
	var leg_swing := sin(_chute_time * 1.7) * 0.07
	var leg_extend := 1.0 - _flare * 0.55
	var arm_lower := 1.0 - _flare * 0.3
	var specs := {
		"mixamorig_LeftArm": Vector3(0.0, 0.0, 2.5 * arm_lower),
		"mixamorig_RightArm": Vector3(0.0, 0.0, -2.5 * arm_lower),
		"mixamorig_LeftForeArm": Vector3(0.0, 0.0, 0.85),
		"mixamorig_RightForeArm": Vector3(0.0, 0.0, -0.85),
		"mixamorig_LeftShoulder": Vector3(0.0, 0.0, 0.22),
		"mixamorig_RightShoulder": Vector3(0.0, 0.0, -0.22),
		"mixamorig_Spine2": Vector3(0.1, 0.0, _chute_sway_roll * 0.4),
		"mixamorig_Neck": Vector3(0.25, 0.0, 0.0),
		"mixamorig_LeftUpLeg": Vector3(-0.34 * leg_extend + leg_swing, 0.0, 0.07),
		"mixamorig_RightUpLeg": Vector3(-0.27 * leg_extend - leg_swing, 0.0, -0.07),
		"mixamorig_LeftLeg": Vector3(0.48 * leg_extend, 0.0, 0.0),
		"mixamorig_RightLeg": Vector3(0.42 * leg_extend, 0.0, 0.0),
		"mixamorig_LeftFoot": Vector3(-0.2, 0.0, 0.0),
		"mixamorig_RightFoot": Vector3(-0.2, 0.0, 0.0),
	}
	for bone_name in specs:
		var idx := _skeleton.find_bone(bone_name)
		if idx < 0:
			continue
		if not _bone_rest_quats.has(idx):
			_bone_rest_quats[idx] = _skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
		var rest_quat: Quaternion = _bone_rest_quats[idx]
		var offset := Quaternion(Basis.from_euler((specs[bone_name] as Vector3) * _chute_blend))
		_skeleton.set_bone_pose_rotation(idx, rest_quat * offset)


func _clamp_radius() -> void:
	var flat := Vector2(global_position.x, global_position.z)
	var r := flat.length()
	if r < 0.001:
		return
	if not busy and r < MIN_RADIUS:
		var scale_factor := MIN_RADIUS / r
		global_position.x = flat.x * scale_factor
		global_position.z = flat.y * scale_factor
	elif r > MAX_RADIUS:
		var scale_factor := MAX_RADIUS / r
		global_position.x = flat.x * scale_factor
		global_position.z = flat.y * scale_factor
