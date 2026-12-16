# Mushroom Cap Hopper — bounce across a chain of giant mushroom caps.
# Twist: a cap springs higher the longer you stand on it. Standing still
# compresses the cap and fills the spring meter; hold the left or right
# half of the screen to shuffle that way, then release to launch with
# whatever spring you have stored. Hold too long at full spring and the
# cap puffs its spores and loses charge, so launches are timed, not
# just waited out. Collect glowing spores, reach the golden mushroom.
extends "res://scripts/core.gd"

const GRAV := 1500.0
const CHARGE_TIME := 1.15
const OVER_HOLD := 0.9

var caps: Array = []       # {x, h, w, seed, move, phase, col, golden}
var spores: Array = []     # {x, h, taken, phase}
var px: float = 260.0
var py: float = 400.0
var vx: float = 0.0
var vy: float = 0.0
var grounded: bool = true
var ground_idx: int = 0
var furthest_idx: int = 0
var respawn_idx: int = 0
var charge: float = 0.0
var over_t: float = 0.0
var holding: bool = false
var hold_dir: int = 1
var face_dir: int = 1
var land_t: float = 0.0
var hearts: int = 3
var spores_got: int = 0
var spore_target: int = 5
var cam: float = 0.0
var game_t: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var prev_ground_pos: Vector2 = Vector2.ZERO
var bot_target_idx: int = 1
var cap_cols: Array[Color] = [Color(0.98, 0.35, 0.30), Color(0.95, 0.55, 0.25),
	Color(0.72, 0.42, 0.95), Color(0.25, 0.72, 0.85), Color(0.95, 0.45, 0.65)]

func game_config() -> Dictionary:
	return {
		"title": "Mushroom Cap Hopper", "subtitle": "Stand longer. Spring higher.",
		"howto": "You are a little frog crossing the forest on giant mushroom caps.\n\nStanding on a cap compresses it — the longer you stand, the more spring you store and the higher you launch. Hold the left or right half of the screen to shuffle that way, then release to spring off in that direction. In the air, hold a side to steer.\n\nCareful: stand at full spring too long and the cap puffs its spores and loses charge. Collect the spore target shown at the top, then land on the golden mushroom to finish. Falling costs a heart — you have three.",
		"hint": "Hold a side, release to spring!", "motif": "mushroom", "has_levels": true,
		"bg_top": Color(0.043, 0.20, 0.157), "bg_bot": Color(0.114, 0.416, 0.29),
		"accent": Color(1.0, 0.353, 0.306), "accent2": Color(0.49, 1.0, 0.69),
		"panel": Color(0.05, 0.22, 0.17, 0.94), }

func floor_y() -> float:
	return H() - 54.0

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	caps.clear()
	spores.clear()
	hearts = 3
	spores_got = 0
	game_t = 0.0
	finished = false
	invuln_t = 0.0
	charge = 0.0
	over_t = 0.0
	holding = false
	vx = 0.0
	vy = 0.0
	var n: int = mini(8 + level, 16)
	var x: float = 270.0
	var hgt: float = 195.0
	for i in n:
		var golden: bool = i == n - 1
		var move_kind: int = 0
		if not golden and i > 1 and level >= 2 and i % 3 == 2:
			move_kind = 1
		if not golden and i > 2 and level >= 4 and i % 4 == 3:
			move_kind = 2
		var wdt: float = 215.0 if i == 0 else rng.randf_range(158.0, 196.0) - float(mini(level, 8)) * 3.0
		if golden:
			wdt = 235.0
		caps.append({"x": x, "h": hgt, "w": maxf(wdt, 122.0), "seed": rng.randf() * 100.0, "move": move_kind,
			"phase": rng.randf() * TAU, "col": cap_cols[i % cap_cols.size()], "golden": golden})
		if i < n - 1:
			var dx: float = rng.randf_range(292.0, 352.0) + float(mini(level, 6)) * 5.0
			if i == 0:
				dx = 305.0
			var next_h: float = clampf(hgt + rng.randf_range(-68.0, 68.0), 152.0, 302.0)
			# two spores arcing over the gap
			for k in 2:
				var t: float = 0.38 + float(k) * 0.30
				var sh: float = maxf(hgt, next_h) + 138.0 + sin(t * PI) * 62.0
				spores.append({"x": x + dx * t, "h": sh, "taken": false, "phase": rng.randf() * TAU})
			x += dx
			hgt = next_h
		if i > 0 and i % 3 == 1 and not golden:
			spores.append({"x": x, "h": hgt + 168.0, "taken": false, "phase": rng.randf() * TAU})
	spore_target = mini(spores.size(), 4 + level)
	ground_idx = 0
	furthest_idx = 0
	respawn_idx = 0
	grounded = true
	var start: Vector2 = cap_pos(0)
	px = start.x
	py = start.y
	prev_ground_pos = start
	cam = 0.0
	land_t = 0.0
	bot_target_idx = 1

func cap_pos(idx: int) -> Vector2:
	var cap: Dictionary = caps[idx]
	var cx: float = float(cap["x"])
	var top: float = floor_y() - float(cap["h"])
	var move_kind: int = int(cap["move"])
	if move_kind == 1:
		top += sin(game_t * 1.35 + float(cap["phase"])) * 25.0
	elif move_kind == 2:
		cx += sin(game_t * 0.95 + float(cap["phase"])) * 36.0
	return Vector2(cx, top)

func dome_y(idx: int, at_x: float) -> float:
	# y of the cap's domed surface at a given world x
	var cap: Dictionary = caps[idx]
	var pos: Vector2 = cap_pos(idx)
	var half: float = float(cap["w"]) * 0.5
	var t: float = clampf((at_x - pos.x) / half, -1.0, 1.0)
	return pos.y + 38.0 - 38.0 * sqrt(maxf(0.0, 1.0 - t * t))

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if finished:
		return
	holding = true
	hold_dir = 1 if pos.x >= W() * 0.5 else -1
	face_dir = hold_dir

func release(_pos: Vector2) -> void:
	if not holding:
		return
	holding = false
	if finished:
		return
	# launch only once we have actually been standing a moment, so a
	# steering hold carried through a landing does not fire by accident
	if grounded and land_t > 0.16:
		launch()

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func launch() -> void:
	var dir: int = hold_dir if hold_dir != 0 else face_dir
	vx = float(dir) * (150.0 + 275.0 * charge)
	vy = -(560.0 + 640.0 * charge)
	grounded = false
	face_dir = dir
	sfx("bounce", 0.82 + charge * 0.55)
	burst(Vector2(px - cam, py - 2.0), accent2(), 10 + int(charge * 14.0), 210.0)
	if charge > 0.85:
		popup(Vector2(px - cam, py - 118.0), "FULL SPRING!", Color(1.0, 0.86, 0.35))
		buzz(30)
	charge = 0.0
	over_t = 0.0

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	invuln_t = maxf(0.0, invuln_t - delta)
	var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
	var dt: float = delta / float(steps)
	for s in steps:
		step_physics(dt)
		if finished:
			return
	# camera follows, keeping the frog left-of-centre
	var world_end: float = float(caps[caps.size() - 1]["x"]) + 320.0
	var target_cam: float = clampf(px - W() * 0.38, 0.0, maxf(0.0, world_end - W()))
	cam = lerpf(cam, target_cam, minf(1.0, delta * 4.5))
	check_spores()

func step_physics(dt: float) -> void:
	if grounded:
		land_t += dt
		var pos: Vector2 = cap_pos(ground_idx)
		# ride a moving cap
		px += pos.x - prev_ground_pos.x
		prev_ground_pos = pos
		var cap: Dictionary = caps[ground_idx]
		var half: float = float(cap["w"]) * 0.5
		if holding:
			px += float(hold_dir) * 135.0 * dt
		px = clampf(px, pos.x - half + 26.0, pos.x + half - 26.0)
		# the twist: standing compresses the cap and stores spring
		if charge < 1.0:
			charge = minf(1.0, charge + dt / CHARGE_TIME)
			over_t = 0.0
		else:
			over_t += dt
			if over_t >= OVER_HOLD:
				# cap puffs its spores and sheds the stored spring
				charge = 0.25
				over_t = 0.0
				popup(Vector2(px - cam, py - 122.0), "SPORE PUFF!", accent2())
				burst(Vector2(px - cam, py - 16.0), accent2(), 20, 190.0)
				sfx("pop", 0.8)
		py = dome_y(ground_idx, px) + charge * 15.0
		vx = 0.0
		vy = 0.0
	else:
		land_t = 0.0
		if holding:
			vx = clampf(vx + float(hold_dir) * 980.0 * dt, -485.0, 485.0)
			face_dir = hold_dir
		else:
			vx = move_toward(vx, 0.0, 55.0 * dt)
		var prev_py: float = py
		vy += GRAV * dt
		px += vx * dt
		py += vy * dt
		if vy > 0.0:
			var land_idx: int = -1
			var land_y: float = 1e9
			for i in caps.size():
				var cap2: Dictionary = caps[i]
				var pos2: Vector2 = cap_pos(i)
				var half2: float = float(cap2["w"]) * 0.5
				if absf(px - pos2.x) <= half2 - 4.0:
					var surf: float = dome_y(i, px)
					if prev_py <= surf + 10.0 and py >= surf and surf < land_y:
						land_y = surf
						land_idx = i
			if land_idx >= 0:
				land_on(land_idx)
				return
		if py > floor_y() + 16.0:
			fall()

func land_on(idx: int) -> void:
	grounded = true
	ground_idx = idx
	respawn_idx = idx
	charge = 0.04
	over_t = 0.0
	land_t = 0.0
	vy = 0.0
	vx = 0.0
	prev_ground_pos = cap_pos(idx)
	py = dome_y(idx, px)
	sfx("pop", 0.9)
	burst(Vector2(px - cam, py - 2.0), Color(0.75, 1.0, 0.8, 0.9), 9, 150.0)
	if idx > furthest_idx:
		add_score(15 * (idx - furthest_idx), Vector2(px - cam, py - 96.0), accent2())
		furthest_idx = idx
	var cap: Dictionary = caps[idx]
	if bool(cap["golden"]):
		if spores_got >= spore_target:
			finished = true
			var bonus: int = 200 + hearts * 100 + (spores_got - spore_target) * 20
			add_score(bonus, Vector2(px - cam, py - 150.0), Color(1.0, 0.86, 0.35))
			burst(Vector2(px - cam, py - 70.0), Color(1.0, 0.86, 0.35), 34, 340.0)
			game_over(true, "The golden mushroom! Spores %d/%d, hearts left %d." % [spores_got, spore_target, hearts])
		else:
			popup(Vector2(px - cam, py - 140.0), "Need %d more spores!" % (spore_target - spores_got), Color(1.0, 0.7, 0.45))
			sfx("fail", 1.0)

func fall() -> void:
	hearts -= 1
	do_shake(10.0)
	buzz(70)
	sfx("hit", 0.85)
	burst(Vector2(px - cam, floor_y() - 8.0), accent(), 24, 280.0)
	if hearts <= 0:
		finished = true
		game_over(false, "Out of hearts at cap %d of %d. Spores %d/%d." % [furthest_idx + 1, caps.size(), spores_got, spore_target])
		return
	popup(Vector2(W() * 0.5, 190.0), "OUCH! %d hearts left" % hearts, Color(1.0, 0.62, 0.5))
	var pos: Vector2 = cap_pos(respawn_idx)
	px = pos.x
	py = pos.y
	vx = 0.0
	vy = 0.0
	grounded = true
	ground_idx = respawn_idx
	charge = 0.1
	over_t = 0.0
	land_t = 0.0
	holding = false
	invuln_t = 1.0
	prev_ground_pos = pos

func check_spores() -> void:
	var centre := Vector2(px, py - 34.0)
	for sp in spores:
		var spore: Dictionary = sp
		if bool(spore["taken"]):
			continue
		var p := Vector2(float(spore["x"]), floor_y() - float(spore["h"]))
		if centre.distance_to(p) < 60.0:
			spore["taken"] = true
			spores_got += 1
			add_score(25, Vector2(p.x - cam, p.y - 30.0), accent2())
			burst(Vector2(p.x - cam, p.y), accent2(), 14, 230.0)
			sfx("collect", 1.0 + float(spores_got % 8) * 0.05)
			if spores_got == spore_target:
				popup(Vector2(W() * 0.5, 180.0), "SPORE TARGET MET — GO GOLD!", Color(1.0, 0.86, 0.35))
				sfx("success", 1.05)

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hearts else "♡")
	return "%s   Spores %d/%d" % [hearts_s, spores_got, spore_target]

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
	# moon + distant tree layers (parallax)
	c.draw_circle(Vector2(w - 150.0, 168.0), 64.0, Color(0.95, 1.0, 0.85, 0.16))
	c.draw_circle(Vector2(w - 150.0, 168.0), 40.0, Color(0.96, 1.0, 0.88, 0.92))
	c.draw_circle(Vector2(w - 164.0, 156.0), 8.0, Color(0.82, 0.88, 0.76, 0.8))
	draw_tree_layer(c, 0.22, Color(0.05, 0.20, 0.16, 0.85), 300.0, 7.0)
	draw_tree_layer(c, 0.48, Color(0.07, 0.27, 0.19, 0.95), 250.0, 19.0)
	# forest floor
	var fy: float = floor_y()
	c.draw_rect(Rect2(0, fy, w, h - fy), Color(0.09, 0.30, 0.17))
	c.draw_rect(Rect2(0, fy, w, 10.0), Color(0.20, 0.52, 0.28))
	for i in 46:
		var gx: float = fmod(float(i) * 67.0 - cam * 0.9, w + 80.0) - 40.0
		var sway: float = sin(game_t * 2.0 + float(i) * 1.7) * 4.0
		c.draw_line(Vector2(gx, fy + 8.0), Vector2(gx + sway, fy - 16.0 - hash01(float(i)) * 14.0),
			Color(0.30, 0.72, 0.38), 4.0, true)
	# little deco mushrooms on the floor
	for i in 9:
		var mx: float = fmod(float(i) * 331.0 + 90.0 - cam * 0.92, w + 160.0) - 80.0
		draw_mini_mushroom(c, Vector2(mx, fy + 6.0), 0.55 + hash01(float(i) * 3.0) * 0.5,
			cap_cols[i % cap_cols.size()])
	# caps
	for i in caps.size():
		draw_cap(c, i)
	# spores
	for sp in spores:
		var spore: Dictionary = sp
		if bool(spore["taken"]):
			continue
		var p := Vector2(float(spore["x"]) - cam, floor_y() - float(spore["h"]))
		if p.x < -60.0 or p.x > w + 60.0:
			continue
		p.y += sin(game_t * 3.0 + float(spore["phase"])) * 6.0
		var pulse: float = 0.75 + 0.25 * sin(game_t * 5.0 + float(spore["phase"]))
		c.draw_circle(p, 30.0 * pulse, Color(accent2(), 0.22))
		c.draw_circle(p, 17.0, Color(0.72, 1.0, 0.80))
		c.draw_circle(p + Vector2(-5, -6), 6.0, Color(1, 1, 1, 0.9))
		c.draw_polygon(star_points(p + Vector2(15, -15), 10.0, 4.5), PackedColorArray([Color(1.0, 0.9, 0.5)]))
	draw_frog(c)
	# fireflies
	for i in 26:
		var fx: float = fmod(hash01(float(i) * 7.0) * (w + 200.0) - cam * 0.6 + sin(game_t * 0.7 + float(i)) * 30.0, w + 200.0) - 100.0
		var fy2: float = 150.0 + hash01(float(i) * 13.0) * (h - 300.0) + cos(game_t * 1.1 + float(i) * 2.0) * 18.0
		var glow: float = 0.35 + 0.65 * maxf(0.0, sin(game_t * 2.4 + float(i) * 2.7))
		c.draw_circle(Vector2(fx, fy2), 9.0, Color(1.0, 0.92, 0.45, 0.20 * glow))
		c.draw_circle(Vector2(fx, fy2), 3.6, Color(1.0, 0.94, 0.55, 0.9 * glow))
	# progress dots under the HUD
	var dots_w: float = float(caps.size() - 1) * 30.0
	for i in caps.size():
		var dp := Vector2(w * 0.5 - dots_w * 0.5 + float(i) * 30.0, 132.0)
		var dc: Color = Color(1, 1, 1, 0.35)
		if i < furthest_idx:
			dc = accent2()
		elif i == furthest_idx:
			dc = Color(1.0, 0.86, 0.35)
		if i == caps.size() - 1:
			c.draw_polygon(star_points(dp, 12.0, 5.5), PackedColorArray([Color(1.0, 0.82, 0.30)]))
		else:
			c.draw_circle(dp, 7.0, dc)
	if grounded and not finished:
		draw_charge_meter(c)
		if holding:
			draw_aim_arc(c)

func draw_tree_layer(c: Control, par: float, col: Color, spacing: float, seed_off: float) -> void:
	var w: float = W()
	var fy: float = floor_y()
	var off: float = cam * par
	var first: int = int(floor(off / spacing))
	for i in range(-1, 8):
		var idx: int = first + i
		var tx: float = float(i) * spacing - fmod(off, spacing) + hash01(float(idx) * 3.0 + seed_off) * 70.0
		var th: float = 300.0 + hash01(float(idx) * 7.0 + seed_off) * 190.0
		c.draw_rect(Rect2(tx - 13.0, fy - th, 26.0, th), col.darkened(0.25))
		c.draw_circle(Vector2(tx, fy - th), 86.0, col)
		c.draw_circle(Vector2(tx - 58.0, fy - th + 44.0), 60.0, col)
		c.draw_circle(Vector2(tx + 58.0, fy - th + 44.0), 60.0, col)
		c.draw_circle(Vector2(tx - 24.0, fy - th - 34.0), 34.0, col.lightened(0.10))

func draw_mini_mushroom(c: Control, base: Vector2, sc: float, col: Color) -> void:
	c.draw_polygon(PackedVector2Array([base + Vector2(-9, 0) * sc, base + Vector2(9, 0) * sc,
		base + Vector2(6, -26) * sc, base + Vector2(-6, -26) * sc]), PackedColorArray([Color(0.96, 0.90, 0.78)]))
	var pts := PackedVector2Array()
	for i in 15:
		var a: float = PI + float(i) / 14.0 * PI
		pts.append(base + Vector2(cos(a) * 30.0, -24.0 + sin(a) * 22.0) * sc)
	c.draw_polygon(pts, PackedColorArray([col]))
	c.draw_circle(base + Vector2(-11, -36) * sc, 5.0 * sc, Color(1, 1, 1, 0.85))
	c.draw_circle(base + Vector2(9, -30) * sc, 4.0 * sc, Color(1, 1, 1, 0.85))

func draw_cap(c: Control, idx: int) -> void:
	var cap: Dictionary = caps[idx]
	var pos: Vector2 = cap_pos(idx)
	var cx: float = pos.x - cam
	if cx < -280.0 or cx > W() + 280.0:
		return
	var half: float = float(cap["w"]) * 0.5
	var golden: bool = bool(cap["golden"])
	var col: Color = Color(1.0, 0.78, 0.22) if golden else cap["col"]
	var squash: float = charge * 15.0 if (grounded and idx == ground_idx) else 0.0
	var top: float = pos.y + squash
	var fy: float = floor_y()
	# shadow + stem with shading
	c.draw_polygon(ellipse_pts(Vector2(cx, fy + 8.0), half * 0.72, 13.0), PackedColorArray([Color(0, 0, 0, 0.30)]))
	var stem_w: float = half * 0.42
	c.draw_polygon(PackedVector2Array([Vector2(cx - stem_w, fy + 4.0),
		Vector2(cx + stem_w, fy + 4.0), Vector2(cx + stem_w * 0.62, top + 34.0),
		Vector2(cx - stem_w * 0.62, top + 34.0)]), PackedColorArray([Color(0.95, 0.89, 0.76)]))
	c.draw_polygon(PackedVector2Array([Vector2(cx + stem_w * 0.25, fy + 4.0),
		Vector2(cx + stem_w, fy + 4.0), Vector2(cx + stem_w * 0.62, top + 34.0),
		Vector2(cx + stem_w * 0.15, top + 34.0)]), PackedColorArray([Color(0.84, 0.76, 0.62)]))
	# gills under the dome
	c.draw_polygon(ellipse_pts(Vector2(cx, top + 38.0), half * 0.96, 17.0),
		PackedColorArray([Color(0.98, 0.92, 0.80)]))
	for k in 7:
		var gx: float = cx - half * 0.78 + float(k) * half * 0.26
		c.draw_line(Vector2(cx, top + 34.0), Vector2(gx, top + 48.0), Color(0.78, 0.68, 0.52), 3.0, true)
	# dome
	var dome := PackedVector2Array()
	for i in 25:
		var a: float = PI + float(i) / 24.0 * PI
		dome.append(Vector2(cx + cos(a) * half, top + 38.0 + sin(a) * (38.0 - squash * 0.5)))
	dome.append(Vector2(cx + half, top + 42.0))
	dome.append(Vector2(cx - half, top + 42.0))
	c.draw_polygon(dome, PackedColorArray([col]))
	c.draw_polyline(PackedVector2Array([Vector2(cx - half, top + 40.0),
		Vector2(cx + half, top + 40.0)]), col.darkened(0.28), 6.0, true)
	# spots + gloss (seeded so they do not swim)
	var seed_v: float = float(cap["seed"])
	for k in 6:
		var fx: float = -0.72 + hash01(seed_v + float(k) * 17.0) * 1.44
		var fy3: float = top + 38.0 - sqrt(maxf(0.0, 1.0 - fx * fx)) * 30.0 + 4.0
		var sr: float = 7.0 + hash01(seed_v + float(k) * 29.0) * 9.0
		c.draw_circle(Vector2(cx + fx * half, fy3), sr, Color(1, 1, 1, 0.88))
	c.draw_polygon(ellipse_pts(Vector2(cx - half * 0.42, top + 13.0), half * 0.30, 9.0),
		PackedColorArray([Color(1, 1, 1, 0.30)]))
	if golden:
		var bob: float = sin(game_t * 3.2) * 6.0
		c.draw_circle(Vector2(cx, top - 74.0 + bob), 40.0, Color(1.0, 0.85, 0.35, 0.28))
		c.draw_polygon(star_points(Vector2(cx, top - 74.0 + bob), 30.0, 14.0),
			PackedColorArray([Color(1.0, 0.86, 0.32)]))
		dtext(c, "GOAL", Vector2(cx, top - 128.0 + bob), 30, Color(1.0, 0.88, 0.40))
	elif int(cap["move"]) != 0:
		dtext(c, "• • •", Vector2(cx, top - 26.0), 28, Color(1, 1, 1, 0.55))

func draw_charge_meter(c: Control) -> void:
	var sx: float = px - cam
	var rect := Rect2(sx - 66.0, py - 112.0, 132.0, 20.0)
	rrect(c, rect, 10, Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.7), 2)
	var fill_col: Color = Color(0.45, 0.95, 0.55).lerp(Color(1.0, 0.80, 0.25), charge)
	if charge >= 1.0:
		fill_col = Color(1.0, 0.45, 0.35) if int(game_t * 8.0) % 2 == 0 else Color(1.0, 0.85, 0.30)
	if charge > 0.02:
		rrect(c, Rect2(rect.position + Vector2(3, 3), Vector2((rect.size.x - 6.0) * charge, 14.0)), 7, fill_col)
	dtext(c, "SPRING", Vector2(sx, py - 132.0), 26, Color(1, 1, 1, 0.95))

func draw_aim_arc(c: Control) -> void:
	var dir: float = float(hold_dir)
	var sim_vx: float = dir * (150.0 + 275.0 * charge)
	var sim_vy: float = -(560.0 + 640.0 * charge)
	var p := Vector2(px, py - 30.0)
	var dt: float = 0.11
	for i in 9:
		sim_vy += GRAV * dt
		p += Vector2(sim_vx, sim_vy) * dt
		c.draw_circle(Vector2(p.x - cam, p.y), 6.5 - float(i) * 0.4,
			Color(1, 1, 1, 0.75 - float(i) * 0.07))

func draw_frog(c: Control) -> void:
	var sx: float = px - cam
	var feet := Vector2(sx, py)
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
		return
	# soft shadow on the cap below
	var best_y: float = -1.0
	for i in caps.size():
		var pos: Vector2 = cap_pos(i)
		var cap: Dictionary = caps[i]
		if absf(px - pos.x) <= float(cap["w"]) * 0.5:
			var sy: float = dome_y(i, px)
			if sy >= py - 4.0 and (best_y < 0.0 or sy < best_y):
				best_y = sy
	if best_y > 0.0:
		var hgt: float = clampf(best_y - py, 0.0, 300.0)
		c.draw_polygon(ellipse_pts(Vector2(sx, best_y + 5.0), lerpf(38.0, 18.0, hgt / 300.0), 7.0),
			PackedColorArray([Color(0, 0, 0, lerpf(0.38, 0.10, hgt / 300.0))]))
	var crouch: float = charge * 12.0 if grounded else 0.0
	var stretch: float = clampf(-vy * 0.012, -7.0, 11.0) if not grounded else 0.0
	var body := feet + Vector2(0, -30.0 + crouch - stretch * 0.4)
	var green := Color(0.38, 0.86, 0.42)
	var dark := Color(0.24, 0.66, 0.30)
	# legs: tucked crouch on a cap, trailing stretch in the air
	if grounded:
		c.draw_polygon(ellipse_pts(feet + Vector2(-24, -10), 20.0, 12.0), PackedColorArray([dark]))
		c.draw_polygon(ellipse_pts(feet + Vector2(24, -10), 20.0, 12.0), PackedColorArray([dark]))
		c.draw_circle(feet + Vector2(-34, -3), 9.0, green)
		c.draw_circle(feet + Vector2(34, -3), 9.0, green)
	else:
		var kick: float = sin(game_t * 16.0) * 7.0
		c.draw_line(body + Vector2(-14, 14), feet + Vector2(-26, 8 + kick), dark, 13.0, true)
		c.draw_line(body + Vector2(14, 14), feet + Vector2(26, 8 - kick), dark, 13.0, true)
		c.draw_circle(feet + Vector2(-30, 10 + kick), 9.0, green)
		c.draw_circle(feet + Vector2(30, 10 - kick), 9.0, green)
	# body + belly
	c.draw_polygon(ellipse_pts(body, 34.0, 30.0 + stretch - crouch * 0.5), PackedColorArray([green]))
	c.draw_polygon(ellipse_pts(body + Vector2(float(face_dir) * 5.0, 9.0), 21.0, 18.0),
		PackedColorArray([Color(0.92, 1.0, 0.82)]))
	c.draw_circle(body + Vector2(-18, -12), 6.0, dark)
	c.draw_circle(body + Vector2(14, -18), 5.0, dark)
	# arms
	var arm_y: float = -6.0 if grounded else -26.0
	c.draw_line(body + Vector2(-26, 2), body + Vector2(-42, arm_y + 16.0), dark, 11.0, true)
	c.draw_line(body + Vector2(26, 2), body + Vector2(42, arm_y + 16.0), dark, 11.0, true)
	c.draw_circle(body + Vector2(-44, arm_y + 18.0), 8.0, green)
	c.draw_circle(body + Vector2(44, arm_y + 18.0), 8.0, green)
	# eye stalks + eyes looking toward travel
	for side in [-1.0, 1.0]:
		var eye := body + Vector2(side * 16.0, -34.0 - stretch * 0.3)
		c.draw_line(body + Vector2(side * 13.0, -22.0), eye, green, 10.0, true)
		c.draw_circle(eye, 13.0, Color.WHITE)
		c.draw_circle(eye + Vector2(float(face_dir) * 4.0, -2.0), 6.5, Color(0.10, 0.14, 0.12))
		c.draw_circle(eye + Vector2(float(face_dir) * 4.0 - 2.0, -5.0), 2.6, Color.WHITE)
	# leaf hat + smile + cheeks
	var hat := body + Vector2(-4, -42.0 - stretch * 0.3)
	c.draw_polygon(PackedVector2Array([hat + Vector2(-24, 4), hat + Vector2(6, -14),
		hat + Vector2(30, -6), hat + Vector2(8, 8)]), PackedColorArray([Color(0.20, 0.72, 0.34)]))
	c.draw_line(hat + Vector2(-20, 3), hat + Vector2(26, -6), Color(0.12, 0.50, 0.22), 3.0, true)
	c.draw_arc(body + Vector2(float(face_dir) * 6.0, -8.0), 11.0, 0.25, PI - 0.25, 14,
		Color(0.14, 0.38, 0.18), 3.5, true)
	c.draw_circle(body + Vector2(-24, -4), 7.0, Color(1.0, 0.62, 0.58, 0.65))
	c.draw_circle(body + Vector2(26, -4), 7.0, Color(1.0, 0.62, 0.58, 0.65))

# ---------------------------------------------------------------- bot
# Competent controller: stand, let the spring charge to a level matched
# to the next gap, release to launch right, then steer in the air
# toward the next cap centre with a simple velocity controller.
func selftest_step(_i: int) -> void:
	if finished or caps.is_empty():
		return
	if grounded:
		var target_idx: int = mini(ground_idx + 1, caps.size() - 1)
		if ground_idx >= caps.size() - 1:
			target_idx = caps.size() - 2
		bot_target_idx = target_idx
		var cur: Vector2 = cap_pos(ground_idx)
		var tgt: Vector2 = cap_pos(target_idx)
		var dir: int = 1 if tgt.x >= cur.x else -1
		if not holding or hold_dir != dir:
			press(Vector2(W() * (0.78 if dir > 0 else 0.22), H() * 0.5))
			return
		var dx: float = absf(tgt.x - px)
		var rise: float = maxf(0.0, cur.y - tgt.y)
		var want: float = clampf(0.40 + (dx - 300.0) / 620.0 + rise / 520.0, 0.38, 0.66)
		if charge >= want and land_t > 0.2:
			release(Vector2(W() * 0.78, H() * 0.5))
	else:
		var tgt2: Vector2 = cap_pos(clampi(bot_target_idx, 0, caps.size() - 1))
		var desired_vx: float = clampf((tgt2.x - px) * 1.7, -430.0, 430.0)
		if vx < desired_vx - 35.0:
			holding = true
			hold_dir = 1
			face_dir = 1
		elif vx > desired_vx + 35.0:
			holding = true
			hold_dir = -1
			face_dir = -1
		else:
			holding = false

# Menu motif (extracted verbatim from core draw_menu_art, "mushroom" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# stem + gills
	c.draw_polygon(PackedVector2Array([center + Vector2(-30, 104), center + Vector2(30, 104),
		center + Vector2(19, 26), center + Vector2(-19, 26)]),
		PackedColorArray([Color(0.95, 0.89, 0.76)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(8, 104), center + Vector2(30, 104),
		center + Vector2(19, 26), center + Vector2(5, 26)]),
		PackedColorArray([Color(0.84, 0.76, 0.62)]))
	var gill_pts := PackedVector2Array()
	for i in 25:
		var ga: float = float(i) / 24.0 * TAU
		gill_pts.append(center + Vector2(cos(ga) * 96.0, 30.0 + sin(ga) * 17.0))
	c.draw_polygon(gill_pts, PackedColorArray([Color(0.98, 0.92, 0.80)]))
	# domed cap with spots and gloss
	var dome_pts := PackedVector2Array()
	for i in 25:
		var da: float = PI + float(i) / 24.0 * PI
		dome_pts.append(center + Vector2(cos(da) * 102.0, 30.0 + sin(da) * 88.0))
	dome_pts.append(center + Vector2(102, 34))
	dome_pts.append(center + Vector2(-102, 34))
	c.draw_polygon(dome_pts, PackedColorArray([accent()]))
	for sp in [Vector2(-58, -18), Vector2(-16, -44), Vector2(34, -34), Vector2(66, -4), Vector2(2, -8), Vector2(-80, 12)]:
		c.draw_circle(center + sp, 13.0, Color(1, 1, 1, 0.9))
	c.draw_circle(center + Vector2(-44, -38), 17.0, Color(1, 1, 1, 0.35))
	# little frog riding the cap
	var frog := center + Vector2(6, -66 + sin(time_alive * 3.0) * 4.0)
	c.draw_circle(frog, 27.0, Color(0.38, 0.86, 0.42))
	c.draw_circle(frog + Vector2(3, 9), 16.0, Color(0.92, 1.0, 0.82))
	for side in [-1.0, 1.0]:
		var eye := frog + Vector2(side * 14.0, -27.0)
		c.draw_circle(eye, 11.0, Color.WHITE)
		c.draw_circle(eye + Vector2(3, -2), 5.5, Color(0.10, 0.14, 0.12))
	c.draw_circle(frog + Vector2(-20, 2), 6.0, Color(1.0, 0.62, 0.58, 0.7))
	c.draw_circle(frog + Vector2(24, 2), 6.0, Color(1.0, 0.62, 0.58, 0.7))
	# glowing spores + grass
	for sp2 in [Vector2(-92, -62), Vector2(88, -78), Vector2(96, 44)]:
		c.draw_circle(center + sp2, 20.0, Color(accent2(), 0.25))
		c.draw_circle(center + sp2, 11.0, accent2())
		c.draw_polygon(star_points(center + sp2 + Vector2(13, -13), 9.0, 4.0),
			PackedColorArray([Color(1.0, 0.9, 0.5)]))
	for gx in [-84.0, -52.0, 56.0, 88.0]:
		c.draw_line(center + Vector2(gx, 108), center + Vector2(gx + 8.0, 76),
			Color(0.30, 0.72, 0.38), 6.0, true)
