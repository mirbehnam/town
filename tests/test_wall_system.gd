extends Node

const WallDefinitionScript := preload("res://scripts/wall_definition.gd")
const NpcPathServiceScript := preload("res://scripts/npc_path_service.gd")
const TerrainFitScript := preload("res://scripts/terrain_fit.gd")
## Integration test for modular wall planning, horizontal layers, workers and save/load.

var main
var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var watchdog := Timer.new()
	watchdog.wait_time = 45.0
	watchdog.one_shot = true
	watchdog.ignore_time_scale = true
	watchdog.timeout.connect(func() -> void:
		print("WALL TEST TIMEOUT")
		get_tree().quit(2)
	)
	add_child(watchdog)
	watchdog.start()

	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(0.7).timeout
	main._start_game()
	main.set_physics_process(false)
	for plane in main.planes:
		plane.visible = false
		plane.set_physics_process(false)
	main._money = 2_000_000
	main._wood = 100
	main.warehouse_system.restore([{
		"pos": [2.0, main.world.height_at(2.0, -13.0), -13.0],
		"rot": 0.0,
		"quarters": [{"type": 2, "amount": 90}, {"type": -1, "amount": 0}, {"type": -1, "amount": 0}, {"type": -1, "amount": 0}],
	}])
	_check(main.build_base().get("built", false), "base is available for wall workers")
	_check(WallDefinitionScript.max_workers(10.0) == 5, "a 10 metre wall supports five workers")
	_check(absf(WallDefinitionScript.required_work(10.0, 0) - 25.0) < 0.01, "10 metres require 25 worker-hours")
	_check(WallDefinitionScript.stone_cost(10.0, 0) == 20, "10 metres cost 20 stone")
	_check(WallDefinitionScript.get_tier(2)["height"] > WallDefinitionScript.get_tier(0)["height"], "wall tiers have different heights")

	var wall = main.wall_system
	var start := Vector3.ZERO
	var finish := Vector3.ZERO
	for radius in [40.0, 55.0, 70.0]:
		for i in 16:
			var ang := TAU * float(i) / 16.0
			var p := Vector3(cos(ang) * radius, 0.0, sin(ang) * radius)
			p.y = main.world.height_at(p.x, p.z)
			wall.start_placing(0)
			wall.handle_click(p)
			wall.handle_click(p + Vector3(10.0, 0.0, 0.0))
			if wall.plan_valid:
				start = p
				finish = p + Vector3(10.0, 0.0, 0.0)
				break
		if wall.plan_valid:
			break
	_check(wall.plan_valid, "a flat clear route accepts the wall")
	_check(wall.get_plan_info().length() > 5, "wall plan info is generated")
	_check(wall.confirm_plan(), "wall project confirms after planning")
	_check(wall.projects.size() == 1, "one wall project is created")
	if wall.projects.is_empty():
		_finish()
		return
	var project = wall.projects[0]
	_check(project.length > 9.9 and project.length < 10.1, "wall project stores its length")
	_check(project.required_work == 25.0, "wall project uses required worker-hours")
	_check(project.get_worker_slots() == 5, "wall project exposes five work slots")
	_check(project._colliders[0].collision_layer == 0, "a planned wall does not block before construction starts")
	_check(project.get_path_blockers().is_empty(), "an unbuilt wall is not a path obstacle")
	# Terrain-conforming wall: every block column sits at or above its local
	# ground and each foundation column reaches below the terrain.
	var wall_blocks: int = int(project._blocks)
	var wall_block_w: float = float(project._block_w)
	var wall_conforms: bool = wall_blocks >= 3 and project._foundation.get_child_count() == wall_blocks
	if wall_conforms:
		for i in wall_blocks:
			var xc: float = (float(i) + 0.5) * wall_block_w
			var center_world: Vector3 = project.to_global(Vector3(xc, 0.0, 0.0))
			var ground_h: float = main.world.height_at(center_world.x, center_world.z)
			var col_base_offset: float = float(project._column_base_offsets[i])
			var base_world: float = project.global_position.y + col_base_offset
			if base_world < ground_h - 0.005:
				wall_conforms = false
			var fm := project._foundation.get_child(i) as MeshInstance3D
			if fm == null or not (fm.mesh is BoxMesh):
				wall_conforms = false
				break
			var fbox := fm.mesh as BoxMesh
			var f_bottom_world: float = project.global_position.y + fm.position.y - fbox.size.y * 0.5
			if f_bottom_world > ground_h - 0.15:
				wall_conforms = false
	_check(wall_conforms, "wall block columns sit on local terrain and foundations reach into the ground")
	_check(wall.assign_workers(0) == 4, "the four villagers are assigned to the wall")
	Engine.time_scale = 12.0
	var active_seen := false
	var progress_seen := false
	for i in 16:
		await get_tree().create_timer(0.5, true, false, true).timeout
		var summary: Dictionary = wall.get_project_summary(0)
		if int(summary["active_workers"]) > 0:
			active_seen = true
		if float(summary["progress"]) > 0.0:
			progress_seen = true
		if active_seen and progress_seen:
			break
	Engine.time_scale = 1.0
	_check(active_seen, "assigned villagers reach active wall slots")
	_check(progress_seen, "NPC work advances the wall project")

	var returning_npc = main.base_system.get_villagers()[0]
	returning_npc.stop_wall_task()
	_check(wall.assign_workers(0) >= 4, "a former wall worker who returned to the fire can be reclaimed")

	project.work_done = project.required_work * 0.5
	project.progress = 0.5
	project._refresh_visuals(true)
	var visible_layers := 0
	for layer in project._layer_nodes:
		if layer.visible:
			visible_layers += 1
	_check(visible_layers > 0 and visible_layers < project._layer_nodes.size(), "wall builds horizontal layers before the top")
	_check(project._colliders[0].collision_layer == 8 and project._colliders[0].position.y > 0.1, "partial wall has progressive collision")
	_check(project._top_node.visible == false, "top walkway waits for the final phases")
	var thickness := float(project.tier["thickness"])
	var side_a: Vector3 = project.to_global(Vector3(project.length * 0.5, 0.0, thickness * 0.5 + 2.2))
	var side_b: Vector3 = project.to_global(Vector3(project.length * 0.5, 0.0, -thickness * 0.5 - 2.2))
	var planned: Array = wall.plan_npc_route(side_a, [side_b])
	_check(planned.size() > 2, "villager path planning routes around a built wall")
	var wall_a := Vector2(project.start_pos.x, project.start_pos.z)
	var wall_b := Vector2(project.end_pos.x, project.end_pos.z)
	var clearance := thickness * 0.5 + NpcPathServiceScript.NPC_CAPSULE_RADIUS
	var keeps_clear := true
	for point in planned:
		var flat := Vector2(point.x, point.z)
		var closest := Geometry2D.get_closest_point_to_segment(flat, wall_a, wall_b)
		if flat.distance_to(closest) < clearance - 0.01:
			keeps_clear = false
			break
	_check(keeps_clear, "planned routes keep the villager capsule clear of the wall")
	project.progress = 1.0
	project._refresh_visuals(true)
	_check(project.get_path_blockers().size() == 2, "completed walls include the stair ramp in path blockers")
	project.progress = 0.5
	project._refresh_visuals(true)

	var saved_progress: float = project.progress
	main.save_path = "user://test_wall_save.json"
	main._save_game()
	wall.restore([])
	main._load_game()
	var restored = main.wall_system.projects[0] if not main.wall_system.projects.is_empty() else null
	_check(restored != null, "loading restores the wall project")
	if restored != null:
		_check(absf(float(restored.progress) - saved_progress) < 0.01, "loading preserves wall progress")

	# Start marker and snapping to an existing wall endpoint.
	var anchor: Vector3 = main.wall_system.projects[0].end_pos
	main.wall_system.start_placing(0)
	var hover_a := anchor + Vector3(8.0, 0.0, 8.0)
	var hover_b := anchor + Vector3(11.0, 0.0, 8.0)
	main.wall_system.update_aim(hover_a, Vector3.RIGHT)
	_check(main.wall_system._preview != null, "a wall ghost appears as soon as planning starts")
	var ghost_pos: Vector3 = main.wall_system._preview.global_position
	main.wall_system.update_aim(hover_b, Vector3.RIGHT)
	_check(main.wall_system._preview != null and main.wall_system._preview.global_position.distance_to(ghost_pos) > 0.5, "the wall ghost follows the player before the first click")
	main.wall_system.handle_click(anchor + Vector3(0.9, 0.0, 0.0))
	var fixed_start: Vector3 = main.wall_system.plan_start
	main.wall_system.update_aim(anchor + Vector3(8.0, 0.0, 0.0), Vector3.RIGHT)
	_check(main.wall_system.plan_start.distance_to(fixed_start) < 0.01, "the first click fixes the ghost start")
	_check(main.wall_system._preview != null, "the fixed wall ghost extends toward the aim")
	_check(main.wall_system._start_marker != null, "the wall start point gets a ghost marker")
	_check(Vector2(main.wall_system.plan_start.x - anchor.x, main.wall_system.plan_start.z - anchor.z).length() < 0.2, "the wall start snaps to a nearby wall")
	main.wall_system.cancel_planning()

	# --- Wall terrain slope limit (45 degrees over 1 m) --------------------
	var steep_a := Vector3(118.0, 0.0, 0.0)
	steep_a.y = main.world.height_at(steep_a.x, steep_a.z)
	var steep_b := Vector3(122.0, 0.0, 0.0)
	steep_b.y = main.world.height_at(steep_b.x, steep_b.z)
	var slope_report: Dictionary = TerrainFitScript.wall_slope_report(main.world, steep_a, steep_b)
	_check(not bool(slope_report.get("valid", true)), "a 1 m stretch steeper than 45 degrees is detected")
	_check(float(slope_report.get("max_slope", 0.0)) > 1.0, "the slope report gives a gradient above 1.0 (tan 45)")
	main.wall_system.start_placing(0)
	main.wall_system.handle_click(steep_a)
	main.wall_system.handle_click(steep_b)
	_check(not main.wall_system.plan_valid, "wall placement rejects a section with a 1 m slope above 45 degrees")
	_check(main.wall_system.plan_reason.contains("۴۵"), "the wall rejection explains the 45 degree slope limit")
	var bad_slices := 0
	for slice in main.wall_system._preview_slices:
		if is_instance_valid(slice) and slice.material_override == main.wall_system._preview_mat_bad:
			bad_slices += 1
	_check(bad_slices > 0, "the steep wall preview colours the offending section red")
	main.wall_system.cancel_planning()

	# --- Smarter pathfinding coverage -------------------------------------
	# Long wall (60 m) that extends far beyond the old start/target + 12 m box.
	var long_walls: Array = [{
		"a": Vector2(-30.0, 0.0), "b": Vector2(30.0, 0.0), "half_width": 0.3,
	}]
	var p_from := Vector3(0.0, 0.0, 0.8)
	var p_to := Vector3(0.0, 0.0, -0.8)
	var long_path: Array = NpcPathServiceScript.predict(p_from, p_to, long_walls, main.world)
	_check(long_path.size() > 2, "A* routes around a long wall outside the old search box")
	_check(NpcPathServiceScript.route_clear(p_from, long_path, long_walls), "the long-wall route keeps capsule clearance")
	var long_cost: float = NpcPathServiceScript.travel_distance(p_from, p_to, long_walls, main.world)
	_check(long_cost > 4.0 and long_cost < 120.0, "path cost reflects walking around the long wall")

	# Start hugging the wall: the first cell must be on the same side, never
	# snapped through the wall to the other side.
	var near_walls: Array = [{
		"a": Vector2(-6.0, 0.0), "b": Vector2(6.0, 0.0), "half_width": 0.3,
	}]
	var near_start := Vector3(0.0, 0.0, 0.75)
	var near_path: Array = NpcPathServiceScript.predict(near_start, Vector3(0.0, 0.0, -2.0), near_walls, main.world)
	_check(near_path.size() > 1, "a villager starting beside a wall still gets a route")
	_check(NpcPathServiceScript.route_clear(near_start, near_path, near_walls), "the route starting beside a wall never crosses it")
	if not near_path.is_empty():
		var first_point: Vector3 = near_path[0]
		_check(first_point.z > 0.0, "the first waypoint stays on the villager's side of the wall")

	# U-shaped enclosure open on the -Z side; the direct line from +Z crosses
	# the top wall, so A* must walk around and enter through the opening.
	var u_walls: Array = [
		{"a": Vector2(-3.0, -3.0), "b": Vector2(-3.0, 3.0), "half_width": 0.25},
		{"a": Vector2(3.0, -3.0), "b": Vector2(3.0, 3.0), "half_width": 0.25},
		{"a": Vector2(-3.0, 3.0), "b": Vector2(3.0, 3.0), "half_width": 0.25},
	]
	var u_from := Vector3(0.0, 0.0, 8.0)
	var u_to := Vector3(0.0, 0.0, 0.0)
	var u_path: Array = NpcPathServiceScript.predict(u_from, u_to, u_walls, main.world)
	_check(u_path.size() > 2, "A* finds the opening of a U-shaped wall layout")
	_check(NpcPathServiceScript.route_clear(u_from, u_path, u_walls), "the U-shaped route stays clear of every wall")

	# Fully enclosed target must fail safely (no wall-piercing fallback).
	var enclosed_walls: Array = [
		{"a": Vector2(-2.0, -2.0), "b": Vector2(2.0, -2.0), "half_width": 0.25},
		{"a": Vector2(2.0, -2.0), "b": Vector2(2.0, 2.0), "half_width": 0.25},
		{"a": Vector2(2.0, 2.0), "b": Vector2(-2.0, 2.0), "half_width": 0.25},
		{"a": Vector2(-2.0, 2.0), "b": Vector2(-2.0, -2.0), "half_width": 0.25},
	]
	var enclosed: Array = NpcPathServiceScript.predict(Vector3(0.0, 0.0, 7.0), Vector3(0.0, 0.0, 0.0), enclosed_walls, main.world)
	_check(enclosed.is_empty(), "an enclosed target returns no unsafe route")

	# Real built wall: stale direct routes are rejected, the planned detour
	# and the base/task-board helpers see the same wall.
	if restored != null:
		var rp = main.wall_system.projects[0]
		var r_thickness := float(rp.tier["thickness"])
		var r_side_a: Vector3 = rp.to_global(Vector3(rp.length * 0.5, 0.0, r_thickness * 0.5 + 2.2))
		var r_side_b: Vector3 = rp.to_global(Vector3(rp.length * 0.5, 0.0, -r_thickness * 0.5 - 2.2))
		_check(not main.wall_system.is_route_clear(r_side_a, [r_side_b]), "route validation rejects a stale path across a built wall")
		var replanned: Array = main.wall_system.plan_npc_route(r_side_a, [r_side_b])
		_check(replanned.size() > 2 and main.wall_system.is_route_clear(r_side_a, replanned), "the planned route passes route validation")
		var straight := Vector2(r_side_a.x - r_side_b.x, r_side_a.z - r_side_b.z).length()
		_check(float(main.base_system.npc_path_cost(r_side_a, r_side_b)) > straight + 1.0, "the base exposes wall-aware path cost for target selection")
		_check(main.base_system._villagers._task_board._path_cost_provider.is_valid(), "the task board receives the wall-aware path cost provider")

		# Villager holding a stale direct route must hold and re-plan instead
		# of pushing into the wall.
		var path_npc = main.base_system.get_villagers()[0]
		var old_npc_pos: Vector3 = path_npc.global_position
		path_npc.global_position = r_side_a
		path_npc._purpose = "tree"
		path_npc._route = [r_side_b]
		path_npc._route_blocked_timer = 10.0
		path_npc._route_blocked_attempts = 0
		for i in 8:
			path_npc._move_along_route(0.05)
		_check(path_npc.global_position.distance_to(r_side_a) < 0.08, "a villager holds instead of pushing into a newly blocking wall")
		path_npc._route_blocked_timer = 0.0
		path_npc._move_along_route(0.05)
		_check(path_npc._route.size() > 1 and main.base_system.is_npc_route_clear(path_npc.global_position, path_npc._route), "the villager re-plans a wall-clear route when its cached route is blocked")

		# Walk a second villager around the real wall and verify every sampled
		# position keeps the capsule clear and the far side is reached.
		var walk_npc = main.base_system.get_villagers()[1]
		var walk_old_pos: Vector3 = walk_npc.global_position
		walk_npc.global_position = r_side_a
		var walk_route: Array = main.wall_system.plan_npc_route(r_side_a, [r_side_b])
		walk_npc._route = walk_route.duplicate()
		walk_npc._purpose = "tree"
		walk_npc._route_blocked_timer = 0.0
		walk_npc._route_blocked_attempts = 0
		var wall_a2 := Vector2(rp.start_pos.x, rp.start_pos.z)
		var wall_b2 := Vector2(rp.end_pos.x, rp.end_pos.z)
		var min_clearance := INF
		var walked_around := false
		for i in 900:
			walk_npc._move_along_route(0.05)
			var walk_flat := Vector2(walk_npc.global_position.x, walk_npc.global_position.z)
			var closest_wall := Geometry2D.get_closest_point_to_segment(walk_flat, wall_a2, wall_b2)
			min_clearance = minf(min_clearance, walk_flat.distance_to(closest_wall))
			if walk_flat.distance_to(Vector2(r_side_b.x, r_side_b.z)) < 1.2:
				walked_around = true
				break
		_check(min_clearance >= r_thickness * 0.5 + NpcPathServiceScript.NPC_CAPSULE_RADIUS - 0.05, "the walking NPC keeps its capsule clear of the wall")
		_check(walked_around, "the villager walks around the wall to the other side")
		walk_npc._route = []
		walk_npc._purpose = ""
		walk_npc.global_position = walk_old_pos
		path_npc._route = []
		path_npc._purpose = ""
		path_npc.global_position = old_npc_pos

	if FileAccess.file_exists(main.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(main.save_path))
	_finish()


func _finish() -> void:
	if _failures == 0:
		print("WALL TESTS PASSED")
	else:
		print("WALL TESTS FAILED: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)
