extends Node3D
## ZPU-4 desert defense: game flow, projectiles, enemy fire and UI wiring.

const SaveServiceScript := preload("res://scripts/save_service.gd")
const DayNightCycleScript := preload("res://scripts/day_night_cycle.gd")
const NpcDialogueControllerScript := preload("res://scripts/npc_dialogue_controller.gd")
const StoneMineSystemScript := preload("res://scripts/stone_mine_system.gd")
const WallSystemScript := preload("res://scripts/wall_system.gd")
const WallDefinitionScript := preload("res://scripts/wall_definition.gd")
const AnimalManagerScript := preload("res://scripts/animal_manager.gd")
const ColdStorageSystemScript := preload("res://scripts/cold_storage.gd")
const PlayerHelicopterScript := preload("res://scripts/helicopter.gd")
const PlayerTankScript := preload("res://scripts/tank.gd")
const NetSessionScript := preload("res://scripts/net_session.gd")
const NetSyncScript := preload("res://scripts/net_sync.gd")
const CastleSiteSystemScript := preload("res://scripts/castle_site_system.gd")
const CastleModelScript := preload("res://scripts/castle_model.gd")
const MainMenuScript := preload("res://scripts/main_menu.gd")

enum State { INTRO, PLAYING, PAUSED, GAMEOVER }

const MOUNT_RANGE: float = 11.6
const PLAYER_BULLET_SPEED: float = 230.0
const ENEMY_BULLET_SPEED: float = 205.0
const PLAYER_BULLET_COUNT: int = 180
const ENEMY_BULLET_COUNT: int = 120
const SHELL_COUNT: int = 12
const SHELL_SPEED: float = 140.0
const SHELL_GRAVITY: float = 4.0
const SHELL_DAMAGE_SCALE: float = 4.0
const PLANE_HIT_RADIUS: float = 3.8
const BACKPACK_WOOD_MAX: int = 90
const BACKPACK_IRON_MAX: int = 10
const BACKPACK_STONE_MAX: int = 20
const SELL_PRICES := [100_000, 500_000, 300_000]
const BUY_PRICES := [150_000, 700_000, 450_000]
const SAVE_PATH := "user://zpu4_save.json"
const DEBUG_SPEEDS := [0.5, 1.0, 2.0, 4.0, 8.0]

var state: State = State.INTRO
var world: DesertWorld
var player: DesertSoldier
var gun: ZpuGun
var hud: GameHUD
var fx: GameFx
var mine_system: IronMineSystem
var stone_mine_system
var wall_system
var warehouse_system: WarehouseSystem
var base_system: BaseSystem
var animal_manager
var cold_storage
var helicopter
var tank
var net_session
var net_sync
var castle_site_system
var main_menu
var _menu_castle
var _menu_focus: Vector3 = Vector3.ZERO
var planes: Array[EnemyAircraft] = []

var _bullets: Array[Dictionary] = []
var _enemy_bullets: Array[Dictionary] = []
var _shells: Array[Dictionary] = []
var _bullet_root: Node3D
var _score: int = 0
var _kills: int = 0
var _shots: int = 0
var _wood: int = 0
var _iron: int = 0
var _stone: int = 0
var _money: int = 0
var save_path: String = SAVE_PATH
var _intro_camera: Camera3D
var _intro_angle: float = 0.9
var _intro_elapsed: float = 0.0
var _intro_pos: Vector3 = Vector3.ZERO
var _intro_look: Vector3 = Vector3.ZERO
var _intro_radius: float = 66.0
var _intro_height: float = 25.0
var _intro_look_height: float = 7.0
var _intro_speed: float = 0.022
var _player_mount_transform: Transform3D
var _prompt_timer: float = 0.0

var _chopping: bool = false
var _chop_tree: Dictionary = {}
var _chop_elapsed: float = 0.0
var _chop_swing_idx: int = -1
var _repair_standing: bool = false
var _repair_exit_pos: Vector3 = Vector3(0.0, 0.2, -10.4)
var _repair_anim_elapsed: float = 0.0
var _repair_strike_idx: int = -1
var _building_mine: bool = false
var _building_stone_mine: bool = false
var _mine_build_anim_elapsed: float = 0.0
var _mine_build_strike_idx: int = -1
var _stone_build_elapsed: float = 0.0
var _stone_build_strike_idx: int = -1
var _stone_cutting: bool = false
var _stone_cut_strike_idx: int = -1
var _building_warehouse: bool = false
var _warehouse_build_anim_elapsed: float = 0.0
var _warehouse_build_strike_idx: int = -1
var _warehouse_toast_timer: float = 0.0
var _repairing_heli: bool = false
var _heli_repair_exit_pos: Vector3 = Vector3.ZERO
var _heli_repair_anim_elapsed: float = 0.0
var _heli_repair_strike_idx: int = -1
var _heli_health_band: int = 2
var _impact_events: int = 0
var _repairing_tank: bool = false
var _tank_repair_exit_pos: Vector3 = Vector3.ZERO
var _tank_repair_anim_elapsed: float = 0.0
var _tank_repair_strike_idx: int = -1
var _tank_health_band: int = 2
var _in_mine: bool = false
var _mine_exit_pos: Vector3 = Vector3.ZERO
var npc_dialogue
var day_night
var _debug_speed_index: int = 1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_environment()

	world = DesertWorld.new()
	world.name = "Desert"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	fx = GameFx.new()
	fx.name = "Fx"
	fx.world = world
	fx.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(fx)

	player = DesertSoldier.new()
	player.name = "Soldier"
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(player)
	var spawn_height := world.height_at(0.0, -13.0)
	player.set_spawn(Transform3D(Basis.IDENTITY, Vector3(0.0, spawn_height + 0.15, -13.0)))

	gun = ZpuGun.new()
	gun.name = "ZpuGun"
	gun.process_mode = Node.PROCESS_MODE_PAUSABLE
	gun.set_fx(fx)
	add_child(gun)

	helicopter = PlayerHelicopterScript.new()
	helicopter.name = "Helicopter"
	helicopter.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(helicopter)
	helicopter.setup(world, fx)
	helicopter.health_changed.connect(_on_heli_health_changed)
	helicopter.destroyed.connect(_on_heli_destroyed)
	helicopter.crash_landed.connect(_on_heli_crash_landed)
	helicopter.repair_progressed.connect(_on_heli_repair_progressed)
	helicopter.repair_finished.connect(_on_heli_repair_finished)
	helicopter.touchdown.connect(_on_heli_touchdown)
	helicopter.hover_assist_changed.connect(func(on: bool) -> void:
		hud.show_toast("نگه‌دارنده هاور: " + ("روشن" if on else "خاموش"))
	)
	helicopter.camera_mode_changed.connect(func(mode: int) -> void:
		var names := ["دوربین تعقیب", "دوربین نزدیک", "دوربین سینمایی"]
		hud.show_toast(names[clampi(mode, 0, names.size() - 1)])
	)
	helicopter.landing_light_changed.connect(func(on: bool) -> void:
		hud.show_toast("نور فرود: " + ("روشن" if on else "خاموش"))
	)
	helicopter.vrs_changed.connect(func(active: bool) -> void:
		if active:
			hud.show_toast("حلقه گرداب (VRS)! سرعت جلو بگیرید تا از آن بیرون بیایید")
			Sfx.play_heli_warning()
	)
	helicopter.pilotless_autoland_landed.connect(func() -> void:
		hud.show_toast("فرود خودکار هلیکوپتر انجام شد — آماده‌ی سوار شدن است")
	)

	tank = PlayerTankScript.new()
	tank.name = "Tank"
	tank.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(tank)
	tank.setup(world, fx)
	tank.health_changed.connect(_on_tank_health_changed)
	tank.destroyed.connect(_on_tank_destroyed)
	tank.shot_fired.connect(_on_tank_shot_fired)
	tank.repair_progressed.connect(_on_tank_repair_progressed)
	tank.repair_finished.connect(_on_tank_repair_finished)

	net_session = NetSessionScript.new()
	net_session.name = "NetSession"
	add_child(net_session)
	net_sync = NetSyncScript.new()
	net_sync.name = "NetSync"
	add_child(net_sync)
	net_sync.setup(self, net_session)
	net_sync.session_lost.connect(func(reason: String) -> void:
		if hud != null:
			hud.show_toast(reason)
	)
	castle_site_system = CastleSiteSystemScript.new()
	castle_site_system.name = "CastleSiteSystem"
	castle_site_system.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(castle_site_system)
	castle_site_system.setup(world)
	net_sync.set_castle_system(castle_site_system)

	mine_system = IronMineSystem.new()
	mine_system.name = "IronMineSystem"
	mine_system.process_mode = Node.PROCESS_MODE_PAUSABLE
	mine_system.setup(world, fx)
	add_child(mine_system)

	stone_mine_system = StoneMineSystemScript.new()
	stone_mine_system.name = "StoneMineSystem"
	stone_mine_system.process_mode = Node.PROCESS_MODE_PAUSABLE
	stone_mine_system.setup(world, fx)
	add_child(stone_mine_system)

	warehouse_system = WarehouseSystem.new()
	warehouse_system.name = "WarehouseSystem"
	warehouse_system.process_mode = Node.PROCESS_MODE_PAUSABLE
	warehouse_system.setup(world, fx, mine_system)
	add_child(warehouse_system)

	base_system = BaseSystem.new()
	base_system.name = "BaseSystem"
	base_system.process_mode = Node.PROCESS_MODE_PAUSABLE
	base_system.setup(world, fx, warehouse_system, mine_system, day_night, stone_mine_system)
	add_child(base_system)

	wall_system = WallSystemScript.new()
	wall_system.name = "WallSystem"
	wall_system.process_mode = Node.PROCESS_MODE_PAUSABLE
	wall_system.setup(world, day_night, base_system, self)
	add_child(wall_system)
	base_system.set_wall_system(wall_system)

	cold_storage = ColdStorageSystemScript.new()
	cold_storage.name = "ColdStorageSystem"
	cold_storage.process_mode = Node.PROCESS_MODE_PAUSABLE
	cold_storage.setup(world, fx, base_system)
	add_child(cold_storage)
	base_system.set_cold_storage(cold_storage)
	cold_storage.meat_changed.connect(_on_cold_meat_changed)
	cold_storage.build_completed.connect(_on_cold_storage_completed)
	cold_storage.build_progressed.connect(_on_cold_storage_progress)

	animal_manager = AnimalManagerScript.new()
	animal_manager.name = "AnimalManager"
	animal_manager.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(animal_manager)
	animal_manager.animal_hunted.connect(_on_animal_hunted)
	animal_manager.setup(world, base_system, player)
	base_system.set_animal_manager(animal_manager)

	hud = GameHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup_laptop(self)
	hud.setup_map(self)
	hud.setup_build_menu(self)
	hud.set_money(_money)
	npc_dialogue = NpcDialogueControllerScript.new()
	npc_dialogue.setup(hud, base_system, mine_system, stone_mine_system, player, animal_manager)
	npc_dialogue.net_command_handler = Callable(net_sync, "request_npc_command")

	_build_bullets()
	_build_shells()
	_build_planes()

	gun.shot_fired.connect(_on_gun_shot)
	gun.health_changed.connect(_on_gun_health)
	gun.heat_changed.connect(_on_gun_heat)
	gun.repair_changed.connect(_on_gun_repair)
	gun.destroyed.connect(_on_gun_destroyed)
	player.died.connect(_on_player_died)
	player.health_changed.connect(_on_player_health)
	mine_system.build_progressed.connect(_on_mine_build_progressed)
	mine_system.build_completed.connect(_on_mine_build_completed)
	mine_system.iron_extracted.connect(_on_iron_extracted)
	mine_system.extract_progressed.connect(_on_mine_extract_progressed)
	stone_mine_system.build_progressed.connect(_on_stone_mine_build_progressed)
	stone_mine_system.build_completed.connect(_on_stone_mine_build_completed)
	stone_mine_system.stone_extracted.connect(_on_stone_extracted)
	stone_mine_system.cut_progressed.connect(_on_stone_cut_progressed)
	warehouse_system.build_progressed.connect(_on_warehouse_build_progressed)
	warehouse_system.build_completed.connect(_on_warehouse_build_completed)
	hud.resume_requested.connect(func() -> void: _set_paused(false))
	hud.mine_build_requested.connect(_on_hud_mine_build_requested)
	hud.stone_mine_build_requested.connect(_on_hud_stone_mine_build_requested)
	hud.wall_panel_requested.connect(_on_wall_panel_requested)
	hud.wall_plan_requested.connect(_on_wall_plan_requested)
	hud.wall_assign_requested.connect(_on_wall_assign_requested)
	hud.wall_pause_requested.connect(_on_wall_pause_requested)
	hud.wall_cancel_requested.connect(_on_wall_cancel_requested)
	hud.wall_next_project_requested.connect(_on_wall_next_project_requested)
	wall_system.project_changed.connect(_refresh_wall_panel)
	wall_system.plan_changed.connect(_refresh_wall_panel)
	hud.warehouse_build_requested.connect(_on_hud_warehouse_build_requested)
	hud.cold_storage_build_requested.connect(_on_cold_storage_build_requested)
	hud.build_action_requested.connect(_on_build_menu_action)
	hud.net_host_requested.connect(_net_host)
	hud.net_join_requested.connect(_net_join)
	hud.save_requested.connect(_save_game)
	hud.load_requested.connect(_load_game)
	hud.debug_speed_cycle_requested.connect(_cycle_debug_speed)
	hud.debug_npc_inside_requested.connect(_debug_send_npcs_inside)
	hud.debug_door_lock_requested.connect(_debug_toggle_door_lock)
	hud.mute_toggled.connect(func() -> void:
		Sfx.set_muted(not Sfx.is_muted())
		hud.set_muted(Sfx.is_muted())
	)

	hud.set_gun_health(gun.health)
	hud.set_player_health(player.health)
	hud.set_heat(gun.heat, gun.overheated)
	hud.set_resources(_wood, _iron, _stone)
	hud.set_warehouse_count(0)
	hud.hide_overlay()
	day_night.clock_changed.connect(_on_clock_changed)
	day_night.emit_clock_now()
	hud.set_debug_speed(1.0)
	_refresh_debug_ui()
	_refresh_stone_mine_hud()
	_refresh_resource_totals()
	_apply_net_cmdline_args()
	_create_menu_castle()
	main_menu = MainMenuScript.new()
	main_menu.name = "MainMenu"
	main_menu.attach(self)
	add_child(main_menu)
	main_menu.open()
	if hud != null:
		hud.visible = false


func _apply_net_cmdline_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var text := String(arg)
		if text == "--mp-host":
			call_deferred("_net_host")
		elif text.begins_with("--mp-join="):
			var spec := text.trim_prefix("--mp-join=")
			var parts := spec.split(":")
			var address := parts[0] if not parts.is_empty() else "127.0.0.1"
			var port := int(parts[1]) if parts.size() > 1 else 7777
			call_deferred("_net_join", address, port if port > 0 else 7777)

	var second_site := world.get_second_castle_site()
	_menu_focus = Vector3(second_site.x, second_site.y, second_site.z)
	_intro_camera = Camera3D.new()
	_intro_camera.name = "IntroCamera"
	_intro_camera.fov = 42.0
	_intro_camera.far = 2400.0
	_intro_camera.current = true
	add_child(_intro_camera)
	_update_intro_camera(0.0)

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _create_menu_castle() -> void:
	var second_site := world.get_second_castle_site()
	if _menu_castle == null:
		_menu_castle = CastleModelScript.new()
		_menu_castle.name = "MenuBackdropCastle"
		_menu_castle.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(_menu_castle)
		var gy: float = world.height_at(second_site.x, second_site.z)
		_menu_castle.global_position = Vector3(second_site.x, gy, second_site.z)
		var dir := Vector2(-second_site.x, -second_site.z)
		if dir.length_squared() < 0.001:
			dir = Vector2(0.0, 1.0)
		dir = dir.normalized()
		_menu_castle.rotation.y = atan2(dir.x, dir.y)
		_menu_castle.build(Color(0.74, 0.17, 0.12), "", 0, false)
	_menu_castle.visible = true


const INTRO_ORBIT_PERIOD := 90.0
const INTRO_ORBIT_RADIUS := 66.0
const INTRO_ORBIT_HEIGHT := 25.0
const INTRO_LOOK_HEIGHT := 7.0
const INTRO_BOB_PERIOD := 17.0


func _update_intro_camera(delta: float) -> void:
	if _intro_camera == null:
		return
	# The old orbit advanced the angle every _process call, so the castle
	# jumped whenever the frame rate dipped. Advance on accumulated time
	# instead and ease through the same smooth-damped values.
	_intro_elapsed += delta
	var orbit_t := TAU * fmod(_intro_elapsed, INTRO_ORBIT_PERIOD) / INTRO_ORBIT_PERIOD
	_intro_angle = 0.9 + orbit_t
	var bob := sin(TAU * _intro_elapsed / INTRO_BOB_PERIOD) * 1.35
	var target_pos := Vector3(
		_menu_focus.x + cos(_intro_angle) * INTRO_ORBIT_RADIUS,
		_menu_focus.y + INTRO_ORBIT_HEIGHT + bob,
		_menu_focus.z + sin(_intro_angle) * INTRO_ORBIT_RADIUS
	)
	var target_look := Vector3(_menu_focus.x, _menu_focus.y + INTRO_LOOK_HEIGHT, _menu_focus.z)
	if _intro_pos == Vector3.ZERO:
		_intro_pos = target_pos
		_intro_look = target_look
	else:
		var w := 1.0 - exp(-6.0 * delta)
		_intro_pos = _intro_pos.lerp(target_pos, w)
		_intro_look = _intro_look.lerp(target_look, 1.0 - exp(-8.0 * delta))
	_intro_camera.global_position = _intro_pos
	_intro_camera.look_at(_intro_look, Vector3.UP)


func _on_clock_changed(hour: int, minute: int, day: int) -> void:
	hud.set_clock(hour, minute, day)


func _cycle_debug_speed() -> void:
	_debug_speed_index = (_debug_speed_index + 1) % DEBUG_SPEEDS.size()
	Engine.time_scale = float(DEBUG_SPEEDS[_debug_speed_index])
	hud.set_debug_speed(Engine.time_scale)
	var raw := str(snappedf(Engine.time_scale, 0.1)).trim_suffix(".0")
	hud.show_toast("سرعت بازی: " + hud._fa(raw) + "×")


func _debug_send_npcs_inside() -> void:
	if base_system == null or not base_system.built:
		hud.show_toast("اول باید پایگاه را بسازید")
		return
	if base_system.is_door_locked():
		hud.show_toast("درب خانه قفل است؛ اول آن را باز کنید")
		return
	var count := base_system.send_all_villagers_inside()
	if count > 0:
		hud.show_toast("NPCها به سمت خانه رفتند؛ بعد از رسیدن درب را قفل کنید")
	else:
		hud.show_toast("NPCها نمی‌توانند داخل بروند؛ بار یا مشغولیت دارند")
	_refresh_debug_ui()


func _debug_toggle_door_lock() -> void:
	if base_system == null or not base_system.built:
		hud.show_toast("اول باید پایگاه را بسازید")
		return
	if base_system.is_door_locked():
		base_system.set_door_locked(false)
		hud.show_toast("درب خانه باز شد")
	elif base_system.set_door_locked(true):
		hud.show_toast("درب خانه قفل شد")
	else:
		hud.show_toast("اول همه‌ی NPCها را داخل خانه بفرستید")
	_refresh_debug_ui()


func _interact_house_door() -> void:
	if base_system == null or not base_system.built:
		return
	if base_system.is_door_locked():
		hud.show_toast("درب خانه قفل است؛ از منوی Esc باز کنید")
		return
	if base_system.set_door_locked(true):
		hud.show_toast("درب خانه قفل شد")
	else:
		hud.show_toast("اول همه‌ی NPCها را داخل خانه بفرستید")
	_refresh_debug_ui()


func _refresh_debug_ui() -> void:
	if hud == null:
		return
	hud.set_debug_speed(Engine.time_scale)
	if base_system == null or not base_system.built:
		hud.set_debug_status("پایگاه ساخته نشده")
		hud.set_debug_door_locked(false)
		return
	var total := base_system.get_villagers().size()
	var inside := base_system.get_villager_inside_count()
	hud.set_debug_status("NPCهای داخل خانه: " + hud._fa(str(inside)) + " / " + hud._fa(str(total)))
	hud.set_debug_door_locked(base_system.is_door_locked())


func _build_environment() -> void:
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load("res://scripts/sky.gdshader")

	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_REALTIME

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.44
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.94
	environment.ssao_enabled = true
	environment.ssao_radius = 1.25
	environment.ssao_intensity = 1.35
	environment.ssao_detail = 0.85
	environment.ssil_enabled = true
	environment.ssil_radius = 4.0
	environment.ssil_intensity = 0.72
	environment.ssr_enabled = true
	environment.ssr_max_steps = 48
	environment.glow_enabled = true
	environment.glow_intensity = 0.45
	environment.glow_strength = 0.9
	environment.glow_bloom = 0.14
	environment.glow_hdr_threshold = 1.1
	environment.fog_enabled = true
	environment.fog_light_color = Color.html("#dbb78c")
	environment.fog_light_energy = 0.65
	environment.fog_density = 0.0014
	environment.fog_sky_affect = 0.06
	environment.fog_aerial_perspective = 0.25
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.09
	environment.adjustment_contrast = 1.055

	var we := WorldEnvironment.new()
	we.environment = environment
	add_child(we)

	var grade_layer := CanvasLayer.new()
	grade_layer.name = "PostProcess"
	grade_layer.layer = 5
	var grade_rect := ColorRect.new()
	grade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grade_mat := ShaderMaterial.new()
	grade_mat.shader = load("res://scripts/grade.gdshader")
	grade_rect.material = grade_mat
	grade_layer.add_child(grade_rect)
	add_child(grade_layer)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color.html("#ffd0a0")
	sun.light_energy = 1.42
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.012
	sun.shadow_normal_bias = 0.45
	add_child(sun)
	var sun_dir := Vector3(-0.55, 0.3, 0.78).normalized()
	sun.global_position = sun_dir * 120.0
	sun.look_at(Vector3.ZERO, Vector3.UP)

	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.light_color = Color.html("#ffcda6")
	fill.light_energy = 0.24
	fill.light_specular = 0.0
	add_child(fill)
	fill.look_at_from_position(Vector3(-12, 14, -46), Vector3.ZERO, Vector3.UP)

	var rim := DirectionalLight3D.new()
	rim.name = "Rim"
	rim.light_color = Color.html("#9dbde6")
	rim.light_energy = 0.14
	rim.light_specular = 0.0
	add_child(rim)
	rim.look_at_from_position(Vector3(38, 26, -24), Vector3.ZERO, Vector3.UP)

	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color.html("#8fa9d8")
	moon.light_energy = 0.0
	moon.light_specular = 0.15
	moon.shadow_enabled = false
	add_child(moon)

	day_night = DayNightCycleScript.new()
	day_night.name = "DayNightCycle"
	day_night.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(day_night)
	day_night.setup(environment, sky_material, sun, moon, fill, rim)
	day_night.paused = true


func _make_tracer_mesh(width: float, length: float, col: Color, emission_col: Color, energy: float) -> ArrayMesh:
	var half_w := width * 0.5
	var half_l := length * 0.5
	var verts := PackedVector3Array([
		Vector3(-half_w, 0.0, -half_l), Vector3(half_w, 0.0, -half_l), Vector3(half_w, 0.0, half_l),
		Vector3(-half_w, 0.0, -half_l), Vector3(half_w, 0.0, half_l), Vector3(-half_w, 0.0, half_l),
		Vector3(0.0, -half_w, -half_l), Vector3(0.0, half_w, -half_l), Vector3(0.0, half_w, half_l),
		Vector3(0.0, -half_w, -half_l), Vector3(0.0, half_w, half_l), Vector3(0.0, -half_w, half_l),
	])
	var uvs := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
	])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = col
	mat.albedo_texture = GameFx.soft_texture()
	mat.emission_enabled = true
	mat.emission = emission_col
	mat.emission_energy_multiplier = energy
	mesh.surface_set_material(0, mat)
	return mesh


func _build_bullets() -> void:
	_bullet_root = Node3D.new()
	_bullet_root.name = "Bullets"
	add_child(_bullet_root)

	var player_mesh := _make_tracer_mesh(0.28, 4.4, Color(1.0, 0.94, 0.72, 0.96), Color(1.0, 0.72, 0.25), 7.5)

	for i in PLAYER_BULLET_COUNT:
		var mi := MeshInstance3D.new()
		mi.mesh = player_mesh
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bullet_root.add_child(mi)
		_bullets.append({"mesh": mi, "vel": Vector3.ZERO, "life": 0.0})

	var enemy_mesh := _make_tracer_mesh(0.24, 2.9, Color(1.0, 0.56, 0.26, 0.92), Color(1.0, 0.34, 0.12), 5.5)

	for i in ENEMY_BULLET_COUNT:
		var mi := MeshInstance3D.new()
		mi.mesh = enemy_mesh
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bullet_root.add_child(mi)
		_enemy_bullets.append({"mesh": mi, "vel": Vector3.ZERO, "life": 0.0, "target": Vector3.ZERO, "target_type": ""})


func _build_shells() -> void:
	# Tank shells: fat, bright tracers so the 125 mm round reads at distance.
	var shell_mesh := _make_tracer_mesh(0.55, 4.6, Color(1.0, 0.82, 0.4, 1.0), Color(1.0, 0.48, 0.12), 9.0)
	for i in SHELL_COUNT:
		var mi := MeshInstance3D.new()
		mi.mesh = shell_mesh
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bullet_root.add_child(mi)
		_shells.append({"mesh": mi, "vel": Vector3.ZERO, "life": 0.0, "trail": 0.0})


func _build_planes() -> void:
	const START_FRACTIONS := [0.14, 0.18, 0.22, 0.26, 0.30]
	for i in 5:
		var plane := EnemyAircraft.new()
		plane.name = "EnemyAircraft%d" % i
		plane.process_mode = Node.PROCESS_MODE_PAUSABLE
		plane.scale = Vector3.ONE * 1.45
		add_child(plane)
		plane.setup(world, player, float(i) * (TAU / 5.0) + 0.35, START_FRACTIONS[i], fx, helicopter)
		plane.set_tank_ref(tank)
		plane.enemy_fire.connect(_on_enemy_fire)
		plane.shot_down.connect(_on_plane_shot_down.bind(plane))
		plane.visible = false
		plane.set_physics_process(false)
		planes.append(plane)


func _process(delta: float) -> void:
	_sync_carry()
	match state:
		State.INTRO:
			_update_intro_camera(delta)
		State.PLAYING:
			_update_wind_exposure()
			_update_gameplay_ui(delta)
			_update_wall_aim()
		State.GAMEOVER:
			pass


func _unhandled_input(event: InputEvent) -> void:
	match state:
		State.INTRO:
			# Buttons and LAN subpanels handle their own input in MainMenu.
			pass
		State.PLAYING:
			if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and ((event as InputEventKey).keycode == KEY_F3 or (event as InputEventKey).physical_keycode == KEY_F3):
				_cycle_debug_speed()
				return
			if wall_system.plan_state != WallSystemScript.PlanState.IDLE:
				if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
					if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
						wall_system.handle_click(_wall_aim_point())
						_refresh_wall_panel()
					elif (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
						wall_system.cancel_planning()
						_refresh_wall_panel()
					return
				if event.is_action_pressed("ui_cancel"):
					wall_system.cancel_planning()
					_refresh_wall_panel()
					return
				if event is InputEventKey and (event as InputEventKey).pressed and ((event as InputEventKey).physical_keycode == KEY_K or (event as InputEventKey).keycode == KEY_K):
					wall_system.cancel_planning()
					_refresh_wall_panel()
					return
			if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and ((event as InputEventKey).physical_keycode == KEY_K or (event as InputEventKey).keycode == KEY_K):
				_start_wall_plan(0)
				return
			if cold_storage != null and cold_storage.state == ColdStorageSystemScript.State.PLACING:
				if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
					if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
						_try_confirm_cold_storage()
					elif (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
						cold_storage.cancel_placing()
						if hud != null:
							hud.show_toast("ساخت سردخانه لغو شد")
					return
				if event.is_action_pressed("ui_cancel"):
					cold_storage.cancel_placing()
					if hud != null:
						hud.show_toast("ساخت سردخانه لغو شد")
					return
			if npc_dialogue.handle_event(event):
				return
			if _building_mine:
				var pause_pressed := (
					event.is_action_pressed("ui_cancel")
					or event.is_action_pressed("interact")
					or event.is_action_pressed("repair")
					or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT)
				)
				if pause_pressed:
					_pause_mine_hammering()
				return
			if _building_warehouse:
				var warehouse_pause_pressed := (
					event.is_action_pressed("ui_cancel")
					or event.is_action_pressed("interact")
					or event.is_action_pressed("repair")
					or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT)
				)
				if warehouse_pause_pressed:
					_pause_warehouse_hammering()
				return
			if _building_stone_mine:
				var stone_pause_pressed := (
					event.is_action_pressed("ui_cancel")
					or event.is_action_pressed("interact")
					or event.is_action_pressed("repair")
					or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT)
				)
				if stone_pause_pressed:
					_pause_stone_mine_hammering()
				return
			if _stone_cutting:
				if event.is_action_pressed("interact") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("repair"):
					_stop_stone_cutting()
				return
			if _in_mine:
				if event.is_action_pressed("interact"):
					_exit_mine()
					return
				elif event.is_action_pressed("ui_cancel"):
					_set_paused(true)
					return
				elif event.is_action_pressed("mute"):
					Sfx.set_muted(not Sfx.is_muted())
					hud.set_muted(Sfx.is_muted())
				return
			if helicopter != null and helicopter.piloted:
				if event.is_action_pressed("store_deposit"):
					_try_exit_heli()
				elif event.is_action_pressed("mute"):
					Sfx.set_muted(not Sfx.is_muted())
					hud.set_muted(Sfx.is_muted())
				elif event.is_action_pressed("ui_cancel"):
					_set_paused(true)
				return
			if tank != null and tank.piloted:
				if event.is_action_pressed("store_deposit"):
					_try_exit_tank()
				elif event.is_action_pressed("mute"):
					Sfx.set_muted(not Sfx.is_muted())
					hud.set_muted(Sfx.is_muted())
				elif event.is_action_pressed("ui_cancel"):
					_set_paused(true)
				return
			if event.is_action_pressed("ui_cancel"):
				if warehouse_system.state == WarehouseSystem.State.PLACING:
					warehouse_system.cancel_placing()
					_refresh_warehouse_hud()
				elif mine_system.state == IronMineSystem.State.PLACING:
					mine_system.cancel_placing()
					_refresh_mine_hud()
				elif stone_mine_system.state == StoneMineSystemScript.State.PLACING:
					stone_mine_system.cancel_placing()
					_refresh_stone_mine_hud()
				else:
					_set_paused(true)
			elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_B:
				_toggle_mine_build()
			elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and ((event as InputEventKey).physical_keycode == KEY_N or (event as InputEventKey).keycode == KEY_N):
				_toggle_stone_mine_build()
			elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and ((event as InputEventKey).physical_keycode == KEY_V or (event as InputEventKey).keycode == KEY_V):
				_toggle_warehouse_build()
			elif event.is_action_pressed("interact"):
				if base_system.is_near_roof_ladder(player.global_position) and not gun.mounted:
					if player.start_climb(base_system.get_roof_climb_path(player.global_position)):
						hud.show_toast("از نردبان بالا می‌روید...")
				elif base_system.is_near_roof_hatch(player.global_position) and not gun.mounted:
					if player.start_climb(base_system.get_roof_descent_path(player.global_position)):
						hud.show_toast("از نردبان پایین می‌روید...")
				elif base_system.is_near_door(player.global_position) and not gun.mounted:
					_interact_house_door()
				elif warehouse_system.is_near_paused_site(player.global_position) and not gun.mounted and not _chopping and not gun.repairing:
					if warehouse_system.resume_building():
						_start_warehouse_hammering()
				elif mine_system.is_near_mine(player.global_position) and not gun.mounted:
					_enter_mine()
				elif mine_system.is_near_paused_mine(player.global_position) and not gun.mounted and not _chopping and not gun.repairing:
					if mine_system.resume_building():
						_start_mine_hammering()
				elif stone_mine_system.is_near_cutting_station(player.global_position) and not gun.mounted and not player.busy:
					_toggle_stone_cutting()
				elif stone_mine_system.is_near_paused_mine(player.global_position) and not gun.mounted and not _chopping and not gun.repairing:
					if stone_mine_system.resume_building():
						_start_stone_mine_hammering()
				elif _repairing_heli:
					_cancel_heli_repair()
				elif _repairing_tank:
					_cancel_tank_repair()
				else:
					_toggle_mount()
			elif event.is_action_pressed("repair"):
				if warehouse_system.is_near_paused_site(player.global_position) and not gun.mounted and not _chopping and not gun.repairing:
					if warehouse_system.resume_building():
						_start_warehouse_hammering()
				elif mine_system.is_near_paused_mine(player.global_position) and not gun.mounted and not _chopping and not gun.repairing:
					if mine_system.resume_building():
						_start_mine_hammering()
				elif stone_mine_system.is_near_paused_mine(player.global_position) and not gun.mounted and not _chopping and not gun.repairing:
					if stone_mine_system.resume_building():
						_start_stone_mine_hammering()
				else:
					_try_chop_or_repair()
			elif event.is_action_pressed("mute"):
				Sfx.set_muted(not Sfx.is_muted())
				hud.set_muted(Sfx.is_muted())
			elif event.is_action_pressed("store_deposit"):
				var blocked := gun.mounted or _chopping or gun.repairing or _building_mine or _building_stone_mine or _building_warehouse or _in_mine or _stone_cutting
				if helicopter != null and not blocked and not player.busy and not player.climbing and helicopter.is_near(player.global_position):
					_toggle_heli_mount()
				elif tank != null and not blocked and not player.busy and not player.climbing and tank.is_near(player.global_position):
					_toggle_tank_mount()
				elif not npc_dialogue.try_open(player.global_position, blocked):
					_warehouse_deposit()
			elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
				var mb := event as InputEventMouseButton
				if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				elif warehouse_system.state == WarehouseSystem.State.PLACING:
					if mb.button_index == MOUSE_BUTTON_LEFT:
						if warehouse_system.confirm_placement():
							_start_warehouse_hammering()
							_refresh_warehouse_hud()
					elif mb.button_index == MOUSE_BUTTON_RIGHT:
						warehouse_system.cancel_placing()
						_refresh_warehouse_hud()
				elif mine_system.state == IronMineSystem.State.PLACING:
					if mb.button_index == MOUSE_BUTTON_LEFT:
						if mine_system.confirm_placement(get_total_wood()):
							_spend_wood(IronMineSystem.MINE_WOOD_COST)
							_start_mine_hammering()
							_refresh_mine_hud()
					elif mb.button_index == MOUSE_BUTTON_RIGHT:
						mine_system.cancel_placing()
						_refresh_mine_hud()
				elif stone_mine_system.state == StoneMineSystemScript.State.PLACING:
					if mb.button_index == MOUSE_BUTTON_LEFT:
						if not stone_mine_system.placement_valid:
							hud.show_toast(stone_mine_system.placement_reason)
						elif stone_mine_system.confirm_placement(get_total_wood(), _iron + get_stored_stock(1), _money):
							_spend_stone_mine_cost()
							_start_stone_mine_hammering()
							_refresh_stone_mine_hud()
						else:
							hud.show_toast("برای معدن سنگ ۱۰۰ چوب + ۱۰ آهن + ۵۰۰٬۰۰۰ تومان لازم است")
					elif mb.button_index == MOUSE_BUTTON_RIGHT:
						stone_mine_system.cancel_placing()
						_refresh_stone_mine_hud()
		State.PAUSED:
			if event.is_action_pressed("ui_cancel"):
				if hud.is_mine_panel_open():
					hud.close_mine_panel()
				else:
					_set_paused(false)
			elif event.is_action_pressed("mute"):
				Sfx.set_muted(not Sfx.is_muted())
				hud.set_muted(Sfx.is_muted())
		State.GAMEOVER:
			if _is_confirm(event):
				get_tree().paused = false
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				get_tree().reload_current_scene()


func _is_confirm(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_accept"):
		return true
	return event is InputEventMouseButton and (event as InputEventMouseButton).pressed


func _physics_process(delta: float) -> void:
	if state != State.PLAYING:
		return
	if gun.mounted and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed("fire"):
		gun.try_fire()
	if _is_piloting_heli():
		player.global_position = helicopter.get_pilot_position()
	if _is_tanking():
		player.global_position = tank.get_pilot_position()
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and (Input.is_action_pressed("fire") or Input.is_action_just_pressed("jump")):
			tank.try_fire()
	if _chopping:
		_update_chopping(delta)
	if gun.repairing and _repair_standing:
		_update_repair_animation(delta)
	if _repairing_heli:
		_update_heli_repair_animation(delta)
	if _repairing_tank:
		_update_tank_repair_animation(delta)
	if _building_mine:
		_update_mine_hammering(delta)
	if _building_stone_mine:
		_update_stone_mine_hammering(delta)
	if _building_warehouse:
		_update_warehouse_hammering(delta)
	if mine_system.state == IronMineSystem.State.PLACING and not gun.mounted:
		mine_system.update_preview(player.global_position, player.get_forward_direction())
	if stone_mine_system.state == StoneMineSystemScript.State.PLACING and not gun.mounted:
		stone_mine_system.update_preview(player.global_position, player.get_forward_direction())
	if warehouse_system.state == WarehouseSystem.State.PLACING and not gun.mounted:
		warehouse_system.update_preview(player.global_position, player.get_forward_direction())
	if cold_storage != null and cold_storage.state == ColdStorageSystemScript.State.PLACING and not gun.mounted:
		cold_storage.update_preview(player.global_position, player.get_forward_direction())
	_update_bullets(delta)
	_update_enemy_bullets(delta)
	_update_shells(delta)


func _sync_carry() -> void:
	if player != null:
		player.set_carry_load(_wood, _iron, _stone, BACKPACK_WOOD_MAX, BACKPACK_IRON_MAX, BACKPACK_STONE_MAX)
	_refresh_resource_totals()


func _refresh_resource_totals() -> void:
	if hud == null:
		return
	var meat := 0
	if cold_storage != null:
		meat = int(cold_storage.get_meat())
	hud.set_resource_totals(get_stored_stock(0) + _wood, get_stored_stock(1) + _iron, get_stored_stock(2) + _stone, meat)
	if cold_storage != null:
		hud.set_cold_storage_status(cold_storage.get_status_text())


func get_money() -> int:
	return _money


func get_sell_price(type_idx: int) -> int:
	return SELL_PRICES[clampi(type_idx, 0, 2)]


func get_buy_price(type_idx: int) -> int:
	return BUY_PRICES[clampi(type_idx, 0, 2)]


func get_stored_stock(type_idx: int) -> int:
	var total := 0
	for i in warehouse_system.get_count():
		total += warehouse_system.get_type_total(i, type_idx)
	return total


func get_total_wood() -> int:
	return _wood + get_stored_stock(0)


func get_total_iron() -> int:
	return _iron + get_stored_stock(1)


func get_total_stone() -> int:
	return _stone + get_stored_stock(2)


func is_base_built() -> bool:
	return base_system != null and base_system.built


func can_build_base() -> bool:
	return not is_base_built() and get_total_wood() >= BaseSystem.WOOD_COST and _money >= BaseSystem.MONEY_COST


func _spend_wood(amount: int) -> int:
	var left := maxi(0, amount)
	var from_storage := 0
	for i in warehouse_system.get_count():
		if left <= 0:
			break
		var got := warehouse_system.withdraw_resource(i, 0, left)
		left -= got
		from_storage += got
	if left > 0:
		var from_bag := mini(_wood, left)
		_wood -= from_bag
		left -= from_bag
	hud.set_resources(_wood, _iron, _stone)
	return from_storage


func build_base() -> Dictionary:
	if is_base_built():
		return {"built": false, "reason": "already"}
	if get_total_wood() < BaseSystem.WOOD_COST:
		return {"built": false, "reason": "wood"}
	if _money < BaseSystem.MONEY_COST:
		return {"built": false, "reason": "money"}
	_spend_wood(BaseSystem.WOOD_COST)
	_money -= BaseSystem.MONEY_COST
	var built_ok := base_system.build()
	hud.set_money(_money)
	hud.set_resources(_wood, _iron, _stone)
	hud.refresh_laptop()
	if built_ok:
		hud.show_toast("بیس دوطبقه ساخته شد")
		_refresh_debug_ui()
	return {"built": built_ok, "reason": "" if built_ok else "error", "site": base_system.get_site_position()}


func get_backpack_space(type_idx: int) -> int:
	match type_idx:
		0:
			return maxi(0, BACKPACK_WOOD_MAX - _wood)
		1:
			return maxi(0, BACKPACK_IRON_MAX - _iron)
		2:
			return maxi(0, BACKPACK_STONE_MAX - _stone)
	return 0


func sell_stored_resource(type_idx: int, amount: int) -> Dictionary:
	var price := get_sell_price(type_idx)
	var available := get_stored_stock(type_idx)
	var qty := mini(maxi(amount, 0), available)
	if qty <= 0:
		return {"sold": 0, "total": 0, "price": price, "stock": available}
	var remaining := qty
	for i in warehouse_system.get_count():
		if remaining <= 0:
			break
		remaining -= warehouse_system.withdraw_resource(i, type_idx, remaining)
	var sold := qty - remaining
	var total := sold * price
	_money += total
	hud.set_money(_money)
	hud.refresh_laptop()
	if sold > 0 and net_sync != null and net_sync.is_client():
		net_sync.request_shop("sell", type_idx, sold)
	return {"sold": sold, "total": total, "price": price, "stock": get_stored_stock(type_idx)}


func buy_resource(type_idx: int, amount: int) -> Dictionary:
	var price := get_buy_price(type_idx)
	var space := get_backpack_space(type_idx)
	var affordable := _money / price
	var qty := mini(mini(maxi(amount, 0), space), affordable)
	if qty <= 0:
		var reason := "money"
		if space <= 0:
			reason = "full"
		return {"bought": 0, "total": 0, "price": price, "reason": reason, "space": space}
	var total := qty * price
	_money -= total
	if type_idx == 0:
		_wood = mini(BACKPACK_WOOD_MAX, _wood + qty)
	elif type_idx == 1:
		_iron = mini(BACKPACK_IRON_MAX, _iron + qty)
	else:
		_stone = mini(BACKPACK_STONE_MAX, _stone + qty)
	hud.set_money(_money)
	hud.set_resources(_wood, _iron, _stone)
	_sync_carry()
	hud.refresh_laptop()
	if qty > 0 and net_sync != null and net_sync.is_client():
		net_sync.request_shop("buy", type_idx, qty)
	return {"bought": qty, "total": total, "price": price, "reason": "", "space": get_backpack_space(type_idx)}


func _save_game() -> void:
	var reason: String = SaveServiceScript.can_save(self)
	if reason != "":
		hud.set_save_status(reason, true)
		return
	var payload: Dictionary = SaveServiceScript.collect(self)
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		hud.set_save_status("خطا در نوشتن فایل ذخیره", true)
		return
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	var clock := Time.get_time_string_from_system()
	hud.set_save_status("بازی ذخیره شد — " + clock)


func _load_game() -> void:
	if not FileAccess.file_exists(save_path):
		hud.set_save_status("فایلی برای بارگذاری وجود ندارد", true)
		return
	var text := FileAccess.get_file_as_string(save_path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		hud.set_save_status("فایل ذخیره معتبر نیست", true)
		return
	var data: Dictionary = parsed
	if int(data.get("version", 0)) != SaveServiceScript.VERSION:
		hud.set_save_status("نسخه‌ی فایل ذخیره پشتیبانی نمی‌شود", true)
		return
	SaveServiceScript.prepare(self)
	SaveServiceScript.apply(self, data)
	_set_paused(false)
	hud.show_toast("بازی بارگذاری شد")
	hud.set_save_status("بازی بارگذاری شد")
	_refresh_debug_ui()


func _start_game() -> void:
	state = State.PLAYING
	get_tree().paused = false
	day_night.paused = false
	if hud != null:
		hud.visible = true
	if main_menu != null:
		main_menu.close_menu()
	if _menu_castle != null:
		_menu_castle.visible = false
	_intro_camera.current = false
	player.set_active(true)
	player.set_camera_current(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.hide_overlay()
	Sfx.start_ambience()
	for plane in planes:
		plane.visible = true
		plane.set_physics_process(true)


func _start_game_from_menu() -> void:
	if state != State.INTRO and state != State.GAMEOVER:
		return
	_start_game()


func _continue_from_menu() -> void:
	if state != State.INTRO:
		return
	if not FileAccess.file_exists(save_path):
		if hud != null:
			hud.show_toast("ذخیره‌ای برای ادامه پیدا نشد")
		return
	_start_game()
	_load_game()


func start_lan_host(port: int = 7777, site_id: int = 1) -> bool:
	if net_session == null or net_session.is_active():
		return false
	var chosen := clampi(site_id, 1, 5)
	if not net_session.host_game(port, chosen):
		return false
	if state == State.INTRO:
		_start_game()
	return true


func start_lan_join(address: String, port: int = 7777, site_id: int = 1) -> bool:
	if net_session == null or net_session.is_active():
		return false
	var chosen := clampi(site_id, 1, 5)
	if not net_session.join_game(address, port, chosen):
		return false
	if state == State.INTRO:
		_start_game()
	return true


func _set_paused(value: bool) -> void:
	if day_night != null:
		day_night.paused = value
	if value:
		_stop_stone_cutting()
		npc_dialogue.close()
		state = State.PAUSED
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.show_pause()
		_refresh_debug_ui()
		_refresh_wall_panel()
	else:
		state = State.PLAYING
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		hud.hide_overlay()


func _toggle_mount() -> void:
	if state != State.PLAYING or _building_mine or _in_mine or _building_warehouse:
		return
	if helicopter != null and helicopter.piloted:
		return
	if warehouse_system.state == WarehouseSystem.State.PLACING:
		warehouse_system.cancel_placing()
		_refresh_warehouse_hud()
	if gun.mounted:
		gun.set_mounted(false)
		gun.set_camera_active(false)
		player.set_mounted(false)
		player.global_position = _player_mount_transform.origin
		player.velocity = Vector3.ZERO
		player.set_active(true)
		player.set_camera_current(true)
		hud.set_crosshair(false)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		Sfx.play_click()
		return

	if not gun.is_near(player.global_position, MOUNT_RANGE) or gun.destroyed_flag:
		return
	_player_mount_transform = player.global_transform
	player.set_mounted(true)
	player.set_active(false)
	player.set_camera_current(false)
	gun.set_mounted(true)
	gun.set_camera_active(true)
	hud.set_crosshair(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Sfx.play_gun_mount(gun.global_position)


func _net_host() -> void:
	if net_session == null:
		return
	if net_session.is_active():
		hud.show_toast("شبکه فعال است — منتظر بازیکن دوم بمانید")
		return
	if net_session.host_game():
		if state == State.INTRO:
			_start_game()
		hud.show_toast("میزبان شبکه شدید (درگاه ۷۷۷۷) — بازیکن دوم می‌تواند وارد شود")
		hud.set_debug_status("شبکه: میزبان — منتظر بازیکن دوم")


func _net_join(address: String, port: int) -> void:
	if net_session == null:
		return
	if net_session.is_active():
		hud.show_toast("شبکه فعال است")
		return
	if net_session.join_game(address, port):
		if state == State.INTRO:
			_start_game()
		hud.show_toast("در حال اتصال به %s:%d…" % [address, port])
		hud.set_debug_status("شبکه: در حال اتصال به %s" % address)


func _is_piloting_heli() -> bool:
	return helicopter != null and helicopter.piloted


func _toggle_heli_mount() -> bool:
	if state != State.PLAYING or helicopter == null or helicopter.piloted:
		return false
	if gun.mounted or player.busy or player.climbing or _chopping or gun.repairing or _building_mine or _building_stone_mine or _building_warehouse or _in_mine or _stone_cutting:
		return false
	if warehouse_system.state == WarehouseSystem.State.PLACING or mine_system.state == IronMineSystem.State.PLACING or stone_mine_system.state == StoneMineSystemScript.State.PLACING or (cold_storage != null and cold_storage.state == ColdStorageSystemScript.State.PLACING):
		return false
	if wall_system != null and wall_system.plan_state != WallSystemScript.PlanState.IDLE:
		return false
	if npc_dialogue != null and npc_dialogue.is_open():
		return false
	if not helicopter.is_near(player.global_position):
		return false
	if helicopter.health <= 0.0:
		hud.show_toast("هلیکوپتر خراب است — با R تعمیر کنید")
		Sfx.play_click()
		return false
	_player_mount_transform = player.global_transform
	player.set_mounted(true)
	player.set_active(false)
	player.set_camera_current(false)
	helicopter.set_piloted(true)
	if net_sync != null:
		net_sync.notify_heli_pilot_changed()
	hud.set_crosshair(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.set_heli_flight(true, helicopter.health, 0.0, 0.0)
	hud.show_toast("هلیکوپتر روشن شد — Space بلند شدن • V هاور • X دوربین • L نور • F پیاده شدن پس از فرود")
	Sfx.play_click()
	return true


func _try_exit_heli(_force: bool = false) -> bool:
	if not _is_piloting_heli():
		return false
	return _exit_heli(_force)


func _exit_heli(_force: bool = false) -> bool:
	if not _is_piloting_heli():
		return false
	var bail: bool = not helicopter.landed
	if bail:
		helicopter.bail_out()
	else:
		helicopter.set_piloted(false)
	if net_sync != null:
		net_sync.notify_heli_pilot_changed()
	player.reset_chute()
	if bail:
		player.global_position = helicopter.get_bail_position()
		player.velocity = helicopter.get_velocity()
	else:
		player.global_position = helicopter.get_exit_position()
		player.velocity = Vector3.ZERO
	player.set_mounted(false)
	player.set_active(true)
	player.set_camera_current(true)
	hud.set_crosshair(false)
	hud.set_heli_flight(false, 0.0, 0.0, 0.0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if bail:
		hud.show_toast("پریدید بیرون! در سقوط Space را بزنید تا چتر نجات باز شود")
	Sfx.play_click()
	return true


func _is_tanking() -> bool:
	return tank != null and tank.piloted


func _toggle_tank_mount() -> bool:
	if state != State.PLAYING or tank == null or tank.piloted:
		return false
	if gun.mounted or player.busy or player.climbing or _chopping or gun.repairing or _building_mine or _building_stone_mine or _building_warehouse or _in_mine or _stone_cutting or _repairing_heli or _repairing_tank:
		return false
	if warehouse_system.state == WarehouseSystem.State.PLACING or mine_system.state == IronMineSystem.State.PLACING or stone_mine_system.state == StoneMineSystemScript.State.PLACING or (cold_storage != null and cold_storage.state == ColdStorageSystemScript.State.PLACING):
		return false
	if wall_system != null and wall_system.plan_state != WallSystemScript.PlanState.IDLE:
		return false
	if npc_dialogue != null and npc_dialogue.is_open():
		return false
	if not tank.is_near(player.global_position):
		return false
	if tank.health <= 0.0:
		hud.show_toast("تانک از کار افتاده — کنارش با R تعمیرش کنید")
		Sfx.play_click()
		return false
	_player_mount_transform = player.global_transform
	player.set_mounted(true)
	player.set_active(false)
	player.set_camera_current(false)
	tank.set_piloted(true)
	if net_sync != null:
		net_sync.notify_tank_pilot_changed()
	hud.set_crosshair(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.show_toast("تانک کرار آماده است — WASD حرکت • ماوس نشانه‌گیری • کلیک/Space شلیک • F پیاده شدن")
	Sfx.play_click()
	return true


func _try_exit_tank(_force: bool = false) -> bool:
	if not _is_tanking():
		return false
	return _exit_tank(_force)


func _exit_tank(_force: bool = false) -> bool:
	if not _is_tanking():
		return false
	if not _force and not tank.can_exit():
		hud.show_toast("تانک در حال حرکت است — ابتدا بایستید")
		Sfx.play_click()
		return false
	tank.set_piloted(false)
	if net_sync != null:
		net_sync.notify_tank_pilot_changed()
	player.global_position = tank.get_exit_position()
	player.velocity = Vector3.ZERO
	player.set_mounted(false)
	player.set_active(true)
	player.set_camera_current(true)
	hud.set_crosshair(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.set_tank_health(false, tank.health, tank.MAX_HEALTH)
	Sfx.play_click()
	return true


func _update_wind_exposure() -> void:
	if world == null or player == null:
		return
	var listener_pos: Vector3 = player.global_position
	var speed_len := Vector2(player.velocity.x, player.velocity.z).length()
	if _is_piloting_heli():
		listener_pos = helicopter.global_position
		speed_len = helicopter.get_horizontal_speed()
	elif _is_tanking():
		listener_pos = tank.global_position
		speed_len = absf(tank.get_speed())
	var above_ground: float = listener_pos.y - world.height_at(listener_pos.x, listener_pos.z)
	var shelter := 1.0
	for mesa in world.mesa_colliders:
		if Vector2(listener_pos.x - float(mesa["x"]), listener_pos.z - float(mesa["z"])).length() < float(mesa["r"]) + 16.0:
			shelter = 0.55
			break
	Sfx.set_wind_exposure(Sfx.wind_exposure_for(above_ground, speed_len, shelter))


func _on_heli_health_changed(value: float) -> void:
	var band := 2 if value > 68.0 else (1 if value > 32.0 else 0)
	if band < _heli_health_band and _is_piloting_heli():
		if band == 1:
			hud.show_toast("هلیکوپتر آسیب دیده — از موتور دود بلند می‌شود")
		elif band == 0 and value > 0.0:
			hud.show_toast("هلیکوپتر آتش گرفته است!")
	_heli_health_band = band


func _on_heli_destroyed() -> void:
	hud.show_toast("هلیکوپتر دارد سقوط می‌کند!")
	hud.set_persistent_warning("⚠ هلیکوپتر در حال سقوط است — برای فرود اضطراری کاری نکنید")


func _on_heli_crash_landed() -> void:
	if helicopter == null:
		return
	var crash_pos: Vector3 = helicopter.global_position
	crash_pos.y = world.height_at(crash_pos.x, crash_pos.z) + 1.0
	fx.spawn_explosion(crash_pos, 0.8)
	fx.spawn_dust(crash_pos, 1.6)
	Sfx.play_explosion(crash_pos, 0.8)
	hud.show_toast("هلیکوپتر سقوط کرد! نزدیک آن بروید و R بزنید تا تعمیر شود")
	hud.set_persistent_warning("هلیکوپتر سقوط کرده است — برای تعمیر R بزنید")


func _on_heli_touchdown(impact_speed: float) -> void:
	if helicopter == null or not helicopter.piloted:
		return
	if impact_speed > 4.5:
		helicopter.add_camera_trauma(clampf(impact_speed / 18.0, 0.2, 0.85))
		hud.show_toast("فرود سخت! سرعت برخورد " + hud._fa(str(roundi(impact_speed))) + " متر بر ثانیه")
		if impact_speed > 8.0:
			helicopter.apply_damage(clampf((impact_speed - 8.0) * 3.5, 0.0, 28.0))
	elif impact_speed > 1.6:
		helicopter.add_camera_trauma(0.18)


func _on_heli_repair_progressed(progress: float) -> void:
	if not _repairing_heli or hud == null:
		return
	hud.set_action_progress(true, "در حال تعمیر هلیکوپتر…", progress, Color.html("#ff9d3d"))
	hud.set_persistent_warning("در حال تعمیر هلیکوپتر… " + hud._fa(str(roundi(progress * 100.0))) + "٪")


func _on_heli_repair_finished(success: bool) -> void:
	if not _repairing_heli:
		return
	_repairing_heli = false
	_heli_health_band = 2
	player.get_rig().set_tool("")
	player.set_busy(false)
	player.global_position = _heli_repair_exit_pos
	player.velocity = Vector3.ZERO
	hud.set_action_progress(false)
	hud.set_persistent_warning("")
	if success:
		Sfx.play_repair_complete()
		hud.show_toast("هلیکوپتر تعمیر شد و آماده‌ی پرواز است")


func _start_heli_repair() -> bool:
	if helicopter == null or helicopter.piloted or helicopter.health >= 99.5 or not helicopter.landed:
		return false
	_heli_repair_exit_pos = player.global_position
	if not helicopter.start_repair():
		return false
	_repairing_heli = true
	_heli_repair_anim_elapsed = 0.0
	_heli_repair_strike_idx = -1
	player.set_busy(true)
	player.face_toward(helicopter.global_position)
	player.get_rig().set_tool("hammer")
	player.get_rig().play_scrubbed("Repair", 0.05)
	hud.set_action_progress(true, "در حال تعمیر هلیکوپتر…", 0.0, Color.html("#ff9d3d"))
	Sfx.play_clank(helicopter.global_position)
	return true


func _cancel_heli_repair() -> void:
	if not _repairing_heli:
		return
	_repairing_heli = false
	helicopter.cancel_repair()
	player.get_rig().set_tool("")
	player.set_busy(false)
	player.global_position = _heli_repair_exit_pos
	player.velocity = Vector3.ZERO
	hud.set_action_progress(false)
	hud.set_persistent_warning("")


func _update_heli_repair_animation(delta: float) -> void:
	if not _repairing_heli or player == null:
		return
	const CYCLE: float = 1.333
	_heli_repair_anim_elapsed += delta
	var cycle_idx := int(floor(_heli_repair_anim_elapsed / CYCLE))
	var phase := fmod(_heli_repair_anim_elapsed, CYCLE) / CYCLE
	player.get_rig().play_scrubbed("Repair", phase)
	var strike_id := -1
	if phase >= 0.675:
		strike_id = cycle_idx * 2 + 1
	elif phase >= 0.275:
		strike_id = cycle_idx * 2
	if strike_id >= 0 and strike_id != _heli_repair_strike_idx and helicopter != null:
		_heli_repair_strike_idx = strike_id
		Sfx.play_clank(helicopter.global_position + Vector3(0.0, 1.5, 0.0))
		player.add_shake(0.02)


func _on_tank_health_changed(value: float) -> void:
	var ratio := value / maxf(tank.MAX_HEALTH, 1.0)
	var band := 2 if ratio > 0.55 else (1 if ratio > 0.25 else 0)
	if band < _tank_health_band and value > 0.0:
		if band == 1:
			hud.show_toast("تانک آسیب دیده — از موتور دود بلند می‌شود")
		elif band == 0:
			hud.show_toast("تانک به‌شدت آسیب دیده است — مراقب باشید!")
	_tank_health_band = band


func _on_tank_destroyed() -> void:
	hud.show_toast("تانک از کار افتاد! با F پیاده شوید و کنارش R بزنید تا تعمیر شود")
	hud.set_persistent_warning("تانک از کار افتاده است — کنارش R برای تعمیر")
	Sfx.play_tank_explosion(tank.global_position + Vector3(0.0, 1.2, 0.0), 0.7)


func _on_tank_shot_fired(origin: Vector3, direction: Vector3) -> void:
	var entry := _find_free(_shells)
	if entry.is_empty():
		return
	var mesh: MeshInstance3D = entry["mesh"]
	mesh.visible = true
	mesh.global_position = origin
	mesh.look_at(origin + direction, Vector3.UP)
	var shell_speed := SHELL_SPEED
	var shell_life := 6.0
	if tank != null:
		shell_speed = float(tank.SHELL_SPEED)
		shell_life = float(tank.SHELL_LIFETIME)
	entry["vel"] = direction * shell_speed
	entry["life"] = shell_life
	entry["trail"] = 0.0
	_shots += 1


func _update_shells(delta: float) -> void:
	if _shells.is_empty():
		return
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	var shell_gravity := float(tank.SHELL_GRAVITY) if tank != null else SHELL_GRAVITY
	for entry in _shells:
		if float(entry["life"]) <= 0.0:
			continue
		entry["life"] = float(entry["life"]) - delta
		var mesh: MeshInstance3D = entry["mesh"]
		var vel: Vector3 = entry["vel"]
		vel.y -= shell_gravity * delta
		entry["vel"] = vel
		var prev := mesh.global_position
		var next := prev + vel * delta
		var hit_info := _plane_hit_on_segment(prev, next)
		if not hit_info.is_empty():
			var plane: EnemyAircraft = hit_info["plane"]
			var hit_point: Vector3 = hit_info["point"]
			plane.apply_hit(hit_point, SHELL_DAMAGE_SCALE)
			_shell_impact(hit_point)
			_deactivate(entry)
			continue
		query.from = prev
		query.to = next
		query.collision_mask = 1
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			_shell_impact(hit["position"])
			_deactivate(entry)
			continue
		mesh.global_position = next
		# Thin propellant smoke trail behind the flying shell.
		entry["trail"] = float(entry.get("trail", 0.0)) - delta
		if float(entry["trail"]) <= 0.0 and vel.length_squared() > 1.0:
			entry["trail"] = 0.045
			fx.spawn_trail_puff(
				next - vel.normalized() * 1.2, -vel * 0.012,
				0.5, Color(0.72, 0.69, 0.64), 0.55, 0.22
			)
		if float(entry["life"]) <= 0.0:
			_deactivate(entry)


func _shell_impact(point: Vector3) -> void:
	_impact_events += 1
	fx.spawn_explosion(point, 1.85)
	fx.spawn_explosion(point + Vector3(0.0, 1.0, 0.0), 0.9)
	fx.spawn_flash(point + Vector3(0.0, 0.8, 0.0), 3.0, Color.html("#ffd28a"))
	for i in 4:
		var ang := TAU * float(i) / 4.0 + 0.4
		fx.spawn_dust(point + Vector3(cos(ang) * 2.2, 0.35, sin(ang) * 2.2), 2.4)
	fx.spawn_dust(point, 2.8)
	for i in 5:
		fx.spawn_trail_puff(
			point + Vector3(randf_range(-1.4, 1.4), randf_range(0.6, 1.8), randf_range(-1.4, 1.4)),
			Vector3(randf_range(-0.7, 0.7), randf_range(1.8, 3.4), randf_range(-0.7, 0.7)),
			randf_range(2.2, 3.2), Color(0.32, 0.3, 0.28), randf_range(2.2, 3.0), 0.5
		)
	_spawn_impact_smoke(point)
	Sfx.play_tank_explosion(point, 1.35)


## One-shot lingering smoke column at a shell impact point; removes itself
## after the cloud has fully faded.
func _spawn_impact_smoke(point: Vector3) -> void:
	if _bullet_root == null:
		return
	var smoke_mat := ParticleProcessMaterial.new()
	smoke_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	smoke_mat.emission_sphere_radius = 2.0
	smoke_mat.direction = Vector3.UP
	smoke_mat.spread = 55.0
	smoke_mat.initial_velocity_min = 1.8
	smoke_mat.initial_velocity_max = 6.0
	smoke_mat.gravity = Vector3(0.35, 1.5, 0.2)
	smoke_mat.damping_min = 0.7
	smoke_mat.damping_max = 1.6
	smoke_mat.scale_min = 2.2
	smoke_mat.scale_max = 4.4
	smoke_mat.angle_min = -180.0
	smoke_mat.angle_max = 180.0
	smoke_mat.angular_velocity_min = -24.0
	smoke_mat.angular_velocity_max = 24.0
	smoke_mat.lifetime_randomness = 0.35
	var colors := Gradient.new()
	colors.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	colors.colors = PackedColorArray([
		Color(0.14, 0.13, 0.12, 0.82), Color(0.28, 0.26, 0.23, 0.52), Color(0.45, 0.43, 0.4, 0.0)
	])
	var ramp := GradientTexture1D.new()
	ramp.gradient = colors
	ramp.width = 64
	smoke_mat.color_ramp = ramp
	var quad := QuadMesh.new()
	quad.size = Vector2(2.2, 2.2)
	var draw_mat := StandardMaterial3D.new()
	draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	draw_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	draw_mat.albedo_texture = GameFx.smoke_texture()
	draw_mat.vertex_color_use_as_albedo = true
	draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = draw_mat
	var smoke := GPUParticles3D.new()
	smoke.name = "ImpactSmoke"
	smoke.amount = 38
	smoke.lifetime = 3.4
	smoke.one_shot = true
	smoke.explosiveness = 0.86
	smoke.randomness = 0.45
	smoke.process_material = smoke_mat
	smoke.draw_pass_1 = quad
	smoke.visibility_aabb = AABB(Vector3(-14.0, -4.0, -14.0), Vector3(28.0, 22.0, 28.0))
	_bullet_root.add_child(smoke)
	smoke.global_position = point + Vector3(0.0, 0.5, 0.0)
	smoke.emitting = true
	var timer := get_tree().create_timer(4.2)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(smoke):
			smoke.queue_free()
	)


func _on_tank_repair_progressed(progress: float) -> void:
	if not _repairing_tank or hud == null:
		return
	hud.set_action_progress(true, "در حال تعمیر تانک…", progress, Color.html("#ff9d3d"))
	hud.set_persistent_warning("در حال تعمیر تانک… " + hud._fa(str(roundi(progress * 100.0))) + "٪")


func _on_tank_repair_finished(success: bool) -> void:
	if not _repairing_tank or hud == null:
		return
	_repairing_tank = false
	_tank_health_band = 2
	player.get_rig().set_tool("")
	player.set_busy(false)
	player.global_position = _tank_repair_exit_pos
	player.velocity = Vector3.ZERO
	hud.set_action_progress(false)
	hud.set_persistent_warning("")
	if success:
		Sfx.play_repair_complete()
		hud.show_toast("تانک تعمیر شد و آماده‌ی حرکت است")


func _start_tank_repair() -> bool:
	if tank == null or tank.piloted or tank.health >= tank.MAX_HEALTH - 0.5:
		return false
	_tank_repair_exit_pos = player.global_position
	if not tank.start_repair():
		return false
	_repairing_tank = true
	_tank_repair_anim_elapsed = 0.0
	_tank_repair_strike_idx = -1
	player.set_busy(true)
	player.face_toward(tank.global_position)
	player.get_rig().set_tool("hammer")
	player.get_rig().play_scrubbed("Repair", 0.05)
	hud.set_action_progress(true, "در حال تعمیر تانک…", 0.0, Color.html("#ff9d3d"))
	Sfx.play_clank(tank.global_position + Vector3(0.0, 1.0, 0.0))
	return true


func _cancel_tank_repair() -> void:
	if not _repairing_tank:
		return
	_repairing_tank = false
	tank.cancel_repair()
	player.get_rig().set_tool("")
	player.set_busy(false)
	player.global_position = _tank_repair_exit_pos
	player.velocity = Vector3.ZERO
	hud.set_action_progress(false)
	hud.set_persistent_warning("")


func _update_tank_repair_animation(delta: float) -> void:
	if not _repairing_tank or player == null or tank == null:
		return
	const CYCLE: float = 1.333
	_tank_repair_anim_elapsed += delta
	var cycle_idx := int(floor(_tank_repair_anim_elapsed / CYCLE))
	var phase := fmod(_tank_repair_anim_elapsed, CYCLE) / CYCLE
	player.get_rig().play_scrubbed("Repair", phase)
	var strike_id := -1
	if phase >= 0.675:
		strike_id = cycle_idx * 2 + 1
	elif phase >= 0.275:
		strike_id = cycle_idx * 2
	if strike_id >= 0 and strike_id != _tank_repair_strike_idx:
		_tank_repair_strike_idx = strike_id
		Sfx.play_clank(tank.global_position + Vector3(0.0, 1.2, 0.0))
		player.add_shake(0.02)


func _try_chop_or_repair() -> void:
	if state != State.PLAYING or _chopping or gun.repairing or _repairing_heli or _repairing_tank or _building_mine or _in_mine or _building_warehouse:
		return
	if warehouse_system.state == WarehouseSystem.State.PLACING:
		warehouse_system.cancel_placing()
		_refresh_warehouse_hud()
	if not gun.mounted:
		var tree := world.find_nearest_standing_tree(player.global_position, 4.4)
		if not tree.is_empty():
			if _wood >= BACKPACK_WOOD_MAX:
				hud.show_toast("کوله پشتی پر است — باید بار فعلی را خالی کنی")
				Sfx.play_click()
				return
			_start_chop(tree)
			return
	if helicopter != null and not helicopter.piloted and not _repairing_heli and helicopter.is_near(player.global_position, 12.0) and helicopter.health < 99.5 and helicopter.landed:
		_start_heli_repair()
		return
	if tank != null and not tank.piloted and not _repairing_tank and tank.is_near(player.global_position, 14.0) and tank.health < tank.MAX_HEALTH - 0.5:
		_start_tank_repair()
		return
	if not gun.mounted and not gun.is_near(player.global_position, MOUNT_RANGE):
		return
	if gun.health >= 99.5:
		return
	if mine_system.state == IronMineSystem.State.PLACING:
		mine_system.cancel_placing()
		_refresh_mine_hud()
	if gun.mounted:
		_toggle_mount()

	var ppos := player.global_position
	var r_cur := Vector2(ppos.x, ppos.z).length()
	if r_cur >= DesertSoldier.MIN_RADIUS:
		_repair_exit_pos = ppos
	else:
		var exit_ang := atan2(ppos.x, ppos.z)
		var ex := sin(exit_ang) * 10.4
		var ez := cos(exit_ang) * 10.4
		_repair_exit_pos = Vector3(ex, world.height_at(ex, ez) + 0.1, ez)

	var approach_ang := atan2(ppos.x, ppos.z)
	if absf(sin(approach_ang)) < 0.45:
		if ppos.z < 0.0:
			approach_ang = PI * 0.68 if ppos.x >= 0.0 else -PI * 0.68
		else:
			approach_ang = PI * 0.36 if ppos.x >= 0.0 else -PI * 0.36
	var gx := sin(approach_ang) * 1.28
	var gz := cos(approach_ang) * 1.28
	player.global_position = Vector3(gx, world.height_at(gx, gz) + 0.05, gz)
	player.set_busy(true)
	player.face_toward(Vector3.ZERO)
	player.get_rig().set_tool("hammer")
	player.get_rig().play_scrubbed("Repair", 0.05)
	_repair_standing = true
	_repair_anim_elapsed = 0.0
	_repair_strike_idx = -1
	gun.begin_repair(true)


func _start_chop(tree: Dictionary) -> void:
	if mine_system.state == IronMineSystem.State.PLACING:
		mine_system.cancel_placing()
		_refresh_mine_hud()
	_chopping = true
	_chop_tree = tree
	_chop_elapsed = 0.0
	_chop_swing_idx = -1
	var tp: Vector3 = tree["pos"]
	var away := Vector2(player.global_position.x - tp.x, player.global_position.z - tp.z)
	if away.length_squared() < 0.01:
		away = Vector2(0.0, -1.0)
	away = away.normalized()
	var sx := tp.x + away.x * 1.18
	var sz := tp.z + away.y * 1.18
	player.global_position = Vector3(sx, world.height_at(sx, sz) + 0.05, sz)
	player.set_busy(true)
	player.face_toward(tp)
	player.get_rig().set_tool("axe")
	player.get_rig().play_scrubbed("Chop", 0.02)
	hud.set_action_progress(true, "در حال قطع درخت…", 0.0, Color.html("#d8a868"))


func _cancel_chop() -> void:
	_chopping = false
	_chop_tree = {}
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)


func _cancel_repair_stance() -> void:
	if _repair_standing:
		_repair_standing = false
		player.get_rig().set_tool("")
		player.set_busy(false)
		player.global_position = _repair_exit_pos
		player.velocity = Vector3.ZERO
	if gun.repairing:
		gun.cancel_repair()


func _has_move_cancel_input() -> bool:
	return (
		Input.is_action_pressed("move_forward")
		or Input.is_action_pressed("move_back")
		or Input.is_action_pressed("move_left")
		or Input.is_action_pressed("move_right")
		or Input.is_action_just_pressed("jump")
	)


func _update_chopping(delta: float) -> void:
	if _has_move_cancel_input():
		_cancel_chop()
		return
	const DURATION: float = 4.2
	var swing_time := DURATION / 4.0
	_chop_elapsed = minf(DURATION, _chop_elapsed + delta)
	var phase := fmod(_chop_elapsed, swing_time) / swing_time
	player.get_rig().play_scrubbed("Chop", phase)

	var hit_idx := int(floor((_chop_elapsed - swing_time * 0.59) / swing_time))
	if hit_idx >= 0 and hit_idx != _chop_swing_idx:
		_chop_swing_idx = hit_idx
		Sfx.play_axe_hit(player.global_position)
		fx.spawn_sparks(player.get_rig().get_tool_tip_position(), 12, 0.28, Color.html("#d8a868"))
		player.add_shake(0.05)

	hud.set_action_progress(true, "در حال قطع درخت…", _chop_elapsed / DURATION, Color.html("#d8a868"))
	if _chop_elapsed >= DURATION:
		_finish_chop()


func _finish_chop() -> void:
	_chopping = false
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)
	if not _chop_tree.is_empty():
		var tp: Vector3 = _chop_tree["pos"]
		world.topple_tree(_chop_tree, player.global_position)
		var gained: int = randi_range(28, 42)
		_wood = mini(BACKPACK_WOOD_MAX, _wood + gained)
		if net_sync != null and net_sync.is_client():
			net_sync.request_harvest("wood", gained, tp)
		hud.set_resources(_wood, _iron, _stone)
		Sfx.play_tree_break(tp)
		fx.spawn_dust(player.global_position, 1.1)
		fx.spawn_dust(tp, 1.2)
	_chop_tree = {}
	_refresh_mine_hud()


func _update_repair_animation(delta: float) -> void:
	if _has_move_cancel_input():
		_cancel_repair_stance()
		return
	const CYCLE: float = 1.333
	_repair_anim_elapsed += delta
	var cycle_idx := int(floor(_repair_anim_elapsed / CYCLE))
	var phase := fmod(_repair_anim_elapsed, CYCLE) / CYCLE
	player.get_rig().play_scrubbed("Repair", phase)

	var strike_id := -1
	if phase >= 0.675:
		strike_id = cycle_idx * 2 + 1
	elif phase >= 0.275:
		strike_id = cycle_idx * 2
	if strike_id >= 0 and strike_id != _repair_strike_idx:
		_repair_strike_idx = strike_id
		var tip := player.get_rig().get_tool_tip_position()
		Sfx.play_clank(tip)
		fx.spawn_sparks(tip, 20, 0.42, Color.html("#ffd27a"))
		gun.add_shake(0.06)
		player.add_shake(0.03)


func _toggle_mine_build() -> void:
	if state != State.PLAYING or gun.mounted or _chopping or gun.repairing or _building_mine or _building_warehouse or _in_mine:
		return
	if warehouse_system.state == WarehouseSystem.State.PLACING:
		warehouse_system.cancel_placing()
		_refresh_warehouse_hud()
		return
	if warehouse_system.state == WarehouseSystem.State.BUILDING or warehouse_system.state == WarehouseSystem.State.PAUSED_BUILD:
		hud.set_mine_status("ابتدا ساخت انبار را تمام کنید")
		Sfx.play_click()
		return
	if mine_system.state == IronMineSystem.State.PAUSED_BUILD and mine_system.is_near_paused_mine(player.global_position):
		if mine_system.resume_building():
			_start_mine_hammering()
		return
	if mine_system.state == IronMineSystem.State.PLACING:
		mine_system.cancel_placing()
	elif mine_system.state == IronMineSystem.State.PLOT:
		if get_total_wood() < IronMineSystem.MINE_WOOD_COST:
			hud.set_mine_status("نیاز به ۸۰ چوب از انبار و کوله (با R درخت قطع کنید)")
			Sfx.play_click()
			return
		mine_system.start_placing()
		Sfx.play_click()
	_refresh_mine_hud()


func _on_hud_mine_build_requested() -> void:
	_set_paused(false)
	if not gun.mounted and not _chopping and not gun.repairing and not _building_mine and not _building_warehouse and not _in_mine and mine_system.state == IronMineSystem.State.PLOT and get_total_wood() >= IronMineSystem.MINE_WOOD_COST and warehouse_system.state == WarehouseSystem.State.IDLE:
		mine_system.start_placing()
		_refresh_mine_hud()


func _start_mine_hammering() -> void:
	_building_mine = true
	_mine_build_anim_elapsed = 0.0
	_mine_build_strike_idx = -1
	player.global_position = mine_system.get_build_work_spot()
	player.velocity = Vector3.ZERO
	player.set_busy(true)
	player.face_toward(mine_system.get_mine_position())
	player.get_rig().set_tool("hammer")
	player.get_rig().play_scrubbed("Repair", 0.05)
	var pct := roundi(mine_system.get_build_progress() * 100.0)
	hud.set_action_progress(true, "در حال ساخت معدن آهن (٪%s)…" % hud._fa(str(pct)), mine_system.get_build_progress(), Color.html("#54e08a"))
	_refresh_mine_hud()


func _update_mine_hammering(delta: float) -> void:
	const CYCLE: float = 1.333
	_mine_build_anim_elapsed += delta
	var cycle_idx := int(floor(_mine_build_anim_elapsed / CYCLE))
	var phase := fmod(_mine_build_anim_elapsed, CYCLE) / CYCLE
	player.get_rig().play_scrubbed("Repair", phase)

	var strike_id := -1
	if phase >= 0.675:
		strike_id = cycle_idx * 2 + 1
	elif phase >= 0.275:
		strike_id = cycle_idx * 2
	if strike_id >= 0 and strike_id != _mine_build_strike_idx:
		_mine_build_strike_idx = strike_id
		var tip := player.get_rig().get_tool_tip_position()
		Sfx.play_clank(tip)
		fx.spawn_sparks(tip, 18, 0.4, Color.html("#ffd27a"))
		player.add_shake(0.03)

	if mine_system.advance_build(delta):
		_finish_mine_hammering()


func _pause_mine_hammering() -> void:
	if not _building_mine:
		return
	_building_mine = false
	mine_system.pause_building()
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)
	Sfx.play_click()
	_refresh_mine_hud()


func _finish_mine_hammering() -> void:
	_building_mine = false
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)
	_refresh_mine_hud()


func _toggle_warehouse_build() -> void:
	if state != State.PLAYING or gun.mounted or _chopping or gun.repairing or _building_mine or _building_warehouse or _in_mine:
		return
	if warehouse_system.state == WarehouseSystem.State.PAUSED_BUILD and warehouse_system.is_near_paused_site(player.global_position):
		if warehouse_system.resume_building():
			_start_warehouse_hammering()
		return
	if warehouse_system.state == WarehouseSystem.State.PLACING:
		warehouse_system.cancel_placing()
	elif warehouse_system.state == WarehouseSystem.State.IDLE:
		if mine_system.state == IronMineSystem.State.PLACING or mine_system.state == IronMineSystem.State.BUILDING:
			hud.set_warehouse_status("ابتدا ساخت معدن آهن را تمام کنید")
			Sfx.play_click()
			return
		warehouse_system.start_placing()
		warehouse_system.update_preview(player.global_position, player.get_forward_direction())
		Sfx.play_click()
	_refresh_warehouse_hud()


func _on_hud_warehouse_build_requested() -> void:
	_set_paused(false)
	if gun.mounted or _chopping or gun.repairing or _building_mine or _building_warehouse or _in_mine or player.busy:
		return
	if mine_system.state == IronMineSystem.State.PLACING or mine_system.state == IronMineSystem.State.BUILDING:
		hud.set_warehouse_status("ابتدا ساخت معدن آهن را تمام کنید")
		return
	if warehouse_system.state == WarehouseSystem.State.IDLE:
		warehouse_system.start_placing()
		warehouse_system.update_preview(player.global_position, player.get_forward_direction())
		_refresh_warehouse_hud()


func _on_cold_storage_build_requested() -> void:
	if cold_storage == null:
		return
	if cold_storage.is_built():
		if hud != null:
			hud.show_toast("سردخانه ساخته شده • " + cold_storage.get_status_text())
		return
	if cold_storage.state == ColdStorageSystemScript.State.BUILDING:
		if hud != null:
			hud.show_toast("سردخانه در حال ساخت است")
		return
	if not is_base_built():
		if hud != null:
			hud.show_toast("اول پایگاه را بسازید")
		return
	if get_total_wood() < ColdStorageSystemScript.COST_WOOD:
		if hud != null:
			hud.show_toast("برای سردخانه ۱۰۰ چوب لازم است")
		return
	if _money < ColdStorageSystemScript.COST_MONEY:
		if hud != null:
			hud.show_toast("برای سردخانه ۱ میلیون تومان لازم است")
		return
	_set_paused(false)
	if gun.mounted or _chopping or gun.repairing or _building_mine or _building_stone_mine or _building_warehouse or _in_mine or _stone_cutting or player.busy:
		if hud != null:
			hud.show_toast("الان نمی‌توانم سردخانه بسازم")
		return
	var avoid: Array[Vector3] = []
	avoid.append(base_system.get_site_position())
	if mine_system.state == IronMineSystem.State.BUILT:
		avoid.append(mine_system.get_mine_position())
	if stone_mine_system.state == StoneMineSystemScript.State.BUILT:
		avoid.append(stone_mine_system.get_mine_position())
	for i in warehouse_system.get_count():
		avoid.append(warehouse_system.get_warehouse_position(i))
	for project in wall_system.projects:
		avoid.append(project.start_pos)
		avoid.append(project.end_pos)
	cold_storage.set_extra_avoid(avoid)
	if cold_storage.start_placing():
		cold_storage.update_preview(player.global_position, player.get_forward_direction())
		if hud != null:
			hud.show_toast("کلیک چپ: ساخت سردخانه • راست/Esc: لغو")


func _try_confirm_cold_storage() -> bool:
	if cold_storage == null or not cold_storage.placement_valid:
		if hud != null and cold_storage != null:
			hud.show_toast(cold_storage.placement_reason)
		return false
	if get_total_wood() < ColdStorageSystemScript.COST_WOOD:
		if hud != null:
			hud.show_toast("۱۰۰ چوب لازم است")
		return false
	if _money < ColdStorageSystemScript.COST_MONEY:
		if hud != null:
			hud.show_toast("۱ میلیون تومان لازم است")
		return false
	if not cold_storage.confirm_placement():
		return false
	_spend_wood(ColdStorageSystemScript.COST_WOOD)
	_money -= ColdStorageSystemScript.COST_MONEY
	if hud != null:
		hud.set_money(_money)
		hud.set_resources(_wood, _iron, _stone)
		hud.refresh_laptop()
		hud.show_toast("ساخت سردخانه آغاز شد")
	_refresh_resource_totals()
	return true


func _on_cold_storage_progress(_progress: float, _stage: int) -> void:
	if hud != null and cold_storage != null:
		hud.set_cold_storage_status(cold_storage.get_status_text())


func _on_cold_storage_completed() -> void:
	if hud != null:
		hud.show_toast("سردخانه تکمیل شد")
		hud.set_cold_storage_status(cold_storage.get_status_text())
	_refresh_resource_totals()
	Sfx.play_repair_complete()


func _on_cold_meat_changed(_total: int) -> void:
	_refresh_resource_totals()


func get_build_menu_state(item_id: String) -> Dictionary:
	match item_id:
		"wall_t1":
			return _menu_wall_state(0)
		"wall_t2":
			return _menu_wall_state(1)
		"wall_t3":
			return _menu_wall_state(2)
		"wall_manage":
			return _menu_wall_manage_state()
		"cold_storage":
			return _menu_cold_storage_state()
		"iron_mine":
			return _menu_iron_mine_state()
		"stone_mine":
			return _menu_stone_mine_state()
		"warehouse":
			return _menu_warehouse_state()
		"base":
			return _menu_base_state()
		"laptop_base":
			return {
				"enabled": true,
				"status": "باز کردن دفتر",
				"badge": "ابزار",
				"tone": "teal",
				"costs": [],
				"progress": -1.0,
				"detail": "فروشگاه، منابع و مدیریت پایگاه",
			}
	return {}


func _menu_cost(icon: String, amount: int, ok: bool, suffix: String = "") -> Dictionary:
	return {"icon": icon, "amount": amount, "ok": ok, "suffix": suffix}


func _fa(value: String) -> String:
	return hud._fa(value) if hud != null else value


func _menu_wall_state(tier_index: int) -> Dictionary:
	var tier: Dictionary = WallDefinitionScript.get_tier(tier_index)
	var stone_10 := WallDefinitionScript.stone_cost(10.0, tier_index)
	var work_10 := WallDefinitionScript.required_work(10.0, tier_index)
	var total_stone := get_total_stone()
	var enabled := total_stone >= 1
	var name := String(tier["name"])
	return {
		"enabled": enabled,
		"reason": "حداقل ۱ سنگ برای شروع دیوار لازم است." if not enabled else "",
		"status": "آماده‌ی نقشه‌کشی" if enabled else "کمبود سنگ",
		"badge": "سطح %s" % _fa(str(tier_index + 1)),
		"tone": "green" if enabled else "red",
		"costs": [_menu_cost("stone", stone_10, total_stone >= stone_10, " / ۱۰ متر")],
		"progress": -1.0,
		"detail": "%s • ارتفاع %s متر • %s ساعت کار در متر • %s کارگر در ۱۰ متر" % [
			name, _fa("%.2f" % float(tier["height"])), _fa("%.1f" % float(work_10 / 10.0)), _fa(str(WallDefinitionScript.max_workers(10.0)))
		],
	}


func _menu_wall_manage_state() -> Dictionary:
	var count: int = wall_system.projects.size() if wall_system != null else 0
	var active: int = 0
	for project in wall_system.projects:
		if project.complete:
			active += 1
	return {
		"enabled": count > 0,
		"reason": "هنوز پروژه‌ی دیواری ثبت نشده است." if count <= 0 else "",
		"status": "%s پروژه • %s تکمیل" % [_fa(str(count)), _fa(str(active))],
		"badge": "مدیریت",
		"tone": "teal" if count > 0 else "muted",
		"costs": [],
		"progress": -1.0,
		"detail": "اعزام کارگر، توقف ساخت، پیشرفت لایه‌ها و لغو پروژه",
	}


func _menu_cold_storage_state() -> Dictionary:
	if cold_storage == null:
		return {"enabled": false, "reason": "سردخانه در دسترس نیست.", "status": "ناموجود", "badge": "خطا", "tone": "red", "costs": [], "progress": -1.0}
	if cold_storage.is_built():
		return {
			"enabled": true,
			"status": "گوشت %s / %s" % [_fa(str(cold_storage.get_meat())), _fa(str(cold_storage.get_capacity()))],
			"badge": "ساخته شده",
			"tone": "green",
			"costs": [],
			"progress": 1.0,
			"detail": "گوشت شکارچی‌ها اینجا ذخیره می‌شود.",
		}
	if cold_storage.state == ColdStorageSystemScript.State.BUILDING:
		return {
			"enabled": true,
			"status": "در حال ساخت",
			"badge": "%s%%" % _fa(str(roundi(cold_storage.build_elapsed / ColdStorageSystemScript.BUILD_TIME * 100.0))),
			"tone": "gold",
			"costs": [],
			"progress": cold_storage.build_elapsed / ColdStorageSystemScript.BUILD_TIME,
			"detail": "ساخت سردخانه ادامه دارد.",
		}
	if cold_storage.state == ColdStorageSystemScript.State.PLACING:
		return {
			"enabled": true,
			"status": "انتخاب موقعیت",
			"badge": "جانمایی",
			"tone": "gold",
			"costs": [],
			"progress": -1.0,
			"detail": "روی زمین کلیک کنید یا Esc بزنید.",
		}
	var base_ok := is_base_built()
	var wood := get_total_wood()
	var enabled := base_ok and wood >= ColdStorageSystemScript.COST_WOOD and _money >= ColdStorageSystemScript.COST_MONEY
	var reason := ""
	if not base_ok:
		reason = "اول پایگاه را بسازید."
	elif wood < ColdStorageSystemScript.COST_WOOD:
		reason = "۱۰۰ چوب لازم است."
	elif _money < ColdStorageSystemScript.COST_MONEY:
		reason = "۱ میلیون تومان لازم است."
	return {
		"enabled": enabled,
		"reason": reason,
		"status": "آماده‌ی ساخت" if enabled else reason,
		"badge": "آماده",
		"tone": "green" if enabled else "red",
		"costs": [
			_menu_cost("wood", ColdStorageSystemScript.COST_WOOD, wood >= ColdStorageSystemScript.COST_WOOD),
			_menu_cost("money", ColdStorageSystemScript.COST_MONEY, _money >= ColdStorageSystemScript.COST_MONEY),
		],
		"progress": -1.0,
		"detail": "ظرفیت ۵۰۰ گوشت • ساخت ۸ ثانیه • نزدیک پایگاه",
	}


func _menu_iron_mine_state() -> Dictionary:
	if mine_system == null:
		return {"enabled": false, "reason": "سیستم معدن در دسترس نیست.", "status": "ناموجود", "badge": "خطا", "tone": "red", "costs": [], "progress": -1.0}
	match mine_system.state:
		IronMineSystem.State.PLOT:
			var wood_ok := get_total_wood() >= IronMineSystem.MINE_WOOD_COST
			var busy := _building_mine or _building_stone_mine or _building_warehouse or warehouse_system.state == WarehouseSystem.State.PLACING
			var enabled := wood_ok and not busy
			var reason := ""
			if not wood_ok:
				reason = "۸۰ چوب لازم است."
			elif busy:
				reason = "ابتدا ساخت فعلی را تمام کنید."
			return {
				"enabled": enabled,
				"reason": reason,
				"status": "آماده‌ی ساخت" if enabled else reason,
				"badge": "آماده",
				"tone": "green" if enabled else "red",
				"costs": [_menu_cost("wood", IronMineSystem.MINE_WOOD_COST, wood_ok)],
				"progress": -1.0,
				"detail": "۸۰ چوب • جانمایی با کلیک • ساخت با چکش",
			}
		IronMineSystem.State.PLACING:
			return {
				"enabled": true,
				"status": "انتخاب موقعیت",
				"badge": "جانمایی",
				"tone": "gold",
				"costs": [],
				"progress": -1.0,
				"detail": "کلیک برای تأیید محل یا لغو جانمایی",
			}
		IronMineSystem.State.BUILDING:
			return {
				"enabled": true,
				"status": "در حال ساخت",
				"badge": "%s%%" % _fa(str(roundi(mine_system.get_build_progress() * 100.0))),
				"tone": "gold",
				"costs": [],
				"progress": mine_system.get_build_progress(),
				"detail": "برای ادامه با چکش کار کنید.",
			}
		IronMineSystem.State.PAUSED_BUILD:
			return {
				"enabled": true,
				"status": "ساخت متوقف شده",
				"badge": "متوقف",
				"tone": "red",
				"costs": [],
				"progress": mine_system.get_build_progress(),
				"detail": "نزدیک معدن بروید و R یا E بزنید.",
			}
		IronMineSystem.State.BUILT:
			return {
				"enabled": true,
				"status": "ساخته شده",
				"badge": "فعال",
				"tone": "green",
				"costs": [],
				"progress": 1.0,
				"detail": "مدیریت استخراج و کارگران معدن",
			}
	return {"enabled": false, "status": "نامشخص", "badge": "?", "tone": "muted", "costs": [], "progress": -1.0}


func _menu_stone_mine_state() -> Dictionary:
	if stone_mine_system == null:
		return {"enabled": false, "reason": "سیستم معدن سنگ در دسترس نیست.", "status": "ناموجود", "badge": "خطا", "tone": "red", "costs": [], "progress": -1.0}
	match stone_mine_system.state:
		StoneMineSystemScript.State.PLOT:
			var base_ok := is_base_built()
			var wood_ok := get_total_wood() >= StoneMineSystemScript.WOOD_COST
			var iron_ok := get_total_iron() >= StoneMineSystemScript.IRON_COST
			var money_ok := _money >= StoneMineSystemScript.MONEY_COST
			var enabled := base_ok and wood_ok and iron_ok and money_ok
			var reason := ""
			if not base_ok:
				reason = "اول پایگاه را بسازید."
			elif not wood_ok:
				reason = "۱۰۰ چوب لازم است."
			elif not iron_ok:
				reason = "۱۰ آهن لازم است."
			elif not money_ok:
				reason = "۵۰۰٬۰۰۰ تومان لازم است."
			return {
				"enabled": enabled,
				"reason": reason,
				"status": "آماده‌ی ساخت" if enabled else reason,
				"badge": "آماده",
				"tone": "green" if enabled else "red",
				"costs": [
					_menu_cost("wood", StoneMineSystemScript.WOOD_COST, wood_ok),
					_menu_cost("iron", StoneMineSystemScript.IRON_COST, iron_ok),
					_menu_cost("money", StoneMineSystemScript.MONEY_COST, money_ok),
				],
				"progress": -1.0,
				"detail": "نزدیک صخره‌ی سنگی • ساخت ۱۲ ثانیه • دو کارگر",
			}
		StoneMineSystemScript.State.PLACING:
			return {"enabled": true, "status": "انتخاب موقعیت", "badge": "جانمایی", "tone": "gold", "costs": [], "progress": -1.0, "detail": "کلیک برای تأیید محل"}
		StoneMineSystemScript.State.BUILDING:
			return {"enabled": true, "status": "در حال ساخت", "badge": "%s%%" % _fa(str(roundi(stone_mine_system.get_build_progress() * 100.0))), "tone": "gold", "costs": [], "progress": stone_mine_system.get_build_progress(), "detail": "ساخت معدن سنگ ادامه دارد."}
		StoneMineSystemScript.State.PAUSED_BUILD:
			return {"enabled": true, "status": "ساخت متوقف شده", "badge": "متوقف", "tone": "red", "costs": [], "progress": stone_mine_system.get_build_progress(), "detail": "نزدیک معدن بروید و R یا E بزنید."}
		StoneMineSystemScript.State.BUILT:
			return {"enabled": true, "status": "ساخته شده", "badge": "فعال", "tone": "green", "costs": [], "progress": 1.0, "detail": "دو کارگر می‌توانند سنگ بتراشند."}
	return {"enabled": false, "status": "نامشخص", "badge": "?", "tone": "muted", "costs": [], "progress": -1.0}


func _menu_warehouse_state() -> Dictionary:
	var count := warehouse_system.get_count() if warehouse_system != null else 0
	if warehouse_system != null and warehouse_system.state == WarehouseSystem.State.BUILDING:
		return {
			"enabled": true,
			"status": "در حال ساخت",
			"badge": "%s%%" % _fa(str(roundi(warehouse_system.get_build_progress() * 100.0))),
			"tone": "gold",
			"costs": [],
			"progress": warehouse_system.get_build_progress(),
			"detail": "برای ادامه با چکش کار کنید.",
		}
	if warehouse_system != null and warehouse_system.state == WarehouseSystem.State.PAUSED_BUILD:
		return {
			"enabled": true,
			"status": "ساخت متوقف شده",
			"badge": "متوقف",
			"tone": "red",
			"costs": [],
			"progress": warehouse_system.get_build_progress(),
			"detail": "نزدیک کف انبار بروید و ساخت را ادامه دهید.",
		}
	if warehouse_system != null and warehouse_system.state == WarehouseSystem.State.PLACING:
		return {
			"enabled": true,
			"status": "انتخاب موقعیت",
			"badge": "جانمایی",
			"tone": "gold",
			"costs": [],
			"progress": -1.0,
			"detail": "کلیک برای تأیید محل یا لغو جانمایی",
		}
	return {
		"enabled": true,
		"status": "%s کف انبار" % _fa(str(count)),
		"badge": "رایگان",
		"tone": "teal",
		"costs": [],
		"progress": -1.0,
		"detail": "هر کف ۵×۵ متر و چهار بخش ۹۰ واحدی دارد.",
	}


func _menu_base_state() -> Dictionary:
	if is_base_built():
		return {
			"enabled": true,
			"status": "ساخته شده",
			"badge": "فعال",
			"tone": "green",
			"costs": [],
			"progress": 1.0,
			"detail": "پایگاه دوطبقه، حیاط، پشت‌بام و چهار کارگر",
		}
	var wood_ok := get_total_wood() >= BaseSystem.WOOD_COST
	var money_ok := _money >= BaseSystem.MONEY_COST
	var enabled := wood_ok and money_ok
	var reason := ""
	if not wood_ok:
		reason = "۱۰۰ چوب لازم است."
	elif not money_ok:
		reason = "۲ میلیون تومان لازم است."
	return {
		"enabled": enabled,
		"reason": reason,
		"status": "آماده‌ی ساخت" if enabled else reason,
		"badge": "آماده",
		"tone": "green" if enabled else "red",
		"costs": [
			_menu_cost("wood", BaseSystem.WOOD_COST, wood_ok),
			_menu_cost("money", BaseSystem.MONEY_COST, money_ok),
		],
		"progress": -1.0,
		"detail": "پایگاه دوطبقه با حیاط، پشت‌بام و چهار کارگر",
	}


func _on_build_menu_action(item_id: String) -> void:
	match item_id:
		"wall_t1":
			_set_paused(false)
			_start_wall_plan(0)
		"wall_t2":
			_set_paused(false)
			_start_wall_plan(1)
		"wall_t3":
			_set_paused(false)
			_start_wall_plan(2)
		"wall_manage":
			hud.show_wall_panel()
		"cold_storage":
			_on_cold_storage_build_requested()
		"iron_mine":
			_on_build_menu_iron_mine()
		"stone_mine":
			_on_build_menu_stone_mine()
		"warehouse":
			_set_paused(false)
			_toggle_warehouse_build()
		"base":
			_on_build_menu_base()
		"laptop_base":
			hud.open_laptop()


func _on_build_menu_iron_mine() -> void:
	if mine_system == null:
		return
	if mine_system.state == IronMineSystem.State.PLOT:
		if get_total_wood() < IronMineSystem.MINE_WOOD_COST:
			hud.show_toast("برای معدن آهن ۸۰ چوب لازم است")
			return
		_set_paused(false)
		_toggle_mine_build()
	elif mine_system.state == IronMineSystem.State.PLACING:
		mine_system.cancel_placing()
		hud.refresh_build_menu()
	else:
		hud._toggle_mine_panel(true)


func _on_build_menu_stone_mine() -> void:
	if stone_mine_system == null:
		return
	if stone_mine_system.state == StoneMineSystemScript.State.PLOT:
		_set_paused(false)
		_toggle_stone_mine_build()
	elif stone_mine_system.state == StoneMineSystemScript.State.PLACING:
		stone_mine_system.cancel_placing()
		hud.refresh_build_menu()
	else:
		hud.show_toast(stone_mine_system.get_status_text() if stone_mine_system.has_method("get_status_text") else "وضعیت معدن سنگ")


func _on_build_menu_base() -> void:
	if is_base_built():
		hud.open_laptop()
		return
	var result := build_base()
	if bool(result.get("built", false)):
		hud.refresh_build_menu()
	else:
		hud.show_toast("ساخت پایگاه ممکن نشد")


func _warehouse_deposit() -> void:
	if state != State.PLAYING or gun.mounted or _chopping or gun.repairing or _building_mine or _building_stone_mine or _building_warehouse or _in_mine or _stone_cutting or player.busy:
		return
	if warehouse_system.state != WarehouseSystem.State.IDLE:
		return
	var index := warehouse_system.find_near_warehouse(player.global_position, 6.4)
	if index < 0:
		return
	var pos: Vector3 = warehouse_system.warehouses[index]["pos"]
	if _wood <= 0 and _iron <= 0 and _stone <= 0:
		hud.show_toast("کوله پشتی خالی است")
		return
	var accepted_wood := warehouse_system.deposit_resource(index, 0, _wood)
	var accepted_iron := warehouse_system.deposit_resource(index, 1, _iron)
	var accepted_stone := warehouse_system.deposit_resource(index, 2, _stone)
	if accepted_wood <= 0 and accepted_iron <= 0 and accepted_stone <= 0:
		hud.show_toast("انبار پر است — منابع مصرف نشده‌اند")
		return
	_wood -= accepted_wood
	_iron -= accepted_iron
	_stone -= accepted_stone
	if net_sync != null and net_sync.is_client():
		net_sync.request_deposit(index, accepted_wood, accepted_iron, accepted_stone)
	Sfx.play_clank(pos)
	hud.show_toast("ذخیره شد: چوب %s • آهن %s • سنگ %s" % [hud._fa(str(accepted_wood)), hud._fa(str(accepted_iron)), hud._fa(str(accepted_stone))])
	hud.set_resources(_wood, _iron, _stone)
	_warehouse_toast_timer = 2.0


func _start_warehouse_hammering() -> void:
	_building_warehouse = true
	_warehouse_build_anim_elapsed = 0.0
	_warehouse_build_strike_idx = -1
	player.global_position = warehouse_system.get_build_work_spot()
	player.velocity = Vector3.ZERO
	player.set_busy(true)
	player.face_toward(warehouse_system.get_site_position())
	player.get_rig().set_tool("hammer")
	player.get_rig().play_scrubbed("Repair", 0.05)
	var pct := roundi(warehouse_system.get_build_progress() * 100.0)
	hud.set_action_progress(
		true,
		"در حال ساخت کف انبار (٪%s)…" % hud._fa(str(pct)),
		warehouse_system.get_build_progress(),
		Color.html("#54e08a")
	)
	_refresh_warehouse_hud()


func _update_warehouse_hammering(delta: float) -> void:
	const CYCLE: float = 1.333
	_warehouse_build_anim_elapsed += delta
	var cycle_idx := int(floor(_warehouse_build_anim_elapsed / CYCLE))
	var phase := fmod(_warehouse_build_anim_elapsed, CYCLE) / CYCLE
	player.get_rig().play_scrubbed("Repair", phase)

	var strike_id := -1
	if phase >= 0.675:
		strike_id = cycle_idx * 2 + 1
	elif phase >= 0.275:
		strike_id = cycle_idx * 2
	if strike_id >= 0 and strike_id != _warehouse_build_strike_idx:
		_warehouse_build_strike_idx = strike_id
		var tip := player.get_rig().get_tool_tip_position()
		Sfx.play_clank(tip)
		fx.spawn_sparks(tip, 18, 0.4, Color.html("#ffd27a"))
		player.add_shake(0.03)

	if warehouse_system.advance_build(delta):
		_finish_warehouse_hammering()


func _pause_warehouse_hammering() -> void:
	if not _building_warehouse:
		return
	_building_warehouse = false
	warehouse_system.pause_building()
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)
	Sfx.play_click()
	_refresh_warehouse_hud()

func _finish_warehouse_hammering() -> void:
	_building_warehouse = false
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)
	_refresh_warehouse_hud()


func _refresh_warehouse_hud() -> void:
	if hud == null or warehouse_system == null:
		return
	if _warehouse_toast_timer <= 0.0:
		hud.set_warehouse_count(warehouse_system.get_count())


func _on_warehouse_build_progressed(progress: float, stage: int) -> void:
	if hud == null:
		return
	var pct := hud._fa(str(roundi(progress * 100.0)))
	hud.set_action_progress(
		true,
		"در حال ساخت کف انبار (مرحله %s از ۵ — ٪%s)…" % [hud._fa(str(stage)), pct],
		progress,
		Color.html("#54e08a")
	)


func _on_warehouse_build_completed(total: int) -> void:
	if hud != null:
		_warehouse_toast_timer = 3.0
		hud.set_action_progress(false)
		hud.set_warehouse_status("✓ انبار %s ساخته شد — V برای ساخت بعدی" % hud._fa(str(total)))
	_refresh_warehouse_hud()


func _enter_mine() -> void:
	if _in_mine or mine_system.state != IronMineSystem.State.BUILT:
		return
	if _iron >= BACKPACK_IRON_MAX:
		hud.show_toast("کوله پشتی پر است — باید بار فعلی را خالی کنی")
		Sfx.play_click()
		return
	if warehouse_system.state == WarehouseSystem.State.PLACING:
		warehouse_system.cancel_placing()
		_refresh_warehouse_hud()
	if mine_system.toggle_working():
		_in_mine = true
		_mine_exit_pos = player.global_position
		player.set_busy(true)
		player.set_active(false)
		player.set_camera_current(false)
		player.get_rig().show_model(false)
		player.global_position = mine_system.get_entrance_point()
		mine_system.set_mining_camera_active(true)
		_refresh_mine_hud()


func _exit_mine() -> void:
	if not _in_mine:
		return
	if mine_system.working:
		mine_system.toggle_working()
	_in_mine = false
	mine_system.set_mining_camera_active(false)
	player.global_position = _mine_exit_pos
	player.velocity = Vector3.ZERO
	player.get_rig().show_model(true)
	player.set_busy(false)
	player.set_active(true)
	player.set_camera_current(true)
	hud.set_action_progress(false)
	_refresh_mine_hud()


func _refresh_mine_hud() -> void:
	if hud == null or mine_system == null:
		return
	hud.set_mine_state(int(mine_system.state))
	match mine_system.state:
		IronMineSystem.State.PLOT:
			if get_total_wood() >= IronMineSystem.MINE_WOOD_COST:
				hud.set_mine_status("B آماده‌ی ساخت معدن آهن!")
			else:
				hud.set_mine_status("B معدن آهن (%s / ۸۰ چوب از انبار و کوله)" % hud._fa(str(get_total_wood())))
		IronMineSystem.State.PLACING:
			if mine_system.placement_valid:
				hud.set_mine_status("کلیک چپ: ساخت معدن  •  راست: لغو")
			else:
				hud.set_mine_status(mine_system.placement_reason)
		IronMineSystem.State.BUILDING:
			var pct := hud._fa(str(roundi(mine_system.get_build_progress() * 100.0)))
			hud.set_mine_status("چکش‌کاری معدن آهن… ٪%s" % pct)
		IronMineSystem.State.PAUSED_BUILD:
			var pct := hud._fa(str(roundi(mine_system.get_build_progress() * 100.0)))
			hud.set_mine_status("ساخت متوقف شد (٪%s) — R/E ادامه" % pct)
		IronMineSystem.State.BUILT:
			if mine_system.working:
				hud.set_mine_status("معدن فعال است (E خروج)")
			else:
				hud.set_mine_status("معدن آماده است (E ورود)")


func _toggle_stone_mine_build() -> void:
	if state != State.PLAYING or gun.mounted or _chopping or gun.repairing or _building_mine or _building_stone_mine or _building_warehouse or _in_mine or _stone_cutting:
		return
	if warehouse_system.state == WarehouseSystem.State.PLACING:
		warehouse_system.cancel_placing()
		_refresh_warehouse_hud()
		return
	if not is_base_built():
		hud.show_toast("اول پایگاه را بسازید تا کارگران بتوانند در معدن سنگ کار کنند")
		return
	if stone_mine_system.state == StoneMineSystemScript.State.PAUSED_BUILD and stone_mine_system.is_near_paused_mine(player.global_position):
		if stone_mine_system.resume_building():
			_start_stone_mine_hammering()
		return
	if stone_mine_system.state == StoneMineSystemScript.State.PLACING:
		stone_mine_system.cancel_placing()
		_refresh_stone_mine_hud()
		return
	if stone_mine_system.state != StoneMineSystemScript.State.PLOT:
		return
	if get_total_wood() < StoneMineSystemScript.WOOD_COST or (_iron + get_stored_stock(1)) < StoneMineSystemScript.IRON_COST or _money < StoneMineSystemScript.MONEY_COST:
		hud.show_toast("هزینه‌ی معدن سنگ: ۱۰۰ چوب + ۱۰ آهن + ۵۰۰٬۰۰۰ تومان")
		return
	stone_mine_system.avoid_positions.clear()
	stone_mine_system.avoid_positions.append(base_system.get_site_position())
	if mine_system.state == IronMineSystem.State.BUILT:
		stone_mine_system.avoid_positions.append(mine_system.get_mine_position())
	for i in warehouse_system.get_count():
		stone_mine_system.avoid_positions.append(warehouse_system.get_warehouse_position(i))
	stone_mine_system.start_placing()
	_refresh_stone_mine_hud()
	Sfx.play_click()


func _on_hud_stone_mine_build_requested() -> void:
	_set_paused(false)
	_toggle_stone_mine_build()


func _start_stone_mine_hammering() -> void:
	_building_stone_mine = true
	_stone_build_elapsed = 0.0
	_stone_build_strike_idx = -1
	player.global_position = stone_mine_system.get_build_work_spot()
	player.velocity = Vector3.ZERO
	player.set_busy(true)
	player.face_toward(stone_mine_system.get_mine_position())
	player.get_rig().set_tool("hammer")
	player.get_rig().play_scrubbed("Repair", 0.05)
	hud.set_action_progress(true, "در حال ساخت معدن سنگ", stone_mine_system.get_build_progress(), Color.html("#d4b477"))
	_refresh_stone_mine_hud()


func _update_stone_mine_hammering(delta: float) -> void:
	const CYCLE: float = 1.333
	_stone_build_elapsed += delta
	var cycle_idx := int(floor(_stone_build_elapsed / CYCLE))
	var phase := fmod(_stone_build_elapsed, CYCLE) / CYCLE
	player.get_rig().play_scrubbed("Repair", phase)
	var strike_id := -1
	if phase >= 0.675:
		strike_id = cycle_idx * 2 + 1
	elif phase >= 0.275:
		strike_id = cycle_idx * 2
	if strike_id >= 0 and strike_id != _stone_build_strike_idx:
		_stone_build_strike_idx = strike_id
		var tip := player.get_rig().get_tool_tip_position()
		Sfx.play_clank(tip)
		fx.spawn_sparks(tip, 18, 0.4, Color.html("#ffe0a0"))
		player.add_shake(0.03)
	if stone_mine_system.advance_build(delta):
		_finish_stone_mine_hammering()


func _pause_stone_mine_hammering() -> void:
	if not _building_stone_mine:
		return
	_building_stone_mine = false
	stone_mine_system.pause_building()
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)
	Sfx.play_click()
	_refresh_stone_mine_hud()


func _finish_stone_mine_hammering() -> void:
	_building_stone_mine = false
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)
	hud.show_toast("معدن سنگ آماده شد")
	_refresh_stone_mine_hud()


func _spend_stone_mine_cost() -> void:
	_spend_resource_type(0, StoneMineSystemScript.WOOD_COST)
	_spend_resource_type(1, StoneMineSystemScript.IRON_COST)
	_money = maxi(0, _money - StoneMineSystemScript.MONEY_COST)
	hud.set_money(_money)
	hud.set_resources(_wood, _iron, _stone)


func _spend_resource_type(type_idx: int, amount: int) -> void:
	var left := maxi(0, amount)
	for i in warehouse_system.get_count():
		if left <= 0:
			break
		left -= warehouse_system.withdraw_resource(i, type_idx, left)
	if left <= 0:
		return
	match type_idx:
		0:
			_wood -= mini(_wood, left)
		1:
			_iron -= mini(_iron, left)
		2:
			_stone -= mini(_stone, left)


func _toggle_stone_cutting() -> void:
	if _stone_cutting:
		_stop_stone_cutting()
		return
	if stone_mine_system.state != StoneMineSystemScript.State.BUILT:
		return
	if _stone >= BACKPACK_STONE_MAX:
		hud.show_toast("کوله‌ی سنگ پر است؛ ابتدا سنگ‌ها را در انبار بگذارید")
		return
	if gun.mounted or player.busy or _building_stone_mine:
		return
	if not stone_mine_system.is_near_cutting_station(player.global_position):
		return
	_stone_cutting = true
	_stone_cut_strike_idx = -1
	player.global_position = stone_mine_system.get_player_work_spot()
	player.velocity = Vector3.ZERO
	player.face_toward(stone_mine_system.get_player_facing())
	player.set_busy(true)
	player.get_rig().set_tool("hammer")
	stone_mine_system.toggle_working()
	hud.set_action_progress(true, "در حال تراش سنگ", 0.0, Color.html("#c9b184"))
	_refresh_stone_mine_hud()


func _stop_stone_cutting() -> void:
	if not _stone_cutting:
		return
	_stone_cutting = false
	stone_mine_system.stop_working()
	player.get_rig().set_tool("")
	player.set_busy(false)
	hud.set_action_progress(false)
	_refresh_stone_mine_hud()


func _on_stone_cut_progressed(progress: float) -> void:
	if _stone_cutting:
		hud.set_action_progress(true, "در حال تراش سنگ", progress, Color.html("#c9b184"))


func _on_stone_extracted(_total: int) -> void:
	if _stone >= BACKPACK_STONE_MAX:
		_stop_stone_cutting()
		return
	_stone = mini(BACKPACK_STONE_MAX, _stone + 1)
	if net_sync != null and net_sync.is_client():
		net_sync.request_harvest("stone", 1, player.global_position)
	hud.set_resources(_wood, _iron, _stone)
	_sync_carry()
	if _stone >= BACKPACK_STONE_MAX:
		_stop_stone_cutting()
		hud.show_toast("کوله‌ی سنگ پر شد")


func _on_stone_mine_build_progressed(progress: float, stage: int) -> void:
	if hud == null:
		return
	var pct := hud._fa(str(roundi(progress * 100.0)))
	hud.set_action_progress(true, "در حال ساخت معدن سنگ (مرحله %s)" % hud._fa(str(stage)), progress, Color.html("#d4b477"))
	hud.set_stone_mine_status("ساخت معدن سنگ: %s٪" % pct)


func _on_stone_mine_build_completed() -> void:
	if hud != null:
		hud.set_action_progress(false)
	_refresh_stone_mine_hud()


func _refresh_stone_mine_hud() -> void:
	if hud == null or stone_mine_system == null:
		return
	match stone_mine_system.state:
		StoneMineSystemScript.State.PLOT:
			if not is_base_built():
				hud.set_stone_mine_status("N معدن سنگ (اول پایگاه)")
			elif get_total_wood() >= StoneMineSystemScript.WOOD_COST and (_iron + get_stored_stock(1)) >= StoneMineSystemScript.IRON_COST and _money >= StoneMineSystemScript.MONEY_COST:
				hud.set_stone_mine_status("N ساخت معدن سنگ آماده است")
			else:
				hud.set_stone_mine_status("N معدن سنگ: ۱۰۰ چوب + ۱۰ آهن + ۵۰۰٬۰۰۰")
		StoneMineSystemScript.State.PLACING:
			hud.set_stone_mine_status("کلیک چپ: ساخت معدن سنگ • راست/N: لغو" if stone_mine_system.placement_valid else stone_mine_system.placement_reason)
		StoneMineSystemScript.State.BUILDING:
			hud.set_stone_mine_status("ساخت معدن سنگ: %s٪" % hud._fa(str(roundi(stone_mine_system.get_build_progress() * 100.0))))
		StoneMineSystemScript.State.PAUSED_BUILD:
			hud.set_stone_mine_status("ساخت معدن سنگ متوقف شد (R/E ادامه)")
		StoneMineSystemScript.State.BUILT:
			if _stone_cutting:
				hud.set_stone_mine_status("در حال تراش سنگ (E توقف)")
			else:
				hud.set_stone_mine_status("معدن سنگ آماده (E تراش سنگ)")


func has_stone_for_wall(amount: int) -> bool:
	return get_stored_stock(2) + _stone >= maxi(0, amount)


func consume_stone_for_wall(amount: int) -> void:
	_spend_resource_type(2, amount)
	hud.set_resources(_wood, _iron, _stone)
	_sync_carry()


func _wall_aim_point() -> Vector3:
	var camera := player.get_camera() if player != null else null
	if camera == null or not camera.current:
		var fallback := player.global_position + player.get_forward_direction() * 10.0
		fallback.y = world.height_at(fallback.x, fallback.z)
		return fallback
	var center := get_viewport().get_visible_rect().size * 0.5
	var origin := camera.project_ray_origin(center)
	var normal := camera.project_ray_normal(center)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + normal * 180.0, 1, [player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var p: Vector3 = hit["position"]
		p.y = world.height_at(p.x, p.z)
		return p
	var fallback := origin + normal * 20.0
	fallback.y = world.height_at(fallback.x, fallback.z)
	return fallback


func _update_wall_aim() -> void:
	if wall_system == null:
		return
	if wall_system.plan_state == WallSystemScript.PlanState.START or wall_system.plan_state == WallSystemScript.PlanState.END or wall_system.plan_state == WallSystemScript.PlanState.CONFIRM:
		var facing: Vector3 = player.get_forward_direction() if player != null else Vector3.FORWARD
		wall_system.update_aim(_wall_aim_point(), facing)


func _start_wall_plan(tier: int) -> void:
	if state != State.PLAYING or gun.mounted or _is_piloting_heli() or _chopping or gun.repairing or _building_mine or _building_stone_mine or _building_warehouse or _in_mine or _stone_cutting:
		return
	if wall_system == null:
		return
	hud.hide_wall_panel()
	var avoid: Array[Vector3] = []
	if is_base_built():
		avoid.append(base_system.get_site_position())
	if mine_system.state == IronMineSystem.State.BUILT:
		avoid.append(mine_system.get_mine_position())
	if stone_mine_system.state == StoneMineSystemScript.State.BUILT:
		avoid.append(stone_mine_system.get_mine_position())
	for i in warehouse_system.get_count():
		avoid.append(warehouse_system.get_warehouse_position(i))
	wall_system.set_extra_avoid(avoid)
	wall_system.start_placing(tier)
	_update_wall_aim()
	hud.show_toast("کلیک اول: شروع دیوار • کلیک دوم: پایان • کلیک سوم: تأیید")


func _on_wall_panel_requested() -> void:
	hud.show_wall_panel()
	_refresh_wall_panel()


func _on_wall_plan_requested(tier: int) -> void:
	_set_paused(false)
	_start_wall_plan(tier)


func _on_wall_assign_requested() -> void:
	var index: int = wall_system.get_selected_project_index()
	if index < 0:
		hud.show_toast("اول یک پروژه‌ی دیوار بسازید")
		return
	var summary: Dictionary = wall_system.get_project_summary(index)
	if bool(summary.get("complete", false)):
		var incomplete: int = wall_system.get_first_incomplete_project()
		if incomplete < 0:
			hud.show_toast("همه‌ی دیوارها تکمیل شده‌اند")
			return
		wall_system.selected_project = incomplete
		index = incomplete
		summary = wall_system.get_project_summary(index)
	if bool(summary.get("paused", false)):
		hud.show_toast("پروژه متوقف است؛ اول ساخت را ادامه دهید")
		return
	if int(summary.get("workers", 0)) >= int(summary.get("max_workers", 0)):
		hud.show_toast("ظرفیت کارگران این دیوار پر است")
		return
	var count: int = wall_system.assign_workers(index)
	if count > 0:
		hud.show_toast("کارگر به پروژه‌ی دیوار اضافه شد")
	else:
		hud.show_toast("کارگر آزادی برای دیوار وجود ندارد")
	_refresh_wall_panel()


func _on_wall_pause_requested() -> void:
	var index: int = wall_system.get_selected_project_index()
	if index < 0:
		return
	var summary: Dictionary = wall_system.get_project_summary(index)
	wall_system.set_project_paused(index, not bool(summary.get("paused", false)))
	_refresh_wall_panel()


func _on_wall_cancel_requested() -> void:
	var index: int = wall_system.get_selected_project_index()
	if index >= 0:
		wall_system.cancel_project(index)
		_refresh_wall_panel()


func _on_wall_next_project_requested() -> void:
	wall_system.select_next_project()
	_refresh_wall_panel()


func _refresh_wall_panel() -> void:
	if hud == null or wall_system == null:
		return
	if wall_system.plan_state != WallSystemScript.PlanState.IDLE:
		hud.set_wall_info(wall_system.get_plan_info() + "\n" + wall_system.plan_reason)
		return
	var selected: int = wall_system.get_selected_project_index()
	var summary: Dictionary = wall_system.get_project_summary(selected) if selected >= 0 else {}
	if summary.is_empty():
		hud.set_wall_info("هیچ پروژه‌ی دیواری وجود ندارد. یک سطح را انتخاب کنید و مسیر را روی زمین مشخص کنید.")
		hud.set_wall_paused(false)
		return
	var remaining := float(summary["remaining"])
	var remaining_text := "بدون کارگر فعال" if remaining < 0.0 else "%.1f ساعت" % remaining
	var text := "پروژه %s از %s  •  %s  •  سطح %s\nطول %.1f متر  •  پیشرفت %.0f%%  •  مرحله: %s\nکارگر: %s / %s (فعال %s)  •  زمان باقی‌مانده: %s\nوضعیت: %s" % [hud._fa(str(selected + 1)), hud._fa(str(wall_system.projects.size())), String(summary["name"]), hud._fa(str(summary["tier"])), float(summary["length"]), float(summary["progress"]) * 100.0, String(summary["phase"]), hud._fa(str(summary["workers"])), hud._fa(str(summary["max_workers"])), hud._fa(str(summary["active_workers"])), remaining_text, String(summary["status"])]
	if String(summary.get("paused_reason", "")) != "":
		text += "\nدلیل توقف: " + String(summary["paused_reason"])
	hud.set_wall_info(text)
	hud.set_wall_paused(bool(summary["paused"]))


func _update_gameplay_ui(delta: float) -> void:
	npc_dialogue.update()
	_prompt_timer -= delta
	if _warehouse_toast_timer > 0.0:
		_warehouse_toast_timer -= delta
		if _warehouse_toast_timer <= 0.0:
			_refresh_warehouse_hud()
	if _prompt_timer <= 0.0:
		_prompt_timer = 0.12
		_update_prompt()
		if mine_system.state == IronMineSystem.State.PLACING:
			_refresh_mine_hud()

	if gun.mounted:
		var camera := gun.get_camera()
		var focus := gun.muzzle_focus_point()
		if not camera.is_position_behind(focus):
			hud.set_reticle_position(camera.unproject_position(focus))
	if tank != null and hud != null:
		var show_tank_bar: bool = _is_tanking() or (not player.mounted and bool(tank.is_near(player.global_position, 15.0)))
		hud.set_tank_health(show_tank_bar, float(tank.health), float(tank.MAX_HEALTH))
	if helicopter != null and hud != null and _is_piloting_heli():
		hud.set_heli_flight(true, float(helicopter.health), float(helicopter.get_horizontal_speed()), float(helicopter.get_vertical_speed()), float(helicopter.get_ground_clearance()), bool(helicopter.hover_assist), int(helicopter.camera_mode), bool(helicopter.landing_light_on), bool(helicopter.is_boosting()), bool(helicopter.is_vrs_active()), float(helicopter.ground_effect_strength), float(helicopter.translational_lift))


func _update_prompt() -> void:
	if _building_mine:
		hud.set_prompt("R / E / Esc توقف موقت ساخت")
		return
	if _building_stone_mine:
		hud.set_prompt("R / E / Esc توقف موقت ساخت معدن سنگ")
		return
	if _stone_cutting:
		hud.set_prompt("E توقف تراش سنگ")
		return
	if _repairing_heli:
		hud.set_prompt("در حال تعمیر هلیکوپتر…    •    E لغو تعمیر")
		return
	if _repairing_tank:
		hud.set_prompt("در حال تعمیر تانک…    •    E لغو تعمیر")
		return
	if not player.parachute_deployed and not player.is_on_floor() and player.velocity.y < -8.0:
		hud.set_prompt("در حال سقوط!    •    Space باز کردن چتر نجات")
		return
	if wall_system != null and wall_system.plan_state != WallSystemScript.PlanState.IDLE:
		match wall_system.plan_state:
			WallSystemScript.PlanState.START:
				hud.set_prompt("کلیک چپ: نقطه شروع دیوار  •  راست/K: لغو")
			WallSystemScript.PlanState.END:
				hud.set_prompt("کلیک چپ: نقطه پایان دیوار  •  راست/K: لغو")
			WallSystemScript.PlanState.CONFIRM:
				hud.set_prompt("کلیک چپ: تأیید ساخت  •  راست/K: لغو   |   " + wall_system.get_plan_info())
		return
	if _building_warehouse:
		hud.set_prompt("R / E / Esc توقف موقت ساخت انبار")
		return
	if _in_mine:
		hud.set_prompt("E خروج از معدن")
		return
	if _is_piloting_heli():
		var damage_text := ""
		if helicopter.health <= 32.0 and helicopter.health > 0.0:
			damage_text = "    •    ⚠ هلیکوپتر آتش گرفته (٪٪%s)" % hud._fa(str(roundi(helicopter.health)))
		elif helicopter.health < 68.0 and helicopter.health > 0.0:
			damage_text = "    •    هلیکوپتر آسیب دیده (٪٪%s)" % hud._fa(str(roundi(helicopter.health)))
		if helicopter.landed:
			hud.set_prompt("F پیاده شدن    •    Space بلند شدن    •    W جلو    •    ماوس: دوربین" + damage_text)
		else:
			hud.set_prompt("هلیکوپتر: W/S سرعت • A/D چرخش • Space بالا • C پایین • Shift سریع • V هاور • X دوربین • L نور • F پرش از هلیکوپتر" + damage_text)
		return
	if _is_tanking():
		var tank_pct := hud._fa(str(roundi(tank.health / maxf(tank.MAX_HEALTH, 1.0) * 100.0)))
		if tank.health <= 0.0:
			hud.set_prompt("تانک از کار افتاده    •    F پیاده شدن و تعمیر با R")
		elif absf(tank.get_speed()) < 0.4:
			hud.set_prompt("F پیاده شدن    •    W جلو / S عقب    •    A/D چرخش    •    ماوس نشانه‌گیری    •    کلیک شلیک    •    سلامت ٪" + tank_pct)
		else:
			hud.set_prompt("رانندگی: W/S گاز و دنده‌عقب    •    A/D فرمان    •    ماوس نشانه‌گیری    •    کلیک شلیک    •    F توقف و پیاده شدن    •    سلامت ٪" + tank_pct)
		return
	if gun.mounted:
		var text := "E پیاده شدن"
		if gun.health < 99.5 and not gun.repairing:
			text += "    •    R تعمیر"
		hud.set_prompt(text)
		return
	if npc_dialogue.is_open():
		hud.set_prompt("")
		return
	var villager_prompt: String = npc_dialogue.nearby_prompt(player.global_position)
	if villager_prompt != "":
		hud.set_prompt(villager_prompt)
		return
	if base_system.is_near_roof_ladder(player.global_position):
		hud.set_prompt("E بالا رفتن از نردبان")
		return
	if base_system.is_near_roof_hatch(player.global_position):
		hud.set_prompt("E پایین آمدن از نردبان")
		return
	if base_system.is_near_door(player.global_position):
		if base_system.is_door_locked():
			hud.set_prompt("درب خانه قفل است (Esc برای باز کردن)")
		else:
			hud.set_prompt("E قفل کردن درب خانه")
		return
	if cold_storage != null and cold_storage.state == ColdStorageSystemScript.State.PLACING:
		if cold_storage.placement_valid:
			hud.set_prompt("کلیک چپ: ساخت سردخانه  •  راست/Esc لغو")
		else:
			hud.set_prompt(cold_storage.placement_reason)
		return
	if warehouse_system.state == WarehouseSystem.State.PLACING:
		if warehouse_system.placement_valid:
			hud.set_prompt("کلیک چپ: ساخت کف انبار  •  راست/V لغو")
		else:
			hud.set_prompt(warehouse_system.placement_reason)
		return
	if warehouse_system.is_near_paused_site(player.global_position):
		var pct := hud._fa(str(roundi(warehouse_system.get_build_progress() * 100.0)))
		hud.set_prompt("R / E ادامه ساخت انبار (٪%s)" % pct)
		return
	if mine_system.state == IronMineSystem.State.PLACING:
		hud.set_prompt("کلیک چپ: ساخت معدن آهن    •    کلیک راست / B: لغو" if mine_system.placement_valid else mine_system.placement_reason)
		return
	if mine_system.is_near_paused_mine(player.global_position):
		var pct := hud._fa(str(roundi(mine_system.get_build_progress() * 100.0)))
		hud.set_prompt("R / E ادامه ساخت معدن (٪%s)" % pct)
		return
	if mine_system.is_near_mine(player.global_position):
		hud.set_prompt("E خروج از معدن" if mine_system.working else "E ورود به معدن و استخراج آهن")
		return
	if stone_mine_system.state == StoneMineSystemScript.State.PLACING:
		hud.set_prompt("کلیک چپ: ساخت معدن سنگ    •    کلیک راست / N: لغو" if stone_mine_system.placement_valid else stone_mine_system.placement_reason)
		return
	if stone_mine_system.is_near_paused_mine(player.global_position):
		var stone_pct := hud._fa(str(roundi(stone_mine_system.get_build_progress() * 100.0)))
		hud.set_prompt("R / E ادامه ساخت معدن سنگ (٪%s)" % stone_pct)
		return
	if stone_mine_system.is_near_cutting_station(player.global_position):
		hud.set_prompt("E توقف تراش سنگ" if _stone_cutting else "E تراش سنگ")
		return
	var near_warehouse := warehouse_system.find_near_warehouse(player.global_position, 6.4)
	if near_warehouse >= 0:
		var summary := warehouse_system.get_storage_summary(near_warehouse)
		hud.set_prompt("انبار  %s  •  F ذخیره در انبار" % summary)
		return
	var near_tree := world.find_nearest_standing_tree(player.global_position, 4.4)
	if not near_tree.is_empty() and not _chopping:
		hud.set_prompt("R قطع درخت")
		return
	if helicopter != null and player.is_on_floor() and helicopter.is_near(player.global_position):
		var heli_text := "F پرواز با هلیکوپتر"
		if helicopter.health < 99.5:
			heli_text += "    •    R تعمیر (٪٪%s)" % hud._fa(str(roundi(helicopter.health)))
		hud.set_prompt(heli_text)
		return
	if tank != null and player.is_on_floor() and tank.is_near(player.global_position):
		var tank_text := "F سوار شدن روی تانک کرار"
		if tank.health < tank.MAX_HEALTH - 0.5:
			tank_text += "    •    R تعمیر (٪٪%s)" % hud._fa(str(roundi(tank.health / maxf(tank.MAX_HEALTH, 1.0) * 100.0)))
		hud.set_prompt(tank_text)
		return
	if gun.is_near(player.global_position, MOUNT_RANGE):
		var text := "E سوار شدن"
		if gun.health < 99.5 and not gun.repairing:
			text += "    •    R تعمیر"
		hud.set_prompt(text)
		return
	hud.set_prompt("")


func _on_gun_shot(origin: Vector3, direction: Vector3) -> void:
	var entry := _find_free(_bullets)
	if entry.is_empty():
		return
	var mesh: MeshInstance3D = entry["mesh"]
	mesh.visible = true
	mesh.global_position = origin
	mesh.look_at(origin + direction, Vector3.UP)
	entry["vel"] = direction * PLAYER_BULLET_SPEED
	entry["life"] = 1.7
	_shots += 1


func _find_free(pool: Array[Dictionary]) -> Dictionary:
	for entry in pool:
		if float(entry["life"]) <= 0.0:
			return entry
	return {}


func _deactivate(entry: Dictionary) -> void:
	entry["life"] = 0.0
	var mesh: MeshInstance3D = entry["mesh"]
	mesh.visible = false


func _update_bullets(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()

	for entry in _bullets:
		if float(entry["life"]) <= 0.0:
			continue
		entry["life"] = float(entry["life"]) - delta
		var mesh: MeshInstance3D = entry["mesh"]
		var prev := mesh.global_position
		var next := prev + (entry["vel"] as Vector3) * delta

		var hit_info := _plane_hit_on_segment(prev, next)
		if not hit_info.is_empty():
			var plane: EnemyAircraft = hit_info["plane"]
			var hit_point: Vector3 = hit_info["point"]
			var res := plane.apply_hit(hit_point)
			if bool(res.get("hit", false)):
				var is_core: bool = str(res.get("zone", "")) == "core"
				fx.spawn_flash(hit_point, 0.44 if is_core else 0.26, Color.html("#ffaa48"))
				Sfx.play_hit(hit_point)
			_deactivate(entry)
			continue

		query.from = prev
		query.to = next
		query.collision_mask = 1
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			fx.spawn_ground_bullet_impact(hit["position"], hit["normal"], 0.9)
			if _shots % 3 == 0:
				Sfx.play_ground_impact(hit["position"], false)
			_deactivate(entry)
			continue

		mesh.global_position = next
		if float(entry["life"]) <= 0.0:
			_deactivate(entry)


func _plane_hit_on_segment(from: Vector3, to: Vector3) -> Dictionary:
	var best_plane: EnemyAircraft = null
	var best_point := Vector3.ZERO
	var best_dist := INF
	for plane in planes:
		if not plane.alive or plane.dying:
			continue
		var closest := Geometry3D.get_closest_point_to_segment(plane.global_position, from, to)
		var d := closest.distance_to(plane.global_position)
		if d < PLANE_HIT_RADIUS:
			var from_dist := from.distance_to(closest)
			if from_dist < best_dist:
				best_dist = from_dist
				best_plane = plane
				best_point = closest
	if best_plane == null:
		return {}
	return {"plane": best_plane, "point": best_point}


func _destroy_plane(plane: EnemyAircraft) -> void:
	plane.hit()


func _on_plane_shot_down(pos: Vector3, vel: Vector3, plane: EnemyAircraft) -> void:
	fx.spawn_explosion(pos, 1.25)
	fx.spawn_wreck(pos, plane.global_transform.basis, vel)
	_score += 100
	_kills += 1
	hud.set_stats(_score, _kills)
	Sfx.play_hit(pos)


func _on_enemy_fire(origin: Vector3, forward_dir: Vector3, target_type: String, _distance: float) -> void:
	Sfx.play_enemy_shot(origin)
	var axis_dir := forward_dir.normalized()
	for burst in 3:
		var entry := _find_free(_enemy_bullets)
		if entry.is_empty():
			return
		var spread := Vector3(
			randf_range(-0.022, 0.022),
			randf_range(-0.022, 0.022),
			randf_range(-0.022, 0.022)
		)
		var dir := (axis_dir + spread).normalized()
		var mesh: MeshInstance3D = entry["mesh"]
		mesh.visible = true
		mesh.global_position = origin + axis_dir * (float(burst) * 1.1)
		mesh.look_at(mesh.global_position + dir, Vector3.UP)
		entry["vel"] = dir * ENEMY_BULLET_SPEED
		entry["life"] = 1.9
		entry["target"] = Vector3.ZERO
		entry["target_type"] = target_type


func _update_enemy_bullets(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()

	for entry in _enemy_bullets:
		if float(entry["life"]) <= 0.0:
			continue
		entry["life"] = float(entry["life"]) - delta
		var mesh: MeshInstance3D = entry["mesh"]
		var prev := mesh.global_position
		var next := prev + (entry["vel"] as Vector3) * delta

		if player.alive and player.active:
			var chest := player.global_position + Vector3(0.0, 0.95, 0.0)
			var closest_p := Geometry3D.get_closest_point_to_segment(chest, prev, next)
			if closest_p.distance_to(chest) < 1.15:
				player.take_damage(randf_range(8.5, 12.5))
				hud.flash_damage()
				Sfx.play_player_hurt(closest_p)
				fx.spawn_flash(closest_p, 0.35, Color.html("#ff5528"))
				_deactivate(entry)
				continue

		if not gun.repairing:
			var gun_center := Vector3(0.0, 1.35, 0.0)
			var closest_g := Geometry3D.get_closest_point_to_segment(gun_center, prev, next)
			if closest_g.distance_to(gun_center) < 2.15:
				gun.apply_damage(randf_range(4.5, 7.5))
				gun.add_shake(0.24)
				fx.spawn_sparks(closest_g, 8, 0.32, Color.html("#ffcf7a"))
				Sfx.play_metal_ricochet(closest_g)
				_deactivate(entry)
				continue

		if helicopter != null:
			var heli_center: Vector3 = helicopter.global_position + Vector3(0.0, 0.5, 0.0)
			var closest_h := Geometry3D.get_closest_point_to_segment(heli_center, prev, next)
			if closest_h.distance_to(heli_center) < float(helicopter.HIT_RADIUS):
				if helicopter.piloted:
					helicopter.apply_damage(randf_range(5.0, 9.0))
				fx.spawn_sparks(closest_h, 8, 0.32, Color.html("#ffcf7a"))
				Sfx.play_metal_ricochet(closest_h)
				_deactivate(entry)
				continue

		if tank != null:
			var tank_center: Vector3 = tank.global_position + Vector3(0.0, 1.6, 0.0)
			var closest_t := Geometry3D.get_closest_point_to_segment(tank_center, prev, next)
			if closest_t.distance_to(tank_center) < float(tank.HIT_RADIUS):
				if tank.piloted:
					tank.apply_damage(randf_range(6.0, 10.0))
				fx.spawn_sparks(closest_t, 9, 0.34, Color.html("#ffcf7a"))
				Sfx.play_metal_ricochet(closest_t)
				_deactivate(entry)
				continue

		query.from = prev
		query.to = next
		query.collision_mask = 1
		var hit := space.intersect_ray(query)

		if not hit.is_empty():
			_enemy_impact(hit["position"], hit["normal"], entry)
			_deactivate(entry)
			continue

		if float(entry["life"]) <= 0.0:
			_deactivate(entry)
			continue

		mesh.global_position = next


func _enemy_impact(point: Vector3, normal: Vector3, _entry: Dictionary) -> void:
	fx.spawn_ground_bullet_impact(point, normal, 1.05)

	var listener_pos := player.global_position if (player.alive and player.active) else Vector3.ZERO
	var near_impact := point.distance_to(listener_pos) < 24.0
	Sfx.play_ground_impact(point, near_impact)

	if player.alive and player.active:
		var chest := player.global_position + Vector3(0.0, 0.85, 0.0)
		if point.distance_to(chest) < 3.6:
			player.take_damage(randf_range(3.5, 6.0))
			hud.flash_damage()
			Sfx.play_player_hurt(point)
			return

	var flat := Vector2(point.x, point.z).length()
	if flat < 24.0:
		gun.add_shake(0.12)
		if flat < 3.8 and point.y < 3.0 and not gun.repairing:
			gun.apply_damage(randf_range(3.2, 5.5))
			Sfx.play_metal_ricochet(point)


func _on_gun_health(value: float) -> void:
	if hud != null:
		hud.set_gun_health(value)


func _on_gun_heat(value: float, overheated: bool) -> void:
	if hud != null:
		hud.set_heat(value, overheated)


func _on_gun_repair(active: bool, progress: float) -> void:
	if hud == null:
		return
	if active:
		hud.set_persistent_warning("در حال تعمیر ضدهوایی… " + hud._fa(str(roundi(progress * 100.0))) + "٪")
		hud.set_action_progress(true, "در حال تعمیر ضدهوایی…", progress, Color.html("#ff9d3d"))
	else:
		hud.set_persistent_warning("")
		hud.set_action_progress(false)
		if _repair_standing:
			_repair_standing = false
			player.get_rig().set_tool("")
			player.set_busy(false)
			player.global_position = _repair_exit_pos
			player.velocity = Vector3.ZERO
			if progress >= 0.99:
				Sfx.play_repair_complete()


func _on_mine_build_progressed(progress: float, stage: int) -> void:
	if hud != null:
		hud.set_action_progress(true, "در حال ساخت معدن آهن (مرحله %s از ۵ — Esc/R/E توقف)…" % hud._fa(str(stage)), progress, Color.html("#54e08a"))
		_refresh_mine_hud()


func _on_mine_build_completed() -> void:
	if hud != null:
		hud.set_action_progress(false)
		_refresh_mine_hud()


func _on_animal_hunted(species_name: String, meat: int) -> void:
	if hud != null:
		hud.show_toast("شکار %s  •  %s گوشت" % [species_name, hud.format_number(meat)])
	Sfx.play_click()


func _on_iron_extracted(_total_iron: int) -> void:
	var before: int = _iron
	_iron = mini(_iron + 1, BACKPACK_IRON_MAX)
	if _iron > before and net_sync != null and net_sync.is_client() and mine_system != null:
		net_sync.request_harvest("iron", 1, mine_system.get_mine_position())
	if hud != null:
		hud.set_resources(_wood, _iron, _stone)
	if _iron >= BACKPACK_IRON_MAX:
		if mine_system != null and mine_system.working:
			mine_system.toggle_working()
		if hud != null:
			hud.show_toast("کوله پشتی پر است — باید بار فعلی را خالی کنی")


func _on_mine_extract_progressed(progress: float) -> void:
	if hud != null and mine_system != null and mine_system.working:
		hud.set_action_progress(true, "استخراج آهن از معدن (E خروج)…", progress, Color.html("#8ca6d9"))
	elif hud != null and not _chopping and not gun.repairing and not _building_mine:
		hud.set_action_progress(false)


func _on_gun_destroyed() -> void:
	if hud != null:
		hud.set_persistent_warning("ضدهوایی از کار افتاد — کلید R برای تعمیر")
	if gun.mounted:
		gun.set_mounted(false)
		gun.set_camera_active(false)
		player.set_mounted(false)
		player.global_position = _player_mount_transform.origin
		player.set_active(true)
		player.set_camera_current(true)
		hud.set_crosshair(false)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_player_health(value: float) -> void:
	if hud != null:
		hud.set_player_health(value)


func _on_player_died() -> void:
	state = State.GAMEOVER
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.set_crosshair(false)
	hud.set_prompt("")
	hud.show_game_over(_score, _kills)
	if _in_mine and mine_system != null:
		mine_system.set_mining_camera_active(false)
	if gun.mounted:
		gun.set_camera_active(false)
	if _is_piloting_heli():
		helicopter.set_piloted(false)
	if _is_tanking():
		tank.set_piloted(false)
