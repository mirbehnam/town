extends Node
## Two-process LAN test (joiner side): joins from the Stronghold menu, picks
## the same site ID as the host (1) and verifies the host assigns a free site
## (2), builds both default castles and spawns the joiner at their own castle.

const READY_PATH := "res://mp_castle_host_ready.txt"
const DONE_PATH := "res://mp_castle_client_done.txt"
const PORT := 7782

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 120.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		print("MP CASTLE CLIENT TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	main.name = "Main"
	add_child(main)
	await get_tree().create_timer(0.8).timeout
	_check(main.main_menu != null and main.main_menu.visible, "joiner opens on the main menu")
	# Wait for host marker (host may still be starting).
	var ready_seen := await _wait_until(func() -> bool:
		return FileAccess.file_exists(ProjectSettings.globalize_path(READY_PATH)), 45.0)
	_check(ready_seen, "host ready marker appears")
	if not ready_seen:
		_finish()
		return
	_check(main.start_lan_join("127.0.0.1", PORT, 1), "joiner connects to the LAN host from the menu with site ID 1")
	_check(main.state == main.State.PLAYING, "joiner enters the playing state")
	var both_ready := await _wait_until(func() -> bool:
		return main.castle_site_system.get_castle_count() >= 2 and main.net_sync.has_remote_player(), 40.0)
	_check(both_ready, "both castles and the host replica arrive on the joiner")
	_check(main.castle_site_system.is_occupied(1), "host castle is present at site 1")
	_check(main.castle_site_system.is_occupied(2), "joiner castle is built at the assigned free site 2")
	var host_castle: Node3D = main.castle_site_system.get_castle(1)
	var own_castle: Node3D = main.castle_site_system.get_castle(2)
	_check(host_castle != null and own_castle != null, "both castle nodes exist for the joiner")
	if host_castle != null:
		var hlabel := host_castle.get_node_or_null("OwnerLabel") as Label3D
		_check(hlabel != null and hlabel.text.contains("میزبان") and hlabel.text.contains("۱"), "joiner sees the host castle label at site 1")
		var hb := host_castle.find_child("banners", true, false) as MeshInstance3D
		if hb != null and hb.material_override is StandardMaterial3D:
			var hm := hb.material_override as StandardMaterial3D
			_check(hm.albedo_color.r > 0.55 and hm.albedo_color.b < 0.25, "host castle banner is crimson on the joiner")
	if own_castle != null:
		var olabel := own_castle.get_node_or_null("OwnerLabel") as Label3D
		_check(olabel != null and olabel.text.contains("بازیکن") and olabel.text.contains("۲"), "joiner sees their own player 2 label at site 2")
		var ob := own_castle.find_child("banners", true, false) as MeshInstance3D
		if ob != null and ob.material_override is StandardMaterial3D:
			var om := ob.material_override as StandardMaterial3D
			_check(om.albedo_color.b > 0.55 and om.albedo_color.r < 0.25, "joiner castle banner is blue")
	var site2_pos: Vector3 = main.world.get_castle_site_position(2)
	var dist: float = Vector2(main.player.global_position.x - site2_pos.x, main.player.global_position.z - site2_pos.z).length()
	_check(dist > 20.0 and dist < 42.0, "joiner spawns outside their own castle gate at site 2")
	_check(dist > 20.0, "joiner does not spawn at the host castle")
	await get_tree().create_timer(0.8).timeout
	if main.net_sync.has_remote_player():
		var replica = main.net_sync.get_remote_soldier()
		var site1_pos: Vector3 = main.world.get_castle_site_position(1)
		var host_dist: float = Vector2(replica.global_position.x - site1_pos.x, replica.global_position.z - site1_pos.z).length()
		_check(host_dist > 15.0 and host_dist < 60.0, "host replica is visible near the site 1 castle")
	else:
		_check(false, "host replica exists on the joiner")
	var done := FileAccess.open(DONE_PATH, FileAccess.WRITE)
	if done != null:
		done.store_string("done")
		done.close()
	_finish()


func _finish() -> void:
	if _failures == 0:
		print("MP CASTLE CLIENT TESTS PASSED")
	else:
		print("MP CASTLE CLIENT TESTS FAILED: ", _failures)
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
