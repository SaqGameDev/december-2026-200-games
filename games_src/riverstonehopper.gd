# River Stone Hopper — cross eight rivers stone by stone.
# Twist: every stone starts sinking the moment you land on it, so
# there is no safe place to stop and plan — cracked stones sink
# twice as fast, the current drags the stone you stand on
# downstream, and frog stones are super-bounce pads: land on the
# frog and it launches you across the wide gaps. Reach the far
# bank flag with three hearts intact.
extends "res://scripts/core.gd"

const GRAV := 1900.0
const RUN_SPEED := 345.0
const JUMP_VY := -885.0
const FROG_VY := -1275.0
const WATER_Y := 604.0

# Hand-built crossings. stones are [x, top, width, kind]:
# 0 = grassy bank (stable), 1 = sinking stone, 2 = frog stone,
# 3 = cracked stone (sinks fast), 4 = driftwood log (stable
# checkpoint). flies are [x, y] dragonfly centres, goal is the
# flag x on the far bank.
const LEVELS: Array = [
	{ # 1 — first crossing: gentle gaps, one frog, one log
		"goal": 3220.0,
		"stones": [[40, 520, 380, 0], [540, 520, 170, 1], [830, 480, 160, 1],
			[1110, 520, 170, 2], [1540, 500, 170, 1], [1830, 460, 150, 1],
			[2090, 520, 190, 4], [2400, 480, 160, 1], [2680, 520, 170, 1],
			[2970, 520, 420, 0]],
		"flies": [[480, 430], [770, 410], [1040, 430], [1400, 380],
			[1770, 400], [2020, 430], [2330, 410], [2610, 430], [2900, 430]],
	},
	{ # 2 — cracked stones join in, current picks up
		"goal": 3360.0,
		"stones": [[40, 500, 360, 0], [520, 500, 160, 1], [800, 460, 150, 3],
			[1070, 500, 160, 1], [1350, 460, 170, 2], [1780, 480, 160, 1],
			[2060, 440, 150, 1], [2330, 500, 190, 4], [2640, 460, 150, 3],
			[2910, 500, 160, 1], [3110, 500, 420, 0]],
		"flies": [[460, 420], [740, 400], [1010, 420], [1290, 390],
			[1640, 360], [2000, 400], [2260, 420], [2570, 390],
			[2850, 420], [3040, 420]],
	},
	{ # 3 — two frogs, higher stones, longer hops
		"goal": 3520.0,
		"stones": [[40, 530, 350, 0], [510, 490, 155, 1], [785, 450, 150, 1],
			[1055, 490, 165, 2], [1480, 470, 155, 3], [1755, 430, 150, 1],
			[2025, 490, 185, 4], [2330, 450, 155, 1], [2605, 490, 165, 2],
			[3030, 500, 160, 1], [3270, 520, 420, 0]],
		"flies": [[450, 430], [725, 400], [990, 420], [1340, 350],
			[1690, 390], [1960, 420], [2265, 400], [2540, 420],
			[2890, 370], [3200, 440]],
	},
	{ # 4 — narrow stones and a cracked run before the log
		"goal": 3520.0,
		"stones": [[40, 500, 340, 0], [500, 470, 145, 1], [765, 510, 145, 3],
			[1030, 470, 145, 3], [1295, 510, 160, 2], [1715, 490, 150, 1],
			[1985, 450, 145, 1], [2250, 510, 185, 4], [2555, 470, 145, 3],
			[2820, 510, 150, 1], [3090, 520, 150, 1], [3270, 520, 420, 0]],
		"flies": [[440, 420], [705, 430], [970, 410], [1230, 430],
			[1580, 380], [1920, 400], [2185, 430], [2490, 410],
			[2755, 430], [3020, 440]],
	},
	{ # 5 — the wide water: frog gaps back to back
		"goal": 3680.0,
		"stones": [[40, 520, 340, 0], [500, 500, 155, 1], [775, 460, 165, 2],
			[1200, 480, 155, 1], [1475, 440, 150, 3], [1745, 500, 185, 4],
			[2050, 460, 165, 2], [2475, 480, 155, 1], [2750, 440, 150, 1],
			[3020, 500, 155, 3], [3295, 520, 150, 1], [3430, 520, 420, 0]],
		"flies": [[440, 440], [710, 410], [1060, 360], [1410, 400],
			[1680, 430], [1985, 410], [2330, 360], [2685, 400],
			[2955, 430], [3230, 450]],
	},
	{ # 6 — high stones, fast current, cracked landings
		"goal": 3680.0,
		"stones": [[40, 490, 340, 0], [500, 450, 150, 1], [770, 490, 145, 3],
			[1035, 450, 160, 2], [1455, 470, 150, 1], [1725, 430, 145, 3],
			[1990, 490, 185, 4], [2295, 450, 150, 1], [2565, 490, 145, 3],
			[2830, 450, 160, 2], [3250, 490, 155, 1], [3430, 510, 420, 0]],
		"flies": [[440, 420], [705, 430], [970, 400], [1310, 350],
			[1660, 390], [1925, 420], [2230, 400], [2500, 430],
			[2765, 400], [3110, 370]],
	},
	{ # 7 — the teeth of the river: small stones, quick sinking
		"goal": 3840.0,
		"stones": [[40, 520, 330, 0], [490, 490, 140, 1], [750, 450, 140, 3],
			[1010, 490, 155, 2], [1425, 470, 140, 1], [1685, 430, 140, 3],
			[1945, 490, 180, 4], [2245, 450, 140, 1], [2505, 490, 140, 3],
			[2765, 450, 155, 2], [3180, 490, 145, 1], [3445, 520, 140, 1],
			[3590, 520, 420, 0]],
		"flies": [[430, 440], [685, 410], [945, 430], [1280, 360],
			[1620, 400], [1880, 430], [2180, 410], [2440, 430],
			[2700, 410], [3040, 370], [3375, 440]],
	},
	{ # 8 — the great crossing: everything at once
		"goal": 4000.0,
		"stones": [[40, 500, 330, 0], [490, 460, 145, 3], [755, 500, 150, 1],
			[1025, 460, 160, 2], [1445, 480, 145, 3], [1710, 440, 145, 1],
			[1975, 500, 180, 4], [2275, 460, 145, 3], [2540, 500, 155, 2],
			[2955, 480, 145, 1], [3220, 440, 140, 3], [3480, 500, 150, 1],
			[3750, 510, 420, 0]],
		"flies": [[430, 430], [690, 440], [960, 410], [1300, 360],
			[1645, 400], [1910, 430], [2210, 410], [2475, 430],
			[2810, 370], [3155, 410], [3415, 440], [3680, 450]],
	},
]

var stones: Array = []  # {x, home_x, y, w, kind, sink, state, drift, frog_t, seed}
var flies: Array = []   # {x, y, taken, phase}
var goal_x: float = 3220.0
var px: float = 190.0
var py: float = 520.0
var vx: float = 0.0
var vy: float = 0.0
var grounded: bool = true
var ground_stone: int = 0
var respawn_stone: int = 0
var furthest: int = 0
var run_left: bool = false
var run_right: bool = false
var jump_held: bool = false
var coyote: float = 0.0
var jump_buffer: float = 0.0
var face_dir: int = 1
var hearts: int = 3
var flies_got: int = 0
var cam: float = 0.0
var world_w: float = 3400.0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var run_phase: float = 0.0
var popup_side: int = 1
var bot_target: int = 1
var warned_stone: int = -1

func game_config() -> Dictionary:
	return {
		"title": "River Stone Hopper", "subtitle": "Stones sink. Frogs bounce.",
		"howto": "Cross each river to the far-bank flag, stone by stone.\n\nHold the arrow buttons to run, tap JUMP to leap (hold JUMP for a higher leap). You can also tap the upper screen to jump.\n\nMost stones start sinking the moment you land on them — the ring above shows how long you have, and cracked stones sink twice as fast. The current also drags a sinking stone downstream, so keep moving. Banks and driftwood logs stay put: logs are checkpoints where you can rest. Stones with a frog are bounce pads — land on the frog and it launches you across the wide gaps. Catch dragonflies for points. Falling in the river costs a heart; you have three.",
		"hint": "Stones sink — keep hopping!", "motif": "riverstone", "has_levels": true,
		"bg_top": Color(0.42, 0.74, 0.94), "bg_bot": Color(0.78, 0.92, 0.96),
		"accent": Color(0.96, 0.52, 0.16), "accent2": Color(0.16, 0.62, 0.42),
		"ink": Color(0.07, 0.24, 0.30),
		"panel": Color(0.07, 0.30, 0.36, 0.94), }

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func left_rect() -> Rect2:
	return Rect2(22.0, H() - 128.0, 118.0, 104.0)

func right_rect() -> Rect2:
	return Rect2(156.0, H() - 128.0, 118.0, 104.0)

func jump_rect() -> Rect2:
	return Rect2(W() - 196.0, H() - 140.0, 174.0, 116.0)

func river_index() -> int:
	return (level - 1) % LEVELS.size()

func sink_time(kind: int) -> float:
	# deeper rivers (and repeat laps) sink faster; cracked = half
	var base: float = maxf(1.75, 2.85 - float(river_index()) * 0.14 \
		- float(maxi(0, level - LEVELS.size())) * 0.08)
	if kind == 3:
		return base * 0.52
	if kind == 2:
		return base * 1.25
	return base

func current_speed() -> float:
	# Patch 11: cap the repeat-lap term (was unbounded past L25)
	return 20.0 + float(river_index()) * 8.0 \
		+ float(mini(maxi(0, level - LEVELS.size()), 17)) * 5.0

func stone_top(st: Dictionary) -> float:
	return float(st["y"]) + sink_offset(st)

func sink_offset(st: Dictionary) -> float:
	# 0 while fresh, a nervous dip, then under the water
	var kind: int = int(st["kind"])
	if kind == 0 or kind == 4:
		return 0.0
	var t: float = float(st["sink"]) / sink_time(kind)
	if t <= 0.0:
		return 0.0
	if t < 0.55:
		return t * 14.0
	return 7.7 + (t - 0.55) / 0.45 * 62.0

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	stones.clear()
	flies.clear()
	hearts = 3
	flies_got = 0
	game_t = 0.0
	finished = false
	invuln_t = 0.0
	run_left = false
	run_right = false
	jump_held = false
	vx = 0.0
	vy = 0.0
	face_dir = 1
	popup_side = 1
	bot_target = 1
	warned_stone = -1
	furthest = 0
	var def: Dictionary = LEVELS[river_index()]
	goal_x = float(def["goal"])
	for s in def["stones"]:
		var sa: Array = s
		stones.append({"x": float(sa[0]), "home_x": float(sa[0]),
			"y": float(sa[1]), "w": float(sa[2]), "kind": int(sa[3]),
			"sink": 0.0, "state": 0, "drift": 0.0, "frog_t": 0.0,
			"seed": rng.randf() * 100.0})
	for f in def["flies"]:
		var fa: Array = f
		flies.append({"x": float(fa[0]), "y": float(fa[1]), "taken": false,
			"phase": rng.randf() * TAU})
	world_w = goal_x + 340.0
	px = 190.0
	py = float(stones[0]["y"])
	grounded = true
	ground_stone = 0
	respawn_stone = 0
	cam = 0.0
	run_phase = 0.0

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if finished:
		return
	if jump_rect().has_point(pos):
		jump_held = true
		jump_buffer = 0.14
	elif left_rect().has_point(pos):
		run_left = true
		face_dir = -1
	elif right_rect().has_point(pos):
		run_right = true
		face_dir = 1
	elif pos.y < H() * 0.55:
		jump_held = true
		jump_buffer = 0.14
	elif pos.x < W() * 0.5:
		run_left = true
		face_dir = -1
	else:
		run_right = true
		face_dir = 1

func release(pos: Vector2) -> void:
	if jump_rect().has_point(pos) or pos.y < H() * 0.55:
		jump_held = false
	if left_rect().has_point(pos) or (pos.y >= H() * 0.55 and pos.x < W() * 0.5):
		run_left = false
	if right_rect().has_point(pos) or (pos.y >= H() * 0.55 and pos.x >= W() * 0.5):
		run_right = false

func drag(pos: Vector2, _rel: Vector2) -> void:
	if finished:
		return
	if pos.y >= H() * 0.55 and not jump_rect().has_point(pos):
		run_left = pos.x < W() * 0.5
		run_right = pos.x >= W() * 0.5
		face_dir = -1 if run_left else 1

func do_jump() -> void:
	vy = JUMP_VY
	grounded = false
	coyote = 0.0
	jump_buffer = 0.0
	sfx("bounce", 1.05)
	burst(Vector2(px - cam, py - 2.0), Color(0.75, 0.90, 0.95, 0.7), 7, 120.0)

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	invuln_t = maxf(0.0, invuln_t - delta)
	coyote = maxf(0.0, coyote - delta)
	jump_buffer = maxf(0.0, jump_buffer - delta)
	step_stones(delta)
	if finished:
		return
	var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
	var dt: float = delta / float(steps)
	for s in steps:
		step_physics(dt)
		if finished:
			return
	var target_cam: float = clampf(px - W() * 0.38, 0.0,
		maxf(0.0, world_w - W()))
	cam = lerpf(cam, target_cam, minf(1.0, delta * 5.0))
	check_flies()

func step_stones(delta: float) -> void:
	for i in stones.size():
		var st: Dictionary = stones[i]
		var kind: int = int(st["kind"])
		if kind == 2 and float(st["frog_t"]) > 0.0:
			st["frog_t"] = maxf(0.0, float(st["frog_t"]) - delta)
		if kind == 0 or kind == 4:
			continue
		var state: int = int(st["state"])
		if state == 1:
			# sinking: the timer only runs once you have landed,
			# and keeps running after you leave — no going back
			st["sink"] = float(st["sink"]) + delta
			if grounded and ground_stone == i:
				# the current drags your stone downstream
				var drift: float = minf(74.0,
					float(st["drift"]) + current_speed() * 0.55 * delta)
				var moved: float = drift - float(st["drift"])
				st["drift"] = drift
				st["x"] = float(st["home_x"]) + drift
				px += moved
				var frac: float = float(st["sink"]) / sink_time(kind)
				if frac > 0.62 and warned_stone != i:
					warned_stone = i
					popup(Vector2(W() * 0.5, 214.0), "SINKING — jump!",
						Color(0.92, 0.34, 0.24))
					sfx("fail", 1.35)
			if float(st["sink"]) >= sink_time(kind):
				st["state"] = 2
				st["sink"] = 0.0
				var sx: float = float(st["x"]) + float(st["w"]) * 0.5 - cam
				if sx > -80.0 and sx < W() + 80.0:
					burst(Vector2(sx, WATER_Y + 6.0),
						Color(0.80, 0.94, 1.0, 0.85), 16, 200.0)
					sfx("pop", 0.62)
				if grounded and ground_stone == i:
					grounded = false
					vy = 40.0
		elif state == 2:
			# submerged: resurfaces fresh after a few seconds so
			# the crossing can never soft-lock
			st["sink"] = float(st["sink"]) + delta
			if float(st["sink"]) > 2.6:
				st["state"] = 0
				st["sink"] = 0.0
				st["drift"] = 0.0
				st["x"] = float(st["home_x"])
				if warned_stone == i:
					warned_stone = -1

func step_physics(dt: float) -> void:
	var dir: int = (1 if run_right else 0) - (1 if run_left else 0)
	if dir != 0 and grounded:
		face_dir = dir
	if grounded:
		coyote = 0.12
		vx = move_toward(vx, float(dir) * RUN_SPEED, 2600.0 * dt)
		if jump_buffer > 0.0:
			do_jump()
	else:
		if dir != 0:
			vx = move_toward(vx, float(dir) * RUN_SPEED, 1600.0 * dt)
		# the current nudges you downstream while you are airborne
		vx += current_speed() * 0.38 * dt
		var grav: float = GRAV
		if vy < 0.0 and not jump_held:
			grav = GRAV * 1.9
		vy += grav * dt
		if jump_buffer > 0.0 and coyote > 0.0:
			do_jump()
	var prev_py: float = py
	px += vx * dt
	py += vy * dt
	px = clampf(px, 46.0, world_w - 30.0)
	if absf(vx) > 30.0 and grounded:
		run_phase += dt * absf(vx) * 0.045
	if grounded:
		var st: Dictionary = stones[ground_stone]
		var gx: float = float(st["x"])
		var gw: float = float(st["w"])
		py = stone_top(st)
		vy = 0.0
		if px < gx + 14.0 or px > gx + gw - 14.0:
			var caught: int = stone_at(px, py)
			if caught >= 0:
				land_on(caught, false)
			else:
				grounded = false
				vy = 0.0
	else:
		if vy >= 0.0:
			for i in stones.size():
				var st2: Dictionary = stones[i]
				if int(st2["state"]) == 2:
					continue
				var gx2: float = float(st2["x"])
				var gw2: float = float(st2["w"])
				var gy2: float = stone_top(st2)
				if px >= gx2 + 6.0 and px <= gx2 + gw2 - 6.0 \
						and prev_py <= gy2 + 16.0 and py >= gy2:
					land_on(i, true)
					break
		if py > WATER_Y + 26.0:
			splash()
			return
	check_goal()

func stone_at(x: float, y: float) -> int:
	for i in stones.size():
		var st: Dictionary = stones[i]
		if int(st["state"]) == 2:
			continue
		if absf(stone_top(st) - y) < 10.0 \
				and x >= float(st["x"]) + 6.0 \
				and x <= float(st["x"]) + float(st["w"]) - 6.0:
			return i
	return -1

func land_on(i: int, from_air: bool) -> void:
	var st: Dictionary = stones[i]
	var kind: int = int(st["kind"])
	grounded = true
	ground_stone = i
	vy = 0.0
	py = stone_top(st)
	if kind != 0 and kind != 4 and int(st["state"]) == 0:
		st["state"] = 1
		st["sink"] = 0.0
	if from_air:
		burst(Vector2(px - cam, py - 2.0), Color(0.80, 0.94, 1.0, 0.65), 8, 130.0)
		if i > furthest:
			furthest = i
			popup_side = -popup_side
			add_score(15, Vector2(px - cam + float(popup_side) * 64.0,
				py - 138.0), accent2())
	if kind == 4 and i > respawn_stone:
		respawn_stone = i
		popup(Vector2(px - cam, py - 196.0), "CHECKPOINT", accent2())
		sfx("success", 1.1)
	# the frog bounce: land on a frog stone and it launches you
	if kind == 2 and float(st["frog_t"]) <= 0.0 and from_air:
		st["frog_t"] = 4.0
		grounded = false
		bot_target = mini(i + 1, stones.size() - 1)
		vy = FROG_VY
		vx = float(face_dir) * maxf(absf(vx), 305.0)
		jump_held = true
		popup(Vector2(px - cam, py - 210.0), "FROG BOUNCE!", accent2())
		add_score(30, Vector2(px - cam + float(-popup_side) * 72.0,
			py - 146.0), Color(0.35, 0.85, 0.40))
		burst(Vector2(px - cam, py - 10.0), Color(0.45, 0.90, 0.50), 20, 280.0)
		sfx("bounce", 1.45)
		buzz(24)
	elif from_air:
		sfx("pop", 0.95)

func check_goal() -> void:
	if finished or not grounded:
		return
	if absf(px - goal_x) < 46.0 and ground_stone == stones.size() - 1:
		finished = true
		var bonus: int = 250 + hearts * 100 + flies_got * 15
		add_score(bonus, Vector2(px - cam, py - 200.0), Color(1.0, 0.82, 0.30))
		burst(Vector2(px - cam, py - 110.0), Color(1.0, 0.80, 0.40), 36, 340.0)
		burst(Vector2(px - cam - 80.0, py - 150.0), accent2(), 22, 280.0)
		sfx("levelup", 1.0)
		game_over(true, "River %d crossed! Dragonflies %d of %d, hearts %d." \
			% [river_index() + 1, flies_got, flies.size(), hearts])

func splash() -> void:
	if finished or invuln_t > 0.0:
		return
	hearts -= 1
	do_shake(10.0)
	buzz(70)
	sfx("hit", 0.8)
	burst(Vector2(px - cam, WATER_Y + 4.0), Color(0.80, 0.94, 1.0), 30, 320.0)
	burst(Vector2(px - cam, WATER_Y - 16.0), Color(0.45, 0.78, 0.95), 18, 240.0)
	if hearts <= 0:
		finished = true
		game_over(false, "The river wins this time. Dragonflies %d of %d." \
			% [flies_got, flies.size()])
		return
	popup(Vector2(W() * 0.5, 214.0), "SPLASH! %d hearts left" % hearts,
		Color(0.20, 0.55, 0.90))
	# every stone resurfaces fresh for the retry from the checkpoint
	for i in stones.size():
		var st: Dictionary = stones[i]
		st["state"] = 0
		st["sink"] = 0.0
		st["drift"] = 0.0
		st["x"] = float(st["home_x"])
		st["frog_t"] = 0.0
	warned_stone = -1
	var rst: Dictionary = stones[respawn_stone]
	px = float(rst["x"]) + 64.0
	py = float(rst["y"])
	vx = 0.0
	vy = 0.0
	grounded = true
	ground_stone = respawn_stone
	run_left = false
	run_right = false
	jump_held = false
	invuln_t = 1.2
	bot_target = mini(respawn_stone + 1, stones.size() - 1)

func check_flies() -> void:
	var centre := Vector2(px, py - 48.0)
	for f in flies:
		var fly: Dictionary = f
		if bool(fly["taken"]):
			continue
		var p := Vector2(float(fly["x"]),
			float(fly["y"]) + sin(game_t * 3.2 + float(fly["phase"])) * 9.0)
		if centre.distance_to(p) < 80.0:
			fly["taken"] = true
			flies_got += 1
			popup_side = -popup_side
			add_score(40, Vector2(p.x - cam + float(popup_side) * 58.0,
				p.y - 52.0 - float(flies_got % 2) * 36.0), accent())
			burst(Vector2(p.x - cam, p.y), Color(0.55, 0.90, 0.95), 14, 220.0)
			sfx("collect", 1.0 + float(flies_got % 8) * 0.05)

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hearts else "♡")
	return "%s  Flies %d" % [hearts_s, flies_got]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 26:
		var a: float = float(i) / 26.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	draw_river_back(c)
	draw_water(c)
	for i in stones.size():
		draw_stone(c, i)
	draw_goal(c)
	for f in flies:
		var fly: Dictionary = f
		if bool(fly["taken"]):
			continue
		var p := Vector2(float(fly["x"]) - cam,
			float(fly["y"]) + sin(game_t * 3.2 + float(fly["phase"])) * 9.0)
		if p.x > -70.0 and p.x < w + 70.0:
			draw_dragonfly(c, p, 1.0, float(fly["phase"]))
	draw_hopper(c)
	draw_controls(c)
	# crossing progress dots under the HUD
	var dots_w: float = float(stones.size() - 1) * 30.0
	for i in stones.size():
		var dp := Vector2(w * 0.5 - dots_w * 0.5 + float(i) * 30.0, 122.0)
		var dc: Color = Color(1, 1, 1, 0.55)
		if i < furthest:
			dc = accent2()
		elif grounded and i == ground_stone:
			dc = Color(1.0, 0.82, 0.30)
		c.draw_circle(dp, 7.5, dc)
		c.draw_arc(dp, 7.5, 0, TAU, 16, Color(0.10, 0.35, 0.40, 0.6), 2.0, true)
	# current readout pill under the score (the first-play hint
	# pill owns the bottom centre, so keep clear of it)
	var pill := Rect2(22.0, 100.0, 258.0, 48.0)
	rrect(c, pill, 24, Color(0.05, 0.32, 0.42, 0.82), Color(1, 1, 1, 0.55), 2)
	var arrows: String = "›" if current_speed() < 38.0 else \
		("››" if current_speed() < 62.0 else "›››")
	dtext(c, "CURRENT %s" % arrows, Vector2(151.0, 124.0), 32, Color.WHITE)
	# goal direction glint when the flag is off-screen
	var goal_sx: float = goal_x - cam
	if goal_sx > w - 40.0:
		var ap := Vector2(w - 56.0, 196.0 + sin(game_t * 5.0) * 7.0)
		c.draw_circle(ap, 34.0, Color(accent(), 0.35))
		c.draw_polygon(PackedVector2Array([ap + Vector2(-14, -30),
			ap + Vector2(-14, 30), ap + Vector2(20, 0)]),
			PackedColorArray([accent()]))

func draw_river_back(c: Control) -> void:
	var w: float = W()
	# sun + drifting clouds
	var sun := Vector2(w - 150.0, 118.0)
	c.draw_circle(sun, 52.0, Color(1.0, 0.88, 0.45, 0.45))
	c.draw_circle(sun, 38.0, Color(1.0, 0.90, 0.52))
	for i in 5:
		var cx2: float = fmod(float(i) * 340.0 - cam * 0.18 + game_t * 9.0,
			w + 360.0) - 180.0
		var cy2: float = 76.0 + hash01(float(i) * 13.0) * 92.0
		for k in 4:
			c.draw_circle(Vector2(cx2 + (float(k) - 1.5) * 42.0,
				cy2 + sin(float(k) * 1.7) * 9.0), 30.0 - absf(float(k) - 1.5) * 5.0,
				Color(1, 1, 1, 0.88))
	# far tree line (slow parallax) behind the water
	var spacing: float = 132.0
	var first: int = int(floor(cam * 0.45 / spacing))
	for i in range(-1, 12):
		var idx: int = first + i
		var bx: float = float(i) * spacing - fmod(cam * 0.45, spacing) \
			+ hash01(float(idx) * 3.0) * 44.0
		var th: float = 120.0 + hash01(float(idx) * 7.0) * 90.0
		var base_y: float = WATER_Y - 46.0
		c.draw_rect(Rect2(bx - 8.0, base_y - th * 0.42, 16.0, th * 0.42),
			Color(0.45, 0.32, 0.20))
		var greens: Array[Color] = [Color(0.24, 0.58, 0.34),
			Color(0.30, 0.66, 0.38), Color(0.20, 0.50, 0.30)]
		for k in 3:
			c.draw_circle(Vector2(bx + (float(k) - 1.0) * 30.0,
				base_y - th * (0.52 + 0.16 * float(k % 2))), 46.0 - float(k) * 6.0,
				greens[(idx + k) % 3])
	# grassy far shore strip
	c.draw_rect(Rect2(0, WATER_Y - 58.0, w, 58.0), Color(0.42, 0.72, 0.40))
	c.draw_rect(Rect2(0, WATER_Y - 58.0, w, 10.0), Color(0.54, 0.80, 0.46))
	for i in 26:
		var gx: float = fmod(float(i) * 97.0 - cam * 0.7, w + 60.0) - 30.0
		var gy: float = WATER_Y - 48.0 + hash01(float(i) * 17.0) * 36.0
		c.draw_line(Vector2(gx, gy), Vector2(gx - 5.0, gy - 17.0),
			Color(0.30, 0.62, 0.32), 4.0, true)
		c.draw_line(Vector2(gx + 7.0, gy), Vector2(gx + 12.0, gy - 15.0),
			Color(0.36, 0.70, 0.36), 4.0, true)
	# reeds at the water edge
	for i in 14:
		var rx: float = fmod(float(i) * 173.0 - cam * 0.85, w + 80.0) - 40.0
		var sway: float = sin(game_t * 2.2 + float(i)) * 6.0
		for k in 3:
			c.draw_line(Vector2(rx + float(k) * 11.0, WATER_Y + 8.0),
				Vector2(rx + float(k) * 11.0 + sway, WATER_Y - 52.0 - float(k) * 9.0),
				Color(0.26, 0.60, 0.36), 5.0, true)
		c.draw_circle(Vector2(rx + 11.0 + sway, WATER_Y - 64.0), 7.0,
			Color(0.55, 0.38, 0.22))

func draw_water(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	c.draw_rect(Rect2(0, WATER_Y, w, h - WATER_Y), Color(0.16, 0.55, 0.78))
	c.draw_rect(Rect2(0, WATER_Y, w, 14.0), Color(0.35, 0.72, 0.90))
	c.draw_rect(Rect2(0, h - 34.0, w, 34.0), Color(0.10, 0.42, 0.68))
	# flowing current streaks — speed matches the current readout
	var flow: float = game_t * (60.0 + current_speed() * 2.6) - cam
	for i in 30:
		var sx: float = fmod(float(i) * 151.0 + flow, w + 190.0) - 95.0
		var sy: float = WATER_Y + 22.0 + hash01(float(i) * 23.0) * (h - WATER_Y - 44.0)
		var len1: float = 44.0 + hash01(float(i) * 29.0) * 58.0
		c.draw_arc(Vector2(sx, sy), len1 * 0.5, PI * 1.08, PI * 1.92, 14,
			Color(1, 1, 1, 0.34), 4.5, true)
	# downstream chevrons showing the push direction
	for i in 7:
		var cx2: float = fmod(float(i) * 230.0 + flow * 1.25, w + 160.0) - 80.0
		var cy2: float = WATER_Y + 58.0 + float(i % 2) * 34.0
		c.draw_polyline(PackedVector2Array([Vector2(cx2 - 15, cy2 - 15),
			Vector2(cx2 + 13, cy2), Vector2(cx2 - 15, cy2 + 15)]),
			Color(1, 1, 1, 0.42), 6.0, true)
	# lily pads drifting past
	for i in 8:
		var lx: float = fmod(float(i) * 271.0 + flow * 0.55, w + 140.0) - 70.0
		var ly: float = WATER_Y + 30.0 + hash01(float(i) * 37.0) * 62.0
		c.draw_polygon(ellipse_pts(Vector2(lx, ly), 30.0, 11.0),
			PackedColorArray([Color(0.28, 0.68, 0.38, 0.9)]))
		c.draw_polygon(PackedVector2Array([Vector2(lx, ly),
			Vector2(lx + 30.0, ly - 7.0), Vector2(lx + 30.0, ly + 7.0)]),
			PackedColorArray([Color(0.16, 0.55, 0.78, 0.9)]))
		if i % 3 == 0:
			c.draw_circle(Vector2(lx - 9.0, ly - 7.0), 8.0, Color(0.98, 0.62, 0.78))
			c.draw_circle(Vector2(lx - 9.0, ly - 7.0), 3.5, Color(1.0, 0.88, 0.45))

func draw_stone(c: Control, idx: int) -> void:
	var st: Dictionary = stones[idx]
	var kind: int = int(st["kind"])
	var gx: float = float(st["x"]) - cam
	var gw: float = float(st["w"])
	if gx + gw < -80.0 or gx > W() + 80.0:
		return
	var top: float = stone_top(st)
	var cx2: float = gx + gw * 0.5
	var seed_v: float = float(st["seed"])
	if int(st["state"]) == 2:
		# submerged: only ripples and bubbles mark the spot
		for k in 3:
			var rr: float = 26.0 + fmod(game_t * 34.0 + float(k) * 30.0, 90.0)
			c.draw_arc(Vector2(cx2, WATER_Y + 10.0), rr, PI * 1.05, PI * 1.95,
				20, Color(1, 1, 1, 0.45 - rr * 0.003), 4.0, true)
		for k in 4:
			var bx: float = cx2 - gw * 0.3 + hash01(seed_v + float(k) * 7.0) * gw * 0.6
			var by: float = WATER_Y + 26.0 - fmod(game_t * 42.0 + float(k) * 23.0, 30.0)
			c.draw_arc(Vector2(bx, by), 5.0, 0, TAU, 12, Color(1, 1, 1, 0.55), 2.5, true)
		return
	# ripple ring where the stone meets the water
	var sink_frac: float = 0.0
	if int(st["state"]) == 1 and kind != 0 and kind != 4:
		sink_frac = clampf(float(st["sink"]) / sink_time(kind), 0.0, 1.0)
	var ripple_r: float = gw * 0.58 + sin(game_t * 3.0 + seed_v) * 7.0 \
		+ sink_frac * 26.0
	c.draw_arc(Vector2(cx2, WATER_Y + 8.0), ripple_r, PI * 1.04, PI * 1.96,
		26, Color(1, 1, 1, 0.40), 4.5, true)
	if kind == 0:
		# grassy bank running down to the water
		c.draw_polygon(PackedVector2Array([Vector2(gx - 16, WATER_Y + 30),
			Vector2(gx, top), Vector2(gx + gw, top),
			Vector2(gx + gw + 16, WATER_Y + 30)]),
			PackedColorArray([Color(0.52, 0.40, 0.26)]))
		c.draw_rect(Rect2(gx - 6.0, top - 12.0, gw + 12.0, 20.0),
			Color(0.36, 0.72, 0.36))
		c.draw_rect(Rect2(gx - 6.0, top - 12.0, gw + 12.0, 7.0),
			Color(0.52, 0.84, 0.44))
		for k in 9:
			var tx: float = gx + 24.0 + hash01(seed_v + float(k) * 11.0) * (gw - 48.0)
			c.draw_line(Vector2(tx, top - 10.0),
				Vector2(tx - 5.0, top - 28.0), Color(0.30, 0.64, 0.32), 4.5, true)
			if k % 3 == 0:
				c.draw_circle(Vector2(tx + 12.0, top - 16.0), 6.0,
					Color(0.98, 0.78, 0.35) if k % 2 == 0 else Color(0.98, 0.60, 0.76))
				c.draw_circle(Vector2(tx + 12.0, top - 16.0), 2.6, Color.WHITE)
		return
	if kind == 4:
		# driftwood log checkpoint with a little flag
		var bob: float = sin(game_t * 2.0 + seed_v) * 3.0
		var ly: float = top + bob
		rrect(c, Rect2(gx, ly - 14.0, gw, 46.0), 22, Color(0.62, 0.44, 0.26),
			Color(0.44, 0.30, 0.16), 4)
		rrect(c, Rect2(gx + 8.0, ly - 14.0, gw - 16.0, 15.0), 7,
			Color(0.76, 0.58, 0.36))
		for k in 4:
			var kx: float = gx + 34.0 + float(k) * (gw - 68.0) / 3.0
			c.draw_arc(Vector2(kx, ly + 12.0), 9.0, 0, TAU, 14,
				Color(0.48, 0.33, 0.18), 3.5, true)
		c.draw_circle(Vector2(gx + 4.0, ly + 9.0), 20.0, Color(0.84, 0.68, 0.46))
		c.draw_arc(Vector2(gx + 4.0, ly + 9.0), 12.0, 0, TAU, 16,
			Color(0.62, 0.46, 0.28), 3.5, true)
		c.draw_circle(Vector2(gx + gw - 4.0, ly + 9.0), 20.0, Color(0.84, 0.68, 0.46))
		c.draw_arc(Vector2(gx + gw - 4.0, ly + 9.0), 12.0, 0, TAU, 16,
			Color(0.62, 0.46, 0.28), 3.5, true)
		var fx: float = gx + 40.0
		c.draw_line(Vector2(fx, ly - 12.0), Vector2(fx, ly - 88.0),
			Color(0.45, 0.32, 0.18), 6.0, true)
		var wave: float = sin(game_t * 6.0) * 5.0
		var fcol: Color = accent2() if idx <= respawn_stone and respawn_stone > 0 \
			else Color(0.62, 0.66, 0.70)
		c.draw_polygon(PackedVector2Array([Vector2(fx, ly - 88.0),
			Vector2(fx + 50.0, ly - 75.0 + wave), Vector2(fx, ly - 60.0)]),
			PackedColorArray([fcol]))
		return
	# sinking stone: a mossy boulder with a flat top; it shudders
	# harder the closer it is to going under
	var shudder: float = 0.0
	if sink_frac > 0.45:
		shudder = sin(game_t * 46.0 + seed_v) * (sink_frac - 0.45) * 9.0
	var body_c := Vector2(cx2 + shudder, top + 26.0)
	var rock := Color(0.56, 0.58, 0.60) if kind != 3 else Color(0.48, 0.47, 0.52)
	var rock_dark := Color(0.38, 0.40, 0.44) if kind != 3 else Color(0.32, 0.31, 0.38)
	c.draw_polygon(ellipse_pts(body_c + Vector2(0, 16), gw * 0.52, 44.0),
		PackedColorArray([rock_dark]))
	c.draw_polygon(ellipse_pts(body_c, gw * 0.52, 42.0),
		PackedColorArray([rock]))
	c.draw_polygon(ellipse_pts(Vector2(body_c.x, top + 4.0), gw * 0.50, 17.0),
		PackedColorArray([rock.lightened(0.22)]))
	# moss patches + speckles
	for k in 5:
		var mx: float = gx + 22.0 + hash01(seed_v + float(k) * 13.0) * (gw - 44.0)
		var my: float = top + 2.0 + hash01(seed_v + float(k) * 19.0) * 26.0
		c.draw_polygon(ellipse_pts(Vector2(mx + shudder, my), 17.0, 7.0),
			PackedColorArray([Color(0.34, 0.68, 0.38, 0.85)]))
	for k in 6:
		var sx2: float = gx + 18.0 + hash01(seed_v + float(k) * 7.0) * (gw - 36.0)
		var sy2: float = top + 14.0 + hash01(seed_v + float(k) * 23.0) * 34.0
		c.draw_circle(Vector2(sx2 + shudder, sy2), 3.5, Color(0, 0, 0, 0.16))
	if kind == 3:
		# cracked stone: dark fissures + warning tint on the rim
		c.draw_arc(Vector2(body_c.x, top + 4.0), gw * 0.50, PI * 1.02, PI * 1.98,
			24, Color(0.92, 0.42, 0.28, 0.85), 5.0, true)
		var crack := PackedVector2Array()
		for k in 5:
			crack.append(Vector2(cx2 - gw * 0.30 + float(k) * gw * 0.15 + shudder,
				top + 2.0 + (14.0 if k % 2 == 0 else 30.0)))
		c.draw_polyline(crack, Color(0.16, 0.15, 0.20), 4.5, true)
		var crack2 := PackedVector2Array()
		for k in 4:
			crack2.append(Vector2(cx2 + gw * 0.06 + float(k) * gw * 0.11 + shudder,
				top + 34.0 + (10.0 if k % 2 == 0 else -4.0)))
		c.draw_polyline(crack2, Color(0.16, 0.15, 0.20), 4.0, true)
	if kind == 2:
		draw_frog(c, Vector2(cx2 + shudder, top - 4.0), 1.0,
			float(st["frog_t"]) > 0.0)
	# sink timer ring above a stone that is going down
	if int(st["state"]) == 1:
		var ring_p := Vector2(cx2, top - 64.0)
		var remain: float = 1.0 - sink_frac
		var rcol: Color = Color(0.35, 0.85, 0.45) if remain > 0.45 else \
			(Color(0.98, 0.75, 0.30) if remain > 0.22 else Color(0.94, 0.36, 0.28))
		c.draw_circle(ring_p, 21.0, Color(0.05, 0.25, 0.32, 0.72))
		c.draw_arc(ring_p, 16.0, -PI / 2.0, -PI / 2.0 + TAU * remain, 26, rcol, 7.0, true)
		if remain <= 0.22:
			dtext(c, "!", ring_p, 30, Color(0.94, 0.36, 0.28))

func draw_frog(c: Control, base: Vector2, sc: float, gone: bool) -> void:
	if gone:
		# the frog has hopped off: only wet footprints remain
		c.draw_circle(base + Vector2(-16, 2) * sc, 6.0 * sc, Color(0.25, 0.55, 0.35, 0.6))
		c.draw_circle(base + Vector2(16, 2) * sc, 6.0 * sc, Color(0.25, 0.55, 0.35, 0.6))
		return
	var squash: float = 1.0 + sin(game_t * 4.2) * 0.05
	var green := Color(0.32, 0.78, 0.38)
	var green_dark := Color(0.22, 0.60, 0.30)
	# back feet + body + belly
	c.draw_polygon(ellipse_pts(base + Vector2(-30, 0) * sc, 17.0 * sc, 8.0 * sc),
		PackedColorArray([green_dark]))
	c.draw_polygon(ellipse_pts(base + Vector2(30, 0) * sc, 17.0 * sc, 8.0 * sc),
		PackedColorArray([green_dark]))
	c.draw_polygon(ellipse_pts(base + Vector2(0, -22) * sc, 34.0 * sc,
		27.0 * sc * squash), PackedColorArray([green]))
	c.draw_polygon(ellipse_pts(base + Vector2(0, -13) * sc, 21.0 * sc, 17.0 * sc),
		PackedColorArray([Color(0.88, 0.96, 0.72)]))
	for k in 4:
		c.draw_circle(base + Vector2(-20.0 + float(k) * 13.0,
			-38.0 + float(k % 2) * 9.0) * sc, 4.5 * sc, green_dark)
	# front feet
	c.draw_circle(base + Vector2(-15, -2) * sc, 8.0 * sc, green)
	c.draw_circle(base + Vector2(15, -2) * sc, 8.0 * sc, green)
	# eye stalks, wide smile, cheeks
	for side in [-1.0, 1.0]:
		var eye := base + Vector2(side * 16.0, -48.0) * sc
		c.draw_circle(eye, 11.0 * sc, green)
		c.draw_circle(eye, 8.0 * sc, Color.WHITE)
		c.draw_circle(eye + Vector2(side * 2.0, 1.0) * sc, 4.2 * sc,
			Color(0.10, 0.14, 0.12))
		c.draw_circle(eye + Vector2(side * 2.0 - 1.5, -1.5) * sc, 1.8 * sc, Color.WHITE)
	c.draw_arc(base + Vector2(0, -30) * sc, 15.0 * sc, 0.2 * PI, 0.8 * PI, 16,
		Color(0.16, 0.42, 0.24), 4.0 * sc, true)
	c.draw_circle(base + Vector2(-24, -26) * sc, 6.5 * sc, Color(0.98, 0.62, 0.58, 0.75))
	c.draw_circle(base + Vector2(24, -26) * sc, 6.5 * sc, Color(0.98, 0.62, 0.58, 0.75))
	# bounce chevrons telegraphing the launch
	var lift: float = sin(game_t * 5.0) * 5.0
	for k in 2:
		var cy2: float = base.y - (78.0 + float(k) * 24.0) * sc + lift
		c.draw_polyline(PackedVector2Array([
			Vector2(base.x - 22.0 * sc, cy2 + 12.0 * sc),
			Vector2(base.x, cy2 - 10.0 * sc),
			Vector2(base.x + 22.0 * sc, cy2 + 12.0 * sc)]),
			Color(accent2(), 0.9 - float(k) * 0.3), 7.0 * sc, true)

func draw_goal(c: Control) -> void:
	var gx: float = goal_x - cam
	var bank: Dictionary = stones[stones.size() - 1]
	var gy: float = float(bank["y"])
	if gx < -160.0 or gx > W() + 160.0:
		return
	# finish arch: two posts, bunting, big flag
	for side in [-1.0, 1.0]:
		var post_x: float = gx + side * 86.0
		c.draw_line(Vector2(post_x, gy - 6.0), Vector2(post_x, gy - 196.0),
			Color(0.50, 0.36, 0.20), 11.0, true)
		c.draw_circle(Vector2(post_x, gy - 204.0), 11.0, accent())
	var sag: float = 26.0
	for i in 8:
		var t0: float = float(i) / 8.0
		var t1: float = float(i + 1) / 8.0
		var p0 := Vector2(gx - 86.0 + t0 * 172.0,
			gy - 196.0 + sin(t0 * PI) * sag)
		var p1 := Vector2(gx - 86.0 + t1 * 172.0,
			gy - 196.0 + sin(t1 * PI) * sag)
		var bcol: Color = accent() if i % 2 == 0 else accent2()
		c.draw_polygon(PackedVector2Array([p0, p1,
			(p0 + p1) * 0.5 + Vector2(0, 30)]), PackedColorArray([bcol]))
	c.draw_line(Vector2(gx, gy - 6.0), Vector2(gx, gy - 168.0),
		Color(0.42, 0.30, 0.18), 8.0, true)
	var wave: float = sin(game_t * 6.5) * 7.0
	c.draw_polygon(PackedVector2Array([Vector2(gx, gy - 168.0),
		Vector2(gx + 78.0, gy - 148.0 + wave), Vector2(gx, gy - 124.0)]),
		PackedColorArray([accent()]))
	c.draw_polygon(star_points(Vector2(gx + 26.0, gy - 146.0 + wave * 0.4),
		13.0, 6.0), PackedColorArray([Color.WHITE]))
	# FINISH label with backing pill, clear of the bunting
	rrect(c, Rect2(gx - 84.0, gy - 268.0, 168.0, 50.0), 25,
		Color(0.07, 0.34, 0.40, 0.92), Color(1, 1, 1, 0.8), 3)
	dtext(c, "FINISH", Vector2(gx, gy - 243.0), 34, Color.WHITE)

func draw_dragonfly(c: Control, p: Vector2, sc: float, phase: float) -> void:
	var flap: float = sin(game_t * 26.0 + phase) * 0.45
	c.draw_circle(p, 27.0 * sc, Color(0.55, 0.90, 0.95, 0.28))
	for side in [-1.0, 1.0]:
		for k in 2:
			var wing_a: float = side * (0.5 + float(k) * 0.55) + flap * side
			var tip: Vector2 = p + Vector2(cos(wing_a - PI / 2.0),
				sin(wing_a - PI / 2.0)) * (34.0 - float(k) * 8.0) * sc
			var mid: Vector2 = (p + tip) * 0.5 + Vector2(side * 7.0, -6.0) * sc
			c.draw_polygon(PackedVector2Array([p, mid, tip]),
				PackedColorArray([Color(0.85, 0.96, 1.0, 0.75)]))
	# segmented body + head + eyes
	for k in 5:
		c.draw_circle(p + Vector2(0, float(k) * 9.0) * sc,
			(7.5 - float(k) * 0.9) * sc,
			Color(0.16, 0.62, 0.72) if k % 2 == 0 else Color(0.22, 0.76, 0.80))
	c.draw_circle(p + Vector2(0, -11) * sc, 9.0 * sc, Color(0.14, 0.52, 0.62))
	c.draw_circle(p + Vector2(-6, -14) * sc, 4.5 * sc, Color(0.10, 0.20, 0.28))
	c.draw_circle(p + Vector2(6, -14) * sc, 4.5 * sc, Color(0.10, 0.20, 0.28))
	c.draw_polygon(star_points(p + Vector2(20, -20) * sc, 8.0 * sc, 3.5 * sc),
		PackedColorArray([Color(1, 1, 1, 0.9)]))

func draw_hopper(c: Control) -> void:
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
		return
	var sx: float = px - cam
	var feet := Vector2(sx, py)
	if grounded:
		c.draw_polygon(ellipse_pts(feet + Vector2(0, 5), 34.0, 8.0),
			PackedColorArray([Color(0, 0, 0, 0.28)]))
	var f: float = float(face_dir)
	var skin := Color(0.96, 0.76, 0.58)
	var shirt := Color(0.96, 0.58, 0.18)
	var shorts := Color(0.16, 0.42, 0.72)
	# legs with yellow wellies: run cycle, tucked in the air
	for i in 2:
		var hip := feet + Vector2(f * (float(i) * 15.0 - 7.5), -36.0)
		var paw: Vector2
		if grounded and absf(vx) > 30.0:
			var stride: float = sin(run_phase + float(i) * PI) * 23.0
			paw = feet + Vector2(f * stride,
				-maxf(0.0, cos(run_phase + float(i) * PI)) * 13.0)
		elif grounded:
			paw = feet + Vector2(f * (float(i) * 19.0 - 9.5), 0.0)
		else:
			paw = feet + Vector2(f * (16.0 if i == 0 else -15.0), -14.0)
		c.draw_line(hip, paw + Vector2(0, -12), skin, 13.0, true)
		# welly boot
		c.draw_line(paw + Vector2(0, -16), paw, Color(0.98, 0.80, 0.20), 15.0, true)
		c.draw_circle(paw + Vector2(f * 6.0, -2.0), 9.0, Color(0.98, 0.80, 0.20))
	# shorts + shirt body
	c.draw_polygon(PackedVector2Array([feet + Vector2(-21, -52),
		feet + Vector2(21, -52), feet + Vector2(18, -30),
		feet + Vector2(-18, -30)]), PackedColorArray([shorts]))
	var body_pts := PackedVector2Array()
	for i in 22:
		var a: float = float(i) / 22.0 * TAU
		body_pts.append(feet + Vector2(cos(a) * 24.0, -66.0 + sin(a) * 26.0))
	c.draw_polygon(body_pts, PackedColorArray([shirt]))
	c.draw_polygon(ellipse_pts(feet + Vector2(0, -58), 15.0, 10.0),
		PackedColorArray([Color(1.0, 0.78, 0.42)]))
	# arms swing against the legs; both up on a frog launch
	for i in 2:
		var shoulder := feet + Vector2(f * (float(i) * 26.0 - 13.0), -80.0)
		var hand: Vector2
		if not grounded and vy < -700.0:
			hand = feet + Vector2(f * (float(i) * 40.0 - 20.0), -118.0)
		elif grounded and absf(vx) > 30.0:
			var swing: float = sin(run_phase + float(i) * PI) * 20.0
			hand = feet + Vector2(-f * swing, -46.0)
		else:
			hand = feet + Vector2(f * (float(i) * 36.0 - 18.0), -48.0)
		c.draw_line(shoulder, hand, skin, 12.0, true)
		c.draw_circle(hand, 8.5, skin)
	# head + green cap worn backwards
	var head := feet + Vector2(f * 4.0, -106.0)
	c.draw_circle(head, 21.0, skin)
	c.draw_circle(head + Vector2(f * 12.0, -2.0), 4.2, Color(0.12, 0.10, 0.12))
	c.draw_arc(head + Vector2(f * 9.0, 5.0), 7.0, 0.3, PI - 0.7, 10,
		Color(0.55, 0.32, 0.20), 3.0, true)
	c.draw_circle(head + Vector2(f * 1.0, 7.0), 6.0, Color(0.96, 0.62, 0.52, 0.7))
	c.draw_arc(head + Vector2(0, -6), 21.0, PI * 0.95, PI * 2.05, 20,
		Color(0.22, 0.62, 0.36), 15.0, true)
	c.draw_polygon(ellipse_pts(head + Vector2(-f * 26.0, -13), 15.0, 6.0),
		PackedColorArray([Color(0.18, 0.52, 0.30)]))
	c.draw_circle(head + Vector2(0, -25), 5.5, Color(0.98, 0.80, 0.20))

func draw_controls(c: Control) -> void:
	var lr: Rect2 = left_rect()
	var rr: Rect2 = right_rect()
	var jr: Rect2 = jump_rect()
	rrect(c, lr, 24, accent().darkened(0.12) if run_left else panel_col(),
		Color(1, 1, 1, 0.65), 3)
	rrect(c, rr, 24, accent().darkened(0.12) if run_right else panel_col(),
		Color(1, 1, 1, 0.65), 3)
	rrect(c, jr, 28, accent2().darkened(0.12) if jump_held else panel_col(),
		Color(1, 1, 1, 0.75), 3)
	dtext(c, "◀", lr.get_center(), 52, Color.WHITE)
	dtext(c, "▶", rr.get_center(), 52, Color.WHITE)
	dtext(c, "JUMP", jr.get_center(), 42, Color.WHITE)

# ---------------------------------------------------------------- bot
# Hops stone to stone: runs at the next stone, jumps at the edge,
# rides frog bounces, and air-steers onto the target centre. It
# never waits on a sinking stone — exactly how the game wants to
# be played — and the crossing is long enough that it is still
# mid-river when the screenshot sequence ends.
func selftest_step(_i: int) -> void:
	if finished or stones.is_empty():
		return
	jump_held = true
	if grounded:
		bot_target = mini(ground_stone + 1, stones.size() - 1)
	var target: Dictionary = stones[bot_target]
	var tx: float = float(target["x"]) + float(target["w"]) * 0.5
	if grounded and ground_stone == stones.size() - 1:
		tx = goal_x
	var dx: float = tx - px
	run_right = dx > 22.0
	run_left = dx < -22.0
	if not grounded:
		# air-steer: predict the landing and only correct when it
		# would miss the stone — braking toward the centre on a
		# frog launch drops you short into the river
		var ty: float = stone_top(target)
		var disc: float = vy * vy + 2.0 * GRAV * (ty - py)
		if disc >= 0.0:
			var t_land: float = (-vy + sqrt(disc)) / GRAV
			if t_land > 0.0 and t_land < 1.8:
				var land_x: float = px + vx * t_land
				var tx0: float = float(target["x"]) + 18.0
				var tx1: float = float(target["x"]) + float(target["w"]) - 18.0
				if land_x < tx0:
					run_right = true
					run_left = false
				elif land_x > tx1:
					run_right = false
					run_left = vx > 230.0
				else:
					run_right = vx < 300.0
					run_left = false
		return
	if ground_stone == stones.size() - 1:
		return
	var cur: Dictionary = stones[ground_stone]
	var edge_r: float = float(cur["x"]) + float(cur["w"])
	var edge_l: float = float(cur["x"])
	# jump gaps at the edge; on a sinking stone also jump early if
	# it is nearly under and the next stone is already in reach
	var urgent: bool = false
	if int(cur["state"]) == 1 and int(cur["kind"]) != 0 and int(cur["kind"]) != 4:
		urgent = float(cur["sink"]) / sink_time(int(cur["kind"])) > 0.55
	if run_right and edge_r - px < (86.0 if urgent else 58.0):
		jump_buffer = 0.14
	elif run_left and px - edge_l < 58.0:
		jump_buffer = 0.14

# Menu motif (extracted verbatim from core draw_menu_art, "riverstone" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# sinking stones across a river, frog bounce pad in the
	# middle, dragonfly, far-bank flag and sink timer ring
	var rsh_sun: Vector2 = center + Vector2(128, -104)
	c.draw_circle(rsh_sun, 40.0, Color(1.0, 0.88, 0.45, 0.45))
	c.draw_circle(rsh_sun, 29.0, Color(1.0, 0.90, 0.52))
	for rsh_k in 3:
		var rsh_cx: float = -128.0 + float(rsh_k) * 96.0 \
			+ sin(time_alive * 0.6 + float(rsh_k)) * 9.0
		var rsh_cy: float = -112.0 + float(rsh_k % 2) * 26.0
		for rsh_j in 3:
			c.draw_circle(center + Vector2(
				rsh_cx + (float(rsh_j) - 1.0) * 30.0,
				rsh_cy + sin(float(rsh_j) * 1.7) * 7.0),
				23.0 - absf(float(rsh_j) - 1.0) * 4.0,
				Color(1, 1, 1, 0.90))
	# far tree line + grassy shore
	for rsh_k in 6:
		var rsh_tx: float = -158.0 + float(rsh_k) * 63.0
		var rsh_th: float = 62.0 + sin(float(rsh_k) * 2.3) * 16.0
		c.draw_rect(Rect2(center + Vector2(rsh_tx - 5, 18 - rsh_th * 0.4),
			Vector2(10, rsh_th * 0.4)), Color(0.45, 0.32, 0.20))
		c.draw_circle(center + Vector2(rsh_tx, 6 - rsh_th * 0.55), 31.0,
			Color(0.26, 0.60, 0.35) if rsh_k % 2 == 0 \
			else Color(0.32, 0.68, 0.39))
	c.draw_rect(Rect2(center + Vector2(-182, 16), Vector2(364, 34)),
		Color(0.42, 0.72, 0.40))
	c.draw_rect(Rect2(center + Vector2(-182, 16), Vector2(364, 8)),
		Color(0.54, 0.80, 0.46))
	# river with current streaks and chevrons
	rrect(c, Rect2(center + Vector2(-182, 50), Vector2(364, 96)), 22,
		Color(0.16, 0.55, 0.78), Color(0.55, 0.82, 0.96, 0.55), 2)
	for rsh_k in 7:
		var rsh_wx: float = -150.0 + float(rsh_k) * 50.0 \
			+ fmod(time_alive * 34.0, 50.0)
		if rsh_wx < 168.0:
			c.draw_arc(center + Vector2(rsh_wx, 118), 19.0,
				PI * 1.08, PI * 1.92, 12, Color(1, 1, 1, 0.36), 4.0, true)
	for rsh_k in 3:
		var rsh_ax: float = -96.0 + float(rsh_k) * 92.0 \
			+ sin(time_alive * 2.0) * 5.0
		c.draw_polyline(PackedVector2Array([
			center + Vector2(rsh_ax - 13, 74),
			center + Vector2(rsh_ax + 11, 88),
			center + Vector2(rsh_ax - 13, 102)]),
			Color(1, 1, 1, 0.45), 6.0, true)
	# three stones: fresh, frog pad, cracked and sinking
	var rsh_stones: Array = [[-122.0, 58.0, 96.0, 0],
		[-6.0, 44.0, 112.0, 1], [118.0, 66.0, 92.0, 2]]
	for rsh_si in 3:
		var rsh_sd: Array = rsh_stones[rsh_si]
		var rsh_sx: float = float(rsh_sd[0])
		var rsh_sy: float = float(rsh_sd[1]) \
			+ sin(time_alive * 2.2 + float(rsh_si) * 1.6) * 3.0
		var rsh_sw: float = float(rsh_sd[2])
		var rsh_kind: int = int(rsh_sd[3])
		c.draw_arc(center + Vector2(rsh_sx, 96), rsh_sw * 0.62,
			PI * 1.05, PI * 1.95, 22, Color(1, 1, 1, 0.45), 4.5, true)
		var rsh_pts := PackedVector2Array()
		for rsh_k in 22:
			var rsh_a: float = float(rsh_k) / 22.0 * TAU
			rsh_pts.append(center + Vector2(rsh_sx + cos(rsh_a) * rsh_sw * 0.52,
				rsh_sy + 22.0 + sin(rsh_a) * 30.0))
		c.draw_polygon(rsh_pts, PackedColorArray([
			Color(0.48, 0.47, 0.52) if rsh_kind == 2 \
			else Color(0.56, 0.58, 0.60)]))
		var rsh_top := PackedVector2Array()
		for rsh_k in 22:
			var rsh_a2: float = float(rsh_k) / 22.0 * TAU
			rsh_top.append(center + Vector2(rsh_sx + cos(rsh_a2) * rsh_sw * 0.50,
				rsh_sy + 2.0 + sin(rsh_a2) * 13.0))
		c.draw_polygon(rsh_top, PackedColorArray([
			Color(0.62, 0.61, 0.66) if rsh_kind == 2 \
			else Color(0.70, 0.72, 0.74)]))
		for rsh_k in 3:
			var rsh_mx: float = rsh_sx - rsh_sw * 0.3 \
				+ float(rsh_k) * rsh_sw * 0.3
			var rsh_mpts := PackedVector2Array()
			for rsh_j in 14:
				var rsh_a3: float = float(rsh_j) / 14.0 * TAU
				rsh_mpts.append(center + Vector2(rsh_mx + cos(rsh_a3) * 14.0,
					rsh_sy + 4.0 + sin(rsh_a3) * 6.0))
			c.draw_polygon(rsh_mpts,
				PackedColorArray([Color(0.34, 0.68, 0.38, 0.9)]))
		if rsh_kind == 2:
			var rsh_crack := PackedVector2Array()
			for rsh_k in 5:
				rsh_crack.append(center + Vector2(
					rsh_sx - 30.0 + float(rsh_k) * 15.0,
					rsh_sy + (2.0 if rsh_k % 2 == 0 else 16.0)))
			c.draw_polyline(rsh_crack, Color(0.16, 0.15, 0.20), 4.0, true)
			# sink timer ring nearly run out
			var rsh_ring: Vector2 = center + Vector2(rsh_sx, rsh_sy - 42)
			c.draw_circle(rsh_ring, 20.0, Color(0.05, 0.25, 0.32, 0.78))
			var rsh_rem: float = 0.22 + 0.14 * sin(time_alive * 2.6)
			c.draw_arc(rsh_ring, 15.0, -PI / 2.0,
				-PI / 2.0 + TAU * rsh_rem, 22,
				Color(0.94, 0.36, 0.28), 7.0, true)
			dtext(c, "!", rsh_ring, 28, Color(0.94, 0.36, 0.28))
	# the frog on the middle stone, bounce chevrons above
	var rsh_frog: Vector2 = center + Vector2(-6, 42) \
		+ Vector2(0, sin(time_alive * 2.2 + 1.6) * 3.0)
	var rsh_lift: float = sin(time_alive * 5.0) * 5.0
	for rsh_k in 2:
		var rsh_cy2: float = rsh_frog.y - 96.0 - float(rsh_k) * 26.0 + rsh_lift
		c.draw_polyline(PackedVector2Array([
			Vector2(rsh_frog.x - 24, rsh_cy2 + 13),
			Vector2(rsh_frog.x, rsh_cy2 - 11),
			Vector2(rsh_frog.x + 24, rsh_cy2 + 13)]),
			Color(accent2(), 0.92 - float(rsh_k) * 0.3), 8.0, true)
	var rsh_bpts := PackedVector2Array()
	for rsh_k in 22:
		var rsh_a4: float = float(rsh_k) / 22.0 * TAU
		rsh_bpts.append(rsh_frog + Vector2(cos(rsh_a4) * 38.0,
			-24.0 + sin(rsh_a4) * 30.0))
	c.draw_polygon(rsh_bpts, PackedColorArray([Color(0.32, 0.78, 0.38)]))
	var rsh_belly := PackedVector2Array()
	for rsh_k in 20:
		var rsh_a5: float = float(rsh_k) / 20.0 * TAU
		rsh_belly.append(rsh_frog + Vector2(cos(rsh_a5) * 23.0,
			-14.0 + sin(rsh_a5) * 19.0))
	c.draw_polygon(rsh_belly, PackedColorArray([Color(0.88, 0.96, 0.72)]))
	c.draw_circle(rsh_frog + Vector2(-34, 0), 10.0, Color(0.22, 0.60, 0.30))
	c.draw_circle(rsh_frog + Vector2(34, 0), 10.0, Color(0.22, 0.60, 0.30))
	for rsh_side in [-1.0, 1.0]:
		var rsh_eye: Vector2 = rsh_frog + Vector2(rsh_side * 18, -52)
		c.draw_circle(rsh_eye, 13.0, Color(0.32, 0.78, 0.38))
		c.draw_circle(rsh_eye, 9.5, Color.WHITE)
		c.draw_circle(rsh_eye + Vector2(rsh_side * 2, 1), 5.0,
			Color(0.10, 0.14, 0.12))
		c.draw_circle(rsh_eye + Vector2(rsh_side * 2 - 2, -2), 2.2, Color.WHITE)
	c.draw_arc(rsh_frog + Vector2(0, -32), 17.0, 0.2 * PI, 0.8 * PI, 16,
		Color(0.16, 0.42, 0.24), 4.5, true)
	c.draw_circle(rsh_frog + Vector2(-27, -28), 7.5,
		Color(0.98, 0.62, 0.58, 0.75))
	c.draw_circle(rsh_frog + Vector2(27, -28), 7.5,
		Color(0.98, 0.62, 0.58, 0.75))
	# hopper mid-leap off the first stone
	var rsh_kid: Vector2 = center + Vector2(-104, -38) \
		+ Vector2(0, sin(time_alive * 3.4) * 7.0)
	c.draw_line(rsh_kid + Vector2(-6, 26), rsh_kid + Vector2(-26, 52),
		Color(0.96, 0.76, 0.58), 13.0, true)
	c.draw_line(rsh_kid + Vector2(8, 26), rsh_kid + Vector2(30, 46),
		Color(0.96, 0.76, 0.58), 13.0, true)
	c.draw_circle(rsh_kid + Vector2(-30, 56), 10.0, Color(0.98, 0.80, 0.20))
	c.draw_circle(rsh_kid + Vector2(36, 50), 10.0, Color(0.98, 0.80, 0.20))
	var rsh_body := PackedVector2Array()
	for rsh_k in 20:
		var rsh_a6: float = float(rsh_k) / 20.0 * TAU
		rsh_body.append(rsh_kid + Vector2(cos(rsh_a6) * 25.0,
			6.0 + sin(rsh_a6) * 27.0))
	c.draw_polygon(rsh_body, PackedColorArray([Color(0.96, 0.58, 0.18)]))
	c.draw_line(rsh_kid + Vector2(-18, -6), rsh_kid + Vector2(-40, -34),
		Color(0.96, 0.76, 0.58), 12.0, true)
	c.draw_line(rsh_kid + Vector2(18, -6), rsh_kid + Vector2(40, -34),
		Color(0.96, 0.76, 0.58), 12.0, true)
	c.draw_circle(rsh_kid + Vector2(-42, -38), 8.5, Color(0.96, 0.76, 0.58))
	c.draw_circle(rsh_kid + Vector2(42, -38), 8.5, Color(0.96, 0.76, 0.58))
	var rsh_head: Vector2 = rsh_kid + Vector2(4, -34)
	c.draw_circle(rsh_head, 22.0, Color(0.96, 0.76, 0.58))
	c.draw_circle(rsh_head + Vector2(12, -2), 4.2, Color(0.12, 0.10, 0.12))
	c.draw_arc(rsh_head + Vector2(9, 5), 7.0, 0.3, PI - 0.7, 10,
		Color(0.55, 0.32, 0.20), 3.0, true)
	c.draw_arc(rsh_head + Vector2(0, -6), 22.0, PI * 0.95, PI * 2.05, 20,
		Color(0.22, 0.62, 0.36), 15.0, true)
	c.draw_circle(rsh_head + Vector2(0, -26), 5.5, Color(0.98, 0.80, 0.20))
	# dragonfly + far-bank flag
	var rsh_fly: Vector2 = center + Vector2(86, -72) \
		+ Vector2(sin(time_alive * 2.8) * 10.0, cos(time_alive * 3.6) * 7.0)
	for rsh_side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([rsh_fly,
			rsh_fly + Vector2(rsh_side * 30, -20),
			rsh_fly + Vector2(rsh_side * 38, -4)]),
			PackedColorArray([Color(0.85, 0.96, 1.0, 0.80)]))
	for rsh_k in 4:
		c.draw_circle(rsh_fly + Vector2(0, float(rsh_k) * 9.0),
			7.5 - float(rsh_k) * 1.1, Color(0.16, 0.62, 0.72))
	c.draw_circle(rsh_fly + Vector2(0, -11), 9.0, Color(0.14, 0.52, 0.62))
	c.draw_circle(rsh_fly + Vector2(-6, -14), 4.5, Color(0.10, 0.20, 0.28))
	c.draw_circle(rsh_fly + Vector2(6, -14), 4.5, Color(0.10, 0.20, 0.28))
	var rsh_flag: Vector2 = center + Vector2(158, 50)
	c.draw_line(rsh_flag, rsh_flag + Vector2(0, -104),
		Color(0.45, 0.32, 0.18), 7.0, true)
	var rsh_wave: float = sin(time_alive * 6.5) * 6.0
	c.draw_polygon(PackedVector2Array([rsh_flag + Vector2(0, -104),
		rsh_flag + Vector2(56, -90 + rsh_wave),
		rsh_flag + Vector2(0, -74)]), PackedColorArray([accent()]))
	c.draw_polygon(star_points(rsh_flag + Vector2(19, -89 + rsh_wave * 0.4),
		10.0, 4.5), PackedColorArray([Color.WHITE]))
