extends Node
## Two-process LAN test (host side): hosts a site-ID LAN game from the main
## menu, verifies the host's default castle is built at site 1, then verifies
## the joiner's default castle is built and replicated at a free site ID.

const READY_PATH := "res://mp_castle_host_ready.txt"
const DONE_PATH := "res://mp_castle_client_done.txt"
const PORT := 7782

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 140.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		print("MP CASTLE HOST TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()
	for marker in [READY_PATH, DONE_PATH]:
		if FileAccess.file_exists(ProjectSettings.globalize_path(marker)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(marker))

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.8).timeout
	_check(main.main_menu != null and main.main_menu.visible, "host opens on the Stronghold-style main menu")
	_check(main.start_lan_host(PORT, 1), "host starts a LAN game with castle site ID 1")
	_check(main.state == main.State.PLAYING, "host enters the playing state")
	_check(main.castle_site_system.is_occupied(1), "host default castle is built at site 1")
	var host_castle: Node3D = main.castle_site_system.get_castle(1)
	_check(host_castle != null, "host castle node exists")
	if host_castle != null:
		var label := host_castle.get_node_or_null("OwnerLabel") as Label3D
		_check(label != null and label.text.contains("میزبان") and label.text.contains("۱"), "host castle label shows the host and site 1")
	var host_site_pos: Vector3 = main.world.get_castle_site_position(1)
	var host_spawn_dist: float = Vector2(main.player.global_position.x - host_site_pos.x, main.player.global_position.z - host_site_pos.z).length()
	_check(host_spawn_dist > 20.0 and host_spawn_dist < 42.0, "host soldier spawns outside the castle gate")
	var ready_file := FileAccess.open(READY_PATH, FileAccess.WRITE)
	if ready_file != null:
		ready_file.store_string("ready")
		ready_file.close()
	print("MP CASTLE HOST READY")

	var joined := await _wait_until(func() -> bool: return main.net_sync.has_remote_player(), 40.0)
	_check(joined, "joiner replica arrives on the host")
	var second_castle_ready := await _wait_until(func() -> bool: return main.castle_site_system.get_castle_count() >= 2, 20.0)
	_check(second_castle_ready, "joiner's default castle is built on the host")
	_check(main.castle_site_system.is_occupied(1), "host castle stays at site 1")
	_check(main.castle_site_system.is_occupied(2), "joiner's conflicting site 1 pick is reassigned to free site 2")
	var client_castle: Node3D = main.castle_site_system.get_castle(2)
	_check(client_castle != null, "client castle node exists at site 2")
	if client_castle != null:
		var label2 := client_castle.get_node_or_null("OwnerLabel") as Label3D
		_check(label2 != null and label2.text.contains("بازیکن") and label2.text.contains("۲"), "client castle label shows player 2 and site 2")
		var banners := client_castle.find_child("banners", true, false) as MeshInstance3D
		_check(banners != null and banners.material_override is StandardMaterial3D, "client castle banners have a material")
		if banners != null and banners.material_override is StandardMaterial3D:
			var bm := banners.material_override as StandardMaterial3D
			_check(bm.albedo_color.b > 0.55 and bm.albedo_color.r < 0.25, "client castle banner is blue")
		var site2: Dictionary = main.world.get_castle_site_by_id(2)
		_check(Vector2(client_castle.global_position.x - float(site2["x"]), client_castle.global_position.z - float(site2["z"])).length() < 1.0, "client castle is placed at site 2 centre")
	if main.net_sync.has_remote_player():
		var replica = main.net_sync.get_remote_soldier()
		var site2_pos: Vector3 = main.world.get_castle_site_position(2)
		var dist: float = Vector2(replica.global_position.x - site2_pos.x, replica.global_position.z - site2_pos.z).length()
		_check(dist > 15.0 and dist < 55.0, "joiner replica appears by the site 2 castle")
	# Keep the host networking alive (and ticking physics) while the joiner
	# receives and checks the replicated castles and transforms.
	await _wait_until(func() -> bool: return false, 4.0)

	if _failures == 0:
		print("MP CASTLE HOST TESTS PASSED")
	else:
		print("MP CASTLE HOST TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < timeout_seconds:
		if bool(condition.call()):
			return true
		await get_tree().physics_frame
		elapsed += 1.0 / 60.0
	return bool(condition.call())
