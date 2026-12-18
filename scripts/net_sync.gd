class_name NetSync
extends Node
## 2-player LAN co-op replication. The host is authoritative for shared
## economy/buildings/NPCs; the client sends intents and applies snapshots.
## Movement and helicopter piloting are owned by the acting peer.
## See docs/MULTIPLAYER.md for the full contract and limitations.

signal session_lost(reason: String)

const RemoteSoldierScript := preload("res://scripts/remote_soldier.gd")
const ColdStorageScript := preload("res://scripts/cold_storage.gd")
const MP_SPAWN_B := Vector3(-26.0, 0.0, 22.0) # joiner spawns west of camp, away from pad/gun
const TRANSFORM_INTERVAL := 0.066
const NPC_INTERVAL := 0.1
const SNAPSHOT_INTERVAL := 0.5
const POLL_INTERVAL := 0.2

var _main
var _session: NetSession
var _active: bool = false
var _is_host: bool = false
var _remote_peer: int = 0
var _remote: RemoteSoldier = null
var _transform_timer: float = 0.0
var _npc_timer: float = 0.0
var _snapshot_timer: float = 0.0
var _poll_timer: float = 0.0
var _p2_backpack: Array[int] = [0, 0, 0] # host-side joiner backpack (wood/iron/stone)
var _last_snapshot_json: String = ""
var _hammer_client := {"mine": false, "stone": false, "warehouse": false}
var _heli_pilot_peer: int = 0
var _heli_was_sending: bool = false
var _heli_target := {}
var _tank_pilot_peer: int = 0
var _tank_was_sending: bool = false
var _tank_target := {}
var _npc_frozen: bool = false
var _prev_states := {}
var _prev_base_built: bool = false
var _prev_wall_count: int = 0
var _prev_hammer := {"mine": false, "stone": false, "warehouse": false}
var _castle_system = null
var _castle_mode: bool = false
var _host_site_id: int = 0
var _client_site_id: int = 0
const HOST_CASTLE_COLOR := Color(0.72, 0.16, 0.13)
const CLIENT_CASTLE_COLOR := Color(0.16, 0.36, 0.74)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


func setup(main_ref, session_ref: NetSession) -> void:
	_main = main_ref
	_session = session_ref
	_session.session_started.connect(_on_session_started)
	_session.peer_joined.connect(_on_peer_joined)
	_session.peer_left.connect(_on_peer_left)
	_session.session_ended.connect(_on_session_ended)
	_session.connection_failed.connect(_on_connection_failed)


func set_castle_system(cs) -> void:
	_castle_system = cs


func is_castle_lan_mode() -> bool:
	return _castle_mode and _active


func is_active() -> bool:
	return _active


func is_host() -> bool:
	return _active and _is_host


func is_client() -> bool:
	return _active and not _is_host


func has_remote_player() -> bool:
	return _remote != null and is_instance_valid(_remote)


func get_remote_soldier() -> RemoteSoldier:
	return _remote


func get_p2_backpack() -> Array:
	return _p2_backpack.duplicate()


func _on_session_started(host_session: bool) -> void:
	_active = true
	_is_host = host_session
	_remote_peer = 1 if not host_session else 0
	_p2_backpack = [0, 0, 0]
	_last_snapshot_json = ""
	_prev_states.clear()
	_prev_base_built = _main != null and _main.base_system != null and bool(_main.base_system.built)
	_prev_wall_count = _main.wall_system.projects.size() if _main != null and _main.wall_system != null else 0
	_castle_mode = false
	_host_site_id = 0
	_client_site_id = 0
	var site_id: int = 0
	if _session != null:
		site_id = int(_session.local_site_id)
	if site_id >= 1 and site_id <= 5 and _castle_system != null and _main != null:
		_castle_mode = true
	if host_session:
		if _castle_mode:
			_host_site_id = site_id
			_setup_host_castle_and_spawn()
	else:
		_freeze_local_enemies()
		if _castle_mode:
			rpc_register_castle_site.rpc_id(1, site_id)
			if _main != null and _main.hud != null:
				_main.hud.show_toast("به بازی LAN وصل شدید — در حال ساخت قلعه‌گاه شما…")
		elif _main != null and _main.hud != null:
			_main.hud.show_toast("به بازی شبکه وصل شدید — در حال ورود به نقشه…")


func _setup_host_castle_and_spawn() -> void:
	if _main == null or _castle_system == null:
		return
	_castle_system.build_default_castle(_host_site_id, multiplayer.get_unique_id(), "میزبان", HOST_CASTLE_COLOR)
	_move_player_to_castle_site(_host_site_id)
	if _main.hud != null:
		var site: Dictionary = _castle_system.get_site(_host_site_id)
		_main.hud.show_toast("قلعه‌ی میزبان در %s ساخته شد — در انتظار بازیکن دوم" % String(site.get("name", "قلعه‌گاه")))


func _move_player_to_castle_site(site_id: int) -> void:
	if _main == null or _main.player == null or _castle_system == null:
		return
	var spawn_pos: Vector3 = _castle_system.get_spawn_position(site_id)
	_main.player.global_position = spawn_pos
	_main.player.velocity = Vector3.ZERO
	_main.player._cam_initialized = false
	var center: Vector3 = _castle_system.get_castle_center(site_id)
	if _main.player.has_method("face_toward"):
		_main.player.face_toward(center)


func _on_peer_joined(peer_id: int) -> void:
	if not _is_host:
		return
	_remote_peer = peer_id
	if _castle_mode:
		# Wait for the joiner's selected castle site ID, then assign a free one.
		_snapshot_timer = 0.0
		if _main != null and _main.hud != null:
			_main.hud.show_toast("بازیکن دوم متصل شد — در حال ارسال قلعه‌گاه…")
		return
	_spawn_remote(peer_id, _joiner_spawn_position())
	rpc_client_spawn.rpc_id(peer_id, _joiner_spawn_position())
	_snapshot_timer = 0.0
	if _main != null and _main.hud != null:
		_main.hud.show_toast("بازیکن دوم به بازی پیوست")


func _on_peer_left(peer_id: int) -> void:
	if has_remote_player() and _remote.remote_peer_id == peer_id:
		_remote.queue_free()
		_remote = null
	if _castle_mode and _client_site_id > 0 and _castle_system != null:
		_castle_system.remove_owner(peer_id)
		_client_site_id = 0
	if _heli_pilot_peer == peer_id:
		_heli_pilot_peer = 0
		if _main != null and _main.helicopter != null:
			_main.helicopter.clear_sync()
	if _tank_pilot_peer == peer_id:
		_tank_pilot_peer = 0
		if _main != null and _main.tank != null:
			_main.tank.clear_sync()
	if _main != null and _main.hud != null:
		_main.hud.show_toast("بازیکن دوم از بازی خارج شد")


func _on_session_ended() -> void:
	_active = false
	_is_host = false
	_remote_peer = 0
	_heli_pilot_peer = 0
	_tank_pilot_peer = 0
	_hammer_client = {"mine": false, "stone": false, "warehouse": false}
	if _castle_mode and _castle_system != null:
		_castle_system.clear_all()
	_castle_mode = false
	_host_site_id = 0
	_client_site_id = 0
	if has_remote_player():
		_remote.queue_free()
		_remote = null
	if _main != null and _main.helicopter != null:
		_main.helicopter.clear_sync()
	if _main != null and _main.tank != null:
		_main.tank.clear_sync()
	_unfreeze_local_npcs()
	_thaw_local_enemies()


func _on_connection_failed(reason: String) -> void:
	session_lost.emit(reason)


func _joiner_spawn_position() -> Vector3:
	var pos := MP_SPAWN_B
	if _main != null and _main.world != null:
		pos.y = _main.world.height_at(pos.x, pos.z) + 0.3
	return pos


func _spawn_remote(peer_id: int, at_pos: Vector3) -> void:
	if has_remote_player():
		_remote.queue_free()
	_remote = RemoteSoldierScript.new()
	_remote.name = "RemotePlayer%d" % peer_id
	_remote.remote_peer_id = peer_id
	_main.add_child(_remote)
	_remote.global_position = at_pos
	_remote.set_replicated_state(at_pos, PI, 0.0, RemoteSoldier.MOUNTED_FOOT)


func _freeze_local_enemies() -> void:
	if _main == null:
		return
	for plane in _main.planes:
		plane.visible = false
		plane.set_physics_process(false)
		plane.set_process(false)


func _thaw_local_enemies() -> void:
	if _main == null:
		return
	for plane in _main.planes:
		if bool(plane.alive):
			plane.visible = true
			plane.set_physics_process(true)
			plane.set_process(true)


func _unfreeze_local_npcs() -> void:
	if _main == null or not _npc_frozen:
		return
	_npc_frozen = false
	for npc in _main.base_system.get_villagers():
		if is_instance_valid(npc):
			npc.set_physics_process(true)
			npc.set_process(true)


# ---------------------------------------------------------------- RPCs: LAN castles

func _choose_client_site(requested: int) -> int:
	if requested >= 1 and requested <= 5 and requested != _host_site_id and _castle_system != null and not _castle_system.is_occupied(requested):
		return requested
	for id in range(1, 6):
		if id != _host_site_id and (_castle_system == null or not _castle_system.is_occupied(id)):
			return id
	return clampi(requested, 1, 5)


@rpc("any_peer", "call_remote", "reliable")
func rpc_register_castle_site(site_id: int) -> void:
	if not _is_host or not _castle_mode or _main == null or _castle_system == null:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		return
	_remote_peer = sender
	var chosen := _choose_client_site(site_id)
	_client_site_id = chosen
	_castle_system.build_default_castle(chosen, sender, "بازیکن ۲", CLIENT_CASTLE_COLOR)
	var client_spawn: Vector3 = _castle_system.get_spawn_position(chosen)
	_spawn_remote(sender, client_spawn)
	rpc_client_spawn.rpc_id(sender, client_spawn)
	rpc_castle_setup.rpc_id(sender, _host_site_id, chosen)
	_snapshot_timer = 0.0
	if _main.hud != null:
		var site: Dictionary = _castle_system.get_site(chosen)
		_main.hud.show_toast("بازیکن دوم در %s مستقر شد" % String(site.get("name", "قلعه‌گاه")))


@rpc("authority", "call_remote", "reliable")
func rpc_castle_setup(host_site: int, client_site: int) -> void:
	if _main == null or _castle_system == null:
		return
	_host_site_id = host_site
	_client_site_id = client_site
	_castle_system.build_default_castle(host_site, 1, "میزبان", HOST_CASTLE_COLOR)
	_castle_system.build_default_castle(client_site, multiplayer.get_unique_id(), "بازیکن ۲", CLIENT_CASTLE_COLOR)
	_move_player_to_castle_site(client_site)
	if _main.hud != null:
		var site: Dictionary = _castle_system.get_site(client_site)
		_main.hud.show_toast("قلعه‌ی شما در %s ساخته شد" % String(site.get("name", "قلعه‌گاه")))


# ---------------------------------------------------------------- RPCs: join

@rpc("authority", "call_remote", "reliable")
func rpc_client_spawn(spawn_pos: Vector3) -> void:
	if _main == null or _main.player == null:
		return
	_main.player.global_position = spawn_pos
	_main.player.velocity = Vector3.ZERO
	_main.player._cam_initialized = false
	if _main.hud != null:
		_main.hud.show_toast("شما به‌عنوان بازیکن دوم وارد نقشه شدید")


# ----------------------------------------------------------- RPCs: transforms

@rpc("any_peer", "call_remote", "unreliable")
func rpc_transform(pos: Vector3, rig_yaw: float, speed: float, kind: int, bw: int, bi: int, bs: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0 or _main == null:
		return
	if not has_remote_player() or _remote.remote_peer_id != sender:
		_spawn_remote(sender, pos)
	_remote.set_replicated_state(pos, rig_yaw, speed, kind)
	if _is_host and sender == _remote_peer:
		_p2_backpack = [clampi(bw, 0, 90), clampi(bi, 0, 10), clampi(bs, 0, 20)]


func _send_local_transform() -> void:
	if _main == null or _main.player == null or _remote_peer == 0:
		return
	var player = _main.player
	var kind := RemoteSoldier.MOUNTED_FOOT
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	if _main._is_piloting_heli():
		kind = RemoteSoldier.MOUNTED_HELI
		speed = _main.helicopter.get_horizontal_speed()
	elif _main._is_tanking():
		kind = RemoteSoldier.MOUNTED_TANK
		speed = absf(_main.tank.get_speed())
	elif _main.gun.mounted:
		kind = RemoteSoldier.MOUNTED_GUN
	var rig_yaw: float = player.get_rig().rotation.y if player.get_rig() != null else 0.0
	rpc_transform.rpc_id(
		_remote_peer,
		player.global_position, rig_yaw, speed, kind,
		int(_main._wood), int(_main._iron), int(_main._stone)
	)


# -------------------------------------------------------------- RPCs: helicopter

func notify_heli_pilot_changed() -> void:
	if not _active or _remote_peer == 0 or _main == null:
		return
	var pilot_id := 0
	if _main._is_piloting_heli() or (_main.helicopter != null and _main.helicopter.is_pilotless_falling()):
		pilot_id = multiplayer.get_unique_id()
	rpc_heli_pilot.rpc_id(_remote_peer, pilot_id)


@rpc("any_peer", "call_remote", "reliable")
func rpc_heli_pilot(pilot_id: int) -> void:
	_heli_pilot_peer = pilot_id
	if pilot_id == 0 and _main != null and _main.helicopter != null:
		_main.helicopter.clear_sync()


@rpc("any_peer", "call_remote", "unreliable")
func rpc_heli_state(pos: Vector3, yaw_value: float, spool: float, health_value: float, crashed_value: bool) -> void:
	_heli_target = {"pos": pos, "yaw": yaw_value, "spool": spool, "health": health_value, "crashed": crashed_value}


func _heli_is_sender() -> bool:
	return _main != null and _main.helicopter != null and (_main._is_piloting_heli() or _main.helicopter.is_pilotless_falling())


func _send_heli_state() -> void:
	if _remote_peer == 0 or _main == null or _main.helicopter == null:
		return
	var sending := _heli_is_sender()
	if _heli_was_sending and not sending:
		rpc_heli_pilot.rpc_id(_remote_peer, 0)
	_heli_was_sending = sending
	if not sending:
		return
	var heli = _main.helicopter
	rpc_heli_state.rpc_id(
		_remote_peer, heli.global_position, heli._yaw,
		heli.rotor_speed, heli.health, heli.crashed
	)


func _apply_heli_sync(delta: float) -> void:
	if _heli_target.is_empty() or _main == null or _main.helicopter == null:
		return
	var my_id := multiplayer.get_unique_id()
	if _heli_pilot_peer == 0 or _heli_pilot_peer == my_id:
		return
	var heli = _main.helicopter
	var target_pos: Vector3 = _heli_target["pos"]
	var blend := 1.0 - exp(-10.0 * delta)
	var new_pos: Vector3 = heli.global_position.lerp(target_pos, blend)
	var new_yaw := lerp_angle(heli.rotation.y, float(_heli_target["yaw"]), blend)
	heli.set_synced_state(new_pos, new_yaw, float(_heli_target["spool"]), float(_heli_target["health"]), bool(_heli_target["crashed"]))


# ---------------------------------------------------------------- RPCs: tank

func notify_tank_pilot_changed() -> void:
	if not _active or _remote_peer == 0 or _main == null:
		return
	var pilot_id := 0
	if _main._is_tanking():
		pilot_id = multiplayer.get_unique_id()
	rpc_tank_pilot.rpc_id(_remote_peer, pilot_id)


@rpc("any_peer", "call_remote", "reliable")
func rpc_tank_pilot(pilot_id: int) -> void:
	_tank_pilot_peer = pilot_id
	if pilot_id == 0 and _main != null and _main.tank != null:
		_main.tank.clear_sync()


@rpc("any_peer", "call_remote", "unreliable")
func rpc_tank_state(pos: Vector3, yaw_value: float, turret_value: float, elev_value: float, health_value: float, crashed_value: bool) -> void:
	_tank_target = {
		"pos": pos, "yaw": yaw_value, "turret": turret_value,
		"elev": elev_value, "health": health_value, "crashed": crashed_value,
	}


func _send_tank_state() -> void:
	if _remote_peer == 0 or _main == null or _main.tank == null:
		return
	var sending: bool = _main._is_tanking()
	if _tank_was_sending and not sending:
		rpc_tank_pilot.rpc_id(_remote_peer, 0)
	_tank_was_sending = sending
	if not sending:
		return
	var tank = _main.tank
	rpc_tank_state.rpc_id(
		_remote_peer, tank.global_position, tank._yaw, tank._turret_yaw,
		tank._gun_elev, tank.health, tank.crashed
	)


func _apply_tank_sync(delta: float) -> void:
	if _tank_target.is_empty() or _main == null or _main.tank == null:
		return
	var my_id := multiplayer.get_unique_id()
	if _tank_pilot_peer == 0 or _tank_pilot_peer == my_id:
		return
	var tank = _main.tank
	var target_pos: Vector3 = _tank_target["pos"]
	var blend := 1.0 - exp(-10.0 * delta)
	var new_pos: Vector3 = tank.global_position.lerp(target_pos, blend)
	var new_yaw := lerp_angle(tank.rotation.y, float(_tank_target["yaw"]), blend)
	tank.set_synced_state(
		new_pos, new_yaw, float(_tank_target["turret"]), float(_tank_target["elev"]),
		float(_tank_target["health"]), bool(_tank_target["crashed"])
	)


# ---------------------------------------------------------------- RPCs: NPCs

@rpc("authority", "call_remote", "unreliable")
func rpc_npc_states(states: Array) -> void:
	if _main == null or _main.base_system == null:
		return
	var villagers: Array = _main.base_system.get_villagers()
	if not _npc_frozen and not villagers.is_empty():
		_npc_frozen = true
		for npc in villagers:
			if is_instance_valid(npc):
				npc.set_physics_process(false)
				npc.set_process(false)
	for i in mini(states.size(), villagers.size()):
		var npc = villagers[i]
		if not is_instance_valid(npc):
			continue
		var entry: Array = states[i]
		npc.global_position = entry[0] as Vector3
		npc.rotation.y = float(entry[1])
		npc.carry_type = int(entry[3])
		npc.carry_amount = int(entry[4])
		if npc._backpack != null:
			npc._backpack.set_carry(int(entry[3]), int(entry[4]))
		if npc._anim != null:
			var speed := float(entry[2])
			var clip := "Man_Idle"
			if speed > 3.0:
				clip = "Man_Run"
			elif speed > 0.3:
				clip = "Man_Walk"
			if npc._anim.current_animation != clip and npc._anim.has_animation(clip):
				npc._anim.play(clip, 0.18)


func request_npc_command(npc_index: int, command: String) -> bool:
	if not is_client() or _remote_peer == 0:
		return false
	rpc_npc_command.rpc_id(1, npc_index, command)
	return true


@rpc("any_peer", "call_remote", "reliable")
func rpc_npc_command(npc_index: int, command: String) -> void:
	if not _is_host or _main == null or _main.base_system == null:
		return
	var villagers: Array = _main.base_system.get_villagers()
	if npc_index < 0 or npc_index >= villagers.size():
		return
	var npc = villagers[npc_index]
	if not is_instance_valid(npc):
		return
	match command:
		"wood":
			npc.command_wood()
		"iron":
			npc.command_iron()
		"stone":
			npc.command_stone()
		"hunt":
			npc.command_hunt()
		"return":
			npc.command_return()
		"inside":
			npc.command_inside(false)


func _send_npc_states() -> void:
	if not _is_host or _main == null or _main.base_system == null or _remote_peer == 0:
		return
	var states: Array = []
	for npc in _main.base_system.get_villagers():
		if not is_instance_valid(npc):
			continue
		var speed := Vector2(0, 0)
		if npc.has_method("get_velocity"):
			var v: Vector3 = npc.get_velocity()
			speed = Vector2(v.x, v.z)
		states.append([npc.global_position, npc.rotation.y, speed.length(), int(npc.carry_type), int(npc.carry_amount)])
	if not states.is_empty():
		rpc_npc_states.rpc_id(_remote_peer, states)


# ------------------------------------------------------- RPCs: economy intents

func request_deposit(warehouse_index: int, wood: int, iron: int, stone: int) -> void:
	if is_client():
		rpc_intent_deposit.rpc_id(1, warehouse_index, wood, iron, stone)


@rpc("any_peer", "call_remote", "reliable")
func rpc_intent_deposit(warehouse_index: int, wood: int, iron: int, stone: int) -> void:
	if not _is_host or _main == null:
		return
	var at_pos: Vector3 = _main.player.global_position
	if has_remote_player():
		at_pos = _remote.global_position
	var index: int = warehouse_index
	if index < 0 or index >= _main.warehouse_system.get_count():
		index = _main.warehouse_system.find_near_warehouse(at_pos, 40.0)
	if index < 0:
		return
	# The payload amounts are authoritative for what the joiner just deposited
	# locally; they can race ahead of the last transform packet that carried
	# the same backpack counts, so never deposit more than the joiner holds.
	var amounts := [wood, iron, stone]
	for type_idx in 3:
		_p2_backpack[type_idx] = maxi(_p2_backpack[type_idx], amounts[type_idx])
	var accepted: Array[int] = [0, 0, 0]
	for type_idx in 3:
		if _p2_backpack[type_idx] > 0:
			accepted[type_idx] = _main.warehouse_system.deposit_resource(index, type_idx, _p2_backpack[type_idx])
			_p2_backpack[type_idx] -= accepted[type_idx]
	if accepted[0] + accepted[1] + accepted[2] > 0:
		Sfx.play_clank(_main.warehouse_system.get_warehouse_position(index))
	_snapshot_timer = 0.0


func request_harvest(kind: String, amount: int, at_pos: Vector3) -> void:
	if is_client():
		rpc_intent_harvest.rpc_id(1, kind, amount, at_pos)


@rpc("any_peer", "call_remote", "reliable")
func rpc_intent_harvest(kind: String, amount: int, at_pos: Vector3) -> void:
	if not _is_host or _main == null:
		return
	match kind:
		"wood":
			var tree: Dictionary = _main.world.find_nearest_standing_tree(at_pos, 7.0)
			if not tree.is_empty():
				_main.world.topple_tree(tree, at_pos)
			_p2_backpack[0] = mini(90, _p2_backpack[0] + maxi(amount, 0))
		"iron":
			_p2_backpack[1] = mini(10, _p2_backpack[1] + maxi(amount, 0))
		"stone":
			_p2_backpack[2] = mini(20, _p2_backpack[2] + maxi(amount, 0))
	_snapshot_timer = 0.0


func request_shop(action: String, type_idx: int, amount: int) -> void:
	if is_client():
		rpc_intent_shop.rpc_id(1, action, type_idx, amount)


@rpc("any_peer", "call_remote", "reliable")
func rpc_intent_shop(action: String, type_idx: int, amount: int) -> void:
	if not _is_host or _main == null or type_idx < 0 or type_idx > 2:
		return
	if action == "sell":
		_main.sell_stored_resource(type_idx, amount)
	elif action == "buy":
		var price: int = _main.get_buy_price(type_idx)
		var caps := [90, 10, 20]
		var space: int = int(caps[type_idx]) - _p2_backpack[type_idx]
		var qty: int = mini(mini(maxi(amount, 0), space), _main._money / maxi(price, 1))
		if qty > 0 and price > 0:
			_main._money -= qty * price
			_p2_backpack[type_idx] += qty
			_main.hud.set_money(_main._money)
	_snapshot_timer = 0.0


# ---------------------------------------------------------- RPCs: build placed

@rpc("any_peer", "call_remote", "reliable")
func rpc_place_building(kind: String, pos: Vector3, rot_y: float) -> void:
	if not _is_host or _main == null:
		return
	match kind:
		"warehouse":
			_host_place_warehouse(pos, rot_y)
		"iron_mine":
			_host_place_mine(pos, rot_y)
		"stone_mine":
			_host_place_stone_mine(pos, rot_y)
		"cold_storage":
			_host_place_cold_storage(pos, rot_y)
		"base":
			_main.build_base()
	_snapshot_timer = 0.0


@rpc("any_peer", "call_remote", "reliable")
func rpc_wall_placed(start_pos: Vector3, end_pos: Vector3, tier: int) -> void:
	if not _is_host or _main == null or _main.wall_system == null:
		return
	_main.wall_system.start_placing(clampi(tier, 0, 2))
	_main.wall_system.handle_click(start_pos)
	_main.wall_system.handle_click(end_pos)
	if _main.wall_system.plan_state == 2: # CONFIRM
		_main.wall_system.handle_click(end_pos)
	_snapshot_timer = 0.0


@rpc("any_peer", "call_remote", "reliable")
func rpc_hammer(kind: String, active: bool) -> void:
	if not _is_host:
		return
	_hammer_client[kind] = active


func _host_place_warehouse(pos: Vector3, rot_y: float) -> void:
	var ws = _main.warehouse_system
	if ws.state != 0: # IDLE
		return
	ws.start_placing()
	ws.update_preview_at(pos.x, pos.z, rot_y)
	if ws.placement_valid:
		ws.confirm_placement()


func _host_place_mine(pos: Vector3, rot_y: float) -> void:
	var mine = _main.mine_system
	if int(mine.state) != 0: # PLOT
		return
	var fwd := Vector3(-sin(rot_y), 0.0, -cos(rot_y))
	mine.start_placing()
	mine.update_preview(pos - fwd * 7.5, fwd)
	if mine.placement_valid and mine.confirm_placement(_main.get_total_wood()):
		_main._spend_wood(80)


func _host_place_stone_mine(pos: Vector3, rot_y: float) -> void:
	var stone = _main.stone_mine_system
	if int(stone.state) != 0: # PLOT
		return
	var fwd := Vector3(-sin(rot_y), 0.0, -cos(rot_y))
	stone.avoid_positions.clear()
	stone.avoid_positions.append(_main.base_system.get_site_position())
	if _main.mine_system.state == 4: # BUILT
		stone.avoid_positions.append(_main.mine_system.get_mine_position())
	for i in _main.warehouse_system.get_count():
		stone.avoid_positions.append(_main.warehouse_system.get_warehouse_position(i))
	stone.start_placing()
	stone.update_preview(pos - fwd * 8.5, fwd)
	if stone.placement_valid and stone.confirm_placement(_main.get_total_wood(), _main.get_total_iron(), _main._money):
		_main._spend_stone_mine_cost()


func _host_place_cold_storage(pos: Vector3, rot_y: float) -> void:
	var cold = _main.cold_storage
	if cold == null or cold.is_built():
		return
	var fwd := Vector3(sin(rot_y), 0.0, cos(rot_y))
	if not cold.start_placing():
		return
	cold.update_preview(pos - fwd * float(ColdStorageScript.PLACE_AHEAD), fwd)
	if cold.placement_valid and cold.confirm_placement():
		_main._spend_wood(100)
		_main._money -= 1_000_000
		_main.hud.set_money(_main._money)
		_main.hud.set_resources(_main._wood, _main._iron, _main._stone)


# ------------------------------------------------------------- snapshot (host)

func _build_snapshot() -> Dictionary:
	return {
		"money": int(_main._money),
		"p1": [int(_main._wood), int(_main._iron), int(_main._stone)],
		"p2": _p2_backpack.duplicate(),
		"warehouses": _main.warehouse_system.get_save_data(),
		"mine": _main.mine_system.get_save_data(),
		"stone_mine": _main.stone_mine_system.get_save_data(),
		"cold": _main.cold_storage.get_save_data() if _main.cold_storage != null else {},
		"base": _main.base_system.get_save_data(),
		"walls": _main.wall_system.get_save_data(),
		"gun_health": _main.gun.health,
	}


@rpc("authority", "call_remote", "reliable")
func rpc_resource_snapshot(data: Dictionary) -> void:
	if _main == null:
		return
	_main._money = int(data.get("money", _main._money))
	var p2: Array = data.get("p2", [])
	if p2.size() >= 3:
		_main._wood = clampi(int(p2[0]), 0, 90)
		_main._iron = clampi(int(p2[1]), 0, 10)
		_main._stone = clampi(int(p2[2]), 0, 20)
		_main.hud.set_resources(_main._wood, _main._iron, _main._stone)
		_main._sync_carry()
	_main.hud.set_money(_main._money)
	if not _main._building_warehouse and int(_main.warehouse_system.state) != 1: # not PLACING locally
		_main.warehouse_system.restore(data.get("warehouses", []))
		_main.hud.set_warehouse_count(_main.warehouse_system.get_count())
	if not _main._building_mine:
		_main.mine_system.restore(data.get("mine", {}))
	if not _main._building_stone_mine:
		_main.stone_mine_system.restore(data.get("stone_mine", {}))
	if _main.cold_storage != null and _main.cold_storage.state != 1: # not PLACING
		_main.cold_storage.restore(data.get("cold", {}))
	_main.base_system.restore(data.get("base", {}))
	_main.wall_system.restore(data.get("walls", []))
	_main.gun.health = clampf(float(data.get("gun_health", _main.gun.health)), 0.0, 100.0)
	_main._refresh_resource_totals()
	_main.hud.refresh_laptop()


func _send_snapshot(force: bool = false) -> void:
	if not _is_host or _remote_peer == 0 or _main == null:
		return
	var snap := _build_snapshot()
	var json := JSON.stringify(snap)
	if force or json != _last_snapshot_json:
		_last_snapshot_json = json
		rpc_resource_snapshot.rpc_id(_remote_peer, snap)


# ------------------------------------------------------------------- looping

func _physics_process(delta: float) -> void:
	if not _active or _main == null:
		return
	_transform_timer -= delta
	if _transform_timer <= 0.0:
		_transform_timer = TRANSFORM_INTERVAL
		_send_local_transform()
		_send_heli_state()
		_send_tank_state()
	if _is_host:
		if bool(_hammer_client.get("mine", false)):
			_main.mine_system.advance_build(delta)
		if bool(_hammer_client.get("stone", false)) and _main.stone_mine_system.has_method("advance_build"):
			_main.stone_mine_system.advance_build(delta)
		if bool(_hammer_client.get("warehouse", false)):
			_main.warehouse_system.advance_build(delta)
		_npc_timer -= delta
		if _npc_timer <= 0.0:
			_npc_timer = NPC_INTERVAL
			_send_npc_states()
		_snapshot_timer -= delta
		if _snapshot_timer <= 0.0:
			_snapshot_timer = SNAPSHOT_INTERVAL
			_send_snapshot()
	else:
		_apply_heli_sync(delta)
		_apply_tank_sync(delta)
	_poll_local_builds(delta)


func _poll_local_builds(delta: float) -> void:
	_poll_timer -= delta
	if _poll_timer > 0.0:
		return
	_poll_timer = POLL_INTERVAL
	if _main == null:
		return
	if _is_host:
		return # host actions are authoritative locally; nothing to forward
	# Hammer flags (client -> host advance)
	var hammer_now := {
		"mine": bool(_main._building_mine),
		"stone": bool(_main._building_stone_mine),
		"warehouse": bool(_main._building_warehouse),
	}
	for kind in hammer_now:
		if bool(hammer_now[kind]) != bool(_prev_hammer.get(kind, false)):
			rpc_hammer.rpc_id(1, kind, bool(hammer_now[kind]))
	_prev_hammer = hammer_now
	# Placement transitions captured right after a local confirm.
	if _remote_peer == 0:
		return
	var mine_state: int = int(_main.mine_system.state)
	if mine_state == 2 and int(_prev_states.get("mine", 0)) == 1: # PLACING -> BUILDING
		rpc_place_building.rpc_id(1, "iron_mine", _main.mine_system.get_mine_position(), float(_main.mine_system._ghost.rotation.y))
	_prev_states["mine"] = mine_state
	var stone_state: int = int(_main.stone_mine_system.state)
	if stone_state == 2 and int(_prev_states.get("stone", 0)) == 1:
		rpc_place_building.rpc_id(1, "stone_mine", _main.stone_mine_system.get_mine_position(), float(_main.stone_mine_system._ghost.rotation.y))
	_prev_states["stone"] = stone_state
	var wh_state: int = int(_main.warehouse_system.state)
	if wh_state == 2 and int(_prev_states.get("warehouse", 0)) == 1:
		rpc_place_building.rpc_id(1, "warehouse", _main.warehouse_system.get_site_position(), float(_main.warehouse_system._ghost.rotation.y))
	_prev_states["warehouse"] = wh_state
	if _main.cold_storage != null:
		var cold_state: int = int(_main.cold_storage.state)
		if cold_state == 2 and int(_prev_states.get("cold", 0)) == 1:
			rpc_place_building.rpc_id(1, "cold_storage", _main.cold_storage.site_position, float(_main.cold_storage.site_rotation))
		_prev_states["cold"] = cold_state
	var base_built_now: bool = _main.is_base_built()
	if base_built_now and not _prev_base_built:
		rpc_place_building.rpc_id(1, "base", _main.base_system.get_site_position(), 0.0)
	_prev_base_built = base_built_now
	var wall_count: int = _main.wall_system.projects.size()
	if wall_count > _prev_wall_count and wall_count > 0:
		var project = _main.wall_system.projects[wall_count - 1]
		rpc_wall_placed.rpc_id(1, project.start_pos, project.end_pos, int(project.tier_index))
	_prev_wall_count = wall_count


