extends Node
## Integration test: the bottom build dock, its catalog, cards and action routing.

var main
var menu
var _failures: int = 0
var _blocked_reasons: Array[String] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 90.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		print("BUILD MENU TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.6).timeout
	main._start_game()
	await get_tree().process_frame
	menu = main.hud._build_menu

	_test_catalog()
	await _test_pause_dock()
	_test_category_switching()
	_test_blocked_cards()
	await _test_wall_action()
	await _test_base_and_cold_storage()
	await _test_mine_actions()
	await _test_warehouse_action()
	await _test_map_utility()
	await _test_resume()

	if _failures == 0:
		print("BUILD MENU TESTS PASSED")
	else:
		print("BUILD MENU TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _test_catalog() -> void:
	var catalog = load("res://scripts/build_catalog.gd")
	_check(catalog.categories().size() == 4, "the build dock has four categories")
	_check(catalog.items().size() == 10, "the build catalog exposes ten items")
	_check(catalog.items_in("walls").size() == 4, "the wall category lists three tiers and management")
	_check(catalog.items_in("food").size() == 1, "the food category lists the cold storage")
	_check(catalog.items_in("mines").size() == 3, "the mines category lists iron, stone and warehouse")
	_check(catalog.items_in("base").size() == 2, "the base category lists the base and laptop")
	_check(not catalog.get_item("cold_storage").is_empty(), "the catalog can look up an item by id")


func _test_pause_dock() -> void:
	main._set_paused(true)
	await get_tree().process_frame
	_check(menu != null, "the HUD owns the bottom build dock")
	_check(menu.visible, "pausing opens the build dock")
	_check(menu._dock.visible and menu._top_bar.visible, "the dock and the utility bar are visible")
	_check(main.hud._pause_card == null, "the old vertical pause card is gone")
	_check(menu._tabs.size() == 4, "all categories have a tab")
	_check(menu._tab_bar.alignment == BoxContainer.ALIGNMENT_CENTER, "the category tabs are centred")
	_check(menu.get_current_category() == "walls", "the dock starts on the wall category")
	_check(menu.get_visible_item_ids().size() == 4, "the wall page shows its four cards")
	menu.set_main_visible(false)
	menu.open()
	_check(menu._dock.visible and menu._top_bar.visible, "reopening the dock restores its bar and cards")
	for category_id in ["walls", "food", "mines", "base"]:
		_check(menu._tabs.has(category_id), "tab exists: " + category_id)


func _test_category_switching() -> void:
	menu.select_category("mines", false)
	_check(menu.get_current_category() == "mines", "clicking a tab switches the category")
	_check(menu.get_visible_item_ids() == ["iron_mine", "stone_mine", "warehouse"], "the mines page lists the right cards")
	_check(menu._pages["mines"].visible, "the mines page is visible")
	_check(not menu._pages["walls"].visible, "the previous wall page is hidden")
	menu.select_category("food", false)
	_check(menu.get_visible_item_ids() == ["cold_storage"], "the food page lists the cold storage")
	menu.select_category("walls", false)


func _test_blocked_cards() -> void:
	_blocked_reasons.clear()
	menu.blocked_requested.connect(func(reason: String) -> void:
		_blocked_reasons.append(reason)
	)
	menu.refresh()
	var wall_state: Dictionary = menu.get_card_state("wall_t1")
	_check(not bool(wall_state.get("enabled", true)), "wall cards are disabled without stone")
	_check(String(wall_state.get("reason", "")).contains("سنگ"), "the wall card explains the stone shortage")
	var cold_state: Dictionary = menu.get_card_state("cold_storage")
	_check(not bool(cold_state.get("enabled", true)), "the cold storage needs a base first")
	_check(String(cold_state.get("reason", "")).contains("پایگاه"), "the cold storage card points at the base")
	menu.activate_item("cold_storage")
	_check(_blocked_reasons.size() == 1, "activating a disabled card reports the reason")
	_check(main.cold_storage.state == main.cold_storage.State.IDLE, "a blocked card changes no gameplay state")


func _test_wall_action() -> void:
	main._wood = 500
	main._iron = 120
	main._stone = 50
	main._money = 5_000_000
	main._refresh_resource_totals()
	menu.refresh()
	var wall_state: Dictionary = menu.get_card_state("wall_t1")
	_check(bool(wall_state.get("enabled", false)), "wall cards enable with stone in the pool")
	var costs: Array = wall_state.get("costs", [])
	_check(costs.size() == 1 and int(costs[0].get("amount", 0)) == 20, "tier 1 shows its 10 m stone cost")
	menu.activate_item("wall_t1")
	_check(main.state == main.State.PLAYING, "picking a wall tier unpauses the game")
	_check(main.wall_system.plan_state != 0, "picking a wall tier starts wall planning")
	main.wall_system.cancel_planning()


func _test_base_and_cold_storage() -> void:
	main._set_paused(true)
	await get_tree().process_frame
	menu.refresh()
	var base_state: Dictionary = menu.get_card_state("base")
	_check(bool(base_state.get("enabled", false)), "the base card enables with enough resources")
	menu.activate_item("base")
	_check(main.is_base_built(), "the base card builds the base")
	menu.refresh()
	_check(bool(menu.get_card_state("base").get("enabled", false)), "the built base card stays enabled")
	_check(String(menu.get_card_state("base").get("status", "")) == "ساخته شده", "the base card reports it is built")

	var cold_state: Dictionary = menu.get_card_state("cold_storage")
	_check(bool(cold_state.get("enabled", false)), "the cold storage enables after the base")
	var costs: Array = cold_state.get("costs", [])
	var has_wood := false
	var has_money := false
	for cost in costs:
		if String(cost.get("icon", "")) == "wood" and int(cost.get("amount", 0)) == 100:
			has_wood = true
		if String(cost.get("icon", "")) == "money" and int(cost.get("amount", 0)) == 1_000_000:
			has_money = true
	_check(has_wood and has_money, "the cold storage card shows 100 wood and 1,000,000 tomans")
	menu.activate_item("cold_storage")
	_check(main.cold_storage.state == main.cold_storage.State.PLACING, "the cold storage card starts placement")
	main.cold_storage.cancel_placing()


func _test_mine_actions() -> void:
	main._set_paused(true)
	await get_tree().process_frame
	menu.refresh()
	menu.activate_item("iron_mine")
	_check(main.mine_system.state == main.mine_system.State.PLACING, "the iron mine card starts placement")
	main.mine_system.cancel_placing()

	main._set_paused(true)
	await get_tree().process_frame
	menu.refresh()
	menu.activate_item("stone_mine")
	_check(main.stone_mine_system.state == main.stone_mine_system.State.PLACING, "the stone mine card starts placement")
	main.stone_mine_system.cancel_placing()


func _test_warehouse_action() -> void:
	main._set_paused(true)
	await get_tree().process_frame
	menu.refresh()
	menu.activate_item("warehouse")
	_check(main.warehouse_system.state == main.warehouse_system.State.PLACING, "the warehouse card starts a free floor placement")
	main.warehouse_system.cancel_placing()
	main._refresh_warehouse_hud()


func _test_map_utility() -> void:
	main._set_paused(true)
	await get_tree().process_frame
	menu.utility_requested.emit("map")
	_check(main.hud._map_panel.visible, "the map utility opens the tactical map")
	_check(not menu._dock.visible, "the build dock hides behind the map")
	main.hud.hide_map_panel()
	_check(not main.hud._map_panel.visible, "closing the map returns to the build dock")
	_check(menu._dock.visible, "the build dock comes back after the map")


func _test_resume() -> void:
	main._set_paused(true)
	await get_tree().process_frame
	menu.resume_requested.emit()
	_check(main.state == main.State.PLAYING, "the resume button unpauses the game")
	_check(not menu.visible, "the build dock closes on resume")
	main._set_paused(true)
	await get_tree().process_frame
	main._set_paused(false)
