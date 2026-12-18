class_name VillagerManager
extends RefCounted
## Owns the base villagers, their seats, idle conversation and base-local routes.

const VillagerNPCScript := preload("res://scripts/villager_npc.gd")
const NpcTaskBoardScript := preload("res://scripts/npc_task_board.gd")
const PLATFORM_TOP := 0.35

var _world: DesertWorld
var _warehouse: WarehouseSystem
var _mine: IronMineSystem
var _stone_mine
var _base
var _house: Node3D
var _animal_manager
var _cold_storage
var _villagers: Array = []
var _seats: Array[Vector3] = []
var _inside_spots: Array[Vector3] = []
var _talk_timer: float = 1.0
var _talk_index: int = -1
var _task_board = NpcTaskBoardScript.new()


func setup(world: DesertWorld, warehouse: WarehouseSystem, mine: IronMineSystem, stone_mine, base, house: Node3D) -> void:
	_world = world
	_warehouse = warehouse
	_mine = mine
	_stone_mine = stone_mine
	_base = base
	_house = house
	_task_board.setup(world, mine, warehouse, stone_mine)


func set_animal_manager(manager) -> void:
	_animal_manager = manager
	for villager in _villagers:
		if is_instance_valid(villager):
			villager.set_animal_manager(manager)


func set_cold_storage(storage) -> void:
	_cold_storage = storage
	for villager in _villagers:
		if is_instance_valid(villager):
			villager.set_cold_storage(storage)


func clear() -> void:
	_reset()
	_house = null


func _reset() -> void:
	_villagers.clear()
	_seats.clear()
	_inside_spots.clear()
	_task_board.reset()


func build() -> void:
	if _house == null:
		return
	var models := [
		"res://models/npc/villager_Male_Casual.glb",
		"res://models/npc/villager_Male_LongSleeve.glb",
		"res://models/npc/villager_Male_Shirt.glb",
		"res://models/npc/villager_Male_Suit.glb",
	]
	var names := ["حسن", "رضا", "علی", "مرتضی"]
	var phrases := [
		"شنیدی؟ کاروان امروز می‌رسد.",
		"آب چاه کم شده؛ صرفه‌جویی کنیم.",
		"این پایگاه تازه ساخته شده است.",
		"جنگنده‌ها دوباره برگشتند...",
	]
	var spots := [
		Vector3(-2.45, PLATFORM_TOP + 0.03, 7.65), Vector3(-2.45, PLATFORM_TOP + 0.03, 9.95),
		Vector3(2.45, PLATFORM_TOP + 0.03, 7.65), Vector3(2.45, PLATFORM_TOP + 0.03, 9.95),
	]
	var inside_spots := [
		Vector3(-3.1, PLATFORM_TOP + 0.03, 2.2), Vector3(-3.1, PLATFORM_TOP + 0.03, -1.0),
		Vector3(2.0, PLATFORM_TOP + 0.03, -2.8), Vector3(3.9, PLATFORM_TOP + 0.03, -2.8),
	]
	_reset()
	for i in 4:
		var villager = VillagerNPCScript.new()
		villager.name = "Villager%d" % (i + 1)
		_house.add_child(villager)
		var yaw := _house.rotation.y + (PI * 0.5 if i < 2 else -PI * 0.5)
		var inside_yaw := atan2(-inside_spots[i].x, -inside_spots[i].z)
		_seats.append(spots[i])
		_inside_spots.append(inside_spots[i])
		var seat_world := _house.to_global(spots[i])
		var inside_world := _house.to_global(inside_spots[i])
		villager.setup(_world, _warehouse, _mine, _stone_mine, _base, i, models[i], seat_world, yaw, names[i], phrases[i], inside_world, inside_yaw)
		villager.set_animal_manager(_animal_manager)
		villager.set_cold_storage(_cold_storage)
		_villagers.append(villager)


func get_villagers() -> Array:
	return _villagers


func tick_talk(delta: float) -> void:
	_talk_timer -= delta
	if _talk_timer > 0.0:
		return
	_talk_timer = 4.3
	var seated: Array[int] = []
	for i in _villagers.size():
		if _villagers[i].is_seated():
			seated.append(i)
	if seated.is_empty():
		_talk_index = -1
		for npc in _villagers:
			npc.set_talking(false)
		return
	_talk_index = seated[(_talk_index + 1) % seated.size()]
	for i in _villagers.size():
		_villagers[i].set_talking(i == _talk_index)


func find_near(pos: Vector3, radius: float = 3.2):
	var best = null
	var best_dist := radius
	for npc in _villagers:
		var d := Vector2(npc.global_position.x - pos.x, npc.global_position.z - pos.z).length()
		if d < best_dist:
			best_dist = d
			best = npc
	return best


func get_exit_route(index: int) -> Array:
	if _house == null or index < 0 or index >= _seats.size():
		return []
	var seat := _seats[index]
	var side := signf(seat.x)
	var lane := (0.45 + 0.45 * float(index % 2)) * side
	var out_x := side * (3.45 + 0.35 * float(index % 2))
	var out := _house.to_global(Vector3(out_x, PLATFORM_TOP + 0.06, seat.z))
	var mid := _house.to_global(Vector3(out_x, PLATFORM_TOP + 0.06, 11.4))
	var front := _house.to_global(Vector3(lane * 1.2, PLATFORM_TOP + 0.06, 13.15))
	var ramp := _house.to_global(Vector3(lane * 0.8, 0.0, 15.8))
	ramp.y = _world.height_at(ramp.x, ramp.z) if _world != null else ramp.y
	return [out, mid, front, ramp]


func get_return_route(index: int) -> Array:
	if _house == null or index < 0 or index >= _seats.size():
		return []
	var route := get_exit_route(index)
	route.reverse()
	route.append(_house.to_global(_seats[index]))
	return route


func get_ground_y(pos: Vector3) -> float:
	if _house == null:
		return _world.height_at(pos.x, pos.z) if _world != null else pos.y
	var local := _house.to_local(pos)
	var patio_y: float = _base.site_position.y + PLATFORM_TOP
	if local.x >= -6.25 and local.x <= 6.25 and local.z >= -4.4 and local.z <= 13.5:
		return patio_y
	if local.z > 13.5 and local.z <= 15.9 and absf(local.x) <= 1.75:
		var t := clampf((local.z - 13.5) / 2.4, 0.0, 1.0)
		var ground := _world.height_at(pos.x, pos.z) if _world != null else pos.y
		return lerpf(patio_y, ground, t)
	var terrain_y := _world.height_at(pos.x, pos.z) if _world != null else pos.y
	if _stone_mine != null and _stone_mine.has_method("get_walk_height"):
		var stone_h: float = _stone_mine.get_walk_height(pos)
		if stone_h > -1e8:
			return maxf(stone_h, terrain_y)
	if _mine != null and _mine.has_method("get_walk_height"):
		var mine_h: float = _mine.get_walk_height(pos)
		if mine_h > -1e8:
			return maxf(mine_h, terrain_y)
	return terrain_y


func get_route_outside(from: Vector3, target: Vector3) -> Array:
	if _house == null:
		return [target]
	var from_local := _house.to_local(from)
	var target_local := _house.to_local(target)
	if from_local.z >= 14.2 and target_local.z >= 14.2:
		return [target]
	var side := 1.0 if target_local.x >= 0.0 else -1.0
	var route: Array = []
	var side_front := _house.to_global(Vector3(side * 8.2, 0.0, 14.8))
	side_front.y = _world.height_at(side_front.x, side_front.z) if _world != null else side_front.y
	route.append(side_front)
	if target_local.z < 4.0:
		var side_mid := _house.to_global(Vector3(side * 8.2, 0.0, 2.0))
		side_mid.y = _world.height_at(side_mid.x, side_mid.z) if _world != null else side_mid.y
		route.append(side_mid)
	if target_local.z < -4.5:
		var side_back := _house.to_global(Vector3(side * 8.2, 0.0, -8.0))
		side_back.y = _world.height_at(side_back.x, side_back.z) if _world != null else side_back.y
		route.append(side_back)
	route.append(target)
	return route


func get_inside_route(index: int, from: Vector3) -> Array:
	if _house == null or index < 0 or index >= _inside_spots.size():
		return []
	var side := signf(_seats[index].x) if index < _seats.size() else 1.0
	var lane := (0.3 + 0.3 * float(index % 2)) * side
	var door_front := _house.to_global(Vector3(lane, PLATFORM_TOP + 0.06, 4.95))
	var door_inside := _house.to_global(Vector3(lane, PLATFORM_TOP + 0.06, 2.85))
	var spot := _house.to_global(_inside_spots[index])
	var from_local := _house.to_local(from)
	var route: Array = []
	var on_patio := from_local.z > -4.4 and from_local.z < 13.5 and absf(from_local.x) < 6.25
	if on_patio or from_local.z >= 13.5:
		route.append(door_front)
	else:
		var patio_front := _house.to_global(Vector3(0.0, 0.0, 15.2))
		patio_front.y = _world.height_at(patio_front.x, patio_front.z) if _world != null else patio_front.y
		route = get_route_outside(from, patio_front)
		route.append(door_front)
	route.append(door_inside)
	route.append(spot)
	return route


func get_inside_exit_route(index: int) -> Array:
	if _house == null or index < 0 or index >= _inside_spots.size():
		return []
	var side := signf(_seats[index].x) if index < _seats.size() else 1.0
	var lane := (0.3 + 0.3 * float(index % 2)) * side
	var door_inside := _house.to_global(Vector3(lane, PLATFORM_TOP + 0.06, 2.85))
	var door_front := _house.to_global(Vector3(lane, PLATFORM_TOP + 0.06, 4.95))
	var ramp := _house.to_global(Vector3(lane * 0.8, 0.0, 15.8))
	ramp.y = _world.height_at(ramp.x, ramp.z) if _world != null else ramp.y
	return [door_inside, door_front, ramp]


func get_inside_to_fire_route(index: int) -> Array:
	if _house == null or index < 0 or index >= _seats.size():
		return []
	var side := signf(_seats[index].x)
	var lane := (0.3 + 0.3 * float(index % 2)) * side
	var door_inside := _house.to_global(Vector3(lane, PLATFORM_TOP + 0.06, 2.85))
	var door_front := _house.to_global(Vector3(lane, PLATFORM_TOP + 0.06, 4.95))
	var seat := _house.to_global(_seats[index])
	return [door_inside, door_front, seat]


func send_all_inside() -> int:
	var count := 0
	for npc in _villagers:
		if npc.command_inside(true):
			count += 1
	return count


func get_inside_count() -> int:
	var count := 0
	for npc in _villagers:
		if npc.is_inside():
			count += 1
	return count


func all_inside() -> bool:
	if _villagers.is_empty():
		return false
	for npc in _villagers:
		if not npc.is_inside():
			return false
	return true


func claim_tree(npc_index: int, from: Vector3) -> Dictionary:
	return _task_board.claim_tree(npc_index, from)


func claim_mine_slot(npc_index: int) -> int:
	return _task_board.claim_mine_slot(npc_index)


func claim_stone_slot(npc_index: int) -> int:
	return _task_board.claim_stone_slot(npc_index)


func claim_warehouse(npc_index: int, type_idx: int, from: Vector3) -> Dictionary:
	return _task_board.claim_warehouse(npc_index, type_idx, from)


func release_claims(npc_index: int) -> void:
	_task_board.release_all(npc_index)


func set_route_cost_provider(provider: Callable) -> void:
	_task_board.set_path_cost_provider(provider)


func get_warehouse_deposit_position(warehouse_index: int, slot: int) -> Vector3:
	return _task_board.get_warehouse_deposit_position(warehouse_index, slot)


func get_avoidance(npc_index: int, pos: Vector3, desired: Vector3) -> Vector3:
	## Soft separation on top of the NPC-only capsules so villagers walk around each other.
	var push := Vector3.ZERO
	for i in _villagers.size():
		if i == npc_index:
			continue
		var other = _villagers[i]
		var delta: Vector3 = pos - other.global_position
		delta.y = 0.0
		var dist := delta.length()
		if dist < 1.15 and dist > 0.01:
			var away := delta / dist
			push += away * (1.15 - dist) * 1.6
			if absf(desired.normalized().dot(away)) > 0.72:
				var perp := Vector3(-desired.z, 0.0, desired.x).normalized()
				push += perp * (0.42 if npc_index % 2 == 0 else -0.42)
	var adjusted := desired + push
	if adjusted.length_squared() < 0.001:
		return desired
	return adjusted.normalized()


func get_save_data() -> Array:
	var out: Array = []
	for npc in _villagers:
		out.append(npc.get_save_data())
	return out


func apply_save_data(data: Array) -> void:
	for i in mini(_villagers.size(), data.size()):
		if typeof(data[i]) == TYPE_DICTIONARY:
			_villagers[i].apply_save_data(data[i])
