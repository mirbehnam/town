extends Node
## Tests the Stronghold-style main menu, the expanded 4080 m world with five
## empty castle clearings, and the LAN host flow that builds each player's
## default castle at the selected site ID.

const MAIN_SCENE := "res://scenes/main.tscn"
const PORT := 7781

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 75.0
	watchdog.one_shot = true
	watchdog.ignore_time_scale = true
	watchdog.timeout.connect(func() -> void:
		print("CASTLE LAN TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	main = (load(MAIN_SCENE) as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.8).timeout

	# --- Main menu (Stronghold-Crusader inspired) -------------------------
	_check(main.state == main.State.INTRO, "the game starts in the main menu state")
	_check(main.main_menu != null and main.main_menu.visible, "the Stronghold-style main menu is visible at startup")
	_check(main.hud != null and not main.hud.visible, "the in-game HUD is hidden while the main menu is open")
	var menu = main.main_menu
	for action_id in ["new_game", "continue_game", "lan", "settings", "help", "quit"]:
		_check(menu.get_button(action_id) != null, "the main menu has the '%s' button" % action_id)
	_check(menu.get_button("new_game") != null and menu.get_button("new_game").text.contains("جدید"), "the primary menu button starts a new game")
	_check(menu.get_button("lan") != null and menu.get_button("lan").text.contains("LAN"), "the main menu exposes the LAN network game button")
	menu.open_lan_panel()
	_check(menu.get_open_subpanel() == "lan", "the LAN panel opens from the main menu")
	_check(menu.get_site_button_count() == 5, "the LAN panel lists five castle-site ID choices")
	menu.select_site(4)
	_check(menu.get_selected_site_id() == 4, "a castle site ID can be selected in the LAN panel")
	_check(menu.get_site_button(4) != null and menu.get_site_button(4).button_pressed, "the selected site button is highlighted")
	menu.set_lan_mode_host(false)
	_check(not menu.is_lan_mode_host(), "the LAN panel switches between host and join modes")
	menu.set_lan_mode_host(true)
	menu.open_settings_panel()
	_check(menu.get_open_subpanel() == "settings", "the settings panel opens from the main menu")
	menu.open_help_panel()
	_check(menu.get_open_subpanel() == "help", "the help panel opens from the main menu")
	menu._show_subpanel("")

	# --- Expanded world and five empty castle sites -----------------------
	_check(DesertWorld.SIZE >= 4000.0, "the desert map is several times larger (at least 4000 m per side)")
	_check(main.world.find_child("DesertFloor", true, false) != null, "the detailed inner terrain floor exists")
	for strip_name in ["OuterTerrainNorth", "OuterTerrainSouth", "OuterTerrainWest", "OuterTerrainEast"]:
		_check(main.world.find_child(strip_name, true, false) != null, "the outer terrain strip %s exists" % strip_name)
		_check(main.world.find_child(strip_name + "Body", true, false) != null, "the outer terrain %s has a collision body" % strip_name)
	_check(main.world.map_texture != null and main.world.map_texture_size == DesertWorld.SEGMENTS + 1, "the tactical map texture covers the expanded world grid")
	var sites: Array = main.world.get_castle_sites()
	_check(sites.size() == 5, "the world defines five large castle clearings")
	var ids := {}
	var unique_ids := true
	for site in sites:
		var sid := int(site["id"])
		if ids.has(sid):
			unique_ids = false
		ids[sid] = true
	_check(unique_ids, "each castle clearing has a unique ID")
	for site in sites:
		var sid := int(site["id"])
		var sx := float(site["x"])
		var sz := float(site["z"])
		var radius: float = float(site["radius"])
		var lo: float = float(main.world.height_at(sx, sz))
		var hi: float = lo
		for ring in [25.0, 55.0, 85.0]:
			for i in 12:
				var ang: float = TAU * float(i) / 12.0
				var h: float = float(main.world.height_at(sx + cos(ang) * float(ring), sz + sin(ang) * float(ring)))
				lo = minf(lo, h)
				hi = maxf(hi, h)
		_check(hi - lo < 0.08, "castle clearing %d is a large flat pad" % sid)
		_check(radius >= 80.0, "castle clearing %d is large enough for a default castle" % sid)
		_check(Vector2(sx, sz).length() < DesertWorld.SIZE * 0.5 - 120.0, "castle clearing %d is inside the map bounds" % sid)
		_check(Vector2(sx, sz).length() > 900.0, "castle clearing %d is out in the expanded world" % sid)
		var clear := true
		for tree in main.world.trees:
			var tp: Vector3 = tree["pos"]
			if Vector2(tp.x - sx, tp.z - sz).length() < radius:
				clear = false
				break
		if clear:
			for rock in main.world.rock_obstacles:
				if Vector2(float(rock["x"]) - sx, float(rock["z"]) - sz).length() < radius:
					clear = false
					break
		_check(clear, "castle clearing %d is empty of trees and rock obstacles in single-player" % sid)
	var far_apart := true
	for i in sites.size():
		for j in range(i + 1, sites.size()):
			var a: Dictionary = sites[i]
			var b: Dictionary = sites[j]
			if Vector2(float(a["x"]) - float(b["x"]), float(a["z"]) - float(b["z"])).length() < 700.0:
				far_apart = false
	_check(far_apart, "the five castle clearings are well separated across the map")
	_check(main.castle_site_system != null and main.castle_site_system.get_castle_count() == 0, "all castle clearings stay empty in single-player")
	_check(main.castle_site_system.get_child_count() == 0, "no default castle is built outside a LAN game")
	_check(main.get_node_or_null("MenuBackdropCastle") != null, "the menu has a decorative castle backdrop")
	_check(main._menu_castle.visible, "the decorative menu castle is shown behind the main menu")
	_check(main._intro_camera != null and not main._intro_camera.is_position_behind(main._menu_castle.global_position), "the menu camera frames the castle")
	var intro_pos_before: Vector3 = main._intro_camera.global_position
	var intro_angle_before: float = main._intro_angle
	main._update_intro_camera(1.0 / 30.0)
	main._update_intro_camera(1.0 / 120.0)
	main._update_intro_camera(1.0 / 60.0)
	_check(intro_pos_before.distance_to(main._intro_camera.global_position) < 3.0, "the menu castle orbit never jumps between camera updates")
	_check(absf(main._intro_angle - intro_angle_before) < 0.01, "the menu orbit advances by elapsed time, not per frame")

	# --- LAN host flow from the menu --------------------------------------
	_check(main.start_lan_host(PORT, 2), "hosting a LAN game with site ID 2 succeeds")
	_check(main.state == main.State.PLAYING, "starting a LAN host enters the playing state")
	_check(not main.main_menu.visible, "the main menu hides after starting the LAN game")
	_check(not main._menu_castle.visible, "the decorative menu castle is hidden from gameplay")
	_check(main.hud.visible, "the HUD appears when the LAN game starts")
	_check(main.net_sync.is_castle_lan_mode(), "NetSync enters LAN castle mode for a selected site")
	_check(main.castle_site_system.is_occupied(2), "the host's default castle is built at the selected site ID")
	_check(main.castle_site_system.get_castle_count() == 1, "only the host castle exists before a second player joins")
	var castle: Node3D = main.castle_site_system.get_castle(2)
	_check(castle != null, "the host castle node exists")
	if castle != null:
		var site_info: Dictionary = main.world.get_castle_site_by_id(2)
		_check(Vector2(castle.global_position.x - float(site_info["x"]), castle.global_position.z - float(site_info["z"])).length() < 1.0, "the castle sits at its site ID centre")
		var mesh_count: int = castle.find_children("*", "MeshInstance3D", true, false).size()
		_check(mesh_count >= 10, "the Sculta castle prefab has its multi-part structure")
		var label := castle.get_node_or_null("OwnerLabel") as Label3D
		_check(label != null and label.text.contains("میزبان") and label.text.contains("۲"), "the castle label shows its owner and site ID")
		var collider := castle.get_node_or_null("CastleCollider") as StaticBody3D
		_check(collider != null and collider.get_child_count() >= 8, "the castle has wall/tower/gate colliders")
		var banners := castle.find_child("banners", true, false) as MeshInstance3D
		_check(banners != null and banners.material_override is StandardMaterial3D, "the castle banners use the owner colour material")
		if banners != null and banners.material_override is StandardMaterial3D:
			var bm := banners.material_override as StandardMaterial3D
			_check(absf(bm.albedo_color.r - 0.72) < 0.05 and bm.albedo_color.g < 0.25, "the host banner is crimson")
	var site_pos: Vector3 = main.world.get_castle_site_position(2)
	var player_dist: float = Vector2(main.player.global_position.x - site_pos.x, main.player.global_position.z - site_pos.z).length()
	_check(player_dist > 20.0 and player_dist < 42.0, "the host spawns outside the castle gate")
	_check(main.player.global_position.y > main.world.height_at(main.player.global_position.x, main.player.global_position.z) - 1.0, "the host spawns on the clearing ground")

	# Ending the LAN session clears the session-only castles.
	main.net_session.stop_session()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main.castle_site_system.get_castle_count() == 0, "ending the LAN session clears its castles")

	if _failures == 0:
		print("CASTLE LAN TESTS PASSED")
	else:
		print("CASTLE LAN TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)
