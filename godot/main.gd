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
const COLORS = [Color("#f32957"), Color("#159bff"), Color("#ffe238"), Color("#39e83b"), Color("#bc42ef"), Color("#ff8f19")]
const STONE: int = 6
const POP_PARTICLES: int = 10
const MAX_POP_PARTICLES: int = 240
const BG := Color("#10182d")
const MASCOT_ATLAS: Texture2D = preload("res://art/mascot-reactions.webp")
const MASCOT_MOTION_FRAMES: int = 16
const MASCOT_FRAME_ATLAS: Texture2D = preload("res://art/mascot-frames.webp")
const MASCOT_FRAME_COUNT: int = 6
# Illustrated action artwork: one 480x100 transparent WebP per action, six
# 80x50 cells per row, Lira top / Flint bottom, both facing right.
# Victory deliberately reuses the approved illustrated celebration atlas.
const MASCOT_ACTIONS = ["aim", "fire", "miss", "defeat"]
var mascot_action_art: Dictionary = {}
const MASCOT_TRANSITION: float = .09
var mascot_registered: Dictionary = {}
var mascot_display: Array[Dictionary] = [{}, {}]
var mascot_previous: Array[Dictionary] = [{}, {}]
var mascot_transition_age: Array[float] = [MASCOT_TRANSITION, MASCOT_TRANSITION]
var mascot_idle_age: Array[float] = [0.0, 0.0]
var mascot_action_name: Array[String] = ["", ""]
var mascot_action_age: Array[float] = [0.0, 0.0]
var mascot_meshes: Array[ArrayMesh] = []
var mascot_blink_textures: Array[Texture2D] = []
var mascot_match: int = 0
var mascot_reaction_time: float = 0.0
var mascot_reaction_duration: float = 0.0
var mascot_motion_phase: Array[float] = [0.0, 0.0]
var mascot_clock: float = 0.0
var result_age: float = 0.0
var intro_age: float = 0.0
var presentation_state: String = "play"
var mascot_visual_pose: Array[int] = [0, 0]
var mascot_pose_age: Array[float] = [0.0, 0.0]
var mascot_offsets: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var mascot_scales: Array[Vector2] = [Vector2.ONE, Vector2.ONE]
var mascot_tilts: Array[float] = [0.0, 0.0]
var board: Dictionary = {}
var rng := RandomNumberGenerator.new()
var level: int = 1
var score: int = 0
var misses: int = 0
var depth: float = 0.0
var loaded: int = 0
var next_color: int = 1
var aiming: bool = false
var bow_draw: float = 0.0
var touch_seen: bool = false
var active_touch: int = -1
var bubble_textures: Array[Texture2D] = []
var arcade_backdrop: Texture2D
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
	if voices.size() != 22:
		push_error("Licensed sound bank failed to load")
		get_tree().quit(1)
		return
	make_bubble_textures()
	make_mascot_meshes()
	make_mascot_blinks()
	load_mascot_action_art()
	register_mascot_frames()
	start_level()
	if "--self-test" in OS.get_cmdline_user_args():
		run_self_test()

# CC0 external sound effects prepared as short PCM assets during the build.
const AUDIO_RATE: int = 44100
var sound_serial: int = 0
var voice_priority: Array[int] = []
var voice_keys: Array[String] = []

func make_sounds() -> void:
	# The build pipeline prepares licensed, trimmed PCM samples in res://sfx.
	# No runtime synthesis or downloads; load and register all assets at boot.
	for key in ["pop", "bounce", "drop", "shoot", "draw", "warning", "ceiling"]:
		var variants: Array[AudioStreamWAV] = []
		for i in range(3 if key == "pop" or key == "bounce" else 1):
			var path: String = "res://sfx/%s_%d.wav" % [key, i]
			var sample: AudioStreamWAV = load(path) as AudioStreamWAV
			if sample == null:
				push_error("Missing licensed sound: " + path)
				return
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
	player.volume_db = -16.0 if key == "draw" else (-10.0 if key == "bounce" else (-6.0 if key == "shoot" else -8.0))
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
	mascot_match = 0
	mascot_reaction_time = 0.0
	mascot_reaction_duration = 0.0
	mascot_clock = 0.0
	result_age = 0.0
	intro_age = 0.0
	presentation_state = "play"
	for row in range(2):
		mascot_visual_pose[row] = 0
		mascot_pose_age[row] = 0.0
		mascot_action_name[row] = ""
		mascot_action_age[row] = 0.0
		mascot_display[row] = {}
		mascot_previous[row] = {}
		mascot_transition_age[row] = MASCOT_TRANSITION
		mascot_idle_age[row] = 0.0
		mascot_offsets[row] = Vector2.ZERO
		mascot_scales[row] = Vector2.ONE
		mascot_tilts[row] = 0.0
		mascot_motion_phase[row] = float(row) * .4
	make_arcade_backdrop()
	bow_draw = 0.0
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
	if d.length() < 8 or (d.length() < 30.0 and d.y >= -8.0):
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
	if p.x < LEFT - 30 or p.x > RIGHT + 30 or (p.y > LAUNCH.y - 8 and p.distance_to(LAUNCH) > 30.0):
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
	# Cap cosmetic particles during huge chain clears; never affect the board.
	for i in range(POP_PARTICLES):
		if burst.size() >= MAX_POP_PARTICLES:
			break
		var angle: float = TAU * float(i) / float(POP_PARTICLES) + float(cell.x + cell.y) * .19
		var speed: float = 48.0 + float(i % 4) * 23.0
		burst.append({"p": p, "v": Vector2.from_angle(angle) * speed, "t": 0.48, "c": tint})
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
	mascot_match = resolve(cell)
	mascot_reaction_time = 0.65 if mascot_match == 0 else (1.50 if mascot_match >= 5 else 1.18)
	mascot_reaction_duration = mascot_reaction_time
	for row in range(2):
		mascot_pose_age[row] = 0.0
	if board.is_empty():
		state = "clear"
		score += 100 * level
		return
	if check_danger():
		return
	loaded = next_color if board.values().has(next_color) else pick_color()
	next_color = pick_color()

func _physics_process(delta: float) -> void:
	bow_draw = move_toward(bow_draw, 1.0 if aiming and not flying and state == "play" else 0.0, delta * (5.0 if aiming else 22.0))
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
	update_mascots(delta)
	update_presentation(delta)
	queue_redraw()

# Bake the glossy bubble art once, instead of rebuilding hundreds of
# antialiased circles/arcs on every frame (especially expensive in WebGL).
func make_bubble_textures() -> void:
	bubble_textures.clear()
	for i in range(COLORS.size()):
		var tint: Color = COLORS[i]
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in range(64):
			for x in range(64):
				var p := Vector2(x - 31.5, y - 31.5) / 29.5
				var d: float = p.length()
				if d > 1.035:
					continue
				var z: float = sqrt(maxf(0.0, 1.0 - d * d))
				var n := Vector3(p.x, p.y, z)
				var lit: float = maxf(0.0, n.dot(Vector3(-0.48, -0.58, 0.66).normalized()))
				var col: Color = tint.darkened(0.18).lerp(tint.lightened(0.32), pow(lit, 0.65))
				var shine: float = pow(maxf(0.0, n.dot(Vector3(-0.38, -0.53, 0.76).normalized())), 30.0)
				col = col.lerp(Color("#fff9db"), shine * 0.92)
				var rim: float = pow(clampf((d - 0.57) / 0.43, 0.0, 1.0), 1.7)
				col = col.lerp(tint.lightened(0.60), rim * (0.38 + maxf(0.0, -p.y) * 0.34))
				var reflection: float = exp(-pow((p.y - 0.65) / 0.12, 2.0)) * maxf(0.0, 1.0 - absf(p.x) / 0.62) * 0.30
				col = col.lerp(Color.WHITE, reflection)
				# Etched emblems keep every color distinguishable at arcade scale.
				var q: Vector2 = p - Vector2(0.10, 0.11)
				var mark: bool = false
				match i:
					0: mark = absf(absf(q.x) + absf(q.y) - 0.31) < 0.048
					1: mark = absf(q.length() - 0.24) < 0.052
					2: mark = (absf(q.x) < 0.047 and absf(q.y) < 0.31) or (absf(q.y) < 0.047 and absf(q.x) < 0.31)
					3: mark = absf(maxf(absf(q.x), absf(q.y)) - 0.23) < 0.045
					4: mark = absf(q.y - q.x) < 0.05 and absf(q.x) < 0.24 or absf(q.y + q.x) < 0.05 and absf(q.x) < 0.24
					5: mark = absf(q.y - absf(q.x) + 0.15) < 0.05 and absf(q.x) < 0.28
				if mark:
					col = col.lerp(tint.lightened(0.78), 0.48)
				var coverage: float = clampf((1.035 - d) * 22.0, 0.0, 1.0)
				# Translucent colored glass: the playfield shows through the body,
				# while highlights, etched symbols and the rim stay legible.
				var opacity: float = clampf(0.36 + rim * 0.60 + shine * 0.75 + reflection * 0.48 + (0.10 if mark else 0.0), 0.0, 1.0)
				col.a = coverage * opacity
				img.set_pixel(x, y, col)
		bubble_textures.append(ImageTexture.create_from_image(img))

const STAGE_COLORS = [
	["#140d2b", "#174d86", "#442b61", "#6bd5ff", "#ffae43"],
	["#1c1027", "#863a25", "#572b38", "#ffbc65", "#ff6429"],
	["#081c33", "#235f78", "#263e65", "#9af6ff", "#72b9ff"],
	["#101b29", "#286750", "#2b4750", "#9cffa8", "#f3d17c"],
	["#1c102e", "#5b3785", "#472b64", "#e6a1ff", "#ff92c8"],
	["#201527", "#885a32", "#664051", "#ffe1a1", "#ff994a"]
]

func stage_color(i: int) -> Color:
	return Color(STAGE_COLORS[(level - 1) % STAGE_COLORS.size()][i])

func make_arcade_backdrop() -> void:
	var img := Image.create(320, 180, false, Image.FORMAT_RGBA8)
	for y in range(180):
		for x in range(320):
			var p := Vector2(float(x) / 320.0, float(y) / 180.0)
			var q := (p - Vector2(0.50, 0.70)) * Vector2(1.65, 1.0)
			var glow: float = exp(-q.length_squared() * 5.2)
			var grain: float = sin(float(x) * 1.79 + float(y) * 2.57) * 0.012
			var col: Color = stage_color(0).lerp(stage_color(1), clampf(glow * 0.86 + grain, 0.0, 1.0))
			img.set_pixel(x, y, col)
	arcade_backdrop = ImageTexture.create_from_image(img)

func crystal(p: Vector2, h: float, w: float, tint: Color) -> void:
	var tip := p + Vector2(w * .10, -h)
	var left := p + Vector2(-w * .48, -h * .67)
	var right := p + Vector2(w * .50, -h * .59)
	var ridge := p + Vector2(w * .09, -h * .50)
	draw_colored_polygon(PackedVector2Array([p + Vector2(-w * .35, 0), left, tip, ridge, p]), tint.darkened(.28))
	draw_colored_polygon(PackedVector2Array([p, ridge, tip, right, p + Vector2(w * .42, 0)]), tint.darkened(.57))
	draw_colored_polygon(PackedVector2Array([left, tip, ridge]), tint.lightened(.25))
	draw_line(left, tip, tint.lightened(.50), .9, true)
	draw_line(tip, ridge, tint.lightened(.15), .7, true)

const STAGE_NAMES = ["CRYSTAL VAULT", "MOLTEN DEPTHS", "FROST HALL", "VERDANT RUINS", "ARCANE GATE", "ANCIENT FORGE"]

# Distinct environment silhouettes, rendered behind the bubbles only.
func stage_landscape() -> void:
	var theme: int = (level - 1) % STAGE_NAMES.size()
	var stone: Color = stage_color(2)
	var jewel: Color = stage_color(3)
	var t: float = float(Time.get_ticks_msec() % 120000) * .001
	var shadow: Color = stone.darkened(.32)
	var edge: Color = jewel
	edge.a = .29
	var accent: Color = jewel
	accent.a = .13
	match theme:
		0:
			# Crystal vault: towering faceted mineral formations and a distant arch.
			draw_arc(Vector2(320, 172), 126, PI, TAU, 48, shadow, 15.0, true)
			draw_arc(Vector2(320, 172), 120, PI, TAU, 48, edge, 1.5, true)
			for j in range(7):
				var x: float = 177.0 + float(j) * 47.0
				var h: float = 39.0 + float((j * 3 + 2) % 5) * 16.0
				var foot := Vector2(x, 288.0)
				var tip := foot + Vector2(5.0, -h)
				draw_colored_polygon(PackedVector2Array([foot + Vector2(-15, 0), tip, foot]), shadow)
				draw_colored_polygon(PackedVector2Array([foot, tip, foot + Vector2(15, 0)]), accent)
				draw_line(tip, foot, edge, 1.0, true)
		1:
			# Molten depths: jagged basalt shelves and flowing lava below.
			for j in range(6):
				var x: float = 170.0 + float(j) * 57.0
				var h: float = 35.0 + float((j * 7) % 4) * 18.0
				draw_colored_polygon(PackedVector2Array([Vector2(x - 19, 287), Vector2(x + 8, 287 - h), Vector2(x + 27, 287)]), shadow)
			for j in range(3):
				var line := PackedVector2Array()
				for k in range(33):
					var x: float = 153.0 + float(k) * 10.4
					var y: float = 270.0 + float(j) * 8.0 + sin(float(k) * .55 + t * .85 + float(j)) * 4.0
					line.append(Vector2(x, y))
				draw_polyline(line, accent, 7.0, true)
				draw_polyline(line, edge, 1.6, true)
		2:
			# Frost hall: frozen pillars and long hanging icicles.
			for j in range(6):
				var x: float = 175.0 + float(j) * 58.0
				var h: float = 50.0 + float((j * 5 + 1) % 4) * 22.0
				draw_rect(Rect2(x - 8.0, 42, 16, 238), shadow)
				draw_line(Vector2(x - 5, 44), Vector2(x - 5, 279), accent, 2.0, true)
				draw_colored_polygon(PackedVector2Array([Vector2(x - 12, 38), Vector2(x + 12, 38), Vector2(x + 3, 38 + h)]), accent)
				draw_line(Vector2(x - 12, 38), Vector2(x + 3, 38 + h), edge, 1.0, true)
			draw_arc(Vector2(320, 218), 75, PI, TAU, 40, edge, 2.0, true)
		3:
			# Verdant ruins: stone colonnade and hanging vines.
			for j in range(4):
				var x: float = 188.0 + float(j) * 88.0
				draw_rect(Rect2(x - 13, 112, 26, 169), shadow)
				draw_rect(Rect2(x - 19, 105, 38, 9), stone.darkened(.2))
				draw_rect(Rect2(x - 19, 279, 38, 9), stone.darkened(.2))
			for j in range(5):
				var vine := PackedVector2Array()
				for k in range(15):
					var p := Vector2(177.0 + float(j) * 69.0 + sin(float(k) * .65 + float(j) + t * .2) * 10.0, 37.0 + float(k) * 9.0)
					vine.append(p)
					if k % 3 == 1:
						draw_circle(p + Vector2(5.0 if k % 2 == 0 else -5.0, 1.0), 3.7, accent)
				draw_polyline(vine, edge, 2.0, true)
		4:
			# Arcane gate: a rotating runic portal and concentric glyphs.
			var p := Vector2(320, 167)
			draw_circle(p, 95, shadow)
			for j in range(3):
				draw_arc(p, 58.0 + float(j) * 18.0, t * .10 + float(j), t * .10 + float(j) + TAU * .88, 48, edge, 2.0, true)
			for j in range(12):
				var a: float = TAU * float(j) / 12.0 + t * .08
				var q: Vector2 = p + Vector2.from_angle(a) * 83.0
				draw_line(q - Vector2.from_angle(a + PI / 2.0) * 4.0, q + Vector2.from_angle(a + PI / 2.0) * 4.0, edge, 2.0, true)
				draw_circle(p + Vector2.from_angle(a) * 68.0, 2.0, accent)
		5:
			# Ancient forge: monumental wheels, spokes and metalwork.
			for j in range(2):
				var p := Vector2(236.0 + float(j) * 168.0, 170.0)
				draw_circle(p, 62.0, shadow)
				draw_arc(p, 59.0, 0.0, TAU, 48, edge, 3.0, true)
				draw_arc(p, 42.0, 0.0, TAU, 36, accent, 6.0, true)
				for k in range(12):
					var a: float = TAU * float(k) / 12.0 + t * (.13 if j == 0 else -.13)
					var v := Vector2.from_angle(a)
					draw_line(p + v * 12.0, p + v * 51.0, edge, 3.0, true)
					draw_line(p + v * 59.0, p + v * 68.0, edge, 5.0, true)
				draw_circle(p, 13.0, stone)
			draw_rect(Rect2(277, 254, 86, 30), shadow)
			draw_rect(Rect2(291, 262, 58, 17), accent)
			draw_line(Vector2(291, 263), Vector2(349, 263), edge, 2.0, true)

func cavern_art() -> void:
	var rock: Color = stage_color(2)
	var gem: Color = stage_color(3)
	var ember: Color = stage_color(4)
	var t: float = float(Time.get_ticks_msec() % 120000) * .001
	for direction in [-1, 1]:
		var sign_x: float = float(direction)
		var wall: float = 320.0 + sign_x * 174.0
		for j in range(7):
			var y: float = 37.0 + float(j) * 37.0
			var reach: float = maxf(5.0, 11.0 + 8.0 * sin(float(j) * 2.1 + float(level)))
			var inner: float = wall - sign_x * reach
			draw_colored_polygon(PackedVector2Array([Vector2(wall, y - 4), Vector2(inner, y + 6), Vector2(inner + sign_x * 4, y + 24), Vector2(wall, y + 39)]), rock.darkened(.22 + .09 * float(j % 3)))
			draw_line(Vector2(inner, y + 6), Vector2(wall, y - 4), rock.lightened(.12), 1.1, true)
		for j in range(3):
			var x: float = wall - sign_x * (9.0 + float(j) * 8.0)
			var h: float = 23.0 + float((j + level) % 3) * 10.0
			var shimmer: float = .16 + .12 * sin(t * 2.0 + float(j) * 1.9 + sign_x)
			crystal(Vector2(x, 301), h, 12.0, gem.darkened(.35).lightened(shimmer))
			var glint: Color = gem.lightened(.7)
			glint.a = pow(maxf(0.0, sin(t * 1.4 + float(j) * 2.3 + sign_x)), 5.0) * .72
			sparkle(Vector2(x + 1.2, 301.0 - h), 3.0, glint)
		var torch := Vector2(wall - sign_x * 8.0, 250)
		var flicker: float = sin(t * 9.0 + sign_x) * .65 + sin(t * 13.0 + sign_x * 2.0) * .35
		for j in range(6, 0, -1):
			var glow := ember
			glow.a = .025 + .007 * flicker
			draw_circle(torch, float(j) * (4.0 + .25 * flicker), glow)
		draw_colored_polygon(PackedVector2Array([torch + Vector2(-6, 8), torch + Vector2(-5, -3), torch + Vector2(-2 + flicker * 2.0, -15 - flicker * 3.0), torch + Vector2(2, -5), torch + Vector2(5, -11 + flicker * 2.0), torch + Vector2(6, 3), torch + Vector2(3, 8)]), ember.lightened(.08 + .07 * flicker))
		draw_colored_polygon(PackedVector2Array([torch + Vector2(-3, 7), torch + Vector2(flicker, -7 - flicker * 2.0), torch + Vector2(3, 7)]), Color("#fff1b5"))
		# A small, deterministic ember stream stays behind the bubble layer.
		for j in range(7):
			var life: float = fposmod(t * .48 + float(j) / 7.0, 1.0)
			var p := torch + Vector2(sin(life * 6.0 + float(j)) * (3.0 + life * 6.0), -8.0 - life * 62.0)
			var c: Color = ember.lightened(.5)
			c.a = sin(life * PI) * .55
			draw_circle(p, 1.1 - life * .55, c)
	for j in range(20):
		var p := Vector2(159 + (j * 73 + level * 19) % 322, 47 + (j * 47) % 244)
		var dust := gem
		dust.a = .10 + .04 * sin(float(Time.get_ticks_msec()) * .002 + float(j))
		draw_circle(p, .7 + float(j % 3) * .3, dust)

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

func label_at(p: Vector2, value: String, size: int = 14, tint: Color = Color("#fff6e0")) -> void:
	var font: Font = ThemeDB.fallback_font
	draw_string_outline(font, p, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color("#170e32"))
	draw_string(font, p, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, tint)

func arcade_panel(rect: Rect2, fill: Color, edge: Color) -> void:
	draw_rect(Rect2(rect.position + Vector2(2, 3), rect.size), Color("#07091d"))
	draw_rect(rect, edge)
	draw_rect(rect.grow(-2.0), edge.darkened(0.50))
	draw_rect(rect.grow(-4.0), fill)
	draw_line(rect.position + Vector2(2, 1), rect.position + Vector2(rect.size.x - 2, 1), edge.lightened(0.58), 1.5)
	draw_line(rect.position + Vector2(1, 3), rect.position + Vector2(1, rect.size.y - 3), edge.lightened(0.25), 1.0)

func sparkle(p: Vector2, size: float, tint: Color) -> void:
	var pts := PackedVector2Array([p + Vector2(0, -size), p + Vector2(size * .23, -size * .23), p + Vector2(size, 0), p + Vector2(size * .23, size * .23), p + Vector2(0, size), p + Vector2(-size * .23, size * .23), p + Vector2(-size, 0), p + Vector2(-size * .23, -size * .23)])
	draw_colored_polygon(pts, tint)

# Eight approved illustrated reactions: Lira above Flint, four expressions each.
func mascot_pose() -> int:
	if state == "clear":
		return 2
	if state == "lose":
		return 3
	if mascot_reaction_time > 0.0 and mascot_match >= 3:
		return 2
	if timer_started and countdown <= 3.0:
		return 1
	if aiming or flying:
		return 1
	if mascot_reaction_time > 0.0 and mascot_match == 0:
		return 3
	return 0

# Visual-only performance direction: Flint is excitable, Lira more composed.
func mascot_character_pose(row: int) -> int:
	if state != "play":
		return mascot_pose()
	# Let each completed match play the existing illustrated cheer for BOTH
	# mascots, even when the player immediately begins aiming again.
	# A new resolved shot can still replace the reaction without locking input.
	if mascot_reaction_time > 0.0 and mascot_match >= 3:
		return 2
	if timer_started and countdown <= 3.0:
		return 1
	if ceiling_flash > .04:
		return 1
	if aiming or flying:
		return 1
	if mascot_reaction_time > 0.0:
		var elapsed: float = mascot_reaction_duration - mascot_reaction_time
		if row == 0 and mascot_match == 0 and elapsed > .38:
			return 0
	return mascot_pose()

# Drive movement independently for each illustrated character. No game state
# or random number generator is changed by cosmetic animation.
func update_mascots(delta: float) -> void:
	mascot_clock += delta
	mascot_reaction_time = maxf(0.0, mascot_reaction_time - delta)
	var blend: float = 1.0 - exp(-delta * 15.0)
	for row in range(2):
		var desired: int = mascot_character_pose(row)
		var action: String = mascot_action_for_pose(desired)
		if mascot_action_name[row] != action:
			mascot_action_name[row] = action
			mascot_action_age[row] = 0.0
		else:
			mascot_action_age[row] += delta
		var motion_rate: float = (1.9 if row == 0 else 2.8) * (1.75 if desired == 2 else (.55 if desired == 3 else 1.0))
		mascot_motion_phase[row] = fposmod(mascot_motion_phase[row] + delta * motion_rate, 1.0)
		if mascot_visual_pose[row] != desired:
			mascot_visual_pose[row] = desired
			mascot_pose_age[row] = 0.0
		else:
			mascot_pose_age[row] += delta
		var age: float = mascot_pose_age[row]
		var phase: float = mascot_clock * (3.1 if row == 0 else 4.5) + float(row) * 1.7
		var inward: float = 1.0 if row == 0 else -1.0
		var offset := Vector2(sin(phase * .65) * .8, sin(phase) * (1.0 if row == 0 else 2.1))
		var shape := Vector2(1.0 + sin(phase) * .012, 1.0 - sin(phase) * .012)
		var tilt: float = sin(phase * .55) * .018
		if desired == 2:
			# Two energetic hops on a combo; victory settles into a slower cheer.
			var tempo: float = 8.0 if row == 0 else 11.0
			var cheer: float = absf(sin(age * tempo)) * maxf(.28 if state == "clear" else 0.0, 1.0 - age / 1.25)
			offset.y -= cheer * (6.0 if row == 0 else 9.0)
			offset.x += sin(age * tempo * .5) * (1.5 if row == 0 else 2.5) * cheer
			shape += Vector2(-.045, .065) * cheer
			tilt += sin(age * tempo) * .065 * cheer
		elif desired == 1:
			# The characters lean in toward the launch and tilt with shot height.
			var target_y: float = shot_pos.y if flying else (LAUNCH.y + aim.y * 180.0 if aiming else 190.0)
			var look: float = clampf((target_y - (300.0 if row == 0 else 151.0)) / 150.0, -1.0, 1.0)
			offset.x += inward * 3.2
			offset.y += look * 2.0
			tilt += inward * look * .055
			if timer_started and countdown <= 3.0:
				offset.x += sin(phase * 3.5) * (1.2 if row == 0 else 2.4)
			if ceiling_flash > .04:
				var surprise: float = sin(clampf((.55 - ceiling_flash) / .51, 0.0, 1.0) * PI)
				offset.y -= surprise * (4.0 if row == 0 else 7.0)
				offset.x -= inward * surprise * 3.0
				shape += Vector2(-.04, .05) * surprise
		elif desired == 3:
			# A short recoil on a miss, then a slow disappointed slump.
			offset.y += 2.2 + maxf(0.0, 1.0 - age * 3.0) * 2.0
			shape += Vector2(.035, -.045)
			tilt -= inward * .045
		elif mascot_reaction_time > 0.0 and mascot_match >= 3:
			var nod: float = sin(age * 13.0) * maxf(0.0, 1.0 - age / .8)
			offset.y -= nod * 3.0
			tilt += inward * nod * .05
		mascot_offsets[row] = mascot_offsets[row].lerp(offset, blend)
		mascot_scales[row] = mascot_scales[row].lerp(shape, blend)
		mascot_tilts[row] = lerpf(mascot_tilts[row], tilt, blend)
		update_mascot_display(row, delta)


# Precompute a small texture-mapped mesh cycle for every approved portrait.
# Pin the portrait edges and face; deform only the hair and wing regions.
# No new texture uploads or per-frame mesh allocations on mobile.
func make_mascot_meshes() -> void:
	mascot_meshes.clear()
	var atlas_size: Vector2 = MASCOT_ATLAS.get_size()
	var cell_size: Vector2 = atlas_size / Vector2(4, 2)
	const COLS: int = 12
	const ROWS: int = 8
	var indices := PackedInt32Array()
	for y in range(ROWS):
		for x in range(COLS):
			var a: int = y * (COLS + 1) + x
			var b: int = a + 1
			var c: int = a + COLS + 1
			var d: int = c + 1
			indices.append_array(PackedInt32Array([a, b, c, b, d, c]))
	for row in range(2):
		for pose in range(4):
			for frame in range(MASCOT_MOTION_FRAMES):
				var phase: float = TAU * float(frame) / float(MASCOT_MOTION_FRAMES)
				var points := PackedVector2Array()
				var uvs := PackedVector2Array()
				for y in range(ROWS + 1):
					for x in range(COLS + 1):
						var u: float = float(x) / float(COLS)
						var v: float = float(y) / float(ROWS)
						var pin: float = sin(PI * u) * sin(PI * v)
						var motion := Vector2.ZERO
						if row == 0:
							# The illustrated hair trails behind Lira's face.
							var hair: float = exp(-pow((u - .22) / .17, 2.0) - pow((v - .62) / .28, 2.0)) * pin
							motion = Vector2(sin(phase - v * 1.8) * 3.5, cos(phase - v * 1.8) * 2.0) * hair
						else:
							# Flint's wings are on the outside of the torso.
							var wing: float = (exp(-pow((u - .18) / .16, 2.0) - pow((v - .77) / .22, 2.0)) + exp(-pow((u - .82) / .14, 2.0) - pow((v - .77) / .22, 2.0))) * pin
							var spread: float = -1.0 if u < .5 else 1.0
							motion = Vector2(spread * sin(phase) * 6.0, -sin(phase) * 7.0) * wing
						var amplitude: float = 1.5 if pose == 2 else (.65 if pose == 3 else 1.0)
						points.append((Vector2(u, v) - Vector2(.5, .5)) * Vector2(102, 63.75) + motion * amplitude)
						# Half-texel inset prevents sampling the neighboring expression.
						var pixel: Vector2 = Vector2(float(pose), float(row)) * cell_size + Vector2(.5, .5) + Vector2(u, v) * (cell_size - Vector2.ONE)
						uvs.append(pixel / atlas_size)
				var arrays: Array = []
				arrays.resize(Mesh.ARRAY_MAX)
				arrays[Mesh.ARRAY_VERTEX] = points
				arrays[Mesh.ARRAY_TEX_UV] = uvs
				arrays[Mesh.ARRAY_INDEX] = indices
				var mesh := ArrayMesh.new()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
				mascot_meshes.append(mesh)

# The idle, cheer and sad illustrations already have closed eyes.
# Only the open-eyed focused pose needs a blink cycle. Generate two small
# texture variants once, with a localized vertical squeeze of the eye band.
func make_mascot_blinks() -> void:
	mascot_blink_textures.clear()
	mascot_blink_textures.append(MASCOT_ATLAS)
	var original: Image = MASCOT_ATLAS.get_image()
	if original == null or original.is_empty():
		return
	if original.is_compressed() and original.decompress() != OK:
		return
	# Pixel coordinates are in the existing 320 x 100 atlas.
	var eye_centers: Array[Vector2] = [Vector2(120, 24), Vector2(130, 23), Vector2(109, 73), Vector2(125, 72)]
	for stage in range(1, 3):
		var frame: Image = original.duplicate() as Image
		for eye in eye_centers:
			for y in range(int(eye.y) - 6, int(eye.y) + 7):
				for x in range(int(eye.x) - 5, int(eye.x) + 6):
					var dx: float = (float(x) - eye.x) / 5.0
					var dy: float = (float(y) - eye.y) / 6.0
					var weight: float = maxf(0.0, 1.0 - dx * dx)
					var remap: float = signf(dy) * pow(absf(dy), .24 if stage == 2 else .60)
					var sy: float = eye.y + 6.0 * lerpf(dy, remap, weight)
					var y0: int = floori(sy)
					var y1: int = mini(y0 + 1, original.get_height() - 1)
					frame.set_pixel(x, y, original.get_pixel(x, y0).lerp(original.get_pixel(x, y1), sy - float(y0)))
		mascot_blink_textures.append(ImageTexture.create_from_image(frame))

func mascot_blink_stage(clock: float, row: int, pose: int) -> int:
	if pose != 1:
		return 0
	var period: float = 3.7 if row == 0 else 2.9
	var phase: float = fposmod(clock + (1.2 if row == 0 else .35), period)
	if phase < .045 or (phase >= .115 and phase < .17):
		return 1
	if phase < .115:
		return 2
	return 0

# Each cell is a separately illustrated pose, not a warped portrait.
# Idle holds a relaxed expression, with a brief blink. Celebrations play
# once on a match and repeat on the results screen.
func illustrated_frame(age: float, row: int, celebration: bool, repeat: bool = false) -> int:
	if celebration:
		var t: float = fposmod(age, 1.65) if repeat else age
		if t < .12:
			return 0
		if t < .25:
			return 1
		if t < .40:
			return 2
		if t < .72:
			return 3
		if t < .96:
			return 4
		return 5
	var period: float = 3.4 if row == 0 else 2.8
	var t: float = fposmod(age + float(row) * .6, period)
	if t < period - .64:
		return 0
	if t < period - .48:
		return 1
	if t < period - .38:
		return 2
	if t < period - .28:
		return 3
	if t < period - .18:
		return 4
	return 5

# Art is loaded once. Missing or malformed sheets retain the last playable
# visual; they are not counted as completed animation sequences.
func load_mascot_action_art() -> void:
	mascot_action_art.clear()
	for action in MASCOT_ACTIONS:
		var path: String = "res://art/mascot-%s.webp" % action
		if ResourceLoader.exists(path):
			var texture: Texture2D = load(path) as Texture2D
			if texture != null and texture.get_size() == Vector2(480, 100):
				mascot_action_art[action] = texture
			else:
				push_warning("Invalid mascot action atlas: " + path)


	# Rebuild the close-up aim/fire art from the approved full portraits.
	# This changes the actual frame pixels, not the displayed sprite scale.
	for action in ["aim", "fire"]:
		if mascot_action_art.has(action):
			var corrected: ImageTexture = make_proportioned_action_art(mascot_action_art[action] as Texture2D)
			if corrected != null:
				mascot_action_art[action] = corrected

func make_proportioned_action_art(action_art: Texture2D) -> ImageTexture:
	var idle: Image = MASCOT_FRAME_ATLAS.get_image()
	var action: Image = action_art.get_image()
	if idle == null or action == null:
		return null
	if idle.is_compressed() and idle.decompress() != OK:
		return null
	if action.is_compressed() and action.decompress() != OK:
		return null
	idle.convert(Image.FORMAT_RGBA8)
	action.convert(Image.FORMAT_RGBA8)
	var atlas: Image = Image.create(480, 100, false, Image.FORMAT_RGBA8)
	for row in range(2):
		# Per-character face landmarks in the two source illustrations.
		# Hair, goggles, horns, shoulders, wings and alpha silhouette stay idle-sized.
		var target: Rect2i = Rect2i(43, 12, 25, 29) if row == 0 else Rect2i(33, 13, 29, 27)
		var source: Rect2i = Rect2i(48, 14, 29, 35) if row == 0 else Rect2i(36, 16, 33, 32)
		var base: Image = idle.get_region(Rect2i(0, row * 100, 80, 50))
		for frame in range(6):
			var patch: Image = action.get_region(Rect2i(source.position + Vector2i(frame * 80, row * 50), source.size))
			patch.resize(target.size.x, target.size.y, Image.INTERPOLATE_BILINEAR)
			var composed: Image = base.duplicate() as Image
			for y in range(target.size.y):
				for x in range(target.size.x):
					var p: Vector2i = target.position + Vector2i(x, y)
					var original: Color = base.get_pixelv(p)
					var expression: Color = patch.get_pixel(x, y)
					# Feather the facial inset; never change the original silhouette.
					var u: float = (float(x) + .5) / float(target.size.x) * 2.0 - 1.0
					var v: float = (float(y) + .5) / float(target.size.y) * 2.0 - 1.0
					var weight: float = (1.0 - smoothstep(.55, 1.0, Vector2(u, v).length())) * expression.a
					if original.a > .85 and weight > .01:
						var mixed: Color = original.lerp(expression, weight)
						mixed.a = original.a
						composed.set_pixelv(p, mixed)
			atlas.blit_rect(composed, Rect2i(0, 0, 80, 50), Vector2i(frame * 80, row * 50))
	return ImageTexture.create_from_image(atlas)

func proportioned_action_art_ok() -> bool:
	var idle: Image = MASCOT_FRAME_ATLAS.get_image()
	if idle == null:
		return false
	if idle.is_compressed() and idle.decompress() != OK:
		return false
	for action in ["aim", "fire"]:
		var texture: Texture2D = mascot_texture(action)
		if texture == null:
			return false
		var art: Image = texture.get_image()
		if art == null:
			return false
		for row in range(2):
			for frame in range(6):
				var changed: int = 0
				for y in range(50):
					for x in range(80):
						var base: Color = idle.get_pixel(x, row * 100 + y)
						var pixel: Color = art.get_pixel(frame * 80 + x, row * 50 + y)
						if absf(base.a - pixel.a) > .005:
							return false
						if base.a > .85 and (absf(base.r - pixel.r) + absf(base.g - pixel.g) + absf(base.b - pixel.b)) > .05:
							changed += 1
				if changed < 8:
					return false
				if mascot_registered.get(mascot_frame_key(action, row, frame)) != mascot_registered.get(mascot_frame_key("idle", row, 0)):
					return false
	return true


func mascot_action_for_pose(pose: int) -> String:
	if state == "clear":
		return "victory"
	if state == "lose":
		return "defeat"
	if pose == 1:
		return "fire" if flying else "aim"
	if pose == 3:
		return "miss"
	return ""

# Aim settles into a held anticipation pose with subtle illustrated movement;
# fire and miss play once; result sequences hold their final expression.
func mascot_action_frame(action: String, age: float) -> int:
	var t: float = maxf(0.0, age)
	if action == "aim":
		if t < .12:
			return 0
		if t < .24:
			return 1
		return 2 + mini(3, int(fposmod(t - .24, 1.2) / .30))
	var step: float = .07 if action == "fire" else (.10 if action == "miss" else .15)
	return mini(5, int(t / step))

# Measure visible artwork, not cell padding. Cache all registration at boot.
func mascot_frame_key(action: String, row: int, frame: int) -> String:
	return "%s:%d:%d" % [action, row, frame]

func mascot_source(action: String, row: int, frame: int) -> Rect2:
	var atlas_row: int = row
	if action == "idle" or action == "celebrate":
		atlas_row = row * 2 + (0 if action == "idle" else 1)
	return Rect2(Vector2(frame * 80, atlas_row * 50), Vector2(80, 50))

func mascot_texture(action: String) -> Texture2D:
	if action == "idle" or action == "celebrate":
		return MASCOT_FRAME_ATLAS
	return mascot_action_art.get(action) as Texture2D

func mascot_visible_bounds(img: Image, source: Rect2) -> Rect2:
	var x0: int = 80
	var y0: int = 50
	var x1: int = -1
	var y1: int = -1
	for y in range(50):
		for x in range(80):
			if img.get_pixel(int(source.position.x) + x, int(source.position.y) + y).a >= .22:
				x0 = mini(x0, x)
				y0 = mini(y0, y)
				x1 = maxi(x1, x)
				y1 = maxi(y1, y)
	if x1 < x0 or y1 < y0:
		return Rect2()
	return Rect2(x0, y0, x1 - x0 + 1, y1 - y0 + 1)

func register_mascot_frames() -> void:
	mascot_registered.clear()
	var bounds: Dictionary = {}
	for action in ["idle", "celebrate", "aim", "fire", "miss", "defeat"]:
		var texture: Texture2D = mascot_texture(action)
		if texture == null:
			continue
		var img: Image = texture.get_image()
		if img == null or img.is_empty():
			continue
		if img.is_compressed() and img.decompress() != OK:
			continue
		for row in range(2):
			for frame in range(6):
				var key: String = mascot_frame_key(action, row, frame)
				bounds[key] = mascot_visible_bounds(img, mascot_source(action, row, frame))
	for row in range(2):
		var reference: Rect2 = bounds.get(mascot_frame_key("idle", row, 0), Rect2())
		if not reference.has_area():
			continue
		var base_scale: float = 1.275
		var anchor_x: float = (reference.get_center().x - 40.0) * base_scale
		var anchor_y: float = (reference.end.y - 25.0) * base_scale
		for action in ["idle", "celebrate", "aim", "fire", "miss", "defeat"]:
			var heights: Array[float] = []
			for frame in range(6):
				var b: Rect2 = bounds.get(mascot_frame_key(action, row, frame), Rect2())
				if b.has_area():
					heights.append(b.size.y)
			if heights.is_empty():
				continue
			heights.sort()
			var typical: float = heights[int(heights.size() / 2.0)]
			for frame in range(6):
				var key: String = mascot_frame_key(action, row, frame)
				var b: Rect2 = bounds.get(key, Rect2())
				if not b.has_area():
					continue
				# Keep the approved idle frames unchanged, use their baseline as reference.
				if action in ["idle", "aim", "fire"]:
					mascot_registered[key] = Rect2(-51.0, -31.875, 102.0, 63.75)
					continue
				var target: float = reference.size.y * base_scale * clampf(b.size.y / typical, .93, 1.07)
				var scale_factor: float = minf(target / b.size.y, 100.0 / b.size.x)
				scale_factor = minf(scale_factor, (anchor_y + 33.0) / b.size.y)
				var left: float = anchor_x - b.get_center().x * scale_factor
				var top: float = anchor_y - b.end.y * scale_factor
				left += clampf(left + b.position.x * scale_factor, -53.0, 53.0 - b.size.x * scale_factor) - (left + b.position.x * scale_factor)
				mascot_registered[key] = Rect2(Vector2(left, top), Vector2(80, 50) * scale_factor)

func draw_registered_mascot(p: Vector2, row: int, action: String, frame: int, display_scale: float = 1.0, opacity: float = 1.0) -> bool:
	var art: Texture2D = mascot_texture(action)
	if art == null:
		return false
	var dest: Rect2 = mascot_registered.get(mascot_frame_key(action, row, frame), Rect2(-51.0, -31.875, 102.0, 63.75))
	dest = Rect2(dest.position * display_scale, dest.size * display_scale)
	draw_set_transform(p, 0.0, Vector2(-1.0 if row == 1 else 1.0, 1.0))
	draw_texture_rect_region(art, dest, mascot_source(action, row, frame), Color(1.0, 1.0, 1.0, opacity), false, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	return true

func update_mascot_display(row: int, delta: float) -> void:
	var action: String = mascot_action_name[row]
	if action == "victory" or mascot_visual_pose[row] == 2:
		action = "celebrate"
	elif action.is_empty():
		action = "idle"
	var previous_action: String = str(mascot_display[row].get("action", ""))
	if action != previous_action:
		mascot_previous[row] = mascot_display[row].duplicate()
		mascot_transition_age[row] = 0.0 if not mascot_previous[row].is_empty() else MASCOT_TRANSITION
		if action == "idle":
			mascot_idle_age[row] = 0.0
	else:
		mascot_transition_age[row] = minf(MASCOT_TRANSITION, mascot_transition_age[row] + delta)
		if action == "idle":
			mascot_idle_age[row] += delta
	var frame: int = 0
	if action == "idle":
		frame = illustrated_frame(mascot_idle_age[row], row, false)
	elif action == "celebrate":
		var age: float = mascot_pose_age[row]
		if state == "play":
			age = maxf(0.0, mascot_reaction_duration - mascot_reaction_time - (.10 if row == 0 else 0.0))
		frame = illustrated_frame(age, row, true, state == "clear")
	else:
		frame = mascot_action_frame(action, mascot_action_age[row])
	mascot_display[row] = {"action": action, "frame": frame}

func draw_mascot_display(p: Vector2, row: int) -> bool:
	var current: Dictionary = mascot_display[row]
	if current.is_empty():
		return draw_registered_mascot(p, row, "idle", 0)
	var action: String = str(current["action"])
	if mascot_texture(action) == null:
		return false
	var previous: Dictionary = mascot_previous[row]
	var t: float = smoothstep(0.0, MASCOT_TRANSITION, mascot_transition_age[row])
	if t < 1.0 and not previous.is_empty():
		draw_registered_mascot(p, row, str(previous["action"]), int(previous["frame"]), 1.0, 1.0 - t)
		return draw_registered_mascot(p, row, action, int(current["frame"]), 1.0, t)
	return draw_registered_mascot(p, row, action, int(current["frame"]))

func draw_mascot_action(p: Vector2, row: int, action: String, age: float, display_scale: float = 1.0) -> bool:
	return draw_registered_mascot(p, row, action, mascot_action_frame(action, age), display_scale)

func draw_illustrated_mascot(p: Vector2, row: int, frame: int, celebration: bool, display_scale: float = 1.0) -> void:
	draw_registered_mascot(p, row, "celebrate" if celebration else "idle", frame, display_scale)

func draw_mascot(p: Vector2, row: int) -> void:
	var pose: int = mascot_visual_pose[row]
	var position: Vector2 = p + mascot_offsets[row]
	var dims := Vector2(102, 63.75)
	var atlas_size: Vector2 = MASCOT_ATLAS.get_size()
	var cell_size := atlas_size / Vector2(4, 2)
	var source := Rect2(Vector2(float(pose), float(row)) * cell_size, cell_size)
	var border_color := Color("#b57945") if row == 0 else Color("#8355b2")
	# Keep the frame stationary; only the character art moves.
	arcade_panel(Rect2(p - Vector2(59, 37), Vector2(118, 74)), Color("#21182f"), border_color)
	if draw_mascot_display(p, row):
		return
	if pose == 0 or pose == 2:
		var celebration: bool = pose == 2
		var age: float = mascot_pose_age[row] if celebration else mascot_clock
		# Flint starts first; Lira follows a beat later. Idle timing is unchanged.
		if celebration and state == "play":
			age = maxf(0.0, mascot_reaction_duration - mascot_reaction_time - (.10 if row == 0 else 0.0))
		var illustrated: int = illustrated_frame(age, row, celebration, state == "clear")
		draw_illustrated_mascot(p, row, illustrated, celebration)
		return
	# Focus and defeat retain the existing art pending their illustrated sequences.
	var shape: Vector2 = mascot_scales[row]
	# Flint always faces inward on the right, including during celebrations.
	if row == 1:
		shape.x *= -1.0
	draw_set_transform(position, mascot_tilts[row], shape)
	var frame: int = mini(MASCOT_MOTION_FRAMES - 1, int(mascot_motion_phase[row] * float(MASCOT_MOTION_FRAMES)))
	var mesh_index: int = (row * 4 + pose) * MASCOT_MOTION_FRAMES + frame
	var blink: int = mascot_blink_stage(mascot_clock, row, pose)
	var art: Texture2D = MASCOT_ATLAS
	if blink < mascot_blink_textures.size():
		art = mascot_blink_textures[blink]
	if mesh_index < mascot_meshes.size() and mascot_meshes[mesh_index].get_surface_count() > 0:
		draw_mesh(mascot_meshes[mesh_index], art)
	else:
		draw_texture_rect_region(art, Rect2(-dims * .5, dims), source, Color.WHITE, false, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if pose == 2:
		var t: float = mascot_clock + float(row) * .62
		var glow := Color("#ffdf7c")
		glow.a = .65 + .25 * sin(t * 7.0)
		sparkle(p + Vector2(-49, -26), 4.0, glow)
		sparkle(p + Vector2(49, -25), 3.0, glow)

# Presentation clocks are cosmetic only: no input lock, board mutation or RNG.
func update_presentation(delta: float) -> void:
	if presentation_state != state:
		presentation_state = state
		result_age = 0.0
	if state != "play":
		result_age += delta
	elif not start_pending:
		intro_age = minf(2.0, intro_age + delta)

func centered_label(x: float, y: float, value: String, size: int, tint: Color) -> void:
	var font: Font = ThemeDB.fallback_font
	var w: float = font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	label_at(Vector2(x - w * .5, y), value, size, tint)

# Reuse the approved, already animated art inside the result card.
func result_mascot(p: Vector2, row: int, won: bool) -> void:
	var action: String = "victory" if won else "defeat"
	if draw_mascot_action(p, row, action, maxf(0.0, result_age - float(row) * .14), .90):
		return
	if won:
		var elapsed: float = maxf(0.0, result_age - float(row) * .14)
		draw_illustrated_mascot(p, row, illustrated_frame(elapsed, row, true, true), true, .90)
		return
	var pose: int = 3
	var age: float = maxf(0.0, result_age - float(row) * .14)
	var hop: float = absf(sin(age * (7.0 if row == 0 else 10.0))) * 7.0 * maxf(.25, 1.0 - age * .25) if won else 0.0
	var scale_amount: float = .90 + .05 * sin(age * 5.0) if won else .87
	var shape := Vector2(scale_amount * (-1.0 if row == 1 else 1.0), scale_amount)
	var dims := Vector2(102, 63.75)
	var cell_size: Vector2 = MASCOT_ATLAS.get_size() / Vector2(4, 2)
	var source := Rect2(Vector2(float(pose), float(row)) * cell_size, cell_size)
	var frame: int = mini(MASCOT_MOTION_FRAMES - 1, int(mascot_motion_phase[row] * float(MASCOT_MOTION_FRAMES)))
	var mesh_index: int = (row * 4 + pose) * MASCOT_MOTION_FRAMES + frame
	draw_set_transform(p + Vector2(0, -hop), sin(age * 5.0) * .04 if won else 0.0, shape)
	if mesh_index < mascot_meshes.size() and mascot_meshes[mesh_index].get_surface_count() > 0:
		draw_mesh(mascot_meshes[mesh_index], MASCOT_ATLAS)
	else:
		draw_texture_rect_region(MASCOT_ATLAS, Rect2(-dims * .5, dims), source, Color.WHITE, false, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func draw_result_card() -> void:
	var won: bool = state == "clear"
	var gold := Color("#ffc75a")
	var tint := gold if won else Color("#e19ac8")
	var age: float = result_age
	# A deterministic, bounded shower of sparks behind the card.
	if won:
		for i in range(44):
			var phase: float = float(i) / 44.0
			var life: float = fposmod(age * .53 + phase, 1.0)
			var p := Vector2(160.0 + float((i * 71) % 320) + sin(life * 5.0 + float(i)) * 7.0, 38.0 + life * 257.0)
			var c: Color = piece_tint(i % COLORS.size()).lightened(.4)
			c.a = sin(life * PI) * .85
			sparkle(p, 2.0 + float(i % 3) * 1.2, c)
	arcade_panel(Rect2(155, 91, 330, 177), Color("#2b204d"), tint)
	centered_label(320, 121, "STAGE CLEAR!" if won else "GAME OVER", 23, tint)
	result_mascot(Vector2(215, 171), 0, won)
	result_mascot(Vector2(425, 171), 1, won)
	centered_label(320, 153, "TOTAL SCORE", 10, Color("#ded0ff"))
	centered_label(320, 178, str(score), 21, Color("#fff5cf"))
	if won:
		centered_label(320, 198, "STAGE BONUS +%d" % (100 * level), 11, gold)
		centered_label(320, 220, "NEXT: " + STAGE_NAMES[level % STAGE_NAMES.size()], 13, Color("#d6f6ff"))
	else:
		centered_label(320, 215, "STAGE %02d" % level, 13, Color("#ded0ff"))
	arcade_panel(Rect2(226, 231, 188, 29), Color("#235e76") if won else Color("#493257"), tint)
	centered_label(320, 251, "TAP TO CONTINUE" if won else "TAP TO RETRY", 14, Color("#fff6e0"))

func draw_stage_intro() -> void:
	if start_pending or timer_started or state != "play" or intro_age >= 1.8:
		return
	# Keep the board and touch controls usable even during the title reveal.
	var opacity: float = clampf((1.8 - intro_age) * 3.0, 0.0, 1.0)
	var tint: Color = stage_color(3)
	tint.a = opacity
	var fill := Color("#1c1733")
	fill.a = opacity * .86
	var rect := Rect2(182, 220, 276, 45)
	draw_rect(rect, fill)
	draw_rect(rect, tint, false, 1.5)
	centered_label(320, 235, "STAGE %02d" % level, 10, tint)
	centered_label(320, 254, STAGE_NAMES[(level - 1) % STAGE_NAMES.size()], 17, tint)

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
			var fade: float = maxf(.30, 1.0 - float(i) * .009)
			draw_circle(p, 5.0, Color(0.18, 0.66, 1.0, .10 * fade))
			draw_circle(p, 3.2, Color(0.35, 0.80, 1.0, .28 * fade))
			draw_circle(p, 1.65, Color(0.83, 0.97, 1.0, .96 * fade))

# Articulated wooden bow: the string and limbs flex independently.
func draw_bow() -> void:
	var side := Vector2(-aim.y, aim.x)
	var grip: Vector2 = LAUNCH + aim * 3.0
	var bend: float = bow_draw * 7.0
	var tip_l: Vector2 = grip - side * (43.0 - bow_draw * 3.0) - aim * (19.0 + bend)
	var tip_r: Vector2 = grip + side * (43.0 - bow_draw * 3.0) - aim * (19.0 + bend)
	var limbs := PackedVector2Array()
	for i in range(25):
		var t: float = float(i) / 12.0 - 1.0
		var a: float = absf(t)
		limbs.append(grip + side * t * (43.0 - bow_draw * 3.0) + aim * (4.0 * sin(a * PI) - (19.0 + bend) * pow(a, 1.7)))
	var nock: Vector2 = LAUNCH - aim * (bow_draw * 9.0 + 3.0)
	draw_polyline(PackedVector2Array([tip_l, nock, tip_r]), Color("#343044"), 2.8, true)
	draw_polyline(PackedVector2Array([tip_l, nock, tip_r]), Color("#e5e3d7"), 1.25, true)
	draw_polyline(limbs, Color("#281827"), 13.0, true)
	draw_polyline(limbs, Color("#8c4c22"), 10.0, true)
	draw_polyline(limbs, Color("#d8882e"), 7.8, true)
	draw_polyline(limbs, Color("#ffca65"), 3.8, true)
	draw_polyline(limbs, Color("#ffe6a1"), 1.0, true)
	for k in [4, 7, 17, 20]:
		var jewel: Vector2 = limbs[k]
		draw_circle(jewel, 4.0, Color("#69351e"))
		draw_circle(jewel, 2.5, Color("#ffc56b"))
		draw_circle(jewel - Vector2(0.6, 0.8), 1.0, Color("#fff1b8"))
	draw_line(grip - side * 5.0, grip + side * 5.0, Color("#59403a"), 6.5, true)
	for i in range(-2, 3):
		var p: Vector2 = grip + side * float(i) * 2.0
		draw_line(p - aim * 2.5, p + aim * 2.5, Color("#d0a26c"), 1.0, true)
	for tip in [tip_l, tip_r]:
		draw_circle(tip, 5.0, Color("#64381f"))
		draw_circle(tip, 3.6, Color("#f3bc5d"))
		draw_circle(tip - Vector2(1, 1), 1.2, Color("#fff1b8"))
	if not flying:
		var projectile: Vector2 = LAUNCH - aim * (bow_draw * 9.0)
		draw_line(nock - aim * 3.0, projectile + aim * 13.0, Color("#d7b37b"), 2.0, true)
		draw_circle(projectile, R + 5, Color(0.25, 0.72, 1.0, .14))
		draw_circle(projectile, R + 2, Color("#593621"))
		draw_arc(projectile, R + 1.5, 0, TAU, 36, Color("#ffcc69"), 2.4, true)
		bubble(projectile, loaded)

func _draw() -> void:
	draw_rect(Rect2(0, 0, 640, 360), BG)
	if arcade_backdrop != null:
		draw_texture_rect(arcade_backdrop, Rect2(0, 0, 640, 360), false)
	var gold := Color("#ffc75a")
	var cyan := Color("#48d9e8")
	var violet := Color("#a277f0")
	var edge: Color = stage_color(3)
	# Cabinet fascia: layered metallic trims and decorative circuits.
	arcade_panel(Rect2(5, 28, 137, 325), Color("#20284e"), edge)
	arcade_panel(Rect2(498, 28, 137, 325), Color("#20284e"), edge)
	for j in range(5):
		var rad: float = 24.0 + float(j) * 14.0
		draw_arc(Vector2(72, 182), rad, -PI * .82, PI * .82, 32, Color("#3b467a"), 1.0, true)
		draw_arc(Vector2(568, 182), rad, PI * .18, PI * 1.82, 32, Color("#3b467a"), 1.0, true)
	for j in range(8):
		var y: float = 44.0 + float(j) * 42.0
		sparkle(Vector2(15.0 + float(j % 2) * 6.0, y), 3.5, gold)
		sparkle(Vector2(625.0 - float(j % 2) * 6.0, y), 3.5, gold)
	arcade_panel(Rect2(142, 26, 356, 279), stage_color(0), edge)
	if arcade_backdrop != null:
		draw_texture_rect(arcade_backdrop, Rect2(151, 35, 338, 266), false)
	stage_landscape()
	cavern_art()
	for j in range(3):
		draw_line(Vector2(146 + j * 2, 35), Vector2(146 + j * 2, 294), edge.darkened(float(j) * .15), 1)
		draw_line(Vector2(494 - j * 2, 35), Vector2(494 - j * 2, 294), edge.darkened(float(j) * .15), 1)
	var urgent: bool = timer_started and countdown <= 3.0
	var ceiling_color: Color = Color("#ff6074") if urgent or ceiling_flash > 0.0 else edge
	draw_rect(Rect2(LEFT, 29, RIGHT - LEFT, TOP - R - 29), ceiling_color.darkened(.55))
	draw_line(Vector2(LEFT, TOP - R), Vector2(RIGHT, TOP - R), ceiling_color, 3.0)
	draw_line(Vector2(LEFT, LIMIT), Vector2(RIGHT, LIMIT), Color("#ff557b99"), 1.5)
	for x in [LEFT, RIGHT]:
		draw_circle(Vector2(x, LIMIT), 5, gold.darkened(.55))
		draw_circle(Vector2(x, LIMIT), 3, Color("#ff7694"))
	# Arcade marquee and compact, high contrast touch HUD.
	arcade_panel(Rect2(146, 1, 348, 26), Color("#36234e"), gold)
	label_at(Vector2(168, 20), "BUBBLE FORGE", 21, gold)
	label_at(Vector2(402, 19), "STAGE %02d" % level, 12, Color("#fff1bd"))
	label_at(Vector2(156, 316), STAGE_NAMES[(level - 1) % STAGE_NAMES.size()], 10, Color("#fff1bd"))
	label_at(Vector2(20, 19), "1P", 18, Color("#ff789a"))
	label_at(Vector2(56, 19), "%07d" % score, 17, cyan)
	arcade_panel(Rect2(23, 48, 101, 68), Color("#17213f"), violet)
	label_at(Vector2(34, 68), "SCORE", 13, Color("#e0b8ff"))
	label_at(Vector2(32, 94), str(score), 22, Color("#fff5cf"))
	arcade_panel(Rect2(23, 125, 101, 54), Color("#17213f"), gold)
	label_at(Vector2(34, 144), "ROUND", 12, gold)
	label_at(Vector2(34, 166), "%02d" % level, 20, Color("#fff5cf"))
	label_at(Vector2(24, 205), "NEW ROW", 13, cyan)
	var timer_color: Color = Color("#ff557b") if urgent else gold
	label_at(Vector2(33, 231), "%02ds" % ceili(countdown), 23, timer_color)
	draw_rect(Rect2(23, 240, 102, 8), Color("#090f2b"))
	draw_rect(Rect2(25, 242, 98 * clampf(countdown / interval(), 0.0, 1.0), 4), timer_color)
	draw_mascot(Vector2(74, 300), 0)
	label_at(Vector2(25, 345), "AIM / RELEASE", 11, Color("#fff3bb"))
	for cell in board:
		bubble(center(cell), int(board[cell]))
	# Mask incoming row above the ceiling without hiding the marquee.
	draw_rect(Rect2(LEFT, 27, RIGHT - LEFT, 8), ceiling_color.darkened(.55))
	draw_line(Vector2(LEFT, 35), Vector2(RIGHT, 35), ceiling_color, 2.0)
	# Raised launcher plinth with a glowing central jewel.
	arcade_panel(Rect2(257, 343, 126, 15), Color("#283758"), gold)
	draw_arc(Vector2(320, 334), 27, PI, TAU, 26, gold.darkened(.40), 5, true)
	draw_arc(Vector2(320, 334), 25, PI, TAU, 26, gold, 2, true)
	if state == "play":
		if not flying:
			draw_guide()
		draw_bow()
		if flying:
			# Short luminous wake, purely visual and bounded to the playfield.
			var trail_color: Color = piece_tint(loaded).lightened(.4)
			var back: Vector2 = -shot_vel.normalized()
			for j in range(5, 0, -1):
				var q: Vector2 = shot_pos + back * float(j) * 4.2
				if q.x > LEFT + 2.0 and q.x < RIGHT - 2.0 and q.y > TOP and q.y < LAUNCH.y:
					trail_color.a = .27 * (1.0 - float(j) / 6.0)
					draw_circle(q, 5.0 - float(j) * .65, trail_color)
			bubble(shot_pos, loaded)
	arcade_panel(Rect2(517, 48, 97, 68), Color("#171b3b"), gold)
	label_at(Vector2(546, 67), "NEXT", 13, gold)
	draw_circle(Vector2(565, 91), 21, Color("#73503e"))
	draw_circle(Vector2(565, 91), 19, Color("#17132d"))
	bubble(Vector2(565, 91), next_color, 16)
	draw_mascot(Vector2(565, 151), 1)
	if urgent:
		label_at(Vector2(526, 228), "HURRY!", 19, Color("#ff6480"))
	arcade_panel(Rect2(507, 240, 118, 32), Color("#3b2865"), violet)
	label_at(Vector2(519, 261), "SOUND OFF" if muted else "SOUND ON", 13)
	arcade_panel(Rect2(507, 280, 118, 68), Color("#23466b"), cyan)
	label_at(Vector2(539, 310), "SWAP", 17, Color("#fff0b8"))
	label_at(Vector2(520, 330), "Current / next", 11)
	if notice_time > 0 and (state == "play" or not drop_notice.is_empty()):
		label_at(Vector2(508, 195), notice, 12, gold)
		if not drop_notice.is_empty():
			label_at(Vector2(508, 211), drop_notice, 12, Color("#a6ff83"))
	for b in burst:
		var tint: Color = b["c"]
		tint.a = clampf(float(b["t"]) / 0.48, 0, 1)
		var p: Vector2 = b["p"]
		var size: float = 4.8 * tint.a
		sparkle(p, size, tint.lightened(.35))
		var core := Color("#fff7d9")
		core.a = tint.a
		draw_circle(p, size * .24, core)
	for ring in rings:
		var tint: Color = ring["c"]
		var life: float = clampf(float(ring["t"]) / 0.38, 0.0, 1.0)
		tint.a = life * 0.85
		var p: Vector2 = ring["p"]
		var rad: float = lerpf(float(ring["size"]), 5.0, life)
		draw_arc(p, rad, 0, TAU, 24, tint, 2.0, true)
		for j in range(4):
			var q: Vector2 = p + Vector2.from_angle(float(j) * PI / 2.0 + .4) * rad
			sparkle(q, 5.0 * life, tint)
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
		label_at(p, fx["text"], 19, tint.lightened(.25))
	draw_stage_intro()
	if start_pending:
		arcade_panel(Rect2(155, 89, 330, 170), Color("#2b204d"), gold)
		sparkle(Vector2(184, 119), 13, cyan)
		sparkle(Vector2(457, 119), 13, cyan)
		label_at(Vector2(223, 128), "BUBBLE FORGE", 24, gold)
		arcade_panel(Rect2(214, 143, 212, 39), Color("#235e76"), cyan)
		label_at(Vector2(248, 169), "TAP TO PLAY", 21)
		label_at(Vector2(190, 208), "Tap to enable arcade sound", 16)
		label_at(Vector2(204, 233), "Match 3 or more bubbles", 14, Color("#ded0ff"))
	elif state != "play" and falling_bubbles.is_empty():
		draw_result_card()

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
	success = success and MASCOT_ATLAS.get_size() == Vector2(320, 100)
	success = success and MASCOT_FRAME_ATLAS.get_size() == Vector2(480, 200)
	success = success and illustrated_frame(0.0, 0, true) == 0 and illustrated_frame(.5, 1, true) == 3
	success = success and illustrated_frame(2.0, 0, true) == 5 and illustrated_frame(1.7, 1, true, true) == 0
	success = success and illustrated_frame(0.0, 0, false) == 0 and illustrated_frame(3.09, 0, false) == 3
	success = success and mascot_meshes.size() == 8 * MASCOT_MOTION_FRAMES
	success = success and mascot_blink_textures.size() == 3
	success = success and mascot_blink_stage(2.50, 0, 1) == 1 and mascot_blink_stage(2.57, 0, 1) == 2
	success = success and mascot_blink_stage(2.57, 1, 1) != mascot_blink_stage(2.57, 0, 1)
	success = success and mascot_blink_stage(2.57, 0, 2) == 0
	for art in mascot_blink_textures:
		success = success and art.get_size() == MASCOT_ATLAS.get_size()
	if mascot_meshes.size() == 8 * MASCOT_MOTION_FRAMES:
		for mesh in mascot_meshes:
			success = success and mesh.get_surface_count() == 1
		if success:
			var still: Array = mascot_meshes[0].surface_get_arrays(0)
			var moving: Array = mascot_meshes[4].surface_get_arrays(0)
			success = success and still[Mesh.ARRAY_VERTEX] != moving[Mesh.ARRAY_VERTEX]
	success = success and mascot_pose() == 0
	success = success and falling_bubbles.size() == 1 and burst.size() == 3 * POP_PARTICLES and drop_notice == "DROP +20"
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
	success = success and score == 70 and board.size() == 2 and board.has(Vector2i(8, 1)) and falling_bubbles.size() == 2 and burst.size() == 3 * POP_PARTICLES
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
	_physics_process(0.08)
	success = success and bow_draw > 0.0 and bow_draw < 1.0
	_physics_process(0.13)
	success = success and is_equal_approx(bow_draw, 1.0)
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.pressed = false
	up.position = down.position
	_input(up)
	success = success and flying and shots_fired == 1
	_physics_process(0.05)
	success = success and is_zero_approx(bow_draw)
	for frame in range(180):
		_physics_process(1.0 / 60.0)
		if not flying:
			break
	success = success and not flying and state == "clear" and score == 130 and mascot_pose() == 2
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
	success = success and state == "lose" and mascot_pose() == 3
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
	success = success and draw_sample.get_length() > 0.02 and draw_sample.get_length() <= 1.41
	var release_sample: AudioStreamWAV = sounds["shoot"][0]
	success = success and release_sample.get_length() > 0.02 and release_sample.get_length() <= 0.66 and voice_keys.count("shoot") == 2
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
	# Verify all required action artwork is present and actually loaded.
	var action_art_ok: bool = mascot_action_art.size() == MASCOT_ACTIONS.size()
	for action in MASCOT_ACTIONS:
		action_art_ok = action_art_ok and mascot_action_art.has(action)
	print("BUBBLE_FORGE_ACTION_ART_TEST: ", "PASS" if action_art_ok else "FAIL")
	success = success and action_art_ok
	var registration_ok: bool = mascot_registered.size() == 72
	for key in mascot_registered:
		var rect: Rect2 = mascot_registered[key]
		registration_ok = registration_ok and rect.has_area() and is_equal_approx(rect.size.x / rect.size.y, 1.6)
	print("BUBBLE_FORGE_REGISTRATION_TEST: ", "PASS" if registration_ok else "FAIL")
	success = success and registration_ok
	var proportions_ok: bool = proportioned_action_art_ok()
	print("BUBBLE_FORGE_PROPORTIONS_TEST: ", "PASS" if proportions_ok else "FAIL")
	success = success and proportions_ok
	# Verify action frame timing independently of artwork.
	success = success and mascot_action_frame("aim", 0.0) == 0 and mascot_action_frame("aim", .18) == 1 and mascot_action_frame("aim", .30) == 2
	success = success and mascot_action_frame("fire", .15) == 2 and mascot_action_frame("fire", 2.0) == 5
	success = success and mascot_action_frame("miss", .25) == 2 and mascot_action_frame("defeat", 2.0) == 5
	# Character performance is independent of the board and score.
	start_level()
	aiming = true
	update_mascots(.01)
	success = success and mascot_action_name[0] == "aim" and mascot_action_name[1] == "aim"
	aiming = false
	flying = true
	update_mascots(.01)
	success = success and mascot_action_name[0] == "fire" and mascot_action_name[1] == "fire" and is_zero_approx(mascot_action_age[0])
	success = success and mascot_previous[0].get("action") == "aim" and mascot_display[0].get("action") == "fire"
	success = success and is_zero_approx(mascot_transition_age[0])
	update_mascots(.10)
	success = success and is_equal_approx(mascot_transition_age[0], MASCOT_TRANSITION)
	flying = false
	start_level()
	var untouched_board: Dictionary = board.duplicate()
	var untouched_score: int = score
	mascot_match = 3
	mascot_reaction_duration = 1.18
	mascot_reaction_time = 1.18
	# Both characters now play illustrated celebrations on every match.
	var cheer_ok: bool = mascot_character_pose(0) == 2 and mascot_character_pose(1) == 2
	update_mascots(.2)
	cheer_ok = cheer_ok and mascot_visual_pose[0] == 2 and mascot_visual_pose[1] == 2
	# Starting the next aim must not interrupt the celebration or lock input.
	aiming = true
	update_mascots(.1)
	cheer_ok = cheer_ok and aiming and mascot_visual_pose[0] == 2 and mascot_visual_pose[1] == 2
	# When the celebration expires, both return to the current aiming pose.
	update_mascots(1.18)
	cheer_ok = cheer_ok and mascot_visual_pose[0] == 1 and mascot_visual_pose[1] == 1
	aiming = false
	update_mascots(.01)
	cheer_ok = cheer_ok and mascot_visual_pose[0] == 0 and mascot_visual_pose[1] == 0
	print("BUBBLE_FORGE_CHEER_TEST: ", "PASS" if cheer_ok else "FAIL")
	success = success and cheer_ok
	mascot_match = 0
	mascot_reaction_duration = .65
	mascot_reaction_time = .15
	success = success and mascot_character_pose(0) == 0 and mascot_character_pose(1) == 3
	ceiling_flash = .45
	success = success and mascot_character_pose(0) == 1 and mascot_character_pose(1) == 1
	update_mascots(.1)
	success = success and board == untouched_board and score == untouched_score
	success = success and mascot_motion_phase[0] >= 0.0 and mascot_motion_phase[0] < 1.0
	# Result presentation must never advance a level or award extra points.
	start_level()
	var before_level: int = level
	var before_score: int = score
	state = "clear"
	update_presentation(.25)
	success = success and is_equal_approx(result_age, .25) and level == before_level and score == before_score
	update_presentation(.5)
	success = success and is_equal_approx(result_age, .75)
	press(Vector2(320, 245))
	success = success and level == before_level + 1 and state == "play" and is_zero_approx(result_age)
	update_presentation(.5)
	success = success and is_equal_approx(intro_age, .5) and not timer_started
	state = "lose"
	update_presentation(.1)
	success = success and is_equal_approx(result_age, .1)
	press(Vector2(320, 245))
	success = success and state == "play" and level == 1 and score == 0
	print("BUBBLE_FORGE_TOUCH_TEST: ", "PASS" if success else "FAIL")
	print("BUBBLE_FORGE_SELF_TEST: ", "PASS" if success else "FAIL")
	get_tree().quit(0 if success else 1)
