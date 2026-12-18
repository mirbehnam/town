extends Node
## Integration test for animal spawning, gallop clips, villager running and hunting.

const VillagerNPCScript := preload("res://scripts/villager_npc.gd")
const ColdStorageScript := preload("res://scripts/cold_storage.gd")
const TerrainFitScript := preload("res://scripts/terrain_fit.gd")

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 90.0
	watchdog.one_shot = true
	watchdog.ignore_time_scale = true
	watchdog.timeout.connect(func() -> void:
		print("ANIMAL TEST TIMEOUT")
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

	_check(main.animal_manager != null, "the scene owns an animal manager")
	_check(main.animal_manager.get_alive_count() >= 20, "enough animals spawn for four hunters")
	var species_seen := {}
	var gallop_ok := true
	for animal in main.animal_manager.get_animals():
		if not is_instance_valid(animal):
			continue
		species_seen[String(animal.species.get("id", "?"))] = true
		if animal._anim == null or not animal._anim.has_animation("Gallop"):
			gallop_ok = false
	_check(species_seen.size() >= 4, "deer, stag, fox and wolf all spawn")
	_check(gallop_ok, "every animal has a gallop run clip")

	main._money = 2_000_000
	main._wood = 100
	main.warehouse_system.restore([{
		"pos": [2.0, main.world.height_at(2.0, -13.0), -13.0],
		"rot": 0.0,
		"quarters": [{"type": 0, "amount": 0}, {"type": 1, "amount": 0}, {"type": 2, "amount": 0}, {"type": -1, "amount": 0}],
	}])
	_check(main.build_base().get("built", false), "the base can be built for the hunt test")
	var npc = main.base_system.get_villagers()[0]
	_check(npc._anim != null and npc._anim.has_animation("Man_Run"), "villagers have a run clip")
	_check(VillagerNPCScript.RUN_SPEED > VillagerNPCScript.WALK_SPEED, "villagers can move faster than walking")
	_check(ColdStorageScript.COST_WOOD == 100, "the cold storage costs 100 wood")
	_check(ColdStorageScript.COST_MONEY == 1_000_000, "the cold storage costs one million tomans")
	_check(ColdStorageScript.BUILD_TIME > 0.0, "the cold storage takes time to build")
	_check(not npc.command_hunt(), "hunting is blocked until the cold storage exists")
	var base_pos: Vector3 = main.base_system.get_site_position()
	main._money = 1_000_000
	main._wood = 200
	var cold = main.cold_storage
	cold.start_placing()
	var placed := false
	for radius in [18.0, 22.0, 26.0]:
		for i in 24:
			var ang := TAU * float(i) / 24.0
			var forward := Vector3(cos(ang), 0.0, sin(ang))
			var candidate := base_pos + forward * float(radius)
			var player_pos := candidate - forward * 7.5
			player_pos.y = main.world.height_at(player_pos.x, player_pos.z)
			main.player.global_position = player_pos
			main.player._yaw = atan2(-forward.x, -forward.z)
			cold.update_preview(main.player.global_position, main.player.get_forward_direction())
			if cold.placement_valid:
				_check(main._try_confirm_cold_storage(), "the cold storage placement confirms")
				placed = true
				break
		if placed:
			break
	_check(placed, "a valid cold storage site is found")
	_check(cold.state == ColdStorageScript.State.BUILDING, "the cold storage starts building")
	_check(main._wood == 100 and main._money == 0, "the cold storage consumes 100 wood and one million tomans")
	cold._process(ColdStorageScript.BUILD_TIME + 0.2)
	_check(cold.is_built(), "the cold storage finishes building")
	var cold_pos: Vector3 = cold.site_position
	var cold_fit: Dictionary = TerrainFitScript.footprint_info(main.world, cold_pos, cold.site_rotation, Vector2(-3.3, -2.8), Vector2(3.3, 3.3), 4, 4)
	_check(cold_pos.y >= float(cold_fit["max_y"]) + 0.015, "the cold storage sits on top of uneven ground instead of sinking into it")
	_check(cold._foundation_skirt != null and cold._site != null, "the cold storage has a terrain foundation skirt")
	if cold._foundation_skirt != null:
		var skirt_box := cold._foundation_skirt.mesh as BoxMesh
		var skirt_bottom: float = cold.site_position.y + cold._foundation_skirt.position.y - skirt_box.size.y * 0.5
		_check(skirt_bottom <= float(cold_fit["min_y"]) - 0.2, "the cold storage foundation reaches below the lowest ground point")

	var exit_route: Array = main.base_system.get_npc_exit_route(0)
	var outside: Vector3 = exit_route[exit_route.size() - 1] if not exit_route.is_empty() else npc.global_position
	var animal = null
	for candidate in main.animal_manager.get_animals():
		if is_instance_valid(candidate) and candidate.species.get("id", "") == "deer":
			animal = candidate
			break
	if animal == null and not main.animal_manager.get_animals().is_empty():
		animal = main.animal_manager.get_animals()[0]
	_check(animal != null, "a hunt target exists")
	if animal != null:
		var spot := outside + Vector3(0.0, 0.0, 22.0)
		spot.y = main.world.height_at(spot.x, spot.z)
		animal.global_position = spot
		animal.health = 34.0
		_check(npc.command_hunt(), "a villager accepts the hunt command")
		_check(npc.task == "hunt", "the hunt task is stored on the villager")
		var run_seen := false
		for i in 30:
			await get_tree().create_timer(0.3).timeout
			if npc._anim != null and npc._anim.current_animation == "Man_Run":
				run_seen = true
				break
		_check(run_seen, "the hunter runs with the run animation")
		var start_money: int = main._money
		var killed := false
		Engine.time_scale = 3.0
		for i in 30:
			await get_tree().create_timer(0.5, true, false, true).timeout
			if not is_instance_valid(animal) or not animal.is_alive():
				killed = true
				break
		_check(killed, "the hunter catches and kills the animal")
		var delivered := false
		for i in 40:
			await get_tree().create_timer(0.5, true, false, true).timeout
			if main.cold_storage.get_meat() > 0:
				delivered = true
				break
		Engine.time_scale = 1.0
		_check(delivered, "the hunter carries the meat to the cold storage")
		_check(main.cold_storage.get_meat() >= 1, "the cold storage stores the hunted meat")
		_check(main._money == start_money, "hunting pays meat instead of cash")
		var saved_meat: int = main.cold_storage.get_meat()
		main.save_path = "user://test_animals_save.json"
		main._save_game()
		main.cold_storage.meat = 0
		main._load_game()
		_check(main.cold_storage.is_built(), "loading restores the cold storage")
		_check(main.cold_storage.get_meat() == saved_meat, "loading restores stored meat")
		if FileAccess.file_exists(main.save_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(main.save_path))

	if _failures == 0:
		print("ANIMAL TESTS PASSED")
	else:
		print("ANIMAL TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)
