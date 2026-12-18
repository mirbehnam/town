extends Node3D
## Owns the five LAN castle clearings' castle instances. In single-player it
## stays empty; NetSync asks it to build each player's default castle at the
## site ID selected in the Stronghold-style LAN menu.

const CastleModelScript := preload("res://scripts/castle_model.gd")
const HOST_COLOR := Color(0.72, 0.16, 0.13)
const CLIENT_COLOR := Color(0.16, 0.36, 0.74)
const SPAWN_DISTANCE := 28.0

var _world: DesertWorld
var _castles: Dictionary = {} # site_id -> {node, owner_peer, owner_name, color, site_id, yaw}
var _sites_by_id: Dictionary = {}


func setup(world_ref: DesertWorld) -> void:
	_world = world_ref
	_sites_by_id.clear()
	if _world != null:
		for site in _world.get_castle_sites():
			_sites_by_id[int(site["id"])] = site


func get_sites() -> Array:
	if _world == null:
		return []
	return _world.get_castle_sites()


func get_site(site_id: int) -> Dictionary:
	return _sites_by_id.get(site_id, {})


func get_site_id_count() -> int:
	return _sites_by_id.size()


func is_occupied(site_id: int) -> bool:
	return _castles.has(site_id)


func get_castle_count() -> int:
	return _castles.size()


func get_castle(site_id: int) -> Node3D:
	var entry: Dictionary = _castles.get(site_id, {})
	if entry.is_empty():
		return null
	var node = entry.get("node", null)
	if node != null and is_instance_valid(node):
		return node
	return null


func get_castle_owner_peer(site_id: int) -> int:
	var entry: Dictionary = _castles.get(site_id, {})
	return int(entry.get("owner_peer", 0))


func occupied_site_ids() -> Array:
	var ids: Array = _castles.keys()
	ids.sort()
	return ids


func _yaw_to_camp(site: Dictionary) -> float:
	var sx := float(site.get("x", 0.0))
	var sz := float(site.get("z", 0.0))
	var dir := Vector2(-sx, -sz)
	if dir.length_squared() < 0.001:
		dir = Vector2(0.0, 1.0)
	else:
		dir = dir.normalized()
	return atan2(dir.x, dir.y)


func build_default_castle(site_id: int, owner_peer: int, owner_name: String, color: Color) -> Node3D:
	if not _sites_by_id.has(site_id):
		return null
	if _castles.has(site_id):
		return get_castle(site_id)
	var site: Dictionary = _sites_by_id[site_id]
	var sx := float(site["x"])
	var sz := float(site["z"])
	var ground_y: float = _world.height_at(sx, sz) if _world != null else float(site.get("y", 0.0))
	var yaw := _yaw_to_camp(site)
	var castle := CastleModelScript.new()
	castle.name = "Castle_Site%d" % site_id
	add_child(castle)
	castle.global_position = Vector3(sx, ground_y, sz)
	castle.rotation.y = yaw
	castle.build(color, owner_name, site_id, true)
	_castles[site_id] = {
		"node": castle,
		"owner_peer": owner_peer,
		"owner_name": owner_name,
		"color": color,
		"site_id": site_id,
		"yaw": yaw,
		"ground_y": ground_y,
	}
	return castle


func get_spawn_position(site_id: int) -> Vector3:
	if not _sites_by_id.has(site_id):
		return Vector3.ZERO
	var site: Dictionary = _sites_by_id[site_id]
	var sx := float(site["x"])
	var sz := float(site["z"])
	var yaw := _yaw_to_camp(site)
	var castle := get_castle(site_id)
	if castle != null:
		yaw = castle.rotation.y
	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var pos := Vector3(sx, 0.0, sz) + forward * SPAWN_DISTANCE
	pos.y = _world.height_at(pos.x, pos.z) + 0.35 if _world != null else float(site.get("y", 0.0)) + 0.35
	return pos


func get_spawn_yaw(site_id: int) -> float:
	var site := get_site(site_id)
	if site.is_empty():
		return 0.0
	# Face the castle gate from the camp side.
	return _yaw_to_camp(site) + PI


func get_castle_center(site_id: int) -> Vector3:
	var site := get_site(site_id)
	if site.is_empty():
		return Vector3.ZERO
	var y: float = _world.height_at(float(site["x"]), float(site["z"])) if _world != null else float(site.get("y", 0.0))
	return Vector3(float(site["x"]), y, float(site["z"]))


func remove_owner(owner_peer: int) -> int:
	var removed := 0
	for site_id in _castles.keys():
		var entry: Dictionary = _castles[site_id]
		if int(entry.get("owner_peer", 0)) == owner_peer:
			var node = entry.get("node", null)
			if node != null and is_instance_valid(node):
				node.queue_free()
			_castles.erase(site_id)
			removed += 1
	return removed


func clear_all() -> void:
	for site_id in _castles.keys():
		var entry: Dictionary = _castles[site_id]
		var node = entry.get("node", null)
		if node != null and is_instance_valid(node):
			node.queue_free()
	_castles.clear()


func get_summary() -> Array:
	var out: Array = []
	for site_id in occupied_site_ids():
		var entry: Dictionary = _castles[site_id]
		out.append({
			"site_id": site_id,
			"owner_peer": int(entry.get("owner_peer", 0)),
			"owner_name": String(entry.get("owner_name", "")),
		})
	return out
