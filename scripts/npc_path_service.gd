class_name NpcPathService
extends RefCounted
## Grid A* used by villagers to plan around built walls before they start walking.
## The grid includes the relevant wall network (not just the start/target box), and
## the start/goal cells are snapped only to free cells reachable by a clear 2D line,
## so a villager can never pick a first waypoint on the far side of a wall.
## See docs/NPC_PATHING.md for the contract.

const CELL := 1.0
const MAX_CELLS := 96
const BOUNDS_MARGIN := 8.0
const RELEVANT_MARGIN := 26.0
const NPC_CAPSULE_RADIUS := 0.29
const GRID_MARGIN := 0.38
const LINE_MARGIN := 0.1
const SOLID_HEIGHT := 0.4
const SEARCH_RADIUS_CELLS := 14
const MAX_LEG_COST := 100000.0


static func predict(from: Vector3, target: Vector3, projects: Array, world) -> Array:
	var obstacles := _collect_obstacles(projects)
	if obstacles.is_empty():
		return [target]
	if _line_clear(from, target, obstacles):
		var direct := target
		direct.y = world.height_at(direct.x, direct.z) if world != null else target.y
		return [direct]

	# Include every obstacle that can affect this leg (the wall network plus
	# its ends), then add enough margin to walk around the ends.
	var core := Rect2(
		Vector2(minf(from.x, target.x), minf(from.z, target.z)),
		Vector2(absf(target.x - from.x), absf(target.z - from.z))
	).grow(RELEVANT_MARGIN)
	var relevant: Array = []
	for obstacle in obstacles:
		var a: Vector2 = obstacle["a"]
		var b: Vector2 = obstacle["b"]
		if core.has_point(a) or core.has_point(b) or _segment_rect_intersects(a, b, core):
			relevant.append(obstacle)
	if relevant.is_empty():
		relevant = obstacles
	var bounds := Rect2(
		Vector2(minf(from.x, target.x), minf(from.z, target.z)),
		Vector2(absf(target.x - from.x), absf(target.z - from.z))
	).abs()
	for obstacle in relevant:
		bounds = bounds.expand(obstacle["a"] as Vector2)
		bounds = bounds.expand(obstacle["b"] as Vector2)
	bounds = bounds.grow(BOUNDS_MARGIN)

	var min_x := bounds.position.x
	var min_z := bounds.position.y
	var max_x := bounds.end.x
	var max_z := bounds.end.y
	var cell := CELL
	var width := int(ceil((max_x - min_x) / cell))
	var height := int(ceil((max_z - min_z) / cell))
	while width * height > MAX_CELLS * MAX_CELLS:
		cell *= 1.3
		width = int(ceil((max_x - min_x) / cell))
		height = int(ceil((max_z - min_z) / cell))
	width = maxi(width, 3)
	height = maxi(height, 3)

	var blocked := PackedByteArray()
	blocked.resize(width * height)
	blocked.fill(0)
	var grid_inflation := NPC_CAPSULE_RADIUS + GRID_MARGIN
	for obstacle in obstacles:
		_mark_wall(
			blocked, width, height, min_x, min_z, cell,
			obstacle["a"], obstacle["b"], float(obstacle["half_width"]) + grid_inflation
		)

	var start := _nearest_free_connected(blocked, width, height, min_x, min_z, cell, from, obstacles)
	var goal := _nearest_free_connected(blocked, width, height, min_x, min_z, cell, target, obstacles)
	if start.x == -999 or goal.x == -999:
		return []
	var path_cells := _a_star(blocked, width, height, start, goal)
	if path_cells.is_empty():
		return []

	var points: Array = [from]
	for idx in path_cells:
		var cx: int = int(idx) % width
		var cz: int = int(idx) / width
		var p := Vector3(min_x + (float(cx) + 0.5) * cell, 0.0, min_z + (float(cz) + 0.5) * cell)
		p.y = world.height_at(p.x, p.z) if world != null else from.y
		if points[points.size() - 1].distance_to(p) > 0.08:
			points.append(p)
	points = _smooth(points, obstacles)
	if points.size() > 1 and points[0].distance_to(from) < 0.01:
		points.pop_front()
	if points.is_empty():
		return []

	var end := target
	end.y = world.height_at(end.x, end.z) if world != null else target.y
	if _point_clear(end, obstacles) and _line_clear(points[points.size() - 1], end, obstacles):
		if points[points.size() - 1].distance_to(end) > 0.35:
			points.append(end)
		else:
			points[points.size() - 1] = end

	# Safety gate: never hand back a route whose segments cut a wall's
	# clearance. If smoothing somehow produced one, drop it and let the caller
	# re-plan/wait instead of walking the NPC into the wall.
	if not route_clear(from, points, projects):
		return []
	return points


## True when every segment from `from` through `route` keeps the villager
## capsule clear of every built wall footprint.
static func route_clear(from: Vector3, route: Array, projects: Array) -> bool:
	var obstacles := _collect_obstacles(projects)
	if obstacles.is_empty():
		return true
	var current := from
	# Slightly tighter than the planning margin so a villager standing close
	# to a wall can still start a route that walks away from it; the capsule
	# itself still never touches the wall footprint.
	var clearance := NPC_CAPSULE_RADIUS + 0.04
	for point in route:
		var p: Vector3 = point
		if not _line_clear(current, p, obstacles, clearance):
			return false
		current = p
	return true


## Shortest flat path length along the navigable route. Returns INF when no
## route exists, so target selection can reject enclosed trees/slots instead of
## picking the nearest one behind a wall.
static func travel_distance(from: Vector3, target: Vector3, projects: Array, world) -> float:
	var obstacles := _collect_obstacles(projects)
	if obstacles.is_empty():
		return Vector2(target.x - from.x, target.z - from.z).length()
	var path := predict(from, target, projects, world)
	if path.is_empty():
		return INF
	var total := 0.0
	var previous := from
	for point in path:
		var p: Vector3 = point
		total += Vector2(p.x - previous.x, p.z - previous.z).length()
		previous = p
	return minf(total, MAX_LEG_COST)


static func _collect_obstacles(projects: Array) -> Array:
	var out: Array = []
	for project in projects:
		if project == null:
			continue
		# Plain dictionaries make the service testable without scene projects.
		if project is Dictionary:
			var raw: Dictionary = project
			if raw.has("a") and raw.has("b"):
				out.append({
					"a": raw["a"] as Vector2,
					"b": raw["b"] as Vector2,
					"half_width": float(raw.get("half_width", 0.2)),
				})
			continue
		if project.has_method("get_path_blockers"):
			if project.has_method("has_solid_collision") and not project.has_solid_collision():
				continue
			var blockers: Array = project.get_path_blockers()
			for blocker in blockers:
				out.append(blocker)
		else:
			if project.get_built_height() < SOLID_HEIGHT:
				continue
			out.append({
				"a": Vector2(project.start_pos.x, project.start_pos.z),
				"b": Vector2(project.end_pos.x, project.end_pos.z),
				"half_width": float(project.tier["thickness"]) * 0.5,
			})
	return out


static func _mark_wall(blocked: PackedByteArray, width: int, height: int, min_x: float, min_z: float, cell: float, a: Vector2, b: Vector2, radius: float) -> void:
	var min_cx := maxi(0, int(floor((minf(a.x, b.x) - radius - min_x) / cell)))
	var max_cx := mini(width - 1, int(ceil((maxf(a.x, b.x) + radius - min_x) / cell)))
	var min_cz := maxi(0, int(floor((minf(a.y, b.y) - radius - min_z) / cell)))
	var max_cz := mini(height - 1, int(ceil((maxf(a.y, b.y) + radius - min_z) / cell)))
	for cz in range(min_cz, max_cz + 1):
		for cx in range(min_cx, max_cx + 1):
			var p := Vector2(min_x + (float(cx) + 0.5) * cell, min_z + (float(cz) + 0.5) * cell)
			if _distance_to_segment(p, a, b) <= radius:
				blocked[cz * width + cx] = 1


static func _distance_to_segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
	return point.distance_to(closest)


static func _point_clear(point: Vector3, obstacles: Array) -> bool:
	var p := Vector2(point.x, point.z)
	var clearance := NPC_CAPSULE_RADIUS + LINE_MARGIN
	for obstacle in obstacles:
		if _distance_to_segment(p, obstacle["a"], obstacle["b"]) <= float(obstacle["half_width"]) + clearance:
			return false
	return true


static func _line_clear(a: Vector3, b: Vector3, obstacles: Array, clearance_override: float = -1.0) -> bool:
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var clearance := NPC_CAPSULE_RADIUS + LINE_MARGIN if clearance_override <= 0.0 else clearance_override
	for obstacle in obstacles:
		var closest := Geometry2D.get_closest_points_between_segments(a2, b2, obstacle["a"], obstacle["b"])
		if closest.size() == 2 and closest[0].distance_to(closest[1]) <= float(obstacle["half_width"]) + clearance:
			return false
	return true


static func _segment_rect_intersects(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	if rect.has_point(a) or rect.has_point(b):
		return true
	var p0 := rect.position
	var p1 := Vector2(rect.end.x, rect.position.y)
	var p2 := rect.end
	var p3 := Vector2(rect.position.x, rect.end.y)
	for edge in [[p0, p1], [p1, p2], [p2, p3], [p3, p0]]:
		if Geometry2D.segment_intersects_segment(a, b, edge[0], edge[1]) != null:
			return true
	return false


static func _cell_of(value: float, min_value: float, cell: float) -> int:
	return int(floor((value - min_value) / cell))


static func _cell_center(cx: int, cz: int, min_x: float, min_z: float, cell: float) -> Vector3:
	return Vector3(min_x + (float(cx) + 0.5) * cell, 0.0, min_z + (float(cz) + 0.5) * cell)


## Nearest free cell whose centre can be reached from `pos` without crossing a
## wall. This is what prevents the old bug where a start cell inside the wall's
## inflation band snapped to the far side and the villager immediately walked
## into the wall.
static func _nearest_free_connected(blocked: PackedByteArray, width: int, height: int, min_x: float, min_z: float, cell: float, pos: Vector3, obstacles: Array) -> Vector2i:
	var cx := clampi(_cell_of(pos.x, min_x, cell), 0, width - 1)
	var cz := clampi(_cell_of(pos.z, min_z, cell), 0, height - 1)
	if blocked[cz * width + cx] == 0:
		var centre := _cell_center(cx, cz, min_x, min_z, cell)
		centre.y = pos.y
		if _line_clear(pos, centre, obstacles, NPC_CAPSULE_RADIUS + 0.05):
			return Vector2i(cx, cz)
	var best := Vector2i(-999, -999)
	var best_dist := INF
	for radius in range(1, SEARCH_RADIUS_CELLS + 1):
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if absi(dx) != radius and absi(dz) != radius:
					continue
				var nx: int = cx + int(dx)
				var nz: int = cz + int(dz)
				if nx < 0 or nx >= width or nz < 0 or nz >= height:
					continue
				if blocked[nz * width + nx] == 1:
					continue
				var centre := _cell_center(nx, nz, min_x, min_z, cell)
				centre.y = pos.y
				if not _line_clear(pos, centre, obstacles, NPC_CAPSULE_RADIUS + 0.05):
					continue
				var d := Vector2(centre.x - pos.x, centre.z - pos.z).length()
				if d < best_dist:
					best_dist = d
					best = Vector2i(nx, nz)
		if best.x != -999:
			return best
	return Vector2i(-999, -999)


static func _a_star(blocked: PackedByteArray, width: int, height: int, start: Vector2i, goal: Vector2i) -> Array:
	var count := width * height
	var g := PackedFloat32Array()
	g.resize(count)
	g.fill(INF)
	var f := PackedFloat32Array()
	f.resize(count)
	f.fill(INF)
	var came := PackedInt32Array()
	came.resize(count)
	came.fill(-1)
	var closed := PackedByteArray()
	closed.resize(count)
	closed.fill(0)
	var start_idx := start.y * width + start.x
	var goal_idx := goal.y * width + goal.x
	g[start_idx] = 0.0
	f[start_idx] = _heuristic(start, goal)
	var open: Array[int] = [start_idx]
	while not open.is_empty():
		var best_pos := 0
		var best_f := INF
		for i in open.size():
			var idx := open[i]
			if f[idx] < best_f:
				best_f = f[idx]
				best_pos = i
		var current := open[best_pos]
		open.remove_at(best_pos)
		if current == goal_idx:
			break
		if closed[current] == 1:
			continue
		closed[current] = 1
		var cx := current % width
		var cz := int(current / width)
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				if dx == 0 and dz == 0:
					continue
				var nx: int = cx + int(dx)
				var nz: int = cz + int(dz)
				if nx < 0 or nx >= width or nz < 0 or nz >= height:
					continue
				var ni: int = nz * width + nx
				if blocked[ni] == 1 or closed[ni] == 1:
					continue
				# No diagonal corner cutting: both orthogonal cells must be free.
				if dx != 0 and dz != 0:
					if blocked[cz * width + nx] == 1 or blocked[nz * width + cx] == 1:
						continue
				var step := 1.4142 if dx != 0 and dz != 0 else 1.0
				var tentative := g[current] + step
				if tentative >= g[ni]:
					continue
				came[ni] = current
				g[ni] = tentative
				f[ni] = tentative + _heuristic(Vector2i(nx, nz), goal)
				if not open.has(ni):
					open.append(ni)
	if came[goal_idx] == -1 and goal_idx != start_idx:
		return []
	var cells: Array[int] = []
	var cur := goal_idx
	while cur != -1:
		cells.append(cur)
		if cur == start_idx:
			break
		cur = came[cur]
	cells.reverse()
	return cells


static func _heuristic(a: Vector2i, b: Vector2i) -> float:
	return Vector2(float(a.x - b.x), float(a.y - b.y)).length()


static func _smooth(points: Array, obstacles: Array) -> Array:
	if points.size() <= 2:
		return points
	var out: Array = [points[0]]
	var i := 0
	while i < points.size() - 1:
		var best := i + 1
		for j in range(points.size() - 1, i + 1, -1):
			if _line_clear(points[i], points[j], obstacles):
				best = j
				break
		out.append(points[best])
		i = best
	return out
