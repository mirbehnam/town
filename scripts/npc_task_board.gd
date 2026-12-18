class_name NpcTaskBoard
extends RefCounted
## Reserves shared work targets so two villagers never use the same tree or mine slot.

const StoneMineSystemScript := preload("res://scripts/stone_mine_system.gd")
const TREE_CAPACITY := 1
const MINE_CAPACITY := 2
const STONE_CAPACITY := 2
const WAREHOUSE_SLOTS := 4

var _world: DesertWorld
var _mine: IronMineSystem
var _warehouse: WarehouseSystem
var _stone_mine

var _tree_owner: Dictionary = {}
var _mine_owner: Dictionary = {}
var _stone_owner: Dictionary = {}
var _warehouse_owner: Dictionary = {}
var _path_cost_provider: Callable = Callable()


func setup(world: DesertWorld, mine: IronMineSystem, warehouse: WarehouseSystem, stone_mine = null) -> void:
	_world = world
	_mine = mine
	_warehouse = warehouse
	_stone_mine = stone_mine


## Optional wall-aware path cost: (from, target) -> metres or INF if walled off.
## BaseSystem registers its WallSystem-backed cost so villagers pick the nearest
## target by actual walk length instead of straight-line distance.
func set_path_cost_provider(provider: Callable) -> void:
	_path_cost_provider = provider


func _travel_cost(from: Vector3, target: Vector3) -> float:
	var direct := Vector2(target.x - from.x, target.z - from.z).length()
	if not _path_cost_provider.is_valid():
		return direct
	return float(_path_cost_provider.call(from, target))


func reset() -> void:
	_tree_owner.clear()
	_mine_owner.clear()
	_stone_owner.clear()
	_warehouse_owner.clear()


func release_all(npc_index: int) -> void:
	_release_owner(_tree_owner, npc_index)
	_release_owner(_mine_owner, npc_index)
	_release_owner(_stone_owner, npc_index)
	_release_owner(_warehouse_owner, npc_index)


func claim_tree(npc_index: int, from: Vector3) -> Dictionary:
	_release_owner(_tree_owner, npc_index)
	if _world == null:
		return {}
	var candidates: Array = []
	for i in _world.trees.size():
		var entry: Dictionary = _world.trees[i]
		if String(entry.get("state", "standing")) != "standing":
			continue
		var owner := int(_tree_owner.get(i, -1))
		if owner != -1 and owner != npc_index:
			continue
		var tp: Vector3 = entry["pos"]
		var dist := Vector2(tp.x - from.x, tp.z - from.z).length()
		candidates.append({"index": i, "entry": entry, "dist": dist})
	if candidates.is_empty():
		return {}
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"])
	)
	# Score only the closest few by straight line with the real wall-aware
	# path length; skip targets that are enclosed/unreachable (INF).
	var best_index := -1
	var best_cost := INF
	var evaluated := 0
	for candidate in candidates:
		if evaluated >= 10:
			break
		evaluated += 1
		var entry: Dictionary = candidate["entry"]
		var tp: Vector3 = entry["pos"]
		var away := Vector2(from.x - tp.x, from.z - tp.z)
		if away.length_squared() < 0.01:
			away = Vector2(1.0, 0.0)
		away = away.normalized()
		var stand := Vector3(tp.x + away.x * 1.5, tp.y, tp.z + away.y * 1.5)
		var cost := _travel_cost(from, stand)
		if cost < best_cost:
			best_cost = cost
			best_index = int(candidate["index"])
	if best_index < 0:
		return {}
	_tree_owner[best_index] = npc_index
	return {"index": best_index, "entry": _world.trees[best_index]}


func claim_mine_slot(npc_index: int) -> int:
	_release_owner(_mine_owner, npc_index)
	_release_owner(_stone_owner, npc_index)
	if _mine == null or _mine.state != IronMineSystem.State.BUILT:
		return -1
	for slot in MINE_CAPACITY:
		var owner := int(_mine_owner.get(slot, -1))
		if owner == -1 or owner == npc_index:
			_mine_owner[slot] = npc_index
			return slot
	return -1


func claim_stone_slot(npc_index: int) -> int:
	_release_owner(_stone_owner, npc_index)
	if _stone_mine == null or _stone_mine.state != StoneMineSystemScript.State.BUILT:
		return -1
	for slot in STONE_CAPACITY:
		var owner := int(_stone_owner.get(slot, -1))
		if owner == -1 or owner == npc_index:
			_stone_owner[slot] = npc_index
			return slot
	return -1


func claim_warehouse(npc_index: int, type_idx: int, from: Vector3) -> Dictionary:
	_release_owner(_warehouse_owner, npc_index)
	if _warehouse == null:
		return {}
	var candidates: Array = []
	for i in _warehouse.get_count():
		if _warehouse.get_free_capacity_in(i, type_idx) <= 0:
			continue
		var wp: Vector3 = _warehouse.get_warehouse_position(i)
		for slot in WAREHOUSE_SLOTS:
			var key := "%d:%d" % [i, slot]
			var owner := int(_warehouse_owner.get(key, -1))
			if owner != -1 and owner != npc_index:
				continue
			var deposit := _deposit_position(wp, slot)
			var d := Vector2(deposit.x - from.x, deposit.z - from.z).length()
			candidates.append({"index": i, "slot": slot, "pos": deposit, "dist": d})
	if candidates.is_empty():
		return {}
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"])
	)
	var best: Dictionary = {}
	var best_cost := INF
	var evaluated := 0
	for candidate in candidates:
		if evaluated >= 12:
			break
		evaluated += 1
		var cost := _travel_cost(from, candidate["pos"])
		if cost < best_cost:
			best_cost = cost
			best = {"index": int(candidate["index"]), "slot": int(candidate["slot"])}
	if best.is_empty():
		return {}
	_warehouse_owner["%d:%d" % [int(best["index"]), int(best["slot"])]] = npc_index
	return best


func _deposit_position(warehouse_pos: Vector3, slot: int) -> Vector3:
	var ang := float(slot) * TAU / float(WAREHOUSE_SLOTS)
	var pos := warehouse_pos + Vector3(cos(ang) * 3.4, 0.0, sin(ang) * 3.4)
	if _world != null:
		pos.y = _world.height_at(pos.x, pos.z)
	return pos


func get_warehouse_deposit_position(warehouse_index: int, slot: int) -> Vector3:
	if _warehouse == null:
		return Vector3.ZERO
	return _deposit_position(_warehouse.get_warehouse_position(warehouse_index), slot)


func _release_owner(owners: Dictionary, npc_index: int) -> void:
	var keys: Array = []
	for key in owners:
		if int(owners[key]) == npc_index:
			keys.append(key)
	for key in keys:
		owners.erase(key)
