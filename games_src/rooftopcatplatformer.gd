# Rooftop Cat Platformer — an orange cat crosses the city rooftops to
# reach the fish-market roof. Twist: laundry lines strung between
# buildings are tightropes — the cat walks them automatically while
# you tap the left or right half of the screen to correct its lean
# against the sag and the breeze. Pigeon flocks scatter as the cat
# nears and reveal hidden fish treats where they were pecking.
extends "res://scripts/core.gd"

const GRAV := 1950.0
const RUN_SPEED := 345.0
const JUMP_VY := -895.0

var roofs: Array = []      # {x, w, top, col, seed, goal}
var lines: Array = []      # {x1, x2, y1, y2, from_roof, done}
var obstacles: Array = []  # {x, top, w, h, kind, roof}
var flocks: Array = []     # {x, y, scattered, t, seed}
var treats: Array = []     # {x, y, taken, hidden, phase}
var px: float = 220.0
var py: float = 480.0
var vx: float = 0.0
var vy: float = 0.0
var grounded: bool = true
var ground_roof: int = 0
var checkpoint_roof: int = 0
var furthest_roof: int = 0
var on_line: int = -1
var line_t: float = 0.0
var lean: float = 0.0
var lean_vel: float = 0.0
var balance_cd: float = 0.0
var run_left: bool = false
var run_right: bool = false
var jump_held: bool = false
var coyote: float = 0.0
var jump_buffer: float = 0.0
var face_dir: int = 1
var hearts: int = 3
var treats_got: int = 0
var cam: float = 0.0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var stumble_cd: float = 0.0
var popup_side: int = 1
var run_phase: float = 0.0
var goal_x: float = 0.0
var roof_cols: Array[Color] = [Color(0.62, 0.34, 0.30), Color(0.55, 0.38, 0.42),
	Color(0.48, 0.36, 0.34), Color(0.60, 0.42, 0.30), Color(0.44, 0.40, 0.48)]

func game_config() -> Dictionary:
	return {
		"title": "Rooftop Cat Platformer", "subtitle": "Cross the roofs. Mind the laundry.",
		"howto": "You are an orange cat crossing the city rooftops to reach the fish-market roof at the far end.\n\nHold the arrow buttons to run, tap JUMP to leap gaps, chimneys and antennas (hold JUMP for a higher leap). You can also tap the upper screen to jump.\n\nLaundry lines between buildings are tightropes: the cat walks them by itself, and you tap the left or right half of the screen to correct its lean — watch the balance needle and the sagging line. Lean too far and you fall. Pigeon flocks scatter as you near and reveal hidden fish treats. Falling costs a heart — you have three.",
		"hint": "Hold arrows to run, tap JUMP!", "motif": "rooftopcat", "has_levels": true,
		"bg_top": Color(0.145, 0.20, 0.42), "bg_bot": Color(0.98, 0.55, 0.35),
		"accent": Color(1.0, 0.62, 0.24), "accent2": Color(0.35, 0.85, 0.95),
		"panel": Color(0.10, 0.13, 0.30, 0.94), }

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func left_rect() -> Rect2:
	return Rect2(22.0, H() - 128.0, 118.0, 104.0)

func right_rect() -> Rect2:
	return Rect2(156.0, H() - 128.0, 118.0, 104.0)

func jump_rect() -> Rect2:
	return Rect2(W() - 196.0, H() - 140.0, 174.0, 116.0)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	roofs.clear()
	lines.clear()
	obstacles.clear()
	flocks.clear()
	treats.clear()
	hearts = 3
	treats_got = 0
	game_t = 0.0
	finished = false
	invuln_t = 0.0
	stumble_cd = 0.0
	on_line = -1
	lean = 0.0
	lean_vel = 0.0
	balance_cd = 0.0
	run_left = false
	run_right = false
	jump_held = false
	vx = 0.0
	vy = 0.0
	face_dir = 1
	popup_side = 1
	# Course pattern: roof, gap, roof(pigeons), tightrope, roof, gap,
	# roof, tightrope, ... ending on the fish-market roof. Higher
	# levels add roofs, widen gaps and lengthen the lines.
	var n_roofs: int = mini(7 + level, 12)
	var x: float = 60.0
	var top: float = 500.0
	for i in n_roofs:
		var goal: bool = i == n_roofs - 1
		var wdt: float = 460.0 if i == 0 else rng.randf_range(420.0, 500.0)
		if goal:
			wdt = 540.0
		roofs.append({"x": x, "w": wdt, "top": top, "col": roof_cols[i % roof_cols.size()],
			"seed": rng.randf() * 100.0, "goal": goal})
		if goal:
			goal_x = x + 330.0
			break
		var next_top: float = clampf(top + rng.randf_range(-56.0, 56.0), 428.0, 548.0)
		var use_line: bool = i % 2 == 1
		var span: float = 0.0
		if use_line:
			span = rng.randf_range(330.0, 400.0) + float(mini(level, 8)) * 12.0
			lines.append({"x1": x + wdt, "x2": x + wdt + span,
				"y1": top - 6.0, "y2": next_top - 6.0, "from_roof": i, "done": false})
		else:
			span = rng.randf_range(138.0, 172.0) + float(mini(level, 8)) * 5.0
			# a visible fish arcs over every jumpable gap
			treats.append({"x": x + wdt + span * 0.5,
				"y": minf(top, next_top) - 168.0, "taken": false,
				"hidden": false, "phase": rng.randf() * TAU})
		x += wdt + span
		top = next_top
	# obstacles, pigeon flocks and their hidden treats per roof
	for i in roofs.size():
		var roof: Dictionary = roofs[i]
		var rx: float = float(roof["x"])
		var rw: float = float(roof["w"])
		var rt: float = float(roof["top"])
		if i > 0 and not bool(roof["goal"]):
			if i % 2 == 0 or level >= 3:
				var kind: int = i % 3
				var ow: float = 52.0 if kind == 0 else (20.0 if kind == 1 else 86.0)
				var oh: float = 66.0 if kind == 0 else (118.0 if kind == 1 else 58.0)
				obstacles.append({"x": rx + rw * rng.randf_range(0.34, 0.44),
					"top": rt, "w": ow, "h": oh, "kind": kind, "roof": i})
			# pigeons peck near the far end; treats hide underneath
			var fx: float = rx + rw - rng.randf_range(95.0, 140.0)
			flocks.append({"x": fx, "y": rt, "scattered": false, "t": 0.0,
				"seed": rng.randf() * 100.0})
			for k in 2:
				treats.append({"x": fx - 34.0 + float(k) * 68.0, "y": rt - 44.0,
					"taken": false, "hidden": true, "phase": rng.randf() * TAU})
	ground_roof = 0
	checkpoint_roof = 0
	furthest_roof = 0
	grounded = true
	px = float(roofs[0]["x"]) + 150.0
	py = float(roofs[0]["top"])
	cam = 0.0
	run_phase = 0.0

func line_y(li: int, t: float) -> float:
	var ln: Dictionary = lines[li]
	var sag: float = 30.0 + float(mini(level, 8)) * 2.0
	return lerpf(float(ln["y1"]), float(ln["y2"]), t) + sin(t * PI) * sag

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if finished:
		return
	if on_line >= 0:
		# tightrope: tap a half to correct the lean
		apply_balance(-1 if pos.x < W() * 0.5 else 1)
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
	if finished or on_line >= 0:
		return
	if pos.y >= H() * 0.55 and not jump_rect().has_point(pos):
		run_left = pos.x < W() * 0.5
		run_right = pos.x >= W() * 0.5
		face_dir = -1 if run_left else 1

func apply_balance(dir: int) -> void:
	if on_line < 0 or balance_cd > 0.0:
		return
	balance_cd = 0.16
	lean_vel += float(dir) * 1.55
	sfx("tap", 1.15 if dir > 0 else 0.95)
	buzz(14)

func do_jump() -> void:
	vy = JUMP_VY
	grounded = false
	coyote = 0.0
	jump_buffer = 0.0
	sfx("bounce", 1.05)
	burst(Vector2(px - cam, py - 2.0), Color(1, 1, 1, 0.7), 7, 130.0)

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	invuln_t = maxf(0.0, invuln_t - delta)
	stumble_cd = maxf(0.0, stumble_cd - delta)
	balance_cd = maxf(0.0, balance_cd - delta)
	coyote = maxf(0.0, coyote - delta)
	jump_buffer = maxf(0.0, jump_buffer - delta)
	var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
	var dt: float = delta / float(steps)
	for s in steps:
		step_physics(dt)
		if finished:
			return
	var world_end: float = float(roofs[roofs.size() - 1]["x"]) + float(roofs[roofs.size() - 1]["w"]) + 160.0
	var target_cam: float = clampf(px - W() * 0.36, 0.0, maxf(0.0, world_end - W()))
	cam = lerpf(cam, target_cam, minf(1.0, delta * 5.0))
	check_flocks(delta)
	check_treats()

func step_physics(dt: float) -> void:
	if on_line >= 0:
		step_line(dt)
		return
	var dir: int = (1 if run_right else 0) - (1 if run_left else 0)
	if dir != 0 and grounded:
		face_dir = dir
	if grounded:
		coyote = 0.12
		vx = move_toward(vx, float(dir) * RUN_SPEED, 2400.0 * dt)
		if jump_buffer > 0.0:
			do_jump()
	else:
		if dir != 0:
			vx = move_toward(vx, float(dir) * RUN_SPEED, 1500.0 * dt)
		# variable jump height: releasing JUMP early cuts the rise
		var grav: float = GRAV
		if vy < 0.0 and not jump_held:
			grav = GRAV * 1.9
		vy += grav * dt
		if jump_buffer > 0.0 and coyote > 0.0:
			do_jump()
	var prev_py: float = py
	px += vx * dt
	py += vy * dt
	if absf(vx) > 30.0 and grounded:
		run_phase += dt * absf(vx) * 0.045
	# obstacle collision: chimneys/antennas block a running cat
	if grounded or vy > -200.0:
		for ob in obstacles:
			var o: Dictionary = ob
			var ox: float = float(o["x"])
			var ow: float = float(o["w"]) * 0.5
			var otop: float = float(o["top"]) - float(o["h"])
			if absf(px - ox) < ow + 26.0 and py > otop + 14.0:
				if px < ox:
					px = ox - ow - 26.0
				else:
					px = ox + ow + 26.0
				if absf(vx) > 200.0 and stumble_cd <= 0.0:
					stumble_cd = 1.2
					popup(Vector2(px - cam, py - 128.0), "BONK! Jump it!", Color(1.0, 0.72, 0.5))
					sfx("hit", 1.2)
					buzz(35)
					do_shake(4.0)
				vx = 0.0
	if grounded:
		var roof: Dictionary = roofs[ground_roof]
		var rx: float = float(roof["x"])
		var rw: float = float(roof["w"])
		py = float(roof["top"])
		vy = 0.0
		if px < rx + 24.0:
			px = rx + 24.0
			vx = maxf(vx, 0.0)
		if px > rx + rw - 6.0:
			# walked off the far edge: tightrope or open air
			var li: int = line_from_roof(ground_roof)
			if li >= 0 and vx > 0.0:
				start_line(li)
			else:
				grounded = false
				vy = 0.0
		check_goal()
	else:
		# landing on a roof
		if vy >= 0.0:
			for i in roofs.size():
				var roof2: Dictionary = roofs[i]
				var rx2: float = float(roof2["x"])
				var rw2: float = float(roof2["w"])
				var rt2: float = float(roof2["top"])
				if px >= rx2 + 8.0 and px <= rx2 + rw2 - 4.0 \
						and prev_py <= rt2 + 12.0 and py >= rt2:
					land_on_roof(i)
					return
			# landing on a laundry line from a jump
			for li in lines.size():
				var ln: Dictionary = lines[li]
				var lx1: float = float(ln["x1"])
				var lx2: float = float(ln["x2"])
				if px > lx1 + 10.0 and px < lx2 - 10.0:
					var t: float = (px - lx1) / (lx2 - lx1)
					var ly: float = line_y(li, t)
					if prev_py <= ly + 10.0 and py >= ly:
						start_line(li)
						line_t = t
						px = lerpf(lx1, lx2, t)
						py = ly
						return
		if py > H() + 60.0:
			fall("gap")

func line_from_roof(ri: int) -> int:
	for li in lines.size():
		if int(lines[li]["from_roof"]) == ri:
			return li
	return -1

func start_line(li: int) -> void:
	on_line = li
	line_t = 0.0
	lean = 0.0
	lean_vel = 0.0
	grounded = false
	vx = 0.0
	vy = 0.0
	var ln: Dictionary = lines[li]
	px = float(ln["x1"]) + 4.0
	py = line_y(li, 0.0)
	popup(Vector2(W() * 0.5, 168.0), "TIGHTROPE — tap sides to balance!", accent2())
	sfx("select", 1.1)

func step_line(dt: float) -> void:
	var ln: Dictionary = lines[on_line]
	var length: float = float(ln["x2"]) - float(ln["x1"])
	# the cat walks by itself; holding right hurries, left dawdles
	var walk: float = 168.0
	if run_right:
		walk = 238.0
	elif run_left:
		walk = 105.0
	line_t += walk * dt / length
	run_phase += dt * walk * 0.035
	# lean physics: breeze gusts + the line's own instability, both
	# growing with level; taps are the only correction
	var breeze: float = sin(game_t * 0.85 + float(on_line) * 2.1) \
		+ 0.55 * sin(game_t * 2.3 + float(on_line))
	var gust: float = breeze * (0.34 + float(mini(level, 8)) * 0.045)
	lean_vel += (gust + lean * (0.85 + float(mini(level, 8)) * 0.07)) * dt
	lean_vel = move_toward(lean_vel, 0.0, 0.22 * dt)
	lean += lean_vel * dt
	px = lerpf(float(ln["x1"]), float(ln["x2"]), line_t)
	py = line_y(on_line, line_t)
	face_dir = 1
	if absf(lean) > 1.0:
		var from_roof: int = int(ln["from_roof"])
		on_line = -1
		grounded = false
		vy = 60.0
		vx = 40.0 * signf(lean)
		fall("line", from_roof)
		return
	if line_t >= 1.0:
		var dest: int = int(ln["from_roof"]) + 1
		var was_done: bool = bool(ln["done"])
		ln["done"] = true
		on_line = -1
		lean = 0.0
		lean_vel = 0.0
		px = float(ln["x2"]) + 26.0
		py = float(roofs[dest]["top"])
		if not was_done:
			add_score(60, Vector2(px - cam, py - 132.0), accent2())
			popup(Vector2(px - cam, py - 178.0), "LINE CROSSED!", accent2())
			sfx("success", 1.05)
		land_on_roof(dest)

func land_on_roof(i: int) -> void:
	var was_air: bool = not grounded
	grounded = true
	ground_roof = i
	checkpoint_roof = i
	vy = 0.0
	py = float(roofs[i]["top"])
	if was_air:
		sfx("pop", 0.95)
		burst(Vector2(px - cam, py - 2.0), Color(1, 1, 1, 0.65), 8, 140.0)
	if i > furthest_roof:
		add_score(15 * (i - furthest_roof), Vector2(px - cam, py - 118.0), Color(1.0, 0.88, 0.45))
		furthest_roof = i
	check_goal()

func check_goal() -> void:
	if finished:
		return
	var last: int = roofs.size() - 1
	if grounded and ground_roof == last and px >= goal_x:
		finished = true
		var bonus: int = 250 + hearts * 100 + treats_got * 15
		add_score(bonus, Vector2(px - cam, py - 170.0), Color(1.0, 0.86, 0.35))
		burst(Vector2(px - cam, py - 80.0), Color(1.0, 0.86, 0.35), 36, 340.0)
		burst(Vector2(px - cam - 90.0, py - 120.0), accent2(), 24, 300.0)
		sfx("levelup", 1.0)
		game_over(true, "The fish-market roof! Treats %d, hearts left %d." % [treats_got, hearts])

func fall(_why: String, respawn_roof: int = -1) -> void:
	if finished:
		return
	hearts -= 1
	do_shake(10.0)
	buzz(70)
	sfx("hit", 0.85)
	if hearts <= 0:
		finished = true
		game_over(false, "Out of hearts at roof %d of %d. Treats %d." % [furthest_roof + 1, roofs.size(), treats_got])
		return
	popup(Vector2(W() * 0.5, 196.0), "OUCH! %d hearts left" % hearts, Color(1.0, 0.62, 0.5))
	var ri: int = respawn_roof if respawn_roof >= 0 else checkpoint_roof
	var roof: Dictionary = roofs[ri]
	px = float(roof["x"]) + 90.0
	py = float(roof["top"])
	vx = 0.0
	vy = 0.0
	grounded = true
	ground_roof = ri
	checkpoint_roof = ri
	on_line = -1
	lean = 0.0
	lean_vel = 0.0
	run_left = false
	run_right = false
	jump_held = false
	invuln_t = 1.0

func check_flocks(delta: float) -> void:
	for fl in flocks:
		var flock: Dictionary = fl
		if bool(flock["scattered"]):
			flock["t"] = float(flock["t"]) + delta
			continue
		var fx: float = float(flock["x"])
		var fy: float = float(flock["y"])
		if absf(px - fx) < 185.0 and absf(py - fy) < 130.0:
			flock["scattered"] = true
			flock["t"] = 0.0
			# the twist: scattering pigeons reveal the hidden treats
			for tr in treats:
				var treat: Dictionary = tr
				if bool(treat["hidden"]) and absf(float(treat["x"]) - fx) < 90.0:
					treat["hidden"] = false
			popup_side = -popup_side
			add_score(25, Vector2(fx - cam + float(popup_side) * 60.0, fy - 150.0), accent2())
			popup(Vector2(fx - cam, fy - 196.0), "PIGEONS! Treats revealed!", accent2())
			burst(Vector2(fx - cam, fy - 40.0), Color(0.85, 0.88, 0.95, 0.9), 16, 240.0)
			sfx("pop", 1.35)
			buzz(20)

func check_treats() -> void:
	var centre := Vector2(px, py - 36.0)
	for tr in treats:
		var treat: Dictionary = tr
		if bool(treat["taken"]) or bool(treat["hidden"]):
			continue
		var p := Vector2(float(treat["x"]), float(treat["y"]))
		if centre.distance_to(p) < 62.0:
			treat["taken"] = true
			treats_got += 1
			popup_side = -popup_side
			add_score(40, Vector2(p.x - cam + float(popup_side) * 58.0,
				p.y - 46.0 - float(treats_got % 2) * 36.0), Color(1.0, 0.80, 0.35))
			burst(Vector2(p.x - cam, p.y), Color(1.0, 0.80, 0.35), 14, 230.0)
			sfx("collect", 1.0 + float(treats_got % 8) * 0.05)

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hearts else "♡")
	return "%s  Fish %d" % [hearts_s, treats_got]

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
	# low sun + clouds
	c.draw_circle(Vector2(w * 0.78, 190.0), 92.0, Color(1.0, 0.72, 0.40, 0.30))
	c.draw_circle(Vector2(w * 0.78, 190.0), 56.0, Color(1.0, 0.82, 0.48, 0.95))
	for i in 6:
		var cx2: float = fmod(float(i) * 317.0 - cam * 0.12 + game_t * 6.0, w + 320.0) - 160.0
		var cy2: float = 120.0 + hash01(float(i) * 7.0) * 130.0
		var cc := Color(1.0, 0.80, 0.72, 0.34)
		for puff in [[-58.0, 8.0, 34.0], [-24.0, -8.0, 44.0], [18.0, -12.0, 50.0],
				[58.0, 4.0, 38.0], [0.0, 10.0, 46.0]]:
			c.draw_circle(Vector2(cx2 + puff[0], cy2 + puff[1]), puff[2], cc)
	draw_skyline(c, 0.30, Color(0.20, 0.22, 0.42, 0.75), 250.0, 3.0)
	draw_skyline(c, 0.55, Color(0.26, 0.24, 0.44, 0.92), 190.0, 11.0)
	# street far below
	c.draw_rect(Rect2(0, h - 46.0, w, 46.0), Color(0.16, 0.15, 0.26))
	for i in 18:
		var sx: float = fmod(float(i) * 96.0 - cam * 0.95, w + 96.0) - 48.0
		c.draw_rect(Rect2(sx, h - 26.0, 46.0, 7.0), Color(1.0, 0.85, 0.45, 0.65))
	for i in roofs.size():
		draw_roof(c, i)
	for li in lines.size():
		draw_laundry_line(c, li)
	for ob in obstacles:
		draw_obstacle(c, ob)
	for fl in flocks:
		draw_flock(c, fl)
	for tr in treats:
		var treat: Dictionary = tr
		if bool(treat["taken"]) or bool(treat["hidden"]):
			continue
		var p := Vector2(float(treat["x"]) - cam,
			float(treat["y"]) + sin(game_t * 3.2 + float(treat["phase"])) * 6.0)
		if p.x > -70.0 and p.x < w + 70.0:
			draw_fish(c, p, 1.0)
	draw_cat(c)
	draw_controls(c)
	# progress dots under the HUD
	var dots_w: float = float(roofs.size() - 1) * 32.0
	for i in roofs.size():
		var dp := Vector2(w * 0.5 - dots_w * 0.5 + float(i) * 32.0, 128.0)
		if i == roofs.size() - 1:
			draw_fish(c, dp, 0.62)
		else:
			var dc: Color = Color(1, 1, 1, 0.40)
			if i < furthest_roof:
				dc = accent2()
			elif i == furthest_roof:
				dc = Color(1.0, 0.86, 0.35)
			c.draw_circle(dp, 7.5, dc)

func draw_skyline(c: Control, par: float, col: Color, spacing: float, seed_off: float) -> void:
	var w: float = W()
	var h: float = H()
	var off: float = cam * par
	var first: int = int(floor(off / spacing))
	for i in range(-1, 8):
		var idx: int = first + i
		var bx: float = float(i) * spacing - fmod(off, spacing)
		var bw: float = spacing * (0.72 + hash01(float(idx) * 3.0 + seed_off) * 0.24)
		var bh: float = 210.0 + hash01(float(idx) * 7.0 + seed_off) * 230.0
		c.draw_rect(Rect2(bx, h - 46.0 - bh, bw, bh), col)
		if hash01(float(idx) * 13.0 + seed_off) > 0.55:
			c.draw_rect(Rect2(bx + bw * 0.3, h - 46.0 - bh - 34.0, bw * 0.4, 34.0), col)
		for wy in 6:
			for wx in 3:
				if hash01(float(idx * 31 + wy * 7 + wx) + seed_off) > 0.45:
					var lit: Color = Color(1.0, 0.82, 0.45, 0.75) \
						if hash01(float(idx * 17 + wy + wx * 5)) > 0.4 \
						else Color(0.75, 0.85, 1.0, 0.35)
					c.draw_rect(Rect2(bx + 16.0 + float(wx) * (bw - 32.0) / 3.0,
						h - 46.0 - bh + 22.0 + float(wy) * (bh - 40.0) / 6.0, 15.0, 20.0), lit)

func draw_roof(c: Control, idx: int) -> void:
	var roof: Dictionary = roofs[idx]
	var rx: float = float(roof["x"]) - cam
	var rw: float = float(roof["w"])
	var rt: float = float(roof["top"])
	if rx + rw < -60.0 or rx > W() + 60.0:
		return
	var col: Color = roof["col"]
	var h: float = H()
	# building body + shaded side
	c.draw_rect(Rect2(rx, rt, rw, h - rt), col)
	c.draw_rect(Rect2(rx + rw - 46.0, rt, 46.0, h - rt), col.darkened(0.22))
	c.draw_rect(Rect2(rx, rt, 20.0, h - rt), col.lightened(0.10))
	# brick courses
	var by: float = rt + 44.0
	while by < h - 30.0:
		c.draw_line(Vector2(rx + 6.0, by), Vector2(rx + rw - 6.0, by), col.darkened(0.16), 3.0, true)
		by += 42.0
	# lit windows
	var seed_v: float = float(roof["seed"])
	for wy in 3:
		for wx in 5:
			var wxp: float = rx + 42.0 + float(wx) * (rw - 84.0) / 4.0
			var wyp: float = rt + 62.0 + float(wy) * 74.0
			if wyp > h - 110.0:
				continue
			var lit: bool = hash01(seed_v + float(wy * 7 + wx * 13)) > 0.42
			rrect(c, Rect2(wxp - 17.0, wyp - 23.0, 34.0, 46.0), 5,
				Color(1.0, 0.83, 0.47) if lit else Color(0.30, 0.36, 0.52),
				Color(0, 0, 0, 0.35), 3)
			c.draw_line(Vector2(wxp, wyp - 23.0), Vector2(wxp, wyp + 23.0), Color(0, 0, 0, 0.30), 3.0, true)
	# parapet + roof surface with tile lines
	c.draw_rect(Rect2(rx - 8.0, rt - 16.0, rw + 16.0, 18.0), col.darkened(0.30))
	c.draw_rect(Rect2(rx - 8.0, rt - 16.0, rw + 16.0, 6.0), col.lightened(0.22))
	c.draw_rect(Rect2(rx, rt + 2.0, rw, 12.0), Color(0.36, 0.30, 0.34))
	var tx: float = rx + 30.0
	while tx < rx + rw - 16.0:
		c.draw_line(Vector2(tx, rt + 2.0), Vector2(tx, rt + 14.0), Color(0.26, 0.22, 0.26), 3.0, true)
		tx += 44.0
	# rooftop clutter: vent, potted plant, crates (seeded, off the path)
	var vx2: float = rx + rw * (0.14 + hash01(seed_v * 3.0) * 0.1)
	rrect(c, Rect2(vx2 - 26.0, rt - 58.0, 52.0, 44.0), 7, Color(0.62, 0.66, 0.72), Color(0.36, 0.40, 0.48), 3)
	c.draw_circle(Vector2(vx2, rt - 58.0), 17.0, Color(0.74, 0.78, 0.84))
	var plant_x: float = rx + rw - 52.0
	c.draw_polygon(PackedVector2Array([Vector2(plant_x - 18.0, rt - 14.0),
		Vector2(plant_x + 18.0, rt - 14.0), Vector2(plant_x + 12.0, rt - 42.0),
		Vector2(plant_x - 12.0, rt - 42.0)]), PackedColorArray([Color(0.78, 0.42, 0.28)]))
	for k in 5:
		var la: float = -PI * 0.5 + (float(k) - 2.0) * 0.42 + sin(game_t * 2.0 + float(k)) * 0.05
		c.draw_line(Vector2(plant_x, rt - 42.0),
			Vector2(plant_x, rt - 42.0) + Vector2(cos(la), sin(la)) * 34.0,
			Color(0.30, 0.68, 0.36), 7.0, true)
	if bool(roof["goal"]):
		draw_fish_market(c, rx, rw, rt)

func draw_fish_market(c: Control, rx: float, rw: float, rt: float) -> void:
	var gx: float = goal_x - cam
	# stall posts + striped awning
	for sx in [gx - 130.0, gx + 130.0]:
		c.draw_line(Vector2(sx, rt - 14.0), Vector2(sx, rt - 168.0), Color(0.45, 0.32, 0.20), 11.0, true)
	for i in 8:
		var ax: float = gx - 152.0 + float(i) * 38.0
		var acol: Color = Color(0.92, 0.32, 0.34) if i % 2 == 0 else Color(0.98, 0.96, 0.90)
		c.draw_polygon(PackedVector2Array([Vector2(ax, rt - 168.0), Vector2(ax + 38.0, rt - 168.0),
			Vector2(ax + 46.0, rt - 126.0), Vector2(ax - 8.0, rt - 126.0)]), PackedColorArray([acol]))
	# sign
	rrect(c, Rect2(gx - 104.0, rt - 232.0, 208.0, 54.0), 14,
		Color(0.10, 0.34, 0.46), Color(1.0, 0.85, 0.45), 4)
	dtext(c, "FISH MARKET", Vector2(gx, rt - 205.0), 32, Color(1.0, 0.90, 0.55))
	draw_fish(c, Vector2(gx - 128.0, rt - 205.0), 0.8)
	draw_fish(c, Vector2(gx + 128.0, rt - 205.0), 0.8)
	# counter + crates of fish on ice
	rrect(c, Rect2(gx - 138.0, rt - 84.0, 276.0, 70.0), 9, Color(0.55, 0.38, 0.24), Color(0.36, 0.24, 0.14), 4)
	rrect(c, Rect2(gx - 146.0, rt - 96.0, 292.0, 20.0), 8, Color(0.85, 0.93, 0.98))
	for i in 4:
		draw_fish(c, Vector2(gx - 102.0 + float(i) * 68.0, rt - 104.0), 0.95)
	for i in 2:
		var crate_x: float = gx - 196.0 + float(i) * 392.0
		rrect(c, Rect2(crate_x - 42.0, rt - 62.0, 84.0, 48.0), 7, Color(0.72, 0.52, 0.30), Color(0.45, 0.30, 0.16), 4)
		draw_fish(c, Vector2(crate_x, rt - 70.0), 0.9)
	# string lights over the stall
	var prev := Vector2(gx - 150.0, rt - 176.0)
	for i in range(1, 13):
		var t: float = float(i) / 12.0
		var p := Vector2(gx - 150.0 + t * 300.0, rt - 176.0 + sin(t * PI) * 26.0)
		c.draw_line(prev, p, Color(0.20, 0.18, 0.24), 3.0, true)
		var bulb_col: Color = Color(1.0, 0.82, 0.40) if i % 2 == 0 else accent2()
		c.draw_circle(p + Vector2(0, 7), 9.0, Color(bulb_col, 0.35))
		c.draw_circle(p + Vector2(0, 7), 5.5, bulb_col)
		prev = p

func draw_laundry_line(c: Control, li: int) -> void:
	var ln: Dictionary = lines[li]
	var x1: float = float(ln["x1"]) - cam
	var x2: float = float(ln["x2"]) - cam
	if x2 < -60.0 or x1 > W() + 60.0:
		return
	# anchor poles on both roofs
	for ax in [x1, x2]:
		var ay: float = float(ln["y1"]) if ax == x1 else float(ln["y2"])
		c.draw_line(Vector2(ax, ay + 8.0), Vector2(ax, ay - 64.0), Color(0.42, 0.32, 0.24), 9.0, true)
		c.draw_circle(Vector2(ax, ay - 68.0), 8.0, accent())
	# two wires: the tightrope the cat walks + a lower laundry wire
	var pts := PackedVector2Array()
	var pts2 := PackedVector2Array()
	for i in 25:
		var t: float = float(i) / 24.0
		pts.append(Vector2(lerpf(x1, x2, t), line_y(li, t)))
		pts2.append(Vector2(lerpf(x1, x2, t), line_y(li, t) + 54.0))
	c.draw_polyline(pts2, Color(0.25, 0.24, 0.32, 0.8), 3.0, true)
	c.draw_polyline(pts, Color(0.18, 0.17, 0.24), 5.0, true)
	c.draw_polyline(pts, Color(1, 1, 1, 0.55), 2.0, true)
	# laundry hanging from the lower wire, swaying
	var cloth_cols: Array[Color] = [Color(0.98, 0.96, 0.90), Color(0.45, 0.75, 0.95),
		Color(0.98, 0.62, 0.68), Color(0.62, 0.90, 0.62), Color(1.0, 0.85, 0.45)]
	for k in 5:
		var t: float = 0.14 + float(k) * 0.18
		var top_p := Vector2(lerpf(x1, x2, t), line_y(li, t) + 54.0)
		var sway: float = sin(game_t * 2.2 + float(k * 2 + li)) * 7.0
		var cw: float = 46.0 + hash01(float(li * 7 + k)) * 22.0
		var ch: float = 58.0 + hash01(float(li * 11 + k * 3)) * 30.0
		var col: Color = cloth_cols[(k + li) % cloth_cols.size()]
		c.draw_polygon(PackedVector2Array([top_p + Vector2(-cw * 0.5, 0),
			top_p + Vector2(cw * 0.5, 0),
			top_p + Vector2(cw * 0.5 + sway, ch),
			top_p + Vector2(sway, ch + 8.0),
			top_p + Vector2(-cw * 0.5 + sway, ch)]), PackedColorArray([col]))
		c.draw_line(top_p + Vector2(-cw * 0.5, 10.0), top_p + Vector2(cw * 0.5, 10.0),
			col.darkened(0.18), 4.0, true)
		for px_off in [-cw * 0.36, cw * 0.36]:
			rrect(c, Rect2(top_p + Vector2(px_off - 4.0, -9.0), Vector2(8, 16)), 3, Color(0.85, 0.68, 0.40))

func draw_obstacle(c: Control, ob: Dictionary) -> void:
	var o: Dictionary = ob
	var ox: float = float(o["x"]) - cam
	var otop: float = float(o["top"])
	var ow: float = float(o["w"])
	var oh: float = float(o["h"])
	var kind: int = int(o["kind"])
	if ox < -140.0 or ox > W() + 140.0:
		return
	if kind == 0:
		# brick chimney with smoke puffs
		rrect(c, Rect2(ox - ow * 0.5, otop - oh, ow, oh), 5, Color(0.66, 0.36, 0.30), Color(0.42, 0.22, 0.18), 3)
		for r in 3:
			c.draw_line(Vector2(ox - ow * 0.5, otop - oh + 16.0 + float(r) * 17.0),
				Vector2(ox + ow * 0.5, otop - oh + 16.0 + float(r) * 17.0), Color(0.50, 0.27, 0.22), 3.0, true)
		rrect(c, Rect2(ox - ow * 0.5 - 7.0, otop - oh - 13.0, ow + 14.0, 15.0), 5, Color(0.48, 0.30, 0.26))
		c.draw_rect(Rect2(ox - 15.0, otop - oh - 22.0, 30.0, 10.0), Color(0.22, 0.18, 0.20))
		for k in 4:
			var ph: float = fmod(game_t * 0.45 + float(k) * 0.25 + hash01(ox) , 1.0)
			var sp := Vector2(ox + sin(ph * 5.0) * 12.0 + ph * 26.0, otop - oh - 30.0 - ph * 74.0)
			c.draw_circle(sp, 9.0 + ph * 15.0, Color(0.95, 0.93, 0.94, 0.55 * (1.0 - ph)))
	elif kind == 1:
		# TV antenna: mast, crossbars, blinking tip
		c.draw_line(Vector2(ox, otop), Vector2(ox, otop - oh), Color(0.30, 0.32, 0.40), 8.0, true)
		c.draw_line(Vector2(ox - 30.0, otop - 6.0), Vector2(ox, otop - 52.0), Color(0.30, 0.32, 0.40), 5.0, true)
		c.draw_line(Vector2(ox + 30.0, otop - 6.0), Vector2(ox, otop - 52.0), Color(0.30, 0.32, 0.40), 5.0, true)
		for r in 4:
			var bw: float = 52.0 - float(r) * 9.0
			var yy: float = otop - oh + 14.0 + float(r) * 24.0
			c.draw_line(Vector2(ox - bw, yy), Vector2(ox + bw, yy), Color(0.42, 0.46, 0.56), 5.0, true)
			c.draw_line(Vector2(ox - bw, yy), Vector2(ox - bw, yy - 13.0), Color(0.42, 0.46, 0.56), 4.0, true)
			c.draw_line(Vector2(ox + bw, yy), Vector2(ox + bw, yy - 13.0), Color(0.42, 0.46, 0.56), 4.0, true)
		var blink: float = 0.45 + 0.55 * maxf(0.0, sin(game_t * 3.4))
		c.draw_circle(Vector2(ox, otop - oh - 6.0), 13.0, Color(1.0, 0.30, 0.28, 0.35 * blink))
		c.draw_circle(Vector2(ox, otop - oh - 6.0), 7.0, Color(1.0, 0.34, 0.30, blink))
	else:
		# water tank on legs
		for lx in [-ow * 0.36, ow * 0.36]:
			c.draw_line(Vector2(ox + lx, otop), Vector2(ox + lx * 0.8, otop - 26.0), Color(0.40, 0.32, 0.24), 8.0, true)
		rrect(c, Rect2(ox - ow * 0.5, otop - oh, ow, oh - 22.0), 12, Color(0.58, 0.44, 0.34), Color(0.38, 0.28, 0.20), 3)
		c.draw_polygon(PackedVector2Array([Vector2(ox - ow * 0.56, otop - oh + 4.0),
			Vector2(ox + ow * 0.56, otop - oh + 4.0), Vector2(ox, otop - oh - 30.0)]),
			PackedColorArray([Color(0.46, 0.34, 0.26)]))
		for r in 2:
			c.draw_line(Vector2(ox - ow * 0.5, otop - oh + 16.0 + float(r) * 15.0),
				Vector2(ox + ow * 0.5, otop - oh + 16.0 + float(r) * 15.0), Color(0.42, 0.31, 0.23), 4.0, true)

func draw_flock(c: Control, fl: Dictionary) -> void:
	var flock: Dictionary = fl
	var fx: float = float(flock["x"]) - cam
	var fy: float = float(flock["y"])
	if fx < -220.0 or fx > W() + 220.0:
		return
	var scattered: bool = bool(flock["scattered"])
	var t: float = float(flock["t"])
	if scattered and t > 2.6:
		return
	var seed_v: float = float(flock["seed"])
	for k in 6:
		var off := Vector2(-72.0 + hash01(seed_v + float(k) * 17.0) * 144.0,
			-hash01(seed_v + float(k) * 29.0) * 10.0)
		var p := Vector2(fx, fy) + off
		var flap: float = 0.0
		if scattered:
			# burst up and away, each bird on its own heading
			var dirx: float = -1.0 if k % 2 == 0 else 1.0
			p += Vector2(dirx * (60.0 + float(k) * 34.0) * t,
				-(150.0 + float(k % 3) * 55.0) * t + 46.0 * t * t)
			flap = sin(game_t * 26.0 + float(k) * 2.0) * 13.0
		else:
			p.y += sin(game_t * 6.0 + float(k) * 1.9) * 2.0
		draw_pigeon(c, p, flap, scattered, k)

func draw_pigeon(c: Control, p: Vector2, flap: float, flying: bool, k: int) -> void:
	var grey := Color(0.62, 0.66, 0.76)
	var dark := Color(0.44, 0.48, 0.60)
	var face: float = 1.0 if k % 2 == 0 else -1.0
	# tail
	c.draw_polygon(PackedVector2Array([p + Vector2(-face * 14.0, -12.0),
		p + Vector2(-face * 34.0, -4.0), p + Vector2(-face * 30.0, 2.0),
		p + Vector2(-face * 12.0, -2.0)]), PackedColorArray([dark]))
	# body + wing
	c.draw_polygon(ellipse_pts(p + Vector2(0, -13.0), 21.0, 14.0), PackedColorArray([grey]))
	if flying:
		c.draw_polygon(PackedVector2Array([p + Vector2(-4, -20), p + Vector2(-30, -34 - flap),
			p + Vector2(8, -26)]), PackedColorArray([dark]))
		c.draw_polygon(PackedVector2Array([p + Vector2(4, -20), p + Vector2(30, -36 - flap),
			p + Vector2(12, -24)]), PackedColorArray([grey.darkened(0.12)]))
	else:
		c.draw_polygon(ellipse_pts(p + Vector2(-face * 3.0, -16.0), 15.0, 9.0),
			PackedColorArray([dark]))
		c.draw_line(p + Vector2(-6, -2), p + Vector2(-6, 3), Color(0.92, 0.45, 0.35), 3.5, true)
		c.draw_line(p + Vector2(6, -2), p + Vector2(6, 3), Color(0.92, 0.45, 0.35), 3.5, true)
	# iridescent neck + head (pecking bob when grounded)
	var peck: float = 0.0 if flying else maxf(0.0, sin(game_t * 5.0 + float(k) * 2.3)) * 7.0
	var head := p + Vector2(face * 19.0, -26.0 + peck)
	c.draw_circle(p + Vector2(face * 13.0, -20.0), 9.0, Color(0.30, 0.72, 0.62))
	c.draw_circle(head, 10.0, Color(0.50, 0.55, 0.68))
	c.draw_polygon(PackedVector2Array([head + Vector2(face * 8.0, -2.0),
		head + Vector2(face * 19.0, 1.0), head + Vector2(face * 8.0, 4.0)]),
		PackedColorArray([Color(0.95, 0.60, 0.30)]))
	c.draw_circle(head + Vector2(face * 3.0, -3.0), 2.8, Color(0.10, 0.10, 0.14))

func draw_fish(c: Control, p: Vector2, sc: float) -> void:
	c.draw_circle(p, 30.0 * sc, Color(1.0, 0.80, 0.35, 0.28))
	var body := PackedVector2Array()
	for i in 20:
		var a: float = float(i) / 20.0 * TAU
		body.append(p + Vector2(cos(a) * 26.0, sin(a) * 13.0) * sc)
	c.draw_polygon(body, PackedColorArray([Color(0.55, 0.85, 0.98)]))
	c.draw_polygon(PackedVector2Array([p + Vector2(-22, 0) * sc, p + Vector2(-40, -15) * sc,
		p + Vector2(-40, 15) * sc]), PackedColorArray([Color(0.35, 0.68, 0.92)]))
	c.draw_polygon(PackedVector2Array([p + Vector2(-4, -11) * sc, p + Vector2(8, -20) * sc,
		p + Vector2(12, -9) * sc]), PackedColorArray([Color(0.35, 0.68, 0.92)]))
	c.draw_arc(p + Vector2(4, 0) * sc, 11.0 * sc, -1.1, 1.1, 12, Color(0.25, 0.55, 0.80), 3.0 * sc, true)
	c.draw_circle(p + Vector2(15, -4) * sc, 3.6 * sc, Color(0.08, 0.14, 0.22))
	c.draw_polygon(star_points(p + Vector2(24, -18) * sc, 9.0 * sc, 4.0 * sc),
		PackedColorArray([Color(1.0, 0.88, 0.45)]))

func draw_cat(c: Control) -> void:
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
		return
	var sx: float = px - cam
	var feet := Vector2(sx, py)
	# shadow on the roof/line below
	if grounded or on_line >= 0:
		c.draw_polygon(ellipse_pts(feet + Vector2(0, 6), 40.0, 8.0),
			PackedColorArray([Color(0, 0, 0, 0.32)]))
	var tilt: float = 0.0
	if on_line >= 0:
		tilt = lean * 0.55
	elif not grounded:
		tilt = clampf(vy * 0.00035, -0.28, 0.38) * float(face_dir)
	var orange := Color(0.98, 0.58, 0.22)
	var dark := Color(0.85, 0.42, 0.14)
	var cream := Color(1.0, 0.90, 0.76)
	var f: float = float(face_dir)
	# local-to-screen with facing + tilt around the feet
	var body_c := feet + Vector2(0, -40).rotated(tilt)
	# tail: segmented curve waving behind (counterweight on the line)
	var tail_base: Vector2 = feet + Vector2(-f * 34.0, -46.0).rotated(tilt)
	var prev: Vector2 = tail_base
	for i in range(1, 7):
		var t: float = float(i) / 6.0
		var wave: float = sin(game_t * 5.0 - t * 3.4) * 10.0 \
			+ (lean * -46.0 * t if on_line >= 0 else 0.0)
		var p: Vector2 = tail_base + Vector2(-f * t * 52.0, -t * 44.0 + wave * t).rotated(tilt)
		c.draw_line(prev, p, orange if i % 2 == 0 else dark, 13.0 - t * 5.0, true)
		prev = p
	# legs: run cycle on roofs, careful steps on the line, tucked in air
	var leg_cols: Array[Color] = [dark, orange]
	for i in 4:
		var hip_x: float = -24.0 + float(i % 2) * 44.0 + (6.0 if i >= 2 else -6.0)
		var hip: Vector2 = feet + Vector2(f * hip_x, -30.0).rotated(tilt)
		var paw: Vector2
		if on_line >= 0:
			var step: float = sin(run_phase + float(i) * PI) * 13.0
			paw = feet + Vector2(f * (hip_x * 0.55 + step), 0.0).rotated(tilt)
		elif grounded and absf(vx) > 30.0:
			var stride: float = sin(run_phase + float(i) * PI * 0.9) * 24.0
			paw = feet + Vector2(f * (hip_x + stride), -maxf(0.0, cos(run_phase + float(i) * PI * 0.9)) * 13.0).rotated(tilt)
		elif grounded:
			paw = feet + Vector2(f * hip_x, 0.0).rotated(tilt)
		else:
			paw = feet + Vector2(f * (hip_x + (16.0 if hip_x > 0.0 else -12.0)), -8.0).rotated(tilt)
		c.draw_line(hip, paw, leg_cols[i % 2], 12.0, true)
		c.draw_circle(paw, 8.0, cream)
	# body + belly + stripes
	var body_pts := PackedVector2Array()
	for i in 24:
		var a: float = float(i) / 24.0 * TAU
		body_pts.append(body_c + Vector2(cos(a) * 42.0, sin(a) * 27.0).rotated(tilt))
	c.draw_polygon(body_pts, PackedColorArray([orange]))
	var belly_pts := PackedVector2Array()
	for i in 20:
		var a2: float = float(i) / 20.0 * TAU
		belly_pts.append(body_c + Vector2(f * 8.0 + cos(a2) * 28.0, 11.0 + sin(a2) * 15.0).rotated(tilt))
	c.draw_polygon(belly_pts, PackedColorArray([cream]))
	for i in 4:
		var stripe_x: float = -26.0 + float(i) * 16.0
		var s_top: Vector2 = body_c + Vector2(f * stripe_x, -25.0).rotated(tilt)
		var s_bot: Vector2 = body_c + Vector2(f * stripe_x, -8.0).rotated(tilt)
		c.draw_line(s_top, s_bot, dark, 7.0, true)
	# head, ears, face
	var head: Vector2 = feet + Vector2(f * 42.0, -66.0).rotated(tilt)
	for side in [-1.0, 1.0]:
		var ear_base: Vector2 = head + Vector2(side * 15.0 - f * 4.0, -16.0).rotated(tilt)
		c.draw_polygon(PackedVector2Array([ear_base + Vector2(-11, 4).rotated(tilt),
			ear_base + Vector2(11, 4).rotated(tilt),
			ear_base + Vector2(side * 4.0, -24.0).rotated(tilt)]), PackedColorArray([orange]))
		c.draw_polygon(PackedVector2Array([ear_base + Vector2(-6, 2).rotated(tilt),
			ear_base + Vector2(6, 2).rotated(tilt),
			ear_base + Vector2(side * 3.0, -15.0).rotated(tilt)]),
			PackedColorArray([Color(1.0, 0.72, 0.72)]))
	c.draw_circle(head, 27.0, orange)
	c.draw_polygon(ellipse_pts(head + Vector2(f * 9.0, 10.0).rotated(tilt), 16.0, 12.0),
		PackedColorArray([cream]))
	for i in 3:
		var fx2: float = -10.0 + float(i) * 10.0
		c.draw_line(head + Vector2(fx2, -24.0).rotated(tilt),
			head + Vector2(fx2, -13.0).rotated(tilt), dark, 5.0, true)
	# eyes: wide on the tightrope, happy slits near the goal
	var eye_y: float = -5.0
	for side in [-1.0, 1.0]:
		var eye: Vector2 = head + Vector2(f * 10.0 + side * 11.0, eye_y).rotated(tilt)
		if on_line >= 0 and absf(lean) > 0.55:
			c.draw_circle(eye, 7.5, Color.WHITE)
			c.draw_circle(eye + Vector2(signf(lean) * 3.0, 0), 3.6, Color(0.10, 0.12, 0.16))
		else:
			c.draw_circle(eye, 6.0, Color(0.16, 0.38, 0.20))
			c.draw_circle(eye, 3.0, Color(0.08, 0.10, 0.12))
			c.draw_circle(eye + Vector2(-2, -2), 1.8, Color.WHITE)
	var nose: Vector2 = head + Vector2(f * 22.0, 5.0).rotated(tilt)
	c.draw_polygon(PackedVector2Array([nose + Vector2(-5, -3), nose + Vector2(5, -3),
		nose + Vector2(0, 4)]), PackedColorArray([Color(0.95, 0.45, 0.52)]))
	c.draw_arc(head + Vector2(f * 15.0, 9.0).rotated(tilt), 8.0, 0.2, PI - 0.6, 10,
		Color(0.55, 0.30, 0.16), 3.0, true)
	for side in [-1.0, 1.0]:
		for k in 3:
			var w_start: Vector2 = head + Vector2(f * 18.0, 4.0 + float(k) * 5.0).rotated(tilt)
			var w_end: Vector2 = head + Vector2(f * 46.0, (float(k) - 1.0) * 9.0 + side * 2.0).rotated(tilt)
			c.draw_line(w_start, w_end, Color(1, 1, 1, 0.75), 2.5, true)
	# collar + bell
	c.draw_arc(feet + Vector2(f * 30.0, -48.0).rotated(tilt), 19.0, -0.4, PI * 0.75, 14,
		Color(0.85, 0.25, 0.32), 8.0, true)
	c.draw_circle(feet + Vector2(f * 40.0, -34.0).rotated(tilt), 7.0, Color(1.0, 0.84, 0.32))
	# balance needle over the cat on the line
	if on_line >= 0:
		var meter_c := Vector2(sx, py - 148.0)
		rrect(c, Rect2(meter_c - Vector2(96, 17), Vector2(192, 34)), 17,
			Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.7), 2)
		rrect(c, Rect2(meter_c - Vector2(34, 11), Vector2(68, 22)), 11, Color(0.35, 0.90, 0.45, 0.85))
		var nx: float = meter_c.x + clampf(lean, -1.15, 1.15) * 78.0
		var ncol: Color = Color(0.40, 0.95, 0.50) if absf(lean) < 0.45 \
			else (Color(1.0, 0.80, 0.30) if absf(lean) < 0.75 else Color(1.0, 0.38, 0.32))
		c.draw_polygon(PackedVector2Array([Vector2(nx - 11.0, meter_c.y - 24.0),
			Vector2(nx + 11.0, meter_c.y - 24.0), Vector2(nx, meter_c.y - 6.0)]),
			PackedColorArray([ncol]))
		c.draw_circle(Vector2(nx, meter_c.y), 10.0, ncol)
		dtext(c, "◀", meter_c + Vector2(-118.0, 0), 34, Color(1, 1, 1, 0.9))
		dtext(c, "▶", meter_c + Vector2(118.0, 0), 34, Color(1, 1, 1, 0.9))

func draw_controls(c: Control) -> void:
	if on_line >= 0:
		# big balance zones at both bottom corners
		for side in [-1, 1]:
			var rect := Rect2(22.0, H() - 140.0, 220.0, 116.0) if side < 0 \
				else Rect2(W() - 242.0, H() - 140.0, 220.0, 116.0)
			var hot: bool = (side < 0 and lean > 0.35) or (side > 0 and lean < -0.35)
			rrect(c, rect, 26, accent2().darkened(0.15) if hot else panel_col(),
				Color(1, 1, 1, 0.75), 3)
			dtext(c, "◀ LEAN" if side < 0 else "LEAN ▶", rect.get_center(), 36, Color.WHITE)
		return
	var lr: Rect2 = left_rect()
	var rr: Rect2 = right_rect()
	var jr: Rect2 = jump_rect()
	rrect(c, lr, 24, accent().darkened(0.12) if run_left else panel_col(), Color(1, 1, 1, 0.65), 3)
	rrect(c, rr, 24, accent().darkened(0.12) if run_right else panel_col(), Color(1, 1, 1, 0.65), 3)
	rrect(c, jr, 28, accent2().darkened(0.12) if jump_held else panel_col(), Color(1, 1, 1, 0.75), 3)
	dtext(c, "◀", lr.get_center(), 52, Color.WHITE)
	dtext(c, "▶", rr.get_center(), 52, Color.WHITE)
	dtext(c, "JUMP", jr.get_center(), 42, Color.WHITE)

# ---------------------------------------------------------------- bot
# Runs right, jumps gaps and obstacles at honest distances, and on a
# laundry line corrects the lean with the same tap impulse a player
# gets — checking the needle every step.
func selftest_step(_i: int) -> void:
	if finished or roofs.is_empty():
		return
	if on_line >= 0:
		run_right = true
		run_left = false
		jump_held = false
		if lean > 0.10 or (lean > 0.02 and lean_vel > 0.25):
			apply_balance(-1)
		elif lean < -0.10 or (lean < -0.02 and lean_vel < -0.25):
			apply_balance(1)
		return
	run_right = true
	run_left = false
	jump_held = true
	if not grounded:
		# air-brake if an obstacle jump would carry us past the edge
		for i in roofs.size():
			var r: Dictionary = roofs[i]
			var rx: float = float(r["x"])
			var edge_x: float = rx + float(r["w"])
			if px > rx and px < edge_x and edge_x - px < 185.0 and vy > -60.0 and vx > 130.0:
				run_right = false
				run_left = true
		return
	var roof: Dictionary = roofs[ground_roof]
	var edge: float = float(roof["x"]) + float(roof["w"])
	# jump an obstacle just ahead
	for ob in obstacles:
		var o: Dictionary = ob
		if int(o["roof"]) == ground_roof:
			var ahead: float = float(o["x"]) - float(o["w"]) * 0.5 - px
			if ahead > 20.0 and ahead < 92.0:
				jump_buffer = 0.14
				return
	# jump a gap at the roof edge (lines are walked onto, not jumped)
	if line_from_roof(ground_roof) < 0 and ground_roof < roofs.size() - 1:
		var to_edge: float = edge - px
		if to_edge > 8.0 and to_edge < 74.0:
			jump_buffer = 0.14

# Menu motif (extracted verbatim from core draw_menu_art, "rooftopcat" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# dusk sun, rooftops, laundry tightrope, balancing cat, pigeons
	c.draw_circle(center + Vector2(86, -84), 36, Color(1.0, 0.72, 0.40, 0.35))
	c.draw_circle(center + Vector2(86, -84), 24, Color(1.0, 0.84, 0.50))
	rrect(c, Rect2(center + Vector2(-128, 34), Vector2(104, 78)), 6,
		Color(0.55, 0.32, 0.30))
	rrect(c, Rect2(center + Vector2(30, 46), Vector2(98, 66)), 6,
		Color(0.48, 0.36, 0.42))
	rrect(c, Rect2(center + Vector2(-134, 24), Vector2(116, 14)), 5,
		Color(0.38, 0.22, 0.22))
	rrect(c, Rect2(center + Vector2(24, 36), Vector2(110, 14)), 5,
		Color(0.34, 0.26, 0.34))
	for rc_i in 4:
		var rc_wx: float = -112.0 + float(rc_i) * 26.0
		rrect(c, Rect2(center + Vector2(rc_wx, 56), Vector2(15, 20)), 3,
			Color(1.0, 0.83, 0.47) if rc_i % 2 == 0 else Color(0.42, 0.52, 0.72))
		rrect(c, Rect2(center + Vector2(48.0 + float(rc_i) * 22.0, 66),
			Vector2(13, 18)), 3,
			Color(0.42, 0.52, 0.72) if rc_i % 2 == 0 else Color(1.0, 0.83, 0.47))
	# chimney + antenna on the roofs
	rrect(c, Rect2(center + Vector2(-104, -16), Vector2(30, 42)), 4,
		Color(0.66, 0.36, 0.30), Color(0.42, 0.22, 0.18), 2)
	c.draw_line(center + Vector2(96, 38), center + Vector2(96, -34),
		Color(0.30, 0.32, 0.42), 5.0, true)
	for rc_r in 3:
		var rc_bw: float = 30.0 - float(rc_r) * 6.0
		var rc_yy: float = -26.0 + float(rc_r) * 15.0
		c.draw_line(center + Vector2(96.0 - rc_bw, rc_yy),
			center + Vector2(96.0 + rc_bw, rc_yy), Color(0.42, 0.46, 0.58), 4.0, true)
	c.draw_circle(center + Vector2(96, -40), 6,
		Color(1.0, 0.34, 0.30, 0.55 + 0.45 * maxf(0.0, sin(time_alive * 3.4))))
	# sagging laundry lines between the roofs
	var rc_pts := PackedVector2Array()
	var rc_pts2 := PackedVector2Array()
	for rc_k in 21:
		var rc_t: float = float(rc_k) / 20.0
		rc_pts.append(center + Vector2(lerpf(-88.0, 78.0, rc_t),
			lerpf(-2.0, 8.0, rc_t) + sin(rc_t * PI) * 20.0))
		rc_pts2.append(center + Vector2(lerpf(-88.0, 78.0, rc_t),
			lerpf(28.0, 38.0, rc_t) + sin(rc_t * PI) * 20.0))
	c.draw_polyline(rc_pts2, Color(0.25, 0.24, 0.34, 0.85), 3.0, true)
	c.draw_polyline(rc_pts, Color(0.18, 0.17, 0.26), 4.0, true)
	c.draw_polyline(rc_pts, Color(1, 1, 1, 0.5), 1.6, true)
	var rc_cloth: Array[Color] = [Color(0.98, 0.96, 0.90), accent2(),
		Color(0.98, 0.62, 0.68), Color(1.0, 0.85, 0.45)]
	for rc_c in 4:
		var rc_ct: float = 0.16 + float(rc_c) * 0.22
		var rc_top: Vector2 = center + Vector2(lerpf(-88.0, 78.0, rc_ct),
			lerpf(28.0, 38.0, rc_ct) + sin(rc_ct * PI) * 20.0)
		var rc_sway: float = sin(time_alive * 2.2 + float(rc_c) * 1.7) * 4.0
		c.draw_polygon(PackedVector2Array([rc_top + Vector2(-15, 0),
			rc_top + Vector2(15, 0), rc_top + Vector2(15 + rc_sway, 30),
			rc_top + Vector2(rc_sway, 35), rc_top + Vector2(-15 + rc_sway, 30)]),
			PackedColorArray([rc_cloth[rc_c]]))
	# the cat, mid-line, leaning with the breeze
	var rc_lean: float = sin(time_alive * 1.6) * 0.16
	var rc_feet: Vector2 = center + Vector2(-6, 22 + sin(time_alive * 3.0) * 2.0)
	var rc_body: Vector2 = rc_feet + Vector2(0, -30).rotated(rc_lean)
	var rc_prev: Vector2 = rc_feet + Vector2(-28, -34).rotated(rc_lean)
	for rc_s in range(1, 6):
		var rc_st: float = float(rc_s) / 5.0
		var rc_p: Vector2 = rc_feet + Vector2(-28.0 - rc_st * 40.0,
			-34.0 - rc_st * 36.0 + sin(time_alive * 5.0 - rc_st * 3.0) * 7.0).rotated(rc_lean)
		c.draw_line(rc_prev, rc_p, accent() if rc_s % 2 == 0 else accent().darkened(0.22),
			10.0 - rc_st * 4.0, true)
		rc_prev = rc_p
	for rc_leg in 4:
		var rc_hip_x: float = -18.0 + float(rc_leg % 2) * 34.0
		var rc_step: float = sin(time_alive * 6.0 + float(rc_leg) * PI) * 9.0
		c.draw_line(rc_feet + Vector2(rc_hip_x, -22).rotated(rc_lean),
			rc_feet + Vector2(rc_hip_x * 0.55 + rc_step, 0).rotated(rc_lean),
			accent().darkened(0.18), 9.0, true)
		c.draw_circle(rc_feet + Vector2(rc_hip_x * 0.55 + rc_step, 0).rotated(rc_lean),
			6, Color(1.0, 0.90, 0.76))
	var rc_body_pts := PackedVector2Array()
	for rc_b in 20:
		var rc_a: float = float(rc_b) / 20.0 * TAU
		rc_body_pts.append(rc_body + Vector2(cos(rc_a) * 34.0, sin(rc_a) * 22.0).rotated(rc_lean))
	c.draw_polygon(rc_body_pts, PackedColorArray([accent()]))
	for rc_i2 in 3:
		var rc_sx: float = -18.0 + float(rc_i2) * 14.0
		c.draw_line(rc_body + Vector2(rc_sx, -20).rotated(rc_lean),
			rc_body + Vector2(rc_sx, -6).rotated(rc_lean), accent().darkened(0.25), 6.0, true)
	var rc_head: Vector2 = rc_feet + Vector2(34, -52).rotated(rc_lean)
	for rc_side in [-1.0, 1.0]:
		var rc_ear: Vector2 = rc_head + Vector2(rc_side * 12.0 - 3.0, -13.0).rotated(rc_lean)
		c.draw_polygon(PackedVector2Array([rc_ear + Vector2(-9, 3).rotated(rc_lean),
			rc_ear + Vector2(9, 3).rotated(rc_lean),
			rc_ear + Vector2(rc_side * 3.0, -19.0).rotated(rc_lean)]),
			PackedColorArray([accent()]))
	c.draw_circle(rc_head, 22, accent())
	c.draw_circle(rc_head + Vector2(7, 8).rotated(rc_lean), 11, Color(1.0, 0.90, 0.76))
	for rc_side2 in [-1.0, 1.0]:
		var rc_eye: Vector2 = rc_head + Vector2(8.0 + rc_side2 * 9.0, -4.0).rotated(rc_lean)
		c.draw_circle(rc_eye, 5.5, Color.WHITE)
		c.draw_circle(rc_eye + Vector2(sin(time_alive * 1.6) * 2.5, 0), 2.8,
			Color(0.10, 0.12, 0.16))
	c.draw_polygon(PackedVector2Array([rc_head + Vector2(14, 3).rotated(rc_lean),
		rc_head + Vector2(23, 3).rotated(rc_lean),
		rc_head + Vector2(18, 9).rotated(rc_lean)]),
		PackedColorArray([Color(0.95, 0.45, 0.52)]))
	# pigeons scattering off the right roof + a revealed fish
	for rc_g in 3:
		var rc_gp: Vector2 = center + Vector2(52.0 + float(rc_g) * 30.0,
			-6.0 - float(rc_g) * 26.0 + sin(time_alive * 3.0 + float(rc_g)) * 4.0)
		var rc_flap: float = sin(time_alive * 18.0 + float(rc_g) * 2.0) * 8.0
		c.draw_polygon(PackedVector2Array([rc_gp + Vector2(-3, -6),
			rc_gp + Vector2(-24, -18 - rc_flap), rc_gp + Vector2(7, -10)]),
			PackedColorArray([Color(0.44, 0.48, 0.60)]))
		c.draw_polygon(PackedVector2Array([rc_gp + Vector2(3, -6),
			rc_gp + Vector2(24, -25 - rc_flap), rc_gp + Vector2(10, -8)]),
			PackedColorArray([Color(0.55, 0.59, 0.70)]))
		c.draw_circle(rc_gp, 11, Color(0.62, 0.66, 0.76))
		c.draw_circle(rc_gp + Vector2(11, -7), 7, Color(0.50, 0.55, 0.68))
		c.draw_circle(rc_gp + Vector2(7, -4), 5, Color(0.30, 0.72, 0.62))
	var rc_fish: Vector2 = center + Vector2(66, 24)
	c.draw_circle(rc_fish, 24, Color(1.0, 0.80, 0.35, 0.30))
	c.draw_polygon(PackedVector2Array([rc_fish + Vector2(-16, 0),
		rc_fish + Vector2(-30, -11), rc_fish + Vector2(-30, 11)]),
		PackedColorArray([accent2().darkened(0.18)]))
	var rc_fpts := PackedVector2Array()
	for rc_f in 16:
		var rc_fa: float = float(rc_f) / 16.0 * TAU
		rc_fpts.append(rc_fish + Vector2(cos(rc_fa) * 20.0, sin(rc_fa) * 10.0))
	c.draw_polygon(rc_fpts, PackedColorArray([accent2()]))
	c.draw_circle(rc_fish + Vector2(11, -3), 3, Color(0.08, 0.14, 0.22))
	c.draw_polygon(star_points(center + Vector2(-104, -78), 15, 7),
		PackedColorArray([Color(1.0, 0.88, 0.45)]))
