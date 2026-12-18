extends Node
## Integration test for the advanced stone quarry, stone storage, NPC task and save/load.

const TerrainFitScript := preload("res://scripts/terrain_fit.gd")

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 50.0
	watchdog.one_shot = true
	watchdog.ignore_time_scale = true
	watchdog.timeout.connect(func() -> void:
		print("STONE TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.7).timeout
	main._start_game()
	main.set_physics_process(false)
	for plane in main.planes:
		plane.visible = false
		plane.set_physics_process(false)

	main._money = 2_500_000
	main._wood = 100
	main.warehouse_system.restore([{
		"pos": [2.0, main.world.height_at(2.0, -13.0), -13.0],
		"rot": 0.0,
		"quarters": [{"type": 0, "amount": 0}, {"type": 1, "amount": 0}, {"type": 2, "amount": 0}, {"type": -1, "amount": 0}],
	}])
	_check(main.build_base().get("built", false), "the base can be built for the stone quarry")
	main._wood = 100
	main._iron = 10
	main._money = 500_000
	main.player.global_position = Vector3(55.0, main.world.height_at(55.0, 0.0) + 0.1, 0.0)
	main.player._yaw = -PI * 0.5
	main._toggle_stone_mine_build()
	var stone = main.stone_mine_system
	main.player.global_position = Vector3(110.0, main.world.height_at(110.0, 60.0) + 0.1, 60.0)
	stone.update_preview(main.player.global_position, main.player.get_forward_direction())
	_check(not stone.placement_valid, "the quarry rejects ground far from stone outcrops")
	main.player.global_position = Vector3(55.0, main.world.height_at(55.0, 0.0) + 0.1, 0.0)
	main.player._yaw = -PI * 0.5
	stone.update_preview(main.player.global_position, main.player.get_forward_direction())
	_check(stone.placement_valid, "a rocky open site accepts the stone quarry")
	_check(stone.confirm_placement(100, 10, 500_000), "the quarry placement confirms")
	main._spend_stone_mine_cost()
	_check(stone.state == stone.State.BUILDING, "the quarry starts its construction stage")
	stone.advance_build(12.1)
	_check(stone.state == stone.State.BUILT, "the twelve-second quarry build completes")
	var stone_pos: Vector3 = stone.get_mine_position()
	var stone_fit: Dictionary = TerrainFitScript.footprint_info(main.world, stone_pos, stone._mine_rot_y, Vector2(-4.35, -4.35), Vector2(4.35, 5.35), 4, 4)
	_check(stone_pos.y >= float(stone_fit["max_y"]) + 0.015, "the stone quarry sits on top of uneven ground instead of sinking into it")
	_check(stone._foundation != null, "the stone quarry has a terrain foundation skirt")
	if stone._foundation != null:
		var sf_box := stone._foundation.mesh as BoxMesh
		var sf_bottom: float = stone_pos.y + stone._foundation.position.y - sf_box.size.y * 0.5
		_check(sf_bottom <= float(stone_fit["min_y"]) - 0.2, "the quarry foundation reaches below the lowest ground point")
	_check(stone.get_work_position(0).distance_to(stone.get_work_position(1)) > 2.0, "the quarry has two separate work faces")
	_check(main.base_system.claim_npc_stone_slot(0) == 0, "the first quarry slot can be claimed")
	_check(main.base_system.claim_npc_stone_slot(1) == 1, "the second quarry slot can be claimed")
	_check(main.base_system.claim_npc_stone_slot(2) == -1, "a third worker cannot claim a full quarry")
	main.base_system.release_npc_claims(0)
	main.base_system.release_npc_claims(1)
	main.base_system.release_npc_claims(2)

	_check(main.warehouse_system.deposit_resource(0, 2, 12) == 12, "stone deposits into a warehouse quarter")
	_check(main.get_stored_stock(2) == 12, "stone is counted as a third stored resource")
	_check(main.get_sell_price(2) == 300_000 and main.get_buy_price(2) == 450_000, "stone has shop prices")
	main.hud.set_resources(main._wood, main._iron, main._stone)
	main._refresh_resource_totals()
	_check(main.hud._stone_label != null and main.hud._stone_label.text.contains("🪨"), "the HUD shows the stone resource")

	main.player.global_position = main.warehouse_system.get_warehouse_position(0)
	main.player.velocity = Vector3.ZERO
	main._wood = 0
	main._iron = 0
	main._stone = 3
	main._warehouse_deposit()
	_check(main._stone == 0 and main.get_stored_stock(2) == 15, "F deposits stone with the other resources")

	var stone_stock_before: int = main.get_stored_stock(2)
	var npc = main.base_system.get_villagers()[0]
	_check(npc.command_stone(), "a villager accepts the stone command")
	_check(npc.task == "stone" and npc.carry_type == 2, "the stone task uses the third cargo type")
	Engine.time_scale = 10.0
	var carried_seen := false
	var deposited := false
	for i in 24:
		await get_tree().create_timer(0.5, true, false, true).timeout
		if npc.carry_type == 2 and npc.carry_amount == 1 and npc._stone_carry.visible:
			carried_seen = true
		if main.get_stored_stock(2) > stone_stock_before:
			deposited = true
			break
	Engine.time_scale = 1.0
	_check(carried_seen, "the worker carries exactly one stone block with its shoulder visual")
	_check(deposited, "the worker deposits the single stone block in the warehouse")
	main.base_system.release_npc_claims(npc._index)
	npc.command_return()

	main.player.global_position = stone.get_player_work_spot()
	main._toggle_stone_cutting()
	_check(main._stone_cutting and stone.working, "the player can operate the cutting bench")
	stone._cut_timer = 7.9
	stone._process(0.2)
	_check(main._stone >= 1, "player cutting yields one stone block")
	main._stop_stone_cutting()

	var saved_pos: Vector3 = stone.get_mine_position()
	main.save_path = "user://test_stone_save.json"
	main._save_game()
	main._stone = 0
	stone.restore({"state": 0})
	main._load_game()
	_check(main.stone_mine_system.state == main.stone_mine_system.State.BUILT, "loading restores the built stone quarry")
	_check(main.stone_mine_system.get_mine_position().distance_to(saved_pos) < 0.5, "loading restores the quarry position")
	_check(main._stone >= 1, "loading restores stone in the backpack")

	if FileAccess.file_exists(main.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(main.save_path))
	if _failures == 0:
		print("STONE MINE TESTS PASSED")
	else:
		print("STONE MINE TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)
