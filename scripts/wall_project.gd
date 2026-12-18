class_name WallProject
extends Node3D

const WallDefinitionScript := preload("res://scripts/wall_definition.gd")
const TerrainFitScript := preload("res://scripts/terrain_fit.gd")
## One modular wall project. The wall is built horizontally, layer by layer,
## and only the current layer receives partial stone blocks.
## Each longitudinal block column follows its local terrain height (on top of
## a foundation skirt that reaches into the ground) so walls sit on uneven
## terrain instead of sinking into uphill slopes or floating on downhill ones.

signal completed

const SEGMENT_LENGTH := 3.0
const FOUNDATION_H := 0.38
const SOLID_HEIGHT := 0.4
const STAIR_HALF_WIDTH := 0.62

var system
var project_id: int = -1
var start_pos := Vector3.ZERO
var end_pos := Vector3.ZERO
var tier_index: int = 0
var tier: Dictionary = {}
var length: float = 0.0
var dir := Vector3.FORWARD
var required_work: float = 1.0
var work_done: float = 0.0
var progress: float = 0.0
var paid_stone: int = 0
var paused: bool = false
var complete: bool = false
var paused_reason: String = ""
var workers: Array[int] = []
var segment_hp: Array[float] = []

var _ground_ref_y: float = 0.0
var _blocks: int = 0
var _block_w: float = 1.0
var _column_base_offsets: PackedFloat32Array = PackedFloat32Array()
var _column_min_offsets: PackedFloat32Array = PackedFloat32Array()
var _layer_nodes: Array[Node3D] = []
var _layer_counts: Array[int] = []
var _foundation: Node3D
var _top_node: Node3D
var _crenel_node: Node3D
var _stairs: Node3D
var _scaffold: Node3D
var _scaffold_parts: Array[Node3D] = []
var _pallets: Node3D
var _site_marks: Node3D
var _colliders: Array[StaticBody3D] = []
var _collider_shapes: Array[CollisionShape3D] = []
var _stairs_collider: StaticBody3D
var _last_collision_layer: int = -1
var _last_top_visible: bool = false
var _last_solid: bool = false
var _built_height: float = 0.0
var _mat_a: StandardMaterial3D
var _mat_b: StandardMaterial3D
var _mat_dark: StandardMaterial3D
var _mat_wood: StandardMaterial3D
var _block_mesh: BoxMesh


func configure(sys, id: int, from: Vector3, to: Vector3, tier_idx: int) -> void:
	system = sys
	project_id = id
	var world = _world_ref()
	if world != null:
		from.y = TerrainFitScript.height_at(world, from.x, from.z)
		to.y = TerrainFitScript.height_at(world, to.x, to.z)
	start_pos = from
	end_pos = to
	tier_index = clampi(tier_idx, 0, WallDefinitionScript.tier_count() - 1)
	tier = WallDefinitionScript.get_tier(tier_index)
	length = Vector2(to.x - from.x, to.z - from.z).length()
	dir = Vector3(to.x - from.x, 0.0, to.z - from.z)
	if dir.length_squared() < 0.0001:
		dir = Vector3(1.0, 0.0, 0.0)
	else:
		dir = dir.normalized()
	_ground_ref_y = from.y
	required_work = WallDefinitionScript.required_work(length, tier_index)
	global_position = Vector3(from.x, _ground_ref_y, from.z)
	rotation.y = atan2(-dir.z, dir.x)
	_make_materials()
	_compute_terrain_columns()
	_build_visuals()
	_build_colliders()
	_build_health()
	_refresh_visuals(true)


func _world_ref():
	if system != null and system._world != null:
		return system._world
	return null


func _ground_at_local(lx: float, lz: float) -> float:
	var world = _world_ref()
	if world == null:
		return _ground_ref_y
	var normal := Vector3(-dir.z, 0.0, dir.x)
	var wx: float = start_pos.x + dir.x * lx + normal.x * lz
	var wz: float = start_pos.z + dir.z * lx + normal.z * lz
	return TerrainFitScript.height_at(world, wx, wz)


func _compute_terrain_columns() -> void:
	_blocks = maxi(3, ceili(length / 1.15))
	_block_w = length / float(_blocks)
	_column_base_offsets.resize(_blocks)
	_column_min_offsets.resize(_blocks)
	var thickness := float(tier["thickness"])
	var half_t := thickness * 0.5 + 0.09
	for i in _blocks:
		var x0 := float(i) * _block_w
		var x1 := x0 + _block_w
		var xc := (x0 + x1) * 0.5
		var hi := -INF
		var lo := INF
		for sx in [x0, xc, x1]:
			for sz in [-half_t, 0.0, half_t]:
				var h := _ground_at_local(float(sx), float(sz))
				hi = maxf(hi, h)
				lo = minf(lo, h)
		_column_base_offsets[i] = hi + 0.02 - _ground_ref_y
		_column_min_offsets[i] = lo - _ground_ref_y


func _column_index_at(x: float) -> int:
	if _blocks <= 0 or _block_w <= 0.0:
		return 0
	return clampi(int(floor(x / _block_w)), 0, _blocks - 1)


func _base_offset_at(x: float) -> float:
	if _column_base_offsets.is_empty():
		return 0.0
	return _column_base_offsets[_column_index_at(x)]


func _make_materials() -> void:
	_mat_a = _mat(String(tier["stone_color"]), 0.96, 0.02)
	_mat_b = _mat(String(tier["stone_dark"]), 0.97, 0.02)
	_mat_dark = _mat("#5b5145", 0.98, 0.02)
	_mat_wood = _mat("#5a3f27", 0.9, 0.0)
	_block_mesh = BoxMesh.new()


func _build_visuals() -> void:
	var height := float(tier["height"])
	var thickness := float(tier["thickness"])
	var layers := int(tier["layers"])
	var layer_h := (height - FOUNDATION_H) / float(layers)

	# Terrain-conforming foundation columns: top at wall base, bottom embedded
	# below the lowest local terrain sample so nothing floats or sinks.
	_foundation = Node3D.new()
	_foundation.name = "Foundation"
	add_child(_foundation)
	for i in _blocks:
		var xc := (float(i) + 0.5) * _block_w
		var top := _column_base_offsets[i] + FOUNDATION_H
		var bottom := _column_min_offsets[i] - 0.25
		if bottom > top - 0.08:
			bottom = top - 0.08
		_add_box(_foundation, Vector3(_block_w * 1.02, top - bottom, thickness + 0.18), Vector3(xc, (top + bottom) * 0.5, 0.0), _mat_dark)

	_block_mesh.size = Vector3(_block_w * 1.02, layer_h * 0.82, thickness * 0.92)
	for layer in layers:
		var node := Node3D.new()
		node.name = "Layer%d" % (layer + 1)
		add_child(node)
		_layer_nodes.append(node)
		_layer_counts.append(_blocks)
		for i in _blocks:
			var xc := (float(i) + 0.5) * _block_w
			var mi := MeshInstance3D.new()
			mi.mesh = _block_mesh
			mi.material_override = _mat_a if (i + layer) % 2 == 0 else _mat_b
			var jitter := sin(float(i) * 2.17 + float(layer) * 1.31) * 0.035
			var y := _column_base_offsets[i] + FOUNDATION_H + layer_h * (float(layer) + 0.5) + jitter
			mi.position = Vector3(xc, y, 0.0)
			mi.rotation = Vector3(0.0, sin(float(i + layer) * 1.7) * 0.035, sin(float(i) * 1.3) * 0.018)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			node.add_child(mi)

	_top_node = Node3D.new()
	_top_node.name = "TopWalk"
	add_child(_top_node)
	for i in _blocks:
		var xc := (float(i) + 0.5) * _block_w
		var base := _column_base_offsets[i]
		_add_box(_top_node, Vector3(_block_w * 1.02, 0.12, thickness + 0.22), Vector3(xc, base + height + 0.06, 0.0), _mat_a)
		_add_box(_top_node, Vector3(_block_w * 1.02, 0.52, 0.14), Vector3(xc, base + height + 0.32, -thickness * 0.5), _mat_b)

	_crenel_node = Node3D.new()
	_crenel_node.name = "Crenellations"
	add_child(_crenel_node)
	var merlons := maxi(2, ceili(length / 1.25))
	for i in merlons:
		var x := (float(i) + 0.5) * length / float(merlons)
		var base := _base_offset_at(x)
		_add_box(_crenel_node, Vector3(minf(0.62, length / float(merlons) * 0.8), 0.5, thickness * 0.92), Vector3(x, base + height + 0.82, 0.0), _mat_a if i % 2 == 0 else _mat_b)

	_stairs = Node3D.new()
	_stairs.name = "Stairs"
	add_child(_stairs)
	var stair_base := _base_offset_at(1.7)
	var steps := 8
	for i in steps:
		var t := float(i + 1) / float(steps)
		_add_box(_stairs, Vector3(3.4 / float(steps) + 0.04, 0.16, 1.15), Vector3(-1.7 + 3.4 * t, stair_base + height * t, thickness * 0.5 + 1.35), _mat_dark)
	var ramp := StaticBody3D.new()
	ramp.name = "StairRamp"
	ramp.collision_layer = 1
	ramp.collision_mask = 0
	var rc := CollisionShape3D.new()
	var rb := BoxShape3D.new()
	rb.size = Vector3(3.7, 0.18, 1.15)
	rc.shape = rb
	rc.position = Vector3(0.0, stair_base + height * 0.5, thickness * 0.5 + 1.35)
	rc.rotation.z = -atan(height / 3.7)
	ramp.add_child(rc)
	_stairs.add_child(ramp)
	_stairs.visible = false

	_scaffold = Node3D.new()
	_scaffold.name = "Scaffolding"
	add_child(_scaffold)
	_scaffold_parts.clear()
	var posts := maxi(2, ceili(length / 3.0))
	for i in posts:
		var x := (float(i) + 0.5) * length / float(posts)
		var part := Node3D.new()
		part.position = Vector3(x, _base_offset_at(x), 0.0)
		_scaffold.add_child(part)
		for z in [-thickness * 0.5 - 0.55, thickness * 0.5 + 0.55]:
			_add_box(part, Vector3(0.10, height + 0.5, 0.10), Vector3(0.0, (height + 0.5) * 0.5, float(z)), _mat_wood)
		_add_box(part, Vector3(0.08, 0.08, thickness + 1.2), Vector3(0.0, height * 0.72, 0.0), _mat_wood)
		_scaffold_parts.append(part)
	for i in _blocks:
		var xc := (float(i) + 0.5) * _block_w
		var part := Node3D.new()
		part.position = Vector3(xc, _column_base_offsets[i], thickness * 0.5 + 0.56)
		_scaffold.add_child(part)
		_add_box(part, Vector3(_block_w * 1.0, 0.8, 0.045), Vector3(0.0, height * 0.5, 0.0), _mat_wood)
		_scaffold_parts.append(part)
	_scaffold.visible = false

	_pallets = Node3D.new()
	_pallets.name = "MaterialPallets"
	add_child(_pallets)
	for i in 4:
		var px := -1.5 + float(i) * 0.72
		var pz := thickness * 0.5 + 1.0
		var ground := _ground_at_local(px, pz) - _ground_ref_y
		_add_box(_pallets, Vector3(0.58, 0.34, 0.44), Vector3(px, ground + 0.17, pz), _mat_a if i % 2 == 0 else _mat_b)
	_pallets.visible = true

	_site_marks = Node3D.new()
	_site_marks.name = "SiteMarks"
	add_child(_site_marks)
	var marks := maxi(2, ceili(length / 2.5))
	for i in marks + 1:
		var x := length * float(i) / float(marks)
		var mz := thickness * 0.5 + 0.35
		var ground := _ground_at_local(x, mz) - _ground_ref_y
		_add_box(_site_marks, Vector3(0.09, 0.7, 0.09), Vector3(x, ground + 0.35, mz), _mat_wood)
		if i < marks:
			var seg_len := length / float(marks)
			var xm := x + seg_len * 0.5
			var gm := _ground_at_local(xm, mz) - _ground_ref_y
			_add_box(_site_marks, Vector3(seg_len, 0.025, 0.025), Vector3(xm, gm + 0.68, mz), _mat_dark)
	_site_marks.visible = true


func _build_colliders() -> void:
	var segs := maxi(1, ceili(length / SEGMENT_LENGTH))
	var thickness := float(tier["thickness"])
	for i in segs:
		var body := StaticBody3D.new()
		body.name = "SegmentCollider%d" % i
		body.collision_layer = 8
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(length / float(segs), 0.1, thickness)
		cs.shape = box
		body.add_child(cs)
		add_child(body)
		_colliders.append(body)
		_collider_shapes.append(cs)


func _build_health() -> void:
	var segs := maxi(1, ceili(length / SEGMENT_LENGTH))
	segment_hp.clear()
	var per_segment := float(tier["max_hp"]) * length / float(segs)
	for i in segs:
		segment_hp.append(per_segment)


func _refresh_visuals(force: bool = false) -> void:
	var p := clampf(progress, 0.0, 1.0)
	var height := float(tier["height"])
	var layers := int(tier["layers"])
	var body_p := clampf((p - 0.2) / 0.55, 0.0, 1.0)
	var body_layers := body_p * float(layers)
	var built_height := FOUNDATION_H + (height - FOUNDATION_H) * body_p
	_built_height = built_height
	var foundation_visible := p >= 0.05
	if _foundation != null:
		_foundation.visible = foundation_visible
	for i in _layer_nodes.size():
		var fill := clampf(body_layers - float(i), 0.0, 1.0)
		var node := _layer_nodes[i]
		node.visible = fill > 0.001
		var count := _layer_counts[i]
		var shown := ceili(fill * float(count))
		for b in node.get_child_count():
			(node.get_child(b) as Node3D).visible = b < shown
	var top_visible := p >= 0.75
	if _top_node != null:
		_top_node.visible = top_visible
	if _crenel_node != null:
		_crenel_node.visible = p >= 0.90
	if _stairs != null:
		_stairs.visible = top_visible
	if _scaffold != null:
		_scaffold.visible = p >= 0.06 and p < 0.98
		var ratio := clampf(built_height / maxf(0.01, height), 0.05, 1.0)
		for part in _scaffold_parts:
			if is_instance_valid(part):
				part.scale.y = ratio
	if _pallets != null:
		_pallets.visible = p < 0.98
	if _site_marks != null:
		_site_marks.visible = p < 0.05
	_update_colliders(built_height, top_visible, force)


func _update_colliders(built_height: float, top_visible: bool, force: bool) -> void:
	var layer_id := int(clampf((progress - 0.2) / 0.55, 0.0, 1.0) * float(tier["layers"]))
	var solid := _built_height > SOLID_HEIGHT
	if not force and layer_id == _last_collision_layer and top_visible == _last_top_visible and solid == _last_solid:
		return
	_last_collision_layer = layer_id
	_last_top_visible = top_visible
	_last_solid = solid
	var thickness := float(tier["thickness"])
	var height := maxf(0.16, built_height)
	var segs := _colliders.size()
	for i in segs:
		var body := _colliders[i]
		body.visible = true
		var x0 := float(i) * length / float(segs)
		var x1 := float(i + 1) * length / float(segs)
		var xc := (x0 + x1) * 0.5
		var top_base := -INF
		var bottom_min := INF
		var c0 := _column_index_at(x0)
		var c1 := _column_index_at(maxf(x0, x1 - 0.001))
		for c in range(c0, c1 + 1):
			top_base = maxf(top_base, _column_base_offsets[c])
			bottom_min = minf(bottom_min, _column_min_offsets[c])
		var top := top_base + height
		var bottom := bottom_min - 0.30
		if bottom > top - 0.18:
			bottom = top - 0.18
		body.position = Vector3(xc, (top + bottom) * 0.5, 0.0)
		var box := _collider_shapes[i].shape as BoxShape3D
		box.size = Vector3(length / float(segs), top - bottom, thickness)
		body.collision_layer = 8 if solid else 0
	_stairs_collider = _stairs.get_node_or_null("StairRamp") as StaticBody3D
	if _stairs_collider != null:
		_stairs_collider.collision_layer = 8 if top_visible else 0


func tick(game_hours: float, villagers: Array) -> void:
	if complete or paused or game_hours <= 0.0:
		return
	var active := 0
	for idx in workers:
		if idx >= 0 and idx < villagers.size():
			var npc = villagers[idx]
			if npc.is_wall_contributing(project_id):
				active += 1
	if active <= 0:
		return
	var next_work := minf(required_work, work_done + game_hours * float(active))
	if next_work <= work_done:
		return
	var next_progress := next_work / required_work
	var total_stone := WallDefinitionScript.stone_cost(length, tier_index)
	var due_stone := int(floor(next_progress * float(total_stone)))
	if due_stone > paid_stone:
		var need := due_stone - paid_stone
		if system == null or not system.spend_stone(need):
			paused_reason = "کمبود سنگ برای ادامه ساخت"
			return
		paid_stone = due_stone
	work_done = next_work
	progress = next_progress
	paused_reason = ""
	_refresh_visuals()
	if progress >= 1.0:
		complete = true
		if _scaffold != null:
			_scaffold.visible = false
		if _pallets != null:
			_pallets.visible = false
		if _site_marks != null:
			_site_marks.visible = false
		_refresh_visuals(true)
		completed.emit()


func get_built_height() -> float:
	return _built_height


func has_solid_collision() -> bool:
	return _built_height > SOLID_HEIGHT


func get_path_blockers() -> Array:
	## Solid footprints villagers must walk around. The stair ramp is part of the
	## completed wall collider, so it has to be planned around as well.
	var blockers: Array = []
	if not has_solid_collision():
		return blockers
	blockers.append({
		"a": Vector2(start_pos.x, start_pos.z),
		"b": Vector2(end_pos.x, end_pos.z),
		"half_width": float(tier["thickness"]) * 0.5,
	})
	if _stairs != null and _stairs.visible:
		var z_offset := float(tier["thickness"]) * 0.5 + 1.35
		var a := to_global(Vector3(-1.55, 0.0, z_offset))
		var b := to_global(Vector3(1.55, 0.0, z_offset))
		blockers.append({
			"a": Vector2(a.x, a.z),
			"b": Vector2(b.x, b.z),
			"half_width": STAIR_HALF_WIDTH,
		})
	return blockers


func get_active_workers(villagers: Array) -> int:
	var active := 0
	for idx in workers:
		if idx >= 0 and idx < villagers.size() and villagers[idx].is_wall_contributing(project_id):
			active += 1
	return active


func get_worker_slots() -> int:
	return WallDefinitionScript.max_workers(length)


func get_slot_position(slot: int, slot_count: int) -> Vector3:
	var count := maxi(1, slot_count)
	var x := length * (float(slot) + 0.5) / float(count)
	var side := -1.0 if slot % 2 == 0 else 1.0
	var z := side * (float(tier["thickness"]) * 0.5 + 1.15)
	return to_global(Vector3(x, 0.0, z))


func get_face_position(slot: int) -> Vector3:
	var count := maxi(1, get_worker_slots())
	var x := length * (float(slot) + 0.5) / float(count)
	return to_global(Vector3(x, _base_offset_at(x) + 1.0, 0.0))


func get_save_data() -> Dictionary:
	return {
		"start": [start_pos.x, start_pos.y, start_pos.z],
		"end": [end_pos.x, end_pos.y, end_pos.z],
		"tier": tier_index,
		"work_done": work_done,
		"progress": progress,
		"paid_stone": paid_stone,
		"paused": paused,
		"complete": complete,
		"workers": workers.duplicate(),
		"hp": segment_hp.duplicate(),
	}


func load_data(data: Dictionary) -> void:
	work_done = clampf(float(data.get("work_done", 0.0)), 0.0, required_work)
	progress = clampf(float(data.get("progress", work_done / required_work)), 0.0, 1.0)
	paid_stone = maxi(0, int(data.get("paid_stone", 0)))
	paused = bool(data.get("paused", false))
	complete = bool(data.get("complete", false))
	if complete:
		progress = 1.0
	workers.clear()
	for value in data.get("workers", []):
		workers.append(int(value))
	var hp_values: Array = data.get("hp", [])
	for i in mini(hp_values.size(), segment_hp.size()):
		segment_hp[i] = float(hp_values[i])
	_refresh_visuals(true)


func apply_damage(segment: int, amount: float) -> void:
	if segment < 0 or segment >= segment_hp.size():
		return
	segment_hp[segment] = maxf(0.0, segment_hp[segment] - amount)
	if segment_hp[segment] <= 0.0:
		var body := _colliders[segment]
		body.collision_layer = 0
		var segs := maxi(1, _colliders.size())
		var x0 := float(segment) * length / float(segs)
		var x1 := float(segment + 1) * length / float(segs)
		for layer in _layer_nodes:
			for child in layer.get_children():
				var node := child as Node3D
				if node != null and node.position.x >= x0 and node.position.x < x1:
					node.visible = false


func repair_segment(segment: int, amount: float) -> void:
	if segment < 0 or segment >= segment_hp.size():
		return
	segment_hp[segment] = minf(float(tier["max_hp"]) * length / float(segment_hp.size()), segment_hp[segment] + amount)
	if segment < _colliders.size():
		_colliders[segment].collision_layer = 8
		var segs := maxi(1, _colliders.size())
		var x0 := float(segment) * length / float(segs)
		var x1 := float(segment + 1) * length / float(segs)
		for layer in _layer_nodes:
			for child in layer.get_children():
				var node := child as Node3D
				if node != null and node.position.x >= x0 and node.position.x < x1:
					node.visible = true


func get_estimated_remaining(active: int) -> float:
	if active <= 0:
		return -1.0
	return maxf(0.0, required_work - work_done) / float(active)


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _mat(color: String, rough: float, metal: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html(color)
	mat.roughness = rough
	mat.metallic = metal
	return mat
