class_name GameFx
extends Node3D
## Explosions (fireball, shockwave ring, smoke, sparks, debris), burning wrecks and dust puffs.

var world: DesertWorld

var _puffs: Array[MeshInstance3D] = []
var _puff_mats: Array[StandardMaterial3D] = []
var _puff_life: PackedFloat32Array = PackedFloat32Array()
var _puff_max: PackedFloat32Array = PackedFloat32Array()
var _puff_scale: PackedFloat32Array = PackedFloat32Array()
var _next_puff: int = 0

var _sprites: Array[Dictionary] = []
var _debris: Array[Dictionary] = []
var _wrecks: Array[Dictionary] = []
var _ground_impacts: Array[Dictionary] = []
var _next_ground_impact: int = 0

var _puff_mesh: SphereMesh
var _quad_mesh: QuadMesh
var _debris_mesh: BoxMesh
var _debris_mat: StandardMaterial3D
var _blast_light: OmniLight3D
var _blast_age: float = 1.0
var _blast_life: float = 0.36
var _blast_power: float = 0.0
var _rng := RandomNumberGenerator.new()

static var _soft_texture: ImageTexture
static var _fireball_texture: ImageTexture
static var _ring_texture: ImageTexture
static var _smoke_texture: ImageTexture


static func soft_texture() -> ImageTexture:
	if _soft_texture != null:
		return _soft_texture
	var size := 64
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size, size) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(float(x) + 0.5, float(y) + 0.5).distance_to(center) / (float(size) * 0.5)
			var a := clampf(1.0 - d, 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a))
	_soft_texture = ImageTexture.create_from_image(image)
	return _soft_texture


static func fireball_texture() -> ImageTexture:
	if _fireball_texture != null:
		return _fireball_texture
	const S: int = 128
	var img := Image.create_empty(S, S, false, Image.FORMAT_RGBA8)
	var half := float(S) * 0.5
	for y in S:
		for x in S:
			var u := (float(x) + 0.5 - half) / half
			var v := (float(y) + 0.5 - half) / half
			var r := sqrt(u * u + v * v)
			if r >= 1.0:
				img.set_pixel(x, y, Color(0.6, 0.12, 0.0, 0.0))
				continue
			# Lumpy radial fireball profile matching React's createFireballTexture().
			var lump := sin(u * 9.0 + v * 7.0) * 0.07 + cos(u * 13.0 - v * 11.0) * 0.05
			var t := clampf(r + lump * (1.0 - r * 0.4), 0.0, 1.0)
			var col: Color
			if t < 0.22:
				col = Color(1.0, 1.0, 0.96, 1.0).lerp(Color(1.0, 0.95, 0.74, 0.98), t / 0.22)
			elif t < 0.48:
				col = Color(1.0, 0.95, 0.74, 0.98).lerp(Color(1.0, 0.72, 0.31, 0.85), (t - 0.22) / 0.26)
			elif t < 0.74:
				col = Color(1.0, 0.72, 0.31, 0.85).lerp(Color(1.0, 0.36, 0.09, 0.38), (t - 0.48) / 0.26)
			else:
				col = Color(1.0, 0.36, 0.09, 0.38).lerp(Color(0.62, 0.12, 0.0, 0.0), (t - 0.74) / 0.26)
			img.set_pixel(x, y, col)
	_fireball_texture = ImageTexture.create_from_image(img)
	return _fireball_texture


static func ring_texture() -> ImageTexture:
	if _ring_texture != null:
		return _ring_texture
	const S: int = 128
	var img := Image.create_empty(S, S, false, Image.FORMAT_RGBA8)
	var half := float(S) * 0.5
	for y in S:
		for x in S:
			var u := (float(x) + 0.5 - half) / half
			var v := (float(y) + 0.5 - half) / half
			var r := sqrt(u * u + v * v)
			var a := 0.0
			if r > 0.6 and r < 1.0:
				a = smoothstep(0.6, 0.88, r) * (1.0 - smoothstep(0.88, 1.0, r)) * 0.9
			img.set_pixel(x, y, Color(1.0, 0.92, 0.76, a))
	_ring_texture = ImageTexture.create_from_image(img)
	return _ring_texture


static func smoke_texture() -> ImageTexture:
	if _smoke_texture != null:
		return _smoke_texture
	const S: int = 128
	var img := Image.create_empty(S, S, false, Image.FORMAT_RGBA8)
	var half := float(S) * 0.5
	for y in S:
		for x in S:
			var u := (float(x) + 0.5 - half) / half
			var v := (float(y) + 0.5 - half) / half
			var r := sqrt(u * u + v * v)
			if r >= 1.0:
				img.set_pixel(x, y, Color(0.8, 0.78, 0.74, 0.0))
				continue
			var blotch := 0.86 + 0.14 * sin(u * 10.0 + v * 8.0) * cos(u * 14.0 - v * 12.0)
			var a := pow(clampf(1.0 - r, 0.0, 1.0), 1.45) * 0.85 * blotch
			var shade := lerpf(1.0, 0.82, r)
			img.set_pixel(x, y, Color(shade, shade * 0.98, shade * 0.94, clampf(a, 0.0, 1.0)))
	_smoke_texture = ImageTexture.create_from_image(img)
	return _smoke_texture


func _ready() -> void:
	_rng.seed = 6661
	_puff_mesh = SphereMesh.new()
	_puff_mesh.radius = 0.5
	_puff_mesh.height = 1.0
	_puff_mesh.radial_segments = 8
	_puff_mesh.rings = 4

	for i in 24:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.78, 0.65, 0.47, 0.0)
		mat.emission_enabled = true
		mat.emission = Color(0.6, 0.5, 0.36)
		mat.emission_energy_multiplier = 0.2
		var mi := MeshInstance3D.new()
		mi.mesh = _puff_mesh
		mi.material_override = mat
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_puffs.append(mi)
		_puff_mats.append(mat)
		_puff_life.append(0.0)
		_puff_max.append(0.6)
		_puff_scale.append(1.0)

	_quad_mesh = QuadMesh.new()
	_quad_mesh.size = Vector2.ONE

	_debris_mesh = BoxMesh.new()
	_debris_mesh.size = Vector3(0.26, 0.16, 0.34)
	_debris_mat = StandardMaterial3D.new()
	_debris_mat.albedo_color = Color.html("#2a2a28")
	_debris_mat.roughness = 0.85
	_debris_mat.metallic = 0.35
	_debris_mesh.material = _debris_mat

	_blast_light = OmniLight3D.new()
	_blast_light.light_color = Color.html("#ffa552")
	_blast_light.light_energy = 0.0
	_blast_light.omni_range = 90.0
	_blast_light.shadow_enabled = false
	add_child(_blast_light)

	_build_ground_impact_pool()


func _build_ground_impact_pool() -> void:
	var dirt_ramp := Gradient.new()
	dirt_ramp.set_color(0, Color(0.92, 0.78, 0.56, 0.85))
	dirt_ramp.add_point(0.35, Color(0.76, 0.60, 0.40, 0.72))
	dirt_ramp.set_color(dirt_ramp.get_point_count() - 1, Color(0.56, 0.44, 0.30, 0.0))
	var dirt_ramp_tex := GradientTexture1D.new()
	dirt_ramp_tex.gradient = dirt_ramp

	var dirt_curve := Curve.new()
	dirt_curve.add_point(Vector2(0.0, 0.4))
	dirt_curve.add_point(Vector2(0.22, 1.0))
	dirt_curve.add_point(Vector2(1.0, 0.65))
	var dirt_curve_tex := CurveTexture.new()
	dirt_curve_tex.curve = dirt_curve

	var dirt_proc := ParticleProcessMaterial.new()
	dirt_proc.direction = Vector3.UP
	dirt_proc.spread = 19.0
	dirt_proc.initial_velocity_min = 5.0
	dirt_proc.initial_velocity_max = 13.0
	dirt_proc.gravity = Vector3(0.0, -18.0, 0.0)
	dirt_proc.damping_min = 2.6
	dirt_proc.damping_max = 4.5
	dirt_proc.scale_min = 0.35
	dirt_proc.scale_max = 0.95
	dirt_proc.scale_curve = dirt_curve_tex
	dirt_proc.color_ramp = dirt_ramp_tex

	var dirt_quad := QuadMesh.new()
	dirt_quad.size = Vector2(0.36, 0.36)
	var dirt_mat := StandardMaterial3D.new()
	dirt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dirt_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dirt_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dirt_mat.albedo_color = Color.WHITE
	dirt_mat.albedo_texture = smoke_texture()
	dirt_mat.vertex_color_use_as_albedo = true
	dirt_mat.disable_receive_shadows = true
	dirt_quad.material = dirt_mat

	var clod_proc := ParticleProcessMaterial.new()
	clod_proc.direction = Vector3.UP
	clod_proc.spread = 24.0
	clod_proc.initial_velocity_min = 5.5
	clod_proc.initial_velocity_max = 12.5
	clod_proc.gravity = Vector3(0.0, -28.0, 0.0)
	clod_proc.angular_velocity_min = -420.0
	clod_proc.angular_velocity_max = 420.0
	clod_proc.scale_min = 0.04
	clod_proc.scale_max = 0.11

	var clod_mesh := DesertWorld.make_craggy_rock_mesh(17)
	var clod_mat := StandardMaterial3D.new()
	clod_mat.albedo_color = Color.html("#785c3d")
	clod_mat.roughness = 0.96
	clod_mesh.surface_set_material(0, clod_mat)

	var spark_ramp := Gradient.new()
	spark_ramp.set_color(0, Color(1.0, 0.96, 0.78, 1.0))
	spark_ramp.add_point(0.4, Color(1.0, 0.62, 0.22, 0.9))
	spark_ramp.set_color(spark_ramp.get_point_count() - 1, Color(1.0, 0.35, 0.08, 0.0))
	var spark_ramp_tex := GradientTexture1D.new()
	spark_ramp_tex.gradient = spark_ramp

	var spark_proc := ParticleProcessMaterial.new()
	spark_proc.direction = Vector3.UP
	spark_proc.spread = 38.0
	spark_proc.initial_velocity_min = 7.5
	spark_proc.initial_velocity_max = 17.5
	spark_proc.gravity = Vector3(0.0, -22.0, 0.0)
	spark_proc.scale_min = 0.65
	spark_proc.scale_max = 1.2
	spark_proc.color_ramp = spark_ramp_tex

	var spark_mesh := _make_crossed_spark_mesh()

	for i in 12:
		var root := Node3D.new()
		root.name = "GroundImpactRig%d" % i
		add_child(root)

		var dirt := GPUParticles3D.new()
		dirt.amount = 54
		dirt.lifetime = 0.72
		dirt.one_shot = true
		dirt.explosiveness = 0.94
		dirt.randomness = 0.35
		dirt.emitting = false
		dirt.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 16, 16))
		dirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dirt.process_material = dirt_proc
		dirt.draw_pass_1 = dirt_quad
		root.add_child(dirt)

		var clods := GPUParticles3D.new()
		clods.amount = 28
		clods.lifetime = 0.56
		clods.one_shot = true
		clods.explosiveness = 0.96
		clods.randomness = 0.4
		clods.emitting = false
		clods.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 16, 16))
		clods.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		clods.process_material = clod_proc
		clods.draw_pass_1 = clod_mesh
		root.add_child(clods)

		var sparks := GPUParticles3D.new()
		sparks.amount = 16
		sparks.lifetime = 0.34
		sparks.one_shot = true
		sparks.explosiveness = 0.98
		sparks.emitting = false
		sparks.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
		sparks.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 16, 16))
		sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sparks.process_material = spark_proc
		sparks.draw_pass_1 = spark_mesh
		root.add_child(sparks)

		_ground_impacts.append({"root": root, "dirt": dirt, "clods": clods, "sparks": sparks})


func _make_crossed_spark_mesh() -> ArrayMesh:
	var w := 0.028
	var h := 0.14
	var verts := PackedVector3Array([
		Vector3(-w, -h, 0.0), Vector3(w, -h, 0.0), Vector3(w, h, 0.0),
		Vector3(-w, -h, 0.0), Vector3(w, h, 0.0), Vector3(-w, h, 0.0),
		Vector3(0.0, -h, -w), Vector3(0.0, -h, w), Vector3(0.0, h, w),
		Vector3(0.0, -h, -w), Vector3(0.0, h, w), Vector3(0.0, h, -w),
	])
	var uvs := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
	])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = soft_texture()
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = Color.html("#ffba5a")
	mat.emission_energy_multiplier = 3.8
	mesh.surface_set_material(0, mat)
	return mesh


func spawn_ground_bullet_impact(position: Vector3, normal: Vector3 = Vector3.UP, strength: float = 1.0) -> void:
	if not _ground_impacts.is_empty():
		var rig := _ground_impacts[_next_ground_impact]
		_next_ground_impact = (_next_ground_impact + 1) % _ground_impacts.size()
		var root: Node3D = rig["root"]
		root.global_position = position + normal * 0.05
		var up := normal.normalized() if normal.length_squared() > 0.01 else Vector3.UP
		var ref := Vector3.FORWARD if absf(up.dot(Vector3.UP)) > 0.96 else Vector3.UP
		var x_axis := ref.cross(up).normalized()
		var z_axis := x_axis.cross(up).normalized()
		root.global_transform.basis = Basis(x_axis, up, z_axis).scaled(Vector3.ONE * clampf(strength, 0.65, 1.6))
		(rig["dirt"] as GPUParticles3D).restart()
		(rig["dirt"] as GPUParticles3D).emitting = true
		(rig["clods"] as GPUParticles3D).restart()
		(rig["clods"] as GPUParticles3D).emitting = true
		(rig["sparks"] as GPUParticles3D).restart()
		(rig["sparks"] as GPUParticles3D).emitting = true

	spawn_flash(position + normal * 0.14, 0.55 * strength, Color.html("#ffbf6e"))
	_spawn_sprite(position + normal * 0.25, smoke_texture(), {
		"color": Color.html("#c8ab80"),
		"size": 1.15 * strength,
		"grow": 3.8 * strength,
		"life": 1.1,
		"opacity": 0.44,
		"vel": normal * (2.6 * strength) + Vector3(_rng.randf_range(-0.6, 0.6), 0.7, _rng.randf_range(-0.6, 0.6)),
		"drag": 1.5,
		"buoyancy": 0.9,
		"fade_pow": 1.35,
		"additive": false,
		"emission": 0.0,
	})
	_spawn_sprite(position + normal * 0.09, ring_texture(), {
		"color": Color.html("#e8cfa2"),
		"size": 0.5 * strength,
		"grow": 4.2 * strength,
		"life": 0.28,
		"opacity": 0.32,
		"fade_pow": 1.8,
		"additive": false,
	})


func _process(delta: float) -> void:
	for i in _puffs.size():
		if _puff_life[i] <= 0.0:
			continue
		_puff_life[i] -= delta
		var t := clampf(1.0 - _puff_life[i] / _puff_max[i], 0.0, 1.0)
		var s := _puff_scale[i] * (0.35 + t * 1.8)
		_puffs[i].scale = Vector3(s, s * 0.75, s)
		_puff_mats[i].albedo_color.a = (1.0 - t) * 0.5
		if _puff_life[i] <= 0.0:
			_puffs[i].visible = false

	_update_sprites(delta)
	_update_debris(delta)
	_update_wrecks(delta)

	if _blast_power > 0.0:
		_blast_age += delta
		var bt := _blast_age / _blast_life
		if bt >= 1.0:
			_blast_power = 0.0
			_blast_light.light_energy = 0.0
		else:
			_blast_light.light_energy = _blast_power * pow(1.0 - bt, 2.0)


func spawn_dust(position: Vector3, strength: float = 1.0) -> void:
	var index := _next_puff
	_next_puff = (_next_puff + 1) % _puffs.size()
	var mi := _puffs[index]
	mi.global_position = position + Vector3(0.0, 0.1, 0.0)
	mi.visible = true
	mi.scale = Vector3.ONE * 0.2
	_puff_life[index] = 0.65
	_puff_max[index] = 0.65
	_puff_scale[index] = strength * 1.3
	_puff_mats[index].albedo_color = Color(0.78, 0.65, 0.47, 0.5)


func spawn_muzzle_smoke(position: Vector3, velocity: Vector3, size: float = 0.55) -> void:
	_spawn_sprite(position, smoke_texture(), {
		"color": Color.html("#d8ccb8"),
		"size": size,
		"grow": size * 2.2,
		"life": 0.95,
		"opacity": 0.28,
		"vel": velocity,
		"drag": 1.6,
		"buoyancy": 0.9,
		"fade_pow": 1.3,
		"additive": false,
		"emission": 0.0,
	})


func spawn_trail_puff(position: Vector3, velocity: Vector3, size: float = 1.1, color: Color = Color.html("#cfc8bc"), life: float = 1.6, opacity: float = 0.34) -> void:
	_spawn_sprite(position, smoke_texture(), {
		"color": color,
		"size": size,
		"grow": size * 2.4,
		"life": life,
		"opacity": opacity,
		"vel": velocity,
		"drag": 1.1,
		"buoyancy": 0.6,
		"fade_pow": 1.2,
		"additive": false,
		"emission": 0.0,
	})


func spawn_flash(position: Vector3, scale: float = 1.0, color: Color = Color.html("#ffd08a")) -> void:
	_spawn_sprite(position, soft_texture(), {
		"color": color,
		"size": 1.4 * scale,
		"grow": 5.5 * scale,
		"life": 0.1,
		"opacity": 0.9,
		"fade_pow": 2.0,
		"additive": true,
		"emission": 3.5,
	})


func spawn_sparks(position: Vector3, count: int = 14, scale: float = 0.4, color: Color = Color.html("#ffd98a")) -> void:
	spawn_flash(position, scale * 1.1, color)
	for i in count:
		var a := _rng.randf_range(0.0, TAU)
		var up := _rng.randf_range(0.4, 1.35)
		var spd := _rng.randf_range(5.5, 15.0) * (0.65 + scale)
		_spawn_sprite(position, soft_texture(), {
			"color": color if i % 2 == 0 else Color.html("#fff3c4"),
			"size": _rng.randf_range(0.2, 0.4) * (0.75 + scale),
			"grow": 0.14 * scale,
			"life": _rng.randf_range(0.35, 0.7),
			"opacity": 1.0,
			"vel": Vector3(cos(a) * spd * 0.75, up * spd, sin(a) * spd * 0.75),
			"drag": 1.3,
			"buoyancy": -13.0,
			"fade_pow": 1.3,
			"additive": true,
			"emission": 4.2,
		})


func spawn_explosion(position: Vector3, scale: float = 1.0) -> void:
	var s := scale * 1.65
	var fb_tex := fireball_texture()
	var sm_tex := smoke_texture()
	var rg_tex := ring_texture()
	var gl_tex := soft_texture()

	# 1. Hot core.
	_spawn_sprite(position, fb_tex, {
		"color": Color.html("#ffc27a"),
		"size": 4.2 * s,
		"grow": 16.0 * s,
		"life": 0.5,
		"opacity": 0.9,
		"fade_pow": 2.0,
		"buoyancy": 1.8,
		"additive": true,
		"emission": 3.8,
	})

	# 2. Expanding additive fireball chunks.
	var fire_colors := [Color.html("#ffe2a0"), Color.html("#ff9226"), Color.html("#ff5412")]
	for i in 14:
		var v := Vector3(_rng.randf_range(-7.5, 7.5), _rng.randf_range(-1.5, 13.0), _rng.randf_range(-7.5, 7.5)) * s
		_spawn_sprite(position, fb_tex, {
			"color": fire_colors[i % 3],
			"size": _rng.randf_range(1.6, 4.2) * s,
			"grow": _rng.randf_range(6.5, 16.5) * s,
			"life": _rng.randf_range(0.45, 1.15),
			"opacity": 0.84,
			"vel": v,
			"drag": 1.4,
			"buoyancy": 3.4,
			"fade_pow": 1.5,
			"additive": true,
			"emission": 2.8,
		})

	# 3. Opaque sooty flame puffs giving the fireball internal structure.
	for i in 9:
		var v := Vector3(_rng.randf_range(-4.0, 4.0), _rng.randf_range(-0.6, 5.5), _rng.randf_range(-4.0, 4.0)) * s
		_spawn_sprite(position, fb_tex, {
			"color": Color.html("#9a4d22") if i % 2 == 0 else Color.html("#6a3218"),
			"size": _rng.randf_range(2.6, 5.4) * s,
			"grow": _rng.randf_range(7.5, 16.5) * s,
			"life": _rng.randf_range(0.75, 1.6),
			"opacity": 0.68,
			"delay": _rng.randf_range(0.0, 0.08),
			"vel": v,
			"drag": 1.15,
			"buoyancy": 2.2,
			"fade_pow": 1.3,
			"additive": false,
			"emission": 0.55,
		})

	# 4. Delayed secondary ignitions.
	_spawn_sprite(position, fb_tex, {
		"color": Color.html("#ff8f2e"),
		"size": 3.0 * s,
		"grow": 12.0 * s,
		"life": 0.52,
		"opacity": 0.8,
		"delay": 0.1,
		"buoyancy": 3.0,
		"fade_pow": 1.8,
		"additive": true,
		"emission": 3.0,
	})
	_spawn_sprite(position, fb_tex, {
		"color": Color.html("#ffc45a"),
		"size": 2.2 * s,
		"grow": 10.0 * s,
		"life": 0.48,
		"opacity": 0.68,
		"delay": 0.22,
		"buoyancy": 3.8,
		"fade_pow": 1.9,
		"additive": true,
		"emission": 3.0,
	})

	# 5. Glowing embers falling under gravity.
	for i in 24:
		var a := _rng.randf_range(0.0, TAU)
		var z := _rng.randf_range(-1.0, 1.0)
		var r := sqrt(maxf(0.0, 1.0 - z * z))
		var spd := _rng.randf_range(15.0, 40.0) * s
		_spawn_sprite(position, gl_tex, {
			"color": Color.html("#ffd98a") if _rng.randf() > 0.5 else Color.html("#ffefc4"),
			"size": _rng.randf_range(0.28, 0.72) * s,
			"grow": 0.4 * s,
			"life": _rng.randf_range(0.75, 1.9),
			"opacity": 1.0,
			"vel": Vector3(cos(a) * r * spd, z * spd * 0.8 + 5.0, sin(a) * r * spd),
			"drag": 0.7,
			"buoyancy": -13.0,
			"fade_pow": 1.3,
			"additive": true,
			"emission": 4.8,
		})

	# 6. Wide shockwave ring.
	_spawn_sprite(position, rg_tex, {
		"color": Color.html("#ffe6bb"),
		"size": 3.2 * s,
		"grow": 15.0 * s,
		"life": 0.45,
		"opacity": 0.36,
		"fade_pow": 1.9,
		"additive": true,
		"emission": 2.5,
	})

	# 7. Rolling smoke plume.
	for i in 14:
		var v := Vector3(_rng.randf_range(-4.5, 4.5), _rng.randf_range(-0.6, 6.2), _rng.randf_range(-4.5, 4.5)) * s
		_spawn_sprite(position, sm_tex, {
			"color": Color.html("#5d554c") if i % 2 == 0 else Color.html("#7d7468"),
			"size": _rng.randf_range(2.8, 6.0) * s,
			"grow": _rng.randf_range(9.0, 22.0) * s,
			"life": _rng.randf_range(1.6, 3.6),
			"opacity": 0.48,
			"delay": _rng.randf_range(0.08, 0.28) if i < 4 else 0.0,
			"vel": v,
			"drag": 1.05,
			"buoyancy": 1.7,
			"fade_pow": 1.15,
			"additive": false,
			"emission": 0.0,
		})

	# 8. Tumbling metal debris.
	for i in 10:
		var d := MeshInstance3D.new()
		d.mesh = _debris_mesh
		d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(d)
		d.global_position = position
		var base_s := s * _rng.randf_range(0.55, 1.3)
		d.scale = Vector3.ONE * base_s
		_debris.append({
			"mesh": d,
			"vel": Vector3(_rng.randf_range(-12.0, 12.0), _rng.randf_range(3.0, 18.0), _rng.randf_range(-12.0, 12.0)),
			"spin": Vector3(_rng.randf_range(3.0, 9.0), _rng.randf_range(3.0, 9.0), _rng.randf_range(3.0, 9.0)),
			"age": 0.0,
			"life": _rng.randf_range(1.8, 2.8),
			"scale0": base_s,
		})

	_blast_age = 0.0
	_blast_life = 0.44
	_blast_power = 24.0 * s
	_blast_light.omni_range = 120.0 * s
	_blast_light.global_position = position
	_blast_light.light_energy = _blast_power

	Sfx.play_explosion(position, clampf(scale * 1.15, 0.5, 1.6))


func _spawn_sprite(pos: Vector3, tex: Texture2D, opts: Dictionary) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.no_depth_test = false
	mat.disable_receive_shadows = true
	if opts.get("additive", false):
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = tex
	var col: Color = opts.get("color", Color.WHITE)
	var op: float = float(opts.get("opacity", 1.0))
	var delay: float = float(opts.get("delay", 0.0))
	col.a = 0.0 if delay > 0.0 else op
	mat.albedo_color = col
	var em: float = float(opts.get("emission", 0.0))
	if em > 0.0:
		mat.emission_enabled = true
		mat.emission = Color(col.r, col.g, col.b)
		mat.emission_energy_multiplier = em

	var mi := MeshInstance3D.new()
	mi.mesh = _quad_mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = delay <= 0.0
	add_child(mi)
	mi.global_position = pos
	var s0: float = float(opts.get("size", 1.0))
	mi.scale = Vector3.ONE * s0

	_sprites.append({
		"mesh": mi,
		"mat": mat,
		"base_color": Color(col.r, col.g, col.b, 1.0),
		"age": 0.0,
		"delay": delay,
		"life": float(opts.get("life", 0.5)),
		"size0": s0,
		"grow": float(opts.get("grow", 0.0)),
		"opacity0": op,
		"drag": float(opts.get("drag", 0.0)),
		"buoyancy": float(opts.get("buoyancy", 0.0)),
		"fade_pow": float(opts.get("fade_pow", 1.0)),
		"vel": opts.get("vel", Vector3.ZERO),
	})


func _update_sprites(delta: float) -> void:
	for i in range(_sprites.size() - 1, -1, -1):
		var s := _sprites[i]
		var age: float = float(s["age"]) + delta
		s["age"] = age
		var delay: float = float(s["delay"])
		var mi: MeshInstance3D = s["mesh"]
		if age < delay:
			mi.visible = false
			continue
		var life: float = float(s["life"])
		var t := (age - delay) / life
		if t >= 1.0:
			mi.queue_free()
			_sprites.remove_at(i)
			continue
		mi.visible = true
		var vel: Vector3 = s["vel"]
		vel.y += float(s["buoyancy"]) * delta
		vel *= maxf(0.0, 1.0 - float(s["drag"]) * delta)
		s["vel"] = vel
		mi.global_position += vel * delta
		var sc := maxf(0.001, float(s["size0"]) + float(s["grow"]) * t)
		mi.scale = Vector3.ONE * sc
		var mat: StandardMaterial3D = s["mat"]
		var bc: Color = s["base_color"]
		var alpha := float(s["opacity0"]) * pow(1.0 - t, float(s["fade_pow"]))
		mat.albedo_color = Color(bc.r, bc.g, bc.b, alpha)


func _update_debris(delta: float) -> void:
	for i in range(_debris.size() - 1, -1, -1):
		var d := _debris[i]
		var age: float = float(d["age"]) + delta
		d["age"] = age
		var mi: MeshInstance3D = d["mesh"]
		var life: float = float(d["life"])
		if age >= life:
			mi.queue_free()
			_debris.remove_at(i)
			continue
		var vel: Vector3 = d["vel"]
		vel.y -= 20.0 * delta
		var pos := mi.global_position + vel * delta
		var ground_y := (world.height_at(pos.x, pos.z) + 0.12) if world != null else 0.12
		if pos.y < ground_y:
			pos.y = ground_y
			vel.y = absf(vel.y) * 0.32
			vel.x *= 0.6
			vel.z *= 0.6
		d["vel"] = vel
		mi.global_position = pos
		var spin: Vector3 = d["spin"]
		mi.rotation += spin * delta
		mi.scale = Vector3.ONE * maxf(0.001, float(d["scale0"]) * (1.0 - age / life))


func spawn_wreck(position: Vector3, basis: Basis, velocity: Vector3) -> void:
	for i in 2:
		var half := Node3D.new()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.2, 0.19, 0.18)
		mat.metallic = 0.6
		mat.roughness = 0.6
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.32, 0.06)
		mat.emission_energy_multiplier = 2.2

		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.45, 0.4, 1.5)
		mesh.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = Vector3(0.0, 0.0, 0.7 * (1 if i == 0 else -1))
		half.add_child(mi)

		var smoke := CPUParticles3D.new()
		smoke.amount = 14
		smoke.lifetime = 2.2
		smoke.direction = Vector3.UP
		smoke.spread = 30.0
		smoke.initial_velocity_min = 0.5
		smoke.initial_velocity_max = 1.6
		smoke.gravity = Vector3(0.2, 0.8, 0.1)
		smoke.scale_amount_min = 0.6
		smoke.scale_amount_max = 1.6
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.9, 0.5, 0.2, 0.7))
		ramp.set_color(1, Color(0.1, 0.09, 0.09, 0.0))
		smoke.color_ramp = ramp
		var quad := QuadMesh.new()
		quad.size = Vector2(0.9, 0.9)
		var smoke_mat := StandardMaterial3D.new()
		smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		smoke_mat.albedo_color = Color(0.25, 0.22, 0.2, 0.6)
		smoke_mat.vertex_color_use_as_albedo = true
		smoke_mat.albedo_texture = soft_texture()
		quad.material = smoke_mat
		smoke.mesh = quad
		half.add_child(smoke)

		add_child(half)
		half.global_position = position + Vector3(0.0, 0.0, 0.8 * (1 if i == 0 else -1))
		half.global_transform.basis = basis

		var lateral := basis.x * (6.0 * (1 if i == 0 else -1))
		_wrecks.append({
			"node": half,
			"vel": velocity + lateral + Vector3(0.0, 3.0 + i * 2.0, 0.0),
			"spin": Vector3(2.4 + i * 0.8, 1.7, 2.1 * (-1 if i == 0 else 1)),
			"age": 0.0,
			"settled": false,
			"smoke": smoke,
		})


func _update_wrecks(delta: float) -> void:
	for i in range(_wrecks.size() - 1, -1, -1):
		var w := _wrecks[i]
		w["age"] = float(w["age"]) + delta
		var node: Node3D = w["node"]
		if not bool(w["settled"]):
			var vel: Vector3 = w["vel"]
			vel.y -= 18.0 * delta
			node.global_position += vel * delta
			var spin: Vector3 = w["spin"]
			node.rotate_x(spin.x * delta)
			node.rotate_y(spin.y * delta)
			node.rotate_z(spin.z * delta)

			var floor_y := world.height_at(node.global_position.x, node.global_position.z) + 0.35 if world != null else 0.35
			if node.global_position.y <= floor_y:
				node.global_position.y = floor_y
				w["settled"] = true
				w["vel"] = Vector3.ZERO
				spawn_explosion(node.global_position, 0.65)
				spawn_dust(node.global_position, 2.2)
			else:
				w["vel"] = vel
		elif float(w["age"]) > 12.0:
			node.queue_free()
			_wrecks.remove_at(i)
