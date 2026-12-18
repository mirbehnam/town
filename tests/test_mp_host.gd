extends Node
## Two-process co-op test (host side): run together with test_mp_client.tscn.
## Hosts on 127.0.0.1:7779, builds a warehouse + base, then verifies the
## joiner's replica, movement replication, shared deposit and NPC command.

const READY_PATH := "res://mp_host_ready.txt"
const DONE_PATH := "res://mp_client_done.txt"
const PORT := 7779

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 150.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		print("MP HOST TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	for marker in [READY_PATH, DONE_PATH]:
		if FileAccess.file_exists(ProjectSettings.globalize_path(marker)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(marker))

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.6).timeout
	main._start_game()
	await get_tree().process_frame

	_build_test_assets()
	_check(main.net_session.host_game(PORT), "the host starts listening")
	var ready_file := FileAccess.open(READY_PATH, FileAccess.WRITE)
	if ready_file != null:
		ready_file.store_string("ready")
		ready_file.close()
	print("MP HOST READY")

	await _test_joiner_arrives()
	await _test_joiner_moves()
	await _test_shared_deposit()
	await _test_npc_command_intent()

	if _failures == 0:
		print("MP HOST TESTS PASSED")
	else:
		print("MP HOST TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _build_test_assets() -> void:
	main._wood = 300
	main._money = 5_000_000
	var ws = main.warehouse_system
	var built_floor := false
	for ring_radius in [18.0, 24.0, 30.0, 38.0, 48.0]:
		if built_floor:
			break
		for i in 12:
			if built_floor:
				break
			var ang := TAU * float(i) / 12.0
			var site := Vector2(cos(ang) * ring_radius, sin(ang) * ring_radius)
			ws.start_placing()
			ws.update_preview_at(site.x, site.y, 0.0)
			if ws.placement_valid and ws.confirm_placement():
				ws.advance_build(10.0) # a warehouse only counts once built
				built_floor = true
			else:
				ws.cancel_placing()
	_check(ws.get_count() >= 1, "host built a warehouse floor for the deposit test")
	var built: Dictionary = main.build_base()
	_check(bool(built.get("built", false)), "host built the base so NPCs exist")
	main._money = 5_000_000


func _remotes_spawn() -> bool:
	return main.net_sync.has_remote_player()


func _test_joiner_arrives() -> void:
	var joined := await _wait_until(_remotes_spawn, 40.0)
	_check(joined, "the joiner's soldier replica appears on the host")
	if not joined:
		return
	var replica = main.net_sync.get_remote_soldier()
	var spawn_flat := Vector2(-26.0, 22.0)
	var dist := Vector2(replica.global_position.x, replica.global_position.z).distance_to(spawn_flat)
	_check(dist < 8.0, "the joiner spawns away from the host spawn point")


func _test_joiner_moves() -> void:
	if not main.net_sync.has_remote_player():
		_check(false, "joiner movement (no replica)")
		return
	var replica = main.net_sync.get_remote_soldier()
	var start_pos: Vector3 = replica.global_position
	var moved := await _wait_until(func() -> bool:
		return replica.global_position.distance_to(start_pos) > 6.0, 25.0)
	_check(moved, "joiner movement replicates to the host")


func _test_shared_deposit() -> void:
	var deposited := await _wait_until(func() -> bool:
		return main.get_stored_stock(0) >= 10, 25.0)
	_check(deposited, "the joiner's deposited wood lands in the shared warehouse")


func _test_npc_command_intent() -> void:
	var villagers: Array = main.base_system.get_villagers()
	_check(villagers.size() >= 1, "the base has villagers to command")
	if villagers.is_empty():
		return
	var npc = villagers[0]
	var start_pos: Vector3 = npc.global_position
	var acted := await _wait_until(func() -> bool:
		return npc.global_position.distance_to(start_pos) > 2.0 or int(npc.carry_type) >= 0, 20.0)
	_check(acted, "the joiner's NPC command moves a villager on the host")


func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < timeout_seconds:
		if bool(condition.call()):
			return true
		await get_tree().physics_frame
		elapsed += 1.0 / 60.0
	return bool(condition.call())
