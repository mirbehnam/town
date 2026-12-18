class_name PlayerTank
extends Node3D
## Player-crewed Karrar main battle tank. Parked near camp; the soldier mounts
## with F, drives with WASD, aims the turret with the mouse and fires the
## 125 mm cannon with left click (or Space). Enemy planes can strafe it; it
## smokes when damaged, is immobilised at zero health and is repaired on foot
## with R. Model: local Sculta "Karrar MBT" GLB (see models/tank/README_source.md).

signal health_changed(value: float)
signal destroyed
signal shot_fired(origin: Vector3, direction: Vector3)
signal repair_progressed(progress: float)
signal repair_finished(success: bool)

const MODEL_PATH := "res://models/tank/karrar_tank.glb"
const MODEL_YAW_OFFSET := PI * 0.5 # model nose +X -> Godot forward -Z
const MODEL_GROUND_LIFT := 0.04 # tracks lowest vertex is -0.037 in model space
const TURRET_PIVOT := Vector3(-0.10, 1.50, 0.0) # turret ring, model space
const GUN_PIVOT := Vector3(1.20, 1.86, 0.0) # trunnion at the mantlet, model space
const MUZZLE_MODEL := Vector3(6.50, 1.86, 0.0) # muzzle bore tip, model space
const HULL_HALF_LENGTH := 2.7
const HULL_HALF_WIDTH := 1.5
const WHEEL_RADIUS := 0.385
const PAD_CENTER := Vector3(-48.0, 0.0, 24.0)
const PAD_SEARCH_RADIUS := 36.0
const MIN_PAD_CAMP_DISTANCE := 44.0 # keep clear of the base ring (max 40 m)
const MOUNT_RADIUS := 9.5
const WORLD_LIMIT := 2000.0
const MAX_SPEED := 11.0
const REVERSE_SPEED := 5.0
const ACCELERATION := 3.8
const BRAKING := 10.0
const TURN_RATE := 0.62
const TURRET_TURN_RATE := 3.8
const GUN_ELEV_RATE := 1.8
const GUN_ELEV_MIN := -0.14
const GUN_ELEV_MAX := 0.34
const TURRET_LIMIT := 2.45
const FIRE_COOLDOWN := 3.0
const RECOIL_DURATION := 0.65
const RECOIL_DISTANCE := 0.62
const SHELL_SPEED := 140.0
const SHELL_GRAVITY := 4.0
const SHELL_LIFETIME := 6.0
const MAX_HEALTH := 500.0
const REPAIR_TIME := 18.0
const HIT_RADIUS := 3.4
const CAMERA_DISTANCE := 12.2
const CAMERA_HEIGHT := 2.0
const CAMERA_PITCH := -0.13
const CAMERA_FOV := 60.0
const CAMERA_BOOST_FOV := 63.0
const MOUSE_SENSITIVITY := 0.0026
# AAA chase-camera recipe: the camera follows a heavily filtered tank anchor
# (horizontal responsive, vertical slow so terrain bumps do not move the eye),
# lags slightly behind the turret, and slerps toward a smoothed, terrain-stabilised
# focus. No camera recoil.
const CAMERA_HEADING_RATE := 8.5
const CAMERA_FOCUS_RATE := 12.0
const CAMERA_ROT_RATE := 14.0
const CAMERA_POS_RATE := 8.5
const CAMERA_FOLLOW_XZ_RATE := 9.0
const CAMERA_FOLLOW_UP_RATE := 2.0
const CAMERA_FOLLOW_DOWN_RATE := 4.5
const CAMERA_TURRET_FOLLOW := 0.92
const CAMERA_FOCUS_LEAD := 20.0
const CAMERA_MIN_CLEARANCE := 1.7

# Part classification on the flat GLB hierarchy (all meshes are direct children
# of the imported model root). Turret parts rotate around the ring; gun parts
# additionally elevate and recoil around the trunnion.
const GUN_PREFIXES := ["gun_", "mantlet"]
const TURRET_PREFIXES := [
	"turret_", "rws_", "cmd_", "gnr_", "smoke_", "dazzler", "bustle_", "tarp_",
	"sg_", "ant_", "roof_era_", "tpatch_",
]
const TURRET_EXACT := ["antennas", "sp", "sp_base", "sp_glass", "sp_head", "sp_sideglass", "sp_top"]
const WHEEL_PREFIXES := [
	"roadwheel_tires_", "roadwheel_rims_", "roadwheel_hubs_",
	"drive_sprockets_", "idlers_", "return_rollers_",
]

var piloted: bool = false
var landed: bool = true
var crashed: bool = false
var repairing: bool = false
var sync_driven: bool = false # remote pilot owns transform/turret (co-op)
var health: float = MAX_HEALTH
var pad_position: Vector3 = Vector3.ZERO

# Test/manual overrides added to the real drive axes in _read_drive_input().
var test_drive: float = 0.0
var test_steer: float = 0.0

var _world
var _fx
var _body: Node3D
var _model: Node3D
var _turret_parts: Array[Dictionary] = []
var _wheel_parts: Array[Dictionary] = []
var _muzzle_marker: Node3D
var _collision_shape: CollisionShape3D
var _collider_body: StaticBody3D
var _camera: Camera3D
var _cam_anchor: Vector3 = Vector3.ZERO
var _cam_follow: Vector3 = Vector3.ZERO # terrain-filtered tank anchor
var _cam_focus: Vector3 = Vector3.ZERO
var _cam_heading: float = 0.0
var _cam_obstruct_len: float = 0.0
var _cam_snap: bool = true
var _gun_world_basis: Basis = Basis.IDENTITY
var _smoke: GPUParticles3D
var _fire: GPUParticles3D
var _exhaust: GPUParticles3D
var _track_dust_left: GPUParticles3D
var _track_dust_right: GPUParticles3D
var _particles_support_amount_ratio: bool = false
var _muzzle_light: OmniLight3D
var _fire_smoke: GPUParticles3D
var _recoil_pitch: float = 0.0
var _engine_sound: AudioStreamPlayer3D
var _track_sound: AudioStreamPlayer3D
var _engine_volume_db: float = -60.0
var _engine_pitch: float = 0.72
var _track_volume_db: float = -60.0
var _track_sound_level: float = 0.0
var _track_dust_level: float = 0.0
var _yaw: float = 0.0
var _speed: float = 0.0
var _track_phase: float = 0.0
var _turret_yaw: float = 0.0
var _turret_yaw_target: float = 0.0
var _gun_elev: float = 0.0
var _gun_elev_target: float = 0.0
var _fire_cooldown: float = 0.0
var _recoil: float = 0.0
var _engine_level: float = 0.0
var _gear_cooldown: float = 0.0
var _was_moving: bool = false
var _dust_timer: float = 0.0
var _crush_timer: float = 0.0
var _steer_current: float = 0.0
var _impact_bump: float = 0.0
var _repair_elapsed: float = 0.0
var _repair_start_health: float = MAX_HEALTH


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_model()
	_build_collision()
	_build_camera()
	_build_damage_fx()
	_build_track_particles()
	_build_muzzle_light()
	_engine_sound = Sfx.make_tank_engine_player(self)
	_engine_sound.position = Vector3(0.0, 1.6, 2.2)
	_track_sound = Sfx.make_tank_tracks_player(self)
	_track_sound.position = Vector3(0.0, 0.5, 0.0)


func setup(world_ref, fx_ref = null) -> void:
	_world = world_ref
	_fx = fx_ref
	health = MAX_HEALTH
	crashed = false
	repairing = false
	piloted = false
	_speed = 0.0
	_turret_yaw = 0.0
	_turret_yaw_target = 0.0
	_gun_elev = 0.0
	_gun_elev_target = 0.0
	_recoil = 0.0
	_recoil_pitch = 0.0
	_fire_cooldown = 0.0
	_impact_bump = 0.0
	_steer_current = 0.0
	_track_dust_level = 0.0
	_track_sound_level = 0.0
	if _muzzle_light != null:
		_muzzle_light.light_energy = 0.0
	if _collision_shape != null:
		_collision_shape.disabled = false
	pad_position = _find_pad_position()
	_yaw = _default_pad_yaw()
	global_position = pad_position
	rotation.y = _yaw
	settle_to_ground()
	_update_turret_visuals()
	_update_wheel_visuals()


func _build_model() -> void:
	var packed := load(MODEL_PATH) as PackedScene
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	_model = packed.instantiate() as Node3D
	_model.name = "Model"
	_model.rotation.y = MODEL_YAW_OFFSET
	_model.position.y = MODEL_GROUND_LIFT
	_body.add_child(_model)
	# The source GLB carries a baked StaticBody3D/CollisionShape3D pair; the
	# tank owns its own layer-8 collider, so drop the baked one.
	for child in _model.get_children().duplicate():
		if child is CollisionObject3D or child is CollisionShape3D:
			_model.remove_child(child)
			child.queue_free()
	for child in _model.get_children():
		if not (child is MeshInstance3D):
			continue
		var mi := child as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var part_name := String(mi.name)
		if _has_any_prefix(part_name, GUN_PREFIXES):
			_turret_parts.append({"node": mi, "orig": mi.transform, "group": 1})
		elif _is_turret_part(part_name):
			_turret_parts.append({"node": mi, "orig": mi.transform, "group": 0})
		elif _has_any_prefix(part_name, WHEEL_PREFIXES):
			_wheel_parts.append({"node": mi, "orig": mi.transform})
	_muzzle_marker = Node3D.new()
	_muzzle_marker.name = "MuzzlePoint"
	_model.add_child(_muzzle_marker)


func _is_turret_part(part_name: String) -> bool:
	if _has_any_prefix(part_name, TURRET_PREFIXES):
		return true
	return TURRET_EXACT.has(part_name)


func _has_any_prefix(part_name: String, prefixes: Array) -> bool:
	for prefix in prefixes:
		if part_name.begins_with(String(prefix)):
			return true
	return false


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.collision_layer = 8 # walls bit: soldier, NPCs and bullets can bump it
	body.collision_mask = 0
	add_child(body)
	_collider_body = body
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.6, 2.6, 7.2)
	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "Hull"
	_collision_shape.shape = shape
	_collision_shape.position = Vector3(0.0, 1.3, 0.0)
	body.add_child(_collision_shape)


func _build_camera() -> void:
	_camera = Camera3D.new()
	_camera.name = "TankCamera"
	_camera.top_level = true
	_camera.fov = CAMERA_FOV
	_camera.near = 0.1
	_camera.far = 3600.0
	_camera.current = false
	add_child(_camera)


func _build_muzzle_light() -> void:
	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleLight"
	_muzzle_light.light_color = Color(1.0, 0.68, 0.32)
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 18.0
	_muzzle_light.shadow_enabled = false
	add_child(_muzzle_light)


func _build_damage_fx() -> void:
	var smoke_mat := ParticleProcessMaterial.new()
	smoke_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	smoke_mat.emission_sphere_radius = 1.05
	smoke_mat.direction = Vector3.UP
	smoke_mat.spread = 25.0
	smoke_mat.initial_velocity_min = 1.3
	smoke_mat.initial_velocity_max = 3.2
	smoke_mat.gravity = Vector3(0.5, 1.9, 0.3)
	smoke_mat.damping_min = 0.45
	smoke_mat.damping_max = 1.0
	smoke_mat.scale_min = 1.6
	smoke_mat.scale_max = 3.4
	smoke_mat.scale_curve = _make_scale_curve()
	smoke_mat.angle_min = -180.0
	smoke_mat.angle_max = 180.0
	smoke_mat.angular_velocity_min = -28.0
	smoke_mat.angular_velocity_max = 28.0
	smoke_mat.lifetime_randomness = 0.45
	smoke_mat.color_ramp = _make_color_ramp(
		[Color(0.1, 0.09, 0.08, 0.76), Color(0.2, 0.18, 0.16, 0.46), Color(0.38, 0.36, 0.32, 0.0)],
		[0.0, 0.45, 1.0]
	)
	if _has_property(smoke_mat, "turbulence_enabled"):
		smoke_mat.set("turbulence_enabled", true)
		smoke_mat.set("turbulence_noise_strength", 1.6)
		smoke_mat.set("turbulence_noise_scale", 2.4)
		smoke_mat.set("turbulence_noise_speed", Vector3(0.35, 0.5, 0.2))
	_smoke = _make_emitter(
		"DamageSmoke", smoke_mat, _make_particle_quad(2.2, GameFx.smoke_texture(), false),
		40, 2.9, Vector3(0.0, 1.6, 2.25), _body
	)

	var fire_mat := ParticleProcessMaterial.new()
	fire_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	fire_mat.emission_sphere_radius = 0.65
	fire_mat.direction = Vector3.UP
	fire_mat.spread = 26.0
	fire_mat.initial_velocity_min = 0.8
	fire_mat.initial_velocity_max = 2.2
	fire_mat.gravity = Vector3(0.2, 2.2, 0.15)
	fire_mat.scale_min = 0.7
	fire_mat.scale_max = 1.55
	fire_mat.scale_curve = _make_scale_curve()
	fire_mat.angle_min = -180.0
	fire_mat.angle_max = 180.0
	fire_mat.angular_velocity_min = -40.0
	fire_mat.angular_velocity_max = 40.0
	fire_mat.lifetime_randomness = 0.35
	fire_mat.color_ramp = _make_color_ramp(
		[Color(1.0, 0.72, 0.25, 0.95), Color(1.0, 0.36, 0.07, 0.6), Color(0.55, 0.12, 0.02, 0.0)],
		[0.0, 0.55, 1.0]
	)
	_fire = _make_emitter(
		"DamageFire", fire_mat, _make_particle_quad(1.7, GameFx.fireball_texture(), true),
		24, 1.05, Vector3(0.0, 1.68, 2.05), _body
	)


func _build_track_particles() -> void:
	var exhaust_mat := ParticleProcessMaterial.new()
	exhaust_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	exhaust_mat.emission_box_extents = Vector3(0.9, 0.06, 0.2)
	exhaust_mat.direction = Vector3(0.0, 1.0, 0.2)
	exhaust_mat.spread = 20.0
	exhaust_mat.initial_velocity_min = 0.9
	exhaust_mat.initial_velocity_max = 1.9
	exhaust_mat.gravity = Vector3(0.4, 1.05, 0.45)
	exhaust_mat.damping_min = 0.6
	exhaust_mat.damping_max = 1.2
	exhaust_mat.scale_min = 0.45
	exhaust_mat.scale_max = 0.95
	exhaust_mat.scale_curve = _make_scale_curve()
	exhaust_mat.angle_min = -180.0
	exhaust_mat.angle_max = 180.0
	exhaust_mat.angular_velocity_min = -30.0
	exhaust_mat.angular_velocity_max = 30.0
	exhaust_mat.lifetime_randomness = 0.4
	exhaust_mat.color_ramp = _make_color_ramp(
		[Color(0.16, 0.15, 0.14, 0.36), Color(0.3, 0.28, 0.26, 0.2), Color(0.46, 0.44, 0.41, 0.0)],
		[0.0, 0.5, 1.0]
	)
	_exhaust = _make_emitter(
		"EngineExhaust", exhaust_mat, _make_particle_quad(1.2, GameFx.smoke_texture(), false),
		24, 1.5, Vector3(0.0, 1.28, 2.25), _body
	)

	var dust_mat := ParticleProcessMaterial.new()
	dust_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	dust_mat.emission_box_extents = Vector3(0.3, 0.05, 0.45)
	dust_mat.direction = Vector3(0.0, 1.0, 0.2)
	dust_mat.spread = 34.0
	dust_mat.initial_velocity_min = 0.9
	dust_mat.initial_velocity_max = 2.2
	dust_mat.gravity = Vector3(0.1, 0.45, 0.0)
	dust_mat.damping_min = 1.2
	dust_mat.damping_max = 1.9
	dust_mat.scale_min = 0.65
	dust_mat.scale_max = 1.25
	dust_mat.scale_curve = _make_scale_curve()
	dust_mat.angle_min = -180.0
	dust_mat.angle_max = 180.0
	dust_mat.angular_velocity_min = -22.0
	dust_mat.angular_velocity_max = 22.0
	dust_mat.lifetime_randomness = 0.42
	dust_mat.color_ramp = _make_color_ramp(
		[Color(0.62, 0.52, 0.38, 0.34), Color(0.72, 0.63, 0.49, 0.18), Color(0.8, 0.72, 0.58, 0.0)],
		[0.0, 0.3, 1.0]
	)
	var dust_quad := _make_particle_quad(1.15, GameFx.smoke_texture(), false)
	_track_dust_left = _make_emitter("TrackDustL", dust_mat, dust_quad, 26, 1.4, Vector3(-1.25, 0.22, 2.35), _body)
	_track_dust_right = _make_emitter("TrackDustR", dust_mat, dust_quad, 26, 1.4, Vector3(1.25, 0.22, 2.35), _body)
	_particles_support_amount_ratio = _has_property(_track_dust_left, "amount_ratio")

	# One-shot propellant cloud over the turret/hull when the main gun fires.
	var fire_smoke_mat := ParticleProcessMaterial.new()
	fire_smoke_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	fire_smoke_mat.emission_box_extents = Vector3(1.35, 0.45, 1.15)
	fire_smoke_mat.direction = Vector3.UP
	fire_smoke_mat.spread = 46.0
	fire_smoke_mat.initial_velocity_min = 1.2
	fire_smoke_mat.initial_velocity_max = 3.6
	fire_smoke_mat.gravity = Vector3(0.3, 1.0, 0.2)
	fire_smoke_mat.damping_min = 0.8
	fire_smoke_mat.damping_max = 1.6
	fire_smoke_mat.scale_min = 1.1
	fire_smoke_mat.scale_max = 2.3
	fire_smoke_mat.scale_curve = _make_scale_curve()
	fire_smoke_mat.angle_min = -180.0
	fire_smoke_mat.angle_max = 180.0
	fire_smoke_mat.angular_velocity_min = -25.0
	fire_smoke_mat.angular_velocity_max = 25.0
	fire_smoke_mat.lifetime_randomness = 0.35
	fire_smoke_mat.color_ramp = _make_color_ramp(
		[Color(0.32, 0.3, 0.28, 0.62), Color(0.46, 0.44, 0.4, 0.36), Color(0.62, 0.6, 0.56, 0.0)],
		[0.0, 0.45, 1.0]
	)
	_fire_smoke = _make_emitter(
		"FireSmoke", fire_smoke_mat, _make_particle_quad(1.9, GameFx.smoke_texture(), false),
		30, 2.2, Vector3(0.0, 2.1, 0.5), _body
	)
	_fire_smoke.one_shot = true
	_fire_smoke.explosiveness = 0.88
	_fire_smoke.randomness = 0.45


func _make_emitter(p_name: String, mat: ParticleProcessMaterial, quad: QuadMesh, amount_value: int, lifetime_value: float, pos: Vector3, parent: Node3D) -> GPUParticles3D:
	var particle := GPUParticles3D.new()
	particle.name = p_name
	particle.amount = amount_value
	particle.lifetime = lifetime_value
	particle.process_material = mat
	particle.draw_pass_1 = quad
	particle.position = pos
	particle.emitting = false
	particle.local_coords = false
	particle.visibility_aabb = AABB(Vector3(-18.0, -6.0, -18.0), Vector3(36.0, 20.0, 36.0))
	parent.add_child(particle)
	return particle


func _make_particle_quad(size_value: float, texture: Texture2D, additive: bool) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size_value, size_value)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.albedo_texture = texture
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if additive:
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.5, 0.14)
		mat.emission_energy_multiplier = 2.8
	quad.material = mat
	return quad


func _make_scale_curve() -> CurveTexture:
	var curve := Curve.new()
	curve.max_value = 1.0
	curve.add_point(Vector2(0.0, 0.3))
	curve.add_point(Vector2(0.55, 0.78))
	curve.add_point(Vector2(1.0, 1.0))
	var tex := CurveTexture.new()
	tex.curve = curve
	return tex


func _make_color_ramp(colors: Array, offsets: Array) -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array(offsets)
	gradient.colors = PackedColorArray(colors)
	var tex := GradientTexture1D.new()
	tex.gradient = gradient
	tex.width = 64
	return tex


func _has_property(object: Object, property_name: String) -> bool:
	for entry in object.get_property_list():
		if String(entry["name"]) == property_name:
			return true
	return false


func get_camera() -> Camera3D:
	return _camera


func is_near(world_position: Vector3, radius: float = MOUNT_RADIUS) -> bool:
	var flat := Vector2(world_position.x - global_position.x, world_position.z - global_position.z)
	return flat.length() <= radius


func get_forward() -> Vector3:
	var fwd := -global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 0.001:
		return fwd.normalized()
	return Vector3(0.0, 0.0, -1.0)


func get_speed() -> float:
	return _speed


func get_turret_yaw() -> float:
	return _turret_yaw


func get_gun_elevation() -> float:
	return _gun_elev


## World-space barrel direction (includes hull, turret and gun elevation).
func get_aim_direction() -> Vector3:
	var dir := _gun_world_basis * Vector3.RIGHT
	if dir.length_squared() < 0.001:
		return get_forward()
	return dir.normalized()


## Stable camera focus direction: uses hull yaw + turret + gun elevation but
## deliberately ignores hull pitch/roll from terrain so bumps do not rock the
## view up and down. Shooting keeps the real barrel direction below.
func get_aim_direction_stable() -> Vector3:
	var dir := Basis(Vector3.UP, _yaw + _turret_yaw) * Basis(Vector3.RIGHT, _gun_elev) * Vector3(0.0, 0.0, -1.0)
	if dir.length_squared() < 0.001:
		return get_forward()
	return dir.normalized()


func get_muzzle_position() -> Vector3:
	if _muzzle_marker != null and _muzzle_marker.is_inside_tree():
		return _muzzle_marker.global_position
	return global_position + Vector3(0.0, 1.86, 0.0) + get_aim_direction() * 6.0


func get_pilot_position() -> Vector3:
	# Commander hatch on the turret roof, expressed in tank space
	# (model +X -> tank -Z, model +Z -> tank +X).
	if _body != null and _body.is_inside_tree():
		return _body.global_transform * Vector3(0.25, 2.05, 0.35)
	return global_position + Vector3(0.0, 2.1, 0.0)


func get_exit_position() -> Vector3:
	var right := global_basis.x
	right.y = 0.0
	right = right.normalized() if right.length_squared() > 0.001 else Vector3.RIGHT
	var fwd := get_forward()
	var best := global_position + right * 3.9
	var best_y := global_position.y + 0.1
	var best_diff := INF
	for dir in [right, -right, fwd, -fwd]:
		var cand: Vector3 = global_position + dir * 4.1
		cand.x = clampf(cand.x, -WORLD_LIMIT, WORLD_LIMIT)
		cand.z = clampf(cand.z, -WORLD_LIMIT, WORLD_LIMIT)
		var gh: float = _world.height_at(cand.x, cand.z) + 0.15 if _world != null else global_position.y + 0.15
		var diff := absf(gh - global_position.y)
		if diff < best_diff:
			best_diff = diff
			best = Vector3(cand.x, gh, cand.z)
	return Vector3(best.x, best_y, best.z)


## Co-op: called by NetSync when the other peer is driving. The remote pilot
## owns position/heading/turret/health; this copy only plays the visuals.
func set_synced_state(pos: Vector3, yaw_value: float, turret_value: float, elev_value: float, health_value: float, crashed_value: bool) -> void:
	sync_driven = true
	global_position = pos
	_yaw = yaw_value
	rotation.y = yaw_value
	_turret_yaw = clampf(turret_value, -TURRET_LIMIT, TURRET_LIMIT)
	_turret_yaw_target = _turret_yaw
	_gun_elev = clampf(elev_value, GUN_ELEV_MIN, GUN_ELEV_MAX)
	_gun_elev_target = _gun_elev
	crashed = crashed_value
	_speed = 0.0
	_apply_ground_pose(1.0)
	if absf(health - health_value) > 0.01:
		health = clampf(health_value, 0.0, MAX_HEALTH)
		health_changed.emit(health)


func clear_sync() -> void:
	sync_driven = false
	if not piloted:
		_speed = 0.0
		settle_to_ground()


func can_exit() -> bool:
	return piloted and absf(_speed) < 2.2


func set_piloted(value: bool) -> void:
	piloted = value
	if _collision_shape != null:
		_collision_shape.disabled = value
	if value:
		_speed = 0.0
		_turret_yaw = 0.0
		_turret_yaw_target = 0.0
		_gun_elev = 0.0
		_gun_elev_target = 0.0
		_recoil = 0.0
		_recoil_pitch = 0.0
		_fire_cooldown = 0.0
		_was_moving = false
		_cam_heading = _yaw
		_cam_follow = global_position
		_cam_anchor = global_position
		_cam_focus = global_position + Vector3(0.0, 2.0, 0.0) + get_forward() * 12.0
		_cam_snap = true
		cancel_repair()
		settle_to_ground()
		Sfx.play_tank_gear(global_position)
	else:
		_speed = 0.0
		_recoil = 0.0
		_recoil_pitch = 0.0
		if health <= 0.0:
			crashed = true
		settle_to_ground()
	if _camera != null:
		_camera.current = value


func force_park() -> void:
	piloted = false
	_speed = 0.0
	if _collision_shape != null:
		_collision_shape.disabled = false
	settle_to_ground()
	landed = true


func get_save_data() -> Dictionary:
	return {
		"pos": [global_position.x, global_position.y, global_position.z],
		"yaw": _yaw,
		"health": health,
		"turret": _turret_yaw,
		"elev": _gun_elev,
	}


func restore(data: Dictionary) -> void:
	piloted = false
	sync_driven = false
	cancel_repair()
	health = clampf(float(data.get("health", MAX_HEALTH)), 0.0, MAX_HEALTH)
	crashed = health <= 0.0
	_speed = 0.0
	_recoil = 0.0
	_recoil_pitch = 0.0
	if _collision_shape != null:
		_collision_shape.disabled = false
	_turret_yaw = clampf(float(data.get("turret", 0.0)), -TURRET_LIMIT, TURRET_LIMIT)
	_turret_yaw_target = _turret_yaw
	_gun_elev = clampf(float(data.get("elev", 0.0)), GUN_ELEV_MIN, GUN_ELEV_MAX)
	_gun_elev_target = _gun_elev
	var pos: Array = data.get("pos", [])
	if pos.size() >= 3 and _world != null:
		global_position.x = clampf(float(pos[0]), -WORLD_LIMIT, WORLD_LIMIT)
		global_position.z = clampf(float(pos[2]), -WORLD_LIMIT, WORLD_LIMIT)
		_yaw = float(data.get("yaw", _yaw))
		rotation.y = _yaw
		settle_to_ground()
	else:
		pad_position = _find_pad_position()
		_yaw = _default_pad_yaw()
		global_position = pad_position
		rotation.y = _yaw
		settle_to_ground()
	_update_turret_visuals()
	_update_wheel_visuals()
	health_changed.emit(health)


func apply_damage(amount: float) -> float:
	if health <= 0.0 or amount <= 0.0:
		return 0.0
	var dealt := minf(amount, health)
	health -= dealt
	health_changed.emit(health)
	if health <= 0.0:
		crashed = true
		_speed = 0.0
		_update_damage_fx()
		destroyed.emit()
	return dealt


func start_repair() -> bool:
	if piloted or sync_driven or repairing or health >= MAX_HEALTH - 0.5:
		return false
	repairing = true
	_repair_elapsed = 0.0
	_repair_start_health = health
	return true


func cancel_repair() -> void:
	if not repairing:
		return
	repairing = false
	repair_finished.emit(false)


func _tick_repair(delta: float) -> void:
	if not repairing or sync_driven:
		return
	_repair_elapsed += delta
	var progress := clampf(_repair_elapsed / REPAIR_TIME, 0.0, 1.0)
	health = lerpf(_repair_start_health, MAX_HEALTH, progress)
	health_changed.emit(health)
	repair_progressed.emit(progress)
	if progress >= 1.0:
		repairing = false
		crashed = false
		health = MAX_HEALTH
		health_changed.emit(health)
		_update_damage_fx()
		repair_finished.emit(true)


func try_fire() -> bool:
	if not piloted or crashed or health <= 0.0 or _fire_cooldown > 0.0:
		return false
	_fire_cooldown = FIRE_COOLDOWN
	_recoil = 1.0
	_recoil_pitch = 1.0
	var origin := get_muzzle_position()
	var dir := get_aim_direction()
	var fwd := get_forward()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	if _fx != null:
		# Muzzle flash + a rolling cloud of propellant smoke from the bore and
		# over the turret roof.
		_fx.spawn_flash(origin, 2.3, Color.html("#ffd07a"))
		_fx.spawn_flash(origin + Vector3(0.0, 1.0, 0.0), 1.9, Color.html("#ffc36a"))
		_fx.spawn_muzzle_smoke(origin, dir * 13.0, 2.1)
		for i in 6:
			var drift := dir * randf_range(2.0, 7.0) + Vector3(
				randf_range(-0.9, 0.9), randf_range(0.25, 0.85), randf_range(-0.9, 0.9)
			)
			_fx.spawn_muzzle_smoke(origin - dir * randf_range(0.1, 1.1), drift, randf_range(1.2, 2.2))
		for i in 3:
			var smoke_pos := global_position + Vector3(0.0, 2.25, 0.0) + right * randf_range(-0.8, 0.8) + fwd * randf_range(-0.5, 0.5)
			_fx.spawn_trail_puff(
				smoke_pos,
				Vector3(randf_range(-0.4, 0.4), randf_range(0.7, 1.5), randf_range(-0.4, 0.4)),
				randf_range(1.1, 1.7), Color(0.62, 0.6, 0.56), randf_range(1.3, 2.0), 0.34
			)
		# Propellant smoke rolling up around the turret/hull so the shot reads
		# clearly from the chase camera behind the tank.
		for i in 6:
			var side := -1.0 if i % 2 == 0 else 1.0
			var puff_pos := (
				global_position
				+ right * side * randf_range(1.1, 2.2)
				+ fwd * randf_range(0.4, 2.6)
				+ Vector3(0.0, randf_range(1.9, 3.0), 0.0)
			)
			_fx.spawn_trail_puff(
				puff_pos,
				Vector3(randf_range(-0.6, 0.6), randf_range(1.0, 2.0), randf_range(-0.6, 0.6)),
				randf_range(1.9, 2.8), Color(0.42, 0.4, 0.37), randf_range(1.7, 2.5), 0.48
			)
		if _fire_smoke != null:
			_fire_smoke.restart()
			_fire_smoke.emitting = true
		# Blast wave kicks dust out from both tracks and ahead of the hull.
		for side in [-1.0, 1.0]:
			_fx.spawn_dust(global_position + right * side * 2.1 + Vector3(0.0, 0.25, 0.0) - dir * 0.4, 2.4)
		_fx.spawn_dust(global_position + dir * 2.4 + Vector3(0.0, 0.3, 0.0), 2.1)
	if _muzzle_light != null and _muzzle_light.is_inside_tree():
		_muzzle_light.global_position = origin + dir * 0.8
		_muzzle_light.light_energy = 5.5
	Sfx.play_tank_cannon(origin)
	shot_fired.emit(origin, dir)
	return true


func _unhandled_input(event: InputEvent) -> void:
	if not piloted or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		# Mouse feeds the traverse/elevation targets only; the turret then
		# rotates and the barrel elevates at their real mechanical rates and
		# the damped camera follows behind the turret.
		_turret_yaw_target = clampf(
			_turret_yaw_target - motion.relative.x * MOUSE_SENSITIVITY,
			-TURRET_LIMIT, TURRET_LIMIT
		)
		_gun_elev_target = clampf(
			_gun_elev_target - motion.relative.y * MOUSE_SENSITIVITY * 1.15,
			GUN_ELEV_MIN, GUN_ELEV_MAX
		)


func _physics_process(delta: float) -> void:
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	_gear_cooldown = maxf(0.0, _gear_cooldown - delta)
	if repairing:
		_tick_repair(delta)
	if _world == null:
		return
	if sync_driven:
		_update_damage_fx()
		_steer_current = 0.0
		return
	if not piloted:
		_update_damage_fx()
		_steer_current = 0.0
		return
	_impact_bump = move_toward(_impact_bump, 0.0, delta * 0.8)

	_turret_yaw = move_toward(_turret_yaw, _turret_yaw_target, TURRET_TURN_RATE * delta)
	_gun_elev = move_toward(_gun_elev, _gun_elev_target, GUN_ELEV_RATE * delta)
	_steer_current = 0.0

	if health <= 0.0:
		_speed = move_toward(_speed, 0.0, BRAKING * delta)
	else:
		var input := _read_drive_input()
		var throttle: float = input.x
		var steer: float = input.y
		_steer_current = steer
		var target_speed := 0.0
		if throttle > 0.0:
			target_speed = throttle * MAX_SPEED
		elif throttle < 0.0:
			target_speed = throttle * REVERSE_SPEED
		var rate := ACCELERATION if absf(target_speed) > 0.05 else BRAKING
		if absf(_speed) > 0.1 and signf(target_speed) != signf(_speed) and absf(target_speed) > 0.05:
			rate = BRAKING
		elif absf(target_speed) <= 0.05 and absf(_speed) > 0.0:
			rate = BRAKING
		_speed = move_toward(_speed, target_speed, rate * delta)
		var speed_ratio := clampf(absf(_speed) / MAX_SPEED, 0.0, 1.0)
		var turn_scale := 1.0 - 0.35 * speed_ratio
		_yaw += steer * TURN_RATE * turn_scale * delta
		rotation.y = _yaw
		var moving := absf(_speed) > 1.2
		if moving and not _was_moving and _gear_cooldown <= 0.0:
			Sfx.play_tank_gear(global_position)
			_gear_cooldown = 2.0
		_was_moving = moving if moving else (absf(_speed) > 0.35 and _was_moving)

	var fwd := get_forward()
	global_position.x = clampf(global_position.x + fwd.x * _speed * delta, -WORLD_LIMIT, WORLD_LIMIT)
	global_position.z = clampf(global_position.z + fwd.z * _speed * delta, -WORLD_LIMIT, WORLD_LIMIT)
	_track_phase += _speed * delta / WHEEL_RADIUS
	_follow_terrain(delta)
	_crush_trees_ahead(delta)
	_update_damage_fx()


func _process(delta: float) -> void:
	var frame_delta := clampf(delta, 0.0, 0.05)
	_recoil = maxf(0.0, _recoil - frame_delta / RECOIL_DURATION)
	_recoil_pitch = maxf(0.0, _recoil_pitch - frame_delta * 2.2)
	if _muzzle_light != null and _muzzle_light.light_energy > 0.0:
		_muzzle_light.light_energy = maxf(0.0, _muzzle_light.light_energy - frame_delta * 42.0)
	_update_turret_visuals()
	_update_wheel_visuals()
	_update_body_bob()
	_update_engine_sound(frame_delta)
	_update_track_particles(frame_delta)
	if _camera == null or not piloted:
		return

	# The camera target is the heavy-filtered anchor below, so use the current
	# hull transform directly instead of a second physics-interpolated layer.
	var tank_pos: Vector3 = global_position
	var aim_dir := get_aim_direction_stable()
	var snapped := _cam_snap
	if snapped:
		_cam_snap = false
		_cam_follow = tank_pos
	else:
		# Heavy vertical filter: the hull may bob over every dune, the camera
		# does not. Horizontal follow stays responsive so the tank does not
		# slide out of frame while driving.
		var xz_w := 1.0 - exp(-CAMERA_FOLLOW_XZ_RATE * frame_delta)
		_cam_follow.x = lerpf(_cam_follow.x, tank_pos.x, xz_w)
		_cam_follow.z = lerpf(_cam_follow.z, tank_pos.z, xz_w)
		var y_rate := CAMERA_FOLLOW_UP_RATE if tank_pos.y > _cam_follow.y else CAMERA_FOLLOW_DOWN_RATE
		_cam_follow.y = lerpf(_cam_follow.y, tank_pos.y, 1.0 - exp(-y_rate * frame_delta))

	# The chase view trails the hull and only partially follows the traversing
	# turret, so aiming does not whip the whole screen around.
	var target_heading := _yaw + _turret_yaw * CAMERA_TURRET_FOLLOW
	if snapped:
		_cam_heading = target_heading
	else:
		_cam_heading = _damp_angle(_cam_heading, target_heading, CAMERA_HEADING_RATE, frame_delta)
	var speed_ratio := clampf(absf(_speed) / MAX_SPEED, 0.0, 1.0)
	var cam_dist := CAMERA_DISTANCE + speed_ratio * 1.8
	var behind := Basis(Vector3.UP, _cam_heading) * Basis(Vector3.RIGHT, CAMERA_PITCH) * Vector3(0.0, 0.0, 1.0)
	var desired := _cam_follow + behind * cam_dist + Vector3(0.0, CAMERA_HEIGHT, 0.0)
	var pivot := _cam_follow + Vector3(0.0, 1.7, 0.0)
	desired = _apply_camera_obstruction(pivot, desired, frame_delta)
	var focus_target := _cam_follow + Vector3(0.0, 2.0, 0.0) + aim_dir * CAMERA_FOCUS_LEAD

	if snapped:
		_cam_obstruct_len = pivot.distance_to(desired)
		_cam_anchor = desired
		_cam_focus = focus_target
	else:
		_cam_anchor = _cam_anchor.lerp(desired, 1.0 - exp(-CAMERA_POS_RATE * frame_delta))
		_cam_focus = _cam_focus.lerp(focus_target, 1.0 - exp(-CAMERA_FOCUS_RATE * frame_delta))

	# Never let the chase camera sink below the desert floor / ridge line.
	if _world != null:
		var ground: float = _world.height_at(_cam_anchor.x, _cam_anchor.z) + CAMERA_MIN_CLEARANCE
		if _cam_anchor.y < ground:
			_cam_anchor.y = ground

	_camera.global_position = _cam_anchor
	var to_focus := _cam_focus - _cam_anchor
	if to_focus.length_squared() > 0.04:
		var desired_basis := Basis.looking_at(to_focus.normalized(), Vector3.UP)
		if snapped:
			_camera.global_basis = desired_basis
		else:
			var w := 1.0 - exp(-CAMERA_ROT_RATE * frame_delta)
			_camera.global_basis = _camera.global_basis.slerp(desired_basis, w).orthonormalized()
	var target_fov := CAMERA_FOV + speed_ratio * (CAMERA_BOOST_FOV - CAMERA_FOV)
	_camera.fov = lerpf(_camera.fov, target_fov, 1.0 - exp(-2.5 * frame_delta))


func _damp_angle(current: float, target: float, rate: float, delta: float) -> float:
	var diff := wrapf(target - current, -PI, PI)
	return current + diff * (1.0 - exp(-rate * delta))


## Camera spring-arm against terrain, trees, rocks and built walls (mask 9).
## Obstructions pull the camera in immediately; the outward ease is slow so a
## passing tree/rock cannot snap the view back and forth.
func _apply_camera_obstruction(pivot: Vector3, desired: Vector3, delta: float) -> Vector3:
	var offset := desired - pivot
	var wanted_len := offset.length()
	if wanted_len < 0.5:
		return desired
	var exclude: Array[RID] = []
	if _collider_body != null:
		exclude.append(_collider_body.get_rid())
	var query := PhysicsRayQueryParameters3D.create(pivot, desired, 9, exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var allowed := wanted_len
	if not hit.is_empty():
		allowed = clampf(pivot.distance_to(hit["position"]) - 0.6, 5.5, wanted_len)
	if _cam_obstruct_len <= 0.0 or allowed < _cam_obstruct_len:
		_cam_obstruct_len = allowed
	else:
		_cam_obstruct_len = lerpf(_cam_obstruct_len, allowed, 1.0 - exp(-3.0 * delta))
	var final_len := minf(wanted_len, _cam_obstruct_len)
	return pivot + offset / wanted_len * final_len


func _update_turret_visuals() -> void:
	if _turret_parts.is_empty():
		return
	var kick := _recoil * _recoil
	var turret_xf := (
		Transform3D(Basis.IDENTITY, TURRET_PIVOT)
		* Transform3D(Basis(Vector3.UP, _turret_yaw), Vector3.ZERO)
		* Transform3D(Basis.IDENTITY, -TURRET_PIVOT)
	)
	var gun_xf := (
		turret_xf
		* Transform3D(Basis.IDENTITY, GUN_PIVOT)
		* Transform3D(Basis(Vector3.BACK, _gun_elev), Vector3.ZERO)
		* Transform3D(Basis.IDENTITY, -GUN_PIVOT - Vector3(RECOIL_DISTANCE * kick, 0.0, 0.0))
	)
	for entry in _turret_parts:
		var node := entry["node"] as Node3D
		var orig: Transform3D = entry["orig"]
		node.transform = (gun_xf if int(entry["group"]) == 1 else turret_xf) * orig
	if _muzzle_marker != null:
		_muzzle_marker.transform = gun_xf * Transform3D(Basis.IDENTITY, MUZZLE_MODEL)
	if _model != null and _model.is_inside_tree():
		_gun_world_basis = (_model.global_basis.orthonormalized() * gun_xf.basis.orthonormalized()).orthonormalized()
	else:
		_gun_world_basis = Basis(Vector3.UP, _yaw + _turret_yaw) * Basis(Vector3.RIGHT, _gun_elev)


func _update_wheel_visuals() -> void:
	if _wheel_parts.is_empty():
		return
	var spin := Basis(Vector3.BACK, -_track_phase)
	for entry in _wheel_parts:
		var node := entry["node"] as Node3D
		var orig: Transform3D = entry["orig"]
		node.transform = Transform3D(orig.basis * spin, orig.origin)


func _update_body_bob() -> void:
	if _body == null or _world == null:
		return
	var speed_ratio := clampf(absf(_speed) / MAX_SPEED, 0.0, 1.0)
	if not piloted:
		speed_ratio = 0.0
	var bob := sin(_track_phase * 0.22) * 0.012 * speed_ratio
	_body.position.y = bob
	# The firing kick shoves the whole hull back on its suspension.
	_body.position.z = _recoil_pitch * 0.09


func _apply_ground_pose(blend: float) -> void:
	if _world == null:
		return
	var fwd := get_forward()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var x := global_position.x
	var z := global_position.z
	var h_c: float = _world.height_at(x, z)
	var h_f: float = _world.height_at(x + fwd.x * HULL_HALF_LENGTH, z + fwd.z * HULL_HALF_LENGTH)
	var h_b: float = _world.height_at(x - fwd.x * HULL_HALF_LENGTH, z - fwd.z * HULL_HALF_LENGTH)
	var h_r: float = _world.height_at(x + right.x * HULL_HALF_WIDTH, z + right.z * HULL_HALF_WIDTH)
	var h_l: float = _world.height_at(x - right.x * HULL_HALF_WIDTH, z - right.z * HULL_HALF_WIDTH)
	global_position.y = (h_c * 2.0 + h_f + h_b + h_r + h_l) / 6.0
	var target_pitch := atan2(h_f - h_b, HULL_HALF_LENGTH * 2.0) + _impact_bump + _recoil_pitch * 0.055
	var target_roll := atan2(h_r - h_l, HULL_HALF_WIDTH * 2.0)
	if _body != null:
		_body.rotation.x = lerpf(_body.rotation.x, target_pitch, blend)
		_body.rotation.z = lerpf(_body.rotation.z, target_roll, blend)


func _follow_terrain(delta: float) -> void:
	_apply_ground_pose(1.0 - exp(-7.0 * delta))


func settle_to_ground() -> void:
	_apply_ground_pose(1.0)


func _read_drive_input() -> Vector2:
	var drive := 0.0
	if Input.is_action_pressed("move_forward"):
		drive += 1.0
	if Input.is_action_pressed("move_back"):
		drive -= 1.0
	var steer := 0.0
	if Input.is_action_pressed("move_left"):
		steer += 1.0
	if Input.is_action_pressed("move_right"):
		steer -= 1.0
	return Vector2(
		clampf(drive + test_drive, -1.0, 1.0),
		clampf(steer + test_steer, -1.0, 1.0)
	)


func _update_damage_fx() -> void:
	if _smoke != null:
		_smoke.emitting = crashed or health < MAX_HEALTH * 0.45
	if _fire != null:
		_fire.emitting = health < MAX_HEALTH * 0.2


func _update_engine_sound(delta: float) -> void:
	var running := piloted or sync_driven
	var target := 1.0 if running else 0.0
	_engine_level = move_toward(_engine_level, target, delta * (0.85 if running else 0.4))
	var speed_ratio := clampf(absf(_speed) / MAX_SPEED, 0.0, 1.0)
	if _engine_sound != null:
		if _engine_level > 0.015:
			if not _engine_sound.playing:
				_engine_sound.play()
			var target_db := lerpf(-28.0, -5.5, _engine_level)
			var target_pitch := 0.68 + 0.3 * _engine_level + 0.32 * speed_ratio
			_engine_volume_db = lerpf(_engine_volume_db, target_db, 1.0 - exp(-3.5 * delta))
			_engine_pitch = lerpf(_engine_pitch, target_pitch, 1.0 - exp(-2.8 * delta))
			_engine_sound.volume_db = _engine_volume_db
			_engine_sound.pitch_scale = _engine_pitch
		elif _engine_sound.playing:
			_engine_sound.stop()
	if _exhaust != null:
		_exhaust.emitting = _engine_level > 0.12
		_set_particle_amount_ratio(_exhaust, clampf(0.2 + 0.7 * _engine_level + 0.25 * speed_ratio, 0.05, 1.0))
	if _track_sound != null:
		var wanted_tracks := clampf(absf(_speed) / (MAX_SPEED * 0.75), 0.0, 1.0) if running else 0.0
		_track_sound_level = move_toward(_track_sound_level, wanted_tracks, delta * 2.2)
		if _track_sound_level > 0.02:
			if not _track_sound.playing:
				_track_sound.play()
			_track_volume_db = lerpf(_track_volume_db, lerpf(-30.0, -8.0, _track_sound_level), 1.0 - exp(-5.0 * delta))
			_track_sound.volume_db = _track_volume_db
			_track_sound.pitch_scale = 0.74 + 0.34 * _track_sound_level
		elif _track_sound.playing:
			_track_sound.stop()


func _update_track_particles(delta: float) -> void:
	var running := piloted or sync_driven
	var target := 0.0
	if running:
		target = clampf((absf(_speed) - 0.5) / (MAX_SPEED * 0.8), 0.0, 1.0)
	_track_dust_level = move_toward(_track_dust_level, target, delta * 2.4)
	var base := _track_dust_level * (0.55 + 0.45 * clampf(absf(_speed) / MAX_SPEED, 0.0, 1.0))
	for i in 2:
		var emitter: GPUParticles3D = _track_dust_left if i == 0 else _track_dust_right
		if emitter == null:
			continue
		emitter.emitting = _track_dust_level > 0.04
		var turn_bias := 1.0 + (_steer_current * 0.4 if i == 1 else -_steer_current * 0.4)
		_set_particle_amount_ratio(emitter, clampf(base * clampf(turn_bias, 0.55, 1.45), 0.05, 1.0))


func _set_particle_amount_ratio(emitter: GPUParticles3D, value: float) -> void:
	if not _particles_support_amount_ratio:
		return
	emitter.set("amount_ratio", clampf(value, 0.0, 1.0))


func _crush_trees_ahead(delta: float) -> void:
	if _world == null or absf(_speed) < 0.4:
		return
	_crush_timer -= delta
	if _crush_timer > 0.0:
		return
	_crush_timer = 0.1
	var inv := global_transform.affine_inverse()
	var best: Dictionary = {}
	var best_z := INF
	for entry in _world.trees:
		if String(entry["state"]) != "standing":
			continue
		var tp: Vector3 = entry["pos"]
		var local := inv * tp
		if absf(local.x) > 2.05 or local.z > 2.4 or local.z < -4.6:
			continue
		if local.z < best_z:
			best_z = local.z
			best = entry
	if not best.is_empty():
		_crush_tree(best)


func _crush_tree(entry: Dictionary) -> void:
	if _world == null or entry.is_empty():
		return
	var tp: Vector3 = entry["pos"]
	_world.topple_tree(entry, global_position)
	if _fx != null:
		_fx.spawn_dust(tp + Vector3(0.0, 0.35, 0.0), 1.9)
		_fx.spawn_trail_puff(
			tp + Vector3(0.0, 0.9, 0.0), Vector3(0.0, 1.0, 0.0),
			0.9, Color.html("#9a7a4c"), 0.9, 0.5
		)
	Sfx.play_tank_tree_crush(tp)
	_impact_bump = maxf(_impact_bump, 0.06)
	_speed *= 0.82


func _find_pad_position() -> Vector3:
	if _world == null:
		return PAD_CENTER
	var candidates: Array[Vector3] = []
	candidates.append(PAD_CENTER)
	var rings := [8.0, 16.0, 24.0, PAD_SEARCH_RADIUS]
	for r_idx in rings.size():
		var ring_radius: float = float(rings[r_idx])
		var steps := 14
		for i in steps:
			var ang: float = TAU * float(i) / float(steps) + ring_radius * 0.13
			candidates.append(PAD_CENTER + Vector3(cos(ang) * ring_radius, 0.0, sin(ang) * ring_radius))
	for candidate in candidates:
		if Vector2(candidate.x, candidate.z).length() < MIN_PAD_CAMP_DISTANCE:
			continue
		if _is_pad_clear(candidate):
			return Vector3(candidate.x, _world.height_at(candidate.x, candidate.z), candidate.z)
	return Vector3(PAD_CENTER.x, _world.height_at(PAD_CENTER.x, PAD_CENTER.z), PAD_CENTER.z)


func _is_pad_clear(candidate: Vector3) -> bool:
	if absf(candidate.x) > WORLD_LIMIT or absf(candidate.z) > WORLD_LIMIT:
		return false
	var center_h: float = _world.height_at(candidate.x, candidate.z)
	for offset in [
		Vector3(3.4, 0, 0), Vector3(-3.4, 0, 0), Vector3(0, 0, 3.4), Vector3(0, 0, -3.4),
		Vector3(3.4, 0, 2.0), Vector3(-3.4, 0, -2.0), Vector3(3.4, 0, -2.0), Vector3(-3.4, 0, 2.0),
	]:
		if absf(_world.height_at(candidate.x + offset.x, candidate.z + offset.z) - center_h) > 1.5:
			return false
	for entry in _world.trees:
		if String(entry.get("state", "")) != "standing":
			continue
		var tree_pos: Vector3 = entry["pos"]
		if Vector2(tree_pos.x - candidate.x, tree_pos.z - candidate.z).length() < 12.0:
			return false
	for rock in _world.rock_obstacles:
		var rock_pos := Vector2(float(rock["x"]), float(rock["z"]))
		if rock_pos.distance_to(Vector2(candidate.x, candidate.z)) < 11.0 + float(rock.get("r", 2.0)):
			return false
	return true


func _default_pad_yaw() -> float:
	var to_center := Vector2(-pad_position.x, -pad_position.z)
	if to_center.length_squared() < 0.01:
		return 0.0
	return atan2(-to_center.x, -to_center.y)
