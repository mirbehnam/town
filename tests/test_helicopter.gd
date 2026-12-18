extends Node
## Integration test: the player helicopter — parking, F mount/dismount,
## rotor spool, takeoff, forward flight, turning, landing and save data.

const SaveServiceScript := preload("res://scripts/save_service.gd")

var main
var heli
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 90.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		print("HELICOPTER TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.6).timeout
	main._start_game()
	await get_tree().process_frame
	for plane in main.planes:
		plane.visible = false
		plane.set_physics_process(false)
	heli = main.helicopter

	_test_parked()
	await _test_f_mounts_when_near()
	await _test_spool_takeoff_and_flight()
	_test_save_roundtrip()
	await _test_land_and_exit()
	await _test_can_save_blocked_while_piloted()
	await _test_f_ignored_when_far()
	_test_audio_attenuation()
	await _test_damage_crash_repair()
	await _test_camera_smoothing()
	await _test_flight_systems()
	await _test_surface_landing()

	if _failures == 0:
		print("HELICOPTER TESTS PASSED")
	else:
		print("HELICOPTER TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _f_event() -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = "store_deposit"
	ev.pressed = true
	return ev


func _teleport_player_beside_heli() -> void:
	main.player.global_position = heli.global_position + Vector3(7.0, 1.0, 0.0)
	main.player.velocity = Vector3.ZERO


func _test_parked() -> void:
	_check(heli != null, "the scene owns a helicopter")
	if heli == null:
		return
	_check(heli._model != null, "the helicopter model loaded")
	_check(heli._model.get_node_or_null("Body") != null, "the model has a Body node")
	_check(heli._main_rotor != null, "the model has a separate MainRotor node")
	_check(heli._tail_rotor != null, "the model has a separate TailRotor node")
	var flat := Vector2(heli.global_position.x, heli.global_position.z)
	_check(flat.length() > 18.0 and flat.length() < 95.0, "the helicopter parks near the camp, on the pad")
	var expected_y: float = main.world.height_at(heli.global_position.x, heli.global_position.z) + heli.SKID_OFFSET
	_check(absf(heli.global_position.y - expected_y) < 0.2, "the parked helicopter sits on the ground")
	_check(heli.landed, "the parked helicopter reports landed")
	_check(not heli.piloted, "the helicopter starts unpiloted")
	_check(not heli.is_near(main.player.global_position), "the spawn point is outside mount range")


func _test_f_mounts_when_near() -> void:
	_teleport_player_beside_heli()
	_check(heli.is_near(main.player.global_position), "standing beside the heli is inside mount range")
	main._unhandled_input(_f_event())
	_check(heli.piloted, "F beside the helicopter mounts it")
	_check(main.player.mounted, "the soldier model hides inside the helicopter")
	_check(heli.get_camera().current, "the helicopter camera takes over")
	_check(not main.player.get_camera().current, "the soldier camera releases")
	_check(not heli._collision_shape.disabled == false, "the parked collider disables while flying")


func _test_spool_takeoff_and_flight() -> void:
	await get_tree().create_timer(1.6).timeout
	_check(heli.rotor_speed > 0.75, "the rotors spool up after mounting")
	_check(heli._rotor_angle > 1.0, "the main rotor actually spins")
	heli.test_lift = 1.0
	var climbed := await _wait_until(func() -> bool: return heli.global_position.y - heli._ground_y() > 6.0, 5.0)
	_check(climbed, "holding lift takes the helicopter off the ground")
	_check(not heli.landed, "the airborne helicopter is not landed")
	var takeoff_pos: Vector3 = heli.global_position
	heli.test_lift = 0.0
	heli.test_forward = 1.0
	await get_tree().create_timer(1.5).timeout
	heli.test_forward = 0.0
	var moved := Vector2(heli.global_position.x - takeoff_pos.x, heli.global_position.z - takeoff_pos.z).length()
	_check(moved > 8.0, "forward input flies the helicopter across the map")
	var yaw_before: float = heli._yaw
	heli.test_turn = 1.0
	await get_tree().create_timer(0.9).timeout
	heli.test_turn = 0.0
	_check(absf(wrapf(heli._yaw - yaw_before, -PI, PI)) > 0.3, "turn input yaws the helicopter")
	# GTA-style bail: F mid-air leaves the heli to spin down pilotless while
	# the soldier free-falls and parachutes to the ground.
	_check(main._try_exit_heli(), "F bails out of the helicopter mid-air")
	_check(not heli.piloted, "the helicopter is pilotless after the bail")
	_check(heli.is_pilotless_falling(), "the empty helicopter starts spinning down")
	_check(not main.player.mounted, "the soldier is out of the aircraft")
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(main.player.deploy_parachute(), "the parachute deploys in free-fall")
	_check(main.player._chute_open_progress < 0.35, "the parachute begins limp and inflates gradually")
	_check(main.player._canopy != null and main.player._pilot_chute != null and main.player._skirt != null, "the parachute has a pilot chute, canopy and skirt")
	await get_tree().create_timer(0.5).timeout
	_check(main.player._chute_open_progress > 0.65, "the canopy inflates behind the pilot chute")
	_check(main.player._chute_lines.size() == 8, "the parachute has eight suspension lines")
	var lines_ok := true
	for entry in main.player._chute_lines:
		var rope := entry["mesh"] as MeshInstance3D
		if rope == null or rope.scale.y < 0.5:
			lines_ok = false
	_check(lines_ok, "the suspension lines stay stretched to the canopy rim while open")
	_check(main.player._chute_blend > 0.8, "the parachute pose blends in during the fall")
	if main.player._skeleton != null:
		var arm_idx: int = main.player._skeleton.find_bone("mixamorig_LeftArm")
		var arm_rest: Quaternion = main.player._skeleton.get_bone_rest(arm_idx).basis.get_rotation_quaternion()
		var arm_pose: Quaternion = main.player._skeleton.get_bone_pose_rotation(arm_idx)
		_check(arm_pose.angle_to(arm_rest) > 0.5, "the arms raise into the parachute harness pose")
	var landed_ok := await _wait_until(func() -> bool: return main.player.is_on_floor(), 30.0)
	_check(landed_ok, "the parachute lands the soldier safely")
	_check(main.player.alive and main.player.health >= 99.0, "a parachute landing deals no fall damage")
	var wrecked := await _wait_until(func() -> bool: return heli.crashed, 25.0)
	_check(wrecked, "the pilotless helicopter wrecks on the terrain")
	_check(heli.health <= 0.0, "the pilotless wreck is destroyed")


func _test_land_and_exit() -> void:
	# Normal landed exit still works next to the parked heli.
	_teleport_player_beside_heli()
	_check(main._toggle_heli_mount(), "mounting on the ground for the landed-exit test")
	_check(main._try_exit_heli(), "F dismounts once landed")
	_check(not heli.piloted, "the helicopter is parked again after exit")
	_check(not main.player.mounted, "the soldier is back on foot")
	_check(main.player.get_camera().current, "the soldier camera returns")
	var flat := Vector2(main.player.global_position.x - heli.global_position.x, main.player.global_position.z - heli.global_position.z)
	_check(flat.length() < 10.0, "the soldier steps out beside the helicopter")
	var ground_gap: float = main.player.global_position.y - main.world.height_at(main.player.global_position.x, main.player.global_position.z)
	_check(ground_gap > -1.0 and ground_gap < 3.0, "the soldier lands on the terrain after exiting")


func _test_save_roundtrip() -> void:
	var pad: Vector3 = heli.pad_position
	heli.restore({})
	_check(absf(heli.global_position.x) <= 640.0 and absf(heli.global_position.z) <= 640.0, "an old save without helicopter data keeps the heli in the world")
	heli.restore({"pos": [pad.x + 8.0, 999.0, pad.z - 6.0], "yaw": 1.25})
	_check(absf(heli._yaw - 1.25) < 0.001, "the helicopter yaw round-trips through save data")
	var expected_y: float = main.world.height_at(heli.global_position.x, heli.global_position.z) + heli.SKID_OFFSET
	_check(absf(heli.global_position.y - expected_y) < 0.2, "a restored helicopter snaps to the terrain")
	var data: Dictionary = heli.get_save_data()
	heli.restore({"pos": [0.0, 0.0, 0.0], "yaw": 0.0})
	heli.restore(data)
	_check(absf(heli._yaw - 1.25) < 0.001, "get_save_data/restore keeps the heading")
	heli.setup(main.world)


func _test_can_save_blocked_while_piloted() -> void:
	_teleport_player_beside_heli()
	_check(main._toggle_heli_mount(), "the mount helper boards the helicopter")
	_check(SaveServiceScript.can_save(main) != "", "saving is blocked while piloting")
	_check(main._exit_heli(true), "a forced exit works for save/load preparation")
	_check(not heli.piloted, "the helicopter is unpiloted after the forced exit")
	heli.setup(main.world)
	_teleport_player_beside_heli()


func _test_f_ignored_when_far() -> void:
	main.player.global_position = Vector3(0.0, main.world.height_at(0.0, -13.0) + 0.5, -13.0)
	main.player.velocity = Vector3.ZERO
	await get_tree().process_frame
	main._unhandled_input(_f_event())
	_check(not heli.piloted, "F away from the helicopter does not mount it")
	_teleport_player_beside_heli()
	main._unhandled_input(_f_event())
	_check(heli.piloted, "F mounts again beside the helicopter")
	heli.test_lift = 1.0
	await get_tree().create_timer(2.2).timeout
	heli.test_lift = 0.0
	main._unhandled_input(_f_event())
	_check(not heli.piloted, "F mid-flight bails out of the helicopter")
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	main.player.deploy_parachute()
	var landed_again := await _wait_until(func() -> bool: return main.player.is_on_floor(), 30.0)
	_check(landed_again, "the bailed-out soldier reaches the ground")
	main.player.health = 100.0


func _test_audio_attenuation() -> void:
	_check(absf(Sfx.distance_attenuation_db(10.0, 18.0, true)) < 0.01, "sounds inside unit range keep full volume")
	var far_db: float = Sfx.distance_attenuation_db(180.0, 18.0, true)
	_check(far_db < -30.0, "enemy shots 180 m away are strongly attenuated")
	_check(Sfx.distance_attenuation_db(50.0, 18.0, true) > far_db, "nearer shots stay louder than distant ones")
	_check(Sfx.wind_exposure_for(0.0, 0.0, 1.0) < 0.45, "standing in the open desert is a light breeze")
	_check(Sfx.wind_exposure_for(140.0, 65.0, 1.0) > 0.9, "high and fast is full wind exposure")
	_check(Sfx.wind_exposure_for(140.0, 65.0, 0.35) < Sfx.wind_exposure_for(140.0, 65.0, 1.0), "shelter behind a mesa quiets the wind")
	_check(heli._rotor_sound != null and heli._rotor_sound.stream != null, "the helicopter has a looping rotor sound")
	var rotor_wav := heli._rotor_sound.stream as AudioStreamWAV
	_check(rotor_wav != null and rotor_wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and rotor_wav.get_length() > 3.0, "the rotor loop is a seamless steady loop, not a fly-by swell")
	_check(heli._rotor_blur != null and heli._dust != null and heli._boost_fx != null and heli._landing_light != null, "the helicopter has rotor-blur, wash-dust, slipstream and landing-light nodes")
	_check(main.hud.get_node_or_null("HUDRoot") != null and main.hud._heli_panel != null, "the HUD owns a helicopter flight strip")
	_check(main.player.fall_damage_for(8.0) == 0.0, "short falls deal no damage")
	_check(main.player.fall_damage_for(28.0) > 0.0, "medium falls hurt without a parachute")
	_check(main.player.fall_damage_for(60.0) >= 100.0, "a terminal-velocity landing is fatal without a parachute")


func _test_damage_crash_repair() -> void:
	if not main.player.alive:
		main.player.respawn()
	main.player.health = 100.0
	heli.setup(main.world)
	_teleport_player_beside_heli()
	_check(main._toggle_heli_mount(), "mounting for the damage test")
	await get_tree().create_timer(1.6).timeout
	_check(heli._rotor_sound.playing, "the rotor loop plays while spooling up")
	heli.test_lift = 1.0
	var climbed := await _wait_until(func() -> bool: return heli.global_position.y - heli._ground_y() > 10.0, 6.0)
	heli.test_lift = 0.0
	_check(climbed, "the damage-test helicopter reaches altitude")
	var dealt: float = heli.apply_damage(60.0)
	_check(absf(dealt - 60.0) < 0.01 and absf(heli.health - 40.0) < 0.01, "enemy fire removes helicopter health")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(heli._smoke.emitting, "a damaged helicopter smokes")
	_check(not heli._fire.emitting, "a lightly damaged helicopter is not on fire yet")
	heli.apply_damage(50.0)
	_check(heli.health <= 0.0, "further hits destroy the helicopter")
	var crashed_ok := await _wait_until(func() -> bool: return heli.crashed, 14.0)
	_check(crashed_ok, "a destroyed helicopter spins down and crashes")
	_check(heli.landed, "the crashed helicopter rests on the terrain")
	_check(heli._smoke.emitting and heli._fire.emitting, "the wreck smokes and burns")
	_check(heli.can_exit(), "the pilot can climb out of the landed wreck")
	_check(main._try_exit_heli(), "exiting the wreck works")
	_teleport_player_beside_heli()
	main._try_chop_or_repair()
	_check(main._repairing_heli, "R beside the wreck starts the repair")
	var repaired := await _wait_until(func() -> bool: return not main._repairing_heli and heli.health > 99.0, 30.0)
	_check(repaired, "the repair finishes and restores full health")
	_check(not heli.crashed, "the repaired helicopter is no longer a wreck")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(not heli._smoke.emitting, "smoke stops after the repair")
	_teleport_player_beside_heli()
	_check(main._toggle_heli_mount(), "the repaired helicopter flies again")
	main._exit_heli(true)
	heli.setup(main.world)


func _test_camera_smoothing() -> void:
	# A sudden mouse whip while moving must swing the chase camera smoothly:
	# bounded per-frame angle/position steps, no pass through the heli, and
	# the damped orbit catches up to the mouse target (the old raw look_at
	# snapped the view every physics step instead).
	heli.setup(main.world)
	_teleport_player_beside_heli()
	_check(main._toggle_heli_mount(), "mounting for the camera smoothing test")
	await get_tree().create_timer(1.6).timeout
	heli.test_lift = 1.0
	var climbed := await _wait_until(func() -> bool: return heli.global_position.y - heli._ground_y() > 6.0, 5.0)
	heli.test_lift = 0.0
	heli.test_forward = 1.0
	await get_tree().create_timer(1.2).timeout
	_check(climbed and heli.get_horizontal_speed() > 10.0, "the camera test helicopter is moving")
	var cam: Camera3D = heli.get_camera()
	heli.set_process(false)
	var prev_pos: Vector3 = cam.global_position
	var prev_fwd: Vector3 = -cam.global_basis.z.normalized()
	var max_angle := 0.0
	var max_step := 0.0
	var min_dist := INF
	# One huge mouse burst fed into the damped targets at once.
	heli._cam_yaw_target -= 400.0 * heli.MOUSE_SENSITIVITY
	heli._cam_pitch_target = clampf(heli._cam_pitch_target - 140.0 * heli.MOUSE_SENSITIVITY, -0.9, 0.35)
	for i in 90:
		heli._process(1.0 / 60.0)
		var fwd: Vector3 = -cam.global_basis.z.normalized()
		max_angle = maxf(max_angle, acos(clampf(prev_fwd.dot(fwd), -1.0, 1.0)))
		max_step = maxf(max_step, cam.global_position.distance_to(prev_pos))
		min_dist = minf(min_dist, cam.global_position.distance_to(heli.global_position))
		prev_fwd = fwd
		prev_pos = cam.global_position
	heli.set_process(true)
	print("CAMERA SMOOTHING max_angle=", snappedf(max_angle, 0.001), " max_step=", snappedf(max_step, 0.001), " min_dist=", snappedf(min_dist, 0.001))
	_check(max_angle < 0.30, "a mouse whip turns the camera without snapping")
	_check(max_step < 2.5, "a mouse whip swings the camera without teleporting")
	_check(min_dist > 6.0, "the orbiting camera never swings through the helicopter")
	_check(cam.global_basis.is_orthonormal(), "the smoothed camera basis stays a pure rotation")
	var yaw_err := absf(wrapf(heli._cam_yaw_offset - heli._cam_yaw_target, -PI, PI))
	_check(yaw_err < 0.05, "the damped orbit catches up to the mouse target")
	heli.test_forward = 0.0
	heli.test_lift = -1.0
	var landed_ok := await _wait_until(func() -> bool: return heli.landed, 12.0)
	heli.test_lift = 0.0
	_check(landed_ok, "the camera test helicopter lands for exit")
	_check(main._try_exit_heli(), "exiting after the camera test works")
	heli.setup(main.world)


func _test_flight_systems() -> void:
	# New arcade-sim systems: hover hold, camera modes, landing light, ground
	# effect / translational lift, VRS recovery and the low bail-out auto-land.
	heli.setup(main.world)
	_teleport_player_beside_heli()
	_check(main._toggle_heli_mount(), "mounting for the flight-systems test")
	await get_tree().create_timer(1.6).timeout
	_check(not heli.hover_assist, "hover assist starts off")
	var key_v := InputEventKey.new()
	key_v.physical_keycode = KEY_V
	key_v.pressed = true
	heli._unhandled_input(key_v)
	_check(heli.hover_assist, "V toggles the hover assist on")
	heli.test_lift = 1.0
	var climbed := await _wait_until(func() -> bool: return heli.global_position.y - heli._ground_y() > 6.0, 5.0)
	heli.test_lift = 0.0
	_check(climbed, "the flight-systems helicopter climbs")
	heli.test_forward = 1.0
	await get_tree().create_timer(1.8).timeout
	_check(heli.translational_lift > 0.15, "translational lift builds with airspeed")
	heli.test_forward = 0.0
	var braked: bool = await _wait_until(func() -> bool: return heli.get_horizontal_speed() < 1.2, 6.0)
	_check(braked, "hover assist brakes drift to a stop")
	_check(absf(heli._velocity_y) < 0.8, "hover assist holds altitude with no lift input")
	# The chase camera must stay rock steady in climb/descent/acceleration:
	# even with trauma latched, no shake offset or banking roll is applied.
	heli._trauma = 1.0
	heli._process(1.0 / 60.0)
	_check(heli.get_camera().global_position.distance_to(heli._cam_anchor) < 0.001, "the camera applies no shake offset on top of the spring anchor")
	heli._trauma = 0.0
	var basis_before: Basis = heli.get_camera().global_basis
	for i in 30:
		heli._process(1.0 / 60.0)
	_check(heli.get_camera().global_basis.get_rotation_quaternion().angle_to(basis_before.get_rotation_quaternion()) < 0.35, "the camera horizon does not roll or accumulate while flying straight")
	var key_x := InputEventKey.new()
	key_x.physical_keycode = KEY_X
	key_x.pressed = true
	heli._unhandled_input(key_x)
	_check(heli.camera_mode == heli.CAMERA_MODE_CLOSE, "X cycles to the close camera")
	var key_l := InputEventKey.new()
	key_l.physical_keycode = KEY_L
	key_l.pressed = true
	heli._unhandled_input(key_l)
	_check(not heli.landing_light_on and not heli._landing_light.visible, "L toggles the landing spotlight off")
	heli._unhandled_input(key_l)
	_check(heli.landing_light_on and heli._landing_light.visible, "L toggles the landing spotlight back on")
	_check(heli._rotor_sound.playing, "the steady rotor loop keeps playing in cruise")
	var vol_before: float = heli._rotor_sound.volume_db
	for i in 30:
		heli._update_rotor_sound()
	_check(absf(heli._rotor_sound.volume_db - vol_before) < 1.6, "the rotor volume stays steady in cruise, with no fly-by swell")
	# Ground effect fades with height instead of snapping at touchdown.
	heli.global_position.y = heli._ground_y() + 4.0
	heli.landed = false
	heli._velocity_h = Vector3.ZERO
	heli._velocity_y = 0.0
	heli._update_ground_effect()
	var near_effect: float = heli.ground_effect_strength
	heli.global_position.y = heli._ground_y() + 90.0
	heli._update_ground_effect()
	_check(near_effect > 0.2 and heli.ground_effect_strength < 0.02, "ground effect is strongest low and fades with height")
	# Fast vertical descent at low speed near the ground enters VRS; forward
	# flight recovers out of it.
	heli.global_position.y = heli._ground_y() + 6.0
	heli._velocity_h = Vector3.ZERO
	heli._velocity_y = -8.0
	heli._update_vrs(1.0 / 60.0, 0.0, false)
	_check(heli._vrs_state > 0.0, "a slow steep descent builds vortex-ring state")
	heli._velocity_y = 4.0
	heli._update_vrs(1.0 / 60.0, 1.0, false)
	_check(heli._vrs_state < 0.05 or not heli.is_vrs_active(), "forward flight recovers from vortex-ring state")
	# A low, slow bail-out auto-lands the empty helicopter instead of wrecking it.
	heli.global_position.y = heli._ground_y() + 5.0
	heli._velocity_h = Vector3.ZERO
	heli._velocity_y = -1.0
	heli.landed = false
	heli._touchdown_latched = false
	heli.bail_out()
	_check(heli.last_bail_safe and heli.is_pilotless_autolanding(), "a low slow bail-out engages the auto-land")
	var autolanded: bool = await _wait_until(func() -> bool: return heli.landed and not heli.is_pilotless_autolanding(), 12.0)
	_check(autolanded and not heli.crashed and heli.health > 0.0, "the auto-landed helicopter rests intact and repairable by mounting")
	# Hard touchdown feeds camera trauma through Main, soft ones do not.
	heli.setup(main.world)
	_teleport_player_beside_heli()
	_check(main._toggle_heli_mount(), "mounting for the touchdown test")
	heli.test_lift = 1.0
	var up_ok: bool = await _wait_until(func() -> bool: return heli.global_position.y - heli._ground_y() > 10.0, 6.0)
	heli.test_lift = 0.0
	_check(up_ok, "the touchdown-test helicopter reaches altitude")
	var trauma_before: float = heli._trauma
	main._on_heli_touchdown(9.0)
	_check(heli._trauma > trauma_before, "a hard touchdown adds camera trauma")
	heli._trauma = trauma_before
	main._on_heli_touchdown(0.7)
	_check(absf(heli._trauma - trauma_before) < 0.001, "a soft touchdown adds no camera trauma")
	_check(main._try_exit_heli() or heli.landed, "exiting after the flight-systems test works")
	heli.setup(main.world)


func _test_surface_landing() -> void:
	# The heli must sit ON structures (base roof, warehouse floor, mesa top)
	# instead of sinking through them to the terrain.
	heli.setup(main.world)
	main._wood = 300
	main._money = 5_000_000
	var built: Dictionary = main.build_base()
	_check(bool(built.get("built", false)), "base built for the roof landing test")
	var roof_pos: Vector3 = main.base_system.get_roof_position()
	heli.global_position = roof_pos + Vector3(0.0, 12.0, 0.0)
	var roof_ground: float = heli._ground_y()
	var roof_terrain: float = main.world.height_at(roof_pos.x, roof_pos.z) + heli.SKID_OFFSET
	_check(roof_ground > roof_terrain + 4.0, "the helicopter ground probe finds the base roof")
	var ws = main.warehouse_system
	for ring_radius in [18.0, 26.0, 34.0]:
		var placed := false
		for i in 12:
			var ang := TAU * float(i) / 12.0
			ws.start_placing()
			ws.update_preview_at(cos(ang) * ring_radius, sin(ang) * ring_radius, 0.0)
			if ws.placement_valid and ws.confirm_placement():
				ws.advance_build(10.0)
				placed = true
				break
			ws.cancel_placing()
		if placed:
			break
	var wh_pos: Vector3 = ws.get_site_position()
	heli.global_position = wh_pos + Vector3(0.0, 10.0, 0.0)
	var wh_ground: float = heli._ground_y()
	var wh_terrain: float = main.world.height_at(wh_pos.x, wh_pos.z) + heli.SKID_OFFSET
	_check(wh_ground > wh_terrain + 0.2, "the helicopter ground probe finds the warehouse floor")
	var mesa: Dictionary = main.world.mesa_colliders[0]
	heli.global_position = Vector3(float(mesa["x"]), float(mesa["top"]) + 14.0, float(mesa["z"]))
	var mesa_ground: float = heli._ground_y()
	_check(absf(mesa_ground - (float(mesa["top"]) + heli.SKID_OFFSET)) < 1.5, "the helicopter can land on a mesa top")
	var summits: Array = main.world.get_main_peak_summits()
	if not summits.is_empty():
		var summit_pos: Vector3 = summits[0]
		heli.global_position = summit_pos + Vector3(0.0, 18.0, 0.0)
		var summit_ground: float = heli._ground_y()
		_check(absf(summit_ground - (summit_pos.y + heli.SKID_OFFSET)) < 2.0, "the helicopter can land on a mountain summit")
	heli.setup(main.world)


func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < timeout_seconds:
		if bool(condition.call()):
			return true
		await get_tree().physics_frame
		elapsed += 1.0 / 60.0
	return bool(condition.call())
