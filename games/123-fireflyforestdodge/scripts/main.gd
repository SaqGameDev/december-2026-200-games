# Firefly Forest Dodge — landscape dodger. You guide one firefly
# through dark woods toward the hollow tree. Your light radius
# shrinks every second and only glowing mushrooms recharge it.
# Thorns, webs and owls are only visible inside your light;
# mushrooms glow through the dark, so you must detour to them.
# If the light dies, the forest wins.
extends "res://scripts/core.gd"

var fly: Vector2 = Vector2(320, 360)
var fly_target: Vector2 = Vector2(320, 360)
var dragging: bool = false
var light: float = 100.0
var hearts: int = 3
var dist_m: float = 0.0
var goal_m: float = 900.0
var scroll: float = 0.0
var speed_px: float = 330.0
var obstacles: Array = []   # {p, kind, r, seed, passed, base_y}
var shrooms: Array = []     # {p, seed, taken}
var motes: Array = []       # ambient drifting specks {p, seed}
var spawn_t: float = 0.8
var shroom_t: float = 1.2
var invuln_t: float = 0.0
var web_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var eaten: int = 0
var near_misses: int = 0
var hits: int = 0
var last_mark: int = 0
var warn_t: float = 0.0
var trail: Array = []

func game_config() -> Dictionary:
	return {
		"title": "Firefly Forest Dodge",
		"subtitle": "Your light is fading. Find the mushrooms.",
		"howto": "Drag anywhere to guide your firefly through the dark woods to the hollow tree.\n\nYour light shrinks every second. Thorns, spider webs and owls hide outside it — you only see them when your glow reaches them. Glowing mushrooms shine through the dark: fly over one to recharge your light and score.\n\nA thorn or owl costs a heart, a web slows you and drains extra light. If your light reaches zero, the darkness takes you. Reach the hollow tree to finish the level; deeper levels drain faster.",
		"hint": "Drag to fly - chase mushrooms",
		"motif": "fireflyforest",
		"has_levels": true,
		"bg_top": Color(0.016, 0.055, 0.078), "bg_bot": Color(0.031, 0.122, 0.110),
		"accent": Color(1.0, 0.820, 0.290), "accent2": Color(0.353, 0.937, 0.659),
		"panel": Color(0.024, 0.086, 0.078, 0.95),
	}

func light_radius() -> float:
	return 78.0 + light * 2.35

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func reset_game() -> void:
	fly = Vector2(W() * 0.26, H() * 0.5)
	fly_target = fly
	dragging = false
	light = 100.0
	hearts = 3
	dist_m = 0.0
	# Patch 10: cap distance at L12 — speed/drain/spawn cap at L8;
	# uncapped L25 was a 67s run on 3 hearts.
	goal_m = 820.0 + float(mini(level, 12)) * 160.0
	scroll = 0.0
	speed_px = 320.0 + float(mini(level, 8)) * 16.0
	obstacles.clear()
	shrooms.clear()
	trail.clear()
	motes.clear()
	for i in 36:
		motes.append({"p": Vector2(rng.randf() * W(), 110.0 + rng.randf() * (H() - 150.0)),
			"seed": rng.randf() * 10.0})
	spawn_t = 0.7
	shroom_t = 1.0
	invuln_t = 0.0
	web_t = 0.0
	t_run = 0.0
	finished = false
	eaten = 0
	near_misses = 0
	hits = 0
	last_mark = 0
	warn_t = 0.0
	# opening mushrooms teach the loop early
	# Patch 11: opening mushrooms sit well off the centre line so
	# an idle firefly cannot collect one by doing nothing.
	shrooms.append({"p": Vector2(W() + 180.0, H() * 0.30), "seed": 1.7, "taken": false})
	shrooms.append({"p": Vector2(W() + 640.0, H() * 0.74), "seed": 4.2, "taken": false})

func press(pos: Vector2) -> void:
	if finished:
		return
	dragging = true
	fly_target = clamp_fly(pos + Vector2(0, -56))

func release(_pos: Vector2) -> void:
	dragging = false

func drag(pos: Vector2, _rel: Vector2) -> void:
	if finished:
		return
	dragging = true
	fly_target = clamp_fly(pos + Vector2(0, -56))

func clamp_fly(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 90.0, W() * 0.62), clampf(p.y, 128.0, H() - 64.0))

func spawn_obstacle() -> void:
	var roll: float = rng.randf()
	var kind: int = 0
	if roll > 0.78:
		kind = 2
	elif roll > 0.55:
		kind = 1
	var y: float = rng.randf_range(150.0, H() - 90.0)
	# Patch 11: some hazards drift in near the firefly's own height,
	# so sitting still in the middle is not a safe idle strategy.
	if rng.randf() < 0.35:
		y = clampf(fly.y + rng.randf_range(-60.0, 60.0), 150.0, H() - 90.0)
	var r: float = 44.0
	if kind == 1:
		r = 58.0
	elif kind == 2:
		r = 40.0
	obstacles.append({"p": Vector2(W() + 90.0, y), "kind": kind, "r": r,
		"seed": rng.randf() * 10.0, "passed": false, "base_y": y})

func spawn_shroom() -> void:
	var y: float = rng.randf_range(160.0, H() - 100.0)
	shrooms.append({"p": Vector2(W() + 80.0, y), "seed": rng.randf() * 10.0, "taken": false})

func tick_game(delta: float) -> void:
	if finished:
		return
	var dt: float = minf(delta, 0.05)
	t_run += dt
	invuln_t = maxf(0.0, invuln_t - dt)
	web_t = maxf(0.0, web_t - dt)
	warn_t = maxf(0.0, warn_t - dt)
	var slow: float = 0.55 if web_t > 0.0 else 1.0
	var spd: float = speed_px * slow
	scroll += spd * dt
	dist_m += spd * dt * 0.16
	var mark: int = int(dist_m) / 50
	if mark > last_mark:
		last_mark = mark
		add_score(10)
	# light always shrinks; webs drain it faster
	# Patch 11: was 3.1 + 0.28/level — an idle firefly won L1
	# (100 light outlasted the 18s run). Now idle light dies just
	# short of the tree; mushroom detours are required from L1.
	var drain: float = 5.0 + float(mini(level, 8)) * 0.30
	if web_t > 0.0:
		drain += 4.0
	light -= drain * dt
	if light <= 26.0 and warn_t <= 0.0:
		warn_t = 2.2
		sfx("fail", 1.35)
		popup(Vector2(fly.x, maxf(150.0, fly.y - 92.0)), "Light fading!", Color(1.0, 0.55, 0.45))
	if light <= 0.0:
		light = 0.0
		finish(false, "Your light went out in the dark woods.\nMushrooms eaten: %d" % eaten)
		return
	# steer toward finger target with springy flight
	var to_t: Vector2 = fly_target - fly
	fly += to_t * minf(1.0, dt * (5.2 if web_t > 0.0 else 8.5))
	fly.y += sin(t_run * 6.0) * 14.0 * dt
	fly = clamp_fly(fly)
	trail.append({"p": fly, "t": 0.0})
	if trail.size() > 22:
		trail.pop_front()
	for i in trail.size():
		var tr: Dictionary = trail[i]
		tr["t"] = float(tr["t"]) + dt
	# spawning
	spawn_t -= dt
	if spawn_t <= 0.0:
		spawn_obstacle()
		var gap: float = clampf(1.05 - float(mini(level, 8)) * 0.055 - dist_m * 0.00012, 0.52, 1.05)
		spawn_t = gap * rng.randf_range(0.8, 1.25)
	shroom_t -= dt
	if shroom_t <= 0.0:
		spawn_shroom()
		shroom_t = rng.randf_range(2.6, 3.8)
	# obstacles drift left; owls swoop
	var i: int = obstacles.size() - 1
	while i >= 0:
		var o: Dictionary = obstacles[i]
		var p: Vector2 = o["p"]
		p.x -= spd * dt * (1.22 if int(o["kind"]) == 2 else 1.0)
		if int(o["kind"]) == 2:
			p.y = float(o["base_y"]) + sin(t_run * 2.6 + float(o["seed"])) * 74.0
		o["p"] = p
		var d: float = p.distance_to(fly)
		if not bool(o["passed"]) and p.x < fly.x - float(o["r"]):
			o["passed"] = true
			if d < float(o["r"]) + 52.0:
				near_misses += 1
				add_score(15, Vector2(fly.x, maxf(140.0, fly.y - 78.0)), accent2())
				sfx("pop", 1.5)
		if d < float(o["r"]) * 0.78 + 17.0 and invuln_t <= 0.0:
			hit_obstacle(o)
			obstacles.remove_at(i)
			if finished:
				return
		elif p.x < -130.0:
			obstacles.remove_at(i)
		i -= 1
	# mushrooms recharge the light
	i = shrooms.size() - 1
	while i >= 0:
		var s: Dictionary = shrooms[i]
		var sp: Vector2 = s["p"]
		sp.x -= spd * dt
		s["p"] = sp
		if not bool(s["taken"]) and sp.distance_to(fly) < 64.0:
			s["taken"] = true
			eaten += 1
			light = minf(100.0, light + 40.0)
			add_score(50, Vector2(sp.x, maxf(140.0, sp.y - 76.0)), accent())
			burst(sp, accent2(), 24, 300.0)
			burst(sp, accent(), 14, 200.0)
			sfx("collect", 1.0 + float(eaten % 5) * 0.09)
			buzz(18)
			shrooms.remove_at(i)
		elif sp.x < -90.0:
			shrooms.remove_at(i)
		i -= 1
	for m_v in motes:
		var m: Dictionary = m_v
		var mp: Vector2 = m["p"]
		mp.x -= spd * 0.35 * dt
		mp.y += sin(t_run * 1.7 + float(m["seed"])) * 12.0 * dt
		if mp.x < -10.0:
			mp.x = W() + 10.0
			mp.y = 110.0 + rng.randf() * (H() - 150.0)
		m["p"] = mp
	if dist_m >= goal_m:
		var bonus: int = hearts * 100 + int(light) * 2
		add_score(bonus)
		finish(true, "You reached the hollow tree!\nMushrooms: %d  Near misses: %d  Bonus +%d" % [eaten, near_misses, bonus])

func hit_obstacle(o: Dictionary) -> void:
	var kind: int = int(o["kind"])
	var p: Vector2 = o["p"]
	invuln_t = 1.1
	hits += 1
	do_shake(9.0)
	buzz(70)
	if kind == 1:
		web_t = 1.6
		light = maxf(1.0, light - 12.0)
		popup(Vector2(fly.x, maxf(140.0, fly.y - 84.0)), "Webbed!", Color(0.85, 0.9, 1.0))
		burst(p, Color(0.85, 0.9, 1.0), 18, 220.0)
		sfx("bounce", 0.7)
		return
	hearts -= 1
	light = maxf(1.0, light - 16.0)
	burst(fly, Color(1.0, 0.45, 0.4), 26, 320.0)
	sfx("hit", 0.9)
	popup(Vector2(fly.x, maxf(140.0, fly.y - 84.0)),
		"Owl strike!" if kind == 2 else "Thorns!", Color(1.0, 0.55, 0.45))
	if hearts <= 0:
		finish(false, "The forest hazards put out your light.\nMushrooms eaten: %d" % eaten)

func finish(win: bool, msg: String) -> void:
	if finished:
		return
	finished = true
	game_over(win, msg)

func hud_text() -> String:
	return "♥%d  %dm" % [maxi(hearts, 0), int(dist_m)]

# ---------------------------------------------------------------- drawing
func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# layered forest silhouettes scrolling at two speeds
	draw_tree_layer(c, scroll * 0.35, Color(0.05, 0.16, 0.15), 150.0, 0.0)
	draw_tree_layer(c, scroll * 0.7, Color(0.03, 0.10, 0.10), 210.0, 260.0)
	# forest floor
	c.draw_rect(Rect2(0, h - 58, w, 58), Color(0.02, 0.07, 0.06))
	for k in 18:
		var gx: float = fmod(float(k) * 137.0 - scroll, w + 80.0)
		if gx < 0.0:
			gx += w + 80.0
		gx -= 40.0
		var gh: float = 18.0 + hash01(float(k * 7)) * 26.0
		c.draw_line(Vector2(gx, h - 52), Vector2(gx - 6, h - 52 - gh), Color(0.10, 0.34, 0.26), 4.0, true)
		c.draw_line(Vector2(gx + 8, h - 52), Vector2(gx + 14, h - 50 - gh * 0.8), Color(0.13, 0.42, 0.30), 4.0, true)
	# moon
	c.draw_circle(Vector2(w - 130, 128), 44.0, Color(0.92, 0.95, 0.85, 0.20))
	c.draw_circle(Vector2(w - 130, 128), 32.0, Color(0.93, 0.95, 0.86))
	c.draw_circle(Vector2(w - 116, 118), 28.0, bg_top())
	# goal tree glow on the horizon as you near it
	var remain: float = clampf(1.0 - (goal_m - dist_m) / 260.0, 0.0, 1.0)
	if remain > 0.0:
		var tx: float = w - 70.0
		c.draw_circle(Vector2(tx, h * 0.52), 60.0 + remain * 70.0, Color(1.0, 0.82, 0.29, 0.10 + remain * 0.16))
		rrect(c, Rect2(tx - 122, 132, 184, 36), 18, Color(0.02, 0.06, 0.05, 0.72))
		dtext(c, "Hollow tree", Vector2(tx - 30, 150), 24, Color(1.0, 0.88, 0.5, 0.75 + remain * 0.25))
	# hazards (hidden by darkness drawn over them below)
	for o_v in obstacles:
		var o: Dictionary = o_v
		draw_obstacle(c, o)
	# darkness: cell grid, alpha grows beyond the light radius
	var rad: float = light_radius()
	var cell_px: float = 42.0
	var cols: int = int(ceil(w / cell_px)) + 1
	var rows: int = int(ceil(h / cell_px)) + 1
	for gy in rows:
		for gx2 in cols:
			var centre: Vector2 = Vector2((float(gx2) + 0.5) * cell_px, (float(gy) + 0.5) * cell_px)
			var d: float = centre.distance_to(fly)
			var a: float = clampf((d - rad) / 190.0, 0.0, 1.0) * 0.90
			if a > 0.02:
				c.draw_rect(Rect2(float(gx2) * cell_px - 1.0, float(gy) * cell_px - 1.0,
					cell_px + 2.0, cell_px + 2.0), Color(0.004, 0.016, 0.030, a))
	# warm halo inside the light
	c.draw_circle(fly, rad * 0.92, Color(1.0, 0.82, 0.30, 0.07))
	c.draw_circle(fly, rad * 0.58, Color(1.0, 0.85, 0.38, 0.10))
	c.draw_arc(fly, rad, 0, TAU, 56, Color(1.0, 0.85, 0.40, 0.30), 3.0, true)
	# mushrooms glow through the dark
	for s_v in shrooms:
		var s: Dictionary = s_v
		draw_shroom(c, s)
	# ambient motes only sparkle near the light
	for m_v in motes:
		var m: Dictionary = m_v
		var mp: Vector2 = m["p"]
		var md: float = mp.distance_to(fly)
		if md < rad + 60.0:
			var tw: float = 0.35 + 0.65 * absf(sin(t_run * 2.4 + float(m["seed"]) * 3.0))
			c.draw_circle(mp, 3.2, Color(1.0, 0.90, 0.55, tw * clampf(1.0 - md / (rad + 60.0), 0.0, 1.0)))
	draw_fly(c)
	draw_meters(c)

func draw_tree_layer(c: Control, off: float, col: Color, base_h: float, phase: float) -> void:
	var w: float = W()
	var h: float = H()
	for k in 9:
		var x: float = fmod(float(k) * 190.0 - off + phase, w + 260.0)
		if x < 0.0:
			x += w + 260.0
		x -= 130.0
		var th: float = base_h + hash01(float(k * 13) + phase) * 150.0
		var trunk_w: float = 26.0 + hash01(float(k * 5) + phase) * 22.0
		c.draw_rect(Rect2(x - trunk_w * 0.5, h - 54 - th, trunk_w, th), col)
		c.draw_circle(Vector2(x, h - 54 - th), 74.0 + hash01(float(k * 3) + phase) * 42.0, col)
		c.draw_circle(Vector2(x - 52, h - 30 - th), 48.0, col)
		c.draw_circle(Vector2(x + 52, h - 30 - th), 48.0, col)
		# bare branch
		c.draw_line(Vector2(x, h - 54 - th * 0.72),
			Vector2(x + 64.0 * (1.0 if k % 2 == 0 else -1.0), h - 54 - th * 0.72 - 44.0), col, 9.0, true)

func draw_obstacle(c: Control, o: Dictionary) -> void:
	var p: Vector2 = o["p"]
	var kind: int = int(o["kind"])
	var r: float = float(o["r"])
	var seed: float = float(o["seed"])
	if kind == 0:
		# thorn branch cluster
		for k in 5:
			var a: float = seed + float(k) * TAU / 5.0
			var tip: Vector2 = p + Vector2(cos(a), sin(a)) * r
			c.draw_line(p, tip, Color(0.16, 0.10, 0.07), 11.0, true)
			c.draw_line(p.lerp(tip, 0.55), p.lerp(tip, 0.55) + Vector2(cos(a + 0.9), sin(a + 0.9)) * 22.0,
				Color(0.85, 0.80, 0.62), 5.0, true)
			c.draw_line(p.lerp(tip, 0.8), p.lerp(tip, 0.8) + Vector2(cos(a - 0.9), sin(a - 0.9)) * 18.0,
				Color(0.85, 0.80, 0.62), 5.0, true)
		c.draw_circle(p, 17.0, Color(0.22, 0.14, 0.09))
		c.draw_circle(p, 9.0, Color(0.45, 0.16, 0.20))
	elif kind == 1:
		# spider web between twigs
		for k in 8:
			var a2: float = float(k) * TAU / 8.0 + seed * 0.2
			c.draw_line(p, p + Vector2(cos(a2), sin(a2)) * r, Color(0.82, 0.88, 0.95, 0.75), 2.5, true)
		for ring in 3:
			var rr: float = r * (0.36 + float(ring) * 0.30)
			var pts := PackedVector2Array()
			for k2 in 17:
				var a3: float = float(k2) / 16.0 * TAU + seed * 0.2
				var sag: float = 1.0 - 0.10 * absf(sin(a3 * 4.0))
				pts.append(p + Vector2(cos(a3), sin(a3)) * rr * sag)
			c.draw_polyline(pts, Color(0.82, 0.88, 0.95, 0.65), 2.5, true)
		# spider
		var sp: Vector2 = p + Vector2(sin(t_run * 2.0 + seed) * 8.0, -r * 0.4)
		c.draw_line(p + Vector2(0, -r), sp, Color(0.82, 0.88, 0.95, 0.6), 2.0, true)
		c.draw_circle(sp, 11.0, Color(0.10, 0.08, 0.14))
		c.draw_circle(sp + Vector2(0, 9), 8.0, Color(0.16, 0.12, 0.22))
		for k3 in 4:
			var la: float = 0.5 + float(k3) * 0.5
			c.draw_line(sp, sp + Vector2(cos(la), sin(la)) * 20.0, Color(0.10, 0.08, 0.14), 3.5, true)
			c.draw_line(sp, sp + Vector2(-cos(la), sin(la)) * 20.0, Color(0.10, 0.08, 0.14), 3.5, true)
	else:
		# swooping owl, wings flapping, eyes on you
		var flap: float = sin(t_run * 11.0 + seed * 4.0) * 26.0
		var body_col := Color(0.42, 0.30, 0.20)
		c.draw_polygon(PackedVector2Array([p + Vector2(-6, 0), p + Vector2(-58, -20 - flap),
			p + Vector2(-66, 8 - flap * 0.4), p + Vector2(-14, 16)]),
			PackedColorArray([body_col.darkened(0.18)]))
		c.draw_polygon(PackedVector2Array([p + Vector2(6, 0), p + Vector2(58, -20 - flap),
			p + Vector2(66, 8 - flap * 0.4), p + Vector2(14, 16)]),
			PackedColorArray([body_col.darkened(0.18)]))
		c.draw_circle(p + Vector2(0, 6), 27.0, body_col)
		c.draw_circle(p + Vector2(0, 14), 18.0, Color(0.78, 0.66, 0.50))
		c.draw_circle(p + Vector2(0, -16), 21.0, body_col.lightened(0.10))
		c.draw_polygon(PackedVector2Array([p + Vector2(-18, -30), p + Vector2(-8, -44), p + Vector2(-2, -28)]),
			PackedColorArray([body_col.darkened(0.25)]))
		c.draw_polygon(PackedVector2Array([p + Vector2(18, -30), p + Vector2(8, -44), p + Vector2(2, -28)]),
			PackedColorArray([body_col.darkened(0.25)]))
		var look: Vector2 = (fly - p).normalized() * 3.0
		c.draw_circle(p + Vector2(-9, -17), 8.5, Color(1.0, 0.82, 0.30))
		c.draw_circle(p + Vector2(9, -17), 8.5, Color(1.0, 0.82, 0.30))
		c.draw_circle(p + Vector2(-9, -17) + look, 4.0, Color(0.08, 0.06, 0.05))
		c.draw_circle(p + Vector2(9, -17) + look, 4.0, Color(0.08, 0.06, 0.05))
		c.draw_polygon(PackedVector2Array([p + Vector2(-5, -8), p + Vector2(5, -8), p + Vector2(0, 0)]),
			PackedColorArray([Color(0.95, 0.62, 0.20)]))

func draw_shroom(c: Control, s: Dictionary) -> void:
	var p: Vector2 = s["p"]
	var seed: float = float(s["seed"])
	var pulse: float = 0.75 + 0.25 * sin(t_run * 3.4 + seed * 3.0)
	c.draw_circle(p, 62.0 * pulse, Color(0.35, 0.94, 0.66, 0.16))
	c.draw_circle(p, 40.0 * pulse, Color(0.35, 0.94, 0.66, 0.20))
	# stem and glowing cap
	rrect(c, Rect2(p + Vector2(-9, 2), Vector2(18, 30)), 8, Color(0.90, 0.94, 0.84))
	var cap := PackedVector2Array()
	for k in 17:
		var a: float = PI + float(k) / 16.0 * PI
		cap.append(p + Vector2(cos(a) * 34.0, sin(a) * 26.0 + 4.0))
	cap.append(p + Vector2(34, 8))
	cap.append(p + Vector2(-34, 8))
	c.draw_polygon(cap, PackedColorArray([Color(0.20, 0.85, 0.58)]))
	c.draw_circle(p + Vector2(-14, -10), 6.0, Color(0.85, 1.0, 0.90))
	c.draw_circle(p + Vector2(8, -16), 7.5, Color(0.85, 1.0, 0.90))
	c.draw_circle(p + Vector2(18, -4), 5.0, Color(0.85, 1.0, 0.90))
	# rising spores
	for k2 in 4:
		var ph: float = fmod(t_run * 0.5 + seed + float(k2) * 0.27, 1.0)
		c.draw_circle(p + Vector2(sin(seed * 5.0 + float(k2) * 2.1) * 20.0, -18.0 - ph * 52.0),
			3.6 * (1.0 - ph * 0.5), Color(0.55, 1.0, 0.78, (1.0 - ph) * 0.85))
	# beacon ring so it reads as the goal through darkness
	c.draw_arc(p, 46.0 + sin(t_run * 3.4 + seed * 3.0) * 5.0, 0, TAU, 36,
		Color(0.55, 1.0, 0.78, 0.55), 3.0, true)

func draw_fly(c: Control) -> void:
	var blink: bool = invuln_t > 0.0 and int(t_run * 14.0) % 2 == 0
	# fading trail
	for i in trail.size():
		var tr: Dictionary = trail[i]
		var tp: Vector2 = tr["p"]
		var tt: float = float(tr["t"])
		c.draw_circle(tp, maxf(2.0, 11.0 - tt * 26.0), Color(1.0, 0.85, 0.40, maxf(0.0, 0.30 - tt * 0.7)))
	var wing: float = sin(t_run * 34.0) * 0.55
	var alpha: float = 0.45 if blink else 1.0
	# wings
	c.draw_polygon(PackedVector2Array([fly + Vector2(-2, -8),
		fly + Vector2(-34, -30 - wing * 16.0), fly + Vector2(-38, -6), fly + Vector2(-10, 2)]),
		PackedColorArray([Color(0.85, 0.95, 1.0, 0.55 * alpha)]))
	c.draw_polygon(PackedVector2Array([fly + Vector2(2, -8),
		fly + Vector2(34, -30 - wing * 16.0), fly + Vector2(38, -6), fly + Vector2(10, 2)]),
		PackedColorArray([Color(0.85, 0.95, 1.0, 0.55 * alpha)]))
	# body with glowing abdomen (brightness tracks the light meter)
	var glow: float = 0.35 + light / 100.0 * 0.65
	c.draw_circle(fly + Vector2(0, 12), 20.0, Color(1.0, 0.82, 0.30, 0.35 * glow * alpha))
	c.draw_circle(fly + Vector2(0, 10), 15.0, Color(0.30, 0.22, 0.14, alpha))
	c.draw_circle(fly + Vector2(0, 14), 11.0, Color(1.0, 0.84, 0.32, glow * alpha))
	c.draw_circle(fly + Vector2(0, -8), 13.0, Color(0.36, 0.27, 0.17, alpha))
	c.draw_circle(fly + Vector2(-5, -11), 3.6, Color(0.08, 0.06, 0.05, alpha))
	c.draw_circle(fly + Vector2(5, -11), 3.6, Color(0.08, 0.06, 0.05, alpha))
	c.draw_arc(fly + Vector2(0, -6), 6.0, 0.25 * PI, 0.75 * PI, 12, Color(0.08, 0.06, 0.05, alpha), 2.5, true)
	c.draw_line(fly + Vector2(-6, -19), fly + Vector2(-14, -32), Color(0.36, 0.27, 0.17, alpha), 3.5, true)
	c.draw_line(fly + Vector2(6, -19), fly + Vector2(14, -32), Color(0.36, 0.27, 0.17, alpha), 3.5, true)
	c.draw_circle(fly + Vector2(-14, -32), 4.0, Color(1.0, 0.85, 0.40, alpha))
	c.draw_circle(fly + Vector2(14, -32), 4.0, Color(1.0, 0.85, 0.40, alpha))
	if web_t > 0.0:
		c.draw_arc(fly, 34.0, 0, TAU, 28, Color(0.85, 0.9, 1.0, 0.7), 3.0, true)
		c.draw_arc(fly, 24.0, 0, TAU, 24, Color(0.85, 0.9, 1.0, 0.55), 2.5, true)

func draw_meters(c: Control) -> void:
	var w: float = W()
	# light meter below the core HUD row (score/extra/pause, y<88),
	# centred so it clears the hearts at top-left
	var bar := Rect2(w * 0.5 - 210.0, 96.0, 420.0, 34.0)
	rrect(c, bar, 17, Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.35), 2)
	var frac: float = clampf(light / 100.0, 0.0, 1.0)
	var fill_col: Color = accent() if light > 26.0 else Color(1.0, 0.42, 0.36)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(4, 4), Vector2((bar.size.x - 8.0) * frac, bar.size.y - 8.0)),
			13, fill_col)
	rrect(c, Rect2(w * 0.5 - 56, 99, 112, 28), 14, Color(0.99, 0.95, 0.82, 0.92))
	dtext(c, "LIGHT", Vector2(w * 0.5, 113), 25, Color(0.10, 0.10, 0.06))
	# distance progress under the light meter
	var prog := Rect2(w * 0.5 - 210.0, 138.0, 420.0, 16.0)
	rrect(c, prog, 8, Color(0, 0, 0, 0.45), Color(1, 1, 1, 0.25), 1)
	var pf: float = clampf(dist_m / goal_m, 0.0, 1.0)
	if pf > 0.02:
		rrect(c, Rect2(prog.position + Vector2(3, 3), Vector2((prog.size.x - 6.0) * pf, prog.size.y - 6.0)),
			5, accent2())
	c.draw_circle(Vector2(prog.position.x + prog.size.x * pf, prog.position.y + 8), 8.0, accent())
	# hearts top-left under score
	for k in 3:
		var hp: Vector2 = Vector2(52.0 + float(k) * 46.0, 112.0)
		var hc: Color = Color(1.0, 0.42, 0.48) if k < hearts else Color(1, 1, 1, 0.18)
		c.draw_polygon(heart_points(hp, 19.0), PackedColorArray([hc]))

func selftest_step(_i: int) -> void:
	if finished:
		return
	# Bot: score candidate heights — chase the nearest mushroom
	# ahead, keep clear of hazards, prefer mid-height. It only
	# "sees" hazards inside the light radius, like a player.
	var rad: float = light_radius()
	var shroom_y: float = -1.0
	var shroom_dx: float = 1e9
	for s_v in shrooms:
		var s: Dictionary = s_v
		var sp: Vector2 = s["p"]
		if sp.x > fly.x - 30.0 and sp.x - fly.x < shroom_dx:
			shroom_dx = sp.x - fly.x
			shroom_y = sp.y
	var best_y: float = fly.y
	var best_score: float = -1e18
	var cand: float = 150.0
	while cand <= H() - 90.0:
		var sc: float = -absf(cand - H() * 0.5) * 0.35
		sc -= absf(cand - fly.y) * 0.45
		if shroom_y > 0.0:
			var urgency: float = clampf(1.6 - light / 70.0, 0.5, 1.6)
			sc -= absf(cand - shroom_y) * 2.7 * urgency
		for o_v in obstacles:
			var o: Dictionary = o_v
			var p: Vector2 = o["p"]
			if p.x > fly.x - 20.0 and p.x < fly.x + rad + 130.0:
				var py: float = p.y
				if int(o["kind"]) == 2:
					py = float(o["base_y"])
				var clear: float = absf(py - cand) - float(o["r"])
				var wgt: float = clampf(1.0 - (p.x - fly.x) / (rad + 130.0), 0.15, 1.0)
				if clear < 95.0:
					sc -= (95.0 - clear) * 6.0 * wgt
		if sc > best_score:
			best_score = sc
			best_y = cand
		cand += 34.0
	press(Vector2(fly.x, best_y + 56.0))

# Menu motif (extracted verbatim from core draw_menu_art, "fireflyforest" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# dark woods: tree silhouettes, one big glowing firefly,
	# mushroom beacons along the forest floor, crescent moon
	var ffd_disc := Rect2(center + Vector2(-198, -148), Vector2(396, 296))
	rrect(c, ffd_disc, 42, Color(0.016, 0.055, 0.078), Color(0.35, 0.94, 0.66, 0.45), 3)
	c.draw_circle(center + Vector2(102, -112), 27.0, Color(0.93, 0.95, 0.86))
	c.draw_circle(center + Vector2(113, -119), 23.0, Color(0.016, 0.055, 0.078))
	for ffd_k in 5:
		var ffd_tx: float = -140.0 + float(ffd_k) * 70.0
		var ffd_th: float = 150.0 + fmod(float(ffd_k) * 53.0, 70.0)
		c.draw_rect(Rect2(center + Vector2(ffd_tx - 11, 118 - ffd_th),
			Vector2(22, ffd_th)), Color(0.03, 0.10, 0.10))
		c.draw_circle(center + Vector2(ffd_tx, 108 - ffd_th), 38.0,
			Color(0.03, 0.10, 0.10))
		c.draw_circle(center + Vector2(ffd_tx - 26, 122 - ffd_th), 24.0,
			Color(0.03, 0.10, 0.10))
		c.draw_circle(center + Vector2(ffd_tx + 26, 122 - ffd_th), 24.0,
			Color(0.03, 0.10, 0.10))
	c.draw_rect(Rect2(center + Vector2(-198, 104), Vector2(396, 44)),
		Color(0.02, 0.07, 0.06))
	# hero firefly with shrinking-light rings
	var ffd_fly: Vector2 = center + Vector2(-38, -26) \
		+ Vector2(0, sin(time_alive * 2.4) * 8.0)
	var ffd_pulse: float = 0.82 + 0.18 * sin(time_alive * 3.2)
	c.draw_circle(ffd_fly, 104.0 * ffd_pulse, Color(1.0, 0.82, 0.30, 0.10))
	c.draw_circle(ffd_fly, 72.0 * ffd_pulse, Color(1.0, 0.85, 0.38, 0.14))
	c.draw_arc(ffd_fly, 104.0 * ffd_pulse, 0, TAU, 48,
		Color(1.0, 0.85, 0.40, 0.45), 3.0, true)
	var ffd_wing: float = sin(time_alive * 26.0) * 12.0
	c.draw_polygon(PackedVector2Array([ffd_fly + Vector2(-4, -12),
		ffd_fly + Vector2(-58, -48 - ffd_wing), ffd_fly + Vector2(-64, -10),
		ffd_fly + Vector2(-16, 2)]),
		PackedColorArray([Color(0.85, 0.95, 1.0, 0.55)]))
	c.draw_polygon(PackedVector2Array([ffd_fly + Vector2(4, -12),
		ffd_fly + Vector2(58, -48 - ffd_wing), ffd_fly + Vector2(64, -10),
		ffd_fly + Vector2(16, 2)]),
		PackedColorArray([Color(0.85, 0.95, 1.0, 0.55)]))
	c.draw_circle(ffd_fly + Vector2(0, 18), 30.0, Color(1.0, 0.82, 0.30, 0.40))
	c.draw_circle(ffd_fly + Vector2(0, 16), 24.0, Color(0.30, 0.22, 0.14))
	c.draw_circle(ffd_fly + Vector2(0, 22), 18.0, Color(1.0, 0.84, 0.32))
	c.draw_circle(ffd_fly + Vector2(0, -14), 21.0, Color(0.36, 0.27, 0.17))
	c.draw_circle(ffd_fly + Vector2(-8, -18), 5.5, Color(0.08, 0.06, 0.05))
	c.draw_circle(ffd_fly + Vector2(8, -18), 5.5, Color(0.08, 0.06, 0.05))
	c.draw_arc(ffd_fly + Vector2(0, -10), 9.0, 0.25 * PI, 0.75 * PI, 14,
		Color(0.08, 0.06, 0.05), 3.5, true)
	c.draw_line(ffd_fly + Vector2(-9, -30), ffd_fly + Vector2(-22, -52),
		Color(0.36, 0.27, 0.17), 5.0, true)
	c.draw_line(ffd_fly + Vector2(9, -30), ffd_fly + Vector2(22, -52),
		Color(0.36, 0.27, 0.17), 5.0, true)
	c.draw_circle(ffd_fly + Vector2(-22, -52), 6.5, Color(1.0, 0.85, 0.40))
	c.draw_circle(ffd_fly + Vector2(22, -52), 6.5, Color(1.0, 0.85, 0.40))
	# small companion fireflies in the dark
	for ffd_k2 in 6:
		var ffd_a: float = float(ffd_k2) * 1.13 + time_alive * 0.35
		var ffd_sp: Vector2 = center + Vector2(cos(ffd_a) * 150.0,
			-40.0 + sin(ffd_a * 1.7) * 62.0)
		var ffd_tw: float = 0.4 + 0.6 * absf(sin(time_alive * 2.6 + float(ffd_k2) * 2.0))
		c.draw_circle(ffd_sp, 9.0, Color(1.0, 0.85, 0.40, 0.25 * ffd_tw))
		c.draw_circle(ffd_sp, 4.5, Color(1.0, 0.88, 0.45, ffd_tw))
	# glowing mushrooms on the floor
	var ffd_shrooms: Array = [[-148.0, 1.0], [-52.0, 0.72], [62.0, 1.15], [152.0, 0.8]]
	for ffd_si in ffd_shrooms.size():
		var ffd_sx: float = float(ffd_shrooms[ffd_si][0])
		var ffd_ss: float = float(ffd_shrooms[ffd_si][1])
		var ffd_base: Vector2 = center + Vector2(ffd_sx, 118)
		var ffd_glow: float = 0.75 + 0.25 * sin(time_alive * 3.4 + float(ffd_si) * 1.9)
		c.draw_circle(ffd_base + Vector2(0, -18 * ffd_ss), 44.0 * ffd_ss * ffd_glow,
			Color(0.35, 0.94, 0.66, 0.18))
		rrect(c, Rect2(ffd_base + Vector2(-8 * ffd_ss, -26 * ffd_ss),
			Vector2(16 * ffd_ss, 26 * ffd_ss)), 7, Color(0.90, 0.94, 0.84))
		var ffd_cap := PackedVector2Array()
		for ffd_k3 in 17:
			var ffd_ca: float = PI + float(ffd_k3) / 16.0 * PI
			ffd_cap.append(ffd_base + Vector2(cos(ffd_ca) * 32.0 * ffd_ss,
				-24.0 * ffd_ss + sin(ffd_ca) * 24.0 * ffd_ss))
		ffd_cap.append(ffd_base + Vector2(32 * ffd_ss, -20 * ffd_ss))
		ffd_cap.append(ffd_base + Vector2(-32 * ffd_ss, -20 * ffd_ss))
		c.draw_polygon(ffd_cap, PackedColorArray([Color(0.20, 0.85, 0.58)]))
		c.draw_circle(ffd_base + Vector2(-12 * ffd_ss, -36 * ffd_ss),
			5.5 * ffd_ss, Color(0.85, 1.0, 0.90))
		c.draw_circle(ffd_base + Vector2(9 * ffd_ss, -42 * ffd_ss),
			6.5 * ffd_ss, Color(0.85, 1.0, 0.90))
	# light meter pill under the clearing
	rrect(c, Rect2(center + Vector2(-110, 128), Vector2(220, 22)), 11,
		Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.35), 2)
	rrect(c, Rect2(center + Vector2(-106, 132), Vector2(138, 14)), 7, accent())
	dtext(c, "LIGHT", center + Vector2(0, 139), 19, Color(0.10, 0.10, 0.06))
