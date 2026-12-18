class_name AnimalManager
extends Node3D
## Spawns wild animals, keeps enough alive for hunting, and reserves a target per villager.

signal animal_hunted(species_name: String, meat: int)

const AnimalScript := preload("res://scripts/animal.gd")
const SPECIES := [
	{
		"id": "deer", "name": "آهو", "model": "res://models/animals/Deer.gltf",
		"scale": 0.32, "walk_speed": 2.2, "run_speed": 7.2, "health": 100.0,
		"meat": 4, "alert_radius": 22.0, "yaw_offset": 0.0,
	},
	{
		"id": "stag", "name": "گوزن", "model": "res://models/animals/Stag.gltf",
		"scale": 0.35, "walk_speed": 2.0, "run_speed": 7.0, "health": 130.0,
		"meat": 6, "alert_radius": 24.0, "yaw_offset": 0.0,
	},
	{
		"id": "fox", "name": "روباه", "model": "res://models/animals/Fox.gltf",
		"scale": 0.30, "walk_speed": 2.4, "run_speed": 8.0, "health": 60.0,
		"meat": 2, "alert_radius": 26.0, "yaw_offset": 0.0,
	},
	{
		"id": "wolf", "name": "گرگ", "model": "res://models/animals/Wolf.gltf",
		"scale": 0.34, "walk_speed": 2.3, "run_speed": 7.8, "health": 80.0,
		"meat": 3, "alert_radius": 24.0, "yaw_offset": 0.0,
	},
]
const INITIAL_COUNTS := [8, 6, 6, 4]

var animals: Array = []

var _world: DesertWorld
var _base
var _player
var _rng := RandomNumberGenerator.new()
var _pending: Array[Dictionary] = []


func setup(world: DesertWorld, base, player) -> void:
	_world = world
	_base = base
	_player = player
	_rng.seed = 9091
	for i in SPECIES.size():
		for n in INITIAL_COUNTS[i]:
			_spawn_random(i)
	set_process(true)


func _process(delta: float) -> void:
	for i in range(_pending.size() - 1, -1, -1):
		_pending[i]["time"] = float(_pending[i]["time"]) - delta
		if float(_pending[i]["time"]) <= 0.0:
			var species_index := int(_pending[i]["species"])
			_pending.remove_at(i)
			_spawn_random(species_index)
	for i in range(animals.size() - 1, -1, -1):
		if not is_instance_valid(animals[i]):
			animals.remove_at(i)


func get_animals() -> Array:
	return animals


func get_alive_count() -> int:
	var count := 0
	for animal in animals:
		if is_instance_valid(animal) and animal.is_alive():
			count += 1
	return count


func claim_animal(npc_index: int, from_position: Vector3):
	var best = null
	var best_dist := 520.0
	for animal in animals:
		if not is_instance_valid(animal) or not animal.is_alive() or animal.hunter_id >= 0:
			continue
		var distance := from_position.distance_to(animal.global_position)
		if distance < best_dist:
			best_dist = distance
			best = animal
	if best != null:
		best.claim(npc_index)
	return best


func release_animal(animal, npc_index: int) -> void:
	if animal != null and is_instance_valid(animal):
		animal.release(npc_index)


func get_nearest_human(position: Vector3, radius: float) -> Vector3:
	var best := radius
	var result := Vector3.INF
	if _player != null and _player.active and _player.alive:
		var player_dist := position.distance_to(_player.global_position)
		if player_dist < best:
			best = player_dist
			result = _player.global_position
	if _base != null and _base.built:
		var villagers: Array = _base.get_villagers()
		for npc in villagers:
			if not is_instance_valid(npc) or npc.is_inside():
				continue
			var distance := position.distance_to(npc.global_position)
			if distance < best:
				best = distance
				result = npc.global_position
	return result


func spawn_animal_at(species_index: int, position: Vector3):
	if _world == null or species_index < 0 or species_index >= SPECIES.size():
		return null
	var data: Dictionary = SPECIES[species_index].duplicate()
	data["index"] = species_index
	var animal = AnimalScript.new()
	animal.name = "Animal_%s_%d" % [String(data["id"]), int(_rng.randi())]
	add_child(animal)
	animal.setup(_world, data, self, position, int(_rng.randi()))
	animal.died.connect(_on_animal_died)
	animals.append(animal)
	return animal


func _spawn_random(species_index: int) -> void:
	var position := _find_spawn_position()
	spawn_animal_at(species_index, position)


func _find_spawn_position() -> Vector3:
	for attempt in 70:
		var center := Vector2.ZERO
		var min_dist := 70.0
		var max_dist := 380.0
		if _rng.randf() < 0.44 and _world != null:
			var second: Vector3 = _world.get_second_castle_site()
			center = Vector2(second.x, second.z)
			min_dist = 55.0
			max_dist = 230.0
		var angle := _rng.randf_range(0.0, TAU)
		var distance := _rng.randf_range(min_dist, max_dist)
		var x := center.x + cos(angle) * distance
		var z := center.y + sin(angle) * distance
		var limit := float(_world.SIZE) * 0.5 - 80.0
		if absf(x) > limit or absf(z) > limit:
			continue
		if _world.track_distance(x, z) < 4.0:
			continue
		if _base != null and _base.built:
			var base_pos: Vector3 = _base.get_site_position()
			if Vector2(base_pos.x - x, base_pos.z - z).length() < 55.0:
				continue
		var h := _world.height_at(x, z)
		var h2 := _world.height_at(x + 4.0, z)
		var h3 := _world.height_at(x - 4.0, z)
		var h4 := _world.height_at(x, z + 4.0)
		var h5 := _world.height_at(x, z - 4.0)
		var lo := minf(h, minf(h2, minf(h3, minf(h4, h5))))
		var hi := maxf(h, maxf(h2, maxf(h3, maxf(h4, h5))))
		if hi - lo > 4.5:
			continue
		var too_close := false
		for animal in animals:
			if is_instance_valid(animal) and Vector2(animal.global_position.x - x, animal.global_position.z - z).length() < 9.0:
				too_close = true
				break
		if too_close:
			continue
		return Vector3(x, h, z)
	return Vector3(120.0, _world.height_at(120.0, 120.0), 120.0)


func _on_animal_died(animal) -> void:
	if animal == null:
		return
	animal_hunted.emit(String(animal.get_species_name()), int(animal.get_meat()))
	_pending.append({"time": _rng.randf_range(45.0, 90.0), "species": int(animal.species_index)})
