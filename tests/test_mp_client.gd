extends Node
## Two-process co-op test (joiner side): run together with test_mp_host.tscn.
## Waits for the host marker, joins the game, spawns at the joiner point,
## sees the host replica + shared warehouse snapshot, moves, deposits wood
## through the host and orders a villager.

const READY_PATH := "res://mp_host_ready.txt"
const DONE_PATH := "res://mp_client_done.txt"
const PORT := 7779

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 120.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		print("MP CLIENT TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	var ready_seen := await _wait_until(func() -> bool:
		return FileAccess.file_exists(ProjectSettings.globalize_path(READY_PATH)), 45.0)
	_check(ready_seen, "the host marker appears")
	if not ready_seen:
		_finish()
		return

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.6).timeout
	main._start_game()
	await get_tree().process_frame

	_check(main.net_session.join_game("127.0.0.1", PORT), "the joiner connects to the host")
	var teleported := await _wait_until(func() -> bool:
		return Vector2(main.player.global_position.x, main.player.global_position.z).distance_to(Vector2(-26.0, 22.0)) < 6.0, 20.0)
	_check(teleported, "the joiner spawns at the away-from-camp point")
	var saw_host := await _wait_until(func() -> bool:
		return main.net_sync.has_remote_player(), 20.0)
	_check(saw_host, "the host soldier replica appears for the joiner")

	# Move east; the host replica check happens on the host process.
	main.player.global_position += Vector3(14.0, 0.5, 0.0)
	main.player.velocity = Vector3.ZERO
	await get_tree().create_timer(1.2).timeout

	var saw_warehouse := await _wait_until(func() -> bool:
		return main.warehouse_system.get_count() >= 1, 25.0)
	_check(saw_warehouse, "the shared warehouse snapshot arrives")
	if saw_warehouse:
		await _test_deposit()
	await _test_npc_command()

	var done_file := FileAccess.open(DONE_PATH, FileAccess.WRITE)
	if done_file != null:
		done_file.store_string("done")
		done_file.close()
	_finish()


func _finish() -> void:
	if _failures == 0:
		print("MP CLIENT TESTS PASSED")
	else:
		print("MP CLIENT TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _test_deposit() -> void:
	var wh_pos: Vector3 = main.warehouse_system.get_warehouse_position(0)
	main.player.global_position = wh_pos + Vector3(3.0, 0.5, 3.0)
	main.player.velocity = Vector3.ZERO
	main._wood = 10
	main.hud.set_resources(main._wood, main._iron, main._stone)
	await get_tree().process_frame
	main._warehouse_deposit()
	_check(main._wood < 10, "depositing empties the joiner backpack locally")
	await get_tree().create_timer(2.5).timeout


func _test_npc_command() -> void:
	var villagers: Array = main.base_system.get_villagers()
	if villagers.is_empty():
		_check(false, "villagers exist on the joiner after the base snapshot")
		return
	_check(main.net_sync.request_npc_command(0, "wood"), "the joiner forwards an NPC wood command")
	await get_tree().create_timer(1.0).timeout


func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < timeout_seconds:
		if bool(condition.call()):
			return true
		await get_tree().physics_frame
		elapsed += 1.0 / 60.0
	return bool(condition.call())
