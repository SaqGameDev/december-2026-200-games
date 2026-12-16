# Sled Slope Racing — sled downhill between the pines. Twist: ice
# patches boost your speed hard but lock the steering while you
# slide across them — you go where the sled was already pointing.
# Thread the flag gates for bonus points, shave past trees and
# snowmen for near-miss bonuses, and reach the finish banner with
# the score target beaten. One crash ends the run.
extends "res://scripts/core.gd"

var obstacles: Array = []  # {d, x, kind, r, passed, seed} kind 0 pine, 1 snowman
var ices: Array = []       # {d, x, w, len, counted}
var gates: Array = []      # {d, cx, half, done}
var dist: float = 0.0
var sled_x: float = 360.0
var sled_vx: float = 0.0
var target_x: float = 360.0
var speed: float = 0.0
var base_speed: float = 540.0
var on_ice: bool = false
var ice_boost: float = 0.0
var steer_touch: bool = false
var dist_target: float = 9200.0
var score_target: int = 430
var finish_d: float = -1.0   # set once both targets are beaten
var gates_hit: int = 0
var near_misses: int = 0
var game_t: float = 0.0
var finished: bool = false
var popup_side: int = 1
var score_mark: float = 0.0
var spray_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Sled Slope Racing", "subtitle": "Fast snow. Locked steering.",
		"howto": "Sled downhill between the pine trees and reach the finish banner with the score target beaten.\n\nDrag anywhere to steer — the sled carries momentum, so start your turns early.\n\nGlossy ice patches are the fast line: crossing one boosts your speed hard, but the steering locks while you slide and the sled holds its line until you are back on snow. Thread the flag gates for bonus points (dead centre pays double), shave past trees and snowmen for near-miss bonuses, and ride ice for extra points. One crash into a tree or snowman ends the run.",
		"hint": "Drag to steer, ice locks steering!", "motif": "sledslope", "has_levels": true,
		"bg_top": Color(0.55, 0.75, 0.95), "bg_bot": Color(0.88, 0.94, 1.0),
		"accent": Color(0.80, 0.16, 0.16), "accent2": Color(0.16, 0.45, 0.85),
		"ink": Color(0.08, 0.16, 0.34),
		"panel": Color(0.10, 0.22, 0.42, 0.94), }

func slope_left() -> float:
	return 78.0

func slope_right() -> float:
	return W() - 78.0

func sled_y() -> float:
	return H() * 0.72

func lane_x(lane: int) -> float:
	return 140.0 + float(lane) * 110.0

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	obstacles.clear()
	ices.clear()
	gates.clear()
	dist = 0.0
	sled_x = 360.0
	target_x = 360.0
	sled_vx = 0.0
	base_speed = 520.0 + float(mini(level, 10)) * 11.0
	speed = base_speed * 0.55
	on_ice = false
	ice_boost = 0.0
	steer_touch = false
	dist_target = 8600.0 + float(mini(level, 12)) * 700.0
	score_target = 380 + mini(level, 12) * 70
	finish_d = -1.0
	gates_hit = 0
	near_misses = 0
	game_t = 0.0
	finished = false
	popup_side = 1
	score_mark = 0.0
	spray_t = 0.0
	gen_course()

func gen_course() -> void:
	# Pre-build the whole slope so every row leaves a survivable
	# line, gates sit on reachable snow, and the stretch after an
	# ice patch (where steering is locked) stays clear in the
	# ice lane. Course runs past the distance target so an
	# under-score run can keep sledding for points.
	var course_end: float = dist_target + 9000.0
	# ice patches first: obstacle placement must respect them
	var ice_d: float = 2100.0
	while ice_d < course_end:
		var ice_lane: int = rng.randi() % 5
		ices.append({"d": ice_d, "x": lane_x(ice_lane),
			"w": 168.0, "len": rng.randf_range(620.0, 820.0),
			"counted": false})
		ice_d += rng.randf_range(2300.0, 3100.0) \
			- float(mini(level, 10)) * 60.0
	# gates between ice patches
	var gate_d: float = 1450.0
	while gate_d < course_end:
		gates.append({"d": gate_d, "cx": lane_x(rng.randi() % 5),
			"half": 96.0, "done": false})
		gate_d += rng.randf_range(1350.0, 1750.0)
	# obstacle rows: 1-3 blocked lanes, always >=2 adjacent free
	var row_d: float = 1150.0
	var density: float = clampf(0.28 + float(level) * 0.026, 0.28, 0.52)
	while row_d < course_end:
		var free_lane: int = rng.randi() % 4
		for lane in 5:
			if lane == free_lane or lane == free_lane + 1:
				continue
			if rng.randf() > density:
				continue
			var ox: float = lane_x(lane) + rng.randf_range(-22.0, 22.0)
			if ice_blocks(row_d, ox):
				continue
			var kind: int = 1 if rng.randf() < 0.34 else 0
			obstacles.append({"d": row_d + rng.randf_range(-30.0, 30.0),
				"x": ox, "kind": kind,
				"r": 34.0 if kind == 1 else 30.0,
				"passed": false, "seed": rng.randf() * 100.0})
		row_d += rng.randf_range(560.0, 700.0) \
			- float(mini(level, 10)) * 10.0

func ice_blocks(d: float, x: float) -> bool:
	# no obstacle in the ice lane from just before the patch until
	# well after it — steering is locked there, so it must be safe
	for ic in ices:
		var ice: Dictionary = ic
		if d > float(ice["d"]) - 260.0 \
				and d < float(ice["d"]) + float(ice["len"]) + 760.0 \
				and absf(x - float(ice["x"])) < 138.0:
			return true
	return false

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if finished:
		return
	steer_touch = true
	target_x = pos.x

func drag(pos: Vector2, _rel: Vector2) -> void:
	if steer_touch and not finished:
		target_x = pos.x

func release(_pos: Vector2) -> void:
	steer_touch = false

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	# ice check first: it decides both speed and steering
	var was_ice: bool = on_ice
	on_ice = false
	for ic in ices:
		var ice: Dictionary = ic
		if dist >= float(ice["d"]) \
				and dist <= float(ice["d"]) + float(ice["len"]) \
				and absf(sled_x - float(ice["x"])) < float(ice["w"]) * 0.5:
			on_ice = true
			if not bool(ice["counted"]):
				ice["counted"] = true
				popup_side = -popup_side
				add_score(40, Vector2(sled_x + float(popup_side) * 96.0,
					sled_y() - 120.0), accent2())
				popup(Vector2(W() * 0.5, 210.0), "ICE! Steering locked!",
					accent2())
				sfx("pop", 1.45)
				buzz(20)
			break
	if on_ice and not was_ice:
		ice_boost = 400.0
	if on_ice:
		ice_boost = move_toward(ice_boost, 400.0, 500.0 * delta)
	else:
		ice_boost = move_toward(ice_boost, 0.0, 260.0 * delta)
	# downhill speed: base grows a little with distance and level
	var cruise: float = base_speed + minf(110.0, dist * 0.006)
	speed = move_toward(speed, cruise + ice_boost,
		(620.0 if on_ice else 300.0) * delta)
	dist += speed * delta
	if dist - score_mark >= 400.0:
		score_mark = dist
		add_score(5)
	# steering with momentum — on ice the runners cannot bite, so
	# the sled simply holds its line (the twist)
	target_x = clampf(target_x, slope_left() + 36.0, slope_right() - 36.0)
	if on_ice:
		sled_vx = move_toward(sled_vx, 0.0, 130.0 * delta)
	else:
		var desired_vx: float = clampf((target_x - sled_x) * 4.6, -560.0, 560.0)
		sled_vx = move_toward(sled_vx, desired_vx, 1900.0 * delta)
	sled_x += sled_vx * delta
	if sled_x < slope_left() + 34.0:
		sled_x = slope_left() + 34.0
		sled_vx = maxf(sled_vx, 0.0)
		spray(10)
	elif sled_x > slope_right() - 34.0:
		sled_x = slope_right() - 34.0
		sled_vx = minf(sled_vx, 0.0)
		spray(10)
	# snow spray while carving
	spray_t -= delta
	if spray_t <= 0.0 and absf(sled_vx) > 190.0 and not on_ice:
		spray_t = 0.07
		spray(3)
	step_obstacles()
	if finished:
		return
	step_gates()
	step_finish()

func spray(n: int) -> void:
	var side: float = -1.0 if sled_vx > 0.0 else 1.0
	burst(Vector2(sled_x + side * 30.0, sled_y() + 44.0),
		Color(1, 1, 1, 0.85), n, 190.0)

func step_obstacles() -> void:
	for ob in obstacles:
		var o: Dictionary = ob
		var rel: float = float(o["d"]) - dist
		if rel < -700.0 or rel > 700.0:
			continue
		var dx: float = absf(sled_x - float(o["x"]))
		var r: float = float(o["r"])
		if not bool(o["passed"]) and rel < -70.0:
			o["passed"] = true
			if dx > r + 30.0 and dx < r + 78.0 and speed > 480.0:
				near_misses += 1
				popup_side = -popup_side
				add_score(25, Vector2(sled_x + float(popup_side) * 98.0,
					sled_y() - 116.0), accent())
				popup(Vector2(sled_x + float(popup_side) * 98.0,
					sled_y() - 160.0), "NEAR MISS!", accent())
				sfx("pop", 1.3)
				buzz(14)
		# one crash ends the run (hitbox smaller than the art)
		if absf(rel) < 52.0 and dx < r + 24.0:
			crash(o)
			return

func crash(o: Dictionary) -> void:
	finished = true
	burst(Vector2(sled_x, sled_y() - 20.0), Color(1, 1, 1), 34, 360.0)
	burst(Vector2(sled_x, sled_y() - 20.0),
		Color(0.25, 0.55, 0.35) if int(o["kind"]) == 0 \
		else Color(0.92, 0.36, 0.32), 20, 280.0)
	do_shake(14.0)
	buzz(90)
	sfx("hit", 0.8)
	sfx("gameover", 0.95)
	var what: String = "a pine tree" if int(o["kind"]) == 0 else "a snowman"
	game_over(false, "You crashed into %s at %dm. Gates %d, near misses %d." \
		% [what, int(dist / 10.0), gates_hit, near_misses])

func step_gates() -> void:
	for gt in gates:
		var gate: Dictionary = gt
		if bool(gate["done"]):
			continue
		var rel: float = float(gate["d"]) - dist
		if rel > 0.0:
			continue
		gate["done"] = true
		var off: float = absf(sled_x - float(gate["cx"]))
		if off < float(gate["half"]):
			gates_hit += 1
			var centre: bool = off < 34.0
			var pts: int = 100 if centre else 60
			add_score(pts, Vector2(sled_x, sled_y() - 150.0), accent())
			popup(Vector2(sled_x, sled_y() - 196.0),
				"DEAD CENTRE!" if centre else "GATE!", accent())
			burst(Vector2(float(gate["cx"]) - float(gate["half"]),
				sled_y() - 30.0), accent(), 12, 220.0)
			burst(Vector2(float(gate["cx"]) + float(gate["half"]),
				sled_y() - 30.0), accent2(), 12, 220.0)
			sfx("success", 1.0 + float(gates_hit % 6) * 0.06)
			buzz(22)
		elif off < float(gate["half"]) + 70.0:
			popup(Vector2(W() * 0.5, 210.0), "Missed the gate!",
				Color(1.0, 0.66, 0.5))
			sfx("fail", 1.1)

func step_finish() -> void:
	if finish_d < 0.0:
		if dist >= dist_target and score >= score_target:
			finish_d = dist + 650.0
			popup(Vector2(W() * 0.5, 210.0), "FINISH AHEAD!", accent())
			sfx("select", 1.2)
		elif dist >= dist_target and int(dist) % 2000 < 20:
			popup(Vector2(W() * 0.5, 210.0),
				"Need %d more points!" % (score_target - score),
				Color(1.0, 0.80, 0.45))
		return
	if dist >= finish_d:
		finished = true
		var bonus: int = 250 + gates_hit * 20 + near_misses * 10
		add_score(bonus, Vector2(sled_x, sled_y() - 210.0),
			Color(1.0, 0.86, 0.35))
		burst(Vector2(W() * 0.5, sled_y() - 260.0),
			Color(1.0, 0.86, 0.35), 38, 380.0)
		burst(Vector2(sled_x, sled_y() - 90.0), accent2(), 26, 300.0)
		sfx("levelup", 1.0)
		game_over(true, "Finish! %dm, gates %d, near misses %d." \
			% [int(dist / 10.0), gates_hit, near_misses])

func hud_text() -> String:
	return "%dm  Gates %d" % [int(dist / 10.0), gates_hit]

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
	# distant peaks at the top of the slope
	for i in 4:
		var px2: float = float(i) * 230.0 - 60.0 \
			+ hash01(float(i) * 7.0) * 60.0
		var ph: float = 150.0 + hash01(float(i) * 13.0) * 90.0
		c.draw_polygon(PackedVector2Array([Vector2(px2 - 170, 210),
			Vector2(px2 + 170, 210), Vector2(px2, 210.0 - ph)]),
			PackedColorArray([Color(0.62, 0.76, 0.92)]))
		c.draw_polygon(PackedVector2Array([Vector2(px2 - 52, 210.0 - ph * 0.62),
			Vector2(px2 + 52, 210.0 - ph * 0.62), Vector2(px2, 210.0 - ph)]),
			PackedColorArray([Color(0.97, 0.99, 1.0)]))
	# snow slope with carved tracks
	var sl: float = slope_left()
	var sr: float = slope_right()
	c.draw_rect(Rect2(sl, 0, sr - sl, h), Color(0.96, 0.98, 1.0))
	c.draw_rect(Rect2(sl, 0, 16.0, h), Color(0.86, 0.91, 0.98))
	c.draw_rect(Rect2(sr - 16.0, 0, 16.0, h), Color(0.86, 0.91, 0.98))
	for lane in range(1, 5):
		var lx: float = sl + (sr - sl) * float(lane) / 5.0
		for i in 12:
			var dy: float = fmod(float(i) * 132.0 + dist, h + 132.0) - 66.0
			rrect(c, Rect2(lx - 4.0, dy, 8.0, 62.0), 4,
				Color(0.78, 0.86, 0.96, 0.8))
	# sparkle drifts on the snow
	for i in 30:
		var sx: float = sl + 24.0 + hash01(float(i) * 17.0) * (sr - sl - 48.0)
		var sy: float = fmod(float(i) * 211.0 + dist, h + 60.0) - 30.0
		c.draw_circle(Vector2(sx, sy), 3.0, Color(1, 1, 1, 0.9))
		c.draw_circle(Vector2(sx + 14.0, sy + 8.0), 2.0,
			Color(0.80, 0.88, 0.98, 0.8))
	draw_forest_sides(c)
	for ic in ices:
		draw_ice(c, ic)
	for gt in gates:
		draw_gate(c, gt)
	if finish_d > 0.0:
		draw_finish(c)
	# obstacles far to near so nearer trees overlap correctly
	var sorted: Array = obstacles.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) > float(b["d"]))
	for ob in sorted:
		var rel: float = float(ob["d"]) - dist
		var oy: float = sled_y() - rel
		if oy < -190.0 or oy > h + 190.0:
			continue
		if int(ob["kind"]) == 0:
			draw_pine(c, Vector2(float(ob["x"]), oy), 1.0,
				float(ob["seed"]))
		else:
			draw_snowman(c, Vector2(float(ob["x"]), oy), 1.0)
	draw_sled(c)
	draw_progress(c)
	if on_ice:
		# locked-steering banner, stacked above the speed pill
		rrect(c, Rect2(w * 0.5 - 196.0, h - 276.0, 392.0, 56.0), 28,
			Color(0.08, 0.30, 0.55, 0.88), Color(1, 1, 1, 0.8), 3)
		dtext(c, "ICE — NO STEERING!", Vector2(w * 0.5, h - 248.0), 32,
			Color.WHITE)

func draw_forest_sides(c: Control) -> void:
	var h: float = H()
	# deep-snow banks + pine forest scrolling past both edges
	c.draw_rect(Rect2(0, 0, slope_left(), h), Color(0.88, 0.93, 0.99))
	c.draw_rect(Rect2(slope_right(), 0, W() - slope_right(), h),
		Color(0.88, 0.93, 0.99))
	for side in [-1.0, 1.0]:
		var edge: float = slope_left() if side < 0.0 else slope_right()
		for i in 7:
			var ty: float = fmod(float(i) * 235.0 + dist \
				+ (118.0 if side > 0.0 else 0.0), h + 470.0) - 235.0
			var tx: float = edge + side * (34.0 \
				+ hash01(float(i) * 19.0 + side) * 20.0)
			draw_pine(c, Vector2(tx, ty), 1.02, float(i) * 31.0 + side)
		# red safety netting posts along the slope edge
		for i in 10:
			var ny: float = fmod(float(i) * 150.0 + dist, h + 150.0) - 75.0
			c.draw_line(Vector2(edge, ny - 34.0), Vector2(edge, ny + 34.0),
				Color(0.92, 0.36, 0.34, 0.75), 6.0, true)

func draw_ice(c: Control, ic: Dictionary) -> void:
	var ice: Dictionary = ic
	var top_y: float = sled_y() - (float(ice["d"]) + float(ice["len"]) - dist)
	var bot_y: float = sled_y() - (float(ice["d"]) - dist)
	if bot_y < -60.0 or top_y > H() + 60.0:
		return
	var ix: float = float(ice["x"])
	var iw: float = float(ice["w"])
	var rect := Rect2(ix - iw * 0.5, top_y, iw, float(ice["len"]))
	# glossy sheet with a bright rim so it reads as a hazard early
	rrect(c, rect, 42, Color(0.62, 0.85, 0.98), Color(0.95, 0.99, 1.0), 5)
	rrect(c, Rect2(rect.position + Vector2(14, 14),
		rect.size - Vector2(28, 28)), 34, Color(0.74, 0.91, 1.0))
	# cracks + shine streaks (seeded by position so they scroll)
	var seed_v: float = float(ice["d"]) * 0.01
	for k in 6:
		var cx2: float = ix - iw * 0.36 + hash01(seed_v + float(k) * 7.0) * iw * 0.72
		var cy2: float = top_y + 60.0 \
			+ hash01(seed_v + float(k) * 13.0) * (float(ice["len"]) - 120.0)
		for b in 3:
			var ang: float = hash01(seed_v + float(k * 3 + b)) * TAU
			c.draw_line(Vector2(cx2, cy2),
				Vector2(cx2, cy2) + Vector2(cos(ang), sin(ang)) * 34.0,
				Color(1, 1, 1, 0.75), 3.5, true)
	for k in 3:
		var sy: float = top_y + float(ice["len"]) * (0.22 + float(k) * 0.28)
		c.draw_line(Vector2(ix - iw * 0.34, sy + 40.0),
			Vector2(ix + iw * 0.10, sy - 40.0), Color(1, 1, 1, 0.55), 9.0, true)
	# warning chevrons + sign at the near edge (telegraph)
	for k in 3:
		var gy: float = bot_y + 34.0 + float(k) * 40.0
		if gy < H() + 30.0:
			c.draw_polyline(PackedVector2Array([
				Vector2(ix - 44.0, gy + 18.0), Vector2(ix, gy - 14.0),
				Vector2(ix + 44.0, gy + 18.0)]),
				Color(accent2(), 0.85 - float(k) * 0.22), 10.0, true)
	if bot_y > 130.0 and bot_y < H() + 120.0:
		var sign_p := Vector2(ix + iw * 0.5 + 44.0, bot_y + 10.0)
		if sign_p.x > W() - 56.0:
			sign_p.x = ix - iw * 0.5 - 44.0
		c.draw_line(sign_p + Vector2(0, 26), sign_p + Vector2(0, 62),
			Color(0.45, 0.32, 0.20), 7.0, true)
		rrect(c, Rect2(sign_p - Vector2(42, 30), Vector2(84, 58)), 12,
			Color(0.10, 0.38, 0.66), Color(1, 1, 1), 3)
		dtext(c, "ICE!", sign_p, 30, Color.WHITE)

func draw_gate(c: Control, gt: Dictionary) -> void:
	var gate: Dictionary = gt
	var gy: float = sled_y() - (float(gate["d"]) - dist)
	if gy < -120.0 or gy > H() + 120.0:
		return
	var cx2: float = float(gate["cx"])
	var half: float = float(gate["half"])
	var done: bool = bool(gate["done"])
	# painted line between the flags
	for i in 8:
		var lx: float = cx2 - half + float(i) * half * 2.0 / 8.0
		c.draw_rect(Rect2(lx, gy - 5.0, half * 2.0 / 8.0 - 4.0, 10.0),
			Color(accent(), 0.35 if done else 0.75))
	draw_flag(c, Vector2(cx2 - half, gy), accent(), done)
	draw_flag(c, Vector2(cx2 + half, gy), accent2(), done)

func draw_flag(c: Control, base: Vector2, col: Color, done: bool) -> void:
	var a: float = 0.45 if done else 1.0
	c.draw_polygon(ellipse_pts(base + Vector2(3, 6), 26.0, 8.0),
		PackedColorArray([Color(0.55, 0.65, 0.82, 0.45 * a)]))
	c.draw_line(base, base + Vector2(0, -104), Color(0.30, 0.32, 0.40, a), 7.0, true)
	var wave: float = sin(game_t * 7.0 + base.x * 0.05) * 6.0
	var dir: float = 1.0 if base.x < W() * 0.5 else -1.0
	c.draw_polygon(PackedVector2Array([base + Vector2(0, -104),
		base + Vector2(dir * 56.0, -90.0 + wave),
		base + Vector2(0, -72)]), PackedColorArray([Color(col, a)]))
	c.draw_circle(base + Vector2(0, -108), 7.0, Color(1.0, 0.85, 0.35, a))

func draw_finish(c: Control) -> void:
	var fy: float = sled_y() - (finish_d - dist)
	if fy < -220.0 or fy > H() + 220.0:
		return
	var sl: float = slope_left()
	var sr: float = slope_right()
	# chequered line across the slope
	var cells: int = 10
	for i in cells:
		for r in 2:
			var col: Color = Color(0.12, 0.12, 0.18) if (i + r) % 2 == 0 \
				else Color(0.98, 0.98, 0.98)
			c.draw_rect(Rect2(sl + float(i) * (sr - sl) / float(cells),
				fy - 18.0 + float(r) * 18.0, (sr - sl) / float(cells), 18.0), col)
	# banner posts + FINISH banner with backing
	for sx in [sl + 8.0, sr - 8.0]:
		c.draw_line(Vector2(sx, fy + 10.0), Vector2(sx, fy - 168.0),
			Color(0.45, 0.32, 0.20), 11.0, true)
		c.draw_circle(Vector2(sx, fy - 176.0), 11.0, accent())
	rrect(c, Rect2(W() * 0.5 - 190.0, fy - 196.0, 380.0, 72.0), 18,
		Color(0.92, 0.30, 0.30), Color(1, 1, 1), 4)
	dtext(c, "FINISH", Vector2(W() * 0.5, fy - 160.0), 52, Color.WHITE)
	for i in 7:
		var bx: float = W() * 0.5 - 162.0 + float(i) * 54.0
		var bcol: Color = accent2() if i % 2 == 0 else Color(1.0, 0.85, 0.35)
		c.draw_polygon(PackedVector2Array([Vector2(bx - 16, fy - 124),
			Vector2(bx + 16, fy - 124), Vector2(bx, fy - 92)]),
			PackedColorArray([bcol]))

func draw_pine(c: Control, base: Vector2, sc: float, seed_v: float) -> void:
	c.draw_polygon(ellipse_pts(base + Vector2(6, 10) * sc, 52.0 * sc, 15.0 * sc),
		PackedColorArray([Color(0.55, 0.65, 0.82, 0.50)]))
	c.draw_rect(Rect2(base + Vector2(-9, -34) * sc, Vector2(18, 40) * sc),
		Color(0.42, 0.28, 0.16))
	var greens: Array[Color] = [Color(0.14, 0.42, 0.28),
		Color(0.18, 0.52, 0.33), Color(0.24, 0.62, 0.38)]
	for tier in 3:
		var tw: float = (86.0 - float(tier) * 22.0) * sc
		var ty: float = base.y - (26.0 + float(tier) * 52.0) * sc
		var th: float = 86.0 * sc
		c.draw_polygon(PackedVector2Array([Vector2(base.x - tw, ty),
			Vector2(base.x + tw, ty), Vector2(base.x, ty - th)]),
			PackedColorArray([greens[tier]]))
		# snow dusting on each tier
		c.draw_polygon(PackedVector2Array([Vector2(base.x - tw * 0.55, ty - th * 0.38),
			Vector2(base.x + tw * 0.55, ty - th * 0.38),
			Vector2(base.x, ty - th)]), PackedColorArray([Color(0.96, 0.98, 1.0, 0.85)]))
	c.draw_polygon(star_points(base + Vector2(0, -196) * sc, 13.0 * sc, 6.0 * sc),
		PackedColorArray([Color(1.0, 0.85, 0.35)]))
	if hash01(seed_v) > 0.6:
		for k in 4:
			var ox: float = (hash01(seed_v + float(k) * 3.0) - 0.5) * 90.0 * sc
			var oy: float = -(60.0 + hash01(seed_v + float(k) * 7.0) * 90.0) * sc
			c.draw_circle(base + Vector2(ox, oy), 6.0 * sc,
				Color(0.92, 0.32, 0.34) if k % 2 == 0 else Color(1.0, 0.85, 0.35))

func draw_snowman(c: Control, base: Vector2, sc: float) -> void:
	c.draw_polygon(ellipse_pts(base + Vector2(5, 10) * sc, 48.0 * sc, 14.0 * sc),
		PackedColorArray([Color(0.55, 0.65, 0.82, 0.50)]))
	# stick arms
	c.draw_line(base + Vector2(-30, -78) * sc, base + Vector2(-78, -112) * sc,
		Color(0.42, 0.28, 0.16), 8.0 * sc, true)
	c.draw_line(base + Vector2(30, -78) * sc, base + Vector2(78, -104) * sc,
		Color(0.42, 0.28, 0.16), 8.0 * sc, true)
	c.draw_line(base + Vector2(-78, -112) * sc, base + Vector2(-92, -130) * sc,
		Color(0.42, 0.28, 0.16), 6.0 * sc, true)
	c.draw_line(base + Vector2(78, -104) * sc, base + Vector2(94, -118) * sc,
		Color(0.42, 0.28, 0.16), 6.0 * sc, true)
	# body + head with soft shading
	c.draw_circle(base + Vector2(0, -40) * sc, 44.0 * sc, Color(0.98, 0.99, 1.0))
	c.draw_arc(base + Vector2(0, -40) * sc, 44.0 * sc, 0, TAU, 32,
		Color(0.72, 0.80, 0.92), 4.0 * sc, true)
	c.draw_circle(base + Vector2(0, -102) * sc, 30.0 * sc, Color(0.98, 0.99, 1.0))
	c.draw_arc(base + Vector2(0, -102) * sc, 30.0 * sc, 0, TAU, 28,
		Color(0.72, 0.80, 0.92), 4.0 * sc, true)
	# scarf + buttons
	c.draw_arc(base + Vector2(0, -82) * sc, 27.0 * sc, 0.15 * PI, 0.85 * PI,
		20, accent(), 15.0 * sc, true)
	c.draw_polygon(PackedVector2Array([base + Vector2(16, -74) * sc,
		base + Vector2(34, -70) * sc, base + Vector2(30, -34) * sc,
		base + Vector2(14, -40) * sc]), PackedColorArray([accent()]))
	for k in 3:
		c.draw_circle(base + Vector2(0, -58 + float(k) * 20.0) * sc,
			5.5 * sc, Color(0.16, 0.16, 0.24))
	# face: coal eyes, carrot nose, smile
	c.draw_circle(base + Vector2(-11, -110) * sc, 4.5 * sc, Color(0.12, 0.12, 0.18))
	c.draw_circle(base + Vector2(11, -110) * sc, 4.5 * sc, Color(0.12, 0.12, 0.18))
	c.draw_polygon(PackedVector2Array([base + Vector2(0, -104) * sc,
		base + Vector2(34, -98) * sc, base + Vector2(0, -94) * sc]),
		PackedColorArray([Color(0.96, 0.52, 0.18)]))
	c.draw_arc(base + Vector2(0, -96) * sc, 13.0 * sc, 0.25 * PI, 0.75 * PI,
		14, Color(0.30, 0.30, 0.40), 4.0 * sc, true)
	c.draw_circle(base + Vector2(-19, -98) * sc, 6.0 * sc,
		Color(0.96, 0.62, 0.58, 0.7))
	# bobble hat
	c.draw_arc(base + Vector2(0, -122) * sc, 27.0 * sc, PI, TAU, 20,
		accent2(), 20.0 * sc, true)
	rrect(c, Rect2(base + Vector2(-30, -130) * sc, Vector2(60, 13) * sc),
		int(6.0 * sc), accent2().darkened(0.18))
	c.draw_circle(base + Vector2(0, -150) * sc, 10.0 * sc, Color.WHITE)

func draw_sled(c: Control) -> void:
	var centre := Vector2(sled_x, sled_y())
	var lean: float = clampf(sled_vx * 0.00042, -0.32, 0.32)
	# speed streaks on ice / at full boost
	if speed > 820.0:
		for k in 6:
			var sx: float = sled_x - 78.0 + float(k) * 31.0
			var sy: float = sled_y() + fmod(float(k) * 57.0 + dist * 1.7, 210.0) - 50.0
			c.draw_line(Vector2(sx, sy), Vector2(sx, sy + 58.0),
				Color(0.55, 0.78, 0.98, 0.55), 5.0, true)
	c.draw_polygon(ellipse_pts(centre + Vector2(5, 16), 48.0, 74.0),
		PackedColorArray([Color(0.55, 0.65, 0.82, 0.45)]))
	# runners curling up at the front
	for side in [-1.0, 1.0]:
		var pts := PackedVector2Array()
		for i in 9:
			var t: float = float(i) / 8.0
			var ly: float = lerpf(62.0, -66.0, t)
			var curl: float = -26.0 * pow(maxf(0.0, t - 0.78) / 0.22, 2.0)
			pts.append(centre + Vector2(side * 34.0, ly + curl).rotated(lean))
		c.draw_polyline(pts, Color(0.45, 0.30, 0.16), 9.0, true)
		c.draw_polyline(pts, Color(0.72, 0.74, 0.80), 4.0, true)
	# wooden slats
	for i in 4:
		var lx: float = -30.0 + float(i) * 20.0
		var slat := PackedVector2Array()
		for p in [Vector2(lx - 8, -52), Vector2(lx + 8, -52),
				Vector2(lx + 8, 58), Vector2(lx - 8, 58)]:
			var v: Vector2 = p
			slat.append(centre + v.rotated(lean))
		c.draw_polygon(slat, PackedColorArray([
			Color(0.78, 0.54, 0.30) if i % 2 == 0 else Color(0.70, 0.46, 0.25)]))
	var front_bar := PackedVector2Array()
	for p in [Vector2(-40, -58), Vector2(40, -58), Vector2(40, -42),
			Vector2(-40, -42)]:
		var v2: Vector2 = p
		front_bar.append(centre + v2.rotated(lean))
	c.draw_polygon(front_bar, PackedColorArray([accent()]))
	# rider: boots forward, coat, arms to the rope, bobble hat, scarf
	for side in [-1.0, 1.0]:
		var boot: Vector2 = centre + Vector2(side * 24.0, -44.0).rotated(lean)
		c.draw_line(centre + Vector2(side * 18.0, 6.0).rotated(lean), boot,
			Color(0.22, 0.30, 0.55), 17.0, true)
		c.draw_circle(boot, 12.0, Color(0.30, 0.20, 0.14))
		var hand: Vector2 = centre + Vector2(side * 38.0, -34.0).rotated(lean)
		c.draw_line(centre + Vector2(side * 24.0, 2.0).rotated(lean), hand,
			Color(0.92, 0.36, 0.30), 15.0, true)
		c.draw_circle(hand, 9.5, Color(0.20, 0.45, 0.85))
		c.draw_line(hand, centre + Vector2(side * 16.0, -52.0).rotated(lean),
			Color(0.55, 0.42, 0.26), 4.5, true)
	var torso := PackedVector2Array()
	for i in 20:
		var a: float = float(i) / 20.0 * TAU
		torso.append(centre + Vector2(cos(a) * 30.0, 12.0 + sin(a) * 34.0).rotated(lean))
	c.draw_polygon(torso, PackedColorArray([Color(0.92, 0.36, 0.30)]))
	c.draw_line(centre + Vector2(0, -16).rotated(lean),
		centre + Vector2(0, 42).rotated(lean), Color(1.0, 0.85, 0.40), 8.0, true)
	# scarf streaming behind (faster on ice)
	var stream: float = 34.0 + speed * 0.045
	var wave: float = sin(game_t * 9.0) * 8.0
	c.draw_polygon(PackedVector2Array([
		centre + Vector2(-8, -18).rotated(lean),
		centre + Vector2(10, -14).rotated(lean),
		centre + Vector2(16.0 + wave, -14.0 + stream).rotated(lean),
		centre + Vector2(-2.0 + wave, -10.0 + stream).rotated(lean)]),
		PackedColorArray([Color(0.20, 0.55, 0.95)]))
	var head: Vector2 = centre + Vector2(0, -26).rotated(lean)
	c.draw_circle(head, 24.0, Color(0.96, 0.76, 0.58))
	c.draw_arc(head, 24.0, PI * 0.92, PI * 2.08, 20, Color(0.20, 0.55, 0.95), 17.0, true)
	rrect(c, Rect2(head + Vector2(-25, -24).rotated(lean), Vector2(50, 13)),
		6, Color(0.14, 0.40, 0.78))
	c.draw_circle(head + Vector2(0, -42).rotated(lean), 10.0, Color.WHITE)
	c.draw_circle(head + Vector2(-9, -2), 4.0, Color(0.12, 0.10, 0.14))
	c.draw_circle(head + Vector2(9, -2), 4.0, Color(0.12, 0.10, 0.14))
	c.draw_arc(head + Vector2(0, 4), 9.0, 0.25 * PI, 0.75 * PI, 12,
		Color(0.55, 0.32, 0.20), 4.0, true)
	c.draw_circle(head + Vector2(-16, 5), 6.5, Color(0.96, 0.62, 0.58, 0.75))
	c.draw_circle(head + Vector2(16, 5), 6.5, Color(0.96, 0.62, 0.58, 0.75))

func draw_progress(c: Control) -> void:
	# cream backing behind the dark-ink/red core HUD labels so snow
	# and pines cannot swallow the Score/distance text (Patch 5)
	rrect(c, Rect2(14.0, 10.0, W() - 132.0, 64.0), 20,
		Color(0.96, 0.97, 1.0, 0.88), Color(0.10, 0.22, 0.42, 0.45), 2)
	# distance + score targets with backing pill under the HUD;
	# pill widened and bars shifted left so the value text
	# ("318/930m", longer at high levels) fits inside the pill
	var w: float = W()
	rrect(c, Rect2(w * 0.5 - 300.0, 112.0, 600.0, 84.0), 24,
		Color(0.06, 0.16, 0.34, 0.82), Color(1, 1, 1, 0.55), 2)
	var dfrac: float = clampf(dist / dist_target, 0.0, 1.0)
	dtext(c, "DIST", Vector2(w * 0.5 - 228.0, 136.0), 26, Color.WHITE)
	var bar := Rect2(w * 0.5 - 170.0, 126.0, 280.0, 18.0)
	rrect(c, bar, 9, Color(0, 0, 0, 0.55))
	if dfrac > 0.015:
		rrect(c, Rect2(bar.position + Vector2(2, 2),
			Vector2((bar.size.x - 4.0) * dfrac, 14.0)), 7, accent2())
	dtext(c, "%d/%dm" % [int(dist / 10.0), int(dist_target / 10.0)],
		Vector2(w * 0.5 + 205.0, 136.0), 26, Color.WHITE)
	var sfrac: float = clampf(float(score) / float(maxi(score_target, 1)), 0.0, 1.0)
	dtext(c, "SCORE", Vector2(w * 0.5 - 228.0, 172.0), 26, Color.WHITE)
	var bar2 := Rect2(w * 0.5 - 170.0, 162.0, 280.0, 18.0)
	rrect(c, bar2, 9, Color(0, 0, 0, 0.55))
	if sfrac > 0.015:
		rrect(c, Rect2(bar2.position + Vector2(2, 2),
			Vector2((bar2.size.x - 4.0) * sfrac, 14.0)), 7,
			Color(0.40, 0.92, 0.50) if score >= score_target else accent())
	dtext(c, "%d/%d" % [score, score_target],
		Vector2(w * 0.5 + 205.0, 172.0), 26, Color.WHITE)
	# speed readout bottom centre, raised clear of the core
	# first-play hint pill (bottom 118px) that used to cover it
	var gy: float = H() - 168.0
	rrect(c, Rect2(w * 0.5 - 120.0, gy - 30.0, 240.0, 60.0), 24,
		panel_col(), Color(1, 1, 1, 0.55), 2)
	dtext(c, "%d km/h" % int(speed / 11.0), Vector2(w * 0.5, gy), 34,
		Color(0.65, 0.88, 1.0) if on_ice else Color.WHITE)

# ---------------------------------------------------------------- bot
# Picks the safest lane by predicted danger, threads gates when
# the line is clear, and takes ice only when the locked-steering
# stretch beyond it is obstacle-free in that lane (which the
# course generator guarantees for the ice lane itself).
func selftest_step(_i: int) -> void:
	if finished:
		return
	if on_ice:
		# steering is locked; hold the target on the sled so the
		# moment snow returns there is no snap sideways
		target_x = sled_x
		return
	# candidate x positions: five lanes
	var best_x: float = sled_x
	var best_cost: float = 1e18
	for lane in 9:
		var cand: float = 140.0 + float(lane) * 55.0
		var cost: float = absf(cand - sled_x) * 0.55
		for ob in obstacles:
			var rel: float = float(ob["d"]) - dist
			if rel < -80.0 or rel > 1150.0:
				continue
			var overlap: float = clampf(
				1.0 - absf(cand - float(ob["x"])) / 150.0, 0.0, 1.0)
			if overlap <= 0.0:
				continue
			var urgency: float = clampf(1.0 - maxf(rel, 0.0) / 1150.0, 0.0, 1.0)
			cost += overlap * overlap * (260.0 + 1700.0 * urgency * urgency)
			if rel < 520.0 and overlap > 0.35:
				cost += 2600.0
			# crossing through an obstacle alongside is the killer
			var ox: float = float(ob["x"])
			if rel > -120.0 and rel < 380.0 \
					and ((ox > sled_x + 34.0 and ox < cand - 34.0) \
					or (ox < sled_x - 34.0 and ox > cand + 34.0)):
				cost += 2200.0 * (1.0 - absf(rel) / 460.0)
		# reward lining up for the next gate / a safe ice patch
		for gt in gates:
			var gate: Dictionary = gt
			if bool(gate["done"]):
				continue
			var grel: float = float(gate["d"]) - dist
			if grel > 0.0 and grel < 1500.0:
				cost -= clampf(1.0 - absf(cand - float(gate["cx"])) / 220.0,
					0.0, 1.0) * 90.0
			break
		for ic in ices:
			var ice: Dictionary = ic
			if bool(ice["counted"]):
				continue
			var irel: float = float(ice["d"]) - dist
			if irel > 120.0 and irel < 1300.0:
				# only take ice whose exit lane is clear
				if ice_exit_clear(ice):
					cost -= clampf(1.0 - absf(cand - float(ice["x"])) / 200.0,
						0.0, 1.0) * 70.0
			break
		if cost < best_cost:
			best_cost = cost
			best_x = cand
	target_x = best_x

func ice_exit_clear(ice: Dictionary) -> bool:
	var from_d: float = float(ice["d"]) + float(ice["len"])
	for ob in obstacles:
		var rel: float = float(ob["d"]) - from_d
		if rel > -80.0 and rel < 620.0 \
				and absf(float(ob["x"]) - float(ice["x"])) < 120.0:
			return false
	return true

# Menu motif (extracted verbatim from core draw_menu_art, "sledslope" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# snow slope between pines: gate flags, ice patch,
	# snowman, and the sled carving down the middle
	var ssr_slope := PackedVector2Array([center + Vector2(-88, -142),
		center + Vector2(88, -142), center + Vector2(148, 142),
		center + Vector2(-148, 142)])
	c.draw_polygon(ssr_slope, PackedColorArray([Color(0.96, 0.98, 1.0)]))
	for ssr_k in 4:
		var ssr_lx: float = -66.0 + float(ssr_k) * 44.0
		c.draw_line(center + Vector2(ssr_lx, -138),
			center + Vector2(ssr_lx * 1.62, 138),
			Color(0.78, 0.86, 0.96, 0.85), 7.0, true)
	# ice patch on the slope with cracks and shine
	var ssr_ice := center + Vector2(46, 58)
	rrect(c, Rect2(ssr_ice - Vector2(58, 66), Vector2(116, 132)), 40,
		Color(0.62, 0.85, 0.98), Color(0.95, 0.99, 1.0), 5)
	rrect(c, Rect2(ssr_ice - Vector2(44, 52), Vector2(88, 104)), 32,
		Color(0.74, 0.91, 1.0))
	for ssr_k in 4:
		var ssr_cx: float = ssr_ice.x - 30.0 + float((ssr_k * 29) % 58)
		var ssr_cy: float = ssr_ice.y - 38.0 + float((ssr_k * 41) % 76)
		for ssr_b in 3:
			var ssr_ang: float = float(ssr_k * 3 + ssr_b) * 2.1
			c.draw_line(Vector2(ssr_cx, ssr_cy),
				Vector2(ssr_cx, ssr_cy)
				+ Vector2(cos(ssr_ang), sin(ssr_ang)) * 26.0,
				Color(1, 1, 1, 0.8), 3.5, true)
	c.draw_line(ssr_ice + Vector2(-36, 34), ssr_ice + Vector2(8, -36),
		Color(1, 1, 1, 0.6), 9.0, true)
	# gate flags across the slope
	for ssr_side in [-1.0, 1.0]:
		var ssr_flag := center + Vector2(ssr_side * 78.0, -58)
		var ssr_fcol: Color = accent() if ssr_side < 0.0 else accent2()
		c.draw_line(ssr_flag, ssr_flag + Vector2(0, -86),
			Color(0.30, 0.32, 0.40), 7.0, true)
		var ssr_wave: float = sin(time_alive * 7.0 + ssr_side) * 6.0
		c.draw_polygon(PackedVector2Array([ssr_flag + Vector2(0, -86),
			ssr_flag + Vector2(-ssr_side * 52.0, -72.0 + ssr_wave),
			ssr_flag + Vector2(0, -56)]),
			PackedColorArray([ssr_fcol]))
		c.draw_circle(ssr_flag + Vector2(0, -90), 7.0,
			Color(1.0, 0.85, 0.35))
	for ssr_k in 6:
		var ssr_dx: float = -65.0 + float(ssr_k) * 26.0
		c.draw_rect(Rect2(center + Vector2(ssr_dx, -63), Vector2(18, 9)),
			Color(accent(), 0.75))
	# pines flanking the slope
	for ssr_pine in [[-132.0, 96.0, 1.05], [134.0, 104.0, 1.1],
			[-118.0, -28.0, 0.68], [120.0, -40.0, 0.72]]:
		var ssr_base := center + Vector2(float(ssr_pine[0]),
			float(ssr_pine[1]))
		var ssr_sc: float = float(ssr_pine[2])
		c.draw_rect(Rect2(ssr_base + Vector2(-8, -30) * ssr_sc,
			Vector2(16, 36) * ssr_sc), Color(0.42, 0.28, 0.16))
		var ssr_greens: Array[Color] = [Color(0.14, 0.42, 0.28),
			Color(0.18, 0.52, 0.33), Color(0.24, 0.62, 0.38)]
		for ssr_tier in 3:
			var ssr_tw: float = (72.0 - float(ssr_tier) * 19.0) * ssr_sc
			var ssr_ty: float = ssr_base.y \
				- (22.0 + float(ssr_tier) * 44.0) * ssr_sc
			c.draw_polygon(PackedVector2Array([
				Vector2(ssr_base.x - ssr_tw, ssr_ty),
				Vector2(ssr_base.x + ssr_tw, ssr_ty),
				Vector2(ssr_base.x, ssr_ty - 74.0 * ssr_sc)]),
				PackedColorArray([ssr_greens[ssr_tier]]))
			c.draw_polygon(PackedVector2Array([
				Vector2(ssr_base.x - ssr_tw * 0.55,
					ssr_ty - 28.0 * ssr_sc),
				Vector2(ssr_base.x + ssr_tw * 0.55,
					ssr_ty - 28.0 * ssr_sc),
				Vector2(ssr_base.x, ssr_ty - 74.0 * ssr_sc)]),
				PackedColorArray([Color(0.96, 0.98, 1.0, 0.85)]))
		c.draw_polygon(star_points(ssr_base + Vector2(0, -166) * ssr_sc,
			12.0 * ssr_sc, 5.5 * ssr_sc),
			PackedColorArray([Color(1.0, 0.85, 0.35)]))
	# snowman watching from the right bank
	var ssr_sm := center + Vector2(116, 6)
	c.draw_line(ssr_sm + Vector2(-24, -58), ssr_sm + Vector2(-62, -86),
		Color(0.42, 0.28, 0.16), 7.0, true)
	c.draw_line(ssr_sm + Vector2(24, -58), ssr_sm + Vector2(62, -80),
		Color(0.42, 0.28, 0.16), 7.0, true)
	c.draw_circle(ssr_sm + Vector2(0, -30), 36.0, Color(0.98, 0.99, 1.0))
	c.draw_arc(ssr_sm + Vector2(0, -30), 36.0, 0, TAU, 28,
		Color(0.72, 0.80, 0.92), 4.0, true)
	c.draw_circle(ssr_sm + Vector2(0, -80), 25.0, Color(0.98, 0.99, 1.0))
	c.draw_arc(ssr_sm + Vector2(0, -80), 25.0, 0, TAU, 24,
		Color(0.72, 0.80, 0.92), 4.0, true)
	c.draw_arc(ssr_sm + Vector2(0, -64), 22.0, 0.15 * PI, 0.85 * PI,
		18, accent(), 13.0, true)
	c.draw_circle(ssr_sm + Vector2(-9, -86), 4.0, Color(0.12, 0.12, 0.18))
	c.draw_circle(ssr_sm + Vector2(9, -86), 4.0, Color(0.12, 0.12, 0.18))
	c.draw_polygon(PackedVector2Array([ssr_sm + Vector2(0, -81),
		ssr_sm + Vector2(28, -76), ssr_sm + Vector2(0, -73)]),
		PackedColorArray([Color(0.96, 0.52, 0.18)]))
	c.draw_arc(ssr_sm + Vector2(0, -96), 22.0, PI, TAU, 18,
		accent2(), 16.0, true)
	c.draw_circle(ssr_sm + Vector2(0, -118), 8.5, Color.WHITE)
	# sled and rider carving down the middle
	var ssr_sled := center + Vector2(-38, 62)
	var ssr_lean: float = -0.14
	for ssr_side2 in [-1.0, 1.0]:
		var ssr_pts := PackedVector2Array()
		for ssr_k in 9:
			var ssr_t: float = float(ssr_k) / 8.0
			var ssr_ly: float = lerpf(56.0, -60.0, ssr_t)
			var ssr_curl: float = -24.0 \
				* pow(maxf(0.0, ssr_t - 0.78) / 0.22, 2.0)
			ssr_pts.append(ssr_sled + Vector2(ssr_side2 * 32.0,
				ssr_ly + ssr_curl).rotated(ssr_lean))
		c.draw_polyline(ssr_pts, Color(0.45, 0.30, 0.16), 9.0, true)
		c.draw_polyline(ssr_pts, Color(0.72, 0.74, 0.80), 4.0, true)
	for ssr_k in 4:
		var ssr_lx2: float = -27.0 + float(ssr_k) * 18.0
		var ssr_slat := PackedVector2Array()
		for ssr_p in [Vector2(ssr_lx2 - 7, -46), Vector2(ssr_lx2 + 7, -46),
				Vector2(ssr_lx2 + 7, 52), Vector2(ssr_lx2 - 7, 52)]:
			var ssr_v: Vector2 = ssr_p
			ssr_slat.append(ssr_sled + ssr_v.rotated(ssr_lean))
		c.draw_polygon(ssr_slat, PackedColorArray([
			Color(0.78, 0.54, 0.30) if ssr_k % 2 == 0
			else Color(0.70, 0.46, 0.25)]))
	var ssr_bar := PackedVector2Array()
	for ssr_p in [Vector2(-38, -52), Vector2(38, -52),
			Vector2(38, -37), Vector2(-38, -37)]:
		var ssr_v2: Vector2 = ssr_p
		ssr_bar.append(ssr_sled + ssr_v2.rotated(ssr_lean))
	c.draw_polygon(ssr_bar, PackedColorArray([accent()]))
	for ssr_side3 in [-1.0, 1.0]:
		var ssr_boot: Vector2 = ssr_sled \
			+ Vector2(ssr_side3 * 22.0, -40.0).rotated(ssr_lean)
		c.draw_line(ssr_sled + Vector2(ssr_side3 * 16.0, 4.0).rotated(ssr_lean),
			ssr_boot, Color(0.22, 0.30, 0.55), 16.0, true)
		c.draw_circle(ssr_boot, 11.0, Color(0.30, 0.20, 0.14))
		var ssr_hand: Vector2 = ssr_sled \
			+ Vector2(ssr_side3 * 36.0, -30.0).rotated(ssr_lean)
		c.draw_line(ssr_sled + Vector2(ssr_side3 * 22.0, 0).rotated(ssr_lean),
			ssr_hand, Color(0.92, 0.36, 0.30), 14.0, true)
		c.draw_circle(ssr_hand, 9.0, Color(0.20, 0.45, 0.85))
	var ssr_torso := PackedVector2Array()
	for ssr_k in 20:
		var ssr_a: float = float(ssr_k) / 20.0 * TAU
		ssr_torso.append(ssr_sled + Vector2(cos(ssr_a) * 28.0,
			10.0 + sin(ssr_a) * 32.0).rotated(ssr_lean))
	c.draw_polygon(ssr_torso, PackedColorArray([Color(0.92, 0.36, 0.30)]))
	c.draw_line(ssr_sled + Vector2(0, -14).rotated(ssr_lean),
		ssr_sled + Vector2(0, 38).rotated(ssr_lean),
		Color(1.0, 0.85, 0.40), 8.0, true)
	var ssr_wave2: float = sin(time_alive * 9.0) * 8.0
	c.draw_polygon(PackedVector2Array([
		ssr_sled + Vector2(-7, -16).rotated(ssr_lean),
		ssr_sled + Vector2(9, -12).rotated(ssr_lean),
		ssr_sled + Vector2(15.0 + ssr_wave2, 52.0).rotated(ssr_lean),
		ssr_sled + Vector2(-2.0 + ssr_wave2, 56.0).rotated(ssr_lean)]),
		PackedColorArray([Color(0.20, 0.55, 0.95)]))
	var ssr_head: Vector2 = ssr_sled + Vector2(0, -24).rotated(ssr_lean)
	c.draw_circle(ssr_head, 23.0, Color(0.96, 0.76, 0.58))
	c.draw_arc(ssr_head, 23.0, PI * 0.92, PI * 2.08, 20,
		Color(0.20, 0.55, 0.95), 16.0, true)
	c.draw_circle(ssr_head + Vector2(0, -40).rotated(ssr_lean), 9.5,
		Color.WHITE)
	c.draw_circle(ssr_head + Vector2(-8, -2), 3.8, Color(0.12, 0.10, 0.14))
	c.draw_circle(ssr_head + Vector2(8, -2), 3.8, Color(0.12, 0.10, 0.14))
	c.draw_arc(ssr_head + Vector2(0, 4), 8.5, 0.25 * PI, 0.75 * PI, 12,
		Color(0.55, 0.32, 0.20), 4.0, true)
	# snow spray behind the runners
	for ssr_k in 5:
		var ssr_sp := ssr_sled + Vector2(-44.0 - float(ssr_k) * 13.0,
			44.0 + float((ssr_k * 23) % 30))
		c.draw_circle(ssr_sp, 7.0 - float(ssr_k) * 0.9,
			Color(1, 1, 1, 0.85))
