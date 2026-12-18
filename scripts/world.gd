class_name DesertWorld
extends Node3D
## Procedural desert emplacement: dunes, mesa ring, sandbag ring, clutter and flag.

const SIZE: float = 4080.0
const INNER_SIZE: float = 1360.0
const INNER_HALF: float = 680.0
const SEGMENTS: int = 511 # full-map minimap grid (map_texture_size = SEGMENTS + 1)
const INNER_SEGMENTS: int = 340
const OUTER_CELL: float = 16.0
const SEAM_OVERLAP: float = 32.0
const MESA_COUNT: int = 34
const SECOND_SITE := Vector2(-260.0, -220.0)
const SECOND_PAD_RADIUS := 48.0
const SECOND_PAD_BLEND := 24.0
const CASTLE_SITE_RADIUS := 95.0
const CASTLE_SITE_BLEND := 45.0
## Five large empty clearings reserved for LAN players' default castles.
## IDs 1..5 are chosen from the Stronghold-style LAN menu; single-player keeps
## every clearing empty.
const CASTLE_SITES := [
	{"id": 1, "name": "قلعه‌گاه ۱ — شرق", "x": 1269.0, "z": 462.0},
	{"id": 2, "name": "قلعه‌گاه ۲ — جنوب", "x": -47.0, "z": 1349.0},
	{"id": 3, "name": "قلعه‌گاه ۳ — غرب", "x": -1300.0, "z": 381.0},
	{"id": 4, "name": "قلعه‌گاه ۴ — شمال‌غرب", "x": -755.0, "z": -1120.0},
	{"id": 5, "name": "قلعه‌گاه ۵ — شمال‌شرق", "x": 831.0, "z": -1056.0},
]
const LAKE_CENTER := Vector2(470.0, 470.0)
const LAKE_RADIUS := 270.0
const LAKE_BLEND := 70.0
const LAKE_DEPTH := 5.5
const WATER_Y := 6.0
const RIVER_POINTS := [
	Vector2(-675.0, 520.0), Vector2(-520.0, 480.0), Vector2(-360.0, 430.0),
	Vector2(-230.0, 470.0), Vector2(-110.0, 440.0), Vector2(10.0, 485.0),
	Vector2(120.0, 455.0), Vector2(230.0, 470.0),
]
const RIVER_HALF_WIDTH := 9.0
const RIVER_BANK_BLEND := 20.0
const MOUNTAIN_CLUSTERS := [
	Vector2(-480.0, -400.0),
	Vector2(530.0, -430.0),
	Vector2(-540.0, 370.0),
]
const TRACK_POINTS := [
	Vector2(-10.0, -46.0), Vector2(-6.0, -30.0), Vector2(-2.0, -16.0), Vector2(0.0, -6.0),
	Vector2(1.5, 4.0), Vector2(5.0, 16.0), Vector2(12.0, 30.0), Vector2(24.0, 46.0),
	Vector2(42.0, 66.0), Vector2(66.0, 92.0), Vector2(96.0, 124.0), Vector2(130.0, 160.0),
	Vector2(170.0, 205.0), Vector2(215.0, 260.0), Vector2(265.0, 320.0),
]

var mesa_colliders: Array[Dictionary] = []
var trees: Array[Dictionary] = []
var rock_obstacles: Array[Dictionary] = []
var map_texture: ImageTexture
var map_texture_size: int = 0

var _base_noise := FastNoiseLite.new()
var _detail_noise := FastNoiseLite.new()
var _ridge_noise := FastNoiseLite.new()
var _tint_noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _second_pad_y: float = 0.0
var _castle_site_heights: PackedFloat32Array = PackedFloat32Array()
var _castle_roads: Array = []
var _river_beds: Array[float] = []
var _peaks: Array = [] # {c: Vector2, r: float, h: float, main: bool}
var _main_peak_indices: Array[int] = []
var _summit_totals: Array[float] = []
var _mountain_paths: Array = [] # {pts: PackedVector2Array, hs: PackedFloat32Array, center: Vector2, radius: float}

var _beacon: MeshInstance3D
var _time: float = 0.0


func _ready() -> void:
	_rng.seed = 4471
	_setup_noise()
	_second_pad_y = _average_raw_height(SECOND_SITE, 26.0)
	_setup_castle_sites()
	_setup_river_profile()
	_setup_mountain_peaks()
	_build_terrain()
	_build_mesas()
	_build_water()
	_build_river()
	_build_scatter()
	_build_grass()
	_build_nature()
	_build_second_area()
	_build_castle_site_rings()
	_build_emplacement()
	_build_dust()


func _process(delta: float) -> void:
	_time += delta
	if _beacon != null:
		var mat := _beacon.get_active_material(0) as StandardMaterial3D
		if mat != null:
			mat.emission_energy_multiplier = 1.0 + maxf(0.0, sin(_time * 2.4)) * 5.0
	_update_trees(delta)


func track_distance(x: float, z: float) -> float:
	# The road only matters within this expanded bounding box. Returning a large
	# distance elsewhere keeps terrain generation and placement checks cheap.
	if x < -30.0 or x > 285.0 or z < -66.0 or z > 340.0:
		return 100.0
	var best := INF
	for i in TRACK_POINTS.size() - 1:
		var a: Vector2 = TRACK_POINTS[i]
		var b: Vector2 = TRACK_POINTS[i + 1]
		var ab := b - a
		var len2 := ab.length_squared()
		var t := clampf(((x - a.x) * ab.x + (z - a.y) * ab.y) / len2, 0.0, 1.0)
		var p := a + ab * t
		var d := Vector2(p.x - x, p.y - z).length()
		if d < best:
			best = d
	return best


func _track_distance(x: float, z: float) -> float:
	return track_distance(x, z)


func height_at(x: float, z: float) -> float:
	var h := _raw_height_at(x, z)
	var lake_d := Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length()
	if lake_d < LAKE_RADIUS + LAKE_BLEND:
		var bed := _lake_bed_height(lake_d)
		var lake_t := 1.0 - smoothstep(LAKE_RADIUS, LAKE_RADIUS + LAKE_BLEND, lake_d)
		h = lerpf(h, bed, lake_t)
	h += _mountain_height(x, z)
	h = _apply_summit_plateaus_and_paths(x, z, h)
	# Second-castle pad flattening runs after mountains so foothills from the
	# NW cluster cannot tilt the clearing.
	var pad_d := Vector2(x - SECOND_SITE.x, z - SECOND_SITE.y).length()
	var pad_t := 1.0 - smoothstep(SECOND_PAD_RADIUS, SECOND_PAD_RADIUS + SECOND_PAD_BLEND, pad_d)
	if pad_t > 0.0:
		h = lerpf(h, _second_pad_y, pad_t)
	# Five large LAN castle clearings: wide flat pads with a smooth blend rim.
	if not _castle_site_heights.is_empty():
		var max_pad := CASTLE_SITE_RADIUS + CASTLE_SITE_BLEND
		for si in CASTLE_SITES.size():
			var site: Dictionary = CASTLE_SITES[si]
			var dx := x - float(site["x"])
			var dz := z - float(site["z"])
			if absf(dx) > max_pad or absf(dz) > max_pad:
				continue
			var sd := sqrt(dx * dx + dz * dz)
			if sd < max_pad:
				var st := 1.0 - smoothstep(CASTLE_SITE_RADIUS, max_pad, sd)
				h = lerpf(h, _castle_site_heights[si], st)
	if x > -700.0 and x < 280.0 and z > 370.0 and z < 580.0 and not _river_beds.is_empty():
		var rb := _river_distance_and_bed(x, z)
		if rb.x < RIVER_BANK_BLEND:
			var f := smoothstep(RIVER_HALF_WIDTH, RIVER_BANK_BLEND, rb.x)
			h = lerpf(rb.y, h, f)
	return h


func _setup_castle_sites() -> void:
	_castle_site_heights.resize(CASTLE_SITES.size())
	_castle_roads.clear()
	for i in CASTLE_SITES.size():
		var site: Dictionary = CASTLE_SITES[i]
		var center := Vector2(float(site["x"]), float(site["z"]))
		_castle_site_heights[i] = _average_raw_height(center, 28.0)
		var dir := center.normalized() if center.length_squared() > 0.001 else Vector2.RIGHT
		var start := dir * 120.0
		var finish := center - dir * (CASTLE_SITE_RADIUS - 12.0)
		_castle_roads.append([start, finish])


func get_castle_sites() -> Array:
	var out: Array = []
	for i in CASTLE_SITES.size():
		var site: Dictionary = CASTLE_SITES[i]
		var y: float = _castle_site_heights[i] if i < _castle_site_heights.size() else height_at(float(site["x"]), float(site["z"]))
		out.append({
			"id": int(site["id"]),
			"name": String(site["name"]),
			"x": float(site["x"]),
			"z": float(site["z"]),
			"y": y,
			"radius": CASTLE_SITE_RADIUS,
		})
	return out


func get_castle_site_by_id(site_id: int) -> Dictionary:
	for site in get_castle_sites():
		if int(site["id"]) == site_id:
			return site
	return {}


func get_castle_site_position(site_id: int) -> Vector3:
	var site := get_castle_site_by_id(site_id)
	if site.is_empty():
		return Vector3.ZERO
	return Vector3(float(site["x"]), float(site["y"]), float(site["z"]))


func _castle_site_distance(x: float, z: float) -> float:
	var best := INF
	for site in CASTLE_SITES:
		var d := Vector2(x - float(site["x"]), z - float(site["z"])).length()
		if d < best:
			best = d
	return best


func _castle_road_distance(x: float, z: float) -> float:
	var best := INF
	for i in _castle_roads.size():
		var seg: Array = _castle_roads[i]
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var ab := b - a
		var len2 := maxf(ab.length_squared(), 0.001)
		var t := clampf(((x - a.x) * ab.x + (z - a.y) * ab.y) / len2, 0.0, 1.0)
		var p := a + ab * t
		var d := Vector2(p.x - x, p.y - z).length()
		if d < best:
			best = d
	return best


func _setup_river_profile() -> void:
	# Bed heights descend toward the lake; each point is also cut ~2 m below
	# the local raw terrain so the channel reads even where dunes cross it.
	_river_beds.clear()
	var count := RIVER_POINTS.size()
	for i in count:
		_river_beds.append(0.0)
	_river_beds[count - 1] = WATER_Y - 1.8
	for i in range(count - 2, -1, -1):
		var p: Vector2 = RIVER_POINTS[i]
		var local_cut: float = _raw_height_at(p.x, p.y) - 2.0
		_river_beds[i] = maxf(local_cut, _river_beds[i + 1] + 0.5)


## Returns Vector2(distance_to_channel, bed_height_at_closest_point).
func _river_distance_and_bed(x: float, z: float) -> Vector2:
	var best := Vector2(INF, 0.0)
	for i in RIVER_POINTS.size() - 1:
		var a: Vector2 = RIVER_POINTS[i]
		var b: Vector2 = RIVER_POINTS[i + 1]
		var ab := b - a
		var len2 := ab.length_squared()
		var t := clampf(((x - a.x) * ab.x + (z - a.y) * ab.y) / maxf(len2, 0.001), 0.0, 1.0)
		var p := a + ab * t
		var d := Vector2(p.x - x, p.y - z).length()
		if d < best.x:
			best = Vector2(d, lerpf(_river_beds[i], _river_beds[i + 1], t))
	return best


func _lake_bed_height(dist: float) -> float:
	var t := clampf(dist / LAKE_RADIUS, 0.0, 1.0)
	var profile := 0.5 + 0.5 * cos(PI * t)
	return WATER_Y - LAKE_DEPTH * profile


# --- Heightfield mountains: massive walkable peaks baked into height_at ---
# Godot has no built-in terrain; the standard approach is an analytic
# heightfield (FastNoiseLite FBM/ridged) driving mesh + physics + gameplay
# queries from one function, so peaks are solid and walkable everywhere.

func _setup_mountain_peaks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	_peaks.clear()
	_main_peak_indices.clear()
	_summit_totals.clear()
	for cluster in MOUNTAIN_CLUSTERS:
		var center: Vector2 = cluster
		var main_c := center + Vector2(rng.randf_range(-30.0, 30.0), rng.randf_range(-30.0, 30.0))
		main_c.x = clampf(main_c.x, -600.0, 600.0)
		main_c.y = clampf(main_c.y, -600.0, 600.0)
		_peaks.append({
			"c": main_c,
			"r": rng.randf_range(165.0, 195.0),
			"h": rng.randf_range(115.0, 135.0),
			"main": true,
		})
		_main_peak_indices.append(_peaks.size() - 1)
		for s in 3:
			var ang := rng.randf_range(0.0, TAU)
			var dist := rng.randf_range(190.0, 260.0)
			var sc: Vector2 = main_c + Vector2(cos(ang) * dist, sin(ang) * dist)
			sc.x = clampf(sc.x, -625.0, 625.0)
			sc.y = clampf(sc.y, -625.0, 625.0)
			_peaks.append({
				"c": sc,
				"r": rng.randf_range(105.0, 150.0),
				"h": rng.randf_range(28.0, 48.0),
				"main": false,
			})
	for mi in _main_peak_indices.size():
		var p: Dictionary = _peaks[_main_peak_indices[mi]]
		var c: Vector2 = p["c"]
		_summit_totals.append(_raw_height_at(c.x, c.y) + _mountain_height(c.x, c.y))
	_setup_mountain_paths(rng)


func _mountain_height(x: float, z: float) -> float:
	var total := 0.0
	for p in _peaks:
		var c: Vector2 = p["c"]
		var r: float = float(p["r"])
		var dx := x - c.x
		var dz := z - c.y
		var d2 := dx * dx + dz * dz
		var reach := r * 1.05
		if d2 > reach * reach:
			continue
		var t := clampf(sqrt(d2) / r, 0.0, 1.0)
		var shape := pow(maxf(0.0, 1.0 - t * t), 1.5)
		var ridge_raw := 0.88 + 0.24 * (0.5 + 0.5 * _ridge_noise.get_noise_2d(x * 2.2, z * 2.2))
		# Fade the crag modulation out near the summit so the top never
		# dips below its own rim into a crater.
		var ridge := lerpf(1.0, ridge_raw, smoothstep(0.05, 0.4, t))
		total += float(p["h"]) * shape * ridge
	return total


func _setup_mountain_paths(rng: RandomNumberGenerator) -> void:
	_mountain_paths.clear()
	for mi in _main_peak_indices.size():
		var p: Dictionary = _peaks[_main_peak_indices[mi]]
		var center: Vector2 = p["c"]
		var radius: float = float(p["r"])
		var pts := PackedVector2Array()
		var hs := PackedFloat32Array()
		var ang := rng.randf_range(0.0, TAU)
		var start_ang := ang
		var total_sweep := TAU * 2.6
		while ang < start_ang + total_sweep:
			var frac := (ang - start_ang) / total_sweep
			var rr := lerpf(radius * 0.95, 8.0, frac)
			var pos2 := center + Vector2(cos(ang), sin(ang)) * rr
			pts.append(pos2)
			hs.append(_raw_height_at(pos2.x, pos2.y) + _mountain_height(pos2.x, pos2.y))
			ang += 4.2 / maxf(rr, 6.0)
		# Smooth the sampled terrain heights along the spiral, then enforce a
		# gentle monotonic climb. The spiral mostly traverses contours, so
		# the bench stays close to the natural slope (no deep trench ring).
		for pass_i in 2:
			var smoothed := hs.duplicate()
			for i in range(1, hs.size() - 1):
				smoothed[i] = (hs[i - 1] + hs[i] * 2.0 + hs[i + 1]) * 0.25
			hs = smoothed
		for i in range(1, hs.size()):
			var seg2 := pts[i].distance_to(pts[i - 1])
			var min_h: float = hs[i - 1] + seg2 * 0.04
			if hs[i] < min_h:
				hs[i] = min_h
		_mountain_paths.append({
			"pts": pts,
			"hs": hs,
			"center": center,
			"radius": radius,
		})


func _apply_summit_plateaus_and_paths(x: float, z: float, h: float) -> float:
	for mi in _main_peak_indices.size():
		var p: Dictionary = _peaks[_main_peak_indices[mi]]
		var c: Vector2 = p["c"]
		var d := Vector2(x - c.x, z - c.y).length()
		if d < 12.0:
			var t := 1.0 - smoothstep(4.0, 12.0, d)
			h = lerpf(h, _summit_totals[mi], t * 0.85)
		if mi < _mountain_paths.size():
			var path: Dictionary = _mountain_paths[mi]
			if d < float(path["radius"]) * 1.25:
				var pts: PackedVector2Array = path["pts"]
				var hs: PackedFloat32Array = path["hs"]
				var best_d := INF
				var best_h := 0.0
				for i in pts.size():
					var pd := Vector2(x - pts[i].x, z - pts[i].y).length()
					if pd < best_d:
						best_d = pd
						best_h = hs[i]
				if best_d < 8.0:
					var pt := 1.0 - smoothstep(2.5, 8.0, best_d)
					h = lerpf(h, best_h, pt * 0.65)
	return h


func get_main_peak_summits() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for mi in _main_peak_indices.size():
		var p: Dictionary = _peaks[_main_peak_indices[mi]]
		var c: Vector2 = p["c"]
		out.append(Vector3(c.x, _summit_totals[mi], c.y))
	return out


func get_mountain_path_points(cluster_index: int) -> PackedVector2Array:
	if cluster_index < 0 or cluster_index >= _mountain_paths.size():
		return PackedVector2Array()
	return (_mountain_paths[cluster_index]["pts"] as PackedVector2Array).duplicate()


func _raw_height_at(x: float, z: float) -> float:
	var r := sqrt(x * x + z * z)
	var base := _base_noise.get_noise_2d(x, z)
	var detail := _detail_noise.get_noise_2d(x, z)
	var dune := 1.0 - absf(_ridge_noise.get_noise_2d(x, z))
	dune = dune * dune
	var far := smoothstep(45.0, 250.0, r)
	var outer := smoothstep(160.0, 520.0, r)
	var dune_amp := smoothstep(18.0, 110.0, r) * 6.5 + (far * 13.0 + outer * 9.0) * lerpf(1.0, 0.52, outer)

	var h := base * 2.8 + detail * lerpf(0.28, 0.09, outer) + dune * dune_amp
	h *= smoothstep(6.0, 26.0, r)
	if r < 30.0:
		h *= 0.35 + 0.65 * smoothstep(10.0, 30.0, r)

	var td := _track_distance(x, z)
	h -= (1.0 - smoothstep(1.4, 4.2, td)) * 0.22
	return h


func _average_raw_height(center: Vector2, sample_radius: float) -> float:
	var total := _raw_height_at(center.x, center.y)
	for i in 8:
		var ang := TAU * float(i) / 8.0
		total += _raw_height_at(center.x + cos(ang) * sample_radius, center.y + sin(ang) * sample_radius)
	return total / 9.0


func _in_second_pad(x: float, z: float, margin: float = 0.0) -> bool:
	return Vector2(x - SECOND_SITE.x, z - SECOND_SITE.y).length() < SECOND_PAD_RADIUS + margin


func get_second_castle_site() -> Vector3:
	return Vector3(SECOND_SITE.x, _second_pad_y, SECOND_SITE.y)


func _setup_noise() -> void:
	_base_noise.seed = 4471
	_base_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_base_noise.frequency = 0.012
	_base_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_base_noise.fractal_octaves = 4

	_detail_noise.seed = 4471
	_detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_detail_noise.frequency = 0.055
	_detail_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_detail_noise.fractal_octaves = 3

	_ridge_noise.seed = 991
	_ridge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_ridge_noise.frequency = 0.0085
	_ridge_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge_noise.fractal_octaves = 3

	_tint_noise.seed = 7123
	_tint_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_tint_noise.frequency = 0.03
	_tint_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_tint_noise.fractal_octaves = 3


func _terrain_color_at(x: float, z: float, h: float, slope: float) -> Color:
	var sand_light := Color(0.863, 0.761, 0.588)
	var sand_dark := Color(0.725, 0.612, 0.427)
	var sand_warm := Color(0.847, 0.710, 0.522)
	var track_col := Color(0.620, 0.510, 0.349)
	var rock_col := Color(0.549, 0.443, 0.329)
	var r := sqrt(x * x + z * z)
	var n := clampf(_tint_noise.get_noise_2d(x * 1.4, z * 1.4) * 0.75 + 0.45, 0.0, 1.0)
	var large := clampf(_base_noise.get_noise_2d(x * 0.45, z * 0.45) * 0.5 + 0.5, 0.0, 1.0)
	var c := sand_dark.lerp(sand_light, n)
	c = c.lerp(sand_warm, large * 0.45)
	c = c.lerp(rock_col, smoothstep(0.2, 0.5, slope) * 0.85)
	var pad := 1.0 - smoothstep(8.0, 11.5, r)
	c = c.lerp(track_col, pad * 0.35)
	var td := _track_distance(x, z)
	var road := 1.0 - smoothstep(1.8, 4.6, td)
	c = c.lerp(track_col, road * 0.55)
	if absf(td - 1.15) < 0.45:
		c = c.darkened(0.16)
	# Castle access roads (visual dirt tracks leading from camp to each clearing).
	if not _castle_roads.is_empty():
		var crd := _castle_road_distance(x, z)
		if crd < 5.4:
			var access := 1.0 - smoothstep(1.8, 5.4, crd)
			c = c.lerp(track_col, access * 0.5)
			if absf(crd - 1.6) < 0.55:
				c = c.darkened(0.12)
	var pad_d := Vector2(x - SECOND_SITE.x, z - SECOND_SITE.y).length()
	var pad_in := 1.0 - smoothstep(SECOND_PAD_RADIUS - 5.0, SECOND_PAD_RADIUS + 7.0, pad_d)
	c = c.lerp(Color(0.851, 0.776, 0.612), pad_in * 0.2)
	if absf(pad_d - SECOND_PAD_RADIUS) < 1.5:
		c = c.darkened(0.1)
	for site in CASTLE_SITES:
		var sx := float(site["x"])
		var sz := float(site["z"])
		var cdx := x - sx
		var cdz := z - sz
		var reach := CASTLE_SITE_RADIUS + CASTLE_SITE_BLEND
		if absf(cdx) > reach or absf(cdz) > reach:
			continue
		var cpd := sqrt(cdx * cdx + cdz * cdz)
		var cpin := 1.0 - smoothstep(CASTLE_SITE_RADIUS - 10.0, CASTLE_SITE_RADIUS + 8.0, cpd)
		c = c.lerp(Color(0.878, 0.804, 0.643), cpin * 0.22)
		if absf(cpd - CASTLE_SITE_RADIUS) < 2.2:
			c = c.darkened(0.09)
	var lake_d := Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length()
	if lake_d < LAKE_RADIUS + LAKE_BLEND:
		var depth_t := clampf((WATER_Y + 0.4 - h) / 3.0, 0.0, 1.0)
		if depth_t > 0.0:
			c = c.lerp(Color(0.13, 0.3, 0.33), depth_t * 0.9)
	return c


func _make_terrain_material(sand_textures: Dictionary, uv_scale: float, double_sided: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = sand_textures["albedo"]
	material.normal_enabled = true
	material.normal_texture = sand_textures["normal"]
	material.normal_scale = 0.45
	material.roughness_texture = sand_textures["roughness"]
	material.roughness = 1.0
	material.metallic = 0.0
	material.metallic_specular = 0.25
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.uv1_scale = Vector3(uv_scale, uv_scale, 1.0)
	if double_sided:
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _build_terrain() -> void:
	var sand_textures := _make_sand_textures()
	var inner_material := _make_terrain_material(sand_textures, 148.0, false)
	_build_inner_terrain(inner_material)
	# Outer ring is 4 big 16 m-cell terrain strips (about 60k verts / 118k tris
	# total) so the 9x larger map costs roughly the same as the old 1360 m map.
	var outer_material := _make_terrain_material(sand_textures, 1.0, true)
	_build_outer_terrain(outer_material)
	_build_map_texture()


func _build_inner_terrain(material: StandardMaterial3D) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(INNER_SIZE, INNER_SIZE)
	plane.subdivide_width = INNER_SEGMENTS - 1
	plane.subdivide_depth = INNER_SEGMENTS - 1
	var arrays := plane.get_mesh_arrays()

	var verts := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var normals := arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
	var colors := PackedColorArray()
	colors.resize(verts.size())
	var eps := 1.4

	for i in verts.size():
		var x := verts[i].x
		var z := verts[i].z
		var h := height_at(x, z)
		verts[i] = Vector3(x, h, z)
		normals[i] = Vector3(
			height_at(x - eps, z) - height_at(x + eps, z),
			2.0 * eps,
			height_at(x, z - eps) - height_at(x, z + eps)
		).normalized()
		colors[i] = _terrain_color_at(x, z, h, 1.0 - normals[i].y)

	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)

	var mi := MeshInstance3D.new()
	mi.name = "DesertFloor"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	add_child(body)


func _build_outer_terrain(material: StandardMaterial3D) -> void:
	var strips := [
		["OuterTerrainNorth", Rect2(-SIZE * 0.5, -SIZE * 0.5, SIZE, SIZE * 0.5 - (INNER_HALF - SEAM_OVERLAP))],
		["OuterTerrainSouth", Rect2(-SIZE * 0.5, INNER_HALF - SEAM_OVERLAP, SIZE, SIZE * 0.5 - (INNER_HALF - SEAM_OVERLAP))],
		["OuterTerrainWest", Rect2(-SIZE * 0.5, -(INNER_HALF - SEAM_OVERLAP), SIZE * 0.5 - (INNER_HALF - SEAM_OVERLAP), (INNER_HALF - SEAM_OVERLAP) * 2.0)],
		["OuterTerrainEast", Rect2(INNER_HALF - SEAM_OVERLAP, -(INNER_HALF - SEAM_OVERLAP), SIZE * 0.5 - (INNER_HALF - SEAM_OVERLAP), (INNER_HALF - SEAM_OVERLAP) * 2.0)],
	]
	var uv_density := 148.0 / INNER_SIZE
	for entry in strips:
		_make_outer_terrain_strip(String(entry[0]), entry[1], material, uv_density)


func _make_outer_terrain_strip(strip_name: String, rect: Rect2, material: StandardMaterial3D, uv_density: float) -> void:
	var cells_x := maxi(1, int(round(rect.size.x / OUTER_CELL)))
	var cells_z := maxi(1, int(round(rect.size.y / OUTER_CELL)))
	var cols := cells_x + 1
	var rows := cells_z + 1
	var count := cols * rows
	var sx := rect.size.x / float(cells_x)
	var sz := rect.size.y / float(cells_z)
	var verts := PackedVector3Array()
	verts.resize(count)
	var normals := PackedVector3Array()
	normals.resize(count)
	var colors := PackedColorArray()
	colors.resize(count)
	var uvs := PackedVector2Array()
	uvs.resize(count)
	var heights := PackedFloat32Array()
	heights.resize(count)

	for iz in rows:
		var z := rect.position.y + float(iz) * sz
		for ix in cols:
			var x := rect.position.x + float(ix) * sx
			var idx := iz * cols + ix
			var h := height_at(x, z)
			heights[idx] = h
			verts[idx] = Vector3(x, h, z)
			uvs[idx] = Vector2(x, z) * uv_density

	for iz in rows:
		var izn := maxi(0, iz - 1)
		var izs := mini(rows - 1, iz + 1)
		for ix in cols:
			var ixw := maxi(0, ix - 1)
			var ixe := mini(cols - 1, ix + 1)
			var idx := iz * cols + ix
			var hl := heights[iz * cols + ixw]
			var hr := heights[iz * cols + ixe]
			var hu := heights[izn * cols + ix]
			var hd := heights[izs * cols + ix]
			var normal := Vector3((hl - hr) / (2.0 * sx), 1.0, (hu - hd) / (2.0 * sz)).normalized()
			normals[idx] = normal
			colors[idx] = _terrain_color_at(verts[idx].x, verts[idx].z, heights[idx], 1.0 - normal.y)

	var indices := PackedInt32Array()
	indices.resize(cells_x * cells_z * 6)
	var ii := 0
	for iz in cells_z:
		for ix in cells_x:
			var a := iz * cols + ix
			var b := a + 1
			var c := a + cols
			var d := c + 1
			indices[ii] = a
			indices[ii + 1] = b
			indices[ii + 2] = c
			indices[ii + 3] = b
			indices[ii + 4] = d
			indices[ii + 5] = c
			ii += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)

	var mi := MeshInstance3D.new()
	mi.name = strip_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = strip_name + "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var tri_shape := mesh.create_trimesh_shape()
	tri_shape.backface_collision = true
	shape.shape = tri_shape
	body.add_child(shape)
	add_child(body)


func _build_map_texture() -> void:
	## Full-map minimap/tactical texture from the analytic height function.
	## Resolution matches the test contract (SEGMENTS + 1 square).
	var cols := SEGMENTS + 1
	var img := Image.create_empty(cols, cols, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.725, 0.612, 0.427))
	var half := SIZE * 0.5
	var step := SIZE / float(cols - 1)
	for py in cols:
		var z := -half + float(py) * step
		for px in cols:
			var x := -half + float(px) * step
			var h := height_at(x, z)
			var c := _terrain_color_at(x, z, h, 0.0)
			var band := absf(fposmod(h, 12.0))
			band = minf(band, 12.0 - band)
			if band < 0.35:
				c = c.darkened(0.18)
			img.set_pixel(px, py, c)
	img.generate_mipmaps()
	map_texture = ImageTexture.create_from_image(img)
	map_texture_size = cols


func _make_sand_textures() -> Dictionary:
	const TEX_SIZE: int = 512
	var dune_noise := FastNoiseLite.new()
	dune_noise.seed = 812
	dune_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	dune_noise.frequency = 0.03
	dune_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	dune_noise.fractal_octaves = 3

	var grain_noise := FastNoiseLite.new()
	grain_noise.seed = 1933
	grain_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	grain_noise.frequency = 0.45

	var rough_noise := FastNoiseLite.new()
	rough_noise.seed = 131
	rough_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	rough_noise.frequency = 0.08

	var heights := PackedFloat32Array()
	heights.resize(TEX_SIZE * TEX_SIZE)

	var albedo_img := Image.create_empty(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8)
	var rough_img := Image.create_empty(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_L8)

	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var nx := float(x) / float(TEX_SIZE)
			var ny := float(y) / float(TEX_SIZE)
			var angle_x := nx * TAU
			var angle_y := ny * TAU
			var tx := cos(angle_x) * 32.0 + sin(angle_y) * 7.0
			var ty := sin(angle_x) * 32.0 + cos(angle_y) * 7.0

			var dunes := dune_noise.get_noise_2d(tx, ty) * 0.5 + 0.5
			var warp := dune_noise.get_noise_2d(tx * 1.8 + 14.0, ty * 1.8 - 21.0) * 1.6
			var ripple := sin((ny * 18.0 + warp) * TAU) * 0.5 + 0.5
			var grain := grain_noise.get_noise_2d(tx * 2.5, ty * 2.5) * 0.5 + 0.5

			var h := dunes * 0.55 + ripple * 0.35 + (grain - 0.5) * 0.12
			heights[y * TEX_SIZE + x] = h

			var v := clampf(0.84 + dunes * 0.13 + ripple * 0.05 + (grain - 0.5) * 0.1, 0.0, 1.0)
			albedo_img.set_pixel(x, y, Color((244.0 / 255.0) * v, (231.0 / 255.0) * v, (204.0 / 255.0) * v))

			var rv := clampf(0.82 + (rough_noise.get_noise_2d(tx, ty) * 0.5 + 0.5) * 0.16, 0.0, 1.0)
			rough_img.set_pixel(x, y, Color(rv, rv, rv))

	var normal_img := Image.create_empty(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8)
	var strength := 3.2
	for y in TEX_SIZE:
		var ym := (y - 1 + TEX_SIZE) % TEX_SIZE
		var yp := (y + 1) % TEX_SIZE
		for x in TEX_SIZE:
			var xm := (x - 1 + TEX_SIZE) % TEX_SIZE
			var xp := (x + 1) % TEX_SIZE
			var dx := heights[y * TEX_SIZE + xp] - heights[y * TEX_SIZE + xm]
			var dy := heights[yp * TEX_SIZE + x] - heights[ym * TEX_SIZE + x]
			var n := Vector3(-dx * strength, -dy * strength, 1.0).normalized()
			normal_img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))

	albedo_img.generate_mipmaps()
	normal_img.generate_mipmaps()
	rough_img.generate_mipmaps()

	return {
		"albedo": ImageTexture.create_from_image(albedo_img),
		"normal": ImageTexture.create_from_image(normal_img),
		"roughness": ImageTexture.create_from_image(rough_img),
	}


func _build_mesas() -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	material.metallic_specular = 0.05

	for i in MESA_COUNT:
		var ang := (float(i) / MESA_COUNT) * TAU + float(i % 3) * 0.13
		var dist := 500.0 + float(i % 5) * 32.0 + float((i * 37) % 25)
		var w := 30.0 + float((i * 53) % 44)
		var h := 26.0 + float((i * 29) % 52)
		var d := 24.0 + float((i * 41) % 38)

		var x := cos(ang) * dist
		var z := sin(ang) * dist
		if Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length() < LAKE_RADIUS + 175.0:
			continue # keep the lake basin free of mesa slabs
		var near_mountain := false
		for cluster_center in MOUNTAIN_CLUSTERS:
			if Vector2(x - cluster_center.x, z - cluster_center.y).length() < 340.0:
				near_mountain = true
				break
		if near_mountain:
			continue # heightfield peaks own these areas; mesa slabs would clip through
		var base_y := height_at(x, z)
		var center_y := base_y + h * 0.42 - 9.0

		var color := Color.from_hsv(0.09, 0.2 + float(i % 4) * 0.02, 0.45 + float(i % 3) * 0.03)
		var mesh := _make_mesa_mesh(w, w * 1.45, h, 7, color)
		mesh.surface_set_material(0, material)

		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = Vector3(x, center_y, z)
		mi.scale = Vector3(1.0, 1.0, d / w)
		mi.rotation.y = ang * 1.7
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

		var radius := maxf(w, d) * 0.72
		mesa_colliders.append({
			"x": x,
			"z": z,
			"r": radius,
			"top": center_y + h * 0.5,
		})

		var body := StaticBody3D.new()
		body.position = Vector3(x, center_y, z)
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = h
		cs.shape = cyl
		body.add_child(cs)
		add_child(body)


func _make_mesa_mesh(top_radius: float, bottom_radius: float, h: float, sides: int, color: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := h * 0.5
	var ledge_y := -half + h * 0.42
	var mid_radius := lerpf(bottom_radius, top_radius, 0.48)
	var segs := maxi(10, sides + 4)

	var rng := RandomNumberGenerator.new()
	rng.seed = int(top_radius * 97.0 + h * 31.0)
	var jitter := PackedFloat32Array()
	jitter.resize(segs)
	for s in segs:
		jitter[s] = rng.randf_range(0.84, 1.18)

	for s in segs:
		var s_next := (s + 1) % segs
		var a0 := TAU * float(s) / float(segs)
		var a1 := TAU * float(s_next) / float(segs)
		var j0 := jitter[s]
		var j1 := jitter[s_next]
		var b0 := Vector3(cos(a0) * bottom_radius * j0, -half, sin(a0) * bottom_radius * j0)
		var b1 := Vector3(cos(a1) * bottom_radius * j1, -half, sin(a1) * bottom_radius * j1)
		var m0 := Vector3(cos(a0) * mid_radius * j0 * 0.96, ledge_y, sin(a0) * mid_radius * j0 * 0.96)
		var m1 := Vector3(cos(a1) * mid_radius * j1 * 0.96, ledge_y, sin(a1) * mid_radius * j1 * 0.96)
		var t0 := Vector3(cos(a0) * top_radius * j0 * 0.92, half, sin(a0) * top_radius * j0 * 0.92)
		var t1 := Vector3(cos(a1) * top_radius * j1 * 0.92, half, sin(a1) * top_radius * j1 * 0.92)

		var n_low := (b1 - b0).cross(m0 - b0).normalized()
		if n_low.dot(Vector3(cos(a0), 0.2, sin(a0))) < 0.0:
			n_low = -n_low
		var shade_low := color.darkened(0.08 + float(s % 3) * 0.04)
		_add_face(st, b0, b1, m1, n_low, shade_low)
		_add_face(st, b0, m1, m0, n_low, shade_low)

		var n_top := (m1 - m0).cross(t0 - m0).normalized()
		if n_top.dot(Vector3(cos(a0), 0.2, sin(a0))) < 0.0:
			n_top = -n_top
		var shade_top := color.darkened(float(s % 2) * 0.035)
		_add_face(st, m0, m1, t1, n_top, shade_top)
		_add_face(st, m0, t1, t0, n_top, shade_top)

	var top_center := Vector3(0.0, half, 0.0)
	for s in segs:
		var s_next := (s + 1) % segs
		var a0 := TAU * float(s) / float(segs)
		var a1 := TAU * float(s_next) / float(segs)
		var t0 := Vector3(cos(a0) * top_radius * jitter[s] * 0.92, half, sin(a0) * top_radius * jitter[s] * 0.92)
		var t1 := Vector3(cos(a1) * top_radius * jitter[s_next] * 0.92, half, sin(a1) * top_radius * jitter[s_next] * 0.92)
		_add_face(st, top_center, t0, t1, Vector3.UP, color.lightened(0.04))

	return st.commit()


func _add_face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, color: Color) -> void:
	var geo := (b - a).cross(c - a)
	if geo.dot(n) < 0.0:
		var tmp := b
		b = c
		c = tmp
	st.set_normal(n)
	st.set_color(color)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(color)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(color)
	st.add_vertex(c)


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(LAKE_RADIUS * 2.15, LAKE_RADIUS * 2.15)
	plane.subdivide_width = 48
	plane.subdivide_depth = 48
	var mi := MeshInstance3D.new()
	mi.name = "LakeWater"
	mi.mesh = plane
	mi.position = Vector3(LAKE_CENTER.x, WATER_Y, LAKE_CENTER.y)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/water.gdshader") as Shader
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_river() -> void:
	if _river_beds.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := 8.0
	var samples: Array[Vector3] = []
	for i in RIVER_POINTS.size() - 1:
		var a: Vector2 = RIVER_POINTS[i]
		var b: Vector2 = RIVER_POINTS[i + 1]
		var seg_len := a.distance_to(b)
		var steps := maxi(2, int(seg_len / 4.0))
		for s in steps:
			if i > 0 and s == 0:
				continue
			var t := float(s) / float(steps)
			var p := a.lerp(b, t)
			var bed := lerpf(_river_beds[i], _river_beds[i + 1], t)
			samples.append(Vector3(p.x, bed + 0.75, p.y))
	var last_pt: Vector2 = RIVER_POINTS[RIVER_POINTS.size() - 1]
	samples.append(Vector3(last_pt.x, _river_beds[_river_beds.size() - 1] + 0.75, last_pt.y))
	for i in samples.size() - 1:
		var p0: Vector3 = samples[i]
		var p1: Vector3 = samples[i + 1]
		var dir := (p1 - p0)
		dir.y = 0.0
		if dir.length_squared() < 0.001:
			continue
		dir = dir.normalized()
		var side := Vector3(-dir.z, 0.0, dir.x)
		var v0 := p0 - side * half_w
		var v1 := p0 + side * half_w
		var v2 := p1 + side * half_w
		var v3 := p1 - side * half_w
		for vtx in [v0, v1, v2, v0, v2, v3]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5, float(i) * 0.125))
			st.add_vertex(vtx)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "RiverWater"
	mi.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/water.gdshader") as Shader
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_nature() -> void:
	# Library models (CC0, see docs/WORLD.md): date palms on the lake shore,
	# saguaros across the desert, sandstone spires as landmarks and boulders
	# on the shore and at the mountain bases. Own seed: scatter layout frozen.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	_place_palms(rng)
	_place_acacias(rng)
	_place_reeds(rng)
	_place_grass_clumps(rng)
	_place_bushes(rng)
	_place_saguaros(rng)
	_place_spires()
	_place_sandstone(rng)


func _first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child in node.get_children():
		var found := _first_mesh_instance(child)
		if found != null:
			return found
	return null


func _place_nature_model(path: String, x: float, z: float, target_height: float, rot_y: float, tint: Color, sink_frac: float, holder_name: String) -> Node3D:
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate() as Node3D
	var mi := _first_mesh_instance(inst)
	if mi == null:
		return null
	var aabb := mi.get_aabb()
	var scale_f := target_height / maxf(aabb.size.y, 0.01)
	inst.scale = Vector3.ONE * scale_f
	inst.position.y = -aabb.position.y * scale_f
	if tint != Color.WHITE:
		_tint_nature_meshes(mi, tint)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var holder := Node3D.new()
	holder.name = holder_name
	holder.position = Vector3(x, height_at(x, z) - sink_frac * target_height, z)
	holder.rotation.y = rot_y
	holder.add_child(inst)
	add_child(holder)
	return holder


func _tint_nature_meshes(mi: MeshInstance3D, tint: Color) -> void:
	for s in mi.mesh.get_surface_count():
		var base := mi.get_active_material(s) as StandardMaterial3D
		if base == null:
			continue
		var mat := base.duplicate() as StandardMaterial3D
		mat.albedo_color = mat.albedo_color * tint
		mi.set_surface_override_material(s, mat)


func _place_acacias(rng: RandomNumberGenerator) -> void:
	var placed := 0
	var attempts := 0
	while placed < 10 and attempts < 300:
		attempts += 1
		var ang := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(150.0, 560.0)
		var x := cos(ang) * dist
		var z := sin(ang) * dist
		if Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length() < LAKE_RADIUS + 35.0:
			continue
		if _in_second_pad(x, z, 10.0):
			continue
		if track_distance(x, z) < 6.0:
			continue
		var h := height_at(x, z)
		if h < WATER_Y + 0.6:
			continue
		var slope := absf(height_at(x + 3.0, z) - h) + absf(height_at(x, z + 3.0) - h)
		if slope > 2.4:
			continue
		_place_nature_model(
			"res://models/nature/savanna_acacia.glb", x, z,
			rng.randf_range(9.0, 14.0), rng.randf_range(0.0, TAU),
			Color(0.8, 0.85, 0.65), 0.3, "NatureAcacia%d" % placed
		)
		placed += 1


func _place_reeds(rng: RandomNumberGenerator) -> void:
	var placed := 0
	var attempts := 0
	while placed < 22 and attempts < 400:
		attempts += 1
		var x := 0.0
		var z := 0.0
		if rng.randf() < 0.7:
			var ang := rng.randf_range(0.0, TAU)
			var dist := rng.randf_range(LAKE_RADIUS - 22.0, LAKE_RADIUS + 12.0)
			x = LAKE_CENTER.x + cos(ang) * dist
			z = LAKE_CENTER.y + sin(ang) * dist
		else:
			var seg := rng.randi() % (RIVER_POINTS.size() - 1)
			var a: Vector2 = RIVER_POINTS[seg]
			var b: Vector2 = RIVER_POINTS[seg + 1]
			var p := a.lerp(b, rng.randf())
			var side_dir := (b - a).normalized().orthogonal()
			var off := p + side_dir * rng.randf_range(-10.0, 10.0)
			x = off.x
			z = off.y
		x = clampf(x, -660.0, 660.0)
		z = clampf(z, -660.0, 660.0)
		var h := height_at(x, z)
		if h < WATER_Y - 1.1 or h > WATER_Y + 0.9:
			continue
		_place_nature_model(
			"res://models/nature/cattail_reeds.glb", x, z,
			rng.randf_range(1.6, 2.4), rng.randf_range(0.0, TAU),
			Color.WHITE, 0.3, "NatureReeds%d" % placed
		)
		placed += 1


func _place_grass_clumps(rng: RandomNumberGenerator) -> void:
	# Real 3D grass clump models near camp, the shore and the riverbanks;
	# the baked texture tufts fill the rest of the map.
	var placed := 0
	var attempts := 0
	while placed < 70 and attempts < 900:
		attempts += 1
		var pick := rng.randf()
		var x := 0.0
		var z := 0.0
		if pick < 0.4:
			var ang := rng.randf_range(0.0, TAU)
			var dist := 20.0 + sqrt(rng.randf()) * 150.0
			x = cos(ang) * dist
			z = sin(ang) * dist
		elif pick < 0.72:
			var ang2 := rng.randf_range(0.0, TAU)
			var dist2 := rng.randf_range(LAKE_RADIUS - 6.0, LAKE_RADIUS + 55.0)
			x = LAKE_CENTER.x + cos(ang2) * dist2
			z = LAKE_CENTER.y + sin(ang2) * dist2
		else:
			var seg := rng.randi() % (RIVER_POINTS.size() - 1)
			var a: Vector2 = RIVER_POINTS[seg]
			var b: Vector2 = RIVER_POINTS[seg + 1]
			var p := a.lerp(b, rng.randf())
			var side_dir2 := (b - a).normalized().orthogonal()
			var off2 := p + side_dir2 * rng.randf_range(-16.0, 16.0)
			x = off2.x
			z = off2.y
		x = clampf(x, -660.0, 660.0)
		z = clampf(z, -660.0, 660.0)
		if Vector2(x - 34.0, z - 16.0).length() < 14.0:
			continue
		if _in_second_pad(x, z, 3.0):
			continue
		var h := height_at(x, z)
		if h < WATER_Y + 0.15:
			continue
		_place_nature_model(
			"res://models/nature/green_grass_clump.glb", x, z,
			rng.randf_range(0.55, 1.0), rng.randf_range(0.0, TAU),
			Color(0.62, 0.66, 0.4), 0.22, "NatureGrassClump%d" % placed
		)
		placed += 1


func _place_bushes(rng: RandomNumberGenerator) -> void:
	var placed := 0
	var attempts := 0
	while placed < 20 and attempts < 500:
		attempts += 1
		var pick := rng.randf()
		var x := 0.0
		var z := 0.0
		if pick < 0.45:
			var ang := rng.randf_range(0.0, TAU)
			var dist := rng.randf_range(25.0, 220.0)
			x = cos(ang) * dist
			z = sin(ang) * dist
		elif pick < 0.75:
			var ang2 := rng.randf_range(0.0, TAU)
			var dist2 := rng.randf_range(LAKE_RADIUS - 4.0, LAKE_RADIUS + 60.0)
			x = LAKE_CENTER.x + cos(ang2) * dist2
			z = LAKE_CENTER.y + sin(ang2) * dist2
		else:
			var seg := rng.randi() % (RIVER_POINTS.size() - 1)
			var a: Vector2 = RIVER_POINTS[seg]
			var b: Vector2 = RIVER_POINTS[seg + 1]
			var p := a.lerp(b, rng.randf())
			var side_dir := (b - a).normalized().orthogonal()
			var off := p + side_dir * rng.randf_range(-22.0, 22.0)
			x = off.x
			z = off.y
		x = clampf(x, -655.0, 655.0)
		z = clampf(z, -655.0, 655.0)
		var h := height_at(x, z)
		if h < WATER_Y + 0.3:
			continue
		if Vector2(x - 34.0, z - 16.0).length() < 15.0:
			continue
		if _in_second_pad(x, z, 3.0):
			continue
		if track_distance(x, z) < 4.0:
			continue
		_place_nature_model(
			"res://models/nature/green_garden_bush.glb", x, z,
			rng.randf_range(1.0, 1.7), rng.randf_range(0.0, TAU),
			Color(0.62, 0.66, 0.42), 0.2, "NatureBush%d" % placed
		)
		placed += 1


func _place_palms(rng: RandomNumberGenerator) -> void:
	var placed := 0
	var attempts := 0
	while placed < 14 and attempts < 240:
		attempts += 1
		var ang := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(LAKE_RADIUS - 28.0, LAKE_RADIUS + 30.0)
		var x: float = LAKE_CENTER.x + cos(ang) * dist
		var z: float = LAKE_CENTER.y + sin(ang) * dist
		if absf(x) > 660.0 or absf(z) > 660.0:
			continue
		var h := height_at(x, z)
		if h < WATER_Y + 0.15 or h > WATER_Y + 2.4:
			continue
		if track_distance(x, z) < 5.0:
			continue
		_place_nature_model(
			"res://models/nature/date_palm.glb", x, z,
			rng.randf_range(7.5, 11.5), rng.randf_range(0.0, TAU),
			Color.WHITE, 0.03, "NaturePalm%d" % placed
		)
		placed += 1


func _place_saguaros(rng: RandomNumberGenerator) -> void:
	var placed := 0
	var attempts := 0
	while placed < 26 and attempts < 400:
		attempts += 1
		var ang := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(120.0, 610.0)
		var x := cos(ang) * dist
		var z := sin(ang) * dist
		if Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length() < LAKE_RADIUS + 30.0:
			continue
		if _in_second_pad(x, z, 6.0):
			continue
		if Vector2(x - 34.0, z - 16.0).length() < 18.0:
			continue
		if track_distance(x, z) < 4.5:
			continue
		var h := height_at(x, z)
		if h < WATER_Y + 0.4:
			continue
		_place_nature_model(
			"res://models/nature/desert_saguaro.glb", x, z,
			rng.randf_range(3.2, 5.2), rng.randf_range(0.0, TAU),
			Color(0.62, 0.68, 0.55), 0.04, "NatureSaguaro%d" % placed
		)
		placed += 1


func _place_spires() -> void:
	var spots := [
		[Vector2(-425.0, -335.0), 34.0],
		[Vector2(485.0, -355.0), 40.0],
		[Vector2(165.0, 545.0), 28.0],
	]
	var idx := 0
	for spot in spots:
		var pos: Vector2 = spot[0]
		var height: float = float(spot[1])
		_place_nature_model(
			"res://models/nature/desert_spire.glb", pos.x, pos.y,
			height, float(idx) * 1.3, Color.WHITE, 0.06, "NatureSpire%d" % idx
		)
		var base_y := height_at(pos.x, pos.y)
		mesa_colliders.append({"x": pos.x, "z": pos.y, "r": height * 0.3, "top": base_y + height})
		var body := StaticBody3D.new()
		body.position = Vector3(pos.x, base_y + height * 0.32, pos.y)
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = height * 0.24
		cyl.height = height * 0.75
		cs.shape = cyl
		body.add_child(cs)
		add_child(body)
		idx += 1


func _place_sandstone(rng: RandomNumberGenerator) -> void:
	var placed := 0
	var attempts := 0
	while placed < 18 and attempts < 300:
		attempts += 1
		var mode_pick := rng.randf()
		var x := 0.0
		var z := 0.0
		if mode_pick < 0.45:
			var ang := rng.randf_range(0.0, TAU)
			var dist := rng.randf_range(LAKE_RADIUS - 10.0, LAKE_RADIUS + 45.0)
			x = LAKE_CENTER.x + cos(ang) * dist
			z = LAKE_CENTER.y + sin(ang) * dist
		elif mode_pick < 0.75:
			var center: Vector2 = MOUNTAIN_CLUSTERS[rng.randi() % MOUNTAIN_CLUSTERS.size()]
			x = center.x + rng.randf_range(-130.0, 130.0)
			z = center.y + rng.randf_range(-130.0, 130.0)
		else:
			var ang2 := rng.randf_range(0.0, TAU)
			var dist2 := rng.randf_range(90.0, 560.0)
			x = cos(ang2) * dist2
			z = sin(ang2) * dist2
		x = clampf(x, -655.0, 655.0)
		z = clampf(z, -655.0, 655.0)
		if _in_second_pad(x, z, 4.0):
			continue
		if Vector2(x, z).length() < 22.0:
			continue
		if Vector2(x - 34.0, z - 16.0).length() < 16.0:
			continue
		_place_nature_model(
			"res://models/nature/desert_sandstone.glb", x, z,
			rng.randf_range(1.6, 4.2), rng.randf_range(0.0, TAU),
			Color.WHITE, 0.18, "NatureRock%d" % placed
		)
		placed += 1


func _build_grass() -> void:
	# Windy tufts baked into one static mesh (one draw call). Own RNG so the
	# historic scatter/tree layout (seed 4471) is untouched.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts := 70000
	for attempt in attempts:
		if transforms.size() >= 10000:
			break
		var x := 0.0
		var z := 0.0
		var mode_pick := rng.randf()
		if mode_pick < 0.35:
			# Lush ring around the camp where the player spends most time.
			var ang0 := rng.randf_range(0.0, TAU)
			var dist0 := 18.0 + sqrt(rng.randf()) * 135.0
			x = cos(ang0) * dist0
			z = sin(ang0) * dist0
		elif mode_pick < 0.65:
			# Denser near the camp and the road corridor the player roams.
			var ang := rng.randf_range(0.0, TAU)
			var dist := sqrt(rng.randf()) * 350.0
			x = cos(ang) * dist
			z = sin(ang) * dist
		elif mode_pick < 0.8:
			# Lush ring on the lake shore.
			var ang2 := rng.randf_range(0.0, TAU)
			var dist2 := rng.randf_range(LAKE_RADIUS - 12.0, LAKE_RADIUS + 85.0)
			x = LAKE_CENTER.x + cos(ang2) * dist2
			z = LAKE_CENTER.y + sin(ang2) * dist2
		else:
			x = rng.randf_range(-655.0, 655.0)
			z = rng.randf_range(-655.0, 655.0)
		var h := height_at(x, z)
		var lake_d := Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length()
		if lake_d < LAKE_RADIUS + 45.0 and h < WATER_Y + 0.35:
			continue
		if x > -700.0 and x < 280.0 and z > 370.0 and z < 580.0 and _river_distance_and_bed(x, z).x < 11.0:
			continue
		if Vector2(x, z).length() < 17.0:
			continue
		if _in_second_pad(x, z, 4.0):
			continue
		if Vector2(x - 34.0, z - 16.0).length() < 13.0:
			continue
		if Vector2(x + 26.0, z - 22.0).length() < 10.0:
			continue
		if track_distance(x, z) < 3.4:
			continue
		var slope := absf(height_at(x + 1.6, z) - h) + absf(height_at(x, z + 1.6) - h)
		if slope > 2.2:
			continue
		var scale_v := rng.randf_range(0.8, 1.5)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3.ONE * scale_v)
		transforms.append(Transform3D(basis, Vector3(x, h - 0.03, z)))
		var dry := rng.randf()
		colors.append(Color(0.42, 0.5, 0.24).lerp(Color(0.62, 0.58, 0.32), dry))
	# Bake all tufts into one static ArrayMesh (one draw call, per-vertex
	# colors). MultiMesh instance buffers proved unreliable in this build.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad_w := 0.34
	var quad_h := 0.62
	var quad_uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for i in transforms.size():
		var xf: Transform3D = transforms[i]
		var col: Color = colors[i]
		for quad_i in 2:
			var rot := Basis(Vector3.UP, float(quad_i) * PI * 0.5)
			var corners := [
				rot * Vector3(-quad_w, 0, 0), rot * Vector3(quad_w, 0, 0),
				rot * Vector3(quad_w * 0.55, quad_h, 0), rot * Vector3(-quad_w * 0.55, quad_h, 0),
			]
			for tri in [[0, 1, 2], [0, 2, 3]]:
				for idx in tri:
					st.set_normal(Vector3.UP)
					st.set_uv(quad_uvs[idx])
					st.set_color(col)
					st.add_vertex(xf * corners[idx])
	var grass_mesh := st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/grass.gdshader") as Shader
	mat.set_shader_parameter("albedo_texture", _make_grass_texture(rng))
	var mmi := MeshInstance3D.new()
	mmi.name = "GrassTufts"
	mmi.mesh = grass_mesh
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _make_grass_texture(rng: RandomNumberGenerator) -> ImageTexture:
	var img := Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# Solid tuft body at the base so clumps read at distance.
	for y in 128:
		var v := float(y) / 128.0
		if v > 0.45:
			continue
		var shade := lerpf(0.55, 0.85, v / 0.45)
		for x in 128:
			var edge := absf(float(x) - 64.0) / 64.0
			var a := clampf(1.0 - (edge - (0.25 + v * 1.4)) * 3.0, 0.0, 1.0)
			if a > 0.03:
				img.set_pixel(x, y, Color(0.42 * shade, 0.52 * shade, 0.26 * shade, a * 0.32))
	for blade in 70:
		var base_x := int(rng.randf_range(6.0, 122.0))
		var tip_x := base_x + int(rng.randf_range(-8.0, 8.0))
		var height_px := int(rng.randf_range(60.0, 126.0))
		var shade2 := rng.randf_range(0.85, 1.3)
		var col := Color(0.45 * shade2, 0.55 * shade2, 0.25 * shade2, 1.0)
		for row in height_px:
			var v2 := float(row) / float(maxi(height_px, 1))
			var cx := int(lerpf(float(base_x), float(tip_x), v2))
			var half_w := int(lerpf(1.8, 0.3, v2))
			for dx in range(-half_w, half_w + 1):
				var px := clampi(cx + dx, 0, 127)
				var py := row # uv v grows from ground (top row) to tip (bottom row)
				if py >= 0 and py < 128:
					img.set_pixel(px, py, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func make_craggy_rock_mesh(seed_val: int = 17) -> ArrayMesh:
	var base := SphereMesh.new()
	base.radius = 1.0
	base.height = 1.6
	base.radial_segments = 9
	base.rings = 5
	var arrays := base.get_mesh_arrays()
	var verts := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var indices := arrays[Mesh.ARRAY_INDEX] as PackedInt32Array

	var displaced := PackedVector3Array()
	displaced.resize(verts.size())
	var fseed := float(seed_val) * 1.37
	for i in verts.size():
		var v := verts[i]
		var n1 := sin(v.x * 4.3 + fseed) * cos(v.y * 5.1 - fseed) * sin(v.z * 4.7 + fseed)
		var n2 := sin(v.x * 9.7 - v.z * 8.3 + fseed * 2.0) * 0.5 + cos(v.y * 11.1 + v.x * 7.4) * 0.5
		var disp := 1.0 + n1 * 0.24 + n2 * 0.14
		var p := v * disp
		if p.y < -0.35:
			p.y = lerpf(p.y, -0.35, 0.55)
		displaced[i] = p

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for t in range(0, indices.size(), 3):
		var a := displaced[indices[t]]
		var b := displaced[indices[t + 1]]
		var c := displaced[indices[t + 2]]
		var n := (b - a).cross(c - a).normalized()
		if n.length_squared() < 0.001:
			n = Vector3.UP
		var slope_tone := clampf(n.y * 0.5 + 0.5, 0.0, 1.0)
		var col := Color(0.55, 0.45, 0.36).lerp(Color(0.95, 0.86, 0.72), slope_tone * 0.65)
		st.set_normal(n)
		st.set_color(col)
		st.add_vertex(a)
		st.set_normal(n)
		st.set_color(col)
		st.add_vertex(b)
		st.set_normal(n)
		st.set_color(col)
		st.add_vertex(c)
	return st.commit()


func _build_scatter() -> void:
	var rock_mesh_a := make_craggy_rock_mesh(17)
	var rock_mesh_b := make_craggy_rock_mesh(53)
	var rock_mat := StandardMaterial3D.new()
	rock_mat.vertex_color_use_as_albedo = true
	rock_mat.albedo_color = Color.html("#9c8265")
	rock_mat.roughness = 0.94
	rock_mat.metallic = 0.02
	rock_mesh_a.surface_set_material(0, rock_mat)
	rock_mesh_b.surface_set_material(0, rock_mat)

	for i in 56:
		var ang := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(13.0, 175.0)
		var x := cos(ang) * dist
		var z := sin(ang) * dist
		if track_distance(x, z) < 4.5 or _in_second_pad(x, z, 6.0):
			continue
		var s := 0.35 + pow(_rng.randf(), 1.9) * 2.1
		var y := height_at(x, z) + s * 0.06

		var mi := MeshInstance3D.new()
		mi.mesh = rock_mesh_a if i % 2 == 0 else rock_mesh_b
		mi.position = Vector3(x, y, z)
		mi.rotation = Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(0.0, TAU), _rng.randf_range(-0.3, 0.3))
		mi.scale = Vector3(s * _rng.randf_range(0.8, 1.35), s * _rng.randf_range(0.55, 0.95), s * _rng.randf_range(0.8, 1.35))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)

		if s > 0.6:
			rock_obstacles.append({"x": x, "z": z, "r": s * 0.95})

		if s > 0.75:
			var body := StaticBody3D.new()
			body.position = Vector3(x, y, z)
			body.collision_layer = 1
			body.collision_mask = 0
			var cs := CollisionShape3D.new()
			var sphere := SphereShape3D.new()
			sphere.radius = s * 0.85
			cs.shape = sphere
			body.add_child(cs)
			add_child(body)

	var bush_mesh := make_craggy_rock_mesh(91)
	var bush_mat := StandardMaterial3D.new()
	bush_mat.vertex_color_use_as_albedo = true
	bush_mat.albedo_color = Color.html("#7b814a")
	bush_mat.roughness = 0.95
	bush_mesh.surface_set_material(0, bush_mat)

	for i in 90:
		var ang := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(13.0, 210.0)
		var x := cos(ang) * dist
		var z := sin(ang) * dist
		if _in_second_pad(x, z, 6.0):
			continue
		var s := _rng.randf_range(0.32, 0.95)
		var mi := MeshInstance3D.new()
		mi.mesh = bush_mesh
		mi.position = Vector3(x, height_at(x, z) + s * 0.14, z)
		mi.rotation.y = _rng.randf_range(0.0, TAU)
		mi.scale = Vector3(s * 1.15, s * 0.65, s * 1.15)
		add_child(mi)

	_build_outer_scatter(rock_mesh_a, rock_mesh_b, rock_mat, bush_mesh, bush_mat)
	_build_trees()


func _build_outer_scatter(rock_a: ArrayMesh, rock_b: ArrayMesh, rock_mat: StandardMaterial3D, bush_mesh: ArrayMesh, bush_mat: StandardMaterial3D) -> void:
	## Fills the doubled map outside the original 175 m play bowl. Uses its own
	## RNG so the original near camp scatter and tree scales stay identical.
	var rng := RandomNumberGenerator.new()
	rng.seed = 8841
	for i in 90:
		var ang := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(170.0, 620.0)
		var x := cos(ang) * dist
		var z := sin(ang) * dist
		if track_distance(x, z) < 5.0 or _in_second_pad(x, z, 9.0):
			continue
		var s := 0.4 + pow(rng.randf(), 1.9) * 2.4
		var y := height_at(x, z) + s * 0.06
		var mi := MeshInstance3D.new()
		mi.mesh = rock_a if i % 2 == 0 else rock_b
		mi.position = Vector3(x, y, z)
		mi.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.0, TAU), rng.randf_range(-0.3, 0.3))
		mi.scale = Vector3(s * rng.randf_range(0.8, 1.35), s * rng.randf_range(0.55, 0.95), s * rng.randf_range(0.8, 1.35))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)
		if s > 0.6:
			rock_obstacles.append({"x": x, "z": z, "r": s * 0.95})
		if s > 0.75:
			var body := StaticBody3D.new()
			body.position = Vector3(x, y, z)
			body.collision_layer = 1
			body.collision_mask = 0
			var cs := CollisionShape3D.new()
			var sphere := SphereShape3D.new()
			sphere.radius = s * 0.85
			cs.shape = sphere
			body.add_child(cs)
			add_child(body)
	for i in 120:
		var ang := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(160.0, 620.0)
		var x := cos(ang) * dist
		var z := sin(ang) * dist
		if track_distance(x, z) < 4.0 or _in_second_pad(x, z, 8.0):
			continue
		var s := rng.randf_range(0.32, 1.05)
		var mi := MeshInstance3D.new()
		mi.mesh = bush_mesh
		mi.position = Vector3(x, height_at(x, z) + s * 0.14, z)
		mi.rotation.y = rng.randf_range(0.0, TAU)
		mi.scale = Vector3(s * 1.15, s * 0.65, s * 1.15)
		add_child(mi)


func _make_canopy_texture() -> ImageTexture:
	const S: int = 128
	var img := Image.create_empty(S, S, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3141
	var cx := float(S) * 0.5
	var cy := float(S) * 0.54
	for y in S:
		for x in S:
			var dx := (float(x) - cx) / (float(S) * 0.45)
			var dy := (float(y) - cy) / (float(S) * 0.38)
			var r := sqrt(dx * dx + dy * dy)
			var edge := 0.85 + 0.15 * sin(atan2(dy, dx) * 9.0 + r * 6.0)
			if r > edge:
				img.set_pixel(x, y, Color(0.35, 0.4, 0.22, 0.0))
				continue
			var speck := rng.randf()
			if r > edge * 0.72 and speck < 0.25:
				img.set_pixel(x, y, Color(0.35, 0.4, 0.22, 0.0))
				continue
			var shade := clampf(0.68 + (0.5 - dy) * 0.35 + (speck - 0.5) * 0.14, 0.4, 1.0)
			img.set_pixel(x, y, Color(0.48 * shade, 0.55 * shade, 0.30 * shade, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_trees() -> void:
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.1
	trunk_mesh.bottom_radius = 0.28
	trunk_mesh.height = 4.2
	trunk_mesh.radial_segments = 7
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color.html("#4a382a")
	trunk_mat.roughness = 0.95
	trunk_mesh.material = trunk_mat

	var branch_mesh := CylinderMesh.new()
	branch_mesh.top_radius = 0.04
	branch_mesh.bottom_radius = 0.09
	branch_mesh.height = 1.9
	branch_mesh.radial_segments = 5
	branch_mesh.material = trunk_mat

	var canopy_tex := _make_canopy_texture()
	var canopy_mat := StandardMaterial3D.new()
	canopy_mat.albedo_texture = canopy_tex
	canopy_mat.albedo_color = Color.html("#9ba078")
	canopy_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	canopy_mat.alpha_scissor_threshold = 0.35
	canopy_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	canopy_mat.roughness = 0.95

	var canopy_quad := QuadMesh.new()
	canopy_quad.size = Vector2(5.4, 2.1)
	canopy_quad.material = canopy_mat

	var tree_spots := [
		Vector2(-26.0, 22.0), Vector2(40.0, 34.0), Vector2(34.0, -16.0), Vector2(-48.0, -30.0),
		Vector2(14.0, 44.0), Vector2(-14.0, -36.0), Vector2(58.0, 6.0), Vector2(-40.0, 46.0),
		Vector2(24.0, -34.0), Vector2(-32.0, -14.0), Vector2(46.0, 14.0), Vector2(-20.0, 32.0),
		Vector2(18.0, 26.0), Vector2(-56.0, 10.0),
		Vector2(-190.0, -170.0), Vector2(-320.0, -260.0), Vector2(-250.0, -330.0),
		Vector2(-350.0, -200.0), Vector2(-210.0, -90.0), Vector2(-120.0, -230.0),
		Vector2(-330.0, -330.0), Vector2(120.0, 80.0), Vector2(180.0, 140.0),
		Vector2(-130.0, 120.0), Vector2(140.0, -120.0), Vector2(-360.0, 40.0),
	]
	for spot in tree_spots:
		var x: float = spot.x
		var z: float = spot.y
		if track_distance(x, z) < 5.0:
			continue
		var y := height_at(x, z) - 0.08
		var s := _rng.randf_range(0.9, 1.25)

		var tree := Node3D.new()
		tree.position = Vector3(x, y, z)
		var rot_y := _rng.randf_range(0.0, TAU)
		tree.rotation.y = rot_y
		tree.scale = Vector3.ONE * s

		var trunk := MeshInstance3D.new()
		trunk.mesh = trunk_mesh
		trunk.position.y = 2.1
		trunk.rotation.z = _rng.randf_range(-0.08, 0.08)
		trunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		tree.add_child(trunk)

		for b in 4:
			var br := MeshInstance3D.new()
			br.mesh = branch_mesh
			var bang := TAU * float(b) / 4.0 + _rng.randf_range(-0.3, 0.3)
			br.position = Vector3(cos(bang) * 0.45, 3.1 + _rng.randf_range(-0.2, 0.35), sin(bang) * 0.45)
			br.rotation = Vector3(0.0, bang, 0.65)
			br.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			tree.add_child(br)

		for c in 4:
			var card := MeshInstance3D.new()
			card.mesh = canopy_quad
			card.position = Vector3(0.0, 4.15, 0.0)
			card.rotation.y = float(c) * PI / 4.0
			card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			tree.add_child(card)
		for c in 3:
			var cap := MeshInstance3D.new()
			cap.mesh = canopy_quad
			cap.position = Vector3(0.0, 4.85, 0.0)
			cap.rotation.y = float(c) * PI / 3.0 + 0.3
			cap.scale = Vector3(0.75, 0.78, 0.75)
			cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			tree.add_child(cap)

		add_child(tree)

		var body := StaticBody3D.new()
		body.position = Vector3(x, y, z)
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.35 * s
		cyl.height = 4.2 * s
		cs.shape = cyl
		cs.position.y = 2.1 * s
		body.add_child(cs)
		add_child(body)

		trees.append({
			"node": tree,
			"body": body,
			"cs": cs,
			"pos": Vector3(x, y, z),
			"base_scale": Vector3.ONE * s,
			"base_basis": Basis(Vector3.UP, rot_y),
			"state": "standing",
			"fall_axis": Vector3.RIGHT,
			"fall_angle": 0.0,
			"fall_vel": 0.0,
			"timer": 0.0,
		})


func _build_second_area() -> void:
	## A calm, empty 48 m pad ringed by boulders. Future castles can use this
	## clearing without clearing trees or rocks first.
	var rock_mesh := make_craggy_rock_mesh(733)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color.html("#ab9070")
	mat.roughness = 0.95
	rock_mesh.surface_set_material(0, mat)
	var rng := RandomNumberGenerator.new()
	rng.seed = 55123
	for i in 14:
		var ang := TAU * float(i) / 14.0 + rng.randf_range(-0.05, 0.05)
		var r := SECOND_PAD_RADIUS + 6.0 + rng.randf_range(-0.8, 1.4)
		var x := SECOND_SITE.x + cos(ang) * r
		var z := SECOND_SITE.y + sin(ang) * r
		var s := rng.randf_range(0.9, 1.7)
		var y := height_at(x, z)
		var mi := MeshInstance3D.new()
		mi.mesh = rock_mesh
		mi.position = Vector3(x, y + s * 0.28, z)
		mi.rotation = Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.0, TAU), rng.randf_range(-0.15, 0.15))
		mi.scale = Vector3(s * 1.15, s * 0.75, s)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)


func _build_castle_site_rings() -> void:
	## Natural boulder frame around each empty LAN castle clearing. The
	## entrance facing camp stays open for the access road; nothing is built
	## inside the pad in single-player.
	var rock_mesh := make_craggy_rock_mesh(733)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color.html("#ab9070")
	mat.roughness = 0.95
	rock_mesh.surface_set_material(0, mat)
	var rng := RandomNumberGenerator.new()
	rng.seed = 66123
	for si in CASTLE_SITES.size():
		var site: Dictionary = CASTLE_SITES[si]
		var cx := float(site["x"])
		var cz := float(site["z"])
		var entrance := atan2(-cz, -cx)
		for i in 14:
			var ang := TAU * float(i) / 14.0 + rng.randf_range(-0.05, 0.05)
			var diff := absf(angle_difference(ang, entrance))
			if diff < 0.55:
				continue
			var r := CASTLE_SITE_RADIUS + 10.0 + rng.randf_range(-1.0, 1.6)
			var x := cx + cos(ang) * r
			var z := cz + sin(ang) * r
			var s := rng.randf_range(1.0, 2.2)
			var y := height_at(x, z)
			var mi := MeshInstance3D.new()
			mi.name = "CastleRingRock_%d_%d" % [si + 1, i]
			mi.mesh = rock_mesh
			mi.position = Vector3(x, y + s * 0.28, z)
			mi.rotation = Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.0, TAU), rng.randf_range(-0.15, 0.15))
			mi.scale = Vector3(s * 1.15, s * 0.75, s)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mi)
		# A few sparse desert boulders on the dunes around the clearing.
		for i in 10:
			var ang2 := rng.randf_range(0.0, TAU)
			var dist2 := rng.randf_range(150.0, 310.0)
			var x2 := cx + cos(ang2) * dist2
			var z2 := cz + sin(ang2) * dist2
			if _castle_road_distance(x2, z2) < 12.0:
				continue
			var s2 := rng.randf_range(0.6, 2.0)
			var mi2 := MeshInstance3D.new()
			mi2.mesh = rock_mesh
			mi2.position = Vector3(x2, height_at(x2, z2) + s2 * 0.12, z2)
			mi2.rotation = Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(0.0, TAU), rng.randf_range(-0.25, 0.25))
			mi2.scale = Vector3(s2 * 1.2, s2 * 0.62, s2)
			mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mi2)


func get_save_data() -> Array:
	var out: Array = []
	for entry in trees:
		var axis: Vector3 = entry["fall_axis"]
		var node: Node3D = entry["node"]
		out.append({
			"state": String(entry["state"]),
			"timer": float(entry["timer"]),
			"fall_angle": float(entry["fall_angle"]),
			"fall_vel": float(entry["fall_vel"]),
			"fall_axis": [axis.x, axis.y, axis.z],
			"visible": node.visible,
			"scale": [node.scale.x, node.scale.y, node.scale.z],
		})
	return out


func restore(data: Array) -> void:
	for i in mini(trees.size(), data.size()):
		var entry: Dictionary = trees[i]
		if typeof(data[i]) != TYPE_DICTIONARY:
			continue
		var saved: Dictionary = data[i]
		var node: Node3D = entry["node"]
		var cs: CollisionShape3D = entry["cs"]
		var base_basis: Basis = entry["base_basis"]
		var base_scale: Vector3 = entry["base_scale"]
		var axis_arr: Array = saved.get("fall_axis", [1.0, 0.0, 0.0])
		var axis := Vector3(float(axis_arr[0]), float(axis_arr[1]), float(axis_arr[2]))
		var state_name := String(saved.get("state", "standing"))
		var timer := float(saved.get("timer", 0.0))
		var angle := float(saved.get("fall_angle", 0.0))
		node.visible = true
		node.basis = base_basis
		node.scale = base_scale
		cs.disabled = false
		match state_name:
			"falling":
				node.basis = Basis(axis, angle) * base_basis
				cs.disabled = true
			"down":
				node.basis = Basis(axis, angle) * base_basis
				cs.disabled = true
			"hidden":
				node.visible = false
				cs.disabled = true
				node.scale = base_scale
			"growing":
				var g := clampf(timer, 0.0, 1.0)
				node.scale = base_scale * lerpf(0.05, 1.0, g)
				cs.disabled = true
			_:
				state_name = "standing"
		entry["state"] = state_name
		entry["timer"] = timer
		entry["fall_angle"] = angle
		entry["fall_axis"] = axis
		entry["fall_vel"] = float(saved.get("fall_vel", 0.0))


func find_nearest_standing_tree(pos: Vector3, max_dist: float = 4.2) -> Dictionary:
	var best_dist := max_dist
	var best: Dictionary = {}
	for entry in trees:
		if String(entry["state"]) != "standing":
			continue
		var tp: Vector3 = entry["pos"]
		var d := Vector2(tp.x - pos.x, tp.z - pos.z).length()
		if d < best_dist:
			best_dist = d
			best = entry
	return best


func topple_tree(entry: Dictionary, from_pos: Vector3) -> void:
	if entry.is_empty() or String(entry["state"]) != "standing":
		return
	var tp: Vector3 = entry["pos"]
	var dir := Vector3(tp.x - from_pos.x, 0.0, tp.z - from_pos.z)
	if dir.length_squared() < 0.001:
		dir = Vector3.FORWARD
	dir = dir.normalized()
	var axis := Vector3.UP.cross(dir).normalized()
	if axis.length_squared() < 0.001:
		axis = Vector3.RIGHT
	entry["state"] = "falling"
	entry["fall_axis"] = axis
	entry["fall_angle"] = 0.0
	entry["fall_vel"] = 0.45
	var cs: CollisionShape3D = entry["cs"]
	cs.disabled = true


func _update_trees(delta: float) -> void:
	for entry in trees:
		var st: String = entry["state"]
		var node: Node3D = entry["node"]
		if st == "falling":
			var vel := float(entry["fall_vel"]) + 3.6 * delta
			var ang := float(entry["fall_angle"]) + vel * delta
			var max_ang := PI * 0.47
			if ang >= max_ang:
				ang = max_ang
				entry["state"] = "down"
				entry["timer"] = 6.0
			else:
				entry["fall_vel"] = vel
			entry["fall_angle"] = ang
			var axis: Vector3 = entry["fall_axis"]
			var base_b: Basis = entry["base_basis"]
			node.basis = Basis(axis, ang) * base_b
		elif st == "down":
			var tm := float(entry["timer"]) - delta
			entry["timer"] = tm
			if tm <= 0.0:
				node.visible = false
				entry["state"] = "hidden"
				entry["timer"] = _rng.randf_range(48.0, 80.0)
		elif st == "hidden":
			var tm := float(entry["timer"]) - delta
			entry["timer"] = tm
			if tm <= 0.0:
				node.visible = true
				node.basis = entry["base_basis"]
				node.scale = Vector3.ONE * 0.05
				entry["state"] = "growing"
				entry["timer"] = 0.0
		elif st == "growing":
			var g := minf(1.0, float(entry["timer"]) + delta * 0.65)
			entry["timer"] = g
			var bs: Vector3 = entry["base_scale"]
			node.scale = bs * lerpf(0.05, 1.0, g)
			if g >= 1.0:
				node.scale = bs
				entry["state"] = "standing"
				var cs: CollisionShape3D = entry["cs"]
				cs.disabled = false


func _build_emplacement() -> void:
	_build_sandbags()
	_build_crates()
	_build_drums()
	_build_casings()
	_build_flag()
	_build_radio_mast()


func _make_sandbag_mesh() -> ArrayMesh:
	var cap := CapsuleMesh.new()
	cap.radius = 0.25
	cap.height = 0.96
	cap.radial_segments = 12
	cap.rings = 4
	var arrays := cap.get_mesh_arrays()
	var verts := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var normals := arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array

	for i in verts.size():
		# Lay capsule along X axis (length) and flatten slightly into a real packed sandbag.
		var p := Vector3(verts[i].y, verts[i].x * 0.78, verts[i].z * 1.06)
		var n := (
			sin(p.x * 16.0 + p.y * 11.0 + p.z * 13.0) * 0.5
			+ sin(p.x * 29.0 - p.z * 19.0 + p.y * 7.5) * 0.5
		)
		p.x += signf(p.x) * n * 0.018
		p.z += signf(p.z) * n * 0.024
		p.y += n * 0.012
		var end_pinch := clampf((absf(p.x) - 0.26) / 0.24, 0.0, 1.0)
		p.y *= 1.0 - end_pinch * 0.36
		p.z *= 1.0 + end_pinch * 0.07
		if p.y < -0.15:
			p.y = lerpf(p.y, -0.15, 0.65)
		verts[i] = p

	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var st := SurfaceTool.new()
	st.create_from(mesh, 0)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


func _make_burlap_textures() -> Dictionary:
	const S: int = 256
	var albedo := Image.create_empty(S, S, false, Image.FORMAT_RGB8)
	var heights := PackedFloat32Array()
	heights.resize(S * S)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6621

	for y in S:
		for x in S:
			var warp := sin(float(y) * PI * 2.0 / 4.0) * 0.5 + 0.5
			var weft := sin(float(x) * PI * 2.0 / 4.0) * 0.5 + 0.5
			var weave := (warp * 0.55 + weft * 0.45)
			var grit := rng.randf_range(-0.08, 0.08)
			var seam := 0.0
			if absf(float(x) - float(S) * 0.5) < 2.5 or absf(float(y) - 32.0) < 1.8 or absf(float(y) - float(S - 32)) < 1.8:
				seam = -0.22
			var h := clampf(weave * 0.7 + grit + seam + 0.3, 0.0, 1.0)
			heights[y * S + x] = h
			var c := Color.html("#bfa97e").lightened((weave - 0.5) * 0.16 + grit * 0.5)
			if seam < 0.0:
				c = c.darkened(0.28)
			albedo.set_pixel(x, y, c)

	var normal := Image.create_empty(S, S, false, Image.FORMAT_RGB8)
	for y in S:
		var ym := (y - 1 + S) % S
		var yp := (y + 1) % S
		for x in S:
			var xm := (x - 1 + S) % S
			var xp := (x + 1) % S
			var dx := (heights[y * S + xp] - heights[y * S + xm]) * 2.6
			var dy := (heights[yp * S + x] - heights[ym * S + x]) * 2.6
			var n := Vector3(-dx, -dy, 1.0).normalized()
			normal.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))

	albedo.generate_mipmaps()
	normal.generate_mipmaps()
	return {
		"albedo": ImageTexture.create_from_image(albedo),
		"normal": ImageTexture.create_from_image(normal),
	}


func _build_sandbags() -> void:
	var bag_mesh := _make_sandbag_mesh()
	var transforms: Array[Transform3D] = []
	var colors: PackedColorArray = PackedColorArray()

	var layers := 3
	var per_layer := 52
	var radius := 8.4
	for layer in layers:
		var stagger := 0.5 if layer % 2 == 1 else 0.0
		for i in per_layer:
			var ang := ((float(i) + stagger) / float(per_layer)) * TAU + _rng.randf_range(-0.008, 0.008)
			var rear := -PI * 0.5
			var delta := atan2(sin(ang - rear), cos(ang - rear))
			if absf(delta) < 0.17:
				continue
			var r := radius - float(layer) * 0.06 + _rng.randf_range(-0.08, 0.08)
			var x := cos(ang) * r
			var z := sin(ang) * r
			# Embed bottom bags firmly into sand (+0.10) and interlock upper layers snugly (+0.29m step).
			var y := height_at(x, z) + 0.10 + float(layer) * 0.29
			var yaw := -ang + PI * 0.5 + _rng.randf_range(-0.06, 0.06)
			var tilt := _rng.randf_range(-0.05, 0.05)
			var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, tilt) * Basis.from_scale(Vector3(_rng.randf_range(0.95, 1.06), _rng.randf_range(0.95, 1.05), _rng.randf_range(0.95, 1.06)))
			transforms.append(Transform3D(basis, Vector3(x, y, z)))
			colors.append(Color.from_hsv(0.11, _rng.randf_range(0.28, 0.38), _rng.randf_range(0.72, 0.92)))

	var loose := [Vector2(5.7, -1.6), Vector2(6.4, -0.5), Vector2(5.0, -2.4), Vector2(7.0, -1.1)]
	for spot in loose:
		var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU))
		transforms.append(Transform3D(basis, Vector3(spot.x, height_at(spot.x, spot.y) + 0.10, spot.y)))
		colors.append(Color.from_hsv(0.11, 0.34, _rng.randf_range(0.74, 0.88)))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = bag_mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var burlap := _make_burlap_textures()
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Sandbags"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var bag_mat := StandardMaterial3D.new()
	bag_mat.vertex_color_use_as_albedo = true
	bag_mat.albedo_texture = burlap["albedo"]
	bag_mat.normal_enabled = true
	bag_mat.normal_texture = burlap["normal"]
	bag_mat.normal_scale = 0.65
	bag_mat.roughness = 0.96
	bag_mat.metallic = 0.0
	bag_mat.metallic_specular = 0.08
	bag_mat.uv1_scale = Vector3(1.5, 1.0, 1.0)
	mmi.material_override = bag_mat
	add_child(mmi)


func _build_crates() -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.44, 0.35, 0.23)
	wood.roughness = 0.9
	var strap := StandardMaterial3D.new()
	strap.albedo_color = Color(0.2, 0.2, 0.18)
	strap.roughness = 0.6
	strap.metallic = 0.5

	var spots := [
		[Vector3(4.6, 0.31, 3.2), Vector3(1.05, 0.62, 0.7), 0.1],
		[Vector3(5.4, 0.29, 2.4), Vector3(0.95, 0.58, 0.66), 0.55],
		[Vector3(4.85, 0.87, 2.85), Vector3(0.8, 0.5, 0.6), 0.25],
	]
	for spot in spots:
		var box := BoxMesh.new()
		box.size = spot[1]
		box.material = wood
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.position = spot[0]
		mi.rotation.y = spot[2]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)

		var band := BoxMesh.new()
		band.size = Vector3(spot[1].x * 0.12, spot[1].y * 1.02, spot[1].z * 1.02)
		band.material = strap
		var bmi := MeshInstance3D.new()
		bmi.mesh = band
		bmi.position = spot[0]
		bmi.position.x += spot[1].x * 0.28
		bmi.rotation.y = spot[2]
		add_child(bmi)


func _build_drums() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.31, 0.25)
	mat.roughness = 0.6
	mat.metallic = 0.5

	for i in 3:
		var x := -5.6 + i * 0.72
		var z := 2.2 + float(i % 2) * 0.6
		var drum := CylinderMesh.new()
		drum.top_radius = 0.3
		drum.bottom_radius = 0.3
		drum.height = 0.92
		drum.radial_segments = 14
		drum.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = drum
		mi.position = Vector3(x, height_at(x, z) + 0.46, z)
		mi.rotation.y = _rng.randf_range(0.0, TAU)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)


func _build_casings() -> void:
	var casing := CylinderMesh.new()
	casing.top_radius = 0.028
	casing.bottom_radius = 0.028
	casing.height = 0.17
	casing.radial_segments = 6
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.6, 0.28)
	mat.roughness = 0.3
	mat.metallic = 0.95
	casing.material = mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = casing
	mm.instance_count = 80
	for i in 80:
		var ang := _rng.randf_range(0.0, TAU)
		var dist := _rng.randf_range(1.8, 5.2)
		var x := cos(ang) * dist
		var z := sin(ang) * dist + 0.6
		var basis := Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.UP, _rng.randf_range(0.0, TAU))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(x, 0.03, z)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)


func _build_flag() -> void:
	var x := -10.5
	var z := 7.5
	var base := height_at(x, z)
	var pole_h := 8.2

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.065
	pole_mesh.bottom_radius = 0.11
	pole_mesh.height = pole_h
	pole_mesh.radial_segments = 10
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.5, 0.5, 0.48)
	pole_mat.metallic = 0.7
	pole_mat.roughness = 0.45
	pole_mesh.material = pole_mat

	var pole := MeshInstance3D.new()
	pole.mesh = pole_mesh
	pole.position = Vector3(x, base + pole_h * 0.5, z)
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(pole)

	var finial := MeshInstance3D.new()
	var finial_mesh := SphereMesh.new()
	finial_mesh.radius = 0.13
	finial_mesh.height = 0.26
	finial_mesh.radial_segments = 10
	finial_mesh.rings = 6
	finial_mesh.material = pole_mat
	finial.mesh = finial_mesh
	finial.position = Vector3(x, base + pole_h, z)
	add_child(finial)

	var cloth := PlaneMesh.new()
	cloth.size = Vector2(3.5, 2.0)
	cloth.subdivide_width = 24
	cloth.subdivide_depth = 10
	cloth.orientation = PlaneMesh.FACE_Z

	var shader := load("res://scripts/flag.gdshader") as Shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("albedo", _make_flag_texture())

	var flag := MeshInstance3D.new()
	flag.mesh = cloth
	flag.material_override = mat
	flag.position = Vector3(x + 1.81, base + pole_h - 1.15, z)
	flag.rotation.y = 0.24
	flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(flag)

	var body := StaticBody3D.new()
	body.position = Vector3(x, base, z)
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.22
	cyl.height = pole_h
	cs.shape = cyl
	cs.position.y = pole_h * 0.5
	body.add_child(cs)
	add_child(body)


func _make_flag_texture() -> ImageTexture:
	var w := 128
	var h := 64
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.9, 0.9, 0.88))
	img.fill_rect(Rect2i(0, 0, w, 21), Color(0.12, 0.47, 0.23))
	img.fill_rect(Rect2i(0, 43, w, 21), Color(0.78, 0.13, 0.18))

	var cx := w / 2
	var cy := h / 2
	for yy in range(cy - 9, cy + 9):
		for xx in range(cx - 6, cx + 6):
			var dx := float(xx - cx) / 6.0
			var dy := float(yy - cy) / 9.0
			if dx * dx + dy * dy < 1.0:
				img.set_pixel(xx, yy, Color(0.72, 0.1, 0.14))
	for i in 10:
		img.set_pixel(cx, cy - 12 + i, Color(0.72, 0.1, 0.14))
		img.set_pixel(cx - 3, cy - 10 + i, Color(0.72, 0.1, 0.14))
		img.set_pixel(cx + 3, cy - 10 + i, Color(0.72, 0.1, 0.14))
	return ImageTexture.create_from_image(img)


func _build_radio_mast() -> void:
	var x := -74.0
	var z := 62.0
	var base := height_at(x, z)
	var h := 27.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.35, 0.32)
	mat.roughness = 0.8
	mat.metallic = 0.45

	var leg_mesh := CylinderMesh.new()
	leg_mesh.top_radius = 0.07
	leg_mesh.bottom_radius = 0.12
	leg_mesh.height = h
	leg_mesh.radial_segments = 5
	leg_mesh.material = mat

	for i in 3:
		var ang := TAU * float(i) / 3.0
		var leg := MeshInstance3D.new()
		leg.mesh = leg_mesh
		leg.position = Vector3(x + cos(ang) * 1.2, base + h * 0.5, z + sin(ang) * 1.2)
		leg.rotation = Vector3(sin(ang) * 0.085, 0.0, -cos(ang) * 0.085)
		add_child(leg)

	for i in range(1, 5):
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = maxf(0.1, 2.4 * (1.0 - float(i) / 5.0) * 0.8 - 0.04)
		torus.outer_radius = maxf(0.14, 2.4 * (1.0 - float(i) / 5.0) * 0.8)
		torus.rings = 12
		torus.ring_segments = 4
		torus.material = mat
		ring.mesh = torus
		ring.position = Vector3(x, base + h * float(i) / 5.0, z)
		add_child(ring)

	var beacon_mesh := SphereMesh.new()
	beacon_mesh.radius = 0.28
	beacon_mesh.height = 0.56
	beacon_mesh.radial_segments = 10
	beacon_mesh.rings = 6
	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.albedo_color = Color(1.0, 0.18, 0.1)
	beacon_mat.emission_enabled = true
	beacon_mat.emission = Color(1.0, 0.16, 0.08)
	beacon_mat.emission_energy_multiplier = 3.0
	beacon_mesh.material = beacon_mat
	_beacon = MeshInstance3D.new()
	_beacon.mesh = beacon_mesh
	_beacon.position = Vector3(x, base + h + 1.6, z)
	add_child(_beacon)


func _build_dust() -> void:
	var soft := GameFx.soft_texture()
	var sites := [
		{"pos": Vector3(0.0, 6.0, 0.0), "half": 70.0, "amount": 90},
		{"pos": Vector3(SECOND_SITE.x, 6.0, SECOND_SITE.y), "half": 95.0, "amount": 70},
	]
	for site in sites:
		var half := float(site["half"])
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(half, 14.0, half)
		process.direction = Vector3(1.0, 0.1, 0.3)
		process.spread = 35.0
		process.initial_velocity_min = 0.3
		process.initial_velocity_max = 1.4
		process.gravity = Vector3(0.05, -0.02, 0.02)
		process.scale_min = 0.6
		process.scale_max = 1.8
		process.color = Color(0.85, 0.7, 0.52, 0.16)

		var quad := QuadMesh.new()
		quad.size = Vector2(0.22, 0.22)
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.albedo_color = Color(0.95, 0.86, 0.7, 0.5)
		mat.albedo_texture = soft
		mat.emission_enabled = true
		mat.emission = Color(0.9, 0.75, 0.55)
		mat.emission_energy_multiplier = 0.4
		quad.material = mat

		var dust := GPUParticles3D.new()
		dust.amount = int(site["amount"])
		dust.lifetime = 24.0
		dust.preprocess = 12.0
		dust.process_material = process
		dust.draw_pass_1 = quad
		dust.visibility_aabb = AABB(Vector3(-half, -20.0, -half), Vector3(half * 2.0, 60.0, half * 2.0))
		dust.position = site["pos"]
		add_child(dust)
