class_name DayNightCycle
extends Node
## Natural 24-hour clock: one real second is one in-game minute (24-minute days).
## Owns the sun, moon and sky mood; the main scene only provides the nodes.

signal clock_changed(hour: int, minute: int, day: int)

const DAY_LENGTH_SECONDS: float = 1440.0
const START_HOUR: float = 16.5

var hour: float = START_HOUR
var day: int = 1
var paused: bool = false

var _environment: Environment
var _sky_material: ShaderMaterial
var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _fill: DirectionalLight3D
var _rim: DirectionalLight3D
var _last_minute: int = -1

const DAY_ZENITH := Color("#183f72")
const NIGHT_ZENITH := Color("#040611")
const DAY_MID := Color("#4f87b8")
const NIGHT_MID := Color("#071226")
const DAY_HORIZON := Color("#e8ae74")
const NIGHT_HORIZON := Color("#0c1728")
const DAY_FOG := Color("#dbb78c")
const NIGHT_FOG := Color("#0b1424")
const SUN_LOW := Color("#ff9c58")
const SUN_HIGH := Color("#fff1d6")
const MOON_COLOR := Color("#8fa9d8")


func setup(environment: Environment, sky_material: ShaderMaterial, sun: DirectionalLight3D, moon: DirectionalLight3D, fill: DirectionalLight3D, rim: DirectionalLight3D) -> void:
	_environment = environment
	_sky_material = sky_material
	_sun = sun
	_moon = moon
	_fill = fill
	_rim = rim
	_apply()


func _process(delta: float) -> void:
	if paused:
		return
	advance(delta)


func advance(delta: float) -> void:
	hour += delta * (24.0 / DAY_LENGTH_SECONDS)
	while hour >= 24.0:
		hour -= 24.0
		day += 1
	_apply()


func set_time(new_hour: float, new_day: int = 1) -> void:
	hour = fposmod(new_hour, 24.0)
	day = maxi(1, new_day)
	_last_minute = -1
	_apply()


func get_save_data() -> Dictionary:
	return {"hour": hour, "day": day}


func restore(data: Dictionary) -> void:
	if data.is_empty():
		return
	set_time(float(data.get("hour", START_HOUR)), int(data.get("day", 1)))


func get_clock_parts() -> Dictionary:
	var total := int(floor(hour * 60.0))
	return {"hour": int(floor(hour)), "minute": total % 60, "day": day}


func game_hours_for(delta: float) -> float:
	## Converts a real-time delta into in-game hours at the current day length.
	return delta * (24.0 / DAY_LENGTH_SECONDS)


func emit_clock_now() -> void:
	_emit_clock(true)


func _emit_clock(force: bool = false) -> void:
	var total := int(floor(hour * 60.0))
	if not force and total == _last_minute:
		return
	_last_minute = total
	clock_changed.emit(int(floor(hour)), total % 60, day)


func _apply() -> void:
	if _sun == null or _environment == null or _sky_material == null:
		return
	var theta := (hour - 6.0) / 24.0 * TAU
	var sun_dir := Vector3(cos(theta) * 0.82, sin(theta), 0.42).normalized()
	var elevation := sun_dir.y
	var day_amount := smoothstep(-0.09, 0.12, elevation)
	var night_amount := 1.0 - smoothstep(-0.16, 0.02, elevation)
	var high := clampf(elevation * 2.4, 0.0, 1.0)

	if _sun != null:
		_sun.light_energy = smoothstep(-0.02, 0.08, elevation) * lerpf(1.58, 1.38, high)
		_sun.light_color = SUN_LOW.lerp(SUN_HIGH, smoothstep(0.02, 0.5, elevation))
		_sun.visible = _sun.light_energy > 0.01
		_sun.global_position = sun_dir * 140.0
		_sun.look_at(Vector3.ZERO, Vector3.UP)

	var moon_dir := -sun_dir
	if _moon != null:
		_moon.light_energy = smoothstep(0.0, 0.18, moon_dir.y) * 0.3
		_moon.light_color = MOON_COLOR
		_moon.visible = _moon.light_energy > 0.005
		_moon.global_position = moon_dir * 150.0
		_moon.look_at(Vector3.ZERO, Vector3.UP)

	if _fill != null:
		_fill.light_energy = 0.025 + 0.215 * day_amount
	if _rim != null:
		_rim.light_energy = 0.012 + 0.128 * day_amount

	_environment.ambient_light_energy = lerpf(0.2, 0.44, day_amount)
	_environment.tonemap_exposure = lerpf(1.18, 0.94, day_amount)
	_environment.glow_intensity = lerpf(0.9, 0.45, day_amount)
	_environment.fog_light_color = NIGHT_FOG.lerp(DAY_FOG, day_amount)
	_environment.fog_light_energy = lerpf(0.36, 0.65, day_amount)
	_environment.fog_density = lerpf(0.0023, 0.0014, day_amount)
	_environment.adjustment_saturation = lerpf(0.98, 1.09, day_amount)

	_sky_material.set_shader_parameter("sun_dir", sun_dir)
	_sky_material.set_shader_parameter("moon_dir", moon_dir)
	_sky_material.set_shader_parameter("night_amount", night_amount)
	_sky_material.set_shader_parameter("zenith_color", DAY_ZENITH.lerp(NIGHT_ZENITH, night_amount))
	_sky_material.set_shader_parameter("mid_sky_color", DAY_MID.lerp(NIGHT_MID, night_amount))
	_sky_material.set_shader_parameter("horizon_color", DAY_HORIZON.lerp(NIGHT_HORIZON, night_amount))
	_sky_material.set_shader_parameter("sun_color", SUN_LOW.lerp(SUN_HIGH, smoothstep(0.0, 0.55, elevation)))
	_sky_material.set_shader_parameter("cloud_shadow", Color("#211f2a").lerp(Color("#7a665c"), day_amount))
	_sky_material.set_shader_parameter("cloud_lit", Color("#1b2638").lerp(Color("#ffe3c2"), day_amount))

	_emit_clock()
