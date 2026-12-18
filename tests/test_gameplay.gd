extends Node
## Dev-only gameplay integration test.

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.6).timeout

	main._start_game()

	var initial_alive := 0
	var initial_near := 0
	for plane in main.planes:
		if plane.alive and plane.visible:
			initial_alive += 1
		if plane.global_position.length() < 130.0:
			initial_near += 1
	_check(main.planes.size() == 5, "the battle begins with five aircraft")
	_check(initial_alive == 5, "all five aircraft are active at the start")
	_check(initial_near == 5, "all five aircraft begin near the base")

	for i in range(1, main.planes.size()):
		main.planes[i].set_physics_process(false)

	main.player.global_position = Vector3(0.0, 0.2, -10.0)
	main._toggle_mount()
	_check(main.gun.mounted, "player mounts the ZPU-4")
	_check(main.gun.get_camera().current, "gun camera becomes current")

	await _test_plane_kill()
	await _test_overheat()
	await _test_repair()
	await _test_death()

	_check(not main.planes[0].alive and not main.planes[0].visible, "destroyed aircraft never respawns")
	_check(main.planes.size() == 5, "no replacement aircraft are generated")

	if _failures == 0:
		print("TESTS PASSED")
	else:
		print("TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _test_plane_kill() -> void:
	var plane = main.planes[0]
	plane.set_physics_process(false)
	plane.global_position = Vector3(0.0, 8.0, 60.0)
	main.gun.elevation_degrees = 6.2
	main.gun._elevation.rotation.x = -deg_to_rad(6.2)

	for i in 8:
		main.gun.try_fire()
		await get_tree().create_timer(0.12).timeout
	await get_tree().create_timer(0.6).timeout

	_check(not plane.alive, "player bullets shoot down an aircraft")
	_check(main._kills == 1, "kill counter increments")
	_check(main._score == 100, "score rewards a kill")


func _test_overheat() -> void:
	main.gun.heat = 0.0
	main.gun.overheated = false
	for i in 40:
		main.gun.try_fire()
		await get_tree().create_timer(0.12).timeout
	_check(main.gun.overheated, "sustained fire overheats the barrels")
	_check(not main.gun.try_fire(), "overheated gun refuses to fire")
	await get_tree().create_timer(1.2).timeout
	_check(main.gun.overheated, "gun stays locked while the barrels are hot")
	await get_tree().create_timer(3.6).timeout
	_check(not main.gun.overheated, "barrels unlock after cooling down")


func _test_repair() -> void:
	main.gun.overheated = false
	main.gun.heat = 0.0
	main.gun.apply_damage(55.0)
	_check(main.gun.health <= 45.5 and main.gun.health >= 44.5, "gun takes damage")
	main.gun.begin_repair()
	_check(main.gun.repairing, "repair starts")
	await get_tree().create_timer(2.0).timeout
	_check(main.gun.health > 50.0, "repair restores health over time")

	main.gun.repairing = false
	main.gun.apply_damage(200.0)
	_check(main.gun.destroyed_flag, "gun is disabled at zero health")
	main.gun.begin_repair()
	_check(main.gun.repairing, "a destroyed gun can be repaired")
	main.gun._repair_start_health = 0.0
	main.gun._repair_elapsed = 14.85
	await get_tree().create_timer(0.4).timeout
	_check(main.gun.health >= 99.0 and not main.gun.destroyed_flag, "repair revives the gun")


func _test_death() -> void:
	main._set_paused(true)
	_check(get_tree().paused and int(main.state) == 2, "pause stops the game")
	main._set_paused(false)
	_check(not get_tree().paused and int(main.state) == 1, "resume continues the game")

	if not main.gun.mounted:
		main._toggle_mount()
	_check(main.gun.mounted, "player can remount after repairs")
	main._toggle_mount()
	_check(not main.gun.mounted, "player dismounts")
	_check(main.player.get_camera().current, "player camera returns")
	main.player.take_damage(200.0)
	await get_tree().process_frame
	_check(int(main.state) == 3, "player death ends the game")
