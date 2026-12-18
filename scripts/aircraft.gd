class_name EnemyAircraft
extends Node3D
## Procedural propeller fighter with standard FOV spotting, aerodynamic banked turns, and axial cannon fire.

signal enemy_fire(origin: Vector3, forward_dir: Vector3, target_type: String, distance: float)
signal shot_down(position: Vector3, velocity: Vector3)

enum FlightMode { PATROL, PURSUE, RECOVER }

const MAX_HEALTH: float = 100.0
const SIGHT_RANGE: float = 215.0
const SIGHT_FOV_COS: float = 0.50       # 120-degree standard forward field-of-view cone (+/- 60 deg)
const MIN_ATTACK_DIST: float = 48.0
const FIRE_MAX_RANGE: float = 165.0
const FIRE_BORE_COS: float = 0.94       # Strict forward longitudinal firing cone (~19 deg, no sideways fire)
const MAX_LAT_G: float = 2.65
const POINTS := [
	[320.0, 24.0, 62.0],
	[220.0, 16.0, 44.0],
	[120.0, 12.0, 24.0],
	[35.0, 11.0, 13.5],
	[-25.0, 11.0, 12.5],
	[-105.0, 18.0, 21.0],
	[-205.0, 65.0, 42.0],
	[-230.0, 195.0, 58.0],
	[-85.0, 315.0, 65.0],
	[120.0, 310.0, 66.0],
	[285.0, 190.0, 66.0],
	[345.0, 72.0, 65.0],
]

var alive: bool = true
var dying: bool = false
var speed: float = 44.0
var _speed_bias: float = 0.0
var health: float = MAX_HEALTH
var forward: Vector3 = Vector3(0.0, 0.0, -1.0)

var _world: DesertWorld
var _player: DesertSoldier
var _heli = null
var _tank = null
var _fx: GameFx
var _gun_position := Vector3(0.0, 1.15, 0.0)
var _curve: Curve3D
var _distance: float = 0.0
var _time: float = 0.0
var _phase: float = 0.0
var _roll: float = 0.0
var _damage_roll_bias: float = 0.0
var _vel_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _flight_mode: FlightMode = FlightMode.PATROL
var _tracked_type: String = ""
var _tracked_pos: Vector3 = Vector3.ZERO
var _recover_timer: float = 0.0
var _recover_dir: Vector3 = Vector3(0.0, 0.25, -1.0)
var _sight_lost_timer: float = 0.0
var _flyby_cooldown: float = 0.0
var _prev_listener_dist: float = 999.0
var _fire_timer: float = 2.5
var _trail_timer: float = 0.0
var _death_timer: float = 0.0
var _death_vel: Vector3 = Vector3.ZERO
var _death_spin: Vector3 = Vector3.ZERO
var _strobe: MeshInstance3D
var _prop: Node3D
var _muzzle: Node3D
var _exhaust: Node3D
var _body_mat: StandardMaterial3D
var _wing_mat: StandardMaterial3D


func setup(world: DesertWorld, player: DesertSoldier, bearing: float, start_fraction: float, fx: GameFx = null, heli_ref = null) -> void:
	_world = world
	_player = player
	_heli = heli_ref
	_fx = fx
	_build_curve(bearing)
	var length := _curve.get_baked_length()
	_distance = length * start_fraction
	_phase = bearing
	_sync_initial_transform()
	_speed_bias = randf_range(-6.0, 8.0)
	_fire_timer = randf_range(1.2, 6.0)


func set_tank_ref(tank_ref) -> void:
	_tank = tank_ref


func _ready() -> void:
	_build_model()
	set_process(true)


func _build_curve(bearing: float) -> void:
	_curve = Curve3D.new()
	var pts: Array[Vector3] = []
	var cb := cos(bearing)
	var sb := sin(bearing)
	for entry in POINTS:
		var lx: float = entry[0]
		var lz: float = entry[1]
		var altitude: float = entry[2]
		pts.append(Vector3(lx * cb - lz * sb, altitude, lx * sb + lz * cb))

	var n := pts.size()
	for i in n:
		var p_prev := pts[(i - 1 + n) % n]
		var p_cur := pts[i]
		var p_next := pts[(i + 1) % n]
		var tangent := p_next - p_prev
		var dir := tangent.normalized() if tangent.length_squared() > 0.001 else Vector3.FORWARD
		var d_prev := p_cur.distance_to(p_prev)
		var d_next := p_next.distance_to(p_cur)
		# Centripetal chord-proportional handles prevent sharp kinks and overshoot loops over the turret.
		var in_handle := -dir * minf(d_prev * 0.28, 32.0)
		var out_handle := dir * minf(d_next * 0.28, 32.0)
		_curve.add_point(p_cur, in_handle, out_handle)

	_curve.closed = true
	_curve.bake_interval = 0.75


func _sync_initial_transform() -> void:
	if _curve == null:
		return
	var length := _curve.get_baked_length()
	var pos := _curve.sample_baked(_distance)
	var ahead := _curve.sample_baked(fposmod(_distance + 4.0, length))
	var heading := (ahead - pos).normalized()
	global_position = pos
	if heading.length_squared() > 0.01 and absf(heading.dot(Vector3.UP)) < 0.98:
		look_at(pos + heading, Vector3.UP)
	_vel_dir = -global_transform.basis.z
	forward = _vel_dir
	_flight_mode = FlightMode.PATROL
	_recover_timer = 0.0
	_sight_lost_timer = 0.0
	_prev_listener_dist = 999.0


func _build_model() -> void:
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color.html("#6d7683")
	_body_mat.metallic = 0.55
	_body_mat.roughness = 0.48
	_body_mat.emission_enabled = true
	_body_mat.emission = Color.html("#0d1119")
	_body_mat.emission_energy_multiplier = 0.4

	_wing_mat = StandardMaterial3D.new()
	_wing_mat.albedo_color = Color.html("#707763")
	_wing_mat.metallic = 0.34
	_wing_mat.roughness = 0.56

	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color.html("#2b2f34")
	dark.metallic = 0.7
	dark.roughness = 0.4

	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color.html("#9fc4d8")
	glass.metallic = 0.85
	glass.roughness = 0.12

	var fuselage := CapsuleMesh.new()
	fuselage.radius = 0.33
	fuselage.height = 2.5
	fuselage.radial_segments = 14
	fuselage.rings = 6
	fuselage.material = _body_mat
	var body := MeshInstance3D.new()
	body.mesh = fuselage
	body.rotation.x = PI * 0.5
	add_child(body)

	var nose_mesh := CylinderMesh.new()
	nose_mesh.top_radius = 0.0
	nose_mesh.bottom_radius = 0.33
	nose_mesh.height = 0.85
	nose_mesh.radial_segments = 14
	nose_mesh.material = _body_mat
	var nose := MeshInstance3D.new()
	nose.mesh = nose_mesh
	nose.rotation.x = -PI * 0.5
	nose.position = Vector3(0.0, 0.0, -1.5)
	add_child(nose)

	var wing_mesh := BoxMesh.new()
	wing_mesh.size = Vector3(7.0, 0.09, 1.25)
	wing_mesh.material = _wing_mat
	var wing := MeshInstance3D.new()
	wing.mesh = wing_mesh
	wing.position = Vector3(0.0, -0.02, 0.05)
	add_child(wing)

	var tip_mark := StandardMaterial3D.new()
	tip_mark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tip_mark.albedo_color = Color.html("#b83a2a")
	var tip_mark_mesh := BoxMesh.new()
	tip_mark_mesh.size = Vector3(0.55, 0.095, 0.52)
	tip_mark_mesh.material = tip_mark
	for wx in [-3.1, 3.1]:
		var tm := MeshInstance3D.new()
		tm.mesh = tip_mark_mesh
		tm.position = Vector3(wx, 0.0, 0.02)
		add_child(tm)

	var tail_mesh := BoxMesh.new()
	tail_mesh.size = Vector3(2.5, 0.07, 0.75)
	tail_mesh.material = _wing_mat
	var tail := MeshInstance3D.new()
	tail.mesh = tail_mesh
	tail.position = Vector3(0.0, 0.02, 1.2)
	add_child(tail)

	var fin_mesh := BoxMesh.new()
	fin_mesh.size = Vector3(0.08, 0.95, 0.85)
	fin_mesh.material = _wing_mat
	var fin := MeshInstance3D.new()
	fin.mesh = fin_mesh
	fin.position = Vector3(0.0, 0.45, 1.15)
	add_child(fin)

	var canopy_mesh := SphereMesh.new()
	canopy_mesh.radius = 0.3
	canopy_mesh.height = 0.6
	canopy_mesh.radial_segments = 14
	canopy_mesh.rings = 6
	canopy_mesh.material = glass
	var canopy := MeshInstance3D.new()
	canopy.mesh = canopy_mesh
	canopy.scale = Vector3(0.8, 0.6, 1.5)
	canopy.position = Vector3(0.0, 0.27, -0.25)
	add_child(canopy)

	var tip_mat_red := StandardMaterial3D.new()
	tip_mat_red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tip_mat_red.albedo_color = Color(1.0, 0.15, 0.1)
	var tip_mat_green := StandardMaterial3D.new()
	tip_mat_green.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tip_mat_green.albedo_color = Color(0.15, 1.0, 0.45)

	var tip_mesh := SphereMesh.new()
	tip_mesh.radius = 0.075
	tip_mesh.height = 0.15
	tip_mesh.radial_segments = 8
	tip_mesh.rings = 4

	var left_light := MeshInstance3D.new()
	left_light.mesh = tip_mesh
	left_light.material_override = tip_mat_red
	left_light.position = Vector3(3.45, 0.02, 0.05)
	add_child(left_light)

	var right_light := MeshInstance3D.new()
	right_light.mesh = tip_mesh
	right_light.material_override = tip_mat_green
	right_light.position = Vector3(-3.45, 0.02, 0.05)
	add_child(right_light)

	_strobe = MeshInstance3D.new()
	_strobe.mesh = tip_mesh
	var strobe_mat := StandardMaterial3D.new()
	strobe_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	strobe_mat.albedo_color = Color(1, 1, 1)
	strobe_mat.emission_enabled = true
	strobe_mat.emission = Color(1, 1, 1)
	strobe_mat.emission_energy_multiplier = 8.0
	_strobe.material_override = strobe_mat
	_strobe.position = Vector3(0.0, 0.95, 1.15)
	add_child(_strobe)

	_prop = Node3D.new()
	_prop.position = Vector3(0.0, 0.0, -1.98)
	add_child(_prop)
	var blade_mesh := BoxMesh.new()
	blade_mesh.size = Vector3(0.08, 1.25, 0.04)
	blade_mesh.material = dark
	for i in 2:
		var blade := MeshInstance3D.new()
		blade.mesh = blade_mesh
		blade.rotation.z = float(i) * PI * 0.5
		_prop.add_child(blade)

	var spinner_mesh := CylinderMesh.new()
	spinner_mesh.top_radius = 0.0
	spinner_mesh.bottom_radius = 0.11
	spinner_mesh.height = 0.3
	spinner_mesh.radial_segments = 10
	spinner_mesh.material = dark
	var spinner := MeshInstance3D.new()
	spinner.mesh = spinner_mesh
	spinner.rotation.x = -PI * 0.5
	spinner.position = Vector3(0.0, 0.0, -0.14)
	_prop.add_child(spinner)

	_muzzle = Node3D.new()
	_muzzle.position = Vector3(0.0, -0.02, -2.1)
	add_child(_muzzle)

	_exhaust = Node3D.new()
	_exhaust.position = Vector3(0.0, 0.04, 1.15)
	add_child(_exhaust)


func _physics_process(delta: float) -> void:
	if not alive:
		return

	if dying:
		_death_timer -= delta
		_death_vel.y -= 9.5 * delta
		global_position += _death_vel * delta
		rotate_object_local(Vector3.FORWARD, _death_spin.z * delta)
		rotate_object_local(Vector3.RIGHT, _death_spin.x * delta)
		if _fx != null:
			_trail_timer -= delta
			if _trail_timer <= 0.0:
				_trail_timer = 0.045
				_fx.spawn_trail_puff(_exhaust.global_position, Vector3(0.0, 1.2, 0.0), 1.4, Color.html("#362c26"), 1.6, 0.58)
				if randf() < 0.55:
					_fx.spawn_flash(_exhaust.global_position, 0.65, Color.html("#ff822e"))
		var floor_y := _world.height_at(global_position.x, global_position.z) + 1.2 if _world != null else 1.2
		if _death_timer <= 0.0 or global_position.y <= floor_y:
			_explode_now()
		return

	if _curve == null:
		return

	_time += delta
	_flyby_cooldown = maxf(0.0, _flyby_cooldown - delta)

	var listener_pos := _player.global_position if (_player != null and _player.alive and _player.active) else _gun_position
	var listener_dist := global_position.distance_to(listener_pos)
	if listener_dist < 76.0 and _prev_listener_dist >= 76.0 and _flyby_cooldown <= 0.0:
		_flyby_cooldown = 7.5
		Sfx.play_plane_flyby(global_position)
	_prev_listener_dist = listener_dist

	_update_perception(delta)

	var length := _curve.get_baked_length()
	var target_dist := 140.0
	var desired := _vel_dir

	match _flight_mode:
		FlightMode.RECOVER:
			_recover_timer -= delta
			desired = _recover_dir
			if _recover_timer <= 0.0 and global_position.y >= _compute_safe_altitude(global_position) + 20.0:
				_flight_mode = FlightMode.PATROL
				_distance = _curve.get_closest_offset(global_position)
		FlightMode.PURSUE:
			var to_tgt := _tracked_pos - global_position
			target_dist = to_tgt.length()
			if target_dist < MIN_ATTACK_DIST or (target_dist < 85.0 and forward.dot(to_tgt / maxf(target_dist, 0.01)) < 0.08):
				_enter_recover()
				desired = _recover_dir
			else:
				# Steer smoothly directly along dive-attack line toward tracked target, flaring gently near pull-up.
				var flare_y := 0.8 if target_dist < 65.0 else 0.0
				var aim_point := _tracked_pos + Vector3(0.0, flare_y, 0.0)
				desired = (aim_point - global_position).normalized()
		FlightMode.PATROL:
			var nearest_off := _curve.get_closest_offset(global_position)
			var delta_off := fposmod(nearest_off - _distance + length, length)
			if delta_off < length * 0.45:
				_distance = nearest_off
			_distance = fposmod(_distance + speed * delta, length)
			var lookahead := _curve.sample_baked(fposmod(_distance + 28.0, length))
			target_dist = global_position.distance_to(lookahead)
			desired = (lookahead - global_position).normalized()

	if desired.length_squared() < 0.01:
		desired = _vel_dir

	# Airspeed energy exchange: accelerates gently in dives, bleeds airspeed slightly in climbs.
	var base_cruise := 45.0 + _speed_bias + sin(_time * 0.11 + _phase) * 4.0
	var target_speed := clampf(base_cruise - _vel_dir.y * 14.0, 38.0, 58.0)
	speed = lerpf(speed, target_speed, 1.0 - exp(-1.2 * delta))

	# Clamp desired pitch angle (-26 deg dive to +28 deg climb) & enforce terrain/mesa floor clearance.
	var ahead_probe := global_position + _vel_dir * 32.0
	var floor_alt := maxf(_compute_safe_altitude(global_position) + 7.5, _compute_safe_altitude(ahead_probe) + 9.5)
	if global_position.y < floor_alt:
		desired.y = maxf(desired.y, clampf((floor_alt - global_position.y) * 0.085, 0.08, 0.45))

	var min_pitch_sin := -0.44
	var max_pitch_sin := 0.47
	if desired.y < min_pitch_sin:
		var flat_d := Vector2(desired.x, desired.z)
		var scale_d := sqrt(1.0 - min_pitch_sin * min_pitch_sin) / maxf(flat_d.length(), 0.001)
		desired = Vector3(flat_d.x * scale_d, min_pitch_sin, flat_d.y * scale_d)
	elif desired.y > max_pitch_sin:
		var flat_u := Vector2(desired.x, desired.z)
		var scale_u := sqrt(1.0 - max_pitch_sin * max_pitch_sin) / maxf(flat_u.length(), 0.001)
		desired = Vector3(flat_u.x * scale_u, max_pitch_sin, flat_u.y * scale_u)
	desired = desired.normalized()

	# Physical load-factor-limited turn rate: omega = (g * n_max) / v, scaled softly when close.
	var omega_max := (MAX_LAT_G * 9.81) / maxf(speed, 30.0)
	if _flight_mode == FlightMode.PURSUE:
		omega_max *= clampf((target_dist - 38.0) / 115.0, 0.28, 0.90)
	elif _flight_mode == FlightMode.RECOVER:
		omega_max *= 0.62

	var prev_dir := _vel_dir
	var ang := acos(clampf(_vel_dir.dot(desired), -1.0, 1.0))
	if ang > 0.0005:
		var step_frac := minf(1.0, (omega_max * delta) / ang)
		var rot_axis := _vel_dir.cross(desired)
		if rot_axis.length_squared() > 0.00001:
			_vel_dir = _vel_dir.rotated(rot_axis.normalized(), ang * step_frac).normalized()
		else:
			_vel_dir = desired

	global_position += _vel_dir * speed * delta
	var min_y := _compute_safe_altitude(global_position) + 4.5
	if global_position.y < min_y:
		global_position.y = min_y
		if _vel_dir.y < 0.04:
			_vel_dir = Vector3(_vel_dir.x, 0.04, _vel_dir.z).normalized()

	if absf(_vel_dir.dot(Vector3.UP)) < 0.985:
		look_at(global_position + _vel_dir, Vector3.UP)
	forward = -global_transform.basis.z

	# Coordinated aerodynamic bank angle computed from lateral turn acceleration projected onto wing axis.
	var turn_vec := (_vel_dir - prev_dir) / maxf(delta, 0.001)
	var wing_right := _vel_dir.cross(Vector3.UP)
	var lat_accel := 0.0
	if wing_right.length_squared() > 0.001:
		lat_accel = turn_vec.dot(wing_right.normalized()) * speed
	var bank := clampf(atan(lat_accel / 9.81), -1.05, 1.05)
	_roll = lerpf(_roll, -bank + _damage_roll_bias, 1.0 - exp(-3.5 * delta))
	rotate_object_local(Vector3(0.0, 0.0, 1.0), _roll)

	if _fx != null:
		_trail_timer -= delta
		if _trail_timer <= 0.0:
			if health < 40.0:
				_trail_timer = 0.055
				_fx.spawn_trail_puff(_exhaust.global_position, forward * 1.2 + Vector3(0.0, 0.9, 0.0), 1.3, Color.html("#3d342e"), 1.6, 0.5)
			elif health < 75.0:
				_trail_timer = 0.075
				_fx.spawn_trail_puff(_exhaust.global_position, forward * 1.0 + Vector3(0.0, 0.6, 0.0), 1.0, Color.html("#8c8376"), 1.5, 0.36)
			else:
				_trail_timer = 0.11
				_fx.spawn_trail_puff(_exhaust.global_position, forward * 0.8 + Vector3(0.0, 0.25, 0.0), 0.75, Color.html("#ded7cc"), 1.4, 0.22)

	_update_weapons(delta)


func _compute_safe_altitude(p: Vector3) -> float:
	var alt := _world.height_at(p.x, p.z) if _world != null else 0.0
	if _world != null:
		for mesa in _world.mesa_colliders:
			var mx: float = mesa["x"]
			var mz: float = mesa["z"]
			var mr: float = mesa["r"]
			if Vector2(p.x - mx, p.z - mz).length() < mr + 4.0:
				alt = maxf(alt, float(mesa["top"]) + 1.5)
	return alt


func _enter_recover() -> void:
	_flight_mode = FlightMode.RECOVER
	_recover_timer = 4.2
	var flat := Vector3(_vel_dir.x, 0.0, _vel_dir.z)
	if flat.length_squared() < 0.01:
		flat = Vector3(0.0, 0.0, -1.0)
	flat = flat.normalized()
	_recover_dir = Vector3(flat.x, 0.30, flat.z).normalized()


func _update_perception(delta: float) -> void:
	if _flight_mode == FlightMode.RECOVER or _player == null or _world == null:
		return

	var spotted_type := ""
	var spotted_pos := Vector3.ZERO
	if _player.active and _player.alive:
		var ppos := _player.global_position + Vector3(0.0, 1.0, 0.0)
		var to_p := ppos - global_position
		var dp := to_p.length()
		if dp >= MIN_ATTACK_DIST and dp <= SIGHT_RANGE and forward.dot(to_p / maxf(dp, 0.01)) >= SIGHT_FOV_COS:
			if _has_line_of_sight(global_position, ppos):
				spotted_type = "player"
				spotted_pos = ppos
	if spotted_type == "" and _heli != null and bool(_heli.piloted) and _player.alive:
		var hpos: Vector3 = _heli.global_position + Vector3(0.0, 2.0, 0.0)
		var to_h := hpos - global_position
		var dh := to_h.length()
		if dh >= MIN_ATTACK_DIST and dh <= SIGHT_RANGE and forward.dot(to_h / maxf(dh, 0.01)) >= SIGHT_FOV_COS:
			if _has_line_of_sight(global_position, hpos):
				spotted_type = "heli"
				spotted_pos = hpos
	if spotted_type == "" and _tank != null and bool(_tank.piloted) and _player.alive:
		var tpos: Vector3 = _tank.global_position + Vector3(0.0, 1.6, 0.0)
		var to_t := tpos - global_position
		var dt := to_t.length()
		if dt >= MIN_ATTACK_DIST and dt <= SIGHT_RANGE and forward.dot(to_t / maxf(dt, 0.01)) >= SIGHT_FOV_COS:
			if _has_line_of_sight(global_position, tpos):
				spotted_type = "tank"
				spotted_pos = tpos
	if spotted_type == "" and _player.mounted and _player.alive:
		var to_g := _gun_position - global_position
		var dg := to_g.length()
		if dg >= MIN_ATTACK_DIST and dg <= SIGHT_RANGE and forward.dot(to_g / maxf(dg, 0.01)) >= SIGHT_FOV_COS:
			if _has_line_of_sight(global_position, _gun_position):
				spotted_type = "gun"
				spotted_pos = _gun_position

	if spotted_type != "":
		_flight_mode = FlightMode.PURSUE
		_tracked_type = spotted_type
		_tracked_pos = spotted_pos
		_sight_lost_timer = 0.0
	elif _flight_mode == FlightMode.PURSUE:
		_sight_lost_timer += delta
		if _sight_lost_timer > 1.25:
			_flight_mode = FlightMode.PATROL
			_distance = _curve.get_closest_offset(global_position)


func _update_weapons(delta: float) -> void:
	_fire_timer -= delta
	if _fire_timer > 0.0 or _flight_mode == FlightMode.RECOVER:
		return
	var target := _choose_target()
	if target.is_empty():
		_fire_timer = randf_range(0.25, 0.9)
		return

	var origin := _muzzle.global_position
	var distance := origin.distance_to(target["pos"])
	if _fx != null:
		_fx.spawn_flash(origin, 0.55, Color.html("#ffb066"))
	# Fire exclusively along aircraft longitudinal axis (forward) — no sideways aiming.
	enemy_fire.emit(origin, forward, target["type"], distance)
	_fire_timer = randf_range(0.55, 1.85)


func _choose_target() -> Dictionary:
	if _player == null or _world == null:
		return {}

	var candidates: Array[Dictionary] = []
	if _player.active and _player.alive:
		candidates.append({
			"type": "player",
			"pos": _player.global_position + Vector3(0.0, 1.0, 0.0),
			"dist": global_position.distance_to(_player.global_position),
		})
	if _heli != null and bool(_heli.piloted):
		candidates.append({
			"type": "heli",
			"pos": _heli.global_position + Vector3(0.0, 1.5, 0.0),
			"dist": global_position.distance_to(_heli.global_position),
		})
	if _tank != null and bool(_tank.piloted):
		candidates.append({
			"type": "tank",
			"pos": _tank.global_position + Vector3(0.0, 1.6, 0.0),
			"dist": global_position.distance_to(_tank.global_position),
		})
	candidates.append({
		"type": "gun",
		"pos": _gun_position,
		"dist": global_position.distance_to(_gun_position),
	})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"])
	)

	for candidate in candidates:
		var dist: float = candidate["dist"]
		if dist < 42.0 or dist > FIRE_MAX_RANGE:
			continue
		var to_target: Vector3 = (candidate["pos"] as Vector3) - _muzzle.global_position
		if forward.dot(to_target.normalized()) < FIRE_BORE_COS:
			continue
		if not _has_line_of_sight(_muzzle.global_position, candidate["pos"]):
			continue
		return candidate
	return {}


func _has_line_of_sight(from: Vector3, to: Vector3) -> bool:
	for i in range(1, 18):
		var t := float(i) / 18.0
		var p := from.lerp(to, t)
		if p.y < _world.height_at(p.x, p.z) + 0.6:
			return false
	for mesa in _world.mesa_colliders:
		var mx: float = mesa["x"]
		var mz: float = mesa["z"]
		var mr: float = mesa["r"]
		var top: float = mesa["top"]
		var dx := to.x - from.x
		var dz := to.z - from.z
		var len2 := dx * dx + dz * dz
		if len2 < 0.001:
			continue
		var t := clampf(((mx - from.x) * dx + (mz - from.z) * dz) / len2, 0.02, 0.98)
		var px := from.x + dx * t
		var pz := from.z + dz * t
		if Vector2(px - mx, pz - mz).length() < mr:
			var y := lerpf(from.y, to.y, t)
			if y < top + 1.5:
				return false
	return true


func apply_hit(world_pos: Vector3, damage_scale: float = 1.0) -> Dictionary:
	if not alive or dying:
		return {"hit": false}
	var lp := to_local(world_pos)
	var zone := "wing"
	var dmg := 26.0 * maxf(damage_scale, 0.05)
	var delay := 1.15
	if lp.z < 0.30 and absf(lp.x) < 0.78:
		zone = "core"
		dmg = 68.0 * maxf(damage_scale, 0.05)
		delay = 0.0
	elif absf(lp.x) < 0.85:
		zone = "body"
		dmg = 42.0 * maxf(damage_scale, 0.05)
		delay = 0.55
	else:
		_damage_roll_bias = clampf(_damage_roll_bias + (0.28 if lp.x < 0.0 else -0.28), -0.7, 0.7)

	health = maxf(0.0, health - dmg)
	if _fx != null:
		_fx.spawn_sparks(world_pos, 10 if zone == "core" else 6, 0.35, Color.html("#ffd27a"))

	if health <= 0.0:
		if delay <= 0.05:
			_explode_now()
			return {"hit": true, "zone": zone, "damage": dmg, "killed_now": true}
		dying = true
		_death_timer = delay
		_death_vel = forward * speed * 0.78 + Vector3(0.0, -3.5, 0.0)
		_death_spin = Vector3(-0.35, 0.0, 2.2 if lp.x >= 0.0 else -2.2)
		return {"hit": true, "zone": zone, "damage": dmg, "killed_now": false, "dying": true}

	return {"hit": true, "zone": zone, "damage": dmg, "killed_now": false}


func hit() -> void:
	_explode_now()


func _explode_now() -> void:
	if not alive:
		return
	alive = false
	dying = false
	shot_down.emit(global_position, -global_transform.basis.z * speed * 0.55)
	visible = false
	set_physics_process(false)
	set_process(false)
	# No automatic respawn: enemy generation policy is controlled from the game layer.


func respawn() -> void:
	if _curve == null:
		return
	var length := _curve.get_baked_length()
	_distance = fmod(_distance + length * randf_range(0.55, 0.8), length)
	alive = true
	dying = false
	health = MAX_HEALTH
	visible = true
	_roll = 0.0
	_damage_roll_bias = 0.0
	_fire_timer = randf_range(1.0, 2.0)
	set_physics_process(true)
	_sync_initial_transform()


func _process(delta: float) -> void:
	if _prop != null:
		_prop.rotation.z -= delta * 55.0
	if _strobe != null:
		_strobe.visible = fmod(_time * 1.1 + _phase, 1.0) < 0.1
