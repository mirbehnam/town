class_name SaveService
extends RefCounted
## Serializes and restores persistent game state without owning scene nodes.

const VERSION := 1
const StoneMineSystemScript := preload("res://scripts/stone_mine_system.gd")


static func can_save(main) -> String:
	if main.state == 0:
		return "ابتدا بازی را شروع کنید"
	if main.net_session != null and main.net_session.is_active():
		return "در حالت شبکه ذخیره مجاز نیست — ابتدا اتصال را قطع کنید"
	if main._in_mine:
		return "ابتدا از معدن خارج شوید"
	if main.player != null and main.player.climbing:
		return "در حین بالا رفتن از نردبان ذخیره نکنید"
	if main.gun.mounted:
		return "ابتدا از ضدهوایی پیاده شوید"
	if main.helicopter != null and main.helicopter.piloted:
		return "ابتدا از هلیکوپتر پیاده شوید"
	if main.tank != null and main.tank.piloted:
		return "ابتدا از تانک پیاده شوید"
	if main._chopping or main.gun.repairing or main._building_mine or main._building_stone_mine or main._building_warehouse or main._stone_cutting or main._repairing_tank:
		return "در حین ساخت، تعمیر، تراش سنگ یا قطع درخت ذخیره نکنید"
	if main.warehouse_system.state != WarehouseSystem.State.IDLE:
		return "ابتدا ساخت انبار را کامل کنید"
	if main.mine_system.state == IronMineSystem.State.PLACING or main.mine_system.state == IronMineSystem.State.BUILDING or main.mine_system.state == IronMineSystem.State.PAUSED_BUILD:
		return "ابتدا ساخت معدن آهن را کامل کنید"
	if main.stone_mine_system.state == StoneMineSystemScript.State.PLACING or main.stone_mine_system.state == StoneMineSystemScript.State.BUILDING or main.stone_mine_system.state == StoneMineSystemScript.State.PAUSED_BUILD:
		return "ابتدا ساخت معدن سنگ را کامل کنید"
	if main.wall_system != null and main.wall_system.plan_state != 0:
		return "ابتدا مسیر دیوار را تأیید یا لغو کنید"
	return ""


static func collect(main) -> Dictionary:
	var pos: Vector3 = main.player.global_position
	var rig = main.player.get_rig()
	var plane_states: Array = []
	for plane in main.planes:
		plane_states.append(plane.alive and not plane.dying)
	return {
		"version": VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"player": {
			"pos": [pos.x, pos.y, pos.z],
			"rig_yaw": rig.rotation.y,
			"yaw": main.player._yaw,
			"pitch": main.player._pitch,
			"health": main.player.health,
		},
		"resources": {"wood": main._wood, "iron": main._iron, "stone": main._stone, "money": main._money},
		"stats": {"score": main._score, "kills": main._kills, "shots": main._shots},
		"gun": {"health": main.gun.health, "heat": main.gun.heat},
		"helicopter": main.helicopter.get_save_data() if main.helicopter != null else {},
		"tank": main.tank.get_save_data() if main.tank != null else {},
		"warehouses": main.warehouse_system.get_save_data(),
		"mine": main.mine_system.get_save_data(),
		"stone_mine": main.stone_mine_system.get_save_data(),
		"walls": main.wall_system.get_save_data(),
		"cold_storage": main.cold_storage.get_save_data(),
		"base": main.base_system.get_save_data(),
		"time": main.day_night.get_save_data(),
		"trees": main.world.get_save_data(),
		"planes": plane_states,
	}


static func prepare(main) -> void:
	if main.net_session != null:
		main.net_session.stop_session()
	main.npc_dialogue.close()
	main.player.cancel_climb()
	main._chopping = false
	main._chop_tree = {}
	main._repair_standing = false
	main._building_mine = false
	main._building_stone_mine = false
	if main.wall_system != null:
		main.wall_system.cancel_planning()
	if main._stone_cutting:
		main._stop_stone_cutting()
	main._building_warehouse = false
	main._in_mine = false
	main._warehouse_toast_timer = 0.0
	main.player.set_busy(false)
	main.player.set_mounted(false)
	main.player.set_active(true)
	main.player.get_rig().show_model(true)
	main.player.get_rig().set_tool("")
	main.player.set_camera_current(true)
	main.gun.repairing = false
	main.gun.external_hammer = false
	main.gun.set_camera_active(false)
	main.gun.set_mounted(false)
	if main.helicopter != null:
		main.helicopter.set_piloted(false)
	if main.tank != null:
		main._repairing_tank = false
		main.tank.cancel_repair()
		main.tank.force_park()
	main.mine_system.set_mining_camera_active(false)
	main.warehouse_system.cancel_placing()
	main.mine_system.cancel_placing()
	main.hud.set_action_progress(false)
	main.hud.set_crosshair(false)
	main.hud.set_prompt("")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	for entry in main._bullets:
		main._deactivate(entry)
	for entry in main._enemy_bullets:
		main._deactivate(entry)


static func apply(main, data: Dictionary) -> void:
	main.player.velocity = Vector3.ZERO
	var player_data: Dictionary = data.get("player", {})
	var p: Array = player_data.get("pos", [main.player.global_position.x, main.player.global_position.y, main.player.global_position.z])
	if p.size() >= 3:
		main.player.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	main.player.health = clampf(float(player_data.get("health", 100.0)), 1.0, 100.0)
	main.player.alive = true
	main.player.health_changed.emit(main.player.health)
	main.player.get_rig().rotation.y = float(player_data.get("rig_yaw", 0.0))
	main.player._yaw = float(player_data.get("yaw", PI))
	main.player._pitch = float(player_data.get("pitch", -0.1))

	var resources: Dictionary = data.get("resources", {})
	main._wood = clampi(int(resources.get("wood", 0)), 0, main.BACKPACK_WOOD_MAX)
	main._iron = clampi(int(resources.get("iron", 0)), 0, main.BACKPACK_IRON_MAX)
	main._stone = clampi(int(resources.get("stone", 0)), 0, main.BACKPACK_STONE_MAX)
	main._money = maxi(0, int(resources.get("money", 0)))
	main.hud.set_resources(main._wood, main._iron, main._stone)
	main.hud.set_money(main._money)
	main._sync_carry()

	var stats: Dictionary = data.get("stats", {})
	main._score = maxi(0, int(stats.get("score", 0)))
	main._kills = maxi(0, int(stats.get("kills", 0)))
	main._shots = maxi(0, int(stats.get("shots", 0)))
	main.hud.set_stats(main._score, main._kills)

	var gun_data: Dictionary = data.get("gun", {})
	main.gun.health = clampf(float(gun_data.get("health", 100.0)), 0.0, 100.0)
	main.gun.heat = clampf(float(gun_data.get("heat", 0.0)), 0.0, 100.0)
	main.gun.overheated = false
	main.gun.repairing = false
	main.gun.destroyed_flag = main.gun.health <= 0.0
	main.hud.set_gun_health(main.gun.health)
	main.hud.set_heat(main.gun.heat, false)

	if main.helicopter != null:
		main.helicopter.restore(data.get("helicopter", {}))
	if main.tank != null:
		main.tank.restore(data.get("tank", {}))

	main.warehouse_system.restore(data.get("warehouses", []))
	main.hud.set_warehouse_count(main.warehouse_system.get_count())
	main.mine_system.restore(data.get("mine", {}))
	main.stone_mine_system.restore(data.get("stone_mine", {}))
	main._refresh_mine_hud()
	main._refresh_stone_mine_hud()
	main.cold_storage.restore(data.get("cold_storage", {}))
	main.base_system.restore(data.get("base", {}))
	# A base built before terrain fitting may sit higher after load; lift a
	# player saved on the old patio floor up onto the new fitted platform.
	if main.base_system.built:
		var base_pos: Vector3 = main.base_system.get_site_position()
		var pp: Vector3 = main.player.global_position
		if Vector2(pp.x - base_pos.x, pp.z - base_pos.z).length() < 18.0:
			var floor_y: float = main.base_system.get_npc_ground_y(pp)
			if pp.y < floor_y:
				main.player.global_position.y = floor_y + 0.05
	main.wall_system.restore(data.get("walls", []))
	# Restore vehicles after the base and walls so the helicopter's downward
	# landing probe sees rooftops, patios and wall tops built by this load.
	# Restoring it before the base dropped a saved roof-parked heli onto the
	# terrain inside the base, blocking NPC paths.
	if main.helicopter != null:
		main.helicopter.restore(data.get("helicopter", {}))
	if main.tank != null:
		main.tank.restore(data.get("tank", {}))
	main.day_night.restore(data.get("time", {}))
	main.world.restore(data.get("trees", []))
	main.hud.refresh_laptop()
	main._refresh_resource_totals()

	var plane_states: Array = data.get("planes", [])
	for i in main.planes.size():
		var alive := true
		if i < plane_states.size():
			alive = bool(plane_states[i])
		if alive:
			main.planes[i].respawn()
		else:
			main.planes[i].alive = false
			main.planes[i].dying = false
			main.planes[i].visible = false
			main.planes[i].set_physics_process(false)
