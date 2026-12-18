extends Node
## Integration test: mosaic warehouse floors, grid adjacency and 360 storage.

const TerrainFitScript := preload("res://scripts/terrain_fit.gd")

var main
var system
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 60.0
	watchdog.one_shot = true
	watchdog.timeout.connect(func() -> void:
		print("TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.6).timeout
	main._start_game()
	system = main.warehouse_system

	_test_first_floor()
	_test_grid_snapping()
	_test_storage()
	_test_backpack_caps()
	await _test_backpack_visuals()
	_test_laptop_shop()
	_test_character_visuals()
	_test_face_animation()
	_test_world_expansion()
	_test_tactical_map()
	_test_day_night()
	_test_base_and_save()

	if _failures == 0:
		print("WAREHOUSE TESTS PASSED")
	else:
		print("WAREHOUSE TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _advance_seconds(seconds: float) -> void:
	var steps := int(ceil(seconds / 0.1))
	for i in steps:
		system.advance_build(0.1)


func _scan_valid_site(min_radius: float, max_radius: float) -> Vector2:
	for radius in [min_radius, (min_radius + max_radius) * 0.5, max_radius]:
		for i in 28:
			var ang := TAU * float(i) / 28.0
			var px: float = cos(ang) * float(radius)
			var pz: float = sin(ang) * float(radius)
			system.update_preview_at(px, pz, 0.0)
			if system.placement_valid:
				return Vector2(px, pz)
	return Vector2(INF, INF)


func _test_first_floor() -> void:
	_check(WarehouseSystem.BUILD_TIME == 3.0, "floor build time is three seconds")
	_check(WarehouseSystem.TILE_SIZE == 5.0, "floor tile is five metres wide")
	system.start_placing()
	_check(system.state == WarehouseSystem.State.PLACING, "placement mode starts")

	var site := _scan_valid_site(24.0, 46.0)
	_check(site.x != INF, "found a valid free spot for the first floor")
	if site.x == INF:
		return

	_check(system.placement_valid, "the first floor can be placed anywhere valid")
	_check(system.confirm_placement(), "first placement confirms")
	_check(system.state == WarehouseSystem.State.BUILDING, "first construction starts")

	_advance_seconds(2.9)
	_check(system.get_count() == 0 and system.state == WarehouseSystem.State.BUILDING, "construction takes the full three seconds")
	_advance_seconds(0.2)
	_check(system.get_count() == 1, "first mosaic floor completes")
	_check(system.state == WarehouseSystem.State.IDLE, "system returns to idle")
	var site_pos: Vector3 = system.warehouses[0]["pos"]
	var site_node: Node3D = system.warehouses[0]["node"]
	var half := WarehouseSystem.TILE_SIZE * 0.5
	var fit: Dictionary = TerrainFitScript.footprint_info(main.world, site_pos, float(system.warehouses[0]["rot"]), Vector2(-half, -half), Vector2(half, half), 4, 4)
	_check(site_pos.y >= float(fit["max_y"]) + 0.015, "the warehouse floor sits on the highest ground under its footprint")
	var skirt := site_node.get_node_or_null("TerrainFoundation") as MeshInstance3D
	_check(skirt != null, "the warehouse has a terrain foundation skirt")
	var skirt_bottom := site_pos.y + float(site_node.get_meta("foundation_bottom", 0.0))
	_check(skirt_bottom <= float(fit["min_y"]) - 0.2, "the warehouse foundation reaches below the lowest ground point")


func _test_grid_snapping() -> void:
	var first: Vector3 = system.warehouses[0]["pos"]
	system.start_placing()
	_check(system.state == WarehouseSystem.State.PLACING, "second placement starts")

	var fake_player := Vector3(first.x, 0.0, first.z - 30.0)
	system.update_preview(fake_player, Vector3(0.0, 0.0, 1.0))
	var ghost: Vector3 = system.get_preview_position()
	var dx := absf(ghost.x - first.x)
	var dz := absf(ghost.z - first.z)
	var axis_aligned := (dx < 0.4 and absf(dz - WarehouseSystem.TILE_SIZE) < 0.4) or (dz < 0.4 and absf(dx - WarehouseSystem.TILE_SIZE) < 0.4)
	_check(axis_aligned, "ghost snaps to a shared edge on the grid")
	_check(absf(ghost.distance_to(first) - WarehouseSystem.TILE_SIZE) < 0.4, "snapped tile is exactly one tile away")

	var snapped_rot: float = system.get_preview_rotation()
	var step := PI * 0.5
	var remainder := absf(fmod(snapped_rot + 0.001, step))
	_check(remainder < 0.02 or absf(remainder - step) < 0.02, "floor rotation snaps to 90-degree steps")

	_check(system.confirm_placement(), "snapped adjacent floor confirms")
	_advance_seconds(3.1)
	_check(system.get_count() == 2, "second mosaic floor completes")

	var second: Vector3 = system.warehouses[1]["pos"]
	_check(absf(second.distance_to(first) - WarehouseSystem.TILE_SIZE) < 0.1, "tile centres are exactly one tile apart")

	system.start_placing()
	system.update_preview_at(first.x + WarehouseSystem.TILE_SIZE * 2.0, first.z, 0.0)
	_check(not system.placement_valid, "a tile two cells away is rejected")
	_check(system.placement_reason.contains("کنار"), "rejection explains the edge-adjacency rule")
	system.cancel_placing()


func _test_storage() -> void:
	_check(WarehouseSystem.STORAGE_CAPACITY == 360, "each warehouse capacity is 360 units")
	_check(WarehouseSystem.QUARTER_CAPACITY == 90, "each quarter capacity is 90 units")
	_check(WarehouseSystem.QUARTER_COUNT == 4, "each warehouse has four quarters")
	_check(system.find_near_warehouse(system.warehouses[0]["pos"], 2.0) == 0, "warehouse can be found by proximity")

	var accepted: int = system.deposit_resource(0, 0, 500)
	_check(accepted == 360, "wood fills all four quarters up to 360")
	_check(system.get_type_total(0, 0) == 360, "wood total reaches 360")
	_check(system.get_empty_quarters(0) == 0, "all quarters are occupied")
	var quarters: Array = system.get_quarter_data(0)
	var quarters_ok := true
	for q in quarters:
		if int(q["type"]) != 0 or int(q["amount"]) != 90:
			quarters_ok = false
	_check(quarters_ok, "each quarter holds a single material capped at 90")
	_check(system.deposit_resource(0, 1, 10) == 0, "a wood-only full warehouse rejects iron without mixing quarters")

	_check(system.withdraw_resource(0, 0, 100) == 100, "withdraw removes wood")
	_check(system.get_type_total(0, 0) == 260, "storage updates after withdrawal")
	_check(system.get_empty_quarters(0) == 1, "a fully emptied quarter becomes free")
	_check(system.deposit_resource(0, 1, 50) == 50, "the free quarter accepts iron")
	_check(system.get_type_total(0, 0) == 260 and system.get_type_total(0, 1) == 50, "wood and iron share the warehouse across separate quarters")
	_check(system.get_total_stored(0) == 310, "the warehouse total is the sum of quarters")

	var mixed_ok := true
	for q in system.get_quarter_data(0):
		if int(q["type"]) != 0 and int(q["type"]) != 1 and int(q["type"]) != -1:
			mixed_ok = false
	_check(mixed_ok, "no quarter contains mixed materials")

	main._wood = 90
	main._iron = 10
	var w1: Vector3 = system.warehouses[1]["pos"]
	var w0: Vector3 = system.warehouses[0]["pos"]
	var away := Vector3(w1.x - w0.x, 0.0, w1.z - w0.z).normalized()
	var px := w1.x + away.x * 5.0
	var pz := w1.z + away.z * 5.0
	main.player.global_position = Vector3(px, main.world.height_at(px, pz) + 0.2, pz)
	main._warehouse_deposit()
	_check(main._wood == 0 and main._iron == 0, "deposit empties the backpack into the warehouse")
	_check(system.get_type_total(1, 0) == 90 and system.get_type_total(1, 1) == 10, "wood and iron go into separate quarters")


func _test_backpack_caps() -> void:
	_check(main.BACKPACK_WOOD_MAX == 90, "wood backpack capacity is 90")
	_check(main.BACKPACK_IRON_MAX == 10, "iron backpack capacity is 10")

	main._iron = 9
	main._on_iron_extracted(1)
	_check(main._iron == 10, "mine output fills the iron backpack up to 10")
	main._on_iron_extracted(1)
	_check(main._iron == 10, "iron backpack never exceeds 10")

	main.mine_system.state = IronMineSystem.State.BUILT
	main._enter_mine()
	_check(not main._in_mine, "a full iron backpack blocks working at the mine")

	var tree_pos := Vector3.ZERO
	var found_tree := false
	for entry in main.world.trees:
		if String(entry["state"]) == "standing":
			tree_pos = entry["pos"]
			found_tree = true
			break
	_check(found_tree, "found a standing tree for the chop test")
	if found_tree:
		main.player.global_position = tree_pos + Vector3(2.0, 0.2, 0.0)
		main._wood = 90
		main._try_chop_or_repair()
		_check(not main._chopping, "a full wood backpack blocks chopping")


func _test_backpack_visuals() -> void:
	var rig: SoldierRig = main.player.get_rig()
	var pack := rig.get_node_or_null("Backpack") as SoldierBackpack
	_check(pack != null, "soldier carries a backpack node on the rig")
	if pack == null:
		return

	main._wood = 0
	main._iron = 0
	await get_tree().create_timer(0.35).timeout
	_check(not pack.visible, "the backpack stays hidden when the soldier is empty-handed")
	_check(is_equal_approx(main.player.carry_speed_scale, 1.0), "empty hands keep full movement speed")

	main._wood = 45
	await get_tree().create_timer(0.55).timeout
	var low_scale := pack.get_pack_scale()
	_check(pack.visible, "carrying resources makes the backpack appear")
	_check(absf(main.player.carry_fill - 0.5) < 0.01, "half the wood cap fills the backpack halfway")
	_check(main.player.carry_speed_scale > 0.79 and main.player.carry_speed_scale < 0.81, "half load slows movement by 20 percent")

	main._wood = 90
	await get_tree().create_timer(0.55).timeout
	var full_scale := pack.get_pack_scale()
	_check(full_scale.x > low_scale.x + 0.06, "the backpack grows as the load increases")
	_check(absf(main.player.carry_speed_scale - 0.70) < 0.01, "a full wood load slows movement by 30 percent")

	var local: Vector3 = rig.to_local(pack.global_position)
	_check(local.z < -0.02, "the backpack sits behind the soldier's back")
	_check(local.y > 1.15 and local.y < 1.6, "the backpack rides at upper-back height")

	main._wood = 0
	main._iron = 10
	await get_tree().create_timer(0.25).timeout
	_check(absf(main.player.carry_fill - 1.0) < 0.01, "a full iron load also fills the backpack")
	_check(absf(main.player.carry_speed_scale - 0.70) < 0.01, "a full iron load slows movement by 30 percent")

	main._wood = 0
	main._iron = 0
	await get_tree().create_timer(0.25).timeout
	_check(not pack.visible and is_equal_approx(main.player.carry_speed_scale, 1.0), "emptying the backpack restores speed and hides it")

	var head := rig.get_node_or_null("HumanHead") as Node3D
	_check(head != null, "soldier has a human head attached to the rig")
	if head != null:
		var head_local: Vector3 = rig.to_local(head.global_position)
		_check(head.visible, "the human head is visible on foot")
		_check(head_local.y > 1.45 and head_local.y < 1.75, "the head sits at natural neck height")
		var visor := rig.find_child("vanguard_visor", true, false) as MeshInstance3D
		_check(visor != null and not visor.visible, "the old robot visor is hidden")
		main.player.set_mounted(true)
		_check(not head.visible, "mounting the gun hides the human head")
		main.player.set_mounted(false)
		_check(head.visible, "dismounting restores the human head")


func _test_laptop_shop() -> void:
	_check(main.hud.format_money(10_000_000) == "۱۰٬۰۰۰٬۰۰۰", "money formatting groups ten million tomans")
	_check(main.get_sell_price(0) == 100_000, "wood sells for 100,000 tomans per unit")

	main.hud.open_laptop()
	_check(main.hud.is_laptop_open(), "laptop opens from the Esc pause menu")
	var laptop = main.hud._laptop
	_check(laptop != null, "laptop shop UI exists")
	if laptop == null:
		return

	laptop._show_home()
	var single := InputEventMouseButton.new()
	single.button_index = MOUSE_BUTTON_LEFT
	single.pressed = true
	single.double_click = false
	laptop._on_shop_card_input(single)
	_check(not laptop.is_shop_open(), "a single click on the shop card does not open it")

	var double := InputEventMouseButton.new()
	double.button_index = MOUSE_BUTTON_LEFT
	double.pressed = true
	double.double_click = true
	laptop._on_shop_card_input(double)
	_check(laptop.is_shop_open(), "double-clicking the shop card opens the shop page")
	_check(laptop._sell_panel.visible and not laptop._buy_panel.visible, "the shop opens on the warehouse sell tab")

	var initial_wood := int(main.get_stored_stock(0))
	_check(initial_wood >= 100, "the test warehouse holds at least 100 wood")
	var result: Dictionary = main.sell_stored_resource(0, 100)
	_check(result["sold"] == 100, "the shop sells 100 wood in one transaction")
	_check(result["total"] == 10_000_000, "100 wood equals 10,000,000 tomans")
	_check(main.get_money() == 10_000_000, "the sale adds 10,000,000 tomans to the wallet")
	_check(main.get_stored_stock(0) == initial_wood - 100, "sold wood is removed from the warehouse")

	laptop._show_home()
	laptop._open_shop()
	laptop._do_sell(0, 10)
	_check(main.get_money() == 11_000_000, "the sell page can sell a partial quantity")
	_check(laptop._status_label.text.contains("فروخته شد"), "the shop confirms the sale in its page")

	main._wood = 0
	main._iron = 0
	main._sync_carry()
	var bought: Dictionary = main.buy_resource(0, 10)
	_check(bought["bought"] == 10, "the buy page adds wood to the backpack")
	_check(main.get_money() == 9_500_000, "buying 10 wood costs 1,500,000 tomans")
	_check(main._wood == 10, "bought wood appears in the backpack")

	main._wood = 90
	var full: Dictionary = main.buy_resource(0, 1)
	_check(full["bought"] == 0 and full["reason"] == "full", "a full backpack rejects purchases")

	main._wood = 10
	main._sync_carry()
	main._money = 0
	var broke: Dictionary = main.buy_resource(0, 1)
	_check(broke["bought"] == 0 and broke["reason"] == "money", "an empty wallet rejects purchases")

	main.hud.close_laptop()
	_check(not main.hud.is_laptop_open(), "closing the laptop returns to the pause menu")


func _test_character_visuals() -> void:
	var rig: SoldierRig = main.player.get_rig()
	var body := rig.find_child("vanguard_Mesh", true, false) as MeshInstance3D
	_check(body != null, "soldier body mesh was found")
	if body != null:
		var camo := load("res://models/soldier_camo.png") as Texture2D
		var material := body.material_override as BaseMaterial3D
		_check(camo != null and material != null and material.albedo_texture == camo, "the body uses the desert camo material")

	rig.play_scrubbed("Chop", 0.62)
	var skel: Skeleton3D = rig._find_skeleton(rig._model)
	_check(skel != null, "soldier skeleton is available for the chop test")
	if skel == null:
		return
	var hips := skel.find_bone("mixamorig_Hips")
	var hip_rest := skel.get_bone_rest(hips)
	_check(skel.get_bone_pose_position(hips).distance_to(hip_rest.origin) < 0.001, "the chop keeps the hips planted")
	for bone_name in ["mixamorig_LeftUpLeg", "mixamorig_RightUpLeg"]:
		var bone := skel.find_bone(bone_name)
		var rest := skel.get_bone_rest(bone)
		var pose := skel.get_bone_pose_rotation(bone)
		var rest_q := rest.basis.get_rotation_quaternion()
		_check(absf(pose.dot(rest_q)) > 0.999, "the chop keeps %s stable" % bone_name)


func _test_face_animation() -> void:
	var rig: SoldierRig = main.player.get_rig()
	var face = rig.get_face()
	_check(face != null, "the soldier head owns a procedural face rig")
	if face == null:
		return
	var eyes: Array = face.get_eye_nodes()
	var lids: Array = face.get_lid_nodes()
	_check(eyes.size() == 2 and eyes[0] is Node3D and eyes[1] is Node3D, "the face has two animated eyeballs")
	_check(lids.size() == 4, "each eye has separate upper and lower eyelids")
	face.set_process(false)
	face.force_gaze(0.0, 0.0)
	face.advance(0.2)
	face.force_gaze(0.22, -0.03)
	face.advance(0.01)
	var left_eye := eyes[0] as Node3D
	var right_eye := eyes[1] as Node3D
	_check(left_eye.rotation.y > 0.15 and right_eye.rotation.y > 0.15, "both eyes turn toward the gaze direction")
	_check(left_eye.rotation.x > 0.0, "looking down pitches the eyes naturally")
	var open_lid := (lids[0] as Node3D).rotation.x
	face.force_gaze(0.0, 0.0)
	face.force_blink(false)
	var peak := 0.0
	for i in 10:
		face.advance(0.01)
		peak = maxf(peak, face.get_blink_amount())
	var closed_lid := (lids[0] as Node3D).rotation.x
	_check(peak > 0.95, "a blink closes the eyelids completely")
	_check(absf(closed_lid - open_lid) > 0.35, "the upper eyelids rotate down over the eyes")
	for i in 40:
		face.advance(0.01)
	_check(face.get_blink_amount() < 0.02, "the eyelids reopen after the blink")
	# Let the simulation run for 30 seconds: gaze should saccade on its own
	# and blinks should happen every few seconds.
	face.force_gaze(0.0, 0.0)
	var start_gaze: Vector2 = face.get_gaze()
	var gaze_moved := false
	var max_yaw := 0.0
	var blink_count := 0
	var was_blinking := false
	for i in 3000:
		face.advance(0.01)
		var gaze: Vector2 = face.get_gaze()
		if gaze.distance_to(start_gaze) > 0.03:
			gaze_moved = true
		max_yaw = maxf(max_yaw, absf(gaze.x))
		if face.is_blinking() and not was_blinking:
			blink_count += 1
		was_blinking = face.is_blinking()
	_check(gaze_moved, "the eyes move on their own with natural saccades")
	_check(max_yaw > 0.05 and max_yaw <= 0.33, "eye movement stays within natural gaze limits")
	_check(blink_count >= 2 and blink_count <= 20, "natural blinking happens every few seconds")
	face.set_process(true)


func _test_world_expansion() -> void:
	_check(DesertWorld.SIZE >= 1360.0, "the desert map is doubled")
	var site: Vector3 = main.world.get_second_castle_site()
	var flat_lo := site.y
	var flat_hi := site.y
	for ring in [8.0, 24.0, 40.0]:
		for i in 12:
			var ang := TAU * float(i) / 12.0
			var x := site.x + cos(ang) * float(ring)
			var z := site.z + sin(ang) * float(ring)
			var h: float = main.world.height_at(x, z)
			flat_lo = minf(flat_lo, h)
			flat_hi = maxf(flat_hi, h)
	_check(flat_hi - flat_lo < 0.06, "the second castle clearing is flat")
	_check(Vector2(site.x, site.z).length() > 150.0, "the second castle clearing is separate from the first camp")
	_check(Vector2(site.x, site.z).length() < DesertWorld.SIZE * 0.5 - 60.0, "the second castle clearing is inside the map")
	_check(main.world.track_distance(site.x, site.z) > 20.0, "the second castle clearing is away from the road")
	var clear := true
	for entry in main.world.trees:
		var tp: Vector3 = entry["pos"]
		if Vector2(tp.x - site.x, tp.z - site.z).length() < DesertWorld.SECOND_PAD_RADIUS:
			clear = false
			break
	for rock in main.world.rock_obstacles:
		if Vector2(float(rock["x"]) - site.x, float(rock["z"]) - site.z).length() < DesertWorld.SECOND_PAD_RADIUS:
			clear = false
			break
	_check(clear, "the second castle clearing is free of trees and rocks")
	_check(absf(main.world.height_at(0.0, -13.0) - (-0.322)) < 0.05, "camp heights stay stable for old saves")
	_check(main.world.height_at(430.0, 430.0) < DesertWorld.WATER_Y, "the lake basin sits below the water level")
	_check(main.world.find_child("LakeWater", true, false) != null, "the world has a water surface")
	var summits: Array = main.world.get_main_peak_summits()
	_check(summits.size() >= 3 and (summits[0] as Vector3).y > 55.0, "the main peaks rise over the desert as walkable heightfield")
	var path_pts: PackedVector2Array = main.world.get_mountain_path_points(0)
	_check(path_pts.size() > 50, "the summit switchback path exists")
	if path_pts.size() > 2:
		var max_grade := 0.0
		for i in range(3, path_pts.size()):
			var dy: float = main.world.height_at(path_pts[i].x, path_pts[i].y) - main.world.height_at(path_pts[i - 3].x, path_pts[i - 3].y)
			var seg_len: float = path_pts[i].distance_to(path_pts[i - 3])
			max_grade = maxf(max_grade, absf(dy) / maxf(seg_len, 0.001))
		_check(max_grade < 0.75, "the summit path climbs at a walkable grade")
	_check(main.world.find_child("GrassTufts", true, false) != null, "the world has grass tufts")
	var river_probe: Vector2 = main.world._river_distance_and_bed(-110.0, 440.0)
	_check(river_probe.x < 1.0 and absf(main.world.height_at(-110.0, 440.0) - river_probe.y) < 0.35, "the river channel is carved to its bed")
	_check(main.world.find_child("RiverWater", true, false) != null, "the world has river water")
	_check(main.world.find_children("NaturePalm*", "", true, false).size() >= 8, "palms grow on the shore")
	_check(main.world.find_children("NatureAcacia*", "", true, false).size() >= 6, "acacias dot the savanna")
	_check(main.world.find_children("NatureReeds*", "", true, false).size() >= 10, "reeds line the waterline")
	_check(main.world.find_children("NatureSpire*", "", true, false).size() >= 3, "sandstone spires stand as landmarks")


func _test_tactical_map() -> void:
	_check(main.world.map_texture != null, "the world generates a tactical map texture")
	_check(main.world.map_texture_size == DesertWorld.SEGMENTS + 1, "the map texture matches the terrain grid")
	_check(main.hud._minimap != null, "the HUD owns a live minimap")
	_check(main.hud._minimap_panel.anchor_left > 0.99, "the minimap sits in the top-right corner")
	var near_marker: Vector3 = main.player.global_position
	_check(main.hud._minimap.is_marker_in_minimap_range(near_marker), "markers near the soldier stay normal minimap pins")
	_check(not main.hud._minimap.is_marker_in_minimap_range(near_marker + Vector3(140.0, 0.0, 0.0)), "markers beyond the minimap range become edge arrows")
	main.hud.hide_overlay()
	_check(main.hud._minimap_panel.visible, "the minimap is visible while playing")
	main.hud.show_pause()
	_check(not main.hud._minimap_panel.visible, "the minimap hides in the pause menu")
	main.hud.show_map_panel()
	_check(main.hud._map_panel.visible, "the pause menu opens the tactical map")
	var map = main.hud._strategic_map
	map.size = Vector2(1000.0, 600.0)
	map.set_view_to_player()
	var before: Vector2 = map.get_view_center()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(500.0, 300.0)
	map._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = Vector2(620.0, 300.0)
	map._gui_input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(620.0, 300.0)
	map._gui_input(release)
	_check(map.get_view_center().x < before.x - 1.0, "dragging pans the tactical map")
	var markers_before: int = main.hud._map_markers.size()
	var click_press := InputEventMouseButton.new()
	click_press.button_index = MOUSE_BUTTON_LEFT
	click_press.pressed = true
	click_press.position = Vector2(500.0, 300.0)
	map._gui_input(click_press)
	var click_release := InputEventMouseButton.new()
	click_release.button_index = MOUSE_BUTTON_LEFT
	click_release.pressed = false
	click_release.position = Vector2(500.0, 300.0)
	map._gui_input(click_release)
	_check(main.hud._map_markers.size() == markers_before + 1, "a click places a map marker")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(500.0, 300.0)
	var zoom_before: float = map.get_view_width()
	map._gui_input(wheel)
	_check(map.get_view_width() < zoom_before, "the mouse wheel zooms the tactical map")
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	right.position = Vector2(500.0, 300.0)
	map._gui_input(right)
	_check(main.hud._map_markers.size() == markers_before, "right click removes a map marker")
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	main.hud._input(esc)
	_check(not main.hud._map_panel.visible, "Esc returns from the map to the pause card")
	main.hud.hide_overlay()


func _test_day_night() -> void:
	var cycle = main.day_night
	_check(cycle != null, "the scene owns a day/night clock")
	if cycle == null:
		return
	_check(cycle.DAY_LENGTH_SECONDS == 1440.0, "a full day lasts 24 real minutes")
	var start: float = cycle.hour
	cycle.advance(60.0)
	_check(cycle.hour > start + 0.5, "the clock advances with real time")

	cycle.set_time(12.0, 3)
	_check(absf(cycle.hour - 12.0) < 0.01, "time can be set to noon")
	_check(cycle._sun.visible and cycle._sun.light_energy > 1.0, "the sun lights the world at noon")
	_check(not cycle._moon.visible, "the moon is hidden at noon")

	cycle.set_time(0.0, 3)
	_check(not cycle._sun.visible, "the sun is hidden at midnight")
	_check(cycle._moon.visible and cycle._moon.light_energy > 0.1, "the moon lights the world at midnight")
	var parts: Dictionary = cycle.get_clock_parts()
	_check(int(parts.hour) == 0 and int(parts.day) == 3, "the clock reports day and hour")
	_check(main.hud._clock_label.text.contains(":"), "the HUD shows the clock")
	_check(main.hud._clock_label.text.length() > 4, "the HUD clock has a day label")
	_check(absf(cycle.game_hours_for(60.0) - 1.0) < 0.001, "one real minute is one in-game hour")

	var before_speed := Engine.time_scale
	main._cycle_debug_speed()
	_check(Engine.time_scale > before_speed, "the debug speed button increases game speed")
	Engine.time_scale = 1.0
	main._debug_speed_index = 1
	main.hud.set_debug_speed(1.0)


func _test_base_and_save() -> void:
	main._money = 2_000_000
	main.hud.set_money(main._money)
	main.hud.open_laptop()
	var laptop = main.hud._laptop
	laptop._open_base_page()
	_check(laptop._base_page.visible, "the laptop has a base construction page")
	_check(main.can_build_base(), "the base is available with 100 wood and 2,000,000 tomans")
	_check(not laptop._base_build_btn.disabled, "the base build button is enabled when affordable")
	main.hud.close_laptop()

	var wood_before := int(main.get_total_wood())
	var result: Dictionary = main.build_base()
	_check(bool(result.get("built", false)), "the base construction succeeds")
	_check(main.is_base_built(), "the base is marked as built")
	var base_site: Vector3 = main.base_system.get_site_position()
	var base_fit: Dictionary = TerrainFitScript.footprint_info(main.world, base_site, main.base_system.site_rotation, Vector2(-6.4, -4.8), Vector2(6.4, 15.4), 4, 4)
	_check(base_site.y >= float(base_fit["max_y"]) + 0.015, "the base pad sits on the highest ground under its footprint")
	var base_foundation_ok := false
	var base_bottom_limit: float = float(base_fit["min_y"]) - base_site.y - 0.2
	for child in main.base_system._house.get_children():
		if child is StaticBody3D and child.get_child_count() > 0:
			var cs := child.get_child(0) as CollisionShape3D
			if cs != null and cs.shape is BoxShape3D:
				var box := cs.shape as BoxShape3D
				if box.size.z > 17.0 and box.size.z < 19.0 and child.position.z > 4.0 and child.position.z < 5.0:
					var bottom: float = child.position.y - box.size.y * 0.5
					if bottom <= base_bottom_limit:
						base_foundation_ok = true
	_check(base_foundation_ok, "the base has a deep stone foundation skirt reaching the uneven ground")
	_check(int(main.get_total_wood()) == wood_before - 100, "the base consumes 100 wood from storage/backpack")
	_check(main.get_money() == 0, "the base consumes 2,000,000 tomans")
	_check(main.base_system.get_villagers().size() == 4, "the base has four chatting villagers")
	var npc0 = main.base_system.get_villagers()[0]
	_check(npc0.CHOP_WORK_TIME == 21.0 and npc0.MINE_WORK_TIME == 40.0, "villagers work at one fifth of player speed")
	_check(npc0.WALK_SPEED == 2.15, "villagers use their own walk speed")
	_check(npc0.is_seated() and not npc0._backpack.visible, "villagers start seated with an empty hidden backpack")
	_check(main.base_system._fire_light != null, "the base has a campfire light")
	_check(main.base_system.get_roof_climb_path(main.player.global_position).size() == 4, "the roof ladder has a smooth climb path")
	main.player.set_busy(false)
	_check(main.player.start_climb(main.base_system.get_roof_climb_path(main.player.global_position)), "the player can start climbing the ladder")
	_check(main.player.climbing and main.player.collision_layer == 0, "climbing disables body collision while moving")
	main.player.cancel_climb()
	_check(not main.player.climbing and main.player.collision_layer == 2, "cancelling a climb restores the player collider")
	_check(main.player.camera_distance < 4.0, "the camera sits closer to the soldier")
	_check(bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false)), "physics interpolation smooths the running camera")
	_check(main.base_system._door_body != null and main.base_system._door_body.collision_layer == 0, "the house door starts open and passable")
	_check(npc0.WORK_SHIFT_HOURS == 8.0 and npc0.REST_HOURS == 16.0, "workers have an eight-hour shift and sixteen-hour rest")
	_check(npc0.collision_layer == 4 and npc0.collision_mask == 14, "villagers collide with players and other villagers, but not terrain")
	_check(main.player.collision_mask == 13, "the player collides with villagers as well as the world")
	var exit0: Array = main.base_system.get_npc_exit_route(0)
	var exit1: Array = main.base_system.get_npc_exit_route(1)
	_check(not exit0.is_empty() and not exit1.is_empty() and exit0[0].distance_to(exit1[0]) > 0.3, "villagers use different exit lanes")
	var tree_a: Dictionary = main.base_system.claim_npc_tree(0, main.player.global_position)
	var tree_b: Dictionary = main.base_system.claim_npc_tree(1, main.player.global_position)
	var tree_c: Dictionary = main.base_system.claim_npc_tree(2, main.player.global_position)
	var tree_d: Dictionary = main.base_system.claim_npc_tree(3, main.player.global_position)
	_check(not tree_a.is_empty() and not tree_b.is_empty() and not tree_c.is_empty() and not tree_d.is_empty(), "standing trees can be reserved")
	var tree_keys := {
		int(tree_a.get("index", -1)): true,
		int(tree_b.get("index", -2)): true,
		int(tree_c.get("index", -3)): true,
		int(tree_d.get("index", -4)): true,
	}
	_check(tree_keys.size() == 4, "four villagers reserve four different trees")
	var wh_a: Dictionary = main.base_system.claim_npc_warehouse(0, 0, main.player.global_position)
	var wh_b: Dictionary = main.base_system.claim_npc_warehouse(1, 0, main.player.global_position)
	_check(not wh_a.is_empty() and not wh_b.is_empty() and int(wh_a.get("slot", -1)) != int(wh_b.get("slot", -2)), "villagers claim different warehouse sides")
	main.base_system.release_npc_claims(0)
	main.base_system.release_npc_claims(1)
	main.base_system.release_npc_claims(2)
	main.base_system.release_npc_claims(3)
	_check(main.base_system.is_near_roof_ladder(main.base_system.get_second_floor_position()), "the second-floor ladder can be used")
	_check(main.base_system.is_near_roof_hatch(main.base_system.get_roof_position()), "the roof hatch can be used")
	laptop.refresh()
	_check(laptop._base_build_btn.disabled, "the base button becomes disabled after building")

	var saved_pos: Vector3 = main.player.global_position
	var saved_warehouses := int(main.warehouse_system.get_count())
	var saved_hour: float = main.day_night.hour
	var saved_day: int = main.day_night.day
	main.save_path = "user://test_zpu4_save.json"
	main._save_game()
	_check(FileAccess.file_exists(main.save_path), "the save file is written")

	main._money = 123456
	main._wood = 1
	main.warehouse_system.restore([])
	main.base_system.restore({"built": false})
	main.day_night.set_time(8.0, 7)
	main.player.global_position = Vector3(0.0, 8.0, 0.0)
	main._load_game()

	_check(main.is_base_built(), "loading restores the built base")
	_check(int(main.warehouse_system.get_count()) == saved_warehouses, "loading restores all warehouses")
	_check(main.get_money() == 0, "loading restores the saved wallet")
	_check(int(main.get_total_wood()) == wood_before - 100, "loading restores stored and carried wood")
	_check(main.player.global_position.distance_to(saved_pos) < 1.0, "loading restores the player position")
	_check(absf(main.day_night.hour - saved_hour) < 0.02 and main.day_night.day == saved_day, "loading restores the time of day")

	var base = main.base_system
	var all_npcs = base.get_villagers()
	_check(base.send_all_villagers_inside() == 4, "all villagers can be ordered inside the house")
	for npc in all_npcs:
		npc._place_inside()
	_check(base.are_all_villagers_inside() and base.get_villager_inside_count() == 4, "all villagers are registered inside the house")
	_check(base.set_door_locked(true), "the house door locks after everyone is inside")
	_check(base.is_door_locked() and base._door_body.collision_layer == 1, "the locked door blocks the player")
	main._save_game()
	base.restore({"built": false})
	main._load_game()
	base = main.base_system
	_check(base.is_door_locked(), "loading restores the locked house door")
	_check(base.get_villager_inside_count() == 4, "loading restores all villagers inside the house")
	_check(base.set_door_locked(false), "the debug control can unlock the house door")

	var shift_npc = base.get_villagers()[0]
	shift_npc.task = "wood"
	shift_npc.state = shift_npc.State.CHOPPING
	shift_npc._work_left_hours = 0.01
	shift_npc._work_timer = 999.0
	shift_npc._physics_process(1.0)
	_check(shift_npc._shift_done, "a worker stops after the eight-hour shift")
	shift_npc.command_return()

	if FileAccess.file_exists(main.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(main.save_path))
