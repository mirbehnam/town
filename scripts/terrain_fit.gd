extends RefCounted
## Shared terrain-conforming helpers for walls and buildable structures.
##
## Structures sit ON the terrain: their origin is raised to the highest ground
## under the footprint and a foundation skirt fills the gap down to the lowest
## ground point (so nothing sinks into an uphill slope or floats on a downhill
## one). Walls are sliced along their length so every block column follows its
## local ground height, and a 1 m stretch steeper than 45 degrees is rejected.

const WALL_SLOPE_DEG := 45.0
const WALL_SLOPE_LIMIT := 1.0 # tan(45 deg) = 1.0 vertical / horizontal
const WALL_SLOPE_WINDOW := 1.0
const WALL_SLOPE_SAMPLE_STEP := 0.25
const FOUNDATION_EMBED := 0.35


static func height_at(world, x: float, z: float) -> float:
	if world == null:
		return 0.0
	return float(world.height_at(x, z))


## Samples the terrain on a rotated local rectangle [local_min, local_max]
## around origin (x/z are used; y is ignored). Returns min/max/avg ground height,
## spread and base_y = highest ground + 0.02 where the structure should sit.
static func footprint_info(world, origin: Vector3, yaw: float, local_min: Vector2, local_max: Vector2, nx: int = 5, nz: int = 5) -> Dictionary:
	if world == null:
		return {
			"min_y": origin.y,
			"max_y": origin.y,
			"avg_y": origin.y,
			"spread": 0.0,
			"base_y": origin.y,
			"center": origin,
		}
	var basis := Basis(Vector3.UP, yaw)
	var min_h := INF
	var max_h := -INF
	var total := 0.0
	var count := 0
	var cols := maxi(2, nx)
	var rows := maxi(2, nz)
	for ix in cols:
		var lx := lerpf(local_min.x, local_max.x, float(ix) / float(cols - 1))
		for iz in rows:
			var lz := lerpf(local_min.y, local_max.y, float(iz) / float(rows - 1))
			var offset := basis * Vector3(lx, 0.0, lz)
			var h := height_at(world, origin.x + offset.x, origin.z + offset.z)
			min_h = minf(min_h, h)
			max_h = maxf(max_h, h)
			total += h
			count += 1
	# Make sure the exact centre is included as well.
	var center_h := height_at(world, origin.x, origin.z)
	min_h = minf(min_h, center_h)
	max_h = maxf(max_h, center_h)
	total += center_h
	count += 1
	return {
		"min_y": min_h,
		"max_y": max_h,
		"avg_y": total / float(maxi(1, count)),
		"spread": max_h - min_h,
		"base_y": max_h + 0.02,
		"center": origin,
	}


## Height of the foundation bottom (local Y relative to a base at base_y) that
## reaches below the lowest terrain point under the footprint.
static func foundation_bottom_y(fit: Dictionary, base_y: float) -> float:
	var min_y := float(fit.get("min_y", base_y))
	return min_y - base_y - FOUNDATION_EMBED


## Matches an existing BoxMesh child to the terrain gap under the footprint.
## local_center is (x, z) in the parent's local space; top_y is the local Y of
## the foundation top (embedded into the structure base). Returns the bottom Y.
static func shape_foundation_mesh(mesh_instance: MeshInstance3D, fit: Dictionary, base_y: float, local_center: Vector2, size: Vector2, top_y: float = 0.05) -> float:
	if mesh_instance == null:
		return 0.0
	var bottom := foundation_bottom_y(fit, base_y)
	if bottom > top_y - 0.06:
		bottom = top_y - 0.06
	var height := maxf(0.08, top_y - bottom)
	var box := mesh_instance.mesh as BoxMesh
	if box == null:
		box = BoxMesh.new()
		mesh_instance.mesh = box
	box.size = Vector3(size.x, height, size.y)
	mesh_instance.position = Vector3(local_center.x, (top_y + bottom) * 0.5, local_center.y)
	return bottom


## Updates an existing static box collider child to cover the foundation gap.
static func shape_foundation_collider(body: StaticBody3D, shape: CollisionShape3D, fit: Dictionary, base_y: float, local_center: Vector2, size: Vector2, top_y: float = 0.05) -> float:
	if body == null or shape == null:
		return 0.0
	var bottom := foundation_bottom_y(fit, base_y)
	if bottom > top_y - 0.06:
		bottom = top_y - 0.06
	var height := maxf(0.08, top_y - bottom)
	var box := shape.shape as BoxShape3D
	if box == null:
		box = BoxShape3D.new()
		shape.shape = box
	box.size = Vector3(size.x, height, size.y)
	var center := Vector3(local_center.x, (top_y + bottom) * 0.5, local_center.y)
	shape.position = center
	body.position = Vector3.ZERO
	return center.y


## Creates a child MeshInstance3D for a terrain foundation skirt.
static func make_foundation_mesh(parent: Node3D, name: String, mat: Material, size: Vector2) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = name
	var box := BoxMesh.new()
	box.size = Vector3(size.x, 0.2, size.y)
	mesh.mesh = box
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mesh)
	return mesh


## Returns {valid, max_slope, worst_x, bad_ranges} for a wall line. A 1 m
## window along the wall (sampled every 0.25 m) may not rise/fall more than 1 m
## (45 degrees). bad_ranges are [from_x, to_x] distances along the wall.
static func wall_slope_report(world, start: Vector3, end: Vector3) -> Dictionary:
	var dx := end.x - start.x
	var dz := end.z - start.z
	var length := sqrt(dx * dx + dz * dz)
	if world == null or length < 0.01:
		return {"valid": true, "max_slope": 0.0, "worst_x": 0.0, "bad_ranges": [], "length": length}
	var dir_x := dx / length
	var dir_z := dz / length
	var window := minf(WALL_SLOPE_WINDOW, length)
	var step := minf(WALL_SLOPE_SAMPLE_STEP, window)
	var starts: Array[float] = []
	var x := 0.0
	while x < length - window - 0.0001:
		starts.append(x)
		x += step
	starts.append(maxf(0.0, length - window))
	var max_slope := 0.0
	var worst_x := 0.0
	var bad_ranges: Array = []
	for s in starts:
		var ax := start.x + dir_x * s
		var az := start.z + dir_z * s
		var bx := start.x + dir_x * (s + window)
		var bz := start.z + dir_z * (s + window)
		var ha := height_at(world, ax, az)
		var hb := height_at(world, bx, bz)
		var slope := absf(hb - ha) / maxf(window, 0.0001)
		if slope > max_slope:
			max_slope = slope
			worst_x = s + window * 0.5
		if slope > WALL_SLOPE_LIMIT + 0.0001:
			var r0 := s
			var r1 := s + window
			if not bad_ranges.is_empty():
				var last: Array = bad_ranges[bad_ranges.size() - 1]
				if r0 <= float(last[1]) + 0.001:
					last[1] = maxf(float(last[1]), r1)
					continue
			bad_ranges.append([r0, r1])
	return {
		"valid": bad_ranges.is_empty(),
		"max_slope": max_slope,
		"worst_x": worst_x,
		"bad_ranges": bad_ranges,
		"length": length,
	}


## Profile of the terrain along a wall for terrain-following columns.
## Returns {length, dir_x, dir_z, start_y, samples: PackedFloat32Array,
## max_slope, bad_ranges}. samples[i] is the terrain height at distance i*step.
static func wall_profile(world, start: Vector3, end: Vector3, step_length: float = 0.5) -> Dictionary:
	var dx := end.x - start.x
	var dz := end.z - start.z
	var length := sqrt(dx * dx + dz * dz)
	var start_y := height_at(world, start.x, start.z)
	if world == null or length < 0.01:
		return {
			"length": length,
			"dir_x": 0.0,
			"dir_z": 1.0,
			"start_y": start_y,
			"samples": PackedFloat32Array([start_y, start_y]),
			"max_slope": 0.0,
			"bad_ranges": [],
		}
	var dir_x := dx / length
	var dir_z := dz / length
	var step := maxf(0.25, step_length)
	var count := maxi(2, int(ceil(length / step)) + 1)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var max_slope := 0.0
	for i in count:
		var d := length * float(i) / float(count - 1)
		var px := start.x + dir_x * d
		var pz := start.z + dir_z * d
		samples[i] = height_at(world, px, pz)
		if i > 0:
			var seg_len := length / float(count - 1)
			max_slope = maxf(max_slope, absf(samples[i] - samples[i - 1]) / maxf(seg_len, 0.001))
	var report := wall_slope_report(world, start, end)
	var final_report := report
	final_report["samples"] = samples
	final_report["start_y"] = start_y
	final_report["dir_x"] = dir_x
	final_report["dir_z"] = dir_z
	final_report["max_local_slope"] = max_slope
	return final_report
