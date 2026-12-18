extends Node3D
## Procedural facial life for the scanned soldier head: two animated eyeballs
## with separate upper/lower eyelids. It drives natural saccades (quick gaze
## jumps with short fixations), occasional look-arounds, random blinks (with the
## odd double blink), eyelid follow when looking up/down, and tiny head sway.
##
## The head model is a single static scan mesh (no eye bones), so the painted
## eye pixels are discarded in head model space by head_face.gdshader and the
## new eye rig is placed inside the sculpted sockets.

const HEAD_SHADER := "res://scripts/head_face.gdshader"
const EYE_SHADER := "res://scripts/eye.gdshader"
const LID_SHADER := "res://scripts/eyelid.gdshader"

# Head-model-space constants (metres, +Z is the face forward direction).
const EYE_RADIUS := 0.0108
const EYE_LEFT_CENTER := Vector3(0.0368, 0.1474, 0.0625)
const EYE_RIGHT_CENTER := Vector3(-0.0316, 0.1504, 0.0675)
# The socket hole is slightly larger than the eyelid aperture so the animated
# lids (not the scan hole edge) define the eye shape when open or blinking.
const EYE_HOLE_LEFT := Vector4(0.0368, 0.1474, 0.0088, 0.0060)
const EYE_HOLE_RIGHT := Vector4(-0.0316, 0.1504, 0.0092, 0.0060)

# Eyelid caps are slightly larger than the eyeball and pivot around its centre.
const LID_RADIUS_UPPER := 0.0115
const LID_RADIUS_LOWER := 0.0112
const UPPER_LID_CAP := deg_to_rad(78.0)
const LOWER_LID_CAP := deg_to_rad(66.0)
const UPPER_OPEN := deg_to_rad(-6.0)
const UPPER_CLOSED := deg_to_rad(42.0)
const LOWER_OPEN := deg_to_rad(2.0)
const LOWER_CLOSED := deg_to_rad(13.0)
const LID_TILT := 0.075

# Natural gaze limits (radians). Small enough that the iris stays inside the lids.
const YAW_LIMIT := 0.31
const PITCH_UP_LIMIT := 0.14
const PITCH_DOWN_LIMIT := 0.16
const SACCADE_MIN_TIME := 0.045
const SACCADE_MAX_TIME := 0.09
const GAZE_HOLD_MIN := 0.55
const GAZE_HOLD_MAX := 2.4
const BLINK_INTERVAL_MIN := 2.1
const BLINK_INTERVAL_MAX := 5.4
const BLINK_CLOSE_MIN := 0.055
const BLINK_CLOSE_MAX := 0.075
const BLINK_HOLD_MIN := 0.015
const BLINK_HOLD_MAX := 0.038
const BLINK_OPEN_MIN := 0.10
const BLINK_OPEN_MAX := 0.16
const HEAD_FOLLOW_RATIO := 0.11

var _rng := RandomNumberGenerator.new()
var _eye_left: Node3D
var _eye_right: Node3D
var _lid_left_upper: Node3D
var _lid_left_lower: Node3D
var _lid_right_upper: Node3D
var _lid_right_lower: Node3D
var _head_material: ShaderMaterial
var _head_albedo: Texture2D

var _time := 0.0
var _gaze_yaw := 0.0
var _gaze_pitch := 0.0
var _saccade_from := Vector2.ZERO
var _saccade_to := Vector2.ZERO
var _saccade_elapsed := 0.0
var _saccade_duration := 0.06
var _saccade_active := false
var _hold_timer := 0.8
var _micro_offset := Vector2.ZERO
var _micro_target := Vector2.ZERO
var _micro_timer := 0.3

var _blink_timer := 0.0
var _blink_elapsed := 0.0
var _blink_close_dur := 0.065
var _blink_hold_dur := 0.025
var _blink_open_dur := 0.12
var _blink_active := false
var _blink_amount := 0.0
var _blink_repeats := 0

var _head_yaw := 0.0
var _head_pitch := 0.0
var _head_roll := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	# Unique seed per instance so co-op/player faces do not blink in lockstep.
	_rng.seed = hash(get_instance_id()) ^ 0x5f3759df
	_blink_timer = _rng.randf_range(1.2, 3.2)


func setup(head_model: Node3D) -> void:
	_apply_head_material(head_model)
	_build_eyes()
	_apply_gaze()


func _process(delta: float) -> void:
	advance(delta)


## Steps the whole face simulation. Called from _process and directly by tests.
func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	_time += delta
	_update_gaze(delta)
	_update_blink(delta)
	_update_head(delta)
	_apply_gaze()
	_apply_lids()


# --- Setup ---------------------------------------------------------------

func _apply_head_material(head_model: Node3D) -> void:
	var shader := load(HEAD_SHADER) as Shader
	if shader == null:
		return
	for mi in head_model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := mi as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var source := mesh_instance.get_active_material(0)
		if not source is BaseMaterial3D:
			continue
		var base := source as BaseMaterial3D
		if base.albedo_texture != null:
			_head_albedo = base.albedo_texture
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("albedo_tex", base.albedo_texture)
		mat.set_shader_parameter("tint", base.albedo_color)
		mat.set_shader_parameter("roughness_value", base.roughness)
		mat.set_shader_parameter("specular_value", base.metallic_specular)
		mat.set_shader_parameter("eye_left", EYE_HOLE_LEFT)
		mat.set_shader_parameter("eye_right", EYE_HOLE_RIGHT)
		mesh_instance.material_override = mat
		_head_material = mat


func _build_eyes() -> void:
	var eye_shader := load(EYE_SHADER) as Shader
	var lid_shader := load(LID_SHADER) as Shader
	var eye_mat := ShaderMaterial.new()
	eye_mat.shader = eye_shader
	var lid_mat := ShaderMaterial.new()
	lid_mat.shader = lid_shader
	if lid_shader != null:
		lid_mat.set_shader_parameter("albedo_tex", _head_albedo)
		lid_mat.set_shader_parameter("skin_color", Color8(197, 131, 101))
		lid_mat.set_shader_parameter("skin_shadow", Color8(151, 94, 75))
		lid_mat.set_shader_parameter("lash_color", Color8(27, 19, 15))

	var sphere := SphereMesh.new()
	sphere.radius = EYE_RADIUS
	sphere.height = EYE_RADIUS * 2.0
	sphere.radial_segments = 28
	sphere.rings = 16

	var upper_cap := _make_lid_mesh(LID_RADIUS_UPPER, UPPER_LID_CAP, 1.0)
	var lower_cap := _make_lid_mesh(LID_RADIUS_LOWER, LOWER_LID_CAP, -1.0)

	_eye_left = _make_eye_node("EyeLeft", EYE_LEFT_CENTER, sphere, eye_mat, upper_cap, lower_cap, lid_mat)
	_eye_right = _make_eye_node("EyeRight", EYE_RIGHT_CENTER, sphere, eye_mat, upper_cap, lower_cap, lid_mat)


func _make_eye_node(label: String, center: Vector3, sphere: SphereMesh, eye_mat: ShaderMaterial, upper_cap: ArrayMesh, lower_cap: ArrayMesh, lid_mat: ShaderMaterial) -> Node3D:
	var root := Node3D.new()
	root.name = label
	root.position = center
	add_child(root)
	var ball := MeshInstance3D.new()
	ball.name = "Ball"
	ball.mesh = sphere
	ball.material_override = eye_mat
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(ball)

	var tilt := LID_TILT if label == "EyeLeft" else -LID_TILT
	var upper := Node3D.new()
	upper.name = "UpperLid"
	root.add_child(upper)
	var upper_mesh := MeshInstance3D.new()
	upper_mesh.mesh = upper_cap
	upper_mesh.material_override = lid_mat
	upper_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	upper.add_child(upper_mesh)

	var lower := Node3D.new()
	lower.name = "LowerLid"
	lower.rotation.z = tilt
	root.add_child(lower)
	var lower_mesh := MeshInstance3D.new()
	lower_mesh.mesh = lower_cap
	lower_mesh.material_override = lid_mat
	lower_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lower.add_child(lower_mesh)

	# Slight canthal tilt so the eye openings look almond-shaped instead of
	# like level horizontal slots.
	upper.rotation.z = tilt
	if label == "EyeLeft":
		_lid_left_upper = upper
		_lid_left_lower = lower
	else:
		_lid_right_upper = upper
		_lid_right_lower = lower
	return root


func _make_lid_mesh(radius: float, cap_angle: float, pole_sign: float, rings: int = 8, segments: int = 32) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points: Array = []
	var uvs: Array = []
	for r in rings + 1:
		var frac := float(r) / float(rings)
		var theta := cap_angle * frac
		var sin_t := sin(theta)
		var cos_t := cos(theta) * pole_sign
		var row: Array[Vector3] = []
		var uv_row: Array[Vector2] = []
		for s in segments + 1:
			var phi := TAU * float(s) / float(segments)
			var p := Vector3(radius * sin_t * cos(phi), radius * cos_t, radius * sin_t * sin(phi))
			row.append(p)
			uv_row.append(Vector2(float(s) / float(segments), frac))
		points.append(row)
		uvs.append(uv_row)
	for r in rings:
		for s in segments:
			var a: Vector3 = points[r][s]
			var b: Vector3 = points[r + 1][s]
			var c: Vector3 = points[r + 1][s + 1]
			var d: Vector3 = points[r][s + 1]
			var quad: Array = [[a, uvs[r][s]], [b, uvs[r + 1][s]], [c, uvs[r + 1][s + 1]], [a, uvs[r][s]], [c, uvs[r + 1][s + 1]], [d, uvs[r][s + 1]]]
			for item in quad:
				var p: Vector3 = item[0]
				st.set_normal(p.normalized())
				st.set_uv(item[1])
				st.add_vertex(p)
	return st.commit()


# --- Simulation ----------------------------------------------------------

func _pick_gaze_target() -> Vector2:
	var roll := _rng.randf()
	var yaw_amp := 0.0
	var pitch_amp := 0.0
	if roll < 0.55:
		yaw_amp = _rng.randf_range(0.03, 0.10)
		pitch_amp = _rng.randf_range(0.02, 0.055)
	elif roll < 0.85:
		yaw_amp = _rng.randf_range(0.11, 0.21)
		pitch_amp = _rng.randf_range(0.045, 0.085)
	else:
		yaw_amp = _rng.randf_range(0.22, YAW_LIMIT)
		pitch_amp = _rng.randf_range(0.08, PITCH_UP_LIMIT)
	# Bias slightly back toward the centre so the gaze drifts and returns.
	var yaw := _rng.randf_range(-yaw_amp, yaw_amp) - _gaze_yaw * 0.22
	var pitch_sign := _rng.randf()
	var pitch := _rng.randf_range(-pitch_amp * 0.75, pitch_amp) - _gaze_pitch * 0.15
	if pitch_sign < 0.35:
		pitch = -_rng.randf_range(0.02, maxf(0.03, pitch_amp * 1.1)) - _gaze_pitch * 0.15
	return Vector2(clampf(yaw, -YAW_LIMIT, YAW_LIMIT), clampf(pitch, -PITCH_DOWN_LIMIT, PITCH_UP_LIMIT))


func _update_gaze(delta: float) -> void:
	# Micro-saccades: tiny fixation corrections a fraction of a degree wide.
	_micro_timer -= delta
	if _micro_timer <= 0.0:
		_micro_timer = _rng.randf_range(0.18, 0.55)
		_micro_target = Vector2(_rng.randf_range(-0.006, 0.006), _rng.randf_range(-0.004, 0.004))
	_micro_offset = _micro_offset.lerp(_micro_target, 1.0 - exp(-38.0 * delta))

	if _saccade_active:
		_saccade_elapsed += delta
		var t := clampf(_saccade_elapsed / maxf(0.001, _saccade_duration), 0.0, 1.0)
		var s := t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
		_gaze_yaw = lerpf(_saccade_from.x, _saccade_to.x, s)
		_gaze_pitch = lerpf(_saccade_from.y, _saccade_to.y, s)
		if t >= 1.0:
			_saccade_active = false
			_gaze_yaw = _saccade_to.x
			_gaze_pitch = _saccade_to.y
			_hold_timer = _rng.randf_range(GAZE_HOLD_MIN, GAZE_HOLD_MAX)
			if _rng.randf() < 0.08:
				_hold_timer = _rng.randf_range(0.18, 0.35)
	else:
		_hold_timer -= delta
		if _hold_timer <= 0.0:
			_start_saccade()

func _start_saccade() -> void:
	_saccade_from = Vector2(_gaze_yaw, _gaze_pitch)
	_saccade_to = _pick_gaze_target()
	_saccade_elapsed = 0.0
	_saccade_duration = _rng.randf_range(SACCADE_MIN_TIME, SACCADE_MAX_TIME)
	_saccade_active = true
	# Humans often blink together with a larger gaze shift.
	if _saccade_from.distance_to(_saccade_to) > 0.17 and _rng.randf() < 0.35 and not _blink_active:
		_start_blink(false)


func _update_blink(delta: float) -> void:
	if _blink_active:
		_blink_elapsed += delta
		var close_end := _blink_close_dur
		var hold_end := close_end + _blink_hold_dur
		var total := hold_end + _blink_open_dur
		if _blink_elapsed <= close_end:
			var t := clampf(_blink_elapsed / _blink_close_dur, 0.0, 1.0)
			_blink_amount = t * t
		elif _blink_elapsed <= hold_end:
			_blink_amount = 1.0
		elif _blink_elapsed <= total:
			var t := clampf((_blink_elapsed - hold_end) / _blink_open_dur, 0.0, 1.0)
			var e := 1.0 - t
			_blink_amount = e * e * (3.0 - 2.0 * e)
		else:
			_blink_amount = 0.0
			_blink_active = false
			if _blink_repeats > 0:
				_blink_repeats -= 1
				_blink_timer = _rng.randf_range(0.10, 0.20)
			else:
				_blink_timer = _rng.randf_range(BLINK_INTERVAL_MIN, BLINK_INTERVAL_MAX)
	else:
		_blink_amount = 0.0
		_blink_timer -= delta
		if _blink_timer <= 0.0:
			_start_blink(true)


func _start_blink(allow_double: bool) -> void:
	_blink_active = true
	_blink_elapsed = 0.0
	_blink_close_dur = _rng.randf_range(BLINK_CLOSE_MIN, BLINK_CLOSE_MAX)
	_blink_hold_dur = _rng.randf_range(BLINK_HOLD_MIN, BLINK_HOLD_MAX)
	_blink_open_dur = _rng.randf_range(BLINK_OPEN_MIN, BLINK_OPEN_MAX)
	_blink_amount = 0.0
	_blink_repeats = 1 if allow_double and _rng.randf() < 0.11 else 0


func _update_head(delta: float) -> void:
	# Soft eye-head coordination: the head follows large gaze shifts a little,
	# on top of a slow idle sway/settle.
	var target_yaw := _gaze_yaw * HEAD_FOLLOW_RATIO
	var target_pitch := _gaze_pitch * HEAD_FOLLOW_RATIO * 0.7
	var sway_yaw := sin(_time * 0.37) * 0.012 + sin(_time * 0.71 + 1.3) * 0.006
	var sway_pitch := sin(_time * 0.53 + 0.4) * 0.007 + sin(_time * 1.17) * 0.003
	var rate := 1.0 - exp(-2.2 * delta)
	_head_yaw = lerpf(_head_yaw, target_yaw + sway_yaw, rate)
	_head_pitch = lerpf(_head_pitch, target_pitch + sway_pitch, rate)
	_head_roll = lerpf(_head_roll, sin(_time * 0.29 + 0.8) * 0.006, rate)


func _apply_gaze() -> void:
	var yaw := _gaze_yaw + _micro_offset.x
	var pitch := _gaze_pitch + _micro_offset.y
	if _eye_left != null:
		_eye_left.rotation = Vector3(-pitch, yaw, 0.0)
	if _eye_right != null:
		# Tiny natural divergence (both eyes stay nearly parallel).
		_eye_right.rotation = Vector3(-pitch, yaw - 0.006, 0.0)


func _apply_lids() -> void:
	if _lid_left_upper == null:
		return
	# Eyelids follow vertical gaze a little (looking down lowers the upper lid).
	var follow := clampf(_gaze_pitch / PITCH_DOWN_LIMIT, -1.0, 1.0)
	var follow_close := maxf(0.0, follow) * 0.06 + maxf(0.0, -follow) * 0.04
	var closed := clampf(_blink_amount + follow_close * (1.0 - _blink_amount), 0.0, 1.0)
	var upper_angle := lerpf(UPPER_OPEN, UPPER_CLOSED, closed)
	var lower_angle := -lerpf(LOWER_OPEN, LOWER_CLOSED, closed)
	for upper in [_lid_left_upper, _lid_right_upper]:
		(upper as Node3D).rotation.x = upper_angle
	for lower in [_lid_left_lower, _lid_right_lower]:
		(lower as Node3D).rotation.x = lower_angle


# --- Public state (tests / other rigs) -----------------------------------

func get_blink_amount() -> float:
	return _blink_amount


func is_blinking() -> bool:
	return _blink_active


func get_gaze() -> Vector2:
	return Vector2(_gaze_yaw, _gaze_pitch)


## Head-local micro rotation (x = pitch around right axis, y = yaw, z = roll).
func get_head_offset() -> Vector3:
	return Vector3(_head_pitch, _head_yaw, _head_roll)


func force_blink(allow_double: bool = false) -> void:
	_start_blink(allow_double)


## Debug/test helper: forces a specific gaze target (radians) immediately.
func force_gaze(yaw: float, pitch: float) -> void:
	_gaze_yaw = clampf(yaw, -YAW_LIMIT, YAW_LIMIT)
	_gaze_pitch = clampf(pitch, -PITCH_DOWN_LIMIT, PITCH_UP_LIMIT)
	_saccade_active = false
	_hold_timer = 1.5
	_apply_gaze()


func get_eye_nodes() -> Array:
	return [_eye_left, _eye_right]


func get_lid_nodes() -> Array:
	return [_lid_left_upper, _lid_left_lower, _lid_right_upper, _lid_right_lower]
