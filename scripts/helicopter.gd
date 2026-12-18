class_name PlayerHelicopter
extends Node3D
## Player-flyable military transport helicopter. Parked on a helipad near camp;
## the soldier mounts with F, flies with WASD/Space/C/Shift and dismounts with F
## after landing. Enemy planes can shoot it down: damage smokes, zero health
## spins it down, and a landed wreck is repaired on foot with R.
## Model: Mint "Military Transport Helicopter" (CC0 1.0), split in Blender into
## Body / MainRotor / TailRotor so both rotors can spin.

signal health_changed(value: float)
signal destroyed
signal crash_landed
signal repair_progressed(progress: float)
signal repair_finished(success: bool)
signal touchdown(impact_speed: float)
signal camera_mode_changed(mode: int)
signal hover_assist_changed(enabled: bool)
signal landing_light_changed(enabled: bool)
signal vrs_changed(active: bool)
signal pilotless_autoland_landed

const MODEL_PATH := "res://models/helicopter/military_helicopter.glb"
const MODEL_SCALE := 8.0
const MODEL_YAW_OFFSET := PI # imported nose faces +Z; Godot forward is -Z
const SKID_OFFSET := 3.55 # model origin to skid/wheel bottom at scale 8
const PAD_CENTER := Vector3(34.0, 0.0, 16.0)
const PAD_SEARCH_RADIUS := 44.0
const MOUNT_RADIUS := 11.5
const WORLD_LIMIT := 2000.0
const MAX_ALTITUDE := 280.0
const TURN_RATE := 0.85
const YAW_RESPONSE := 8.0
const FORWARD_SPEED := 38.0
const BOOST_SPEED := 58.0
const REVERSE_SPEED := 10.0
const HORIZONTAL_ACCEL := 16.0
const BOOST_ACCEL := 24.0
const IDLE_DRAG_ACCEL := 0.0 # desired-velocity braking already coasts the heli down
const LATERAL_DAMP := 2.2
const HOVER_BRAKE_ACCEL := 26.0
const HOVER_LATERAL_DAMP := 10.0
const HOVER_ASSIST_DESCENT_CAP := 2.2
const CLIMB_SPEED := 13.0
const DESCEND_SPEED := 11.0
const VERTICAL_ACCEL := 24.0
# Arcade-sim rotor effects: ground effect cushion (0..16 m), translational lift
# (ETL 7..22 m/s), vortex-ring-state during fast near-vertical descents and a
# safe low-altitude empty-aircraft auto-land window on bail-out.
const GROUND_EFFECT_HEIGHT := 16.0
const GROUND_EFFECT_LIFT_BONUS := 0.14
const ETL_MIN_SPEED := 7.0
const ETL_MAX_SPEED := 22.0
const ETL_LIFT_BONUS := 0.10
const ETL_ACCEL_BONUS := 0.10
const VRS_TRIGGER_DESCENT := 7.5
const VRS_TRIGGER_SPEED := 6.0
const VRS_ALTITUDE_MIN := 4.0
const VRS_ALTITUDE_MAX := 30.0
const VRS_BUILD_RATE := 0.95
const VRS_RECOVER_RATE := 1.5
const SAFE_BAIL_ALTITUDE := 12.0
const AUTOLAND_SPOOL := 0.68
const ROTOR_SPIN_RATE := 20.0
const CAMERA_MODE_CHASE := 0
const CAMERA_MODE_CLOSE := 1
const CAMERA_MODE_CINEMATIC := 2
const CAMERA_MODE_COUNT := 3
const CAMERA_DISTANCE_BY_MODE := [17.0, 11.5, 27.0]
const CAMERA_HEIGHT_BY_MODE := [2.0, 1.25, 6.5]
const CAMERA_FOV_BY_MODE := [62.0, 67.0, 55.0]
const CAMERA_BOOST_FOV_BY_MODE := [65.0, 72.0, 59.0]
const CAMERA_DISTANCE := 17.0
const CAMERA_BOOST_FOV := 65.0
const CAMERA_FOV := 62.0
const CAMERA_ROLL_FACTOR := 0.28
const CAMERA_SHAKE_DECAY := 1.6
const MOUSE_SENSITIVITY := 0.0024
# Chase-camera smoothing (GTA/COD style): mouse input feeds damped targets,
# never the camera directly. Rates are exponential dampings (1/s); the
# position uses a critically damped spring (damping ~= 2*sqrt(stiffness)).
# Soft springs + slower slerp keep the horizon calm through climb/descend.
const CAMERA_YAW_RATE := 10.0
const CAMERA_PITCH_RATE := 14.0
const CAMERA_HEADING_RATE := 7.5
const CAMERA_FOCUS_RATE := 10.0
const CAMERA_ROT_RATE := 14.0
const CAMERA_SPRING_STIFFNESS := 70.0
const CAMERA_SPRING_DAMPING := 16.7
const CAMERA_LOOKAHEAD_TIME := 0.25
const CAMERA_LOOKAHEAD_MAX := 5.0
const CAMERA_CENTER_DELAY_MSEC := 1400
const CAMERA_CENTER_RATE := 0.5
const MAX_HEALTH := 100.0
const REPAIR_TIME := 15.0
const HIT_RADIUS := 6.8 # segment-to-centre distance that counts as a fuselage hit
const CRASH_SPIN_RATE := 3.4
const CRASH_SINK_SPEED := 17.0

var piloted: bool = false
var landed: bool = true
var crashed: bool = false
var repairing: bool = false
var sync_driven: bool = false # remote pilot owns transform/spool (co-op)
var health: float = MAX_HEALTH
var rotor_speed: float = 0.0 # 0..1 spool factor, drives rotor motion and lift
var pad_position: Vector3 = Vector3.ZERO
var hover_assist: bool = false
var camera_mode: int = CAMERA_MODE_CHASE
var landing_light_on: bool = true
var ground_effect_strength: float = 0.0
var translational_lift: float = 0.0
var vrs_intensity: float = 0.0
var last_touchdown_speed: float = 0.0
var last_bail_altitude: float = 0.0
var last_bail_safe: bool = false

# Test/manual overrides added to the real input axes in _read_flight_input().
var test_forward: float = 0.0
var test_turn: float = 0.0
var test_lift: float = 0.0
var test_boost: bool = false

var _world
var _fx
var _tilt: Node3D
var _model: Node3D
var _main_rotor: Node3D
var _tail_rotor: Node3D
var _collision_shape: CollisionShape3D
var _collider_body: StaticBody3D
var _camera: Camera3D
var _cam_anchor: Vector3 = Vector3.ZERO # spring-smoothed camera position
var _cam_velocity: Vector3 = Vector3.ZERO # spring velocity (no position snaps)
var _cam_focus: Vector3 = Vector3.ZERO # smoothed look target (with velocity lead)
var _cam_heading: float = 0.0 # smoothed absolute orbit heading
var _smoke: GPUParticles3D
var _fire: GPUParticles3D
var _rotor_sound: AudioStreamPlayer3D
var _rotor_blur: MeshInstance3D
var _rotor_blur_mat: StandardMaterial3D
var _landing_light: SpotLight3D
var _landing_lamp: MeshInstance3D
var _dust: GPUParticles3D
var _boost_fx: GPUParticles3D
var _yaw: float = 0.0
var _yaw_rate: float = 0.0
var _velocity_y: float = 0.0
var _velocity_h := Vector3.ZERO # horizontal velocity, y unused
var _rotor_angle: float = 0.0
var _vrs_state: float = 0.0
var _vrs_active: bool = false
var _boosting: bool = false
var _trauma: float = 0.0
var _shake_time: float = 0.0
var _fx_time: float = 0.0
var _cam_roll: float = 0.0
var _pilotless_autoland: bool = false
var _touchdown_latched: bool = true
var _cam_yaw_offset: float = 0.0 # smoothed mouse-orbit yaw relative to the nose
var _cam_pitch_offset: float = 0.0 # smoothed mouse-orbit pitch
var _cam_yaw_target: float = 0.0 # raw mouse target; the offsets damp toward it
var _cam_pitch_target: float = 0.0
var _cam_last_mouse_msec: int = 0
var _cam_snap: bool = true
var _last_forward_input: float = 0.0
var _last_turn_input: float = 0.0
var _spin_factor: float = 0.0
var _pilotless_falling: bool = false
var _repair_elapsed: float = 0.0
var _repair_start_health: float = MAX_HEALTH


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_register_descend_action()
	_build_model()
	_build_collision()
	_build_camera()
	_build_flight_fx()
	_build_damage_fx()
	_rotor_sound = Sfx.make_heli_player(self)
	_rotor_sound.position = Vector3(0.0, 1.5, 0.0)


func setup(world_ref, fx_ref = null) -> void:
	_world = world_ref
	if fx_ref != null:
		_fx = fx_ref
	health = MAX_HEALTH
	crashed = false
	_pilotless_falling = false
	_pilotless_autoland = false
	_spin_factor = 0.0
	hover_assist = false
	camera_mode = CAMERA_MODE_CHASE
	landing_light_on = true
	ground_effect_strength = 0.0
	translational_lift = 0.0
	vrs_intensity = 0.0
	_vrs_state = 0.0
	_vrs_active = false
	_yaw_rate = 0.0
	_boosting = false
	_trauma = 0.0
	_cam_roll = 0.0
	last_touchdown_speed = 0.0
	_touchdown_latched = true
	pad_position = _find_pad_position()
	_yaw = _default_pad_yaw()
	global_position = pad_position
	rotation.y = _yaw
	_settle_to_ground()
	landed = true
	_apply_landing_light_visibility()
	_set_boost_fx(false)
	if _dust != null:
		_dust.emitting = false


func _register_descend_action() -> void:
	if not InputMap.has_action("heli_descend"):
		InputMap.add_action("heli_descend")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_C
		InputMap.action_add_event("heli_descend", ev)


func _build_model() -> void:
	var packed := load(MODEL_PATH) as PackedScene
	_tilt = Node3D.new()
	_tilt.name = "Tilt"
	add_child(_tilt)
	_model = packed.instantiate() as Node3D
	_model.name = "Model"
	_model.scale = Vector3.ONE * MODEL_SCALE
	_model.rotation.y = MODEL_YAW_OFFSET
	_tilt.add_child(_model)
	_main_rotor = _model.get_node_or_null("MainRotor") as Node3D
	_tail_rotor = _model.get_node_or_null("TailRotor") as Node3D
	if _main_rotor == null or _tail_rotor == null:
		push_error("PlayerHelicopter: rotor nodes missing from model")
	for node_name in ["Body", "MainRotor", "TailRotor"]:
		var mi := _model.get_node_or_null(node_name) as MeshInstance3D
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _build_flight_fx() -> void:
	# Rotor blur disc: a flat annulus above the mast whose opacity follows the
	# spool, so the blades melt into the familiar spinning disc at speed.
	_rotor_blur_mat = StandardMaterial3D.new()
	_rotor_blur_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_rotor_blur_mat.albedo_color = Color(0.16, 0.15, 0.13, 0.0)
	_rotor_blur_mat.roughness = 1.0
	_rotor_blur_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var blur_mesh := CylinderMesh.new()
	blur_mesh.top_radius = 7.35
	blur_mesh.bottom_radius = 7.35
	blur_mesh.height = 0.06
	blur_mesh.radial_segments = 40
	_rotor_blur = MeshInstance3D.new()
	_rotor_blur.name = "RotorBlur"
	_rotor_blur.mesh = blur_mesh
	_rotor_blur.material_override = _rotor_blur_mat
	_rotor_blur.position = Vector3(-0.023, 2.92, -1.93)
	_rotor_blur.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tilt.add_child(_rotor_blur)

	# Landing/search light under the nose + a small glowing lamp mesh.
	_landing_light = SpotLight3D.new()
	_landing_light.name = "LandingLight"
	_landing_light.position = Vector3(0.0, -1.35, -2.4)
	_landing_light.rotation.x = deg_to_rad(-78.0)
	_landing_light.light_color = Color(1.0, 0.93, 0.78)
	_landing_light.light_energy = 5.5
	_landing_light.spot_range = 95.0
	_landing_light.spot_angle = 24.0
	_landing_light.spot_attenuation = 0.75
	_landing_light.shadow_enabled = false
	_tilt.add_child(_landing_light)

	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1.0, 0.9, 0.64)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.82, 0.48)
	lamp_mat.emission_energy_multiplier = 3.2
	var lamp_mesh := SphereMesh.new()
	lamp_mesh.radius = 0.16
	lamp_mesh.height = 0.32
	lamp_mesh.radial_segments = 10
	lamp_mesh.rings = 6
	_landing_lamp = MeshInstance3D.new()
	_landing_lamp.name = "LandingLamp"
	_landing_lamp.mesh = lamp_mesh
	_landing_lamp.material_override = lamp_mat
	_landing_lamp.position = Vector3(0.0, -1.35, -2.4)
	_landing_lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tilt.add_child(_landing_lamp)

	# Rotor-wash dust: a world-space ring emitter that only fires near the
	# ground while the rotors are spooled up.
	var dust_mat := ParticleProcessMaterial.new()
	dust_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	dust_mat.emission_ring_axis = Vector3(0, 1, 0)
	dust_mat.emission_ring_inner_radius = 2.4
	dust_mat.emission_ring_radius = 7.4
	dust_mat.direction = Vector3(1, 0, 0)
	dust_mat.spread = 8.0
	dust_mat.initial_velocity_min = 7.0
	dust_mat.initial_velocity_max = 13.0
	dust_mat.gravity = Vector3(0.0, -1.2, 0.0)
	dust_mat.damping_min = 1.6
	dust_mat.damping_max = 2.6
	dust_mat.scale_min = 0.8
	dust_mat.scale_max = 1.9
	dust_mat.color = Color(0.82, 0.70, 0.50, 0.42)
	dust_mat.turbulence_enabled = true
	dust_mat.turbulence_noise_strength = 0.7
	dust_mat.turbulence_noise_scale = 1.2
	var dust_quad := QuadMesh.new()
	dust_quad.size = Vector2(3.4, 3.4)
	var dust_draw := StandardMaterial3D.new()
	dust_draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_draw.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dust_draw.albedo_color = Color(0.82, 0.70, 0.50, 0.40)
	dust_draw.albedo_texture = GameFx.smoke_texture()
	dust_draw.vertex_color_use_as_albedo = true
	dust_draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_quad.material = dust_draw
	_dust = GPUParticles3D.new()
	_dust.name = "RotorWashDust"
	_dust.amount = 46
	_dust.lifetime = 1.45
	_dust.process_material = dust_mat
	_dust.draw_pass_1 = dust_quad
	_dust.local_coords = false
	_dust.visibility_aabb = AABB(Vector3(-18.0, -6.0, -18.0), Vector3(36.0, 22.0, 36.0))
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.emitting = false
	add_child(_dust)

	# Boost slipstream: two short white contrails streamed backwards when the
	# afterburner-like boost (Shift) winds the speed up past cruise.
	var boost_mat := ParticleProcessMaterial.new()
	boost_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	boost_mat.direction = Vector3(0, 0, 1)
	boost_mat.spread = 5.0
	boost_mat.initial_velocity_min = 8.0
	boost_mat.initial_velocity_max = 14.0
	boost_mat.gravity = Vector3.ZERO
	boost_mat.damping_min = 0.8
	boost_mat.damping_max = 1.5
	boost_mat.scale_min = 0.35
	boost_mat.scale_max = 0.8
	boost_mat.color = Color(1.0, 0.98, 0.92, 0.35)
	var boost_quad := QuadMesh.new()
	boost_quad.size = Vector2(0.9, 0.9)
	var boost_draw := StandardMaterial3D.new()
	boost_draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	boost_draw.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	boost_draw.albedo_color = Color(1.0, 0.98, 0.92, 0.34)
	boost_draw.albedo_texture = GameFx.soft_texture()
	boost_draw.vertex_color_use_as_albedo = true
	boost_draw.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	boost_draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	boost_quad.material = boost_draw
	_boost_fx = GPUParticles3D.new()
	_boost_fx.name = "BoostSlipstream"
	_boost_fx.amount = 28
	_boost_fx.lifetime = 0.55
	_boost_fx.process_material = boost_mat
	_boost_fx.draw_pass_1 = boost_quad
	_boost_fx.position = Vector3(0.0, 0.8, 5.2)
	_boost_fx.emitting = false
	_tilt.add_child(_boost_fx)


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.collision_layer = 8 # walls bit: soldier and NPCs bump into the parked heli
	body.collision_mask = 0
	add_child(body)
	_collider_body = body
	var shape := BoxShape3D.new()
	shape.size = Vector3(5.6, 4.4, 14.6)
	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "Hull"
	_collision_shape.shape = shape
	_collision_shape.position = Vector3(0.0, -SKID_OFFSET + 2.2, 0.0)
	body.add_child(_collision_shape)


func _build_camera() -> void:
	_camera = Camera3D.new()
	_camera.name = "HeliCamera"
	_camera.top_level = true
	_camera.fov = CAMERA_FOV
	_camera.near = 0.1
	_camera.far = 3600.0
	_camera.current = false
	add_child(_camera)


func _build_damage_fx() -> void:
	var smoke_mat := ParticleProcessMaterial.new()
	smoke_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	smoke_mat.emission_sphere_radius = 1.4
	smoke_mat.direction = Vector3.UP
	smoke_mat.spread = 24.0
	smoke_mat.initial_velocity_min = 1.2
	smoke_mat.initial_velocity_max = 3.2
	smoke_mat.gravity = Vector3(0.4, 1.6, 0.2)
	smoke_mat.scale_min = 1.2
	smoke_mat.scale_max = 3.2
	smoke_mat.color = Color(0.16, 0.14, 0.12, 0.5)
	smoke_mat.lifetime_randomness = 0.4

	var smoke_quad := QuadMesh.new()
	smoke_quad.size = Vector2(2.4, 2.4)
	var smoke_draw := StandardMaterial3D.new()
	smoke_draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_draw.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smoke_draw.albedo_color = Color(0.24, 0.22, 0.2, 0.65)
	smoke_draw.albedo_texture = GameFx.smoke_texture()
	smoke_draw.vertex_color_use_as_albedo = true
	smoke_draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_quad.material = smoke_draw

	_smoke = GPUParticles3D.new()
	_smoke.name = "DamageSmoke"
	_smoke.amount = 30
	_smoke.lifetime = 2.4
	_smoke.process_material = smoke_mat
	_smoke.draw_pass_1 = smoke_quad
	_smoke.position = Vector3(0.0, 2.8, 0.0)
	_smoke.emitting = false
	_tilt.add_child(_smoke)

	var fire_mat := smoke_mat.duplicate() as ParticleProcessMaterial
	fire_mat.color = Color(1.0, 0.45, 0.1, 0.85)
	fire_mat.initial_velocity_min = 0.8
	fire_mat.initial_velocity_max = 2.2
	fire_mat.scale_min = 0.8
	fire_mat.scale_max = 1.8

	var fire_quad := QuadMesh.new()
	fire_quad.size = Vector2(1.8, 1.8)
	var fire_draw := StandardMaterial3D.new()
	fire_draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fire_draw.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fire_draw.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fire_draw.albedo_color = Color(1.0, 0.55, 0.18, 0.85)
	fire_draw.albedo_texture = GameFx.fireball_texture()
	fire_draw.emission_enabled = true
	fire_draw.emission = Color(1.0, 0.35, 0.08)
	fire_draw.emission_energy_multiplier = 3.2
	fire_draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire_quad.material = fire_draw

	_fire = GPUParticles3D.new()
	_fire.name = "DamageFire"
	_fire.amount = 22
	_fire.lifetime = 1.1
	_fire.process_material = fire_mat
	_fire.draw_pass_1 = fire_quad
	_fire.position = Vector3(0.0, 2.6, 0.0)
	_fire.emitting = false
	_tilt.add_child(_fire)


func get_camera() -> Camera3D:
	return _camera


func is_near(world_position: Vector3, radius: float = MOUNT_RADIUS) -> bool:
	var flat := Vector2(world_position.x - global_position.x, world_position.z - global_position.z)
	return flat.length() <= radius


func get_forward() -> Vector3:
	return -global_basis.z.normalized()


func get_horizontal_speed() -> float:
	return Vector2(_velocity_h.x, _velocity_h.z).length()


## Co-op: called by NetSync when the other peer is piloting. The remote pilot
## owns position/yaw/spool/health; this copy only plays the visuals.
func set_synced_state(pos: Vector3, yaw_value: float, spool: float, health_value: float, crashed_value: bool) -> void:
	sync_driven = true
	global_position = pos
	_yaw = yaw_value
	rotation.y = yaw_value
	rotor_speed = clampf(spool, 0.0, 1.0)
	landed = global_position.y <= _ground_y() + 0.05 if _world != null else landed
	_update_ground_effect()
	crashed = crashed_value
	if absf(health - health_value) > 0.01:
		health = clampf(health_value, 0.0, MAX_HEALTH)
		health_changed.emit(health)


func clear_sync() -> void:
	sync_driven = false
	if not piloted:
		_settle_to_ground()
		landed = true
		if health <= 0.0:
			crashed = true


func set_fx(fx_ref) -> void:
	_fx = fx_ref


func get_ground_clearance() -> float:
	if _world == null:
		return 0.0
	return maxf(0.0, global_position.y - _ground_y())


func get_vertical_speed() -> float:
	return _velocity_y


func is_boosting() -> bool:
	return _boosting


func is_vrs_active() -> bool:
	return _vrs_active


func is_pilotless_autolanding() -> bool:
	return _pilotless_autoland


func is_pilotless_airborne() -> bool:
	return (_pilotless_falling or _pilotless_autoland) and not landed


## Small settling squash on touchdown so a hard arrival reads as weight.
func add_camera_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func toggle_hover_assist() -> bool:
	hover_assist = not hover_assist
	hover_assist_changed.emit(hover_assist)
	return hover_assist


func toggle_camera_mode() -> int:
	camera_mode = (camera_mode + 1) % CAMERA_MODE_COUNT
	_cam_snap = true
	camera_mode_changed.emit(camera_mode)
	return camera_mode


func toggle_landing_light() -> bool:
	landing_light_on = not landing_light_on
	_apply_landing_light_visibility()
	landing_light_changed.emit(landing_light_on)
	return landing_light_on


func _apply_landing_light_visibility() -> void:
	if _landing_light != null:
		_landing_light.visible = landing_light_on
	if _landing_lamp != null:
		_landing_lamp.visible = landing_light_on


func set_boost(on: bool) -> void:
	_boosting = on
	_set_boost_fx(on)


func _set_boost_fx(on: bool) -> void:
	if _boost_fx != null:
		_boost_fx.emitting = on


func _update_ground_effect() -> void:
	var clearance := get_ground_clearance()
	var raw := clampf(1.0 - clearance / GROUND_EFFECT_HEIGHT, 0.0, 1.0)
	# Ground effect is an aerodynamic cushion, not a hard step at touchdown.
	ground_effect_strength = pow(raw, 1.35) if not landed else 0.0
	ground_effect_strength = clampf(ground_effect_strength, 0.0, 1.0)


func _update_translational_lift() -> void:
	var speed := Vector2(_velocity_h.x, _velocity_h.z).length()
	var raw := smoothstep(ETL_MIN_SPEED, ETL_MAX_SPEED, speed)
	# ETL builds gently with airspeed and disappears when parked/sync-copying.
	translational_lift = 0.0 if (landed or sync_driven) else clampf(raw, 0.0, 1.0)


func _update_vrs(delta: float, forward_input: float, crashing: bool) -> void:
	var was_active := _vrs_active
	var altitude := get_ground_clearance()
	var speed := Vector2(_velocity_h.x, _velocity_h.z).length()
	if crashing or not piloted or landed or _pilotless_autoland:
		_vrs_state = move_toward(_vrs_state, 0.0, VRS_RECOVER_RATE * delta)
	else:
		var descending := _velocity_y < -VRS_TRIGGER_DESCENT
		var slow := speed < VRS_TRIGGER_SPEED
		var near_ground := altitude > VRS_ALTITUDE_MIN and altitude < VRS_ALTITUDE_MAX
		if descending and slow and near_ground and absf(forward_input) < 0.35:
			_vrs_state = clampf(_vrs_state + VRS_BUILD_RATE * delta, 0.0, 1.0)
		else:
			_vrs_state = move_toward(_vrs_state, 0.0, VRS_RECOVER_RATE * delta)
	vrs_intensity = _vrs_state
	_vrs_active = piloted and _vrs_state > 0.12 and not crashing and not landed and not _pilotless_autoland
	if _vrs_active != was_active:
		vrs_changed.emit(_vrs_active)


func _update_flight_fx(delta: float) -> void:
	_fx_time += delta
	if _dust != null:
		var clearance := get_ground_clearance()
		var dust_on := (piloted or _pilotless_falling or _pilotless_autoland) and not landed and rotor_speed > 0.3 and clearance < 13.0
		_dust.emitting = dust_on
		if dust_on:
			_dust.global_position = Vector3(global_position.x, _ground_y() - SKID_OFFSET + 0.35, global_position.z)
	if _rotor_blur_mat != null:
		var blur_alpha := clampf((rotor_speed - 0.18) / 0.76, 0.0, 1.0) * 0.34
		_rotor_blur_mat.albedo_color.a = blur_alpha


func _update_trauma(delta: float) -> void:
	var real_dt := maxf(delta, 0.0001)
	_trauma = maxf(0.0, _trauma - CAMERA_SHAKE_DECAY * real_dt)


func _update_camera_roll(delta: float) -> void:
	var target_roll := 0.0
	var speed := get_horizontal_speed()
	if not landed and speed > 0.1:
		var right := global_basis.x
		right.y = 0.0
		right = right.normalized()
		var forward := get_forward()
		forward.y = 0.0
		forward = forward.normalized()
		target_roll = clampf(Vector2(_velocity_h.x, _velocity_h.z).dot(Vector2(right.x, right.z)) / maxf(speed, 0.001), -1.0, 1.0) * CAMERA_ROLL_FACTOR
	_cam_roll = lerpf(_cam_roll, target_roll, 1.0 - exp(-6.0 * delta))


func get_pilot_position() -> Vector3:
	return global_position + get_forward() * 1.5 + Vector3(0.0, 1.2, 0.0)


func get_exit_position() -> Vector3:
	var right := global_basis.x.normalized()
	right.y = 0.0
	right = right.normalized()
	var fwd := get_forward()
	fwd.y = 0.0
	fwd = fwd.normalized()
	var current_surface := _ground_y() - SKID_OFFSET
	var best := global_position + right * 4.6
	var best_y := current_surface + 0.25
	var best_diff := INF
	for dir in [right, -right, fwd, -fwd]:
		var cand: Vector3 = global_position + dir * 4.6
		cand.x = clampf(cand.x, -WORLD_LIMIT, WORLD_LIMIT)
		cand.z = clampf(cand.z, -WORLD_LIMIT, WORLD_LIMIT)
		var surface: float = _ground_y_at(cand.x, cand.z, global_position.y + 20.0) - SKID_OFFSET
		var diff := absf(surface - current_surface)
		if diff < best_diff:
			best_diff = diff
			best = cand
			best_y = surface + 0.25
	return Vector3(best.x, best_y, best.z)


func get_bail_position() -> Vector3:
	var right := global_basis.x.normalized()
	right.y = 0.0
	right = right.normalized()
	var spot := global_position + right * 3.2 + Vector3(0.0, 0.5, 0.0)
	spot.x = clampf(spot.x, -WORLD_LIMIT, WORLD_LIMIT)
	spot.z = clampf(spot.z, -WORLD_LIMIT, WORLD_LIMIT)
	return spot


func get_velocity() -> Vector3:
	return Vector3(_velocity_h.x, _velocity_y, _velocity_h.z)


func is_pilotless_falling() -> bool:
	return (_pilotless_falling or _pilotless_autoland) and not landed


## GTA-style bail: the pilot leaves mid-air; the empty heli keeps its momentum
## and spins down until it wrecks on the ground.
func bail_out() -> void:
	piloted = false
	_yaw_rate = 0.0
	last_bail_altitude = get_ground_clearance()
	# A low, slow bail-out is safely auto-landed by the onboard system rather
	# than spinning into the dirt. It only triggers close to the ground so a
	# high bail-out is still dangerous (and must be escaped with a chute).
	last_bail_safe = not landed and last_bail_altitude <= SAFE_BAIL_ALTITUDE and get_horizontal_speed() < 3.0
	_pilotless_autoland = last_bail_safe
	_pilotless_falling = not landed and not _pilotless_autoland
	_spin_factor = 0.0
	cancel_repair()
	if _camera != null:
		_camera.current = false


func can_exit() -> bool:
	return piloted and landed


func set_piloted(value: bool) -> void:
	piloted = value
	if _collision_shape != null:
		_collision_shape.disabled = value
	_velocity_y = 0.0
	_velocity_h = Vector3.ZERO
	_yaw_rate = 0.0
	_boosting = false
	if value:
		_cam_yaw_offset = 0.0
		_cam_pitch_offset = 0.0
		_cam_yaw_target = 0.0
		_cam_pitch_target = 0.0
		_cam_roll = 0.0
		_trauma = 0.0
		_cam_heading = _yaw
		_cam_velocity = Vector3.ZERO
		_cam_focus = global_position + Vector3(0.0, 1.5, 0.0)
		_cam_last_mouse_msec = Time.get_ticks_msec()
		_cam_snap = true
		_spin_factor = 0.0
		_pilotless_falling = false
		_pilotless_autoland = false
		cancel_repair()
		landed = global_position.y <= _ground_y() + 0.05
		_touchdown_latched = landed
	if _camera != null:
		_camera.current = value
	if not value:
		_settle_to_ground()
		landed = true
		_touchdown_latched = true
		if health <= 0.0:
			crashed = true
	_set_boost_fx(false)


func force_land() -> void:
	_velocity_y = 0.0
	_velocity_h = Vector3.ZERO
	_yaw_rate = 0.0
	_pilotless_falling = false
	_pilotless_autoland = false
	_vrs_state = 0.0
	vrs_intensity = 0.0
	_settle_to_ground()
	landed = true
	_touchdown_latched = true
	_boosting = false
	_set_boost_fx(false)


func get_save_data() -> Dictionary:
	return {
		"pos": [global_position.x, global_position.y, global_position.z],
		"yaw": _yaw,
		"health": health,
		"hover_assist": hover_assist,
		"camera_mode": camera_mode,
		"landing_light": landing_light_on,
	}


func restore(data: Dictionary) -> void:
	piloted = false
	cancel_repair()
	health = clampf(float(data.get("health", MAX_HEALTH)), 0.0, MAX_HEALTH)
	crashed = health <= 0.0
	hover_assist = bool(data.get("hover_assist", hover_assist))
	camera_mode = clampi(int(data.get("camera_mode", camera_mode)), 0, CAMERA_MODE_COUNT - 1)
	landing_light_on = bool(data.get("landing_light", landing_light_on))
	force_land()
	_apply_landing_light_visibility()
	var pos: Array = data.get("pos", [])
	if pos.size() >= 3 and _world != null:
		global_position.x = clampf(float(pos[0]), -WORLD_LIMIT, WORLD_LIMIT)
		global_position.z = clampf(float(pos[2]), -WORLD_LIMIT, WORLD_LIMIT)
		_yaw = float(data.get("yaw", 0.0))
		rotation.y = _yaw
		_settle_to_ground()
	health_changed.emit(health)


func apply_damage(amount: float) -> float:
	if health <= 0.0 or amount <= 0.0:
		return 0.0
	var dealt := minf(amount, health)
	health -= dealt
	health_changed.emit(health)
	if health <= 0.0:
		destroyed.emit()
	return dealt


func start_repair() -> bool:
	if piloted or sync_driven or repairing or health >= 99.5 or not landed:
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
		repair_finished.emit(true)


func _unhandled_input(event: InputEvent) -> void:
	if not piloted or sync_driven:
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		# Feed the damped targets only; _process eases the real orbit angles
		# toward them, so bursty mouse events cannot snap the camera.
		_cam_yaw_target -= motion.relative.x * MOUSE_SENSITIVITY
		_cam_pitch_target = clampf(_cam_pitch_target - motion.relative.y * MOUSE_SENSITIVITY, -0.9, 0.35)
		_cam_last_mouse_msec = Time.get_ticks_msec()
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key := (event as InputEventKey).keycode
		var physical := (event as InputEventKey).physical_keycode
		if physical == KEY_V or key == KEY_V:
			toggle_hover_assist()
			Sfx.play_heli_toggle(hover_assist)
		elif physical == KEY_X or key == KEY_X:
			toggle_camera_mode()
			Sfx.play_heli_toggle(camera_mode != CAMERA_MODE_CHASE)
		elif physical == KEY_L or key == KEY_L:
			toggle_landing_light()
			Sfx.play_heli_toggle(landing_light_on)


func _physics_process(delta: float) -> void:
	_update_trauma(delta)
	# Rotor spool runs on the ground too (spins down after the pilot leaves).
	# A dying heli keeps slow autorotation while it spins down. An empty
	# auto-landing heli keeps a governed spool so its flight stays controlled.
	# When sync-driven (remote pilot) the sender owns rotor_speed directly.
	var target_spool := 0.0
	if piloted:
		target_spool = 0.25 if health <= 0.0 else 1.0
	elif _pilotless_autoland:
		target_spool = AUTOLAND_SPOOL
	elif _pilotless_falling:
		target_spool = 0.12
	var spool_rate := 0.7 if piloted else 0.35
	if _pilotless_autoland:
		spool_rate = 0.9
	if not sync_driven:
		rotor_speed = move_toward(rotor_speed, target_spool, spool_rate * delta)
	_rotor_angle += ROTOR_SPIN_RATE * rotor_speed * delta
	if _main_rotor != null:
		_main_rotor.rotation.y = _rotor_angle
	if _main_rotor != null:
		_main_rotor.visible = rotor_speed < 0.62
	if _tail_rotor != null:
		_tail_rotor.rotation.x = _rotor_angle * 4.2
	_update_rotor_sound()
	_update_damage_fx()
	_update_flight_fx(delta)
	_update_ground_effect()
	_update_translational_lift()

	if repairing:
		_tick_repair(delta)

	if not piloted and not _pilotless_falling and not _pilotless_autoland:
		if crashed and _tilt != null:
			# Wrecked airframe lists on its gear.
			_tilt.rotation.z = lerpf(_tilt.rotation.z, 0.16, 1.0 - exp(-3.0 * delta))
			_tilt.rotation.x = lerpf(_tilt.rotation.x, 0.05, 1.0 - exp(-3.0 * delta))
		return

	if _world == null:
		return

	var crashing := (health <= 0.0 or _pilotless_falling) and not landed
	var autolanding := _pilotless_autoland and not landed
	var input := _read_flight_input()
	var forward_input: float = input.x
	var turn_input: float = input.y
	var lift_input: float = input.z
	if not piloted:
		forward_input = 0.0
		turn_input = 0.0
		lift_input = 0.0
	_last_forward_input = forward_input
	_last_turn_input = turn_input
	set_boost(bool(piloted and not crashing and (Input.is_action_pressed("sprint") or test_boost)))

	if crashing:
		_spin_factor = move_toward(_spin_factor, 1.0, delta * 0.8)
		var spin_rate := CRASH_SPIN_RATE if health <= 0.0 else 1.7
		_yaw += spin_rate * _spin_factor * delta
		rotation.y = _yaw
		_yaw_rate = spin_rate * _spin_factor
	elif autolanding:
		_spin_factor = move_toward(_spin_factor, 0.0, delta * 1.5)
		_yaw_rate = move_toward(_yaw_rate, 0.0, YAW_RESPONSE * delta)
		_yaw += _yaw_rate * delta
		rotation.y = _yaw
	else:
		_spin_factor = move_toward(_spin_factor, 0.0, delta * 1.5)
		var target_yaw_rate := turn_input * TURN_RATE
		_yaw_rate = move_toward(_yaw_rate, target_yaw_rate, YAW_RESPONSE * delta)
		_yaw += _yaw_rate * delta
		rotation.y = _yaw

	var forward := get_forward()
	forward.y = 0.0
	forward = forward.normalized()
	var right := global_basis.x
	right.y = 0.0
	right = right.normalized()
	var lift_scale := smoothstep(0.35, 1.0, rotor_speed)
	if crashing:
		var drift := forward * 1.5
		_velocity_h.x = move_toward(_velocity_h.x, drift.x, 6.0 * delta)
		_velocity_h.z = move_toward(_velocity_h.z, drift.z, 6.0 * delta)
		var sink := -CRASH_SINK_SPEED if health <= 0.0 else -15.0
		_velocity_y = move_toward(_velocity_y, sink, 9.0 * delta)
	elif autolanding:
		_velocity_h = _velocity_h.move_toward(Vector3.ZERO, 14.0 * delta)
		var sink_floor := get_ground_clearance() > SAFE_BAIL_ALTITUDE * 0.55
		var target_sink := -3.2 if sink_floor else -1.35
		_velocity_y = move_toward(_velocity_y, target_sink, 12.0 * delta)
	else:
		var boosting := _boosting
		var max_speed := BOOST_SPEED if boosting else FORWARD_SPEED
		if forward_input < 0.0:
			max_speed = REVERSE_SPEED
		var accel := BOOST_ACCEL if boosting else HORIZONTAL_ACCEL
		accel *= 1.0 + ETL_ACCEL_BONUS * translational_lift
		var desired := forward * forward_input * max_speed
		# Keep the full velocity vector so the heli naturally coasts a little
		# through turns instead of snapping to the new heading.
		_velocity_h.x = move_toward(_velocity_h.x, desired.x, accel * delta)
		_velocity_h.z = move_toward(_velocity_h.z, desired.z, accel * delta)
		if absf(forward_input) < 0.02:
			var drag_rate := HOVER_BRAKE_ACCEL if hover_assist else IDLE_DRAG_ACCEL
			_velocity_h = _velocity_h.move_toward(Vector3.ZERO, drag_rate * delta)
		if hover_assist and absf(forward_input) < 0.02 and absf(turn_input) < 0.02 and get_horizontal_speed() < HOVER_ASSIST_DESCENT_CAP + 1.2:
			_velocity_h = _velocity_h.move_toward(Vector3.ZERO, HOVER_LATERAL_DAMP * delta * 6.0)

		var lift_bonus := 1.0 + GROUND_EFFECT_LIFT_BONUS * ground_effect_strength + ETL_LIFT_BONUS * translational_lift
		_update_vrs(delta, forward_input, crashing)
		var target_vy := 0.0
		if lift_input > 0.0:
			target_vy = lift_input * CLIMB_SPEED * lift_scale * lift_bonus
		elif lift_input < 0.0:
			# Ground effect cushions a descent (it must never speed the sink up).
			target_vy = lift_input * DESCEND_SPEED * lift_scale * clampf(1.0 - GROUND_EFFECT_LIFT_BONUS * ground_effect_strength, 0.85, 1.0)
		if hover_assist and lift_input == 0.0:
			target_vy = 0.0
		target_vy = clampf(target_vy * (1.0 - 0.45 * vrs_intensity), -DESCEND_SPEED * 1.15, CLIMB_SPEED * 1.2)
		_velocity_y = move_toward(_velocity_y, target_vy, VERTICAL_ACCEL * delta)
		if _vrs_active:
			_velocity_y = move_toward(_velocity_y, -9.0, 10.0 * delta)

	global_position += Vector3(_velocity_h.x, _velocity_y, _velocity_h.z) * delta
	global_position.x = clampf(global_position.x, -WORLD_LIMIT, WORLD_LIMIT)
	global_position.z = clampf(global_position.z, -WORLD_LIMIT, WORLD_LIMIT)

	var ground_y := _ground_y()
	if global_position.y <= ground_y:
		global_position.y = ground_y
		if _velocity_y < 0.0:
			_velocity_y = 0.0
	elif global_position.y > ground_y + MAX_ALTITUDE:
		global_position.y = ground_y + MAX_ALTITUDE
		if _velocity_y > 0.0:
			_velocity_y = 0.0

	var flat_speed := Vector2(_velocity_h.x, _velocity_h.z).length()
	var was_airborne := not _touchdown_latched or (global_position.y > ground_y + 0.05 or flat_speed >= 2.5 or absf(_velocity_y) >= 0.5)
	landed = global_position.y <= ground_y + 0.05 and flat_speed < 2.5 and absf(_velocity_y) < 0.5
	if landed and was_airborne and not _touchdown_latched:
		last_touchdown_speed = absf(_velocity_y)
		touchdown.emit(last_touchdown_speed)
		_touchdown_latched = true
	elif not landed:
		_touchdown_latched = false
	if crashing and landed and not crashed:
		crashed = true
		_spin_factor = 0.0
		if _pilotless_falling:
			_pilotless_falling = false
			health = 0.0
			health_changed.emit(health)
		crash_landed.emit()
	elif autolanding and landed:
		_pilotless_autoland = false
		_spin_factor = 0.0
		pilotless_autoland_landed.emit()
		_velocity_h = Vector3.ZERO
		_velocity_y = 0.0
		_settle_to_ground()

	if _tilt != null:
		var target_pitch := 0.0
		var target_roll := 0.0
		if crashing:
			if health <= 0.0:
				target_pitch = -0.5
				target_roll = 0.95
			else:
				target_pitch = -0.35
				target_roll = 0.7
		elif autolanding:
			target_pitch = _velocity_y * 0.02
			target_roll = clampf(-_yaw_rate * 0.10, -0.12, 0.12)
		elif crashed:
			target_pitch = 0.05
			target_roll = 0.16
		else:
			var speed_ratio := clampf(Vector2(_velocity_h.x, _velocity_h.z).dot(Vector2(forward.x, forward.z)) / FORWARD_SPEED, -0.4, 1.6)
			target_pitch = -speed_ratio * 0.17
			target_roll = -turn_input * 0.22
			if _vrs_active:
				target_pitch += 0.10
				target_roll += sin(_fx_time * 7.3) * 0.12 * vrs_intensity
		var blend := 1.0 - exp(-6.0 * delta)
		_tilt.rotation.x = lerpf(_tilt.rotation.x, target_pitch, blend)
		_tilt.rotation.z = lerpf(_tilt.rotation.z, target_roll, blend)


## Continuous steady rotor loop: it never cuts out mid-flight, never swells
## on a fly-by cycle and only follows the spool smoothly. Airspeed adds just
## a gentle, damped resonance on top so cruise feels faster than hover.
func _update_rotor_sound() -> void:
	if _rotor_sound == null:
		return
	if rotor_speed > 0.02:
		if not _rotor_sound.playing:
			_rotor_sound.play()
		var speed := Vector2(_velocity_h.x, _velocity_h.z).length()
		var speed_ratio := clampf(speed / maxf(BOOST_SPEED, 1.0), 0.0, 1.0)
		var target_volume := lerpf(-9.0, -3.0, rotor_speed) + speed_ratio * 0.8
		var target_pitch := (0.78 + 0.5 * rotor_speed) * lerpf(1.0, 1.07, speed_ratio)
		_rotor_sound.volume_db = lerpf(_rotor_sound.volume_db, target_volume, 0.08)
		_rotor_sound.pitch_scale = lerpf(_rotor_sound.pitch_scale, target_pitch, 0.08)
	elif _rotor_sound.playing:
		_rotor_sound.stop()


func _update_damage_fx() -> void:
	if _smoke != null:
		_smoke.emitting = crashed or health < 68.0
	if _fire != null:
		_fire.emitting = crashed or health < 32.0


func _process(delta: float) -> void:
	if not piloted or _camera == null:
		return
	# GTA/COD-style chase camera. Every layer the old camera set directly
	# (mouse orbit, heli heading, look target, orientation) is now a
	# framerate-independent damped value, and the camera position rides a
	# critically damped spring with real velocity — so a mouse whip while
	# moving can only swing the camera smoothly, never snap or judder it.
	var frame_delta := clampf(delta, 0.0, 0.05)
	var interp := get_global_transform_interpolated()
	var heli_pos: Vector3 = interp.origin
	var interp_forward := -interp.basis.z
	interp_forward.y = 0.0
	var heli_heading := _yaw
	if interp_forward.length_squared() > 0.001:
		interp_forward = interp_forward.normalized()
		heli_heading = atan2(-interp_forward.x, -interp_forward.z)

	var velocity := get_velocity()
	var speed := Vector2(velocity.x, velocity.z).length()

	# GTA-style gentle recentering: after the mouse rests while moving fast,
	# ease the orbit back behind the nose instead of staying crossed up.
	if speed > 12.0 and Time.get_ticks_msec() - _cam_last_mouse_msec > CAMERA_CENTER_DELAY_MSEC:
		_cam_yaw_target = wrapf(_cam_yaw_target, -PI, PI)
		_cam_yaw_target = lerp_angle(_cam_yaw_target, 0.0, 1.0 - exp(-CAMERA_CENTER_RATE * frame_delta))
		_cam_pitch_target = lerpf(_cam_pitch_target, 0.0, 1.0 - exp(-0.35 * frame_delta))

	# Damped mouse orbit, then a damped absolute heading (physics-interpolated
	# heli heading + orbit). Nothing here reads the raw physics yaw.
	_cam_yaw_offset = _damp_angle(_cam_yaw_offset, _cam_yaw_target, CAMERA_YAW_RATE, frame_delta)
	_cam_pitch_offset = lerpf(_cam_pitch_offset, _cam_pitch_target, 1.0 - exp(-CAMERA_PITCH_RATE * frame_delta))
	var target_heading := heli_heading + _cam_yaw_offset
	if _cam_snap:
		_cam_heading = target_heading
	else:
		_cam_heading = _damp_angle(_cam_heading, target_heading, CAMERA_HEADING_RATE, frame_delta)
	var behind := Basis(Vector3.UP, _cam_heading) * Basis(Vector3.RIGHT, _cam_pitch_offset) * Vector3(0.0, 0.0, 1.0)

	# Look-ahead: the focus point leads the velocity so the view stays ahead
	# of the motion at speed instead of swimming behind the heli.
	var lookahead: Vector3 = velocity * CAMERA_LOOKAHEAD_TIME
	if lookahead.length() > CAMERA_LOOKAHEAD_MAX:
		lookahead = lookahead.normalized() * CAMERA_LOOKAHEAD_MAX
	var focus_target := heli_pos + Vector3(0.0, 1.5, 0.0) + lookahead

	var mode_distance: float = CAMERA_DISTANCE_BY_MODE[camera_mode]
	var mode_height: float = CAMERA_HEIGHT_BY_MODE[camera_mode]
	var cam_distance := mode_distance + clampf(speed / BOOST_SPEED, 0.0, 1.0) * 2.5
	var desired := heli_pos + behind * cam_distance + Vector3(0.0, mode_height, 0.0)

	var snapped := _cam_snap
	if snapped:
		_cam_anchor = desired
		_cam_velocity = Vector3.ZERO
		_cam_focus = focus_target
		_cam_snap = false
	else:
		_cam_focus = _cam_focus.lerp(focus_target, 1.0 - exp(-CAMERA_FOCUS_RATE * frame_delta))
		# Critically damped spring, substepped so it stays stable at low fps.
		var steps := maxi(1, int(ceil(frame_delta / (1.0 / 120.0))))
		var step := frame_delta / float(steps)
		for i in steps:
			var accel: Vector3 = (desired - _cam_anchor) * CAMERA_SPRING_STIFFNESS - _cam_velocity * CAMERA_SPRING_DAMPING
			_cam_velocity += accel * step
			_cam_anchor += _cam_velocity * step
		if _cam_velocity.length() > 90.0:
			_cam_velocity = _cam_velocity.normalized() * 90.0
		_clamp_camera_position()

	# The camera stays perfectly steady in climb, descent and acceleration:
	# no positional shake and no banking roll are ever applied on top of the
	# follow, so vertical/speed changes cannot wobble the horizon. Hard
	# touchdown trauma is kept as state only (toast/damage already report it).
	_camera.global_position = _cam_anchor
	# Orientation by slerp toward the smoothed focus — never a raw look_at
	# at the physics-stepped heli transform (that was the visible shake).
	var to_focus := _cam_focus - _cam_anchor
	if to_focus.length_squared() > 0.04:
		var desired_basis := Basis.looking_at(to_focus.normalized(), Vector3.UP)
		if snapped:
			_camera.global_basis = desired_basis
		else:
			var w := 1.0 - exp(-CAMERA_ROT_RATE * frame_delta)
			_camera.global_basis = _camera.global_basis.slerp(desired_basis, w).orthonormalized()

	# Soft speed FOV kick, COD-style; damped like everything else.
	var mode_fov: float = CAMERA_FOV_BY_MODE[camera_mode]
	var mode_boost_fov: float = CAMERA_BOOST_FOV_BY_MODE[camera_mode]
	var target_fov := mode_fov + clampf(speed / BOOST_SPEED, 0.0, 1.0) * (mode_boost_fov - mode_fov)
	_camera.fov = lerpf(_camera.fov, target_fov, 1.0 - exp(-4.0 * frame_delta))


func _damp_angle(current: float, target: float, rate: float, delta: float) -> float:
	var diff := wrapf(target - current, -PI, PI)
	return current + diff * (1.0 - exp(-rate * delta))


## Spring-arm collision (GTA/COD pattern): if terrain or a structure cuts the
## focus-to-camera segment, pull the camera in instantly along it and kill the
## outward spring velocity; the spring eases it back out when the way clears.
func _clamp_camera_position() -> void:
	var to_cam := _cam_anchor - _cam_focus
	var dist := to_cam.length()
	if dist < 0.5:
		return
	var exclude: Array[RID] = []
	if _collider_body != null:
		exclude.append(_collider_body.get_rid())
	var query := PhysicsRayQueryParameters3D.create(_cam_focus, _cam_anchor, 9, exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_keep_camera_above_ground()
		return
	var hit_pos: Vector3 = hit["position"]
	var dir := to_cam / dist
	var clamped_len := maxf(_cam_focus.distance_to(hit_pos) - 0.6, 1.2)
	_cam_anchor = _cam_focus + dir * clamped_len
	var outward := _cam_velocity.dot(dir)
	if outward > 0.0:
		_cam_velocity -= dir * outward
	_keep_camera_above_ground()


func _keep_camera_above_ground() -> void:
	if _world == null:
		return
	var ground: float = _world.height_at(_cam_anchor.x, _cam_anchor.z) + 1.4
	if _cam_anchor.y < ground:
		_cam_anchor.y = ground
		if _cam_velocity.y < 0.0:
			_cam_velocity.y = 0.0


func _read_flight_input() -> Vector3:
	var fwd := 0.0
	if Input.is_action_pressed("move_forward"):
		fwd += 1.0
	if Input.is_action_pressed("move_back"):
		fwd -= 1.0
	var turn := 0.0
	if Input.is_action_pressed("move_left"):
		turn += 1.0
	if Input.is_action_pressed("move_right"):
		turn -= 1.0
	var lift := 0.0
	if Input.is_action_pressed("jump"):
		lift += 1.0
	if Input.is_action_pressed("heli_descend") or Input.is_physical_key_pressed(KEY_CTRL):
		lift -= 1.0
	# The camera-relative soldier actions can stick after a mount; only add them
	# while truly held, which is exactly what is_action_pressed reports.
	return Vector3(
		clampf(fwd + test_forward, -1.0, 1.0),
		clampf(turn + test_turn, -1.0, 1.0),
		clampf(lift + test_lift, -1.0, 1.0)
	)


func _ground_y() -> float:
	if _world == null:
		return global_position.y
	return _ground_y_at(global_position.x, global_position.z, global_position.y + 30.0)


## Landing surface height for the heli origin at (x, z): terrain height, or a
## structure top (base roof/patio, warehouse floor, wall top, mesa/mountain
## top) found by a downward raycast when it stands above the terrain.
func _ground_y_at(x: float, z: float, from_y: float) -> float:
	if _world == null:
		return from_y
	var terrain_h: float = _world.height_at(x, z) + SKID_OFFSET
	var origin := Vector3(x, from_y, z)
	var exclude: Array[RID] = []
	if _collider_body != null:
		exclude.append(_collider_body.get_rid())
	var query := PhysicsRayQueryParameters3D.create(origin, origin + Vector3(0.0, -130.0, 0.0), 9, exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var surface_y: float = float((hit["position"] as Vector3).y) + SKID_OFFSET
		if surface_y > terrain_h + 0.2:
			return surface_y
	return terrain_h


func _settle_to_ground() -> void:
	global_position.y = _ground_y()


func _default_pad_yaw() -> float:
	# Nose toward the camp centre so the parked heli faces the player spawn.
	var to_center := Vector2(-pad_position.x, -pad_position.z)
	if to_center.length_squared() < 0.01:
		return 0.0
	return atan2(-to_center.x, -to_center.y)


func _find_pad_position() -> Vector3:
	if _world == null:
		return PAD_CENTER
	var candidates: Array[Vector3] = []
	candidates.append(PAD_CENTER)
	var rings := [6.0, 12.0, 20.0, 28.0, 36.0, PAD_SEARCH_RADIUS]
	for r_idx in rings.size():
		var ring_radius: float = float(rings[r_idx])
		var steps := 12
		for i in steps:
			var ang: float = TAU * float(i) / float(steps) + ring_radius * 0.11
			candidates.append(PAD_CENTER + Vector3(cos(ang) * ring_radius, 0.0, sin(ang) * ring_radius))
	for candidate in candidates:
		if _is_pad_clear(candidate):
			return Vector3(candidate.x, _world.height_at(candidate.x, candidate.z) + SKID_OFFSET, candidate.z)
	return Vector3(PAD_CENTER.x, _world.height_at(PAD_CENTER.x, PAD_CENTER.z) + SKID_OFFSET, PAD_CENTER.z)


func _is_pad_clear(candidate: Vector3) -> bool:
	if absf(candidate.x) > WORLD_LIMIT or absf(candidate.z) > WORLD_LIMIT:
		return false
	var center_h: float = _world.height_at(candidate.x, candidate.z)
	for offset in [Vector3(9, 0, 0), Vector3(-9, 0, 0), Vector3(0, 0, 9), Vector3(0, 0, -9), Vector3(6.5, 0, 6.5), Vector3(-6.5, 0, -6.5)]:
		if absf(_world.height_at(candidate.x + offset.x, candidate.z + offset.z) - center_h) > 1.6:
			return false
	for entry in _world.trees:
		if String(entry.get("state", "")) != "standing":
			continue
		var tree_pos: Vector3 = entry["pos"]
		if Vector2(tree_pos.x - candidate.x, tree_pos.z - candidate.z).length() < 14.0:
			return false
	for rock in _world.rock_obstacles:
		var rock_pos := Vector2(float(rock["x"]), float(rock["z"]))
		if rock_pos.distance_to(Vector2(candidate.x, candidate.z)) < 14.0 + float(rock.get("r", 2.0)):
			return false
	return true


