# Cave Lantern Platformer — an explorer crosses pitch-black caves
# carrying a lantern. Twist: platforms, spikes and gems are only
# revealed inside the lantern's light, and the oil is always
# draining — the light circle shrinks as it burns. Oil flasks sit
# on risky side ledges over pits and spike beds, so topping up
# means leaving the safe path. Reach the exit door of each of the
# eight hand-built caves.
extends "res://scripts/core.gd"

const GRAV := 1900.0
const RUN_SPEED := 335.0
const JUMP_VY := -885.0

# Hand-designed caves. plats are [x, top, width]; the first "path"
# entries are the main route in order, any after that are risky
# side ledges. spikes are [x, platform_top, width], gems/flasks
# are [x, y] centres, door is [x, platform_top], check is the
# checkpoint platform index on the main path.
const LEVELS: Array = [
	{ # 1 — first descent: gentle gaps, one spike bed, flask ledges
		"start": [170.0, 560.0], "door": [2480.0, 560.0], "check": 3, "path": 6,
		"plats": [[40, 560, 420], [560, 560, 320], [970, 500, 360],
			[1420, 560, 320], [1830, 500, 300], [2220, 560, 430],
			[700, 442, 150], [1070, 382, 150]],
		"spikes": [[1130, 500, 96]],
		"gems": [[510, 442], [720, 502], [925, 422], [1050, 442],
			[1375, 442], [1580, 502], [1785, 422], [1980, 442],
			[2175, 442]],
		"flasks": [[775, 408], [1145, 348]],
	},
	{ # 2 — the shaft: climb in zigzags, flasks over the drop
		"start": [170.0, 600.0], "door": [2800.0, 330.0], "check": 3, "path": 7,
		"plats": [[40, 600, 400], [540, 540, 280], [910, 470, 280],
			[1280, 540, 360], [1730, 470, 280], [2100, 400, 360],
			[2550, 330, 420], [640, 422, 140], [1790, 352, 140]],
		"spikes": [[1440, 540, 96], [2260, 400, 90]],
		"gems": [[490, 482], [680, 482], [865, 412], [1050, 412],
			[1235, 462], [1360, 482], [1685, 412], [1870, 412],
			[2055, 342], [2180, 342], [2505, 272]],
		"flasks": [[710, 388], [1860, 318]],
	},
	{ # 3 — spike gallery: a spike bed on nearly every stone
		"start": [170.0, 540.0], "door": [3440.0, 540.0], "check": 4, "path": 8,
		"plats": [[40, 540, 400], [540, 540, 360], [990, 480, 340],
			[1420, 540, 360], [1870, 480, 340], [2300, 540, 360],
			[2750, 480, 340], [3180, 540, 420],
			[1050, 362, 140], [2360, 422, 140]],
		"spikes": [[700, 540, 96], [1150, 480, 90], [1580, 540, 96],
			[2030, 480, 90], [2460, 540, 96], [2910, 480, 84]],
		"gems": [[490, 422], [620, 482], [945, 402], [1070, 422],
			[1375, 422], [1500, 482], [1825, 402], [1950, 422],
			[2255, 422], [2380, 482], [2705, 402], [2830, 422],
			[3135, 422]],
		"flasks": [[1120, 328], [2430, 388]],
	},
	{ # 4 — long dark: wide gaps, flask ledges far off the path
		"start": [170.0, 500.0], "door": [3120.0, 500.0], "check": 3, "path": 7,
		"plats": [[40, 500, 420], [620, 560, 280], [1060, 480, 360],
			[1510, 560, 280], [1950, 480, 360], [2400, 560, 280],
			[2840, 500, 460], [700, 442, 140], [2480, 442, 140]],
		"spikes": [[1220, 480, 90], [2110, 480, 90]],
		"gems": [[540, 442], [760, 502], [980, 442], [1140, 422],
			[1465, 442], [1650, 502], [1870, 442], [2030, 422],
			[2355, 442], [2540, 502], [2760, 442]],
		"flasks": [[770, 408], [2550, 408], [1650, 442]],
	},
	{ # 5 — the chimney: steep climb, then a long fall to the door
		"start": [170.0, 610.0], "door": [3080.0, 560.0], "check": 4, "path": 8,
		"plats": [[40, 610, 380], [520, 540, 260], [870, 465, 260],
			[1220, 390, 260], [1570, 315, 260], [1920, 390, 360],
			[2370, 470, 360], [2820, 560, 420],
			[930, 347, 130], [1630, 197, 140]],
		"spikes": [[2080, 390, 90], [2530, 470, 90]],
		"gems": [[470, 492], [650, 482], [825, 407], [1000, 407],
			[1175, 332], [1350, 332], [1525, 257], [1700, 257],
			[1875, 277], [2000, 332], [2325, 392], [2450, 412],
			[2775, 452]],
		"flasks": [[995, 313], [1700, 163]],
	},
	{ # 6 — twin ledges: flasks on both risky detours
		"start": [170.0, 560.0], "door": [3260.0, 560.0], "check": 4, "path": 8,
		"plats": [[40, 560, 400], [540, 500, 280], [910, 560, 360],
			[1360, 500, 280], [1730, 560, 360], [2180, 500, 280],
			[2550, 560, 360], [3000, 560, 420],
			[620, 382, 140], [2260, 382, 140]],
		"spikes": [[1070, 560, 100], [1890, 560, 100], [2710, 560, 100]],
		"gems": [[490, 442], [670, 442], [865, 442], [990, 502],
			[1315, 442], [1490, 442], [1685, 442], [1810, 502],
			[2135, 442], [2310, 442], [2505, 442], [2630, 502],
			[2955, 442]],
		"flasks": [[690, 348], [2330, 348]],
	},
	{ # 7 — the teeth: spike beds under every landing
		"start": [170.0, 520.0], "door": [3950.0, 520.0], "check": 4, "path": 9,
		"plats": [[40, 520, 400], [540, 580, 360], [990, 510, 360],
			[1440, 580, 360], [1890, 510, 360], [2340, 580, 360],
			[2790, 510, 360], [3240, 580, 360], [3690, 520, 420],
			[1050, 392, 140], [2850, 392, 140]],
		"spikes": [[700, 580, 90], [1150, 510, 90], [1600, 580, 90],
			[2050, 510, 90], [2500, 580, 90], [2950, 510, 90],
			[3400, 580, 90]],
		"gems": [[490, 462], [620, 522], [945, 452], [1070, 452],
			[1395, 452], [1520, 522], [1845, 452], [1970, 452],
			[2295, 452], [2420, 522], [2745, 452], [2870, 452],
			[3195, 452], [3320, 522], [3645, 462]],
		"flasks": [[1120, 358], [2920, 358]],
	},
	{ # 8 — deepest dark: longest cave, fastest oil burn
		"start": [170.0, 580.0], "door": [3720.0, 440.0], "check": 4, "path": 9,
		"plats": [[40, 580, 400], [540, 520, 280], [910, 580, 360],
			[1360, 500, 280], [1730, 570, 360], [2180, 490, 280],
			[2550, 560, 360], [3000, 480, 360], [3450, 440, 520],
			[970, 462, 140], [2610, 442, 140], [2240, 372, 140]],
		"spikes": [[1070, 580, 96], [1890, 570, 96], [2710, 560, 96],
			[3160, 480, 90]],
		"gems": [[490, 462], [670, 462], [865, 462], [990, 522],
			[1315, 442], [1490, 442], [1685, 442], [1810, 512],
			[2135, 432], [2310, 432], [2505, 442], [2630, 502],
			[2955, 422], [3080, 422], [3405, 382]],
		"flasks": [[1040, 428], [2680, 408], [2310, 338]],
	},
]

var plats: Array = []    # {x, y, w, seed}
var spikes: Array = []   # {x, y, w}
var gems: Array = []     # {x, y, taken, phase}
var flasks: Array = []   # {x, y, taken, phase}
var path_n: int = 0
var door_pos := Vector2.ZERO
var check_plat: int = 0
var check_done: bool = false
var px: float = 170.0
var py: float = 560.0
var vx: float = 0.0
var vy: float = 0.0
var grounded: bool = true
var ground_plat: int = 0
var respawn_plat: int = 0
var run_left: bool = false
var run_right: bool = false
var jump_held: bool = false
var coyote: float = 0.0
var jump_buffer: float = 0.0
var face_dir: int = 1
var hearts: int = 3
var gems_got: int = 0
var oil: float = 100.0
var oil_warned: bool = false
var cam: float = 0.0
var world_w: float = 2600.0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var run_phase: float = 0.0
var popup_side: int = 1
var bot_target: int = 1
var bot_short_jump: float = 0.0
var bot_air_brake: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Cave Lantern Platformer", "subtitle": "Trust the light. Mind the oil.",
		"howto": "You are an explorer crossing pitch-black caves with a single lantern. Platforms, spikes and gems only appear inside its light — beyond the glow there are just faint silhouettes.\n\nHold the arrow buttons to run, tap JUMP to leap gaps and spike beds (hold JUMP for a higher leap). You can also tap the upper screen to jump.\n\nThe oil is always draining and the light circle shrinks as it burns. Oil flasks wait on risky side ledges over pits and spikes — detour to refill, or your lantern dies and costs a heart. Falling or landing on spikes also costs a heart; you have three. Reach the glowing exit door of each of the eight caves.",
		"hint": "Arrows run, JUMP leaps gaps!", "motif": "cavelantern", "has_levels": true,
		"bg_top": Color(0.03, 0.04, 0.10), "bg_bot": Color(0.07, 0.06, 0.14),
		"accent": Color(1.0, 0.72, 0.28), "accent2": Color(0.45, 0.92, 0.85),
		"panel": Color(0.08, 0.08, 0.18, 0.94), }

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func left_rect() -> Rect2:
	return Rect2(22.0, H() - 128.0, 118.0, 104.0)

func right_rect() -> Rect2:
	return Rect2(156.0, H() - 128.0, 118.0, 104.0)

func jump_rect() -> Rect2:
	return Rect2(W() - 196.0, H() - 140.0, 174.0, 116.0)

func cave_index() -> int:
	return (level - 1) % LEVELS.size()

func oil_drain() -> float:
	# deeper caves (and repeat laps past cave 8) burn oil faster
	return 2.0 + float(cave_index()) * 0.18 \
		+ float(maxi(0, level - LEVELS.size())) * 0.10

func light_radius() -> float:
	var flicker: float = sin(game_t * 11.0) * 5.0 + sin(game_t * 23.7) * 3.0
	return lerpf(165.0, 445.0, clampf(oil / 100.0, 0.0, 1.0)) + flicker

func light_centre() -> Vector2:
	return Vector2(px - cam + float(face_dir) * 30.0, py - 52.0)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	plats.clear()
	spikes.clear()
	gems.clear()
	flasks.clear()
	hearts = 3
	gems_got = 0
	oil = 100.0
	oil_warned = false
	game_t = 0.0
	finished = false
	invuln_t = 0.0
	check_done = false
	run_left = false
	run_right = false
	jump_held = false
	vx = 0.0
	vy = 0.0
	face_dir = 1
	popup_side = 1
	bot_target = 1
	var def: Dictionary = LEVELS[cave_index()]
	path_n = int(def["path"])
	check_plat = int(def["check"])
	var door_arr: Array = def["door"]
	door_pos = Vector2(float(door_arr[0]), float(door_arr[1]))
	world_w = door_pos.x + 320.0
	for p in def["plats"]:
		var pa: Array = p
		plats.append({"x": float(pa[0]), "y": float(pa[1]),
			"w": float(pa[2]), "seed": rng.randf() * 100.0})
	for s in def["spikes"]:
		var sa: Array = s
		spikes.append({"x": float(sa[0]), "y": float(sa[1]), "w": float(sa[2])})
	for g in def["gems"]:
		var ga: Array = g
		gems.append({"x": float(ga[0]), "y": float(ga[1]), "taken": false,
			"phase": rng.randf() * TAU})
	for f in def["flasks"]:
		var fa: Array = f
		flasks.append({"x": float(fa[0]), "y": float(fa[1]), "taken": false,
			"phase": rng.randf() * TAU})
	var start_arr: Array = def["start"]
	px = float(start_arr[0])
	py = float(start_arr[1])
	grounded = true
	ground_plat = 0
	respawn_plat = 0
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
	sfx("bounce", 1.02)
	burst(Vector2(px - cam, py - 2.0), Color(0.75, 0.72, 0.85, 0.7), 7, 120.0)

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	invuln_t = maxf(0.0, invuln_t - delta)
	coyote = maxf(0.0, coyote - delta)
	jump_buffer = maxf(0.0, jump_buffer - delta)
	# the twist: oil always drains, shrinking the light
	oil -= oil_drain() * delta
	if oil < 28.0 and not oil_warned:
		oil_warned = true
		popup(Vector2(W() * 0.5, 196.0), "OIL LOW — find a flask!",
			Color(1.0, 0.62, 0.42))
		sfx("fail", 1.25)
	if oil <= 0.0:
		oil = 0.0
		hurt("The lantern died in the dark.")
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
	check_pickups()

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
		var plat: Dictionary = plats[ground_plat]
		var gx: float = float(plat["x"])
		var gw: float = float(plat["w"])
		py = float(plat["y"])
		vy = 0.0
		if px < gx + 16.0 or px > gx + gw - 16.0:
			# walked off the edge — but a neighbouring platform at
			# the same height catches the step
			var caught: int = plat_at(px, py)
			if caught >= 0:
				ground_plat = caught
				py = float(plats[caught]["y"])
			else:
				grounded = false
				vy = 0.0
	else:
		if vy >= 0.0:
			for i in plats.size():
				var plat2: Dictionary = plats[i]
				var gx2: float = float(plat2["x"])
				var gw2: float = float(plat2["w"])
				var gy2: float = float(plat2["y"])
				if px >= gx2 + 6.0 and px <= gx2 + gw2 - 6.0 \
						and prev_py <= gy2 + 14.0 and py >= gy2:
					land_on(i)
					break
		if py > H() + 70.0:
			hurt("You fell into the dark.")
			return
	# spikes bite whether you land on them or walk into them
	if invuln_t <= 0.0 and grounded:
		for sp in spikes:
			var spike: Dictionary = sp
			if absf(py - float(spike["y"])) < 6.0 \
					and px > float(spike["x"]) + 8.0 \
					and px < float(spike["x"]) + float(spike["w"]) - 8.0:
				hurt("Spikes in the dark!")
				return
	check_door()

func plat_at(x: float, y: float) -> int:
	for i in plats.size():
		var plat: Dictionary = plats[i]
		if absf(float(plat["y"]) - y) < 8.0 \
				and x >= float(plat["x"]) + 6.0 \
				and x <= float(plat["x"]) + float(plat["w"]) - 6.0:
			return i
	return -1

func land_on(i: int) -> void:
	var was_air: bool = not grounded
	grounded = true
	ground_plat = i
	vy = 0.0
	py = float(plats[i]["y"])
	if was_air:
		sfx("pop", 0.92)
		burst(Vector2(px - cam, py - 2.0), Color(0.75, 0.72, 0.85, 0.6), 8, 130.0)
	if i == check_plat and not check_done:
		check_done = true
		respawn_plat = i
		add_score(50, Vector2(px - cam, py - 150.0), accent2())
		popup(Vector2(px - cam, py - 196.0), "CHECKPOINT", accent2())
		sfx("success", 1.1)
	elif i < path_n and i > respawn_plat:
		# respawn on the furthest main-path stone reached
		respawn_plat = i

func check_door() -> void:
	if finished or not grounded:
		return
	if absf(px - door_pos.x) < 44.0 and absf(py - door_pos.y) < 8.0:
		finished = true
		var bonus: int = 250 + hearts * 100 + int(oil) * 2
		add_score(bonus, Vector2(px - cam, py - 190.0), Color(1.0, 0.86, 0.35))
		burst(Vector2(px - cam, py - 90.0), Color(1.0, 0.80, 0.40), 36, 340.0)
		burst(Vector2(px - cam - 80.0, py - 130.0), accent2(), 22, 280.0)
		sfx("levelup", 1.0)
		game_over(true, "Cave %d cleared! Gems %d, oil %d%%, hearts %d." \
			% [cave_index() + 1, gems_got, int(oil), hearts])

func hurt(why: String) -> void:
	if finished:
		return
	hearts -= 1
	do_shake(10.0)
	buzz(70)
	sfx("hit", 0.85)
	burst(Vector2(px - cam, py - 50.0), Color(1.0, 0.62, 0.40), 18, 260.0)
	if hearts <= 0:
		finished = true
		game_over(false, "%s Gems %d of %d." % [why, gems_got, gems.size()])
		return
	popup(Vector2(W() * 0.5, 196.0), "OUCH! %d hearts left" % hearts,
		Color(1.0, 0.62, 0.5))
	var plat: Dictionary = plats[respawn_plat]
	px = float(plat["x"]) + 54.0
	py = float(plat["y"])
	vx = 0.0
	vy = 0.0
	grounded = true
	ground_plat = respawn_plat
	run_left = false
	run_right = false
	jump_held = false
	invuln_t = 1.2
	# relight with a mercy refill so the cave stays readable
	oil = maxf(oil, 55.0)
	oil_warned = false
	bot_target = mini(respawn_plat + 1, path_n - 1)

func check_pickups() -> void:
	var centre := Vector2(px, py - 44.0)
	for g in gems:
		var gem: Dictionary = g
		if bool(gem["taken"]):
			continue
		var p := Vector2(float(gem["x"]), float(gem["y"]))
		if centre.distance_to(p) < 64.0:
			gem["taken"] = true
			gems_got += 1
			popup_side = -popup_side
			add_score(40, Vector2(p.x - cam + float(popup_side) * 56.0,
				p.y - 44.0 - float(gems_got % 2) * 34.0), accent2())
			burst(Vector2(p.x - cam, p.y), accent2(), 14, 220.0)
			sfx("collect", 1.0 + float(gems_got % 8) * 0.05)
	for f in flasks:
		var flask: Dictionary = f
		if bool(flask["taken"]):
			continue
		var p2 := Vector2(float(flask["x"]), float(flask["y"]))
		if centre.distance_to(p2) < 66.0:
			flask["taken"] = true
			oil = minf(100.0, oil + 45.0)
			oil_warned = false
			add_score(30, Vector2(p2.x - cam, p2.y - 96.0), accent())
			popup(Vector2(p2.x - cam, p2.y - 142.0), "OIL +45", accent())
			burst(Vector2(p2.x - cam, p2.y), accent(), 20, 260.0)
			sfx("success", 1.15)
			buzz(25)

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hearts else "♡")
	return "%s  Gems %d" % [hearts_s, gems_got]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 24:
		var a: float = float(i) / 24.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	draw_cave_back(c)
	for i in plats.size():
		draw_platform(c, i)
	for sp in spikes:
		draw_spikes(c, sp)
	draw_door(c)
	for g in gems:
		var gem: Dictionary = g
		if bool(gem["taken"]):
			continue
		var p := Vector2(float(gem["x"]) - cam,
			float(gem["y"]) + sin(game_t * 3.0 + float(gem["phase"])) * 6.0)
		if p.x > -70.0 and p.x < w + 70.0:
			draw_gem(c, p, 1.0)
	for f in flasks:
		var flask: Dictionary = f
		if bool(flask["taken"]):
			continue
		var p2 := Vector2(float(flask["x"]) - cam,
			float(flask["y"]) + sin(game_t * 2.6 + float(flask["phase"])) * 5.0)
		if p2.x > -70.0 and p2.x < w + 70.0:
			draw_flask(c, p2, 1.0)
	draw_explorer(c)
	# darkness: everything outside the lantern light fades to a
	# faint silhouette; the gradient ring is the light's edge
	draw_darkness(c)
	# faint glints through the dark so goals stay findable
	draw_glints(c)
	# warm halo inside the light
	var lc: Vector2 = light_centre()
	var lr: float = light_radius()
	c.draw_circle(lc, lr * 0.82, Color(1.0, 0.72, 0.30, 0.07))
	c.draw_circle(lc, lr * 0.52, Color(1.0, 0.78, 0.38, 0.10))
	c.draw_circle(lc, lr * 0.26, Color(1.0, 0.84, 0.48, 0.12))
	draw_controls(c)
	draw_oil_bar(c)
	# cave progress dots under the HUD
	var dots_w: float = float(path_n - 1) * 32.0
	for i in path_n:
		var dp := Vector2(w * 0.5 - dots_w * 0.5 + float(i) * 32.0, 128.0)
		var dc: Color = Color(1, 1, 1, 0.40)
		if i < respawn_plat or (check_done and i <= check_plat):
			dc = accent2()
		elif grounded and i == ground_plat:
			dc = Color(1.0, 0.86, 0.35)
		c.draw_circle(dp, 7.5, dc)
	# door direction glint when it is off-screen
	var door_sx: float = door_pos.x - cam
	if door_sx > w - 40.0:
		var ap := Vector2(w - 52.0, 196.0 + sin(game_t * 5.0) * 7.0)
		c.draw_circle(ap, 34.0, Color(accent(), 0.30))
		draw_flask(c, ap, 0.8)
		c.draw_polygon(PackedVector2Array([ap + Vector2(30, -16),
			ap + Vector2(30, 16), ap + Vector2(54, 0)]),
			PackedColorArray([accent()]))

func draw_cave_back(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# far rock wall with strata bands (slow parallax)
	for i in 5:
		var by: float = 90.0 + float(i) * 128.0
		c.draw_rect(Rect2(0, by, w, 64.0),
			Color(0.10, 0.10, 0.20) if i % 2 == 0 else Color(0.13, 0.12, 0.24))
	# stalactites from the ceiling, stalagmites from the floor
	var spacing: float = 150.0
	var first: int = int(floor(cam * 0.55 / spacing))
	for i in range(-1, 11):
		var idx: int = first + i
		var bx: float = float(i) * spacing - fmod(cam * 0.55, spacing) \
			+ hash01(float(idx) * 3.0) * 60.0
		var len1: float = 90.0 + hash01(float(idx) * 7.0) * 150.0
		var wid: float = 44.0 + hash01(float(idx) * 11.0) * 40.0
		c.draw_polygon(PackedVector2Array([Vector2(bx - wid, -6),
			Vector2(bx + wid, -6), Vector2(bx + wid * 0.18, len1)]),
			PackedColorArray([Color(0.16, 0.15, 0.28)]))
		c.draw_polygon(PackedVector2Array([Vector2(bx - wid * 0.4, -6),
			Vector2(bx + wid * 0.3, -6), Vector2(bx + wid * 0.10, len1 * 0.72)]),
			PackedColorArray([Color(0.22, 0.20, 0.36)]))
		var len2: float = 60.0 + hash01(float(idx) * 17.0) * 110.0
		var bx2: float = bx + 70.0
		c.draw_polygon(PackedVector2Array([Vector2(bx2 - wid * 0.8, h + 6),
			Vector2(bx2 + wid * 0.8, h + 6), Vector2(bx2, h - len2)]),
			PackedColorArray([Color(0.14, 0.13, 0.25)]))
	# crystal clusters glowing faintly in the rock
	for i in range(-1, 6):
		var idx2: int = int(floor(cam * 0.4 / 340.0)) + i
		var cx2: float = float(i) * 340.0 - fmod(cam * 0.4, 340.0) \
			+ hash01(float(idx2) * 23.0) * 160.0
		var cy2: float = 180.0 + hash01(float(idx2) * 29.0) * 380.0
		var ccol: Color = accent2() if idx2 % 2 == 0 else Color(0.72, 0.55, 0.98)
		for k in 3:
			var kx: float = cx2 + (float(k) - 1.0) * 20.0
			var kh: float = 34.0 + hash01(float(idx2 * 5 + k)) * 30.0
			c.draw_polygon(PackedVector2Array([Vector2(kx - 11, cy2),
				Vector2(kx + 11, cy2), Vector2(kx + (float(k) - 1.0) * 6.0, cy2 - kh)]),
				PackedColorArray([Color(ccol, 0.55)]))
	# drifting dust motes
	for i in 26:
		var mx: float = fmod(float(i) * 173.0 - cam * 0.8 + game_t * 14.0, w + 40.0) - 20.0
		var my: float = 110.0 + hash01(float(i) * 31.0) * (h - 220.0) \
			+ sin(game_t * 1.4 + float(i)) * 9.0
		c.draw_circle(Vector2(mx, my), 2.6, Color(1.0, 0.90, 0.70, 0.35))

func draw_platform(c: Control, idx: int) -> void:
	var plat: Dictionary = plats[idx]
	var gx: float = float(plat["x"]) - cam
	var gy: float = float(plat["y"])
	var gw: float = float(plat["w"])
	if gx + gw < -60.0 or gx > W() + 60.0:
		return
	var seed_v: float = float(plat["seed"])
	var rock := Color(0.34, 0.30, 0.46)
	var rock_dark := Color(0.22, 0.20, 0.34)
	# tapered rock shelf hanging into the dark
	var depth: float = 54.0 + hash01(seed_v) * 36.0
	c.draw_polygon(PackedVector2Array([Vector2(gx, gy), Vector2(gx + gw, gy),
		Vector2(gx + gw - 34.0, gy + depth), Vector2(gx + gw * 0.55, gy + depth + 26.0),
		Vector2(gx + 30.0, gy + depth)]), PackedColorArray([rock_dark]))
	c.draw_polygon(PackedVector2Array([Vector2(gx, gy), Vector2(gx + gw, gy),
		Vector2(gx + gw - 16.0, gy + 30.0), Vector2(gx + 14.0, gy + 30.0)]),
		PackedColorArray([rock]))
	# lit top edge + stone seams
	c.draw_rect(Rect2(gx - 4.0, gy - 7.0, gw + 8.0, 11.0), Color(0.52, 0.47, 0.68))
	c.draw_rect(Rect2(gx - 4.0, gy - 7.0, gw + 8.0, 4.0), Color(0.72, 0.66, 0.88))
	var sx: float = gx + 36.0 + hash01(seed_v * 3.0) * 30.0
	while sx < gx + gw - 20.0:
		c.draw_line(Vector2(sx, gy + 6.0), Vector2(sx - 7.0, gy + 30.0),
			rock_dark, 4.0, true)
		sx += 62.0 + hash01(sx) * 40.0
	# moss tufts + tiny mushrooms on the top
	for k in 4:
		var mx: float = gx + 30.0 + hash01(seed_v + float(k) * 13.0) * (gw - 60.0)
		if hash01(seed_v + float(k) * 7.0) > 0.45:
			for b in 3:
				var lean: float = (float(b) - 1.0) * 6.0
				c.draw_line(Vector2(mx, gy - 6.0),
					Vector2(mx + lean, gy - 22.0), Color(0.30, 0.72, 0.50), 4.0, true)
		else:
			c.draw_rect(Rect2(mx - 3.0, gy - 18.0, 6.0, 12.0), Color(0.92, 0.88, 0.80))
			c.draw_arc(Vector2(mx, gy - 18.0), 11.0, PI, TAU, 12,
				Color(0.45, 0.92, 0.85), 9.0, true)
	# checkpoint flag
	if idx == check_plat:
		var fx: float = gx + 44.0
		c.draw_line(Vector2(fx, gy - 6.0), Vector2(fx, gy - 92.0),
			Color(0.45, 0.34, 0.22), 7.0, true)
		var wave: float = sin(game_t * 6.0) * 5.0
		var fcol: Color = accent2() if check_done else Color(0.55, 0.58, 0.70)
		c.draw_polygon(PackedVector2Array([Vector2(fx, gy - 92.0),
			Vector2(fx + 52.0, gy - 78.0 + wave), Vector2(fx, gy - 62.0)]),
			PackedColorArray([fcol]))

func draw_spikes(c: Control, sp: Dictionary) -> void:
	var sx: float = float(sp["x"]) - cam
	var sy: float = float(sp["y"])
	var sw: float = float(sp["w"])
	if sx + sw < -60.0 or sx > W() + 60.0:
		return
	var n: int = maxi(3, int(sw / 22.0))
	for i in n:
		var bx: float = sx + float(i) * sw / float(n)
		var bw: float = sw / float(n)
		c.draw_polygon(PackedVector2Array([Vector2(bx, sy - 4.0),
			Vector2(bx + bw, sy - 4.0), Vector2(bx + bw * 0.5, sy - 46.0)]),
			PackedColorArray([Color(0.78, 0.80, 0.90)]))
		c.draw_polygon(PackedVector2Array([Vector2(bx + bw * 0.5, sy - 4.0),
			Vector2(bx + bw, sy - 4.0), Vector2(bx + bw * 0.5, sy - 46.0)]),
			PackedColorArray([Color(0.55, 0.58, 0.72)]))
		c.draw_circle(Vector2(bx + bw * 0.5, sy - 46.0), 3.5,
			Color(0.98, 0.42, 0.38))

func draw_door(c: Control) -> void:
	var dx: float = door_pos.x - cam
	var dy: float = door_pos.y
	if dx < -160.0 or dx > W() + 160.0:
		return
	# stone arch + wooden door with light spilling from the seams
	c.draw_rect(Rect2(dx - 62.0, dy - 178.0, 124.0, 178.0), Color(0.30, 0.27, 0.42))
	c.draw_arc(Vector2(dx, dy - 178.0), 62.0, PI, TAU, 24, Color(0.30, 0.27, 0.42), 26.0, true)
	c.draw_arc(Vector2(dx, dy - 178.0), 66.0, PI, TAU, 24, Color(0.52, 0.47, 0.68), 6.0, true)
	rrect(c, Rect2(dx - 46.0, dy - 168.0, 92.0, 168.0), 10,
		Color(0.48, 0.32, 0.18), Color(0.30, 0.19, 0.10), 4)
	for i in 3:
		var lx: float = dx - 23.0 + float(i) * 23.0
		c.draw_line(Vector2(lx, dy - 164.0), Vector2(lx, dy - 6.0),
			Color(0.34, 0.21, 0.11), 5.0, true)
	c.draw_line(Vector2(dx - 46.0, dy - 120.0), Vector2(dx + 46.0, dy - 120.0),
		Color(0.25, 0.26, 0.34), 10.0, true)
	c.draw_line(Vector2(dx - 46.0, dy - 44.0), Vector2(dx + 46.0, dy - 44.0),
		Color(0.25, 0.26, 0.34), 10.0, true)
	# glowing seams + keyhole + ring handle
	var glow: float = 0.65 + 0.35 * sin(game_t * 3.4)
	c.draw_rect(Rect2(dx - 49.0, dy - 168.0, 4.0, 168.0),
		Color(1.0, 0.82, 0.42, glow))
	c.draw_rect(Rect2(dx + 45.0, dy - 168.0, 4.0, 168.0),
		Color(1.0, 0.82, 0.42, glow))
	c.draw_rect(Rect2(dx - 46.0, dy - 172.0, 92.0, 4.0),
		Color(1.0, 0.82, 0.42, glow))
	c.draw_circle(Vector2(dx + 30.0, dy - 82.0), 13.0, Color(0, 0, 0, 0))
	c.draw_arc(Vector2(dx + 30.0, dy - 82.0), 13.0, 0, TAU, 20,
		Color(0.92, 0.74, 0.32), 6.0, true)
	c.draw_circle(Vector2(dx, dy - 82.0), 7.0, Color(1.0, 0.85, 0.45, glow))
	# EXIT sign with backing pill
	rrect(c, Rect2(dx - 56.0, dy - 252.0, 112.0, 44.0), 14,
		Color(0.08, 0.30, 0.26, 0.92), Color(1.0, 0.85, 0.45), 3)
	dtext(c, "EXIT", Vector2(dx, dy - 230.0), 32, Color(1.0, 0.90, 0.55))
	c.draw_line(Vector2(dx - 40.0, dy - 208.0), Vector2(dx - 40.0, dy - 186.0),
		Color(0.45, 0.34, 0.22), 5.0, true)
	c.draw_line(Vector2(dx + 40.0, dy - 208.0), Vector2(dx + 40.0, dy - 186.0),
		Color(0.45, 0.34, 0.22), 5.0, true)

func draw_gem(c: Control, p: Vector2, sc: float) -> void:
	c.draw_circle(p, 30.0 * sc, Color(accent2(), 0.26))
	var pts := PackedVector2Array([p + Vector2(-17, -14) * sc,
		p + Vector2(17, -14) * sc, p + Vector2(24, 2) * sc,
		p + Vector2(0, 26) * sc, p + Vector2(-24, 2) * sc])
	c.draw_polygon(pts, PackedColorArray([accent2()]))
	c.draw_polygon(PackedVector2Array([p + Vector2(-17, -14) * sc,
		p + Vector2(17, -14) * sc, p + Vector2(24, 2) * sc,
		p + Vector2(-24, 2) * sc]), PackedColorArray([accent2().lightened(0.45)]))
	c.draw_line(p + Vector2(-17, -14) * sc, p + Vector2(0, 26) * sc,
		Color(1, 1, 1, 0.55), 3.0 * sc, true)
	c.draw_line(p + Vector2(17, -14) * sc, p + Vector2(0, 26) * sc,
		Color(0, 0, 0, 0.22), 3.0 * sc, true)
	c.draw_polygon(star_points(p + Vector2(20, -20) * sc, 9.0 * sc, 4.0 * sc),
		PackedColorArray([Color(1, 1, 1, 0.9)]))

func draw_flask(c: Control, p: Vector2, sc: float) -> void:
	c.draw_circle(p, 34.0 * sc, Color(accent(), 0.30))
	# round oil flask with cork and a flame mark
	c.draw_circle(p + Vector2(0, 8) * sc, 21.0 * sc, Color(0.98, 0.62, 0.20))
	c.draw_circle(p + Vector2(0, 12) * sc, 16.0 * sc, Color(1.0, 0.76, 0.30))
	rrect(c, Rect2(p + Vector2(-8, -22) * sc, Vector2(16, 16) * sc),
		int(4.0 * sc), Color(0.72, 0.52, 0.30), Color(0.45, 0.32, 0.16),
		maxi(2, int(3.0 * sc)))
	c.draw_polygon(PackedVector2Array([p + Vector2(0, -6) * sc,
		p + Vector2(8, 8) * sc, p + Vector2(0, 20) * sc,
		p + Vector2(-8, 8) * sc]), PackedColorArray([Color(1.0, 0.92, 0.60)]))
	c.draw_circle(p + Vector2(-8, -2) * sc, 5.0 * sc, Color(1, 1, 1, 0.75))

func draw_explorer(c: Control) -> void:
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
		return
	var sx: float = px - cam
	var feet := Vector2(sx, py)
	if grounded:
		c.draw_polygon(ellipse_pts(feet + Vector2(0, 6), 38.0, 8.0),
			PackedColorArray([Color(0, 0, 0, 0.40)]))
	var f: float = float(face_dir)
	var coat := Color(0.16, 0.52, 0.50)
	var coat_dark := Color(0.11, 0.38, 0.37)
	var skin := Color(0.96, 0.76, 0.58)
	# legs: run cycle, tucked in the air
	for i in 2:
		var hip := feet + Vector2(f * (float(i) * 16.0 - 8.0), -38.0)
		var paw: Vector2
		if grounded and absf(vx) > 30.0:
			var stride: float = sin(run_phase + float(i) * PI) * 24.0
			paw = feet + Vector2(f * stride,
				-maxf(0.0, cos(run_phase + float(i) * PI)) * 14.0)
		elif grounded:
			paw = feet + Vector2(f * (float(i) * 20.0 - 10.0), 0.0)
		else:
			paw = feet + Vector2(f * (14.0 if i == 0 else -16.0), -12.0)
		c.draw_line(hip, paw, Color(0.30, 0.26, 0.38), 14.0, true)
		c.draw_circle(paw + Vector2(f * 5.0, -2.0), 9.0, Color(0.42, 0.28, 0.16))
	# backpack behind the coat
	rrect(c, Rect2(feet + Vector2(-f * 30.0 - 15.0, -86.0), Vector2(30, 44)),
		10, Color(0.78, 0.42, 0.24), Color(0.52, 0.26, 0.14), 3)
	c.draw_circle(feet + Vector2(-f * 30.0, -92.0), 10.0, Color(0.45, 0.72, 0.88))
	# coat body + belt + scarf
	var body_pts := PackedVector2Array()
	for i in 22:
		var a: float = float(i) / 22.0 * TAU
		body_pts.append(feet + Vector2(cos(a) * 25.0, -58.0 + sin(a) * 32.0))
	c.draw_polygon(body_pts, PackedColorArray([coat]))
	c.draw_polygon(PackedVector2Array([feet + Vector2(-24, -34),
		feet + Vector2(24, -34), feet + Vector2(19, -18),
		feet + Vector2(-19, -18)]), PackedColorArray([coat_dark]))
	c.draw_rect(Rect2(feet + Vector2(-24, -52), Vector2(48, 9)),
		Color(0.42, 0.28, 0.16))
	c.draw_circle(feet + Vector2(f * 8.0, -47.0), 6.0, Color(1.0, 0.84, 0.32))
	var scarf_wave: float = sin(game_t * 7.0) * 6.0 - vx * 0.03
	c.draw_polygon(PackedVector2Array([feet + Vector2(-f * 6.0, -84),
		feet + Vector2(-f * 44.0, -76.0 + scarf_wave),
		feet + Vector2(-f * 40.0, -60.0 + scarf_wave),
		feet + Vector2(-f * 4.0, -70)]), PackedColorArray([Color(0.92, 0.36, 0.32)]))
	# head + explorer hat
	var head := feet + Vector2(f * 4.0, -100.0)
	c.draw_circle(head, 21.0, skin)
	c.draw_circle(head + Vector2(f * 12.0, -3.0), 4.2, Color(0.12, 0.10, 0.12))
	c.draw_arc(head + Vector2(f * 10.0, 6.0), 7.0, 0.3, PI - 0.7, 10,
		Color(0.55, 0.32, 0.20), 3.0, true)
	c.draw_circle(head + Vector2(f * 2.0, 7.0), 6.0, Color(0.96, 0.62, 0.52, 0.7))
	c.draw_polygon(ellipse_pts(head + Vector2(0, -14), 34.0, 9.0),
		PackedColorArray([Color(0.72, 0.52, 0.28)]))
	c.draw_arc(head + Vector2(0, -15), 20.0, PI, TAU, 18,
		Color(0.80, 0.60, 0.34), 17.0, true)
	c.draw_rect(Rect2(head + Vector2(-21, -20), Vector2(42, 7)),
		Color(0.48, 0.32, 0.16))
	# arm holding the lantern out front, swinging as you run
	var swing: float = sin(run_phase * 0.9) * 7.0 if grounded else 4.0
	var hand := feet + Vector2(f * 40.0, -56.0 + swing * 0.4)
	c.draw_line(feet + Vector2(f * 16.0, -74.0), hand, coat_dark, 14.0, true)
	c.draw_circle(hand, 9.0, skin)
	var lamp := hand + Vector2(f * 8.0, 26.0 + swing)
	c.draw_line(hand, lamp + Vector2(0, -26), Color(0.25, 0.24, 0.30), 4.0, true)
	draw_lantern(c, lamp, 1.0)
	# trailing arm
	var hand2 := feet + Vector2(-f * 30.0, -48.0 - swing * 0.5)
	c.draw_line(feet + Vector2(-f * 14.0, -72.0), hand2, coat_dark, 13.0, true)
	c.draw_circle(hand2, 8.5, skin)

func draw_lantern(c: Control, p: Vector2, sc: float) -> void:
	var flame: float = 0.85 + 0.15 * sin(game_t * 13.0)
	c.draw_circle(p, 40.0 * sc, Color(1.0, 0.76, 0.34, 0.30 * flame))
	c.draw_arc(p + Vector2(0, -24) * sc, 11.0 * sc, PI, TAU, 14,
		Color(0.30, 0.28, 0.36), 5.0 * sc, true)
	rrect(c, Rect2(p + Vector2(-17, -26) * sc, Vector2(34, 10) * sc),
		int(4.0 * sc), Color(0.32, 0.30, 0.40))
	rrect(c, Rect2(p + Vector2(-15, -17) * sc, Vector2(30, 36) * sc),
		int(6.0 * sc), Color(1.0, 0.84, 0.44), Color(0.32, 0.30, 0.40),
		maxi(2, int(4.0 * sc)))
	c.draw_polygon(PackedVector2Array([p + Vector2(0, -11) * sc,
		p + Vector2(8, 4) * sc, p + Vector2(0, 15) * sc,
		p + Vector2(-8, 4) * sc]),
		PackedColorArray([Color(1.0, 0.62, 0.20)]))
	c.draw_circle(p + Vector2(0, 4) * sc, 5.5 * sc, Color(1.0, 0.96, 0.78))
	rrect(c, Rect2(p + Vector2(-17, 18) * sc, Vector2(34, 9) * sc),
		int(4.0 * sc), Color(0.32, 0.30, 0.40))

func draw_darkness(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	var lc: Vector2 = light_centre()
	var lr: float = light_radius()
	var outer: float = lr * 1.62
	var dark := Color(0.012, 0.016, 0.05)
	# solid dark beyond the gradient ring
	var dc := Color(dark, 0.945)
	c.draw_rect(Rect2(0, 0, maxf(0.0, lc.x - outer), h), dc)
	c.draw_rect(Rect2(lc.x + outer, 0, maxf(0.0, w - lc.x - outer), h), dc)
	c.draw_rect(Rect2(maxf(0.0, lc.x - outer), 0, outer * 2.0,
		maxf(0.0, lc.y - outer)), dc)
	c.draw_rect(Rect2(maxf(0.0, lc.x - outer), lc.y + outer, outer * 2.0,
		maxf(0.0, h - lc.y - outer)), dc)
	# gradient rings: clear inside the light, near-solid at the rim
	var r: float = lr * 0.70
	while r < outer:
		var t: float = clampf((r - lr * 0.70) / (outer - lr * 0.70), 0.0, 1.0)
		var a: float = 0.945 * t * t * (3.0 - 2.0 * t)
		if a > 0.012:
			c.draw_arc(lc, r, 0, TAU, 72, Color(dark, a), 19.0, true)
		r += 12.0

func draw_glints(c: Control) -> void:
	# door seams, gems and flasks glint faintly through the dark;
	# inside the light they are already fully drawn, so only add
	# the glint when they sit beyond the light's clear core
	var lc: Vector2 = light_centre()
	var lr: float = light_radius()
	var door_s := Vector2(door_pos.x - cam, door_pos.y - 90.0)
	var dd: float = lc.distance_to(door_s)
	if dd > lr * 0.8 and door_s.x > -80.0 and door_s.x < W() + 80.0:
		var a: float = clampf(1.25 - dd / (lr * 2.6), 0.12, 0.75)
		c.draw_circle(door_s, 30.0, Color(1.0, 0.80, 0.40, a * 0.45))
		c.draw_circle(door_s, 9.0, Color(1.0, 0.88, 0.52, a))
	for g in gems:
		var gem: Dictionary = g
		if bool(gem["taken"]):
			continue
		var p := Vector2(float(gem["x"]) - cam, float(gem["y"]))
		var d: float = lc.distance_to(p)
		if d > lr * 0.8 and p.x > -40.0 and p.x < W() + 40.0:
			var a2: float = clampf(1.15 - d / (lr * 2.4), 0.08, 0.6)
			var tw: float = 0.7 + 0.3 * sin(game_t * 4.0 + float(gem["phase"]))
			c.draw_circle(p, 12.0, Color(accent2(), a2 * 0.4 * tw))
			c.draw_circle(p, 4.0, Color(accent2(), a2 * tw))
	for f in flasks:
		var flask: Dictionary = f
		if bool(flask["taken"]):
			continue
		var p2 := Vector2(float(flask["x"]) - cam, float(flask["y"]))
		var d2: float = lc.distance_to(p2)
		if d2 > lr * 0.8 and p2.x > -40.0 and p2.x < W() + 40.0:
			var a3: float = clampf(1.2 - d2 / (lr * 2.5), 0.10, 0.7)
			var tw2: float = 0.75 + 0.25 * sin(game_t * 5.0 + float(flask["phase"]))
			c.draw_circle(p2, 15.0, Color(accent(), a3 * 0.45 * tw2))
			c.draw_circle(p2, 5.0, Color(accent(), a3 * tw2))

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

func draw_oil_bar(c: Control) -> void:
	# oil gauge with backing pill, clear of the progress dots
	var bx: float = W() * 0.5 - 170.0
	var by: float = 146.0
	rrect(c, Rect2(bx - 64.0, by - 8.0, 500.0, 40.0), 20,
		Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.45), 2)
	draw_lantern(c, Vector2(bx - 34.0, by + 12.0), 0.62)
	dtext(c, "OIL", Vector2(bx + 16.0, by + 12.0), 30, Color.WHITE)
	var bar := Rect2(bx + 52.0, by + 2.0, 300.0, 20.0)
	rrect(c, bar, 10, Color(0, 0, 0, 0.65))
	var frac: float = clampf(oil / 100.0, 0.0, 1.0)
	if frac > 0.015:
		var col: Color = accent() if oil > 28.0 else Color(1.0, 0.40, 0.32)
		if oil <= 28.0 and int(game_t * 4.0) % 2 == 0:
			col = Color(1.0, 0.62, 0.40)
		rrect(c, Rect2(bar.position + Vector2(2, 2),
			Vector2((bar.size.x - 4.0) * frac, 16.0)), 8, col)
	dtext(c, "%d%%" % int(oil), Vector2(bx + 384.0, by + 12.0), 26, Color.WHITE)

# ---------------------------------------------------------------- bot
# Steers along the main path platform by platform: runs toward the
# next platform, jumps at the edge, short-hops spike beds, and
# air-brakes when the predicted landing would hit spikes or
# overshoot a narrow stone. Detours to a flask ledge only when
# the oil is low and a flask sits close ahead.
func selftest_step(_i: int) -> void:
	if finished or plats.is_empty():
		return
	# a short hop over spikes: release JUMP early so the leap
	# lands just past the bed instead of overshooting the stone
	if bot_short_jump > 0.0 and not grounded:
		bot_short_jump -= 1.0 / 30.0
		jump_held = false
	else:
		jump_held = true
	if grounded and ground_plat < path_n:
		bot_target = mini(ground_plat + 1, path_n - 1)
	elif grounded:
		# on a side ledge: aim for the first main-path stone whose
		# centre is well to the right (not the one under the ledge)
		bot_target = path_n - 1
		for i in path_n:
			var pp: Dictionary = plats[i]
			if float(pp["x"]) + float(pp["w"]) * 0.5 > px + 130.0:
				bot_target = i
				break
	var target: Dictionary = plats[bot_target]
	var tx: float = float(target["x"]) + float(target["w"]) * 0.5
	var ty: float = float(target["y"])
	if grounded and ground_plat == path_n - 1:
		tx = door_pos.x
		ty = door_pos.y
	# low oil: aim for the nearest untaken flask if it is close
	var flask_target: bool = false
	if oil < 42.0:
		var best_d: float = 560.0
		for f in flasks:
			var flask: Dictionary = f
			if bool(flask["taken"]):
				continue
			var fd: float = absf(float(flask["x"]) - px)
			if fd < best_d:
				best_d = fd
				tx = float(flask["x"])
				ty = float(flask["y"]) + 34.0
				flask_target = true
	var dx: float = tx - px
	run_right = dx > 26.0
	run_left = dx < -26.0
	if not grounded:
		air_control(target, ty)
		return
	bot_air_brake = false
	# hop a spike bed just ahead on this platform
	for sp in spikes:
		var spike: Dictionary = sp
		if absf(py - float(spike["y"])) < 6.0:
			var ahead: float = float(spike["x"]) - px
			if ahead > 24.0 and ahead < 82.0 and run_right \
					and (vx > 240.0 or ahead < 38.0):
				jump_buffer = 0.14
				bot_short_jump = 0.30
				return
			var ahead_l: float = px - (float(spike["x"]) + float(spike["w"]))
			if ahead_l > 24.0 and ahead_l < 82.0 and run_left \
					and (vx < -240.0 or ahead_l < 38.0):
				jump_buffer = 0.14
				bot_short_jump = 0.30
				return
	var cur: Dictionary = plats[ground_plat]
	var edge_r: float = float(cur["x"]) + float(cur["w"])
	var edge_l: float = float(cur["x"])
	if flask_target:
		# jump up to the flask ledge when roughly under it
		if py - ty > 46.0 and absf(dx) < 170.0:
			jump_buffer = 0.14
		elif run_right and edge_r - px < 62.0 and tx > edge_r:
			jump_buffer = 0.14
		elif run_left and px - edge_l < 62.0 and tx < edge_l:
			jump_buffer = 0.14
		return
	if ground_plat >= path_n:
		# on a side ledge: hop back toward the main path
		if run_right and edge_r - px < 58.0:
			jump_buffer = 0.14
		elif run_left and px - edge_l < 58.0:
			jump_buffer = 0.14
		elif py - ty > 46.0 and absf(dx) < 170.0:
			jump_buffer = 0.14
		return
	if run_right:
		# jump gaps and climbs at the edge of the stone
		if edge_r - px < 64.0 and bot_target != ground_plat:
			jump_buffer = 0.14
	elif run_left:
		if px - edge_l < 64.0 and bot_target != ground_plat:
			jump_buffer = 0.14

func air_control(target: Dictionary, ty: float) -> void:
	# predict the landing point on the target stone and correct:
	# brake to drop short of spikes / a narrow far edge, push on
	# to overshoot a spike bed or reach a distant stone
	var disc: float = vy * vy + 2.0 * GRAV * (ty - py)
	if disc < 0.0:
		return
	var t_land: float = (-vy + sqrt(disc)) / GRAV
	if t_land < 0.0 or t_land > 1.6:
		return
	var land_x: float = px + vx * t_land
	if bot_air_brake:
		# latched: keep braking/holding for this flight —
		# re-deciding each step oscillates brake/push and the
		# explorer still lands in the spikes. Release only if
		# the brake would drop us into the gap before the stone.
		if land_x < float(target["x"]) + 16.0 and vx < 300.0:
			bot_air_brake = false
			run_right = true
			run_left = false
		else:
			run_right = false
			run_left = vx > 250.0
		return
	var tx0: float = float(target["x"])
	var tx1: float = tx0 + float(target["w"])
	for sp in spikes:
		var spike: Dictionary = sp
		if absf(float(spike["y"]) - ty) > 6.0:
			continue
		var sx0: float = float(spike["x"]) - 26.0
		var sx1: float = float(spike["x"]) + float(spike["w"]) + 26.0
		if land_x > sx0 and land_x < sx1:
			if land_x < (sx0 + sx1) * 0.5 or tx1 - sx1 < 80.0:
				bot_air_brake = true
				run_right = false
				run_left = vx > 250.0
			else:
				run_right = true
				run_left = false
			return
	if vx > 60.0 and land_x > tx1 + 26.0 and px < tx1:
		# overshooting the stone: brake in the air, then hold
		bot_air_brake = true
		run_right = false
		run_left = vx > 250.0
	elif vx < -60.0 and land_x < tx0 - 26.0 and px > tx0:
		run_right = vx < -205.0
		run_left = false

# Menu motif (extracted verbatim from core draw_menu_art, "cavelantern" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# explorer with lantern on a rock shelf in a dark cave:
	# stalactites, spike bed, gem, flask ledge, exit door glow
	var clp_glow := center + Vector2(38, 6)
	c.draw_circle(clp_glow, 128.0, Color(1.0, 0.72, 0.30, 0.16))
	c.draw_circle(clp_glow, 88.0, Color(1.0, 0.78, 0.38, 0.18))
	c.draw_circle(clp_glow, 50.0, Color(1.0, 0.84, 0.48, 0.20))
	# stalactites across the top
	for clp_k in 7:
		var clp_sx: float = -156.0 + float(clp_k) * 52.0
		var clp_len: float = 62.0 + float((clp_k * 37) % 54)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(clp_sx - 27, -138),
			center + Vector2(clp_sx + 27, -138),
			center + Vector2(clp_sx + 5, -138.0 + clp_len)]),
			PackedColorArray([Color(0.16, 0.15, 0.30)]))
		c.draw_polygon(PackedVector2Array([
			center + Vector2(clp_sx - 12, -138),
			center + Vector2(clp_sx + 16, -138),
			center + Vector2(clp_sx + 3, -138.0 + clp_len * 0.7)]),
			PackedColorArray([Color(0.24, 0.22, 0.42)]))
	# flask on a risky side ledge (upper left)
	var clp_ledge := center + Vector2(-118, -34)
	c.draw_polygon(PackedVector2Array([clp_ledge + Vector2(-52, 0),
		clp_ledge + Vector2(52, 0), clp_ledge + Vector2(30, 34),
		clp_ledge + Vector2(-28, 34)]),
		PackedColorArray([Color(0.26, 0.24, 0.42)]))
	c.draw_rect(Rect2(clp_ledge + Vector2(-55, -7), Vector2(110, 10)),
		Color(0.55, 0.50, 0.72))
	var clp_flask := clp_ledge + Vector2(0, -34)
	c.draw_circle(clp_flask, 30.0, Color(accent(), 0.32))
	c.draw_circle(clp_flask + Vector2(0, 7), 19.0, Color(0.98, 0.62, 0.20))
	c.draw_circle(clp_flask + Vector2(0, 11), 14.0, Color(1.0, 0.76, 0.30))
	rrect(c, Rect2(clp_flask + Vector2(-7, -20), Vector2(14, 14)), 4,
		Color(0.72, 0.52, 0.30), Color(0.45, 0.32, 0.16), 3)
	c.draw_polygon(PackedVector2Array([clp_flask + Vector2(0, -5),
		clp_flask + Vector2(7, 7), clp_flask + Vector2(0, 18),
		clp_flask + Vector2(-7, 7)]),
		PackedColorArray([Color(1.0, 0.92, 0.60)]))
	# main rock shelf
	var clp_shelf := center + Vector2(-8, 86)
	c.draw_polygon(PackedVector2Array([clp_shelf + Vector2(-152, 0),
		clp_shelf + Vector2(152, 0), clp_shelf + Vector2(112, 52),
		clp_shelf + Vector2(20, 74), clp_shelf + Vector2(-116, 50)]),
		PackedColorArray([Color(0.24, 0.22, 0.40)]))
	c.draw_rect(Rect2(clp_shelf + Vector2(-156, -8), Vector2(312, 12)),
		Color(0.58, 0.52, 0.76))
	c.draw_rect(Rect2(clp_shelf + Vector2(-156, -8), Vector2(312, 5)),
		Color(0.78, 0.72, 0.94))
	# spike bed at the right end of the shelf
	for clp_k in 4:
		var clp_bx: float = 82.0 + float(clp_k) * 24.0
		c.draw_polygon(PackedVector2Array([
			clp_shelf + Vector2(clp_bx, -6),
			clp_shelf + Vector2(clp_bx + 24, -6),
			clp_shelf + Vector2(clp_bx + 12, -46)]),
			PackedColorArray([Color(0.80, 0.82, 0.92)]))
		c.draw_circle(clp_shelf + Vector2(clp_bx + 12, -46), 3.5,
			Color(0.98, 0.42, 0.38))
	# exit door glow behind the spikes
	var clp_door := center + Vector2(138, 30)
	c.draw_circle(clp_door, 40.0, Color(1.0, 0.80, 0.40, 0.30))
	rrect(c, Rect2(clp_door + Vector2(-24, -52), Vector2(48, 104)), 8,
		Color(0.48, 0.32, 0.18), Color(1.0, 0.82, 0.42), 4)
	c.draw_line(clp_door + Vector2(-24, -18), clp_door + Vector2(24, -18),
		Color(0.25, 0.26, 0.34), 7.0, true)
	c.draw_arc(clp_door + Vector2(12, 8), 8.0, 0, TAU, 16,
		Color(0.92, 0.74, 0.32), 4.0, true)
	# gem floating in the light
	var clp_gem := center + Vector2(84, -52) \
		+ Vector2(0, sin(time_alive * 3.0) * 6.0)
	c.draw_circle(clp_gem, 32.0, Color(accent2(), 0.28))
	c.draw_polygon(PackedVector2Array([clp_gem + Vector2(-18, -15),
		clp_gem + Vector2(18, -15), clp_gem + Vector2(25, 2),
		clp_gem + Vector2(0, 27), clp_gem + Vector2(-25, 2)]),
		PackedColorArray([accent2()]))
	c.draw_polygon(PackedVector2Array([clp_gem + Vector2(-18, -15),
		clp_gem + Vector2(18, -15), clp_gem + Vector2(25, 2),
		clp_gem + Vector2(-25, 2)]),
		PackedColorArray([accent2().lightened(0.45)]))
	c.draw_polygon(star_points(clp_gem + Vector2(22, -22), 10.0, 4.5),
		PackedColorArray([Color(1, 1, 1, 0.9)]))
	# explorer: coat, hat, scarf, backpack, lantern out front
	var clp_feet := center + Vector2(-34, 78)
	c.draw_line(clp_feet + Vector2(-8, -36), clp_feet + Vector2(-20, 0),
		Color(0.30, 0.26, 0.38), 15.0, true)
	c.draw_line(clp_feet + Vector2(10, -36), clp_feet + Vector2(22, -4),
		Color(0.30, 0.26, 0.38), 15.0, true)
	c.draw_circle(clp_feet + Vector2(-22, 0), 10.0, Color(0.42, 0.28, 0.16))
	c.draw_circle(clp_feet + Vector2(26, -4), 10.0, Color(0.42, 0.28, 0.16))
	rrect(c, Rect2(clp_feet + Vector2(-46, -88), Vector2(32, 48)), 10,
		Color(0.78, 0.42, 0.24), Color(0.52, 0.26, 0.14), 3)
	var clp_body := PackedVector2Array()
	for clp_k in 22:
		var clp_a: float = float(clp_k) / 22.0 * TAU
		clp_body.append(clp_feet + Vector2(cos(clp_a) * 27.0,
			-60.0 + sin(clp_a) * 34.0))
	c.draw_polygon(clp_body, PackedColorArray([Color(0.16, 0.52, 0.50)]))
	c.draw_rect(Rect2(clp_feet + Vector2(-26, -54), Vector2(52, 10)),
		Color(0.42, 0.28, 0.16))
	c.draw_circle(clp_feet + Vector2(8, -49), 6.5, Color(1.0, 0.84, 0.32))
	var clp_scarf: float = sin(time_alive * 6.0) * 6.0
	c.draw_polygon(PackedVector2Array([clp_feet + Vector2(-6, -86),
		clp_feet + Vector2(-48, -78.0 + clp_scarf),
		clp_feet + Vector2(-44, -60.0 + clp_scarf),
		clp_feet + Vector2(-4, -72)]),
		PackedColorArray([Color(0.92, 0.36, 0.32)]))
	var clp_head := clp_feet + Vector2(5, -104)
	c.draw_circle(clp_head, 22.0, Color(0.96, 0.76, 0.58))
	c.draw_circle(clp_head + Vector2(13, -3), 4.5, Color(0.12, 0.10, 0.12))
	c.draw_arc(clp_head + Vector2(11, 6), 7.5, 0.3, PI - 0.7, 10,
		Color(0.55, 0.32, 0.20), 3.0, true)
	var clp_brim := PackedVector2Array()
	for clp_k in 24:
		var clp_a2: float = float(clp_k) / 24.0 * TAU
		clp_brim.append(clp_head + Vector2(cos(clp_a2) * 36.0,
			-15.0 + sin(clp_a2) * 9.5))
	c.draw_polygon(clp_brim, PackedColorArray([Color(0.72, 0.52, 0.28)]))
	c.draw_arc(clp_head + Vector2(0, -16), 21.0, PI, TAU, 18,
		Color(0.80, 0.60, 0.34), 18.0, true)
	c.draw_rect(Rect2(clp_head + Vector2(-22, -21), Vector2(44, 7)),
		Color(0.48, 0.32, 0.16))
	# arm + lantern
	var clp_hand := clp_feet + Vector2(44, -56)
	c.draw_line(clp_feet + Vector2(17, -76), clp_hand,
		Color(0.11, 0.38, 0.37), 15.0, true)
	c.draw_circle(clp_hand, 9.5, Color(0.96, 0.76, 0.58))
	var clp_lamp := clp_hand + Vector2(10, 30)
	c.draw_line(clp_hand, clp_lamp + Vector2(0, -28),
		Color(0.25, 0.24, 0.30), 4.0, true)
	c.draw_circle(clp_lamp, 42.0, Color(1.0, 0.76, 0.34, 0.32))
	c.draw_arc(clp_lamp + Vector2(0, -25), 11.0, PI, TAU, 14,
		Color(0.30, 0.28, 0.36), 5.0, true)
	rrect(c, Rect2(clp_lamp + Vector2(-18, -27), Vector2(36, 10)), 4,
		Color(0.32, 0.30, 0.40))
	rrect(c, Rect2(clp_lamp + Vector2(-16, -18), Vector2(32, 38)), 6,
		Color(1.0, 0.84, 0.44), Color(0.32, 0.30, 0.40), 4)
	c.draw_polygon(PackedVector2Array([clp_lamp + Vector2(0, -12),
		clp_lamp + Vector2(8, 4), clp_lamp + Vector2(0, 16),
		clp_lamp + Vector2(-8, 4)]),
		PackedColorArray([Color(1.0, 0.62, 0.20)]))
	c.draw_circle(clp_lamp + Vector2(0, 4), 5.5, Color(1.0, 0.96, 0.78))
	rrect(c, Rect2(clp_lamp + Vector2(-18, 19), Vector2(36, 9)), 4,
		Color(0.32, 0.30, 0.40))
