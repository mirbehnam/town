extends Node
## Procedural audio kit ported from the React WebAudio soundscape (sound.js).

const RATE: int = 44100
const VOICES_UI: int = 6

var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _muted: bool = false
var _ambience_player: AudioStreamPlayer
var _distant_timer: float = 11.0
var _ambience_running: bool = false
var _wind_target: float = 0.35
var _wind_current: float = 0.35
var _wind_time: float = 0.0
var _heli_stream: AudioStream
var _flight_beep: AudioStreamWAV
var _heli_warning_beep: AudioStreamWAV

var _gunshot_pool: Array[AudioStream] = []
var _enemy_shot: AudioStream
var _explosion_pool: Array[AudioStream] = []
var _metal_crash: AudioStream
var _ground_ric_pool: Array[AudioStream] = []
var _ground_dirt_spray: AudioStream
var _metal_ric_pool: Array[AudioStream] = []
var _player_hurt: AudioStream
var _player_death: AudioStream
var _plane_flyby: AudioStream
var _gun_bolt: AudioStream
var _hit: AudioStreamWAV
var _impact_near: AudioStream
var _clank: AudioStreamWAV
var _repair_complete: AudioStreamWAV
var _axe_hit: AudioStreamWAV
var _tree_chop_sfx: AudioStream
var _tree_break: AudioStream
var _footstep_walk: AudioStreamWAV
var _footstep_run: AudioStreamWAV
var _click: AudioStreamWAV
var _shell: AudioStreamWAV
var _ambience_loop: AudioStream
var _distant_boom: AudioStreamWAV
var _tank_engine_stream: AudioStream
var _tank_tracks_stream: AudioStream
var _tank_cannon_stream: AudioStream
var _tank_gear_stream: AudioStream
var _tank_explosion_stream: AudioStream

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 20261129
	for i in VOICES_UI:
		var p := AudioStreamPlayer.new()
		p.bus = &"Master"
		add_child(p)
		_players.append(p)

	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.bus = &"Master"
	_ambience_player.volume_db = -21.0
	add_child(_ambience_player)

	var proc_gunshot := _make_gunshot()
	for res_path in ["res://audio/aa_gunshot_1.wav", "res://audio/aa_gunshot_2.wav"]:
		var s := _load_audio(res_path)
		if s != null:
			_gunshot_pool.append(s)
	if _gunshot_pool.is_empty():
		_gunshot_pool.append(proc_gunshot)

	_enemy_shot = _load_audio("res://audio/enemy_shot.wav")
	if _enemy_shot == null:
		_enemy_shot = _make_enemy_shot()

	for res_path in ["res://audio/plane_explosion_1.mp3", "res://audio/plane_explosion_2.mp3"]:
		var s := _load_audio(res_path)
		if s != null:
			_explosion_pool.append(s)
	if _explosion_pool.is_empty():
		_explosion_pool.append(_make_explosion())

	_metal_crash = _load_audio("res://audio/metal_crash.mp3")

	for res_path in ["res://audio/ground_ric_1.wav", "res://audio/ground_ric_2.wav"]:
		var s := _load_audio(res_path)
		if s != null:
			_ground_ric_pool.append(s)
	_ground_dirt_spray = _load_audio("res://audio/ground_dirt_spray.mp3")

	for res_path in ["res://audio/metal_ric_1.wav", "res://audio/metal_ric_2.wav"]:
		var s := _load_audio(res_path)
		if s != null:
			_metal_ric_pool.append(s)

	_player_hurt = _load_audio("res://audio/bullet_hit_player.mp3")
	_player_death = _load_audio("res://audio/player_fall_dirt.mp3")
	_plane_flyby = _load_audio("res://audio/plane_flyby.mp3")
	_gun_bolt = _load_audio("res://audio/gun_bolt_cock.wav")

	_hit = _make_ping(1180.0, 1780.0, 0.10, 0.14)
	_impact_near = _make_impact_near()
	_clank = _make_clank()
	_repair_complete = _make_repair_complete()
	_axe_hit = _make_axe_hit()
	_tree_chop_sfx = _load_audio("res://audio/tree_chop.mp3")
	_tree_break = _load_audio("res://audio/tree_fall.mp3")
	if _tree_break == null:
		_tree_break = _make_tree_break()
	_footstep_walk = _make_footstep(false)
	_footstep_run = _make_footstep(true)
	_click = _make_ping(520.0, 700.0, 0.055, 0.22)
	_shell = _make_ping(1500.0, 900.0, 0.045, 0.12)
	_ambience_loop = _load_audio("res://audio/wind_ambience.mp3", true)
	if _ambience_loop == null:
		_ambience_loop = _make_ambience_loop()
	_distant_boom = _make_distant_boom()
	_flight_beep = _make_ping(880.0, 1240.0, 0.09, 0.12)
	_heli_warning_beep = _make_ping(1280.0, 820.0, 0.24, 0.16)
	# Steady continuous rotor/turbine loop (project-generated, seamless 4 s).
	# The old fly-by recording swelled in volume during each loop, so the
	# in-game rotor now uses a constant-RMS loop and only its pitch/volume
	# follow airspeed smoothly in PlayerHelicopter._update_rotor_sound().
	_heli_stream = _load_audio("res://audio/helicopter_rotor_steady.wav")
	if _heli_stream == null:
		_heli_stream = _load_audio("res://audio/helicopter_rotor.ogg")
	if _heli_stream is AudioStreamWAV:
		var heli_wav := _heli_stream as AudioStreamWAV
		heli_wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		heli_wav.loop_begin = 0
		heli_wav.loop_end = maxi(1, int(heli_wav.get_length() * float(heli_wav.mix_rate)))
	if _heli_stream == null:
		_heli_stream = _make_rotor_loop()
	# Tank kit from the local CC0 sound library (F:\tadvingarsho-Sound-Effect-demo):
	# Mixkit tank engine / metal gear shift / battle explosion + OpenGameArt cannon.
	_tank_engine_stream = _load_audio("res://audio/tank_engine.mp3", true)
	if _tank_engine_stream == null:
		_tank_engine_stream = _make_rotor_loop()
	_tank_tracks_stream = _load_audio("res://audio/tank_tracks.wav")
	if _tank_tracks_stream is AudioStreamWAV:
		var track_wav := _tank_tracks_stream as AudioStreamWAV
		track_wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		track_wav.loop_begin = 0
		track_wav.loop_end = maxi(1, int(track_wav.get_length() * float(track_wav.mix_rate)))
	_tank_cannon_stream = _load_audio("res://audio/tank_cannon.ogg")
	_tank_gear_stream = _load_audio("res://audio/tank_gear_shift.mp3")
	_tank_explosion_stream = _load_audio("res://audio/tank_explosion.mp3")


func _load_audio(res_path: String, loop_mp3: bool = false) -> AudioStream:
	if ResourceLoader.exists(res_path):
		var loaded := ResourceLoader.load(res_path) as AudioStream
		if loaded is AudioStreamMP3:
			(loaded as AudioStreamMP3).loop = loop_mp3
		if loaded != null:
			return loaded
	var abs_path := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_path):
		return null
	if res_path.ends_with(".mp3"):
		var mp3 := AudioStreamMP3.load_from_file(abs_path)
		if mp3 != null:
			mp3.loop = loop_mp3
		return mp3
	if res_path.ends_with(".wav"):
		return AudioStreamWAV.load_from_file(abs_path)
	return null


func _process(delta: float) -> void:
	_wind_time += delta
	_wind_current = lerpf(_wind_current, _wind_target, 1.0 - exp(-0.8 * delta))
	if _ambience_running and _ambience_player != null:
		var gust := 0.82 + 0.28 * sin(_wind_time * 0.43) + 0.12 * sin(_wind_time * 1.31 + 1.7)
		_ambience_player.volume_db = lerpf(-36.0, -11.0, clampf(_wind_current * gust, 0.0, 1.0))
		_ambience_player.pitch_scale = 0.9 + 0.2 * _wind_current
	if not _ambience_running:
		return
	_distant_timer -= delta
	if _distant_timer <= 0.0:
		_distant_timer = _rng.randf_range(9.0, 23.0)
		_play_ui(_distant_boom, -19.0)


func start_ambience() -> void:
	if _ambience_running or _ambience_loop == null:
		return
	_ambience_running = true
	_ambience_player.stream = _ambience_loop
	_ambience_player.play()


## Wind loudness follows altitude, speed and shelter (0 = calm in a hollow,
## 1 = exposed ridge / fast flight). Main feeds this every frame.
func set_wind_exposure(exposure: float) -> void:
	_wind_target = clampf(exposure, 0.0, 1.0)


func wind_exposure_for(above_ground: float, speed_len: float, shelter: float = 1.0) -> float:
	var altitude_part := clampf(above_ground / 140.0, 0.0, 1.0) * 0.42
	var speed_part := clampf(speed_len / 65.0, 0.0, 1.0) * 0.48
	return clampf((0.30 + altitude_part + speed_part) * clampf(shelter, 0.15, 1.0), 0.0, 1.0)


## Mirror of the 3D attenuation curve in relative decibels (0 dB at/inside
## unit_size). Used for distant-sound pitch muffling decisions and tests.
func distance_attenuation_db(distance: float, unit_size: float, square: bool) -> float:
	if distance <= unit_size:
		return 0.0
	var ratio := unit_size / maxf(distance, 0.001)
	if square:
		ratio *= ratio
	return linear_to_db(maxf(ratio, 0.0001))


## Persistent looping rotor/engine player parented to the helicopter.
## The owner drives volume_db/pitch_scale from rotor_speed.
func make_heli_player(parent: Node) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = "RotorSound"
	p.stream = _heli_stream
	p.bus = &"Master"
	p.volume_db = -60.0
	p.max_distance = 420.0
	p.unit_size = 14.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	parent.add_child(p)
	return p


## Persistent looping diesel/engine player parented to the tank. The tank
## drives volume_db/pitch_scale from its engine level and speed.
func make_tank_engine_player(parent: Node) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = "EngineSound"
	p.stream = _tank_engine_stream
	p.bus = &"Master"
	p.volume_db = -60.0
	p.max_distance = 340.0
	p.unit_size = 16.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	parent.add_child(p)
	return p


## Persistent track-clatter loop; the tank drives volume/pitch from speed.
func make_tank_tracks_player(parent: Node) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = "TrackSound"
	p.stream = _tank_tracks_stream
	p.bus = &"Master"
	p.volume_db = -60.0
	p.max_distance = 190.0
	p.unit_size = 9.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	parent.add_child(p)
	return p


## 125 mm main-gun report; square falloff with a large unit size so the crew
## hears a full boom and distant listeners only the attenuated crack.
func play_tank_cannon(position: Vector3) -> void:
	_play_3d(_tank_cannon_stream, position, 2.0, _rng.randf_range(0.92, 1.02), 34.0, 700.0, true)


## Shell impact/fireball; a heavier layer under the regular explosion kit.
func play_tank_explosion(position: Vector3, strength: float = 1.0) -> void:
	_play_3d(_tank_explosion_stream, position, linear_to_db(clampf(strength, 0.4, 1.5)), _rng.randf_range(0.9, 1.05), 42.0, 680.0, false)
	play_explosion(position, strength * 0.8)


## Short transmission/gear clank when the tank starts rolling or reverses.
func play_tank_gear(position: Vector3) -> void:
	_play_3d(_tank_gear_stream, position, -1.0, _rng.randf_range(0.92, 1.06), 11.0, 140.0, true)


## Crushing a tree under the tracks: wood snap + heavy ground crunch.
func play_tank_tree_crush(position: Vector3) -> void:
	_play_3d(_tree_break, position, 1.0, 0.78, 22.0, 340.0, false)
	_play_3d(_tree_chop_sfx, position, -1.0, 0.72, 14.0, 260.0, true)
	play_ground_impact(position, true)


func stop_ambience() -> void:
	_ambience_running = false
	if _ambience_player != null:
		_ambience_player.stop()


func set_muted(value: bool) -> void:
	_muted = value
	AudioServer.set_bus_mute(0, value)


func is_muted() -> bool:
	return _muted


func play_gunshot(position: Vector3) -> void:
	if _gunshot_pool.is_empty():
		return
	var s := _gunshot_pool[_rng.randi() % _gunshot_pool.size()]
	_play_3d(s, position, -2.5, _rng.randf_range(0.84, 0.94), 20.0, 520.0, true)


func play_enemy_shot(position: Vector3) -> void:
	# Cracks from ~150 m away must read as distant: small unit size + square falloff.
	_play_3d(_enemy_shot, position, -3.5, _rng.randf_range(0.76, 0.88), 18.0, 280.0, true)


func play_explosion(position: Vector3, strength: float = 1.0) -> void:
	if not _explosion_pool.is_empty():
		var s := _explosion_pool[_rng.randi() % _explosion_pool.size()]
		_play_3d(s, position, linear_to_db(clampf(strength, 0.35, 1.45)), _rng.randf_range(0.92, 1.05), 55.0, 800.0, false)
	if _metal_crash != null and strength >= 0.85:
		_play_3d(_metal_crash, position, -4.0, _rng.randf_range(0.92, 1.06), 26.0, 420.0, true)


func play_ground_impact(position: Vector3, heavy: bool = false) -> void:
	if not _ground_ric_pool.is_empty():
		var ric := _ground_ric_pool[_rng.randi() % _ground_ric_pool.size()]
		_play_3d(ric, position, -2.5 if heavy else -5.0, _rng.randf_range(0.88, 1.12), 16.0 if heavy else 12.0, 300.0 if heavy else 240.0, true)
	if _ground_dirt_spray != null:
		_play_3d(_ground_dirt_spray, position, -4.0 if heavy else -8.0, _rng.randf_range(0.92, 1.12), 14.0, 260.0, true)


func play_metal_ricochet(position: Vector3) -> void:
	if not _metal_ric_pool.is_empty():
		var ric := _metal_ric_pool[_rng.randi() % _metal_ric_pool.size()]
		_play_3d(ric, position, -2.0, _rng.randf_range(0.9, 1.1), 10.0, 220.0, true)
	else:
		_play_3d(_hit, position, -2.0, 1.0, 10.0, 220.0, true)


func play_player_hurt(position: Vector3) -> void:
	if _player_hurt != null:
		_play_ui(_player_hurt, -2.0, _rng.randf_range(0.92, 1.06))
		_play_3d(_player_hurt, position, 0.0, _rng.randf_range(0.92, 1.06), 8.0, 120.0, true)
	else:
		_play_3d(_impact_near, position, -1.0, 1.0, 10.0, 160.0, true)


func play_player_death(position: Vector3) -> void:
	if _player_death != null:
		_play_ui(_player_death, -1.5, 1.0)
	elif _player_hurt != null:
		_play_3d(_player_hurt, position, 0.0, 0.85)


func play_plane_flyby(position: Vector3) -> void:
	if _plane_flyby != null:
		_play_3d(_plane_flyby, position, -4.0, _rng.randf_range(0.94, 1.06), 30.0, 420.0, false)


func play_gun_mount(position: Vector3) -> void:
	if _gun_bolt != null:
		_play_3d(_gun_bolt, position, -2.0, 1.0, 10.0, 200.0, true)
	else:
		play_click()


func play_hit(position: Vector3) -> void:
	if not _metal_ric_pool.is_empty():
		play_metal_ricochet(position)
	else:
		_play_3d(_hit, position, -2.0, 1.0, 10.0, 220.0, true)


func play_impact_near(position: Vector3) -> void:
	_play_3d(_impact_near, position, -4.0, _rng.randf_range(0.9, 1.1), 12.0, 220.0, true)


func play_clank(position: Vector3) -> void:
	_play_3d(_clank, position, -2.0, _rng.randf_range(0.9, 1.1), 8.0, 160.0, true)


func play_repair_complete() -> void:
	_play_ui(_repair_complete, -4.0)


func play_heli_toggle(enabled: bool) -> void:
	_play_ui(_flight_beep, -8.0, 1.18 if enabled else 0.86)


func play_heli_warning() -> void:
	_play_ui(_heli_warning_beep, -4.0, 1.0)


func play_axe_hit(position: Vector3 = Vector3.ZERO) -> void:
	if position != Vector3.ZERO:
		_play_3d(_axe_hit, position, -1.0, _rng.randf_range(0.88, 1.12), 10.0, 180.0, true)
	else:
		_play_ui(_axe_hit, -2.0)


func play_tree_break(position: Vector3) -> void:
	_play_3d(_tree_break, position, 0.0, _rng.randf_range(0.9, 1.08), 20.0, 380.0, false)
	if _tree_chop_sfx != null:
		_play_3d(_tree_chop_sfx, position, -2.5, _rng.randf_range(0.94, 1.06), 14.0, 260.0, true)


func play_footstep(running: bool = false) -> void:
	var stream := _footstep_run if running else _footstep_walk
	_play_ui(stream, -8.0 if running else -12.0, _rng.randf_range(0.92, 1.12))


func play_click() -> void:
	_play_ui(_click, -4.0)


func play_shell(position: Vector3) -> void:
	_play_3d(_shell, position, -9.0, _rng.randf_range(0.85, 1.15), 6.0, 120.0, true)


func _play_ui(stream: AudioStream, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if stream == null:
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func _play_3d(stream: AudioStream, position: Vector3, volume_db: float, pitch: float, unit_size: float = 34.0, max_distance: float = 440.0, square: bool = false) -> void:
	if stream == null:
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db
	# Distant sources get duller (lower pitch), a cheap air-absorption cue on
	# top of the distance attenuation below.
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var dist := cam.global_position.distance_to(position)
		p.pitch_scale = pitch * clampf(1.0 - dist * 0.00045, 0.78, 1.0)
	else:
		p.pitch_scale = pitch
	p.max_distance = max_distance
	p.unit_size = unit_size
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE if square else AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	scene.add_child(p)
	p.global_position = position
	p.finished.connect(p.queue_free)
	p.play()


func _noise_decay(seconds: float, decay: float) -> PackedFloat32Array:
	var count := maxi(1, int(seconds * RATE))
	var out := PackedFloat32Array()
	out.resize(count)
	for i in count:
		var t := float(i) / float(count)
		out[i] = _rng.randf_range(-1.0, 1.0) * pow(1.0 - t, decay)
	return out


func _apply_lowpass(buf: PackedFloat32Array, start_hz: float, end_hz: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(buf.size())
	var y := 0.0
	var n := float(maxi(1, buf.size()))
	for i in buf.size():
		var t := float(i) / n
		var fc := start_hz * pow(maxf(0.01, end_hz / maxf(1.0, start_hz)), t)
		var alpha := clampf((TAU * fc / RATE) / (1.0 + TAU * fc / RATE), 0.001, 0.99)
		y += alpha * (buf[i] - y)
		out[i] = y
	return out


func _apply_bandpass(buf: PackedFloat32Array, start_hz: float, end_hz: float, q: float = 1.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(buf.size())
	var z1 := 0.0
	var z2 := 0.0
	var n := float(maxi(1, buf.size()))
	for i in buf.size():
		var t := float(i) / n
		var fc := start_hz * pow(maxf(0.01, end_hz / maxf(1.0, start_hz)), t)
		var w0 := clampf(TAU * fc / RATE, 0.01, PI * 0.9)
		var alpha := sin(w0) / (2.0 * maxf(0.2, q))
		var cos_w0 := cos(w0)
		var a0 := 1.0 + alpha
		var b0 := alpha / a0
		var b2 := -alpha / a0
		var a1 := (-2.0 * cos_w0) / a0
		var a2 := (1.0 - alpha) / a0
		var x := buf[i]
		var y := b0 * x + z1
		z1 = z2 - a1 * y
		z2 = b2 * x - a2 * y
		out[i] = y
	return out


func _add_echo(buf: PackedFloat32Array, delay_s: float = 0.17, wet: float = 0.16, feedback: float = 0.22) -> PackedFloat32Array:
	var delay_samples := int(delay_s * RATE)
	var out := PackedFloat32Array()
	out.resize(buf.size() + delay_samples * 2)
	for i in buf.size():
		out[i] = buf[i]
	var lp := 0.0
	for i in range(delay_samples, out.size()):
		var delayed := out[i - delay_samples] * feedback
		lp = lerpf(lp, delayed, 0.25)
		out[i] = clampf(out[i] + lp * wet * 3.0, -1.0, 1.0)
	return out


func _make_gunshot() -> AudioStreamWAV:
	# React playGunshot(): low pressure thump (150->36Hz) + bandpass crack (2100->700Hz) + metallic clank + echo.
	var total := int(0.32 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(total)
	var crack_raw := _apply_bandpass(_noise_decay(0.10, 2.1), 2100.0, 700.0, 0.9)
	var bloom_raw := _apply_lowpass(_noise_decay(0.24, 1.5), 900.0, 900.0)
	var phase := 0.0
	for i in total:
		var sec := float(i) / RATE
		var s := 0.0
		if sec < 0.16:
			var ft := sec / 0.12
			var f := 150.0 * pow(36.0 / 150.0, minf(1.0, ft))
			phase += TAU * f / RATE
			s += sin(phase) * 0.52 * exp(-sec * 34.0)
		if i < crack_raw.size():
			s += crack_raw[i] * 0.65 * exp(-sec * 24.0)
		if sec < 0.07:
			var sq := (1.0 if sin(TAU * 190.0 * sec) > 0.0 else -1.0) * 0.08 * exp(-sec * 48.0)
			sq += (1.0 if sin(TAU * 317.0 * sec) > 0.0 else -1.0) * 0.05 * exp(-sec * 65.0)
			sq += (1.0 if sin(TAU * 486.0 * sec) > 0.0 else -1.0) * 0.03 * exp(-sec * 80.0)
			s += sq
		if i < bloom_raw.size():
			s += bloom_raw[i] * 0.12
		samples[i] = clampf(s * 0.85, -1.0, 1.0)
	return _to_wav(_add_echo(samples, 0.17, 0.18, 0.22))


func _make_enemy_shot() -> AudioStreamWAV:
	# React playEnemyFire(): bandpass 1800Hz crack + 120->55Hz thump.
	var total := int(0.10 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(total)
	var bp := _apply_bandpass(_noise_decay(0.09, 2.4), 1900.0, 1600.0, 1.1)
	var phase := 0.0
	for i in total:
		var sec := float(i) / RATE
		var f := 120.0 * pow(55.0 / 120.0, minf(1.0, sec / 0.07))
		phase += TAU * f / RATE
		var thump := sin(phase) * 0.4 * exp(-sec * 38.0)
		var crack := (bp[i] * 0.75 * exp(-sec * 32.0)) if i < bp.size() else 0.0
		samples[i] = clampf(thump + crack, -1.0, 1.0)
	return _to_wav(samples)


func _make_explosion() -> AudioStreamWAV:
	# React playExplosion(): sharp crack + fireball body (1400->65Hz) + sub-bass (82->23Hz) + tail + debris crackles + late rumble.
	var total := int(1.9 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(total)
	var crack := _apply_bandpass(_noise_decay(0.12, 2.8), 2600.0, 2200.0, 0.9)
	var boom := _apply_lowpass(_noise_decay(1.2, 1.4), 1400.0, 65.0)
	var tail := _apply_lowpass(_noise_decay(1.85, 1.2), 700.0, 90.0)
	var rumble := _apply_lowpass(_noise_decay(1.2, 1.3), 160.0, 140.0)
	var sub_phase := 0.0
	for i in total:
		var sec := float(i) / RATE
		var s := 0.0
		if i < crack.size():
			s += crack[i] * 0.55 * exp(-sec * 28.0)
		if i < boom.size():
			s += boom[i] * 0.75 * exp(-sec * 3.0)
		if sec < 1.0:
			var f := 82.0 * pow(23.0 / 82.0, minf(1.0, sec / 0.9))
			sub_phase += TAU * f / RATE
			s += sin(sub_phase) * 0.48 * exp(-sec * 3.8)
		if i < tail.size():
			var env := minf(1.0, sec / 0.05) * exp(-sec * 2.1)
			s += tail[i] * 0.32 * env
		if sec > 0.16:
			var ri := i - int(0.16 * RATE)
			if ri >= 0 and ri < rumble.size():
				var renv := minf(1.0, (sec - 0.16) / 0.08) * exp(-(sec - 0.16) * 2.4)
				s += rumble[ri] * 0.34 * renv
		samples[i] = clampf(s, -1.0, 1.0)
	# Debris crackles.
	for c in 4:
		var at_s := 0.22 + c * 0.17 + _rng.randf_range(0.0, 0.05)
		var bit := _apply_bandpass(_noise_decay(0.08, 2.0), 3400.0 + c * 400.0, 2800.0, 2.2)
		var offset := int(at_s * RATE)
		for j in bit.size():
			if offset + j < samples.size():
				samples[offset + j] = clampf(samples[offset + j] + bit[j] * 0.16, -1.0, 1.0)
	return _to_wav(_add_echo(samples, 0.18, 0.16, 0.22))


func _make_impact_near() -> AudioStreamWAV:
	var total := int(0.24 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(total)
	var lp := _apply_lowpass(_noise_decay(0.22, 2.0), 1100.0, 220.0)
	var phase := 0.0
	for i in total:
		var sec := float(i) / RATE
		var f := 90.0 * pow(38.0 / 90.0, minf(1.0, sec / 0.16))
		phase += TAU * f / RATE
		var n := lp[i] if i < lp.size() else 0.0
		samples[i] = clampf(n * 0.55 + sin(phase) * 0.45 * exp(-sec * 16.0), -1.0, 1.0)
	return _to_wav(samples)


func _make_axe_hit() -> AudioStreamWAV:
	var total := int(0.13 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(total)
	var bp := _apply_bandpass(_noise_decay(0.10, 2.4), 880.0, 720.0, 1.2)
	var phase := 0.0
	for i in total:
		var sec := float(i) / RATE
		var f := 170.0 * pow(80.0 / 170.0, minf(1.0, sec / 0.09))
		phase += TAU * f / RATE
		var tri := 2.0 * absf(2.0 * (phase / TAU - floorf(phase / TAU + 0.5))) - 1.0
		var knock := bp[i] * 0.55 * exp(-sec * 24.0) if i < bp.size() else 0.0
		samples[i] = clampf(knock + tri * 0.35 * exp(-sec * 22.0), -1.0, 1.0)
	return _to_wav(samples)


func _make_tree_break() -> AudioStreamWAV:
	var total := int(0.75 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(total)
	var crack := _apply_bandpass(_noise_decay(0.16, 2.6), 820.0, 620.0, 1.4)
	var grit := _apply_lowpass(_noise_decay(0.70, 1.5), 420.0, 340.0)
	var phase := 0.0
	for i in total:
		var sec := float(i) / RATE
		var s := 0.0
		if i < crack.size():
			s += crack[i] * 0.6 * exp(-sec * 18.0)
		if sec < 0.6:
			var f := 105.0 * pow(34.0 / 105.0, minf(1.0, sec / 0.5))
			phase += TAU * f / RATE
			s += sin(phase) * 0.55 * exp(-sec * 6.5)
		if sec > 0.05:
			var gi := i - int(0.05 * RATE)
			if gi >= 0 and gi < grit.size():
				s += grit[gi] * 0.32 * exp(-(sec - 0.05) * 4.0)
		samples[i] = clampf(s, -1.0, 1.0)
	return _to_wav(_add_echo(samples, 0.16, 0.14, 0.18))


func _make_footstep(running: bool) -> AudioStreamWAV:
	var total := int(0.10 * RATE)
	var lp := _apply_lowpass(_noise_decay(0.09, 2.3), 1200.0 if running else 850.0, 600.0)
	var samples := PackedFloat32Array()
	samples.resize(total)
	for i in total:
		var sec := float(i) / RATE
		samples[i] = clampf((lp[i] if i < lp.size() else 0.0) * (0.55 if running else 0.42) * exp(-sec * 24.0), -1.0, 1.0)
	return _to_wav(samples)


func _make_ping(from_hz: float, to_hz: float, duration: float, volume: float) -> AudioStreamWAV:
	var count := int(duration * RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase := 0.0
	for i in count:
		var t := float(i) / float(count)
		phase += TAU * (from_hz * pow(to_hz / from_hz, t)) / float(RATE)
		samples[i] = sin(phase) * exp(-t * 9.0) * volume
	return _to_wav(samples)


func _make_clank() -> AudioStreamWAV:
	var count := int(0.10 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rattle := _apply_bandpass(_noise_decay(0.07, 2.0), 2700.0, 2200.0, 1.2)
	var phase := 0.0
	for i in count:
		var sec := float(i) / RATE
		var f := 640.0 * pow(240.0 / 640.0, minf(1.0, sec / 0.06))
		phase += TAU * f / RATE
		var sq := (1.0 if sin(phase) > 0.0 else -1.0) * 0.22 * exp(-sec * 42.0)
		var r := (rattle[i] * 0.35 * exp(-sec * 34.0)) if i < rattle.size() else 0.0
		samples[i] = clampf(sq + r, -1.0, 1.0)
	return _to_wav(samples)


func _make_repair_complete() -> AudioStreamWAV:
	var total := int(0.68 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(total)
	var notes := [523.25, 659.25, 783.99]
	for idx in notes.size():
		var freq: float = notes[idx]
		var start_s := idx * 0.09
		var start_i := int(start_s * RATE)
		for j in int(0.45 * RATE):
			var pos := start_i + j
			if pos >= total:
				break
			var sec := float(j) / RATE
			var env := minf(1.0, sec / 0.02) * exp(-sec * 8.0)
			samples[pos] = clampf(samples[pos] + sin(TAU * freq * sec) * 0.24 * env, -1.0, 1.0)
	return _to_wav(samples)


func _make_ambience_loop() -> AudioStreamWAV:
	var count := int(4.0 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(count)
	var last := 0.0
	for i in count:
		last = (last + _rng.randf_range(-0.03, 0.03)) * 0.998
		raw[i] = last * 3.0
	for i in 2000:
		var t := float(i) / 2000.0
		raw[i] *= t
		raw[count - 1 - i] *= t
	var bp := _apply_bandpass(raw, 420.0, 420.0, 0.6)
	var lp := _apply_lowpass(bp, 900.0, 900.0)
	var wav := _to_wav(lp)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


func _make_rotor_loop() -> AudioStreamWAV:
	# Fallback if helicopter_rotor.ogg fails to load: amplitude-chopped noise
	# (blade-pass thump around 11 Hz) plus a low engine rumble, looped.
	var count := int(4.0 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(count)
	var last := 0.0
	for i in count:
		var sec := float(i) / RATE
		last = (last + _rng.randf_range(-0.05, 0.05)) * 0.995
		var chop := 0.88 + 0.12 * sin(TAU * 11.0 * sec)
		raw[i] = last * 6.0 * chop
	var bp := _apply_bandpass(raw, 380.0, 380.0, 0.7)
	var lp := _apply_lowpass(bp, 1400.0, 1400.0)
	var wav := _to_wav(lp)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


func _make_distant_boom() -> AudioStreamWAV:
	var lp := _apply_lowpass(_noise_decay(0.9, 1.6), 150.0, 110.0)
	return _to_wav(lp)


func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var val := clampi(int(roundf(samples[i] * 32767.0)), -32768, 32767)
		bytes[i * 2] = val & 0xFF
		bytes[i * 2 + 1] = (val >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav
