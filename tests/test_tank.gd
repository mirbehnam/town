extends Node
## Integration test: the player Karrar tank — model, parking, F mount, driving,
## turret/gun animation, camera smoothing, cannon shells, health bar, damage,
## destruction, repair, audio and save round-trip.

const SaveServiceScript := preload("res://scripts/save_service.gd")

var main
var tank
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 180.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		print("TANK TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.6).timeout
	main._start_game()
	await get_tree().process_frame
	tank = main.tank

	_test_parked()
	await _test_f_mounts_when_near()
	await _test_driving()
	await _test_turret_and_gun()
	await _test_camera_smoothing()
	await _test_cannon_and_plane_kill()
	await _test_health_damage_and_bar()
	await _test_destruction_and_repair()
	await _test_save_roundtrip()
	await _test_tree_crush()
	_test_audio_streams()

	if _failures == 0:
		print("TANK TESTS PASSED")
	else:
		print("TANK TESTS FAILED: ", _failures)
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


func _teleport_player_beside_tank() -> void:
	var right: Vector3 = tank.global_basis.x.normalized()
	main.player.global_position = tank.global_position + right * 7.0 + Vector3(0.0, 0.6, 0.0)
	main.player.velocity = Vector3.ZERO


func _test_parked() -> void:
	_check(tank != null, "the scene owns a Karrar tank")
	if tank == null:
		return
	_check(tank._model != null, "the tank GLB model loaded")
	_check(tank._model.get_node_or_null("turret_core") != null, "the model has a turret")
	_check(tank._model.get_node_or_null("gun_muzzle_bore") != null, "the model has the 125 mm gun")
	_check(tank._model.get_node_or_null("roadwheel_tires_0") != null, "the model has road wheels")
	_check(tank._turret_parts.size() > 40, "turret/gun parts are classified for animation")
	_check(tank._wheel_parts.size() >= 40, "road wheels are classified for rolling animation")
	var baked_collision := false
	for child in tank._model.get_children():
		if child is CollisionObject3D or child is CollisionShape3D:
			baked_collision = true
	_check(not baked_collision, "the baked GLB collision body was removed")
	var flat := Vector2(tank.global_position.x, tank.global_position.z)
	_check(flat.length() > 30.0 and flat.length() < 110.0, "the tank parks near camp, outside the base ring")
	var terrain: float = main.world.height_at(tank.global_position.x, tank.global_position.z)
	_check(absf(tank.global_position.y - terrain) < 1.2, "the parked tank sits on the terrain")
	_check(tank.landed and not tank.piloted, "the tank starts parked and unpiloted")
	_check(not tank._collision_shape.disabled, "the parked tank collider is active")
	_check(not tank.is_near(main.player.global_position), "the spawn point is outside tank mount range")


func _test_f_mounts_when_near() -> void:
	_teleport_player_beside_tank()
	_check(tank.is_near(main.player.global_position), "standing beside the tank is inside mount range")
	main._unhandled_input(_f_event())
	_check(tank.piloted, "F beside the tank mounts it")
	_check(main.player.mounted, "the soldier rides the tank")
	_check(tank.get_camera().current, "the tank camera takes over")
	_check(not main.player.get_camera().current, "the soldier camera releases")
	_check(tank._collision_shape.disabled, "the tank collider disables while driving")
	main._update_gameplay_ui(0.2)
	main.hud._refresh_tank_bar_visibility()
	_check(main.hud._tank_bar_requested and main.hud._tank_panel.visible, "the tank health bar appears while driving")
	_check(not main.hud._reticle.visible, "no aiming marker or crosshair is shown for the tank")
	_check(not main.hud.has_method("set_impact_marker"), "the HUD has no tank impact marker")
	_check(not tank.has_method("get_aim_preview_point"), "the tank has no aim-preview marker helper")
	await get_tree().create_timer(1.4).timeout
	_check(tank._engine_level > 0.8, "the tank engine spools up after mounting")
	_check(tank._engine_sound.playing, "the tank engine loop plays")


func _test_driving() -> void:
	var start: Vector3 = tank.global_position
	tank.test_drive = 1.0
	await get_tree().create_timer(1.5).timeout
	tank.test_drive = 0.0
	var moved := Vector2(tank.global_position.x - start.x, tank.global_position.z - start.z).length()
	_check(moved > 3.0, "W drives the tank across the desert")
	_check(tank.get_speed() > 2.0, "the tank carries forward speed")
	_check(absf(tank._track_phase) > 3.0, "the road wheels/track animation rolled")
	_check(tank._track_sound.playing, "the track-clatter loop plays while rolling")
	_check(tank._track_dust_level > 0.1 and tank._track_dust_left.emitting and tank._track_dust_right.emitting, "track dust emitters run while rolling")
	_check(tank._exhaust.emitting, "engine exhaust smoke runs while driving")
	var terrain: float = main.world.height_at(tank.global_position.x, tank.global_position.z)
	_check(absf(tank.global_position.y - terrain) < 1.2, "the driving tank follows the terrain height")
	_check(absf(tank._body.rotation.x) < 0.6 and absf(tank._body.rotation.z) < 0.6, "the hull pitches/rolls with the terrain")
	var yaw_before: float = tank._yaw
	tank.test_steer = 1.0
	await get_tree().create_timer(0.8).timeout
	tank.test_steer = 0.0
	_check(absf(wrapf(tank._yaw - yaw_before, -PI, PI)) > 0.2, "A/D turns the tank hull")
	tank.test_drive = 0.0
	await get_tree().create_timer(0.7).timeout
	_check(absf(tank.get_speed()) < 0.2, "the tank brakes to a stop")


func _test_turret_and_gun() -> void:
	var turret_node: Node3D = tank._model.get_node_or_null("turret_core") as Node3D
	var turret_before: Transform3D = turret_node.transform
	tank._turret_yaw_target = 1.1
	await get_tree().create_timer(1.0).timeout
	_check(tank.get_turret_yaw() > 0.95, "the mouse target traverses the turret")
	_check(not turret_node.transform.is_equal_approx(turret_before), "the turret meshes visibly rotate")
	var muzzle_y_before: float = tank.get_muzzle_position().y
	tank._gun_elev_target = 0.3
	await get_tree().create_timer(0.9).timeout
	_check(tank.get_gun_elevation() > 0.24, "the gun elevates with the mouse")
	var aim: Vector3 = tank.get_aim_direction()
	_check(aim.y > 0.2, "the barrel aims upward when elevated")
	_check(tank.get_muzzle_position().y > muzzle_y_before + 0.3, "the muzzle rises with the elevation")
	tank._turret_yaw_target = 0.0
	tank._gun_elev_target = 0.0
	await get_tree().create_timer(1.2).timeout
	_check(absf(tank.get_turret_yaw()) < 0.15 and absf(tank.get_gun_elevation()) < 0.06, "the turret and gun return forward")


func _test_camera_smoothing() -> void:
	# Freeze the simulation, snap the turret by a large angle (as a fast mouse
	# traverse would) and step the camera manually: it must ease instead of
	# snapping or sliding through the hull.
	tank.set_physics_process(false)
	tank.set_process(false)
	var cam: Camera3D = tank.get_camera()
	var prev_pos: Vector3 = cam.global_position
	var prev_fwd: Vector3 = -cam.global_basis.z.normalized()
	var max_angle := 0.0
	var max_step := 0.0
	var min_dist := INF
	var target_heading_before: float = tank._cam_heading
	tank._turret_yaw = 1.2
	for i in 90:
		tank._process(1.0 / 60.0)
		var fwd: Vector3 = -cam.global_basis.z.normalized()
		max_angle = maxf(max_angle, acos(clampf(prev_fwd.dot(fwd), -1.0, 1.0)))
		max_step = maxf(max_step, cam.global_position.distance_to(prev_pos))
		min_dist = minf(min_dist, cam.global_position.distance_to(tank.global_position))
		prev_fwd = fwd
		prev_pos = cam.global_position
	print("TANK CAMERA max_angle=", snappedf(max_angle, 0.001), " max_step=", snappedf(max_step, 0.001), " min_dist=", snappedf(min_dist, 0.001))
	_check(max_angle < 0.30, "a turret traverse swings the chase camera without snapping")
	_check(max_step < 2.5, "a turret traverse swings the camera without teleporting")
	_check(min_dist > 4.5, "the orbiting tank camera never swings through the hull")
	_check(cam.global_basis.is_orthonormal(), "the smoothed tank camera basis stays a pure rotation")
	_check(absf(wrapf(tank._cam_heading - target_heading_before, -PI, PI)) > 0.5, "the camera actually follows the traversing turret")

	# Terrain bumps must not yank the camera vertically: a 2 m hull jump moves
	# the smoothed camera only a few centimetres on the first frame, then the
	# heavy vertical filter catches up over the following second.
	var base_y: float = tank.global_position.y
	var cam_y_before: float = cam.global_position.y
	tank.global_position.y = base_y + 2.0
	tank.reset_physics_interpolation()
	tank._process(1.0 / 60.0)
	var cam_step: float = absf(cam.global_position.y - cam_y_before)
	_check(cam_step < 0.2, "a terrain bump does not yank the tank camera vertically")
	for i in 120:
		tank._process(1.0 / 60.0)
	_check(cam.global_position.y > cam_y_before + 0.8, "the camera smoothly catches up after the bump")
	tank.global_position.y = base_y
	tank.reset_physics_interpolation()
	tank._cam_follow.y = base_y
	tank._cam_anchor.y = base_y + tank.CAMERA_HEIGHT
	tank._turret_yaw = 0.0
	tank._turret_yaw_target = 0.0
	tank._cam_heading = tank._yaw
	tank._cam_snap = true
	tank.set_physics_process(true)
	tank.set_process(true)
	await get_tree().process_frame


func _test_cannon_and_plane_kill() -> void:
	# Park a plane directly in front of the muzzle and fire the 125 mm shell.
	var plane: EnemyAircraft = main.planes[0]
	plane.set_physics_process(false)
	plane.alive = true
	plane.dying = false
	plane.health = 100.0
	var muzzle: Vector3 = tank.get_muzzle_position()
	plane.global_position = muzzle + tank.get_aim_direction() * 10.0 + Vector3(0.0, 0.3, 0.0)
	var shots_before: int = main._shots
	var bore := tank._model.get_node_or_null("gun_muzzle_bore") as Node3D
	var bore_before: Transform3D = bore.transform if bore != null else Transform3D.IDENTITY
	var fired: bool = tank.try_fire()
	_check(fired, "left click / Space fires the 125 mm cannon")
	_check(tank._recoil > 0.9 and tank._recoil_pitch > 0.9, "firing kicks the barrel back and rocks the hull on its suspension")
	_check(tank._muzzle_light != null and tank._muzzle_light.light_energy > 0.5, "firing flashes the muzzle light")
	_check(tank._fire_smoke != null, "the firing smoke burst emitter exists")
	await get_tree().process_frame
	if bore != null:
		_check(not bore.transform.is_equal_approx(bore_before), "the barrel visibly recoils on the model")
	_check(main._shots == shots_before + 1, "the cannon shot is counted")
	var shell_active := false
	for entry in main._shells:
		if float(entry["life"]) > 0.0 and (entry["mesh"] as MeshInstance3D).visible:
			shell_active = true
	_check(shell_active, "a visible shell flies from the muzzle")
	_check(tank._fire_cooldown > 2.0, "the main gun has a reload cooldown")
	_check(not tank.try_fire(), "firing again during the cooldown is rejected")
	await get_tree().create_timer(0.4).timeout
	_check(plane.health <= 0.0, "a direct 125 mm hit destroys a fighter with one shell")
	_check(main._impact_events >= 1, "shell impact triggers the upgraded explosion event")
	_check(main.find_children("ImpactSmoke*", "", true, false).size() >= 1, "shell impact leaves a lingering smoke cloud")
	plane.set_physics_process(true)
	plane.respawn()


func _test_health_damage_and_bar() -> void:
	tank.health = tank.MAX_HEALTH
	_check(tank.MAX_HEALTH >= 500.0, "the tank has increased armour health")
	var dealt: float = tank.apply_damage(tank.MAX_HEALTH * 0.6)
	_check(absf(dealt - tank.MAX_HEALTH * 0.6) < 0.01 and absf(tank.health - tank.MAX_HEALTH * 0.4) < 0.01, "hits remove tank armour")
	main._update_gameplay_ui(0.2)
	main.hud._refresh_tank_bar_visibility()
	_check(absf(main.hud._tank_bar.max_value - tank.MAX_HEALTH) < 0.01, "the health bar uses the increased tank armour maximum")
	_check(absf(main.hud._tank_bar.value - tank.health) < 0.01, "the health bar tracks tank damage")
	_check(main.hud._tank_value_label.text.contains("۴۰"), "the health bar shows the armour percentage")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(tank._smoke.emitting, "a damaged tank smokes from the engine deck")
	var health_before: float = tank.health
	var entry: Dictionary = main._find_free(main._enemy_bullets)
	if not entry.is_empty():
		var center: Vector3 = tank.global_position + Vector3(0.0, 1.6, 0.0)
		var mesh: MeshInstance3D = entry["mesh"]
		mesh.visible = true
		mesh.global_position = center + Vector3(0.0, 6.0, 0.0)
		entry["vel"] = Vector3(0.0, -140.0, 0.0)
		entry["life"] = 1.0
		main._update_enemy_bullets(0.1)
	_check(tank.health < health_before, "enemy aircraft fire damages the crewed tank")


func _test_destruction_and_repair() -> void:
	tank.apply_damage(tank.MAX_HEALTH + 50.0)
	_check(tank.health <= 0.0 and tank.crashed, "zero armour disables the tank")
	await get_tree().physics_frame
	_check(tank._smoke.emitting and tank._fire.emitting, "the disabled tank smokes and burns")
	_check(not tank.try_fire(), "a disabled tank cannot fire")
	var frozen_pos: Vector3 = tank.global_position
	tank.test_drive = 1.0
	await get_tree().create_timer(0.7).timeout
	tank.test_drive = 0.0
	_check(tank.global_position.distance_to(frozen_pos) < 0.3, "a disabled tank cannot drive")
	_check(tank.can_exit(), "the driver can climb out of the disabled tank")
	_check(main._try_exit_tank(), "F exits the disabled tank")
	_check(not tank.piloted and not main.player.mounted, "the soldier is back on foot")
	_check(main.player.get_camera().current, "the soldier camera returns")
	_check(not main.hud._reticle.visible, "no aiming marker remains visible after dismounting")
	_teleport_player_beside_tank()
	main._try_chop_or_repair()
	_check(main._repairing_tank, "R beside the wreck starts the tank repair")
	var repaired := await _wait_until(func() -> bool: return not main._repairing_tank and tank.health >= tank.MAX_HEALTH - 0.5, 35.0)
	_check(repaired, "the tank repair finishes and restores full armour")
	_check(not tank.crashed, "the repaired tank runs again")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(not tank._smoke.emitting, "smoke stops after the tank repair")


func _test_save_roundtrip() -> void:
	var pad: Vector3 = tank.pad_position
	tank.restore({"pos": [pad.x + 7.0, 999.0, pad.z - 5.0], "yaw": 1.15, "health": 150.0, "turret": 0.6, "elev": 0.2})
	_check(absf(tank._yaw - 1.15) < 0.001, "the tank heading round-trips through save data")
	_check(absf(tank.health - 150.0) < 0.01, "the tank armour round-trips through save data")
	_check(absf(tank.get_turret_yaw() - 0.6) < 0.01 and absf(tank.get_gun_elevation() - 0.2) < 0.01, "the turret state round-trips through save data")
	var expected_y: float = main.world.height_at(tank.global_position.x, tank.global_position.z)
	_check(absf(tank.global_position.y - expected_y) < 1.2, "a restored tank snaps to the terrain")
	var data: Dictionary = tank.get_save_data()
	tank.restore({"pos": [0.0, 0.0, 0.0], "yaw": 0.0})
	tank.restore(data)
	_check(absf(tank._yaw - 1.15) < 0.001 and absf(tank.health - 150.0) < 0.01, "get_save_data/restore keeps the tank state")
	var payload: Dictionary = SaveServiceScript.collect(main)
	_check(payload.has("tank") and not (payload["tank"] as Dictionary).is_empty(), "the save payload includes the tank")
	_teleport_player_beside_tank()
	_check(main._toggle_tank_mount(), "mounting for the save-block test")
	_check(SaveServiceScript.can_save(main).contains("تانک"), "saving is blocked while driving the tank")
	_check(main._exit_tank(true), "a forced exit works for save/load preparation")
	_check(not tank.piloted, "the tank is parked after the forced exit")
	tank.setup(main.world, main.fx)


func _test_tree_crush() -> void:
	var before_count := 0
	for entry in main.world.trees:
		if String(entry["state"]) == "standing":
			before_count += 1
	if before_count == 0:
		_check(true, "tree crush skipped: no standing trees")
		return
	# Mount and drive straight through the nearest standing tree.
	var target_tree: Dictionary = {}
	for entry in main.world.trees:
		if String(entry["state"]) == "standing":
			target_tree = entry
			break
	var tree_pos: Vector3 = target_tree["pos"]
	tank.global_position = tree_pos + Vector3(0.0, 0.0, 9.0)
	tank._yaw = 0.0
	tank.rotation.y = 0.0
	tank.settle_to_ground()
	tank.reset_physics_interpolation()
	_teleport_player_beside_tank()
	_check(main._toggle_tank_mount(), "mounting for the tree-crush test")
	tank.test_drive = 1.0
	var crushed := await _wait_until(func() -> bool:
		var count := 0
		for entry in main.world.trees:
			if String(entry["state"]) == "standing":
				count += 1
		return count < before_count
	, 6.0)
	tank.test_drive = 0.0
	_check(crushed, "driving the tank topples trees in its path")
	await get_tree().create_timer(0.6).timeout
	main._exit_tank(true)
	tank.setup(main.world, main.fx)


func _test_audio_streams() -> void:
	_check(Sfx._tank_engine_stream != null, "the tank engine loop stream is loaded")
	_check(Sfx._tank_tracks_stream != null, "the track-clatter stream is loaded")
	_check(Sfx._tank_cannon_stream != null, "the 125 mm cannon stream is loaded")
	_check(Sfx._tank_gear_stream != null, "the tank gear-shift stream is loaded")
	_check(Sfx._tank_explosion_stream != null, "the tank explosion stream is loaded")


func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < timeout_seconds:
		if bool(condition.call()):
			return true
		await get_tree().physics_frame
		elapsed += 1.0 / 60.0
	return bool(condition.call())
