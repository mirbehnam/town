class_name BaseSystem
extends Node3D
## Buildable two-storey desert base with an open ground floor, internal stairs,
## a roof ladder, a campfire and four seated villagers.

const VillagerManagerScript := preload("res://scripts/villager_manager.gd")
const TerrainFitScript := preload("res://scripts/terrain_fit.gd")

const WOOD_COST: int = 100
const MONEY_COST: int = 2_000_000

const HALF_W: float = 5.0
const HALF_D: float = 4.0
const PLATFORM_TOP: float = 0.35
const FLOOR2: float = 3.35
const WALL_TOP: float = 6.35
const ROOF_TOP: float = 6.65
const PATIO_FRONT: float = 13.4

var built: bool = false
var site_position: Vector3 = Vector3.ZERO
var site_rotation: float = 0.0
var _site_fit: Dictionary = {}

var _world: DesertWorld
var _fx: GameFx
var _warehouse: WarehouseSystem
var _mine: IronMineSystem
var _stone_mine
var _wall_system
var _clock
var _house: Node3D
var _door_pivot: Node3D
var _door_body: StaticBody3D
var _door_locked: bool = false
var _flames: Array[MeshInstance3D] = []
var _fire_light: OmniLight3D
var _fire_root: Node3D
var _villagers = VillagerManagerScript.new()
var _animal_manager
var _cold_storage
var _time: float = 0.0
var _ladder_up: Vector3 = Vector3.ZERO
var _roof_arrival: Vector3 = Vector3.ZERO
var _roof_exit: Vector3 = Vector3.ZERO
var _mat_patio: StandardMaterial3D

var _mat_wall: StandardMaterial3D
var _mat_wall_dark: StandardMaterial3D
var _mat_wood: StandardMaterial3D
var _mat_wood_dark: StandardMaterial3D
var _mat_roof: StandardMaterial3D
var _mat_stone: StandardMaterial3D
var _mat_stone_dark: StandardMaterial3D
var _mat_glass: StandardMaterial3D
var _mat_metal: StandardMaterial3D
var _mat_cloth: StandardMaterial3D
var _mat_cloth_red: StandardMaterial3D
var _mat_lamp: StandardMaterial3D
var _mat_fire_outer: StandardMaterial3D
var _mat_fire_inner: StandardMaterial3D
var _mat_fire_core: StandardMaterial3D
var _mat_flag_cream: StandardMaterial3D
var _mat_flag_green: StandardMaterial3D


func setup(world: DesertWorld, fx: GameFx, warehouse: WarehouseSystem, mine: IronMineSystem, clock = null, stone_mine = null) -> void:
	_world = world
	_fx = fx
	_warehouse = warehouse
	_mine = mine
	_clock = clock
	_stone_mine = stone_mine


func set_animal_manager(manager) -> void:
	_animal_manager = manager
	_villagers.set_animal_manager(manager)


func set_cold_storage(storage) -> void:
	_cold_storage = storage
	_villagers.set_cold_storage(storage)


func game_hours_for(delta: float) -> float:
	if _clock != null:
		return _clock.game_hours_for(delta)
	return delta / 60.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_make_materials()
	set_process(false)


func get_site_position() -> Vector3:
	return site_position


func get_save_data() -> Dictionary:
	return {
		"built": built,
		"pos": [site_position.x, site_position.y, site_position.z],
		"rot": site_rotation,
		"npcs": _villagers.get_save_data(),
		"door_locked": _door_locked,
	}


func restore(data: Dictionary) -> void:
	_clear_base()
	if bool(data.get("built", false)):
		var arr: Array = data.get("pos", [0.0, 0.0, 0.0])
		var pos := Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		build_at(pos, float(data.get("rot", 0.0)))
		var npc_data: Array = data.get("npcs", [])
		_villagers.apply_save_data(npc_data)
		set_door_locked(bool(data.get("door_locked", false)), true, true)


func find_near_villager(pos: Vector3, radius: float = 3.2):
	return _villagers.find_near(pos, radius)


func get_villagers() -> Array:
	return _villagers.get_villagers()


func get_npc_exit_route(index: int) -> Array:
	if not built:
		return []
	return _villagers.get_exit_route(index)


func get_npc_return_route(index: int) -> Array:
	if not built:
		return []
	return _villagers.get_return_route(index)


func get_npc_ground_y(pos: Vector3) -> float:
	if not built:
		return _world.height_at(pos.x, pos.z) if _world != null else pos.y
	return _villagers.get_ground_y(pos)


func set_wall_system(wall_system) -> void:
	_wall_system = wall_system
	if _villagers != null:
		_villagers.set_route_cost_provider(Callable(self, "npc_path_cost"))


func get_route_outside(from: Vector3, target: Vector3) -> Array:
	if not built:
		return [target]
	var route: Array = _villagers.get_route_outside(from, target)
	if _wall_system != null:
		var planned: Array = _wall_system.plan_npc_route(from, route)
		if not planned.is_empty() and bool(_wall_system.is_route_clear(from, planned)):
			return planned
		# Player walls can clip the base ramp or a patio side. Fall back to a
		# direct A* search from the current position to the destination so the
		# villager can step off the patio / leave via any clear gap instead of
		# freezing on a blocked base waypoint.
		var direct: Array = _wall_system.plan_npc_route(from, [target])
		if not direct.is_empty() and bool(_wall_system.is_route_clear(from, direct)):
			return direct
		return []
	return route


## Path-aware target selection helper for NpcTaskBoard: the real walk length
## around built walls, or INF when the target is walled off.
func npc_path_cost(from: Vector3, target: Vector3) -> float:
	if _wall_system != null and _wall_system.has_method("path_cost"):
		return float(_wall_system.path_cost(from, target))
	return Vector2(target.x - from.x, target.z - from.z).length()


## True if every segment stays clear of solid walls; used by villagers before
## each step so a wall finished mid-route triggers an immediate re-plan.
func is_npc_route_clear(from: Vector3, route: Array) -> bool:
	if _wall_system != null and _wall_system.has_method("is_route_clear"):
		return bool(_wall_system.is_route_clear(from, route))
	return true


func build() -> bool:
	if built:
		return false
	_choose_site()
	build_at(site_position, site_rotation)
	return true


func _fit_site(pos: Vector3, rot: float) -> Dictionary:
	if _world == null:
		return {"min_y": pos.y, "max_y": pos.y, "base_y": pos.y, "spread": 0.0}
	return TerrainFitScript.footprint_info(_world, Vector3(pos.x, 0.0, pos.z), rot, Vector2(-6.4, -4.8), Vector2(6.4, 15.4), 7, 9)


func build_at(pos: Vector3, rot: float) -> void:
	if built:
		_clear_base()
	_site_fit = _fit_site(pos, rot)
	var base_y: float = float(_site_fit.get("base_y", pos.y))
	site_position = Vector3(pos.x, base_y, pos.z)
	site_rotation = rot
	_door_locked = false
	_door_pivot = null
	_door_body = null
	_house = Node3D.new()
	_house.name = "PlayerBase"
	_house.position = site_position
	_house.rotation.y = site_rotation
	add_child(_house)
	_build_platform()
	_build_shell()
	_build_stairs()
	_build_interior()
	_build_roof()
	_build_ladder()
	_build_fire_and_benches()
	_villagers.setup(_world, _warehouse, _mine, _stone_mine, self, _house)
	_villagers.set_animal_manager(_animal_manager)
	_villagers.set_cold_storage(_cold_storage)
	_villagers.build()
	_store_access_points()
	built = true
	set_process(true)
	if _fx != null:
		_fx.spawn_dust(site_position + Vector3.UP * 0.4, 2.2)


func _clear_base() -> void:
	built = false
	_villagers.clear()
	_flames.clear()
	_door_locked = false
	_door_pivot = null
	_door_body = null
	if _house != null and is_instance_valid(_house):
		_house.free()
	_house = null
	set_process(false)


func is_near_roof_ladder(pos: Vector3) -> bool:
	if not built or _ladder_up == Vector3.ZERO:
		return false
	var flat := Vector2(pos.x - _ladder_up.x, pos.z - _ladder_up.z).length()
	return flat < 2.0 and pos.y > 2.7 and pos.y < 5.8


func is_near_roof_hatch(pos: Vector3) -> bool:
	if not built or _roof_exit == Vector3.ZERO:
		return false
	var flat := Vector2(pos.x - _roof_exit.x, pos.z - _roof_exit.z).length()
	return flat < 2.0 and pos.y > 5.8


func get_roof_position() -> Vector3:
	return _roof_arrival


func get_second_floor_position() -> Vector3:
	return _ladder_up


func get_roof_climb_path(from: Vector3) -> Array:
	if not built or _house == null:
		return []
	var bottom := _house.to_global(Vector3(3.6, FLOOR2 + 0.06, -3.15))
	var top := _house.to_global(Vector3(3.6, ROOF_TOP + 0.16, -3.15))
	return [from, bottom, top, _roof_arrival]


func get_roof_descent_path(from: Vector3) -> Array:
	if not built or _house == null:
		return []
	var top := _house.to_global(Vector3(3.6, ROOF_TOP + 0.16, -3.15))
	var bottom := _house.to_global(Vector3(3.6, FLOOR2 + 0.06, -3.15))
	return [from, top, bottom, _ladder_up]


func is_near_door(pos: Vector3) -> bool:
	if not built or _house == null:
		return false
	var door := _house.to_global(Vector3(0.0, 0.0, 4.0))
	var flat := Vector2(pos.x - door.x, pos.z - door.z).length()
	return flat < 2.2 and pos.y < 3.6


func is_door_locked() -> bool:
	return _door_locked


func set_door_locked(value: bool, immediate: bool = false, force: bool = false) -> bool:
	if not built or _door_pivot == null:
		return false
	if value and not force and not are_all_villagers_inside():
		return false
	_door_locked = value
	if _door_body != null:
		_door_body.collision_layer = 1 if value else 0
	if immediate:
		_door_pivot.rotation.y = 0.0 if value else -PI * 0.56
	return true


func toggle_door_lock() -> bool:
	if _door_locked:
		return set_door_locked(false)
	return set_door_locked(true)


func send_all_villagers_inside() -> int:
	if not built or _door_locked:
		return 0
	return _villagers.send_all_inside()


func get_villager_inside_count() -> int:
	return _villagers.get_inside_count()


func are_all_villagers_inside() -> bool:
	return _villagers.all_inside()


func get_npc_inside_route(index: int, from: Vector3) -> Array:
	if not built:
		return []
	return _villagers.get_inside_route(index, from)


func get_npc_inside_exit_route(index: int) -> Array:
	if not built:
		return []
	return _villagers.get_inside_exit_route(index)


func get_npc_inside_to_fire_route(index: int) -> Array:
	if not built:
		return []
	return _villagers.get_inside_to_fire_route(index)


func claim_npc_tree(index: int, from: Vector3) -> Dictionary:
	if not built:
		return {}
	return _villagers.claim_tree(index, from)


func claim_npc_mine_slot(index: int) -> int:
	if not built:
		return -1
	return _villagers.claim_mine_slot(index)


func claim_npc_warehouse(index: int, type_idx: int, from: Vector3) -> Dictionary:
	if not built:
		return {}
	return _villagers.claim_warehouse(index, type_idx, from)


func release_npc_claims(index: int) -> void:
	_villagers.release_claims(index)


func get_npc_warehouse_deposit_position(warehouse_index: int, slot: int) -> Vector3:
	return _villagers.get_warehouse_deposit_position(warehouse_index, slot)


func get_npc_mine_work_position(slot: int) -> Vector3:
	if _mine == null:
		return Vector3.ZERO
	return _mine.get_work_position(slot)


func claim_npc_stone_slot(index: int) -> int:
	if not built:
		return -1
	return _villagers.claim_stone_slot(index)


func get_npc_stone_work_position(slot: int) -> Vector3:
	if _stone_mine == null:
		return Vector3.ZERO
	return _stone_mine.get_work_position(slot)


func get_npc_stone_facing(slot: int) -> Vector3:
	if _stone_mine == null:
		return Vector3.ZERO
	return _stone_mine.get_work_facing(slot)


func set_npc_stone_slot_active(slot: int, active: bool) -> void:
	if _stone_mine != null:
		_stone_mine.set_slot_active(slot, active)


func get_npc_avoidance(index: int, pos: Vector3, desired: Vector3) -> Vector3:
	return _villagers.get_avoidance(index, pos, desired)


func _choose_site() -> void:
	var best_x: float = 23.0
	var best_z: float = -3.0
	var best_score := INF
	for radius_value in [28.0, 32.0, 36.0, 40.0]:
		var radius: float = float(radius_value)
		for i in 24:
			var ang := TAU * float(i) / 24.0
			var x: float = cos(ang) * radius
			var z: float = sin(ang) * radius
			if _world == null:
				continue
			if _world.track_distance(x, z) < 8.0:
				continue
			var rot: float = atan2(-x, -z)
			var basis := Basis(Vector3.UP, rot)
			var heights: Array[float] = []
			var tree_blocked := false
			for lx in [-6.0, 0.0, 6.0]:
				for lz in [-4.5, 0.0, 5.0, 10.0, 14.0]:
					var wp := Vector3(x, 0.0, z) + basis * Vector3(lx, 0.0, lz)
					heights.append(_world.height_at(wp.x, wp.z))
					for tree in _world.trees:
						var tp: Vector3 = tree["pos"]
						if Vector2(tp.x - wp.x, tp.z - wp.z).length() < 5.0:
							tree_blocked = true
							break
					if tree_blocked:
						break
				if tree_blocked:
					break
			if tree_blocked:
				continue
			var spread := 0.0
			if not heights.is_empty():
				var lo := heights[0]
				var hi := heights[0]
				for h in heights:
					lo = minf(lo, h)
					hi = maxf(hi, h)
				spread = hi - lo
			if spread > 1.55:
				continue
			var score := spread * 2.0 + absf(radius - 30.0) * 0.04
			if score < best_score:
				best_score = score
				best_x = x
				best_z = z
	if best_score == INF:
		best_x = 30.0
		best_z = -3.0
	var best_rot: float = atan2(-best_x, -best_z)
	_site_fit = _fit_site(Vector3(best_x, 0.0, best_z), best_rot)
	var best_y: float = float(_site_fit.get("base_y", _world.height_at(best_x, best_z) if _world != null else 0.0))
	site_position = Vector3(best_x, best_y, best_z)
	site_rotation = best_rot


func _make_materials() -> void:
	var stucco := _make_stucco_textures()
	_mat_wall = _mat("#a47e54", 0.94, 0.0)
	_mat_wall.albedo_texture = stucco["albedo"]
	_mat_wall.normal_texture = stucco["normal"]
	_mat_wall.normal_enabled = true
	_mat_wall.normal_scale = 0.55
	_mat_wall.uv1_scale = Vector3(2.8, 1.8, 1.0)
	_mat_wall_dark = _mat("#896742", 0.96, 0.0)
	_mat_wall_dark.albedo_texture = stucco["albedo"]
	_mat_wall_dark.normal_texture = stucco["normal"]
	_mat_wall_dark.normal_enabled = true
	_mat_wall_dark.normal_scale = 0.5
	_mat_wall_dark.uv1_scale = Vector3(2.8, 1.8, 1.0)
	_mat_wood = _mat("#6d4a2b", 0.9, 0.0)
	_mat_wood_dark = _mat("#4b321d", 0.93, 0.0)
	_mat_roof = _mat("#8a6845", 0.96, 0.0)
	_mat_roof.albedo_texture = _make_patio_texture()
	_mat_roof.uv1_scale = Vector3(4.0, 3.0, 1.0)
	_mat_stone = _mat("#746650", 0.96, 0.02)
	_mat_stone_dark = _mat("#4d4438", 0.98, 0.0)
	_mat_patio = _mat("#a98b60", 0.92, 0.0)
	_mat_patio.albedo_texture = _make_patio_texture()
	_mat_patio.uv1_scale = Vector3(3.2, 2.4, 1.0)
	_mat_glass = _mat("#31525d", 0.18, 0.15)
	_mat_glass.emission_enabled = true
	_mat_glass.emission = Color.html("#4b2d15")
	_mat_glass.emission_energy_multiplier = 0.28
	_mat_metal = _mat("#5c5e5c", 0.58, 0.7)
	_mat_cloth = _mat("#7a5b3d", 1.0, 0.0)
	_mat_cloth_red = _mat("#8d3a2d", 1.0, 0.0)
	_mat_lamp = _mat("#ffbd66", 0.3, 0.0)
	_mat_lamp.emission_enabled = true
	_mat_lamp.emission = Color.html("#ff9c3c")
	_mat_lamp.emission_energy_multiplier = 3.1
	_mat_fire_outer = _mat("#ff6b1e", 0.85, 0.0)
	_mat_fire_outer.emission_enabled = true
	_mat_fire_outer.emission = Color.html("#ff5a12")
	_mat_fire_outer.emission_energy_multiplier = 3.4
	_mat_fire_outer.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var outer_color := _mat_fire_outer.albedo_color
	outer_color.a = 0.82
	_mat_fire_outer.albedo_color = outer_color
	_mat_fire_outer.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_fire_inner = _mat("#ffc04b", 0.7, 0.0)
	_mat_fire_inner.emission_enabled = true
	_mat_fire_inner.emission = Color.html("#ffad34")
	_mat_fire_inner.emission_energy_multiplier = 4.5
	_mat_fire_inner.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_fire_core = _mat("#fff0b0", 0.5, 0.0)
	_mat_fire_core.emission_enabled = true
	_mat_fire_core.emission = Color.html("#ffd269")
	_mat_fire_core.emission_energy_multiplier = 6.0
	_mat_fire_core.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_flag_cream = _mat("#e8e1cc", 0.95, 0.0)
	_mat_flag_green = _mat("#2d6b45", 0.95, 0.0)


func _build_platform() -> void:
	if _site_fit.is_empty():
		_site_fit = _fit_site(site_position, site_rotation)
	# Terrain-conforming foundation plinth: the base pad sits on the highest
	# ground under the footprint and this stone skirt reaches down to the lowest
	# point so uphill terrain never buries the floor and downhill corners never
	# float.
	var bottom: float = TerrainFitScript.foundation_bottom_y(_site_fit, site_position.y)
	var skirt_top: float = -0.04
	if bottom > skirt_top - 0.10:
		bottom = skirt_top - 0.10
	_solid_box(_house, _mat_stone_dark, Vector3(12.5, skirt_top - bottom, 18.3), Vector3(0.0, (skirt_top + bottom) * 0.5, 4.45))
	# Front step foundation so the entrance steps also rest on the slope.
	var step_top: float = 0.10
	if bottom < step_top - 0.08:
		_solid_box(_house, _mat_stone_dark, Vector3(3.25, step_top - bottom, 1.75), Vector3(0.0, (step_top + bottom) * 0.5, 14.5))
	# Stone plinth and foundation edge.
	_solid_box(_house, _mat_stone, Vector3(12.6, 0.55, 18.4), Vector3(0.0, PLATFORM_TOP - 0.275, 4.45))
	_box(_house, Vector3(12.8, 0.12, 18.6), Vector3(0.0, PLATFORM_TOP - 0.04, 4.45), _mat_stone_dark)
	# Wooden patio deck and interior floor.
	_box(_house, Vector3(11.8, 0.035, 8.8), Vector3(0.0, PLATFORM_TOP + 0.02, 8.85), _mat_patio)
	_box(_house, Vector3(10.0, 0.035, 7.7), Vector3(0.0, PLATFORM_TOP + 0.02, -0.10), _mat_wood_dark)
	# Stone patio border.
	for z in [4.35, 13.3]:
		_box(_house, Vector3(12.0, 0.09, 0.22), Vector3(0.0, PLATFORM_TOP + 0.04, z), _mat_stone_dark)
	for x in [-6.05, 6.05]:
		_box(_house, Vector3(0.22, 0.09, 9.1), Vector3(x, PLATFORM_TOP + 0.04, 8.85), _mat_stone_dark)
	# Wide shallow step at the front.
	_solid_box(_house, _mat_stone, Vector3(3.4, 0.12, 0.65), Vector3(0.0, 0.06, 13.72))
	# Stone steps down to the sand.
	for i in 3:
		_box(_house, Vector3(3.2, 0.12, 0.48), Vector3(0.0, 0.29 - float(i) * 0.11, 14.05 + float(i) * 0.46), _mat_stone_dark)
	# Invisible ramp collider so the player can walk up the shallow front steps.
	var ramp := StaticBody3D.new()
	ramp.collision_layer = 1
	ramp.collision_mask = 0
	ramp.position = Vector3(0.0, 0.17, 14.55)
	ramp.rotation.x = atan(0.35 / 1.9)
	var rcs := CollisionShape3D.new()
	var rbox := BoxShape3D.new()
	rbox.size = Vector3(3.1, 0.12, 2.05)
	rcs.shape = rbox
	ramp.add_child(rcs)
	_house.add_child(ramp)


func _build_shell() -> void:
	# Ground floor: back and side walls, front split around the open doorway.
	_solid_box(_house, _mat_wall, Vector3(10.6, 3.0, 0.3), Vector3(0.0, 1.85, -4.0))
	_solid_box(_house, _mat_wall, Vector3(0.3, 3.0, 8.0), Vector3(-5.0, 1.85, 0.0))
	_solid_box(_house, _mat_wall, Vector3(0.3, 3.0, 8.0), Vector3(5.0, 1.85, 0.0))
	_solid_box(_house, _mat_wall, Vector3(4.5, 3.0, 0.3), Vector3(-3.05, 1.85, 4.0))
	_solid_box(_house, _mat_wall, Vector3(4.5, 3.0, 0.3), Vector3(3.05, 1.85, 4.0))
	_solid_box(_house, _mat_wall, Vector3(1.6, 0.6, 0.3), Vector3(0.0, 3.05, 4.0))
	# Second floor walls.
	_solid_box(_house, _mat_wall, Vector3(10.6, 3.0, 0.3), Vector3(0.0, 4.85, -4.0))
	_solid_box(_house, _mat_wall, Vector3(0.3, 3.0, 8.0), Vector3(-5.0, 4.85, 0.0))
	_solid_box(_house, _mat_wall, Vector3(0.3, 3.0, 8.0), Vector3(5.0, 4.85, 0.0))
	_solid_box(_house, _mat_wall, Vector3(10.6, 3.0, 0.3), Vector3(0.0, 4.85, 4.0))
	# Corner posts and floor bands.
	for x in [-5.05, 5.05]:
		for z in [-4.0, 4.0]:
			_box(_house, Vector3(0.22, 3.0, 0.22), Vector3(x, 1.85, z), _mat_wood_dark)
			_box(_house, Vector3(0.22, 3.0, 0.22), Vector3(x, 4.85, z), _mat_wood_dark)
	_box(_house, Vector3(10.7, 0.13, 0.2), Vector3(0.0, 3.34, 4.02), _mat_wood)
	_box(_house, Vector3(10.7, 0.13, 0.2), Vector3(0.0, 6.3, 4.02), _mat_wood)
	# Door frame, open door and plaque.
	for x in [-0.88, 0.88]:
		_box(_house, Vector3(0.16, 2.55, 0.34), Vector3(x, 1.62, 4.0), _mat_wood_dark)
	_box(_house, Vector3(1.95, 0.18, 0.34), Vector3(0.0, 2.84, 4.0), _mat_wood_dark)
	var door_pivot := Node3D.new()
	door_pivot.position = Vector3(-0.79, 0.35, 4.17)
	door_pivot.rotation.y = -PI * 0.56
	_house.add_child(door_pivot)
	_door_pivot = door_pivot
	_box(door_pivot, Vector3(1.52, 2.3, 0.07), Vector3(0.76, 1.15, 0.0), _mat_wood)
	_box(door_pivot, Vector3(0.05, 0.28, 0.09), Vector3(1.44, 1.02, 0.08), _mat_metal)
	_door_body = StaticBody3D.new()
	_door_body.name = "DoorBlocker"
	_door_body.position = Vector3(0.0, 1.5, 4.0)
	_door_body.collision_layer = 0
	_door_body.collision_mask = 0
	var door_shape := CollisionShape3D.new()
	var door_box := BoxShape3D.new()
	door_box.size = Vector3(1.55, 2.3, 0.16)
	door_shape.shape = door_box
	_door_body.add_child(door_shape)
	_house.add_child(_door_body)
	var plaque := Label3D.new()
	plaque.text = "پایگاه"
	plaque.font = load("res://fonts/Vazirmatn-Bold.ttf") as Font
	plaque.font_size = 58
	plaque.pixel_size = 0.005
	plaque.modulate = Color.html("#ffe6b0")
	plaque.outline_modulate = Color.html("#2a1b10")
	plaque.outline_size = 10
	plaque.position = Vector3(0.0, 3.14, 4.18)
	_house.add_child(plaque)
	# Windows on the front and right façades.
	_window(Vector3(-3.1, 1.9, 4.17), Vector2(1.3, 0.95), 0.0)
	_window(Vector3(3.1, 1.9, 4.17), Vector2(1.3, 0.95), 0.0)
	_window(Vector3(0.0, 4.85, 4.17), Vector2(2.0, 1.05), 0.0)
	_window(Vector3(5.17, 1.9, 0.6), Vector2(1.2, 0.9), PI * 0.5)
	_window(Vector3(5.17, 4.85, 0.6), Vector2(1.2, 0.9), PI * 0.5)
	# Exterior lanterns.
	for x in [-2.0, 2.0]:
		var lamp := _box(_house, Vector3(0.22, 0.3, 0.22), Vector3(x, 2.7, 4.25), _mat_lamp)
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var light := OmniLight3D.new()
		light.light_color = Color.html("#ffab58")
		light.light_energy = 0.42
		light.omni_range = 3.6
		light.shadow_enabled = false
		light.position = Vector3(x, 2.6, 4.45)
		_house.add_child(light)
	# Awning over the door.
	_box(_house, Vector3(3.4, 0.06, 1.25), Vector3(0.0, 3.25, 4.65), _mat_cloth_red, Vector3(0.12, 0.0, 0.0))
	for x in [-1.55, 1.55]:
		_box(_house, Vector3(0.07, 0.95, 0.07), Vector3(x, 3.0, 5.18), _mat_wood_dark)
	# Second-floor slab with a stair opening on the back-left.
	_solid_box(_house, _mat_wall_dark, Vector3(10.6, 0.3, 6.3), Vector3(0.0, 3.2, 0.85))
	_solid_box(_house, _mat_wall_dark, Vector3(10.6, 0.3, 0.3), Vector3(0.0, 3.2, -3.85))
	_solid_box(_house, _mat_wall_dark, Vector3(4.9, 0.3, 1.4), Vector3(2.85, 3.2, -3.0))


func _build_stairs() -> void:
	var steps := 15
	var run := 5.0 / float(steps)
	var rise := 3.0 / float(steps)
	for i in steps:
		var x := -4.6 + (float(i) + 0.5) * run
		var top := 0.35 + float(i + 1) * rise
		_box(_house, Vector3(run + 0.02, 0.2, 1.3), Vector3(x, top - 0.1, -3.0), _mat_wood)
	# Sloped collision ramp over the visual steps.
	var ramp := StaticBody3D.new()
	ramp.collision_layer = 1
	ramp.collision_mask = 0
	ramp.position = Vector3(-2.1, 1.85, -3.0)
	ramp.rotation.z = atan(3.0 / 5.0)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5.85, 0.12, 1.3)
	cs.shape = box
	ramp.add_child(cs)
	_house.add_child(ramp)
	# Rails on the open side.
	for i in [0, 4, 8, 12, 14]:
		var x := -4.6 + float(i) * run
		var top := 0.35 + float(i + 1) * rise
		_box(_house, Vector3(0.09, 0.9, 0.09), Vector3(x, top + 0.42, -2.33), _mat_wood_dark)
	_box(_house, Vector3(5.0, 0.08, 0.08), Vector3(-2.1, 2.0, -2.33), _mat_wood, Vector3(0.0, 0.0, atan(3.0 / 5.0)))


func _build_interior() -> void:
	# Ground floor furnishings.
	_box(_house, Vector3(3.5, 0.025, 2.5), Vector3(1.7, 0.39, 1.35), _mat_cloth)
	_box(_house, Vector3(3.4, 0.035, 2.4), Vector3(1.7, 0.395, 1.35), _mat_cloth_red)
	_box(_house, Vector3(1.35, 0.08, 0.85), Vector3(2.3, 0.93, 1.35), _mat_wood)
	for dx in [-0.55, 0.55]:
		for dz in [-0.3, 0.3]:
			_box(_house, Vector3(0.08, 0.55, 0.08), Vector3(2.3 + dx, 0.66, 1.35 + dz), _mat_wood_dark)
	for x in [1.25, 3.25]:
		_cyl(_house, 0.18, 0.5, Vector3(x, 0.6, 0.65), _mat_wood_dark)
		_cyl(_house, 0.21, 0.06, Vector3(x, 0.87, 0.65), _mat_cloth_red)
	# Shelf and crates against the right wall.
	for i in 3:
		_box(_house, Vector3(0.35, 0.55, 0.8), Vector3(4.55, 0.65 + float(i) * 0.65, -1.6), _mat_wood)
	for i in 2:
		_box(_house, Vector3(0.8, 0.75, 0.8), Vector3(4.0, 0.75, 1.9 + float(i) * 0.9), _mat_wood)
	# Hanging lantern and warm interior light.
	_cyl(_house, 0.03, 0.9, Vector3(1.0, 2.85, 0.4), _mat_metal)
	_box(_house, Vector3(0.25, 0.3, 0.25), Vector3(1.0, 2.35, 0.4), _mat_lamp)
	_interior_light(Vector3(1.0, 2.3, 0.4), 1.35, 8.0)
	# Second-floor bed and desk.
	_box(_house, Vector3(1.0, 0.35, 2.1), Vector3(3.85, FLOOR2 + 0.21, 1.45), _mat_wood_dark)
	_box(_house, Vector3(0.92, 0.22, 1.95), Vector3(3.85, FLOOR2 + 0.49, 1.45), _mat_cloth)
	_box(_house, Vector3(0.75, 0.14, 0.38), Vector3(3.85, FLOOR2 + 0.64, 0.62), _mat_cloth_red)
	_box(_house, Vector3(1.4, 0.08, 0.7), Vector3(2.7, FLOOR2 + 0.76, -1.8), _mat_wood)
	for dx in [-0.55, 0.55]:
		for dz in [-0.23, 0.23]:
			_box(_house, Vector3(0.07, 0.65, 0.07), Vector3(2.7 + dx, FLOOR2 + 0.4, -1.8 + dz), _mat_wood_dark)
	_box(_house, Vector3(2.1, 0.025, 1.3), Vector3(1.6, FLOOR2 + 0.04, 2.0), _mat_cloth_red)
	_cyl(_house, 0.03, 0.9, Vector3(0.7, 5.9, 0.5), _mat_metal)
	_box(_house, Vector3(0.25, 0.3, 0.25), Vector3(0.7, 5.45, 0.5), _mat_lamp)
	_interior_light(Vector3(0.7, 5.4, 0.5), 1.25, 7.0)


func _build_roof() -> void:
	_solid_box(_house, _mat_roof, Vector3(11.2, 0.3, 9.0), Vector3(0.0, 6.5, 0.0))
	# Parapet walls.
	for z in [-4.35, 4.35]:
		_solid_box(_house, _mat_wall_dark, Vector3(11.2, 0.8, 0.25), Vector3(0.0, 7.05, z))
	for x in [-5.35, 5.35]:
		_solid_box(_house, _mat_wall_dark, Vector3(0.25, 0.8, 9.0), Vector3(x, 7.05, 0.0))
	# Roof hatch frame and a couple of useful props.
	_box(_house, Vector3(1.0, 0.12, 1.0), Vector3(3.6, 6.66, -3.0), _mat_wood_dark)
	_box(_house, Vector3(0.72, 0.04, 0.72), Vector3(3.6, 6.73, -3.0), _mat_metal)
	for x in [-4.0, -3.3]:
		_box(_house, Vector3(0.65, 0.55, 0.65), Vector3(x, 6.98, 3.3), _mat_wood)
	# Flagpole and small green-white-red banner.
	_cyl(_house, 0.06, 2.4, Vector3(-4.7, 7.85, -3.4), _mat_metal)
	var banner_y := 8.45
	_box(_house, Vector3(0.75, 0.22, 0.04), Vector3(-4.3, banner_y + 0.22, -3.4), _mat_cloth_red)
	_box(_house, Vector3(0.75, 0.22, 0.04), Vector3(-4.3, banner_y, -3.4), _mat_flag_cream)
	_box(_house, Vector3(0.75, 0.22, 0.04), Vector3(-4.3, banner_y - 0.22, -3.4), _mat_flag_green)


func _build_ladder() -> void:
	for x in [3.36, 3.84]:
		_box(_house, Vector3(0.07, 3.0, 0.07), Vector3(x, 4.85, -3.62), _mat_wood_dark)
	for i in 9:
		_box(_house, Vector3(0.52, 0.055, 0.065), Vector3(3.6, FLOOR2 + 0.18 + float(i) * 0.34, -3.62), _mat_wood)
	_box(_house, Vector3(0.75, 0.06, 0.75), Vector3(3.6, 6.36, -3.0), _mat_wood_dark)


func _build_fire_and_benches() -> void:
	_fire_root = Node3D.new()
	_fire_root.position = Vector3(0.0, PLATFORM_TOP, 8.8)
	_house.add_child(_fire_root)
	# Stone ring.
	for i in 11:
		var ang := TAU * float(i) / 11.0
		var stone := _sphere(_fire_root, 0.17, Vector3(cos(ang) * 0.72, 0.12, sin(ang) * 0.72), Vector3(1.2, 0.55, 0.9), _mat_stone_dark, true)
		stone.rotation.y = ang
	# Logs.
	for i in 3:
		var log := _cyl(_fire_root, 0.09, 1.05, Vector3(0.0, 0.22, 0.0), _mat_wood_dark)
		log.rotation.z = PI * 0.5
		log.rotation.y = float(i) * PI / 3.0 + 0.3
	# Flames: several overlapping tongues instead of one cone.
	var flame_specs := [
		[Vector3(-0.10, 0.55, 0.02), 0.26, 0.95, _mat_fire_outer],
		[Vector3(0.12, 0.52, -0.05), 0.22, 0.82, _mat_fire_outer],
		[Vector3(-0.02, 0.58, 0.05), 0.18, 0.68, _mat_fire_inner],
		[Vector3(0.07, 0.56, 0.0), 0.14, 0.55, _mat_fire_inner],
		[Vector3(-0.03, 0.54, -0.02), 0.10, 0.46, _mat_fire_core],
	]
	for i in flame_specs.size():
		var spec: Array = flame_specs[i]
		var flame := _cone(_fire_root, float(spec[1]), float(spec[2]), spec[0] as Vector3, spec[3] as Material)
		flame.rotation.y = float(i) * 1.7
		_flames.append(flame)
	# Embers and smoke.
	_embers(_fire_root)
	_smoke(_fire_root)
	# Fire light.
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color.html("#ff9a48")
	_fire_light.light_energy = 2.2
	_fire_light.omni_range = 7.5
	_fire_light.shadow_enabled = false
	_fire_light.position = Vector3(0.0, 1.0, 0.0)
	_fire_root.add_child(_fire_light)
	# Two benches facing the fire.
	_bench(-2.55, 8.8, true)
	_bench(2.55, 8.8, false)


func _bench(x: float, z: float, left: bool) -> void:
	var seat_y := PLATFORM_TOP + 0.45
	_box(_house, Vector3(0.58, 0.09, 3.25), Vector3(x, seat_y, z), _mat_wood)
	for dz in [-1.35, 1.35]:
		for dx in [-0.2, 0.2]:
			_box(_house, Vector3(0.08, 0.44, 0.08), Vector3(x + dx, seat_y - 0.23, z + dz), _mat_wood_dark)
	var back_x := x - (0.27 if left else -0.27)
	_box(_house, Vector3(0.07, 0.55, 3.25), Vector3(back_x, seat_y + 0.28, z), _mat_wood_dark)
	for dz in [-1.2, 0.0, 1.2]:
		_box(_house, Vector3(0.52, 0.06, 0.55), Vector3(x, seat_y + 0.08, z + dz), _mat_cloth_red)


func _store_access_points() -> void:
	_ladder_up = _house.to_global(Vector3(3.1, FLOOR2 + 0.1, -2.7))
	_roof_arrival = _house.to_global(Vector3(3.1, ROOF_TOP + 0.08, -2.7))
	_roof_exit = _roof_arrival


func _process(delta: float) -> void:
	if not built:
		return
	_time += delta
	for i in _flames.size():
		var f := _flames[i]
		if f == null:
			continue
		var s := 0.88 + sin(_time * (5.1 + float(i)) + float(i) * 1.7) * 0.12
		f.scale = Vector3(s, 0.86 + sin(_time * 4.0 + float(i)) * 0.15, s)
		f.rotation.y += delta * (0.7 + float(i) * 0.3)
	if _fire_light != null:
		_fire_light.light_energy = 2.1 + sin(_time * 7.3) * 0.24 + sin(_time * 11.0 + 1.4) * 0.13
	if _door_pivot != null:
		var door_target := 0.0 if _door_locked else -PI * 0.56
		_door_pivot.rotation.y = lerp_angle(_door_pivot.rotation.y, door_target, 1.0 - exp(-8.0 * delta))
	_villagers.tick_talk(delta)


func _make_stucco_textures() -> Dictionary:
	const S: int = 256
	var rng := RandomNumberGenerator.new()
	rng.seed = 7319
	var image := Image.create_empty(S, S, false, Image.FORMAT_RGB8)
	var heights := PackedFloat32Array()
	heights.resize(S * S)
	for y in S:
		for x in S:
			var grain := rng.randf_range(-0.045, 0.045)
			var broad := sin(float(x) * 0.055 + sin(float(y) * 0.09) * 2.2) * 0.025
			var plaster := clampf(0.9 + grain + broad, 0.72, 1.0)
			heights[y * S + x] = plaster
			var c := Color(plaster, plaster * 0.985, plaster * 0.95)
			image.set_pixel(x, y, c)
	var normal := Image.create_empty(S, S, false, Image.FORMAT_RGB8)
	for y in S:
		var ym := (y - 1 + S) % S
		var yp := (y + 1) % S
		for x in S:
			var xm := (x - 1 + S) % S
			var xp := (x + 1) % S
			var dx := (heights[y * S + xp] - heights[y * S + xm]) * 2.2
			var dy := (heights[yp * S + x] - heights[ym * S + x]) * 2.2
			var n := Vector3(-dx, -dy, 1.0).normalized()
			normal.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	image.generate_mipmaps()
	normal.generate_mipmaps()
	return {
		"albedo": ImageTexture.create_from_image(image),
		"normal": ImageTexture.create_from_image(normal),
	}


func _make_patio_texture() -> ImageTexture:
	const S: int = 256
	var rng := RandomNumberGenerator.new()
	rng.seed = 9901
	var image := Image.create_empty(S, S, false, Image.FORMAT_RGB8)
	var tile := 32
	for y in S:
		for x in S:
			var tx := x / tile
			var ty := y / tile
			var edge := x % tile < 2 or y % tile < 2
			var variation := rng.randf_range(-0.05, 0.05)
			var c := Color.html("#d7c5a4") if (tx + ty) % 2 == 0 else Color.html("#c7b18d")
			if edge:
				c = Color.html("#76664f")
			else:
				c = c.lightened(variation)
			image.set_pixel(x, y, c)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _window(center: Vector3, size: Vector2, yaw: float) -> void:
	var node := Node3D.new()
	node.position = center
	node.rotation.y = yaw
	_house.add_child(node)
	_box(node, Vector3(size.x, size.y, 0.05), Vector3.ZERO, _mat_glass)
	_box(node, Vector3(size.x + 0.18, 0.09, 0.09), Vector3(0.0, size.y * 0.5 + 0.05, 0.04), _mat_wood_dark)
	_box(node, Vector3(size.x + 0.18, 0.09, 0.09), Vector3(0.0, -size.y * 0.5 - 0.05, 0.04), _mat_wood_dark)
	_box(node, Vector3(0.09, size.y + 0.2, 0.09), Vector3(-size.x * 0.5 - 0.06, 0.0, 0.04), _mat_wood_dark)
	_box(node, Vector3(0.09, size.y + 0.2, 0.09), Vector3(size.x * 0.5 + 0.06, 0.0, 0.04), _mat_wood_dark)
	_box(node, Vector3(0.05, size.y, 0.04), Vector3(0.0, 0.0, 0.045), _mat_wood_dark)
	# Open wooden shutters.
	for side in [-1.0, 1.0]:
		var shutter := Node3D.new()
		shutter.position = Vector3(side * (size.x * 0.5 + 0.12), 0.0, 0.07)
		shutter.rotation.y = side * 1.0
		node.add_child(shutter)
		_box(shutter, Vector3(size.x * 0.45, size.y * 0.94, 0.055), Vector3(side * size.x * 0.23, 0.0, 0.0), _mat_wood)


func _interior_light(pos: Vector3, energy: float, range_value: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = Color.html("#ffbd7c")
	light.light_energy = energy * 0.78
	light.omni_range = range_value
	light.shadow_enabled = true
	light.position = pos
	_house.add_child(light)


func _embers(parent: Node3D) -> void:
	var embers := CPUParticles3D.new()
	embers.amount = 14
	embers.lifetime = 1.4
	embers.direction = Vector3.UP
	embers.spread = 22.0
	embers.initial_velocity_min = 0.35
	embers.initial_velocity_max = 1.0
	embers.gravity = Vector3(0.08, 0.45, 0.02)
	embers.scale_amount_min = 0.025
	embers.scale_amount_max = 0.06
	var mesh := SphereMesh.new()
	mesh.radius = 0.025
	mesh.height = 0.05
	mesh.radial_segments = 5
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.html("#ffb24e")
	mat.emission_enabled = true
	mat.emission = Color.html("#ff8a2a")
	mat.emission_energy_multiplier = 3.0
	mesh.material = mat
	embers.mesh = mesh
	embers.position = Vector3(0.0, 0.65, 0.0)
	parent.add_child(embers)


func _smoke(parent: Node3D) -> void:
	var smoke := CPUParticles3D.new()
	smoke.amount = 8
	smoke.lifetime = 3.2
	smoke.direction = Vector3.UP
	smoke.spread = 12.0
	smoke.initial_velocity_min = 0.3
	smoke.initial_velocity_max = 0.7
	smoke.gravity = Vector3(0.06, 0.15, 0.01)
	smoke.scale_amount_min = 0.3
	smoke.scale_amount_max = 0.75
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_texture = GameFx.soft_texture()
	mat.albedo_color = Color(0.32, 0.3, 0.28, 0.22)
	quad.material = mat
	smoke.mesh = quad
	smoke.position = Vector3(0.0, 1.2, 0.0)
	parent.add_child(smoke)


func _cone(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.015
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 9
	mesh.rings = 2
	return _mesh(parent, mesh, mat, pos)


func _solid_box(parent: Node3D, mat: Material, size: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> void:
	_box(parent, size, pos, mat, rot)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation = rot
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, mesh, mat, pos, rot)


func _sphere(parent: Node3D, radius: float, pos: Vector3, scale: Vector3, mat: Material, collision: bool = false) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 5
	var mi := _mesh(parent, mesh, mat, pos)
	mi.scale = scale
	if collision:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = pos
		var cs := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = radius
		cs.shape = sphere
		body.add_child(cs)
		parent.add_child(body)
	return mi


func _cyl(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	return _mesh(parent, mesh, mat, pos)


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _mat(color: String, rough: float, metal: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html(color)
	mat.roughness = rough
	mat.metallic = metal
	return mat
