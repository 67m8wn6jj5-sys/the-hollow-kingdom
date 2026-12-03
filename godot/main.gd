extends Node2D
# Original bubble shooter. Fixed hex lattice, deterministic collision stepping.
const R: float = 12.0
const DY: float = 20.7846097
const LEFT: float = 152.0
const RIGHT: float = 488.0
const TOP: float = 47.0
const LIMIT: float = 291.0
const LAUNCH := Vector2(320, 327)
const SPEED: float = 520.0
const COLORS = [Color("#f65a78"), Color("#48c9f2"), Color("#f9ca55"), Color("#75df91"), Color("#b58aff"), Color("#ff995b")]
const STONE: int = 6
const BG := Color("#10182d")
var board: Dictionary = {}
var rng := RandomNumberGenerator.new()
var level: int = 1
var score: int = 0
var misses: int = 0
var depth: float = 0.0
var loaded: int = 0
var next_color: int = 1
var aiming: bool = false
var touch_seen: bool = false
var active_touch: int = -1
var bubble_textures: Array[Texture2D] = []
var shots_fired: int = 0
var touch_count: int = 0
var aim := Vector2(0, -1)
var flying: bool = false
var shot_pos := Vector2.ZERO
var shot_vel := Vector2.ZERO
var state: String = "play"
var burst: Array[Dictionary] = []
var falling_bubbles: Array[Dictionary] = []
var drop_notice: String = ""
var notice: String = ""
var notice_time: float = 0.0
var countdown: float = 25.0
var timer_started: bool = false
var warned: bool = false
var row_parity: int = 0
var rows_added: int = 0
var ceiling_flash: float = 0.0
var rings: Array[Dictionary] = []
var score_fx: Array[Dictionary] = []
var sounds: Dictionary = {}
var voices: Array[AudioStreamPlayer] = []
var muted: bool = false
var testing: bool = false
var start_pending: bool = true

func _ready() -> void:
	rng.randomize()
	testing = "--self-test" in OS.get_cmdline_user_args()
	make_sounds()
	make_bubble_textures()
	start_level()
	if "--self-test" in OS.get_cmdline_user_args():
		run_self_test()

# Short original synthesized arcade effects, baked once into PCM samples.
# Original, band-limited arcade Foley. Bake once; never synthesize on touch.
const AUDIO_RATE: int = 44100
var sound_serial: int = 0
var voice_priority: Array[int] = []
var voice_keys: Array[String] = []

func soft_pulse(t: float, duration: float, attack: float, decay: float) -> float:
	if t < 0.0 or t >= duration:
		return 0.0
	return smoothstep(0.0, attack, t) * exp(-t / decay) * smoothstep(0.0, 0.012, duration - t)

func chirp(t: float, start_hz: float, end_hz: float, duration: float) -> float:
	return sin(TAU * (start_hz * t + (end_hz - start_hz) * t * t / (2.0 * duration)))

func make_effect(key: String, duration: float, variation: int = 0) -> AudioStreamWAV:
	var count: int = int(duration * AUDIO_RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 821 + variation * 97 + key.length() * 31
	var low_noise: float = 0.0
	var mid_noise: float = 0.0
	var scale: float = 1.0 + float(variation - 1) * 0.055
	for i in range(count):
		var t: float = float(i) / AUDIO_RATE
		var white: float = random.randf_range(-1.0, 1.0)
		low_noise = lerpf(low_noise, white, 0.23)
		mid_noise = lerpf(mid_noise, white, 0.065)
		var air: float = low_noise - mid_noise
		var v: float = 0.0
		match key:
			"pop":
				# Rounded, wet transient and a tiny air release, not a buzzer.
				v = 0.58 * chirp(t, 970.0 * scale, 290.0 * scale, 0.052) * soft_pulse(t, 0.052, 0.0008, 0.012)
				v += 0.54 * air * soft_pulse(t, 0.043, 0.0008, 0.008)
				v += 0.13 * sin(TAU * 205.0 * scale * t) * soft_pulse(t, 0.075, 0.003, 0.022)
			"bounce":
				# Distinct elastic ricochet: a crisp contact tick, rounded
				# rubbery rebound and brief higher wall resonance.
				v = 0.52 * chirp(t, 340.0 * scale, 680.0 * scale, 0.07) * soft_pulse(t, 0.085, 0.001, 0.020)
				v += 0.52 * air * soft_pulse(t, 0.024, 0.0008, 0.006)
				v += 0.20 * sin(TAU * 1050.0 * scale * t) * soft_pulse(t, 0.055, 0.001, 0.014)
				v += 0.15 * sin(TAU * 165.0 * t) * soft_pulse(t, 0.072, 0.002, 0.019)
			"draw":
				# Bow limbs creaking under tension: rough wood/fiber friction,
				# increasing resonance, then a short settling tail.
				var progress: float = clampf(t / 0.58, 0.0, 1.0)
				var envelope: float = smoothstep(0.0, 0.009, t) * (1.0 - smoothstep(0.52, duration, t))
				var stick_slip: float = 0.42 + 0.58 * pow(0.5 + 0.5 * sin(TAU * (15.0 * t + 19.0 * t * t)), 3.0)
				var resonant: float = chirp(t, 92.0, 180.0, duration) + 0.36 * chirp(t, 187.0, 366.0, duration) + 0.16 * chirp(t, 289.0, 557.0, duration)
				v = envelope * (0.20 + 0.24 * progress) * stick_slip * (resonant + 1.1 * mid_noise + 0.7 * air)
			"shoot":
				# Bowstring release: sharp snap, decaying string harmonics,
				# a brief wooden resonance and the projectile's air rush.
				var fundamental: float = chirp(t, 260.0, 208.0, 0.16)
				var string_twang: float = fundamental + 0.45 * chirp(t, 520.0, 416.0, 0.16) + 0.24 * chirp(t, 1040.0, 832.0, 0.16)
				v = 0.38 * string_twang * soft_pulse(t, 0.16, 0.001, 0.037)
				v += 0.64 * air * soft_pulse(t, 0.029, 0.0008, 0.007)
				v += 0.22 * chirp(t, 158.0, 92.0, 0.085) * soft_pulse(t, 0.085, 0.002, 0.019)
				var flight: float = t - 0.012
				v += 0.38 * air * soft_pulse(flight, 0.15, 0.008, 0.034)
			"drop":
				for n in range(3):
					var u: float = t - float(n) * 0.068
					if u >= 0.0:
						var hz: float = [523.25, 659.25, 783.99][n]
						v += (sin(TAU * hz * u) + 0.14 * sin(TAU * hz * 2.0 * u)) * 0.30 * soft_pulse(u, 0.24, 0.008, 0.075)
			"warning":
				v = 0.25 * sin(TAU * 740.0 * t) * soft_pulse(t, 0.12, 0.008, 0.04)
				var u: float = t - 0.15
				if u >= 0.0:
					v += 0.25 * sin(TAU * 740.0 * u) * soft_pulse(u, 0.12, 0.008, 0.04)
			"ceiling":
				v = 0.40 * chirp(t, 165.0, 75.0, 0.19) * soft_pulse(t, 0.24, 0.007, 0.055)
				v += 0.22 * mid_noise * soft_pulse(t, 0.18, 0.004, 0.04)
		var fade: float = smoothstep(0.0, 0.0008, t) * smoothstep(0.0, 0.014, duration - t)
		data.encode_s16(i * 2, int(clampf(v * fade, -0.80, 0.80) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = AUDIO_RATE
	stream.data = data
	return stream

func make_sounds() -> void:
	for spec in [["pop", 0.13], ["bounce", 0.10], ["drop", 0.40], ["shoot", 0.19], ["draw", 0.68], ["warning", 0.29], ["ceiling", 0.27]]:
		var key: String = spec[0]
		var duration: float = spec[1]
		var variants: Array[AudioStreamWAV] = []
		for i in range(3 if key == "pop" or key == "bounce" else 1):
			var sample: AudioStreamWAV = make_effect(key, duration, i)
			# Register the short effects before the player needs them.
			if OS.has_feature("web") and sample.can_be_sampled():
				AudioServer.register_stream_as_sample(sample)
			variants.append(sample)
		sounds[key] = variants
	# Each voice owns a preassigned sample; no stream allocation or swap on a shot.
	for key in sounds:
		for sample in sounds[key]:
			for i in range(2):
				var player := AudioStreamPlayer.new()
				player.volume_db = -12.0
				player.stream = sample
				if OS.has_feature("web"):
					player.playback_type = AudioServer.PLAYBACK_TYPE_SAMPLE
				add_child(player)
				voices.append(player)
				voice_keys.append(key)
				voice_priority.append(0)

func play_sound(key: String, pitch: float = 1.0) -> void:
	if muted or testing or voices.is_empty() or not sounds.has(key):
		return
	var slot: int = -1
	# Rotate variants while keeping independent voices for overlapping effects.
	for offset in range(voices.size()):
		var i: int = (sound_serial + offset) % voices.size()
		if voice_keys[i] == key and not voices[i].playing:
			slot = i
			break
	if slot < 0:
		return
	sound_serial = slot + 1
	var player: AudioStreamPlayer = voices[slot]
	player.pitch_scale = clampf(pitch, 0.95, 1.14)
	player.volume_db = -10.0 if key == "bounce" or key == "shoot" else -9.0
	player.play()

func stop_sound(key: String) -> void:
	for i in range(voices.size()):
		if voice_keys[i] == key and voices[i].playing:
			voices[i].stop()

func palette_size() -> int:
	return mini(5 + int((level - 1) / 2.0), COLORS.size())

func place_stones(y: int, count: int) -> void:
	# Keep stones away from the side walls and from one another.
	var candidates: Array[int] = []
	for x in range(1, row_width(y) - 1):
		candidates.append(x)
	for i in range(count):
		if candidates.is_empty():
			break
		var x: int = candidates[rng.randi_range(0, candidates.size() - 1)]
		board[Vector2i(x, y)] = STONE
		for nearby in [x - 1, x, x + 1]:
			candidates.erase(nearby)

func interval() -> float:
	return maxf(10.0, 25.0 - float(level - 1) * 2.0)

func update_ceiling(delta: float) -> void:
	if state != "play" or not timer_started:
		return
	countdown = maxf(0.0, countdown - delta)
	if countdown <= 3.0 and not warned:
		warned = true
		play_sound("warning")
	if countdown <= 0.0 and not flying and depth >= 0.0:
		insert_row()
		countdown = interval()
		warned = false
	if depth < 0.0:
		depth = move_toward(depth, 0.0, DY * 3.5 * delta)
		if depth >= 0.0:
			check_danger()

# Changing the row offset preserves every old bubble's horizontal position
# and neighbor relationships when its row index increases.
func insert_row() -> void:
	if board.is_empty() or state != "play":
		return
	var shifted: Dictionary = {}
	for cell in board:
		shifted[cell + Vector2i(0, 1)] = board[cell]
	board = shifted
	row_parity = 1 - row_parity
	var palette: int = palette_size()
	var color_index: int = rng.randi_range(0, palette - 1)
	for x in range(row_width(0)):
		if x % 2 == 0:
			color_index = rng.randi_range(0, palette - 1)
		board[Vector2i(x, 0)] = color_index
	# Mixed incoming rows descend with solid obstacles, not just bubbles.
	place_stones(0, 1 if level < 3 else 2)
	depth = -DY
	rows_added += 1
	ceiling_flash = 0.55
	play_sound("ceiling")
	notice = "NEW ROW!"
	drop_notice = ""
	notice_time = 1.1

func check_danger() -> bool:
	for cell in board:
		if center(cell).y + R >= LIMIT:
			state = "lose"
			flying = false
			stop_sound("draw")
			aiming = false
			return true
	return false

func add_ring(p: Vector2, tint: Color, size: float) -> void:
	if rings.size() < 48:
		rings.append({"p": p, "c": tint, "size": size, "t": 0.38})

func add_score_fx(p: Vector2, value: String, tint: Color) -> void:
	if score_fx.size() < 12:
		score_fx.append({"p": p, "text": value, "c": tint, "t": 1.0})

func row_offset(y: int) -> int:
	return (y + row_parity) % 2

func row_width(y: int) -> int:
	return 14 - row_offset(y)

func center(cell: Vector2i) -> Vector2:
	return Vector2(LEFT + R + cell.x * R * 2.0 + row_offset(cell.y) * R, TOP + depth + cell.y * DY)

func valid(cell: Vector2i) -> bool:
	return cell.y >= 0 and cell.y < 16 and cell.x >= 0 and cell.x < row_width(cell.y)

func neighbors(cell: Vector2i) -> Array[Vector2i]:
	var offset: int = row_offset(cell.y)
	var result: Array[Vector2i] = []
	for n in [cell + Vector2i(-1, 0), cell + Vector2i(1, 0), cell + Vector2i(offset - 1, -1), cell + Vector2i(offset, -1), cell + Vector2i(offset - 1, 1), cell + Vector2i(offset, 1)]:
		if valid(n):
			result.append(n)
	return result

func start_level() -> void:
	stop_sound("draw")
	board.clear()
	burst.clear()
	falling_bubbles.clear()
	rings.clear()
	score_fx.clear()
	drop_notice = ""
	depth = 0
	row_parity = 0
	rows_added = 0
	countdown = interval()
	timer_started = false
	warned = false
	ceiling_flash = 0.0
	misses = 0
	state = "play"
	flying = false
	aiming = false
	aim = Vector2.UP
	notice = "LEVEL %d" % level
	notice_time = 1.5
	var palette: int = palette_size()
	var rows: int = mini(4 + level, 9)
	for y in range(rows):
		for x in range(row_width(y)):
			# Small clusters provide deliberate bank-shot and combo opportunities.
			var c: int = (int(x / 2) + int(y / 2) + rng.randi_range(0, 1)) % palette
			board[Vector2i(x, y)] = c
	place_stones(1, 2)
	place_stones(3, 1 if level < 3 else 2)
	loaded = pick_color()
	next_color = pick_color()
	queue_redraw()

func pick_color() -> int:
	var available: Array[int] = []
	for c in board.values():
		if int(c) >= 0 and int(c) < COLORS.size() and not available.has(int(c)):
			available.append(int(c))
	if available.is_empty():
		return 0
	return available[rng.randi_range(0, available.size() - 1)]

func set_aim(p: Vector2) -> void:
	var d: Vector2 = p - LAUNCH
	if d.length() < 8:
		return
	d.y = minf(d.y, -absf(d.x) * 0.25 - 1.0)
	aim = d.normalized()

func press(p: Vector2) -> void:
	if start_pending:
		return
	if Rect2(507, 240, 118, 32).has_point(p):
		muted = not muted
		if muted:
			for player in voices:
				player.stop()
		if not muted:
			play_sound("drop")
		return
	if state != "play":
		if not falling_bubbles.is_empty():
			return
		if state == "clear":
			level += 1
		else:
			level = 1
			score = 0
		start_level()
		return
	if flying:
		return
	if Rect2(507, 280, 118, 68).has_point(p):
		var old: int = loaded
		loaded = next_color
		next_color = old
		return
	if p.x < LEFT - 30 or p.x > RIGHT + 30 or p.y > LAUNCH.y - 8:
		return
	timer_started = true
	if not aiming:
		play_sound("draw")
	aiming = true
	set_aim(p)

func release(p: Vector2) -> void:
	# Start on release: Safari grants audio permission on a completed tap.
	if start_pending:
		start_pending = false
		play_sound("drop")
		queue_redraw()
		return
	if not aiming or flying or state != "play":
		return
	set_aim(p)
	stop_sound("draw")
	aiming = false
	flying = true
	shots_fired += 1
	shot_pos = LAUNCH
	shot_vel = aim * SPEED
	play_sound("shoot")

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		touch_seen = true
		if event.pressed and active_touch == -1:
			active_touch = event.index
			touch_count += 1
			press(event.position)
		elif not event.pressed and event.index == active_touch:
			active_touch = -1
			if event.canceled:
				stop_sound("draw")
				aiming = false
			else:
				release(event.position)
	elif event is InputEventScreenDrag:
		if event.index == active_touch and aiming:
			set_aim(event.position)
	elif not touch_seen and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			press(event.position)
		else:
			release(event.position)
	elif not touch_seen and event is InputEventMouseMotion and aiming:
		set_aim(event.position)

func hit_at(p: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var distance: float = (R * 2.0 - 0.4) ** 2
	for cell in board:
		var d: float = p.distance_squared_to(center(cell))
		if d <= distance:
			best = cell
			distance = d
	return best

func snap_cell(p: Vector2, hit: Vector2i) -> Vector2i:
	var candidates: Array[Vector2i] = []
	if hit.x >= 0:
		candidates = neighbors(hit)
	else:
		for x in range(row_width(0)):
			candidates.append(Vector2i(x, 0))
	var best := Vector2i(-1, -1)
	var distance: float = INF
	for cell in candidates:
		if board.has(cell):
			continue
		var d: float = p.distance_squared_to(center(cell))
		if d < distance:
			best = cell
			distance = d
	return best

func connected(seeds: Array[Vector2i], same_color: int = -1) -> Dictionary:
	var seen: Dictionary = {}
	var pending: Array[Vector2i] = seeds.duplicate()
	while not pending.is_empty():
		var cell: Vector2i = pending.pop_back()
		if seen.has(cell) or not board.has(cell):
			continue
		if same_color >= 0 and int(board[cell]) != same_color:
			continue
		seen[cell] = true
		for n in neighbors(cell):
			if not seen.has(n):
				pending.append(n)
	return seen

func erase_bubble(cell: Vector2i, dropped: bool) -> void:
	var p: Vector2 = center(cell)
	var color_index: int = int(board[cell])
	if dropped:
		# Keep the whole bubble visible as it falls, not a pop effect.
		falling_bubbles.append({"p": p, "v": Vector2(0, 35), "color": color_index})
		board.erase(cell)
		return
	var tint: Color = piece_tint(color_index)
	add_ring(p, tint, 23.0)
	for i in range(6):
		var angle: float = TAU * i / 6.0
		burst.append({"p": p, "v": Vector2.from_angle(angle) * (55.0 + i * 9.0), "t": 0.48, "c": tint})
	board.erase(cell)

func resolve(cell: Vector2i) -> int:
	if int(board.get(cell, STONE)) == STONE:
		return 0
	var seeds: Array[Vector2i] = [cell]
	var cluster: Dictionary = connected(seeds, int(board[cell]))
	if cluster.size() < 3:
		return 0
	var popped: int = cluster.size()
	var pop_center: Vector2 = Vector2.ZERO
	for n in cluster:
		pop_center += center(n)
	pop_center /= float(popped)
	play_sound("pop", clampf(1.0 + float(popped - 3) * 0.04, 1.0, 1.4))
	add_score_fx(pop_center, "+%d" % (popped * 10), Color("#fff0a0"))
	var cracked: Dictionary = {}
	for n in cluster:
		for adjacent in neighbors(n):
			if board.get(adjacent, -1) == STONE:
				cracked[adjacent] = true
	for n in cluster:
		erase_bubble(n, false)
	# A match next to a stone dislodges it; otherwise it blocks shots.
	for n in cracked:
		erase_bubble(n, true)
	var top: Array[Vector2i] = []
	for n in board:
		if n.y == 0:
			top.append(n)
	var supported: Dictionary = connected(top)
	var dropped: int = cracked.size()
	var drop_center: Vector2 = Vector2.ZERO
	for n in cracked:
		drop_center += center(n)
	for n in board.keys():
		if not supported.has(n):
			drop_center += center(n)
			erase_bubble(n, true)
			dropped += 1
	# Never leave an unwinnable board containing only ceiling stones.
	var has_colors: bool = false
	for value in board.values():
		if int(value) != STONE:
			has_colors = true
			break
	if not has_colors:
		for n in board.keys():
			drop_center += center(n)
			erase_bubble(n, true)
			dropped += 1
	if dropped > 0:
		play_sound("drop")
		add_score_fx(drop_center / float(dropped) + Vector2(0, 14), "DROP +%d" % (dropped * 20), Color("#75df91"))
	score += popped * 10 + dropped * 20
	notice = "POP +%d" % (popped * 10)
	drop_notice = "DROP +%d" % (dropped * 20) if dropped > 0 else ""
	notice_time = 2.0
	return popped + dropped

func attach(p: Vector2, hit: Vector2i) -> void:
	flying = false
	var cell: Vector2i = snap_cell(p, hit)
	if cell.x < 0:
		state = "lose"
		return
	board[cell] = loaded
	resolve(cell)
	if board.is_empty():
		state = "clear"
		score += 100 * level
		return
	if check_danger():
		return
	loaded = next_color if board.values().has(next_color) else pick_color()
	next_color = pick_color()

func _physics_process(delta: float) -> void:
	update_ceiling(delta)
	ceiling_flash = maxf(0.0, ceiling_flash - delta)
	if flying:
		var steps: int = maxi(1, ceili(SPEED * delta / 3.0))
		for i in range(steps):
			shot_pos += shot_vel * delta / steps
			if shot_pos.x < LEFT + R:
				shot_pos.x = 2.0 * (LEFT + R) - shot_pos.x
				shot_vel.x = absf(shot_vel.x)
				play_sound("bounce")
				add_ring(shot_pos, Color("#a9dbff"), 18.0)
			elif shot_pos.x > RIGHT - R:
				shot_pos.x = 2.0 * (RIGHT - R) - shot_pos.x
				shot_vel.x = -absf(shot_vel.x)
				play_sound("bounce")
				add_ring(shot_pos, Color("#a9dbff"), 18.0)
			var hit: Vector2i = hit_at(shot_pos)
			if hit.x >= 0 or shot_pos.y <= TOP + depth:
				attach(shot_pos, hit)
				break
	for i in range(burst.size() - 1, -1, -1):
		var b: Dictionary = burst[i]
		b["t"] = float(b["t"]) - delta
		if b["t"] <= 0:
			burst.remove_at(i)
		else:
			b["p"] += b["v"] * delta
			b["v"] += Vector2(0, 150) * delta
	for i in range(falling_bubbles.size() - 1, -1, -1):
		var b: Dictionary = falling_bubbles[i]
		b["v"] += Vector2(0, 650) * delta
		b["p"] += b["v"] * delta
		if b["p"].y - R > 360:
			falling_bubbles.remove_at(i)
	for i in range(rings.size() - 1, -1, -1):
		rings[i]["t"] -= delta
		if rings[i]["t"] <= 0.0:
			rings.remove_at(i)
	for i in range(score_fx.size() - 1, -1, -1):
		score_fx[i]["t"] -= delta
		score_fx[i]["p"] += Vector2(0, -32) * delta
		if score_fx[i]["t"] <= 0.0:
			score_fx.remove_at(i)
	notice_time = maxf(0, notice_time - delta)
	queue_redraw()

# Bake the glossy bubble art once, instead of rebuilding hundreds of
# antialiased circles/arcs on every frame (especially expensive in WebGL).
func make_bubble_textures() -> void:
	for tint in COLORS:
		var img: Image = Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in range(32):
			for x in range(32):
				var p := Vector2(x - 15.5, y - 15.5)
				var d: float = p.length() / 14.5
				var alpha: float = clampf((1.04 - d) * 14.0, 0.0, 1.0)
				var light: float = clampf(0.76 - p.y / 29.0 - p.x / 60.0, 0.25, 1.0)
				var col: Color = tint.darkened(1.0 - light)
				var glow: float = maxf(0, 1.0 - p.distance_to(Vector2(-5,-6)) / 8.0)
				col = col.lightened(glow * 0.72)
				if d > 0.87:
					col = col.darkened(0.30)
				col.a = alpha
				img.set_pixel(x, y, col)
		bubble_textures.append(ImageTexture.create_from_image(img))

func piece_tint(c: int) -> Color:
	return Color("#a9b6c5") if c == STONE else COLORS[c]

func bubble(p: Vector2, c: int, radius: float = R - 0.5) -> void:
	if c == STONE:
		var q := Vector2.ONE * radius
		draw_rect(Rect2(p - q, q * 2.0), Color("#536071"))
		draw_rect(Rect2(p - q + Vector2(2, 2), q * 2.0 - Vector2(4, 4)), Color("#a9b6c5"), false, 2.0)
		draw_line(p + Vector2(-6, -8), p + Vector2(2, 1), Color("#323d4b"), 2.0)
		draw_line(p + Vector2(2, 1), p + Vector2(-3, 7), Color("#323d4b"), 2.0)
		return
	if c >= 0 and c < bubble_textures.size():
		var size := Vector2.ONE * (radius * 2.15)
		draw_texture_rect(bubble_textures[c], Rect2(p - size / 2.0, size), false)

func label_at(p: Vector2, value: String, size: int = 14, tint: Color = Color("#e9edff")) -> void:
	draw_string(ThemeDB.fallback_font, p, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, tint)

func draw_guide() -> void:
	var p: Vector2 = LAUNCH
	var d: Vector2 = aim
	for i in range(100):
		p += d * 7.0
		if p.x < LEFT + R:
			p.x = 2 * (LEFT + R) - p.x
			d.x = absf(d.x)
		elif p.x > RIGHT - R:
			p.x = 2 * (RIGHT - R) - p.x
			d.x = -absf(d.x)
		if p.y <= TOP + depth or hit_at(p).x >= 0:
			break
		if i % 2 == 0:
			draw_rect(Rect2(p - Vector2.ONE, Vector2(3, 3)), Color("#e9edff85"))

func _draw() -> void:
	draw_rect(Rect2(0, 0, 640, 360), BG)
	draw_rect(Rect2(LEFT - 5, 29, RIGHT - LEFT + 10, 274), Color("#080f21"))
	draw_rect(Rect2(LEFT - 5, 29, RIGHT - LEFT + 10, 274), Color("#52658a"), false, 2)
	var urgent: bool = timer_started and countdown <= 3.0
	var ceiling_color: Color = Color("#a44b4c") if urgent or ceiling_flash > 0.0 else Color("#334463")
	draw_rect(Rect2(LEFT, 29, RIGHT - LEFT, TOP - R - 29), ceiling_color)
	draw_line(Vector2(LEFT, TOP - R), Vector2(RIGHT, TOP - R), Color("#ffb45c") if urgent or ceiling_flash > 0.0 else Color("#738ab5"), 3.0)
	draw_line(Vector2(LEFT, LIMIT), Vector2(RIGHT, LIMIT), Color("#f66e8180"), 1.0)
	label_at(Vector2(20, 33), "BUBBLE", 24)
	label_at(Vector2(20, 57), "FORGE", 24, Color("#f9ca55"))
	label_at(Vector2(20, 103), "SCORE", 12, Color("#a6b3d1"))
	label_at(Vector2(20, 128), str(score), 25)
	label_at(Vector2(20, 170), "LEVEL  %02d" % level, 15)
	label_at(Vector2(20, 205), "NEW ROW IN", 11, Color("#a6b3d1"))
	var timer_color: Color = Color("#ff796d") if urgent else Color("#f9ca55")
	label_at(Vector2(20, 231), "%02ds" % ceili(countdown), 24, timer_color)
	draw_rect(Rect2(20, 240, 108, 5), Color("#34435e"))
	draw_rect(Rect2(20, 240, 108 * clampf(countdown / interval(), 0.0, 1.0), 5), timer_color)
	label_at(Vector2(18, 284), "Drag to aim", 13)
	label_at(Vector2(18, 302), "Release to fire", 13)
	label_at(Vector2(18, 320), "Match 3+", 13, Color("#75df91"))
	label_at(Vector2(18, 338), "Pop by stones", 12, Color("#a9b6c5"))
	for cell in board:
		var p: Vector2 = center(cell)
		bubble(p, int(board[cell]))
	# Mask the incoming row above the fixed board edge during its slide.
	draw_rect(Rect2(LEFT, 0, RIGHT - LEFT, 29), BG)
	if state == "play":
		if not flying:
			draw_guide()
			draw_line(LAUNCH, LAUNCH + aim * 24, Color("#acbce0"), 8, true)
			bubble(LAUNCH, loaded)
		else:
			bubble(shot_pos, loaded)
		draw_arc(LAUNCH, 22, 0, PI, 24, Color("#52658a"), 3, true)
	label_at(Vector2(522, 65), "NEXT", 13)
	if urgent:
		label_at(Vector2(510, 211), "HURRY!", 19, Color("#ff796d"))
	draw_rect(Rect2(507, 240, 118, 32), Color("#263756"))
	label_at(Vector2(516, 261), "SOUND OFF" if muted else "SOUND ON", 13)
	bubble(Vector2(548, 91), next_color, 16)
	draw_rect(Rect2(507, 280, 118, 68), Color("#263756"))
	draw_rect(Rect2(507, 280, 118, 68), Color("#60769b"), false, 1)
	label_at(Vector2(533, 310), "SWAP", 17)
	label_at(Vector2(518, 330), "Current / next", 11)
	if notice_time > 0 and (state == "play" or not drop_notice.is_empty()):
		label_at(Vector2(508, 152), notice, 13, Color("#f9ca55"))
		if not drop_notice.is_empty():
			label_at(Vector2(508, 172), drop_notice, 13, Color("#75df91"))
	for b in burst:
		var tint: Color = b["c"]
		tint.a = clampf(float(b["t"]) / 0.48, 0, 1)
		var p: Vector2 = b["p"]
		var size: float = 2.8 * tint.a
		draw_rect(Rect2(p - Vector2.ONE * size, Vector2.ONE * size * 2.0), tint)
	for ring in rings:
		var tint: Color = ring["c"]
		var life: float = clampf(float(ring["t"]) / 0.38, 0.0, 1.0)
		tint.a = life * 0.85
		draw_arc(ring["p"], lerpf(float(ring["size"]), 5.0, life), 0, TAU, 16, tint, 2.0)
	for b in falling_bubbles:
		var p: Vector2 = b["p"]
		var tint: Color = piece_tint(int(b["color"]))
		tint.a = 0.28
		draw_line(p - Vector2(0, 18), p - Vector2(0, 5), tint, 5.0)
		bubble(p, int(b["color"]))
	for fx in score_fx:
		var tint: Color = fx["c"]
		tint.a = minf(1.0, float(fx["t"]) * 3.0)
		var p: Vector2 = fx["p"]
		p.x = clampf(p.x - 24, LEFT + 3, RIGHT - 84)
		label_at(p + Vector2(1, 1), fx["text"], 17, Color(0.0, 0.0, 0.0, tint.a))
		label_at(p, fx["text"], 17, tint)
	if start_pending:
		draw_rect(Rect2(152, 89, 336, 170), Color("#111a30fa"))
		draw_rect(Rect2(152, 89, 336, 170), Color("#60769b"), false, 2)
		label_at(Vector2(221, 127), "BUBBLE FORGE", 24, Color("#f9ca55"))
		label_at(Vector2(227, 166), "TAP TO PLAY", 21)
		label_at(Vector2(187, 203), "Tap to enable arcade sound", 16)
		label_at(Vector2(199, 230), "Match 3 or more bubbles", 14, Color("#a6b3d1"))
	elif state != "play" and falling_bubbles.is_empty():
		draw_rect(Rect2(155, 110, 330, 140), Color("#111a30ef"))
		draw_rect(Rect2(155, 110, 330, 140), Color("#60769b"), false, 2)
		label_at(Vector2(227, 154), "BOARD CLEAR!" if state == "clear" else "GAME OVER", 23, Color("#f9ca55"))
		label_at(Vector2(223, 184), "Score: %d" % score, 18)
		label_at(Vector2(204, 220), "Tap for next level" if state == "clear" else "Tap to try again", 16)

func run_self_test() -> void:
	# Startup tap is consumed and does not fire a shot or start the timer.
	var startup_down := InputEventScreenTouch.new()
	startup_down.index = 0
	startup_down.pressed = true
	startup_down.position = Vector2(320, 170)
	_input(startup_down)
	var startup_ok: bool = start_pending and not aiming and not timer_started
	var startup_up := InputEventScreenTouch.new()
	startup_up.index = 0
	startup_up.pressed = false
	startup_up.position = startup_down.position
	_input(startup_up)
	startup_ok = startup_ok and not start_pending and not flying and not timer_started and shots_fired == 0
	board.clear()
	depth = 0
	score = 0
	board[Vector2i(0, 0)] = 0
	board[Vector2i(1, 0)] = 0
	board[Vector2i(0, 1)] = 0
	board[Vector2i(0, 2)] = 1
	var success: bool = resolve(Vector2i(0, 1)) == 4 and board.is_empty() and score == 50 and startup_ok
	success = success and falling_bubbles.size() == 1 and burst.size() == 18 and drop_notice == "DROP +20"
	if falling_bubbles.size() == 1:
		var original_y: float = falling_bubbles[0]["p"].y
		_physics_process(0.1)
		success = success and falling_bubbles[0]["p"].y > original_y and int(falling_bubbles[0]["color"]) == 1
	# A mixed-color hanging chain drops, but a differently colored group
	# with an independent ceiling connection must stay attached.
	board.clear()
	falling_bubbles.clear()
	burst.clear()
	score = 0
	board[Vector2i(0, 0)] = 0
	board[Vector2i(1, 0)] = 0
	board[Vector2i(0, 1)] = 0
	board[Vector2i(0, 2)] = 1
	board[Vector2i(0, 3)] = 2
	board[Vector2i(8, 0)] = 1
	board[Vector2i(8, 1)] = 2
	success = resolve(Vector2i(0, 1)) == 5 and success
	success = success and score == 70 and board.size() == 2 and board.has(Vector2i(8, 1)) and falling_bubbles.size() == 2 and burst.size() == 18
	board.clear()
	board[Vector2i(0, 0)] = 1
	board[Vector2i(1, 0)] = 1
	success = success and resolve(Vector2i(1, 0)) == 0 and board.size() == 2
	success = success and snap_cell(center(Vector2i(0, 1)), Vector2i(0, 0)) == Vector2i(0, 1)
	success = success and neighbors(Vector2i(13, 0)).size() == 2
	# Exercise the actual input callback, flight and settlement.
	start_level()
	board.clear()
	board[Vector2i(6, 0)] = 0
	board[Vector2i(7, 0)] = 0
	loaded = 0
	score = 0
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.pressed = true
	down.position = Vector2(320, 70)
	_input(down)
	success = success and aiming
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.pressed = false
	up.position = down.position
	_input(up)
	success = success and flying and shots_fired == 1
	for frame in range(180):
		_physics_process(1.0 / 60.0)
		if not flying:
			break
	success = success and not flying and state == "clear" and score == 130
	# Timed rows preserve existing colors, positions, stagger and connections.
	start_level()
	board.clear()
	board[Vector2i(0, 0)] = 0
	board[Vector2i(13, 0)] = 2
	board[Vector2i(12, 1)] = 1
	var old_pos: Vector2 = center(Vector2i(13, 0))
	update_ceiling(30.0)
	success = success and depth == 0.0 and countdown == interval() and rows_added == 0
	timer_started = true
	countdown = 0.1
	flying = true
	update_ceiling(0.2)
	success = success and countdown == 0.0 and rows_added == 0 and board.size() == 3
	flying = false
	update_ceiling(0.0)
	success = success and rows_added == 1 and row_width(0) == 13 and board.size() == 16
	success = success and board.get(Vector2i(13, 1), -1) == 2 and board.get(Vector2i(12, 2), -1) == 1
	success = success and center(Vector2i(13, 1)).is_equal_approx(old_pos)
	success = success and neighbors(Vector2i(13, 1)).has(Vector2i(12, 2))
	update_ceiling(0.4)
	success = success and is_zero_approx(depth) and countdown > 0.0
	success = success and center(Vector2i(13, 1)).is_equal_approx(old_pos + Vector2(0, DY))
	countdown = 0.0
	update_ceiling(0.4)
	success = success and rows_added == 2 and row_width(0) == 14 and board.size() == 30
	success = success and board.get(Vector2i(13, 2), -1) == 2
	for cell in board:
		success = success and valid(cell)
	# New rows can cause a loss; empty/cleared boards never get replenished.
	board.clear()
	board[Vector2i(0, 11)] = 0
	countdown = 0.0
	update_ceiling(0.4)
	success = success and state == "lose"
	state = "clear"
	var saved_countdown: float = countdown
	update_ceiling(5.0)
	success = success and countdown == saved_countdown
	# New challenge: stones never enter the launcher, and adjacent matches
	# dislodge stones as visible falling pieces instead of matching them.
	level = 1
	start_level()
	success = success and palette_size() == 5 and board.values().count(STONE) == 3
	level = 3
	success = success and palette_size() == 6
	for i in range(100):
		success = success and pick_color() < COLORS.size()
	board.clear()
	falling_bubbles.clear()
	depth = 0.0
	score = 0
	board[Vector2i(0, 0)] = 0
	board[Vector2i(1, 0)] = 0
	board[Vector2i(0, 1)] = 0
	board[Vector2i(1, 1)] = STONE
	board[Vector2i(10, 0)] = STONE
	success = success and resolve(Vector2i(1, 1)) == 0
	success = success and resolve(Vector2i(0, 1)) == 5 and board.is_empty() and score == 70
	success = success and falling_bubbles.size() == 2 and int(falling_bubbles[0]["color"]) == STONE
	success = success and sounds.size() == 7 and sounds.has("draw") and voices.size() == 22 and voice_keys.size() == 22
	# Drawing is a one-shot preloaded effect, never restarted by aim drags.
	success = success and voice_keys.count("draw") == 2
	var draw_sample: AudioStreamWAV = sounds["draw"][0]
	success = success and draw_sample.get_length() > 0.6
	var release_sample: AudioStreamWAV = sounds["shoot"][0]
	success = success and release_sample.get_length() > 0.18 and voice_keys.count("shoot") == 2
	success = success and voice_keys.count("bounce") == 6
	# Both real wall collisions must reverse the horizontal velocity.
	board.clear()
	state = "play"
	timer_started = false
	depth = 0.0
	flying = true
	shot_pos = Vector2(LEFT + R + 1.0, 200.0)
	shot_vel = Vector2(-400.0, -200.0)
	_physics_process(0.01)
	success = success and shot_vel.x > 0.0 and shot_pos.x >= LEFT + R
	shot_pos = Vector2(RIGHT - R - 1.0, 200.0)
	shot_vel = Vector2(400.0, -200.0)
	_physics_process(0.01)
	success = success and shot_vel.x < 0.0 and shot_pos.x <= RIGHT - R
	flying = false
	for key in sounds:
		var variants: Array = sounds[key]
		success = success and variants.size() == (3 if key == "pop" or key == "bounce" else 1)
		for stream in variants:
			var pcm: PackedByteArray = stream.data
			success = success and stream.mix_rate == AUDIO_RATE and pcm.size() > 1000 and pcm.decode_s16(0) == 0
			var peak: int = 0
			for i in range(0, pcm.size(), 2):
				peak = maxi(peak, absi(pcm.decode_s16(i)))
			success = success and peak > 500 and peak < 28000 and absi(pcm.decode_s16(pcm.size() - 2)) < 20
	print("BUBBLE_FORGE_TOUCH_TEST: ", "PASS" if success else "FAIL")
	print("BUBBLE_FORGE_SELF_TEST: ", "PASS" if success else "FAIL")
	get_tree().quit(0 if success else 1)
