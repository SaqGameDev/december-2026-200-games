# Avalanche Slope Dodge — portrait dodger. You ski a pine slope with a
# wall of snow roaring behind you. The wall gains fast while you ski
# straight and loses ground while you carve hard turns, so the safe
# line is a weaving one. Shaving past trees and rocks pays a risky-line
# boost that shoves the wall back; flag gates pay points. A crash is a
# stumble that lets the wall jump closer. Reach the distance goal
# before the gap meter hits zero.
extends "res://scripts/core.gd"

var skier_x: float = 360.0
var target_x: float = 360.0
var skier_vx: float = 0.0
var dragging: bool = false
var dist_m: float = 0.0
var goal_m: float = 1000.0
var speed_px: float = 470.0
var gap_m: float = 58.0
var carve: float = 0.0          # 0 = straight, 1 = hard carve
var boost_t: float = 0.0
var invuln_t: float = 0.0
var stumble_t: float = 0.0
var obstacles: Array = []       # {p, kind, r, seed, passed}
var gates: Array = []           # {y, cx, half, done}
var tracks: Array = []          # recent ski-track points {p, a}
var spray_t: float = 0.0
var spawn_t: float = 0.6
var gate_t: float = 2.4
var scroll: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var near_misses: int = 0
var gates_hit: int = 0
var stumbles: int = 0
var last_score_mark: int = 0
var warn_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Avalanche Slope Dodge",
		"subtitle": "Carve turns. The snow wall hates them.",
		"howto": "Drag to steer your skier down the slope and reach the distance goal before the avalanche catches you.\n\nWatch the gap meter: the snow wall gains fast while you ski straight, but slows and falls back while you carve hard turns — so keep weaving. Shave close past trees and rocks for a risky-line boost that pushes the wall back, and thread the flag gates for points — gates push the wall back a little too.\n\nCrashing is a stumble: you slow down and the wall jumps closer. If the gap hits zero, the snow takes you.",
		"hint": "Drag to carve, slow the wall",
		"motif": "avalanche",
		"has_levels": true,
		"bg_top": Color(0.36, 0.58, 0.86), "bg_bot": Color(0.85, 0.92, 1.0),
		"accent": Color(0.89, 0.23, 0.23), "accent2": Color(0.12, 0.44, 0.82),
		"panel": Color(0.10, 0.20, 0.38, 0.95),
	}

func skier_y() -> float:
	return H() - 460.0

func slope_left() -> float:
	return 86.0

func slope_right() -> float:
	return W() - 86.0

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func reset_game() -> void:
	skier_x = W() * 0.5
	target_x = skier_x
	skier_vx = 0.0
	dragging = false
	dist_m = 0.0
	goal_m = 850.0 + float(mini(level, 8)) * 150.0
	speed_px = 450.0 + float(mini(level, 8)) * 22.0
	gap_m = 68.0
	carve = 0.0
	boost_t = 0.0
	invuln_t = 0.0
	stumble_t = 0.0
	obstacles.clear()
	gates.clear()
	tracks.clear()
	spray_t = 0.0
	spawn_t = 0.55
	gate_t = 2.3
	scroll = 0.0
	t_run = 0.0
	finished = false
	near_misses = 0
	gates_hit = 0
	stumbles = 0
	last_score_mark = 0
	warn_t = 0.0

func press(pos: Vector2) -> void:
	if finished:
		return
	dragging = true
	target_x = clampf(pos.x, slope_left() + 34.0, slope_right() - 34.0)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if dragging and not finished:
		target_x = clampf(pos.x, slope_left() + 34.0, slope_right() - 34.0)

func release(_pos: Vector2) -> void:
	dragging = false

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	var dt: float = minf(delta, 0.05)
	t_run += dt
	boost_t = maxf(0.0, boost_t - dt)
	invuln_t = maxf(0.0, invuln_t - dt)
	stumble_t = maxf(0.0, stumble_t - dt)
	warn_t = maxf(0.0, warn_t - dt)
	# steering: spring toward the finger, real lateral velocity
	var want_vx: float = clampf((target_x - skier_x) * 7.5, -560.0, 560.0)
	skier_vx = move_toward(skier_vx, want_vx, 2400.0 * dt)
	skier_x = clampf(skier_x + skier_vx * dt,
		slope_left() + 30.0, slope_right() - 30.0)
	# turn detection: lateral speed is the carve
	var carve_now: float = clampf(absf(skier_vx) / 300.0, 0.0, 1.0)
	carve = lerpf(carve, carve_now, minf(1.0, dt * 6.0))
	# downhill speed: straights are fast, carves scrub speed, boost adds
	var base: float = 450.0 + float(mini(level, 8)) * 22.0 \
		+ (dist_m / goal_m) * 90.0
	speed_px = base + (1.0 - carve) * 70.0 - carve * 55.0
	if boost_t > 0.0:
		speed_px += 150.0
	if stumble_t > 0.0:
		speed_px *= 0.45
	scroll += speed_px * dt
	dist_m += speed_px * dt / 24.0
	# distance trickle score
	var mark: int = int(dist_m) / 25
	if mark > last_score_mark:
		last_score_mark = mark
		add_score(5)
	# THE TWIST: wall pressure vs carving. Straight = wall gains fast;
	# hard carve = wall slows and falls back.
	var pressure: float = 1.7 + float(mini(level, 8)) * 0.22 \
		+ (dist_m / goal_m) * 1.4
	var gap_rate: float = -pressure + carve * 7.0
	if boost_t > 0.0:
		gap_rate += 2.2
	if stumble_t > 0.0:
		gap_rate -= 3.0
	gap_m = clampf(gap_m + gap_rate * dt, 0.0, 78.0)
	if gap_m < 16.0 and warn_t <= 0.0:
		warn_t = 1.4
		sfx("fail", 1.25)
		do_shake(4.0)
	# ski tracks
	tracks.push_front({"x": skier_x, "y": skier_y() + 46.0, "a": 0.5})
	if tracks.size() > 46:
		tracks.pop_back()
	for tr_v in tracks:
		var tr: Dictionary = tr_v
		tr["y"] = float(tr["y"]) + speed_px * dt
		tr["a"] = float(tr["a"]) - dt * 0.55
	# carve spray
	spray_t -= dt
	if carve > 0.45 and spray_t <= 0.0:
		spray_t = 0.09
		burst(Vector2(skier_x - signf(skier_vx) * 26.0, skier_y() + 40.0),
			Color(1, 1, 1, 0.9), 5, 170.0)
	_spawn(dt)
	_step_obstacles(dt)
	if finished:
		return
	_step_gates(dt)
	if gap_m <= 0.0:
		_caught()
		return
	if dist_m >= goal_m:
		finished = true
		var bonus: int = int(gap_m) * 10 + gates_hit * 40
		add_score(bonus)
		burst(Vector2(skier_x, skier_y() - 60.0), accent(), 34, 380.0)
		game_over(true, "Outran the avalanche! Gap left %dm, gates %d, risky lines %d." % [int(gap_m), gates_hit, near_misses])

func _caught() -> void:
	finished = true
	burst(Vector2(skier_x, skier_y()), Color(1, 1, 1), 48, 460.0)
	do_shake(14.0)
	buzz(90)
	game_over(false, "The avalanche caught you at %dm of %dm. Carve more turns!" % [int(dist_m), int(goal_m)])

func _spawn(dt: float) -> void:
	spawn_t -= dt
	if spawn_t <= 0.0:
		var density: float = clampf(430.0 / speed_px, 0.62, 1.05) \
			- float(mini(level, 6)) * 0.035
		spawn_t = maxf(0.5, density) * rng.randf_range(0.85, 1.15)
		var count: int = rng.randi_range(2, 3)
		if level >= 3 and rng.randf() < 0.4:
			count = 4
		# leave a guaranteed weaving gap somewhere on the row
		var gap_cx: float = rng.randf_range(slope_left() + 110.0,
			slope_right() - 110.0)
		var placed: Array = []
		var tries: int = 0
		while placed.size() < count and tries < 24:
			tries += 1
			var x: float = rng.randf_range(slope_left() + 44.0,
				slope_right() - 44.0)
			if absf(x - gap_cx) < 108.0:
				continue
			var clash: bool = false
			for px_v in placed:
				if absf(float(px_v) - x) < 96.0:
					clash = true
			if clash:
				continue
			placed.append(x)
			var kind: String = "tree" if rng.randf() < 0.62 else "rock"
			obstacles.append({"p": Vector2(x, -90.0 - rng.randf_range(0.0, 60.0)),
				"kind": kind, "r": rng.randf_range(30.0, 40.0),
				"seed": rng.randf() * 100.0, "passed": false})
	gate_t -= dt
	if gate_t <= 0.0:
		gate_t = rng.randf_range(4.6, 6.4)
		gates.append({"y": -80.0,
			"cx": rng.randf_range(slope_left() + 150.0, slope_right() - 150.0),
			"half": 92.0, "done": false})

func _step_obstacles(dt: float) -> void:
	var sy: float = skier_y()
	var i: int = obstacles.size() - 1
	while i >= 0:
		var o: Dictionary = obstacles[i]
		var p: Vector2 = o["p"]
		p.y += speed_px * dt
		o["p"] = p
		var r: float = float(o["r"])
		# crash: stumble, wall jumps closer
		if invuln_t <= 0.0 and absf(p.y - sy) < r + 26.0 \
				and absf(p.x - skier_x) < r * 0.78 + 20.0:
			stumbles += 1
			invuln_t = 1.5
			stumble_t = 0.85
			gap_m = maxf(0.0, gap_m - 6.0)
			skier_vx = -skier_vx * 0.35
			burst(Vector2(skier_x, sy), Color(1, 1, 1), 30, 360.0)
			burst(p, Color(0.55, 0.75, 0.45) if str(o["kind"]) == "tree" \
				else Color(0.62, 0.64, 0.70), 18, 300.0)
			popup(Vector2(skier_x, sy - 150.0), "STUMBLE! WALL +6m", accent())
			sfx("hit", 0.85)
			do_shake(10.0)
			buzz(70)
			obstacles.remove_at(i)
			i -= 1
			if gap_m <= 0.0:
				_caught()
				return
			continue
		# risky line: shave past close without touching
		if not bool(o["passed"]) and p.y > sy + r:
			o["passed"] = true
			var lat: float = absf(p.x - skier_x)
			if lat < r + 74.0 and invuln_t <= 0.0:
				near_misses += 1
				boost_t = 1.7
				gap_m = minf(78.0, gap_m + 4.5)
				add_score(75, Vector2(skier_x, sy - 92.0), accent())
				popup(Vector2(skier_x, sy - 156.0), "RISKY LINE BOOST!", accent2())
				sfx("collect", 1.2)
				burst(Vector2(skier_x, sy + 30.0), Color(1, 1, 1), 14, 260.0)
			else:
				add_score(10)
		if p.y > H() + 110.0:
			obstacles.remove_at(i)
		i -= 1

func _step_gates(dt: float) -> void:
	var sy: float = skier_y()
	var i: int = gates.size() - 1
	while i >= 0:
		var g: Dictionary = gates[i]
		var gy: float = float(g["y"]) + speed_px * dt
		g["y"] = gy
		if not bool(g["done"]) and gy >= sy:
			g["done"] = true
			var off: float = absf(skier_x - float(g["cx"]))
			if off <= float(g["half"]):
				gates_hit += 1
				var centre_bonus: bool = off < 34.0
				var pts: int = 200 if centre_bonus else 120
				gap_m = minf(78.0, gap_m + 2.5)
				add_score(pts, Vector2(skier_x, sy - 92.0), accent2())
				popup(Vector2(skier_x, sy - 156.0),
					"CENTRE GATE!" if centre_bonus else "GATE!", accent2())
				sfx("success", 1.15 if centre_bonus else 1.0)
				burst(Vector2(skier_x, sy - 40.0), accent2(), 18, 300.0)
			else:
				popup(Vector2(clampf(float(g["cx"]), 150.0, W() - 150.0),
					sy - 120.0), "gate missed", Color(0.35, 0.45, 0.60))
		if gy > H() + 90.0:
			gates.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "%d/%dm" % [int(dist_m), int(goal_m)]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 22:
		var a: float = float(i) / 22.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# groomed piste with scrolling corduroy
	c.draw_rect(Rect2(slope_left(), 0, slope_right() - slope_left(), h),
		Color(0.94, 0.97, 1.0))
	var stripe_h: float = 92.0
	var off: float = fmod(scroll, stripe_h * 2.0)
	for k in int(h / stripe_h) + 3:
		var yy: float = -stripe_h * 2.0 + off + float(k) * stripe_h
		if k % 2 == 0:
			c.draw_rect(Rect2(slope_left(), yy, slope_right() - slope_left(),
				stripe_h), Color(0.86, 0.92, 0.99))
	for lx in 5:
		var x: float = slope_left() + 62.0 + float(lx) * 106.0
		c.draw_line(Vector2(x, 0), Vector2(x, h), Color(0.80, 0.88, 0.97), 5.0, true)
	# forest banks either side
	_draw_bank(c, 0.0, slope_left())
	_draw_bank(c, slope_right(), w)
	# edge poles whipping past
	var pole_off: float = fmod(scroll, 150.0)
	for k in int(h / 150.0) + 2:
		var py: float = -150.0 + pole_off + float(k) * 150.0
		for side_x in [slope_left() - 8.0, slope_right() + 8.0]:
			c.draw_line(Vector2(side_x, py), Vector2(side_x, py - 52.0),
				Color(0.30, 0.32, 0.40), 6.0, true)
			c.draw_polygon(PackedVector2Array([Vector2(side_x, py - 52.0),
				Vector2(side_x + (30.0 if side_x < w * 0.5 else -30.0), py - 42.0),
				Vector2(side_x, py - 32.0)]), PackedColorArray([accent()]))
	# ski tracks
	for tr_v in tracks:
		var tr: Dictionary = tr_v
		var a: float = clampf(float(tr["a"]), 0.0, 0.5)
		if a <= 0.01:
			continue
		var tx: float = float(tr["x"])
		var ty: float = float(tr["y"])
		c.draw_circle(Vector2(tx - 15.0, ty), 4.5, Color(0.72, 0.82, 0.95, a))
		c.draw_circle(Vector2(tx + 15.0, ty), 4.5, Color(0.72, 0.82, 0.95, a))
	# gates under obstacles
	for g_v in gates:
		_draw_gate(c, g_v)
	# obstacles back-to-front
	var sorted: Array = obstacles.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["p"] as Vector2).y < (b["p"] as Vector2).y)
	for o_v in sorted:
		var o: Dictionary = o_v
		if str(o["kind"]) == "tree":
			_draw_pine(c, o["p"], float(o["r"]) / 34.0, float(o["seed"]))
		else:
			_draw_rock(c, o["p"], float(o["r"]), float(o["seed"]))
	_draw_skier(c)
	_draw_avalanche(c)
	_draw_meters(c)

func _draw_bank(c: Control, x0: float, x1: float) -> void:
	c.draw_rect(Rect2(x0, 0, x1 - x0, H()), Color(0.16, 0.34, 0.30))
	var bw: float = x1 - x0
	var off: float = fmod(scroll * 1.0, 168.0)
	for k in int(H() / 168.0) + 3:
		var yy: float = -168.0 + off + float(k) * 168.0
		var seed_v: float = float(k) * 7.0 + x0
		var px: float = x0 + bw * (0.30 + 0.40 * hash01(seed_v))
		_draw_pine(c, Vector2(px, yy), 0.92 + 0.35 * hash01(seed_v + 3.0),
			seed_v)
		c.draw_circle(Vector2(x0 + bw * hash01(seed_v + 9.0), yy + 62.0),
			16.0, Color(0.92, 0.96, 1.0, 0.8))

func _draw_pine(c: Control, base: Vector2, sc: float, seed_v: float) -> void:
	c.draw_polygon(ellipse_pts(base + Vector2(8, 30) * sc, 40.0 * sc, 12.0 * sc),
		PackedColorArray([Color(0.55, 0.68, 0.88, 0.45)]))
	c.draw_rect(Rect2(base + Vector2(-7, 2) * sc, Vector2(14, 34) * sc),
		Color(0.42, 0.28, 0.16))
	var greens: Array = [Color(0.13, 0.40, 0.27), Color(0.17, 0.50, 0.32),
		Color(0.22, 0.60, 0.37)]
	for tier in 3:
		var tw: float = (52.0 - float(tier) * 14.0) * sc
		var ty: float = base.y + (16.0 - float(tier) * 42.0) * sc
		c.draw_polygon(PackedVector2Array([Vector2(base.x - tw, ty),
			Vector2(base.x + tw, ty), Vector2(base.x, ty - 66.0 * sc)]),
			PackedColorArray([greens[tier]]))
		c.draw_polygon(PackedVector2Array([
			Vector2(base.x - tw * 0.52, ty - 26.0 * sc),
			Vector2(base.x + tw * 0.52, ty - 26.0 * sc),
			Vector2(base.x, ty - 66.0 * sc)]),
			PackedColorArray([Color(0.96, 0.98, 1.0, 0.85)]))
	if hash01(seed_v) < 0.4:
		c.draw_circle(base + Vector2(0, -112) * sc, 6.0 * sc,
			Color(1.0, 0.85, 0.35))

func _draw_rock(c: Control, p: Vector2, r: float, seed_v: float) -> void:
	c.draw_polygon(ellipse_pts(p + Vector2(8, r * 0.72), r * 1.05, r * 0.34),
		PackedColorArray([Color(0.55, 0.68, 0.88, 0.45)]))
	var pts := PackedVector2Array()
	for k in 8:
		var a: float = float(k) / 8.0 * TAU + seed_v
		var wob: float = 0.78 + 0.34 * hash01(seed_v + float(k) * 3.1)
		pts.append(p + Vector2(cos(a) * r * wob, sin(a) * r * 0.82 * wob))
	c.draw_polygon(pts, PackedColorArray([Color(0.50, 0.53, 0.60)]))
	var outline := PackedVector2Array(pts)
	outline.append(pts[0])
	c.draw_polyline(outline, Color(0.34, 0.37, 0.44), 4.0, true)
	# snow cap + facet lines
	c.draw_polygon(PackedVector2Array([p + Vector2(-r * 0.62, -r * 0.30),
		p + Vector2(-r * 0.18, -r * 0.78), p + Vector2(r * 0.42, -r * 0.62),
		p + Vector2(r * 0.55, -r * 0.22), p + Vector2(0, -r * 0.08)]),
		PackedColorArray([Color(0.97, 0.99, 1.0)]))
	c.draw_line(p + Vector2(-r * 0.5, r * 0.1), p + Vector2(r * 0.1, r * 0.45),
		Color(0.38, 0.41, 0.48), 4.0, true)
	c.draw_line(p + Vector2(r * 0.45, -r * 0.05), p + Vector2(r * 0.15, r * 0.5),
		Color(0.38, 0.41, 0.48), 4.0, true)

func _draw_gate(c: Control, g: Dictionary) -> void:
	var gy: float = float(g["y"])
	var cx: float = float(g["cx"])
	var half: float = float(g["half"])
	var done: bool = bool(g["done"])
	# dashed line between the flags
	for k in 6:
		var dx: float = cx - half + 14.0 + float(k) * (half * 2.0 - 28.0) / 6.0
		c.draw_rect(Rect2(dx, gy - 4.0, 18.0, 8.0),
			Color(accent2(), 0.35 if done else 0.75))
	for side in [-1.0, 1.0]:
		var base := Vector2(cx + side * half, gy)
		var fcol: Color = accent() if side < 0.0 else accent2()
		if done:
			fcol = fcol.darkened(0.35)
		c.draw_polygon(ellipse_pts(base + Vector2(4, 6), 22, 7),
			PackedColorArray([Color(0.55, 0.68, 0.88, 0.4)]))
		c.draw_line(base, base + Vector2(0, -92), Color(0.28, 0.30, 0.38), 7.0, true)
		var wave: float = sin(t_run * 8.0 + side * 2.0) * 6.0
		c.draw_polygon(PackedVector2Array([base + Vector2(0, -92),
			base + Vector2(-side * 54.0, -78.0 + wave),
			base + Vector2(0, -60)]), PackedColorArray([fcol]))
		c.draw_circle(base + Vector2(0, -96), 7.0, Color(1.0, 0.85, 0.35))

func _draw_skier(c: Control) -> void:
	var sy: float = skier_y()
	var p := Vector2(skier_x, sy)
	var lean: float = clampf(skier_vx * 0.00065, -0.42, 0.42)
	var blink: bool = invuln_t > 0.0 and int(t_run * 12.0) % 2 == 0
	c.draw_polygon(ellipse_pts(p + Vector2(6, 52), 44, 13),
		PackedColorArray([Color(0.55, 0.68, 0.88, 0.5)]))
	if blink:
		return
	# skis angled with the carve
	for side in [-1.0, 1.0]:
		var tip: Vector2 = p + Vector2(side * 17.0, -58.0).rotated(lean)
		var tail: Vector2 = p + Vector2(side * 17.0, 52.0).rotated(lean)
		c.draw_line(tail, tip, Color(0.16, 0.30, 0.62), 11.0, true)
		c.draw_line(tail, tip, accent2(), 6.0, true)
		c.draw_circle(tip, 6.0, accent())
	# legs
	for side in [-1.0, 1.0]:
		var boot: Vector2 = p + Vector2(side * 17.0, 6.0).rotated(lean)
		var hip: Vector2 = p + Vector2(side * 13.0, 30.0).rotated(lean)
		c.draw_line(hip, boot, Color(0.18, 0.24, 0.48), 16.0, true)
		c.draw_circle(boot, 10.0, Color(0.25, 0.18, 0.14))
	# poles planted wide in a carve
	for side in [-1.0, 1.0]:
		var hand: Vector2 = p + Vector2(side * 34.0, 8.0).rotated(lean)
		var plant: Vector2 = p + Vector2(side * (52.0 + carve * 22.0),
			44.0).rotated(lean)
		c.draw_line(hand, plant, Color(0.35, 0.38, 0.45), 5.0, true)
		c.draw_circle(hand, 9.0, Color(0.15, 0.35, 0.75))
	# torso jacket
	var torso := PackedVector2Array()
	for k in 20:
		var a: float = float(k) / 20.0 * TAU
		torso.append(p + Vector2(cos(a) * 27.0, 24.0 + sin(a) * 31.0).rotated(lean))
	c.draw_polygon(torso, PackedColorArray([accent()]))
	c.draw_line(p + Vector2(0, -2).rotated(lean),
		p + Vector2(0, 50).rotated(lean), Color(1.0, 0.85, 0.40), 8.0, true)
	# arms
	for side in [-1.0, 1.0]:
		c.draw_line(p + Vector2(side * 20.0, 12.0).rotated(lean),
			p + Vector2(side * 34.0, 8.0).rotated(lean), accent().darkened(0.12), 14.0, true)
	# scarf streaming behind (uphill)
	var flutter: float = sin(t_run * 11.0) * 9.0
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-8, 2).rotated(lean), p + Vector2(10, 0).rotated(lean),
		p + Vector2(16.0 + flutter - skier_vx * 0.05, 62.0).rotated(lean),
		p + Vector2(-2.0 + flutter - skier_vx * 0.05, 66.0).rotated(lean)]),
		PackedColorArray([Color(0.98, 0.75, 0.20)]))
	# head + helmet + goggles
	var head: Vector2 = p + Vector2(0, -16).rotated(lean)
	c.draw_circle(head, 22.0, Color(0.96, 0.76, 0.58))
	c.draw_arc(head, 22.0, PI * 0.95, PI * 2.05, 20, accent2(), 17.0, true)
	c.draw_circle(head + Vector2(0, -34).rotated(lean), 8.5, Color.WHITE)
	rrect(c, Rect2(head + Vector2(-19, -8), Vector2(38, 14)), 7,
		Color(0.12, 0.16, 0.28))
	c.draw_line(head + Vector2(-13, -4), head + Vector2(2, -4),
		Color(0.55, 0.85, 1.0), 5.0, true)
	c.draw_arc(head + Vector2(0, 6), 8.0, 0.25 * PI, 0.75 * PI, 12,
		Color(0.55, 0.32, 0.20), 4.0, true)
	if boost_t > 0.0:
		c.draw_arc(p + Vector2(0, 10), 62.0 + sin(t_run * 9.0) * 5.0,
			0, TAU, 40, Color(1.0, 0.80, 0.30, 0.8), 5.0, true)

func wall_y() -> float:
	# gap 78m -> wall just peeking at the bottom; gap 0 -> on the skier
	return skier_y() + gap_m * 5.4

func _draw_avalanche(c: Control) -> void:
	var wy: float = wall_y()
	var h: float = H()
	if wy > h + 60.0:
		return
	# rolling cloud wall: layered billows across the whole width
	var rows: Array = [
		[0.0, 86.0, Color(0.82, 0.90, 1.0)],
		[54.0, 74.0, Color(0.90, 0.95, 1.0)],
		[104.0, 64.0, Color(0.97, 0.99, 1.0)],
	]
	for row_i in rows.size():
		var row: Array = rows[row_i]
		var ry: float = wy + float(row[0])
		var rr: float = float(row[1])
		var col: Color = row[2]
		c.draw_rect(Rect2(0, ry, W(), h - ry + 4.0), col)
		for k in 9:
			var bx: float = float(k) * 92.0 - 30.0 \
				+ sin(t_run * (2.2 + float(row_i) * 0.7) + float(k) * 1.7) * 16.0
			var by: float = ry + sin(t_run * 3.1 + float(k) * 2.3 \
				+ float(row_i)) * 13.0
			c.draw_circle(Vector2(bx, by), rr * (0.72 + 0.28 * hash01(
				float(k * 5 + row_i * 11))), col)
	# debris chunks tumbling in the front
	for k in 10:
		var dx: float = hash01(float(k * 13) + floor(t_run * 1.4)) * W()
		var dy: float = wy + 26.0 + hash01(float(k * 7) + floor(t_run * 1.4)) * 90.0
		if dy < h:
			c.draw_circle(Vector2(dx, dy), 7.0 + hash01(float(k)) * 8.0,
				Color(0.70, 0.82, 0.96))
	# warning pill riding the wall front
	if wy < h - 30.0:
		var label: String = "AVALANCHE %dm" % int(gap_m)
		var pill_y: float = minf(wy + 66.0, h - 52.0)
		var danger: bool = gap_m < 18.0
		# pill widened: "AVALANCHE 100m" at 28pt overflowed the old
		# 256px pill on both sides
		rrect(c, Rect2(W() * 0.5 - 172.0, pill_y - 26.0, 344.0, 52.0), 20,
			Color(0.72, 0.14, 0.14, 0.92) if danger
			else Color(0.12, 0.28, 0.52, 0.88),
			Color(1, 1, 1, 0.7), 3)
		dtext(c, label, Vector2(W() * 0.5, pill_y), 27, Color.WHITE)

func _draw_meters(c: Control) -> void:
	# dark backing behind the white/red core HUD labels so the snow
	# piste cannot swallow the Score/distance text (Patch 5)
	rrect(c, Rect2(14.0, 10.0, W() - 132.0, 64.0), 20,
		Color(0.94, 0.97, 1.0, 0.88), Color(0.10, 0.20, 0.38, 0.55), 2)
	# distance progress bar under the HUD
	var bar := Rect2(96.0, 104.0, W() - 192.0, 22.0)
	rrect(c, bar, 11, Color(0.10, 0.20, 0.38, 0.75), Color(1, 1, 1, 0.55), 2)
	var frac: float = clampf(dist_m / goal_m, 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)),
			11, accent2())
	dtext(c, "GOAL %dm" % int(goal_m), Vector2(W() * 0.5, 115.0), 21,
		Color.WHITE)
	# carve / wall state pill (backing pill over the piste)
	var state_text: String
	var state_col: Color
	if boost_t > 0.0:
		state_text = "BOOST! Wall falling back"
		state_col = Color(0.72, 0.48, 0.05, 0.92)
	elif carve > 0.55:
		state_text = "CARVING — wall slows"
		state_col = Color(0.08, 0.45, 0.28, 0.92)
	elif carve > 0.25:
		state_text = "Turning — wall held"
		state_col = Color(0.12, 0.38, 0.62, 0.92)
	else:
		state_text = "STRAIGHT — wall gains!"
		state_col = Color(0.72, 0.16, 0.16, 0.92)
	rrect(c, Rect2(W() * 0.5 - 196.0, 140.0, 392.0, 50.0), 20, state_col,
		Color(1, 1, 1, 0.65), 3)
	dtext(c, state_text, Vector2(W() * 0.5, 165.0), 26, Color.WHITE)
	# vertical gap gauge on the right bank
	var gx: float = W() - 44.0
	var gtop: float = 230.0
	var gbot: float = 640.0
	rrect(c, Rect2(gx - 17.0, gtop - 44.0, 34.0, gbot - gtop + 88.0), 15,
		Color(0.08, 0.16, 0.30, 0.78), Color(1, 1, 1, 0.5), 2)
	dtext(c, "GAP", Vector2(gx, gtop - 22.0), 19, Color.WHITE)
	var gfrac: float = clampf(gap_m / 78.0, 0.0, 1.0)
	var fill_h: float = (gbot - gtop) * gfrac
	var gcol: Color = Color(0.35, 0.90, 0.50)
	if gap_m < 18.0:
		gcol = Color(0.98, 0.32, 0.28)
	elif gap_m < 34.0:
		gcol = Color(0.98, 0.78, 0.30)
	if fill_h > 4.0:
		rrect(c, Rect2(gx - 10.0, gbot - fill_h, 20.0, fill_h), 9, gcol)
	dtext(c, "%dm" % int(gap_m), Vector2(gx, gbot + 24.0), 21, Color.WHITE)

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	if finished:
		return
	# weave constantly (carving holds the wall off) while picking the
	# candidate line with the most clearance from obstacles ahead;
	# aim for a gate centre when one is coming and the line is safe.
	var sy: float = skier_y()
	var weave: float = sin(float(i) * 0.24) * 120.0
	var gate_cx: float = -1.0
	for g_v in gates:
		var g: Dictionary = g_v
		if not bool(g["done"]) and float(g["y"]) < sy \
				and float(g["y"]) > sy - 620.0:
			gate_cx = float(g["cx"])
	var best_x: float = skier_x
	var best_score: float = -1e18
	var cand: float = slope_left() + 52.0
	while cand <= slope_right() - 52.0:
		var clear: float = 1e9
		for o_v in obstacles:
			var o: Dictionary = o_v
			var p: Vector2 = o["p"]
			if p.y < sy + 10.0 and p.y > sy - 560.0:
				var wgt: float = 1.0 - clampf((sy - p.y) / 560.0, 0.0, 1.0)
				clear = minf(clear,
					(absf(p.x - cand) - float(o["r"])) * (0.45 + wgt))
		var sc: float = clear
		sc -= absf(cand - (W() * 0.5 + weave)) * 0.55
		if gate_cx > 0.0 and clear > 66.0:
			sc -= absf(cand - gate_cx) * 0.8
		if sc > best_score:
			best_score = sc
			best_x = cand
		cand += 44.0
	press(Vector2(best_x, sy + 120.0))

# Menu motif (extracted verbatim from core draw_menu_art, "avalanche" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# peak and piste, snow wall billowing down behind a
	# carving skier whose S-tracks show the weaving line
	c.draw_polygon(PackedVector2Array([center + Vector2(-158, 30),
		center + Vector2(-52, -128), center + Vector2(0, -176),
		center + Vector2(58, -122), center + Vector2(158, 30)]),
		PackedColorArray([Color(0.42, 0.55, 0.74)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(0, -176),
		center + Vector2(58, -122), center + Vector2(158, 30),
		center + Vector2(38, 30)]),
		PackedColorArray([Color(0.34, 0.46, 0.66)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-52, -128),
		center + Vector2(0, -176), center + Vector2(58, -122),
		center + Vector2(30, -96), center + Vector2(6, -116),
		center + Vector2(-18, -94), center + Vector2(-34, -108)]),
		PackedColorArray([Color(0.97, 0.99, 1.0)]))
	var av_piste := PackedVector2Array([center + Vector2(-72, -64),
		center + Vector2(72, -64), center + Vector2(146, 156),
		center + Vector2(-146, 156)])
	c.draw_polygon(av_piste, PackedColorArray([Color(0.95, 0.98, 1.0)]))
	for av_k in 4:
		var av_lx: float = -54.0 + float(av_k) * 36.0
		c.draw_line(center + Vector2(av_lx, -60),
			center + Vector2(av_lx * 1.9, 152),
			Color(0.80, 0.88, 0.97, 0.9), 6.0, true)
	# S-shaped carve tracks from the wall down to the skier
	for av_side in [-13.0, 13.0]:
		var av_track := PackedVector2Array()
		for av_k in 25:
			var av_t: float = float(av_k) / 24.0
			var av_tx: float = sin(av_t * 9.4) * 62.0 * (0.35 + av_t)
			av_track.append(center + Vector2(av_tx + av_side,
				-58.0 + av_t * 148.0))
		c.draw_polyline(av_track, Color(0.66, 0.78, 0.94), 5.0, true)
	# gate flags either side of the line
	for av_side2 in [-1.0, 1.0]:
		var av_flag := center + Vector2(av_side2 * 104.0, 34)
		var av_fcol: Color = accent() if av_side2 < 0.0 else accent2()
		c.draw_line(av_flag, av_flag + Vector2(0, -88),
			Color(0.30, 0.32, 0.40), 7.0, true)
		var av_wave: float = sin(time_alive * 7.0 + av_side2) * 6.0
		c.draw_polygon(PackedVector2Array([av_flag + Vector2(0, -88),
			av_flag + Vector2(-av_side2 * 54.0, -74.0 + av_wave),
			av_flag + Vector2(0, -58)]),
			PackedColorArray([av_fcol]))
		c.draw_circle(av_flag + Vector2(0, -92), 7.0,
			Color(1.0, 0.85, 0.35))
	# pines flanking the lower piste
	for av_pine in [[-138.0, 128.0, 1.0], [140.0, 136.0, 1.05],
			[-122.0, -6.0, 0.62], [124.0, -16.0, 0.66]]:
		var av_base := center + Vector2(float(av_pine[0]),
			float(av_pine[1]))
		var av_sc: float = float(av_pine[2])
		c.draw_rect(Rect2(av_base + Vector2(-7, -4) * av_sc,
			Vector2(14, 34) * av_sc), Color(0.42, 0.28, 0.16))
		var av_greens: Array[Color] = [Color(0.14, 0.42, 0.28),
			Color(0.18, 0.52, 0.33), Color(0.24, 0.62, 0.38)]
		for av_tier in 3:
			var av_tw: float = (54.0 - float(av_tier) * 15.0) * av_sc
			var av_ty: float = av_base.y \
				- (6.0 + float(av_tier) * 42.0) * av_sc
			c.draw_polygon(PackedVector2Array([
				Vector2(av_base.x - av_tw, av_ty),
				Vector2(av_base.x + av_tw, av_ty),
				Vector2(av_base.x, av_ty - 68.0 * av_sc)]),
				PackedColorArray([av_greens[av_tier]]))
			c.draw_polygon(PackedVector2Array([
				Vector2(av_base.x - av_tw * 0.52, av_ty - 27.0 * av_sc),
				Vector2(av_base.x + av_tw * 0.52, av_ty - 27.0 * av_sc),
				Vector2(av_base.x, av_ty - 68.0 * av_sc)]),
				PackedColorArray([Color(0.96, 0.98, 1.0, 0.85)]))
	# the avalanche wall: layered billows across the piste top
	for av_row in 3:
		var av_ry: float = -96.0 + float(av_row) * 34.0
		var av_rr: float = 46.0 - float(av_row) * 7.0
		var av_cols: Array[Color] = [Color(0.78, 0.88, 1.0),
			Color(0.89, 0.94, 1.0), Color(0.98, 0.99, 1.0)]
		for av_k in 7:
			var av_bx: float = -132.0 + float(av_k) * 44.0 \
				+ sin(time_alive * (2.0 + float(av_row) * 0.8)
				+ float(av_k) * 1.7) * 9.0
			var av_by: float = av_ry \
				+ sin(time_alive * 3.0 + float(av_k) * 2.3) * 7.0
			c.draw_circle(center + Vector2(av_bx, av_by),
				av_rr * (0.78 + 0.22 * absf(sin(float(av_k * 3 + av_row)))),
				av_cols[av_row])
	for av_k in 9:
		var av_dx: float = -118.0 + float((av_k * 37) % 236)
		var av_dy: float = -104.0 + float((av_k * 29) % 78)
		c.draw_circle(center + Vector2(av_dx, av_dy),
			5.0 + float(av_k % 3) * 2.5, Color(0.66, 0.80, 0.96))
	# skier carving hard below the wall
	var av_ski := center + Vector2(6, 96)
	var av_lean: float = 0.38
	for av_side3 in [-1.0, 1.0]:
		var av_tip: Vector2 = av_ski \
			+ Vector2(av_side3 * 17.0, -58.0).rotated(av_lean)
		var av_tail: Vector2 = av_ski \
			+ Vector2(av_side3 * 17.0, 54.0).rotated(av_lean)
		c.draw_line(av_tail, av_tip, Color(0.16, 0.30, 0.62), 11.0, true)
		c.draw_line(av_tail, av_tip, accent2(), 6.0, true)
		c.draw_circle(av_tip, 6.0, accent())
		var av_boot: Vector2 = av_ski \
			+ Vector2(av_side3 * 17.0, 4.0).rotated(av_lean)
		c.draw_line(av_ski + Vector2(av_side3 * 13.0, 30.0).rotated(av_lean),
			av_boot, Color(0.18, 0.24, 0.48), 16.0, true)
		c.draw_circle(av_boot, 10.0, Color(0.25, 0.18, 0.14))
		var av_hand: Vector2 = av_ski \
			+ Vector2(av_side3 * 36.0, 6.0).rotated(av_lean)
		c.draw_line(av_ski + Vector2(av_side3 * 20.0, 10.0).rotated(av_lean),
			av_hand, accent().darkened(0.12), 14.0, true)
		c.draw_line(av_hand, av_ski
			+ Vector2(av_side3 * 62.0, 44.0).rotated(av_lean),
			Color(0.35, 0.38, 0.45), 5.0, true)
		c.draw_circle(av_hand, 9.0, Color(0.15, 0.35, 0.75))
	var av_torso := PackedVector2Array()
	for av_k in 20:
		var av_a: float = float(av_k) / 20.0 * TAU
		av_torso.append(av_ski + Vector2(cos(av_a) * 27.0,
			22.0 + sin(av_a) * 31.0).rotated(av_lean))
	c.draw_polygon(av_torso, PackedColorArray([accent()]))
	c.draw_line(av_ski + Vector2(0, -4).rotated(av_lean),
		av_ski + Vector2(0, 48).rotated(av_lean),
		Color(1.0, 0.85, 0.40), 8.0, true)
	var av_flutter: float = sin(time_alive * 11.0) * 9.0
	c.draw_polygon(PackedVector2Array([
		av_ski + Vector2(-8, 0).rotated(av_lean),
		av_ski + Vector2(10, -2).rotated(av_lean),
		av_ski + Vector2(-6.0 + av_flutter, 64.0).rotated(av_lean),
		av_ski + Vector2(-24.0 + av_flutter, 60.0).rotated(av_lean)]),
		PackedColorArray([Color(0.98, 0.75, 0.20)]))
	var av_head: Vector2 = av_ski + Vector2(0, -18).rotated(av_lean)
	c.draw_circle(av_head, 22.0, Color(0.96, 0.76, 0.58))
	c.draw_arc(av_head, 22.0, PI * 0.95, PI * 2.05, 20,
		accent2(), 17.0, true)
	c.draw_circle(av_head + Vector2(0, -34).rotated(av_lean), 8.5,
		Color.WHITE)
	rrect(c, Rect2(av_head + Vector2(-19, -8), Vector2(38, 14)), 7,
		Color(0.12, 0.16, 0.28))
	c.draw_line(av_head + Vector2(-13, -4), av_head + Vector2(2, -4),
		Color(0.55, 0.85, 1.0), 5.0, true)
	c.draw_arc(av_head + Vector2(0, 6), 8.0, 0.25 * PI, 0.75 * PI, 12,
		Color(0.55, 0.32, 0.20), 4.0, true)
	# spray kicked out of the carve
	for av_k in 6:
		var av_sp := av_ski + Vector2(-52.0 - float(av_k) * 14.0,
			40.0 + float((av_k * 23) % 34))
		c.draw_circle(av_sp, 8.0 - float(av_k) * 0.9,
			Color(1, 1, 1, 0.9))
