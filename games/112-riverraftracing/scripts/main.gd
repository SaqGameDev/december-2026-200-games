# River Raft Racing — race a log raft down white-water rapids.
# Twist: there is no steering wheel — you paddle. Tap the left
# side to paddle left and the raft turns right (and the other way
# round); alternating strokes build a rhythm boost, while repeated
# same-side strokes turn you harder. Whirlpools grab the raft,
# spin it round and drag it toward the centre, so your paddle
# strokes push you in whatever direction you are facing until you
# escape. Dodge the rocks at speed, thread the buoy gates, and
# reach the finish banner before the race clock runs out.
extends "res://scripts/core.gd"

var rocks: Array = []      # {d, x, r, kind, passed, seed} kind 0 rock, 1 log
var pools: Array = []      # {d, x, r, dir, caught, escaped, phase}
var gates: Array = []      # {d, cx, half, done}
var dist: float = 0.0
var raft_x: float = 360.0
var raft_vx: float = 0.0
var heading: float = 0.0       # steer angle, radians from straight ahead
var spin_angle: float = 0.0    # extra whirlpool rotation
var spin_vel: float = 0.0
var in_pool: bool = false
var pool_ref: Dictionary = {}
var speed: float = 0.0
var base_speed: float = 600.0
var paddle_boost: float = 0.0
var last_side: int = 0         # -1 left paddle, +1 right paddle
var rhythm: int = 0            # alternating-stroke combo
var stroke_t: float = 0.0      # time since last stroke
var stroke_anim: float = 0.0   # paddle animation timer
var stroke_side: int = 0
var held_side: int = 0
var held_t: float = 0.0
var hull: int = 3
var invuln_t: float = 0.0
var dist_target: float = 9800.0
var score_target: int = 520
var time_left: float = 30.0
var finish_d: float = -1.0
var gates_hit: int = 0
var near_misses: int = 0
var escapes: int = 0
var game_t: float = 0.0
var finished: bool = false
var popup_side: int = 1
var score_mark: float = 0.0
var spray_t: float = 0.0
var bot_stroke_cd: int = 0

func game_config() -> Dictionary:
	return {
		"title": "River Raft Racing", "subtitle": "Paddle hard. Mind the whirlpools.",
		"howto": "Race your log raft down the rapids to the finish banner before the race clock runs out, with the score target beaten.\n\nThere is no steering wheel — you paddle. Tap the left side of the screen to paddle on the left and the raft turns right; tap the right side to turn left. Every stroke also pushes you faster. Alternating left-right strokes build a rhythm boost, while repeated strokes on one side turn you harder. Hold a side to keep paddling.\n\nWhirlpools grab the raft, spin it round and drag it toward the centre — while you spin, your strokes push you in the direction you face, so paddle out with the spin or fight across it. Escaping pays bonus points. Thread the orange buoy gates, shave past rocks for near-miss bonuses, and mind your hull: three rock hits end the race.",
		"hint": "Tap sides to paddle-steer!", "motif": "riverraft", "has_levels": true,
		"bg_top": Color(0.40, 0.72, 0.92), "bg_bot": Color(0.72, 0.90, 0.95),
		"accent": Color(0.95, 0.48, 0.14), "accent2": Color(0.14, 0.58, 0.66),
		"ink": Color(0.07, 0.26, 0.34),
		"panel": Color(0.07, 0.32, 0.40, 0.94), }

func river_left() -> float:
	return 84.0

func river_right() -> float:
	return W() - 84.0

func raft_y() -> float:
	return H() * 0.70

func lane_x(lane: int) -> float:
	return 150.0 + float(lane) * 105.0

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func left_paddle_rect() -> Rect2:
	return Rect2(18.0, H() - 150.0, 150.0, 124.0)

func right_paddle_rect() -> Rect2:
	return Rect2(W() - 168.0, H() - 150.0, 150.0, 124.0)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	rocks.clear()
	pools.clear()
	gates.clear()
	dist = 0.0
	raft_x = 360.0
	raft_vx = 0.0
	heading = 0.0
	spin_angle = 0.0
	spin_vel = 0.0
	in_pool = false
	pool_ref = {}
	base_speed = 575.0 + float(mini(level, 10)) * 14.0
	speed = base_speed * 0.6
	paddle_boost = 0.0
	last_side = 0
	rhythm = 0
	stroke_t = 9.0
	stroke_anim = 0.0
	stroke_side = 0
	held_side = 0
	held_t = 0.0
	hull = 3
	invuln_t = 0.0
	dist_target = 9200.0 + float(mini(level, 12)) * 650.0
	score_target = 560 + mini(level, 12) * 70
	# generous clock: a clean run at cruise speed beats it easily,
	# dawdling in whirlpools and rock hits are what run it down
	time_left = dist_target / (base_speed * 0.86) + 6.0
	finish_d = -1.0
	gates_hit = 0
	near_misses = 0
	escapes = 0
	game_t = 0.0
	finished = false
	popup_side = 1
	score_mark = 0.0
	spray_t = 0.0
	bot_stroke_cd = 0
	gen_course()

func gen_course() -> void:
	# Pre-build the whole river: whirlpools first so rock and gate
	# placement can respect them (no rock where a spinning raft
	# gets thrown, no gate inside a pool), then gates, then rock
	# rows that always leave two adjacent free lanes.
	var course_end: float = dist_target + 9000.0
	var pool_d: float = 2400.0
	while pool_d < course_end:
		pools.append({"d": pool_d, "x": lane_x(rng.randi() % 5),
			"r": rng.randf_range(128.0, 152.0),
			"dir": 1.0 if rng.randf() < 0.5 else -1.0,
			"caught": false, "escaped": false,
			"phase": rng.randf() * TAU})
		pool_d += rng.randf_range(2600.0, 3400.0) \
			- float(mini(level, 10)) * 70.0
	var gate_d: float = 1500.0
	while gate_d < course_end:
		var gx: float = lane_x(rng.randi() % 5)
		if not pool_blocks(gate_d, gx, 190.0):
			gates.append({"d": gate_d, "cx": gx, "half": 92.0, "done": false})
		gate_d += rng.randf_range(1400.0, 1800.0)
	var row_d: float = 1200.0
	var density: float = clampf(0.30 + float(level) * 0.026, 0.30, 0.46)  # Patch 11: bot 2/6 wins at cap
	while row_d < course_end:
		var free_lane: int = rng.randi() % 4
		for lane in 5:
			if lane == free_lane or lane == free_lane + 1:
				continue
			if rng.randf() > density:
				continue
			var ox: float = lane_x(lane) + rng.randf_range(-22.0, 22.0)
			if pool_blocks(row_d, ox, 300.0):
				continue
			var kind: int = 1 if rng.randf() < 0.30 else 0
			rocks.append({"d": row_d + rng.randf_range(-30.0, 30.0),
				"x": ox, "kind": kind,
				"r": 40.0 if kind == 1 else 34.0,
				"passed": false, "seed": rng.randf() * 100.0})
		row_d += rng.randf_range(570.0, 710.0) \
			- float(mini(level, 10)) * 6.0  # Patch 11: wider rock rows

func pool_blocks(d: float, x: float, margin: float) -> bool:
	for pl in pools:
		var pool: Dictionary = pl
		if absf(d - float(pool["d"])) < float(pool["r"]) + margin \
				and absf(x - float(pool["x"])) < float(pool["r"]) + 90.0:
			return true
	return false

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if finished:
		return
	var side: int = -1 if pos.x < W() * 0.5 else 1
	held_side = side
	held_t = 0.0
	do_paddle(side)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if finished:
		return
	held_side = -1 if pos.x < W() * 0.5 else 1

func release(_pos: Vector2) -> void:
	held_side = 0

func do_paddle(side: int) -> void:
	# side -1 = paddle on the left, which turns the raft right.
	# While a whirlpool spins you, the stroke pushes along your
	# facing instead — timing strokes with the spin is the skill.
	if finished:
		return
	stroke_side = side
	stroke_anim = 0.30
	var turn: float = -float(side)
	if last_side != 0 and side != last_side and stroke_t < 1.0:
		var prev_rhythm: int = rhythm
		rhythm = mini(rhythm + 1, 12)
		paddle_boost = minf(175.0, paddle_boost + 15.0)
		if rhythm > prev_rhythm and rhythm % 6 == 0:
			popup_side = -popup_side
			add_score(20, Vector2(raft_x + float(popup_side) * 118.0,
				raft_y() - 238.0), accent2())
			popup(Vector2(raft_x + float(popup_side) * 118.0,
				raft_y() - 282.0), "RHYTHM x%d" % rhythm, accent2())
			sfx("pop", 1.25)
	elif side == last_side:
		# same-side strokes: no rhythm, but a harder turn
		rhythm = maxi(0, rhythm - 2)
		turn *= 1.65
	last_side = side
	stroke_t = 0.0
	var facing: float = heading + spin_angle
	if in_pool or absf(spin_vel) > 0.6:
		raft_vx += sin(facing) * 150.0 + turn * 46.0
		spin_vel += turn * 0.55
	else:
		heading = clampf(heading + turn * 0.17, -0.62, 0.62)
		raft_vx += turn * 88.0
	paddle_boost = minf(190.0, paddle_boost + 8.0)
	sfx("pop", 0.82 + float(rhythm) * 0.03)
	burst(Vector2(raft_x + float(side) * 58.0, raft_y() + 26.0),
		Color(0.85, 0.95, 1.0, 0.85), 6, 150.0)

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	invuln_t = maxf(0.0, invuln_t - delta)
	stroke_t += delta
	stroke_anim = maxf(0.0, stroke_anim - delta)
	if stroke_t > 1.15:
		rhythm = 0
	# holding a side keeps paddling at a steady stroke rate
	if held_side != 0:
		held_t += delta
		if held_t >= 0.34:
			held_t = 0.0
			do_paddle(held_side)
	step_pool(delta)
	if finished:
		return
	# downstream speed: current + paddle boost, whirlpool drag
	var cruise: float = base_speed + minf(120.0, dist * 0.006)
	var drag_f: float = 0.55 if in_pool else 1.0
	speed = move_toward(speed, (cruise + paddle_boost) * drag_f,
		340.0 * delta)
	paddle_boost = move_toward(paddle_boost, 0.0, 62.0 * delta)
	dist += speed * delta
	if dist - score_mark >= 400.0:
		score_mark = dist
		add_score(5)
	# heading drives sideways motion; it settles back to straight
	# unless a whirlpool is winding the raft up
	if not in_pool:
		heading = move_toward(heading, 0.0, 0.85 * delta)
	raft_vx += sin(heading) * 980.0 * delta
	raft_vx = move_toward(raft_vx, 0.0, 620.0 * delta)
	raft_x += raft_vx * delta
	if raft_x < river_left() + 40.0:
		raft_x = river_left() + 40.0
		raft_vx = maxf(raft_vx, 0.0)
		heading = maxf(heading, 0.0)
		spray(8)
	elif raft_x > river_right() - 40.0:
		raft_x = river_right() - 40.0
		raft_vx = minf(raft_vx, 0.0)
		heading = minf(heading, 0.0)
		spray(8)
	spray_t -= delta
	if spray_t <= 0.0 and speed > 640.0:
		spray_t = 0.08
		spray(3)
	# race clock
	if finish_d < 0.0:
		time_left -= delta
		if time_left <= 0.0:
			time_left = 0.0
			finished = true
			sfx("gameover", 0.95)
			game_over(false, "Out of time at %dm. Buoys %d, escapes %d." \
				% [int(dist / 10.0), gates_hit, escapes])
			return
	step_rocks()
	if finished:
		return
	step_gates()
	step_finish()

func step_pool(delta: float) -> void:
	var was_in: bool = in_pool
	in_pool = false
	for pl in pools:
		var pool: Dictionary = pl
		var rel: float = float(pool["d"]) - dist
		if rel < -320.0 or rel > 320.0:
			continue
		var dx: float = raft_x - float(pool["x"])
		var dy: float = rel  # raft sits at rel 0 on the course axis
		var d2: float = sqrt(dx * dx + dy * dy)
		var r: float = float(pool["r"])
		if d2 < r:
			in_pool = true
			pool_ref = pool
			var grip: float = clampf(1.0 - d2 / r, 0.0, 1.0)
			# spin winds up toward the centre; the pull drags you in
			spin_vel = move_toward(spin_vel,
				float(pool["dir"]) * (2.6 + grip * 3.4), 5.5 * delta)
			raft_vx += (-dx / maxf(d2, 24.0)) * (150.0 + grip * 330.0) * delta
			# tangential throw around the rim helps you sling out
			raft_vx += float(pool["dir"]) * (dy / maxf(d2, 24.0)) \
				* 210.0 * grip * delta
			if not bool(pool["caught"]):
				pool["caught"] = true
				popup(Vector2(W() * 0.5, 302.0), "WHIRLPOOL!",
					Color(0.16, 0.52, 0.86))
				sfx("fail", 0.85)
				buzz(40)
				do_shake(6.0)
			break
	if was_in and not in_pool and not pool_ref.is_empty():
		if bool(pool_ref["caught"]) and not bool(pool_ref["escaped"]):
			pool_ref["escaped"] = true
			escapes += 1
			popup_side = -popup_side
			add_score(50, Vector2(raft_x + float(popup_side) * 112.0,
				raft_y() - 150.0), accent2())
			popup(Vector2(raft_x + float(popup_side) * 112.0,
				raft_y() - 196.0), "ESCAPED!", accent2())
			burst(Vector2(raft_x, raft_y() - 30.0), accent2(), 20, 260.0)
			sfx("success", 1.15)
			buzz(24)
		pool_ref = {}
	# spin decays once you are out; heading recovers with it
	spin_angle += spin_vel * delta
	if not in_pool:
		spin_vel = move_toward(spin_vel, 0.0, 2.6 * delta)
		# unwind toward upright by the shortest way round
		var wrapped: float = wrapf(spin_angle, -PI, PI)
		spin_angle = move_toward(spin_angle, spin_angle - wrapped,
			2.2 * delta) if absf(spin_vel) < 0.4 else spin_angle

func spray(n: int) -> void:
	burst(Vector2(raft_x + rng.randf_range(-44.0, 44.0), raft_y() + 52.0),
		Color(1, 1, 1, 0.85), n, 180.0)

func step_rocks() -> void:
	for rk in rocks:
		var rock: Dictionary = rk
		var rel: float = float(rock["d"]) - dist
		if rel < -700.0 or rel > 700.0:
			continue
		var dx: float = absf(raft_x - float(rock["x"]))
		var r: float = float(rock["r"])
		if not bool(rock["passed"]) and rel < -76.0:
			rock["passed"] = true
			if dx > r + 34.0 and dx < r + 84.0 and speed > 540.0:
				near_misses += 1
				popup_side = -popup_side
				add_score(25, Vector2(raft_x + float(popup_side) * 104.0,
					raft_y() - 140.0), accent())
				popup(Vector2(raft_x + float(popup_side) * 104.0,
					raft_y() - 184.0), "NEAR MISS!", accent())
				sfx("pop", 1.3)
				buzz(14)
		if absf(rel) < 54.0 and dx < r + 26.0 and invuln_t <= 0.0:
			hit_rock(rock)
			return

func hit_rock(rock: Dictionary) -> void:
	hull -= 1
	invuln_t = 1.4
	rhythm = 0
	paddle_boost = 0.0
	speed *= 0.45
	# bounce off sideways, away from the rock
	var away: float = 1.0 if raft_x >= float(rock["x"]) else -1.0
	raft_vx = away * 330.0
	heading = away * 0.4
	spin_vel += away * 1.6
	do_shake(13.0)
	buzz(85)
	sfx("hit", 0.8)
	burst(Vector2(raft_x, raft_y() - 24.0), Color(1, 1, 1), 30, 340.0)
	burst(Vector2(raft_x, raft_y() - 24.0), Color(0.62, 0.44, 0.26), 16, 260.0)
	if hull <= 0:
		finished = true
		sfx("gameover", 0.95)
		game_over(false, "The raft broke up at %dm. Buoys %d, escapes %d." \
			% [int(dist / 10.0), gates_hit, escapes])
		return
	popup(Vector2(W() * 0.5, 302.0), "ROCK! Hull %d left" % hull,
		Color(0.92, 0.38, 0.28))

func step_gates() -> void:
	for gt in gates:
		var gate: Dictionary = gt
		if bool(gate["done"]):
			continue
		var rel: float = float(gate["d"]) - dist
		if rel > 0.0:
			continue
		gate["done"] = true
		var off: float = absf(raft_x - float(gate["cx"]))
		if off < float(gate["half"]):
			gates_hit += 1
			var centre: bool = off < 34.0
			var pts: int = 100 if centre else 60
			add_score(pts, Vector2(raft_x, raft_y() - 164.0), accent())
			popup(Vector2(raft_x, raft_y() - 210.0),
				"DEAD CENTRE!" if centre else "BUOYS!", accent())
			burst(Vector2(float(gate["cx"]) - float(gate["half"]),
				raft_y() - 30.0), accent(), 12, 220.0)
			burst(Vector2(float(gate["cx"]) + float(gate["half"]),
				raft_y() - 30.0), accent2(), 12, 220.0)
			sfx("success", 1.0 + float(gates_hit % 6) * 0.06)
			buzz(22)
			time_left += 1.0
		elif off < float(gate["half"]) + 72.0:
			popup(Vector2(W() * 0.5, 302.0), "Missed the buoys!",
				Color(0.92, 0.50, 0.34))
			sfx("fail", 1.1)

func step_finish() -> void:
	if finish_d < 0.0:
		if dist >= dist_target and score >= score_target:
			finish_d = dist + 650.0
			popup(Vector2(W() * 0.5, 302.0), "FINISH AHEAD!", accent())
			sfx("select", 1.2)
		elif dist >= dist_target and int(dist) % 2000 < 20:
			popup(Vector2(W() * 0.5, 302.0),
				"Need %d more points!" % (score_target - score),
				Color(0.92, 0.62, 0.20))
		return
	if dist >= finish_d:
		finished = true
		var bonus: int = 250 + hull * 60 + escapes * 25 + int(time_left) * 5
		add_score(bonus, Vector2(raft_x, raft_y() - 220.0),
			Color(1.0, 0.82, 0.30))
		burst(Vector2(W() * 0.5, raft_y() - 280.0),
			Color(1.0, 0.82, 0.30), 38, 380.0)
		burst(Vector2(raft_x, raft_y() - 90.0), accent2(), 26, 300.0)
		sfx("levelup", 1.0)
		game_over(true, "Finish! %dm, buoys %d, escapes %d, hull %d." \
			% [int(dist / 10.0), gates_hit, escapes, hull])

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hull else "♡")
	return "%s  Buoys %d" % [hearts_s, gates_hit]

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 26:
		var a: float = float(i) / 26.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func rot_pt(centre: Vector2, off: Vector2, ang: float) -> Vector2:
	return centre + off.rotated(ang)

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	draw_banks(c)
	draw_river(c)
	for pl in pools:
		draw_pool(c, pl)
	for gt in gates:
		draw_gate(c, gt)
	if finish_d > 0.0:
		draw_finish(c)
	var sorted: Array = rocks.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) > float(b["d"]))
	for rk in sorted:
		var rel: float = float(rk["d"]) - dist
		var oy: float = raft_y() - rel
		if oy < -200.0 or oy > h + 200.0:
			continue
		if int(rk["kind"]) == 0:
			draw_rock(c, Vector2(float(rk["x"]), oy), 1.0, float(rk["seed"]))
		else:
			draw_log(c, Vector2(float(rk["x"]), oy), float(rk["seed"]))
	draw_raft(c)
	draw_progress(c)
	draw_paddle_buttons(c)
	if in_pool:
		rrect(c, Rect2(w * 0.5 - 196.0, h - 232.0, 392.0, 56.0), 28,
			Color(0.06, 0.34, 0.58, 0.88), Color(1, 1, 1, 0.8), 3)
		dtext(c, "WHIRLPOOL — PADDLE OUT!", Vector2(w * 0.5, h - 204.0), 29,
			Color.WHITE)

func draw_banks(c: Control) -> void:
	var h: float = H()
	# grassy banks with scrolling pines and boulders
	c.draw_rect(Rect2(0, 0, river_left(), h), Color(0.36, 0.66, 0.36))
	c.draw_rect(Rect2(river_right(), 0, W() - river_right(), h),
		Color(0.36, 0.66, 0.36))
	c.draw_rect(Rect2(river_left() - 14.0, 0, 14.0, h), Color(0.62, 0.52, 0.36))
	c.draw_rect(Rect2(river_right(), 0, 14.0, h), Color(0.62, 0.52, 0.36))
	for side in [-1.0, 1.0]:
		var edge: float = river_left() if side < 0.0 else river_right()
		for i in 7:
			var ty: float = fmod(float(i) * 240.0 + dist \
				+ (120.0 if side > 0.0 else 0.0), h + 480.0) - 240.0
			var tx: float = edge + side * (36.0 \
				+ hash01(float(i) * 19.0 + side) * 18.0)
			draw_pine(c, Vector2(tx, ty), 0.92, float(i) * 31.0 + side)
		for i in 9:
			var by: float = fmod(float(i) * 168.0 + dist * 1.0 \
				+ (84.0 if side > 0.0 else 0.0), h + 336.0) - 168.0
			var bx: float = edge + side * (16.0 \
				+ hash01(float(i) * 23.0 + side) * 26.0)
			c.draw_polygon(ellipse_pts(Vector2(bx, by), 21.0, 15.0),
				PackedColorArray([Color(0.52, 0.54, 0.58)]))
			c.draw_polygon(ellipse_pts(Vector2(bx - 4.0, by - 5.0), 13.0, 8.0),
				PackedColorArray([Color(0.66, 0.68, 0.72)]))

func draw_river(c: Control) -> void:
	var h: float = H()
	var rl: float = river_left()
	var rr: float = river_right()
	c.draw_rect(Rect2(rl, 0, rr - rl, h), Color(0.18, 0.58, 0.80))
	c.draw_rect(Rect2(rl, 0, 18.0, h), Color(0.30, 0.68, 0.88))
	c.draw_rect(Rect2(rr - 18.0, 0, 18.0, h), Color(0.14, 0.50, 0.74))
	# current streaks racing past
	for i in 34:
		var sx: float = rl + 26.0 + hash01(float(i) * 17.0) * (rr - rl - 52.0)
		var sy: float = fmod(float(i) * 197.0 + dist, h + 80.0) - 40.0
		var len1: float = 40.0 + hash01(float(i) * 29.0) * 54.0
		c.draw_line(Vector2(sx, sy), Vector2(sx, sy + len1),
			Color(1, 1, 1, 0.30), 5.0, true)
	# white-water foam caps
	for i in 22:
		var fx: float = rl + 34.0 + hash01(float(i) * 41.0) * (rr - rl - 68.0)
		var fy: float = fmod(float(i) * 263.0 + dist, h + 90.0) - 45.0
		c.draw_arc(Vector2(fx, fy), 17.0, PI * 1.08, PI * 1.92, 12,
			Color(1, 1, 1, 0.55), 5.0, true)
		c.draw_arc(Vector2(fx + 22.0, fy + 12.0), 11.0, PI * 1.08, PI * 1.92, 10,
			Color(1, 1, 1, 0.42), 4.0, true)
	# speed streaks at full paddle boost
	if speed > 780.0:
		for k in 7:
			var sx2: float = raft_x - 96.0 + float(k) * 32.0
			var sy2: float = raft_y() + fmod(float(k) * 61.0 + dist * 1.6, 240.0) - 60.0
			c.draw_line(Vector2(sx2, sy2), Vector2(sx2, sy2 + 64.0),
				Color(0.70, 0.90, 1.0, 0.55), 5.0, true)

func draw_pool(c: Control, pl: Dictionary) -> void:
	var pool: Dictionary = pl
	var rel: float = float(pool["d"]) - dist
	var cy2: float = raft_y() - rel
	var r: float = float(pool["r"])
	if cy2 < -r - 90.0 or cy2 > H() + r + 90.0:
		return
	var centre := Vector2(float(pool["x"]), cy2)
	var dir: float = float(pool["dir"])
	# dark churning disc with a foam rim
	c.draw_circle(centre, r, Color(0.10, 0.42, 0.68, 0.92))
	c.draw_circle(centre, r * 0.78, Color(0.08, 0.36, 0.62, 0.95))
	c.draw_arc(centre, r, 0, TAU, 44, Color(1, 1, 1, 0.65), 6.0, true)
	# spiral arms winding into the centre, turning with the spin
	for arm in 3:
		var pts := PackedVector2Array()
		for k in 15:
			var t: float = float(k) / 14.0
			var ang: float = float(arm) * TAU / 3.0 \
				+ dir * (game_t * 2.4 + t * 3.6)
			var rad: float = lerpf(r * 0.94, r * 0.14, t)
			pts.append(centre + Vector2(cos(ang), sin(ang) * 0.92) * rad)
		c.draw_polyline(pts, Color(0.75, 0.92, 1.0, 0.80), 7.0, true)
		c.draw_polyline(pts, Color(1, 1, 1, 0.55), 3.0, true)
	# foam flecks orbiting the rim
	for k in 9:
		var ang2: float = dir * game_t * 2.9 + float(k) * TAU / 9.0
		var fp: Vector2 = centre + Vector2(cos(ang2), sin(ang2) * 0.92) * r * 0.88
		c.draw_circle(fp, 6.5, Color(1, 1, 1, 0.85))
	# dark eye + warning label with backing pill
	c.draw_circle(centre, r * 0.17, Color(0.04, 0.22, 0.44))
	c.draw_arc(centre, r * 0.17, 0, TAU, 24, Color(0.75, 0.92, 1.0, 0.8), 4.0, true)
	if cy2 - r > 300.0:
		rrect(c, Rect2(centre.x - 104.0, cy2 - r - 62.0, 208.0, 48.0), 24,
			Color(0.06, 0.34, 0.58, 0.90), Color(1, 1, 1, 0.8), 3)
		dtext(c, "WHIRLPOOL", Vector2(centre.x, cy2 - r - 38.0), 28, Color.WHITE)

func draw_gate(c: Control, gt: Dictionary) -> void:
	var gate: Dictionary = gt
	var gy: float = raft_y() - (float(gate["d"]) - dist)
	if gy < -140.0 or gy > H() + 140.0:
		return
	var cx2: float = float(gate["cx"])
	var half: float = float(gate["half"])
	var done: bool = bool(gate["done"])
	# dashed line between the buoys
	for i in 8:
		var lx: float = cx2 - half + float(i) * half * 2.0 / 8.0
		c.draw_rect(Rect2(lx, gy - 4.0, half * 2.0 / 8.0 - 5.0, 8.0),
			Color(1, 1, 1, 0.30 if done else 0.65))
	draw_buoy(c, Vector2(cx2 - half, gy), accent(), done)
	draw_buoy(c, Vector2(cx2 + half, gy), accent2(), done)

func draw_buoy(c: Control, base: Vector2, col: Color, done: bool) -> void:
	var a: float = 0.45 if done else 1.0
	var bob: float = sin(game_t * 3.4 + base.x * 0.05) * 5.0
	var p: Vector2 = base + Vector2(0, bob)
	c.draw_arc(base + Vector2(0, 16), 30.0, PI * 1.05, PI * 1.95, 16,
		Color(1, 1, 1, 0.5 * a), 4.5, true)
	c.draw_polygon(PackedVector2Array([p + Vector2(-24, 18), p + Vector2(24, 18),
		p + Vector2(13, -30), p + Vector2(-13, -30)]),
		PackedColorArray([Color(col, a)]))
	c.draw_rect(Rect2(p + Vector2(-19, -8), Vector2(38, 13)),
		Color(1, 1, 1, 0.92 * a))
	c.draw_circle(p + Vector2(0, -40), 10.0, Color(1.0, 0.85, 0.35, a))
	c.draw_circle(p + Vector2(0, -40), 5.0, Color(1, 1, 1, a))

func draw_finish(c: Control) -> void:
	var fy: float = raft_y() - (finish_d - dist)
	if fy < -240.0 or fy > H() + 240.0:
		return
	var rl: float = river_left()
	var rr: float = river_right()
	var cells: int = 10
	for i in cells:
		for r in 2:
			var col: Color = Color(0.12, 0.12, 0.18) if (i + r) % 2 == 0 \
				else Color(0.98, 0.98, 0.98)
			c.draw_rect(Rect2(rl + float(i) * (rr - rl) / float(cells),
				fy - 18.0 + float(r) * 18.0, (rr - rl) / float(cells), 18.0), col)
	for sx in [rl + 10.0, rr - 10.0]:
		c.draw_line(Vector2(sx, fy + 10.0), Vector2(sx, fy - 168.0),
			Color(0.45, 0.32, 0.20), 11.0, true)
		c.draw_circle(Vector2(sx, fy - 176.0), 11.0, accent())
	rrect(c, Rect2(W() * 0.5 - 190.0, fy - 196.0, 380.0, 72.0), 18,
		Color(0.92, 0.42, 0.16), Color(1, 1, 1), 4)
	dtext(c, "FINISH", Vector2(W() * 0.5, fy - 160.0), 52, Color.WHITE)
	for i in 7:
		var bx: float = W() * 0.5 - 162.0 + float(i) * 54.0
		var bcol: Color = accent2() if i % 2 == 0 else Color(1.0, 0.85, 0.35)
		c.draw_polygon(PackedVector2Array([Vector2(bx - 16, fy - 124),
			Vector2(bx + 16, fy - 124), Vector2(bx, fy - 92)]),
			PackedColorArray([bcol]))

func draw_rock(c: Control, base: Vector2, sc: float, seed_v: float) -> void:
	# foam collar where the current breaks on the rock
	c.draw_arc(base + Vector2(0, 26) * sc, 52.0 * sc, PI * 1.02, PI * 1.98,
		22, Color(1, 1, 1, 0.70), 6.0 * sc, true)
	c.draw_arc(base + Vector2(0, 34) * sc, 66.0 * sc, PI * 1.10, PI * 1.90,
		22, Color(1, 1, 1, 0.42), 5.0 * sc, true)
	var pts := PackedVector2Array()
	for k in 9:
		var ang: float = float(k) / 9.0 * TAU
		var rad: float = (40.0 + hash01(seed_v + float(k) * 7.0) * 17.0) * sc
		pts.append(base + Vector2(cos(ang) * rad, sin(ang) * rad * 0.82 - 8.0 * sc))
	c.draw_polygon(pts, PackedColorArray([Color(0.50, 0.52, 0.56)]))
	var top_pts := PackedVector2Array()
	for k in 9:
		var ang2: float = float(k) / 9.0 * TAU
		var rad2: float = (30.0 + hash01(seed_v + float(k) * 11.0) * 12.0) * sc
		top_pts.append(base + Vector2(cos(ang2) * rad2,
			sin(ang2) * rad2 * 0.72 - 24.0 * sc))
	c.draw_polygon(top_pts, PackedColorArray([Color(0.66, 0.68, 0.72)]))
	c.draw_polygon(ellipse_pts(base + Vector2(-12, -34) * sc, 17.0 * sc, 9.0 * sc),
		PackedColorArray([Color(0.82, 0.84, 0.88)]))
	for k in 4:
		var mx: float = (hash01(seed_v + float(k) * 13.0) - 0.5) * 56.0 * sc
		var my: float = (-16.0 + hash01(seed_v + float(k) * 17.0) * 26.0) * sc
		c.draw_polygon(ellipse_pts(base + Vector2(mx, my), 12.0 * sc, 6.0 * sc),
			PackedColorArray([Color(0.36, 0.64, 0.38, 0.85)]))

func draw_log(c: Control, base: Vector2, seed_v: float) -> void:
	var ang: float = (hash01(seed_v) - 0.5) * 0.9
	c.draw_arc(base + Vector2(0, 24), 58.0, PI * 1.05, PI * 1.95, 20,
		Color(1, 1, 1, 0.55), 5.5, true)
	# waterlogged trunk lying across the current, branch stubs up
	var ends: Array[Vector2] = [rot_pt(base, Vector2(-58, 0), ang),
		rot_pt(base, Vector2(58, 0), ang)]
	c.draw_line(ends[0] + Vector2(0, 8), ends[1] + Vector2(0, 8),
		Color(0.44, 0.32, 0.20), 34.0, true)
	c.draw_line(ends[0], ends[1], Color(0.60, 0.44, 0.28), 34.0, true)
	c.draw_line(ends[0] + Vector2(0, -9), ends[1] + Vector2(0, -9),
		Color(0.74, 0.58, 0.38), 13.0, true)
	for end_p in ends:
		c.draw_circle(end_p, 17.0, Color(0.84, 0.68, 0.46))
		c.draw_arc(end_p, 10.0, 0, TAU, 16, Color(0.62, 0.46, 0.28), 3.5, true)
		c.draw_circle(end_p, 3.5, Color(0.62, 0.46, 0.28))
	for k in 3:
		var bp: Vector2 = rot_pt(base,
			Vector2(-34.0 + float(k) * 34.0, -8.0), ang)
		c.draw_line(bp, bp + Vector2((float(k) - 1.0) * 14.0, -38.0),
			Color(0.50, 0.37, 0.23), 9.0, true)
		c.draw_circle(bp + Vector2((float(k) - 1.0) * 14.0, -42.0), 8.0,
			Color(0.36, 0.64, 0.38))

func draw_pine(c: Control, base: Vector2, sc: float, seed_v: float) -> void:
	c.draw_polygon(ellipse_pts(base + Vector2(5, 9) * sc, 46.0 * sc, 13.0 * sc),
		PackedColorArray([Color(0.20, 0.44, 0.24, 0.55)]))
	c.draw_rect(Rect2(base + Vector2(-8, -32) * sc, Vector2(16, 38) * sc),
		Color(0.42, 0.28, 0.16))
	var greens: Array[Color] = [Color(0.14, 0.44, 0.28),
		Color(0.18, 0.54, 0.33), Color(0.24, 0.64, 0.38)]
	for tier in 3:
		var tw: float = (76.0 - float(tier) * 20.0) * sc
		var ty: float = base.y - (24.0 + float(tier) * 48.0) * sc
		var th: float = 80.0 * sc
		c.draw_polygon(PackedVector2Array([Vector2(base.x - tw, ty),
			Vector2(base.x + tw, ty), Vector2(base.x, ty - th)]),
			PackedColorArray([greens[tier]]))
	if hash01(seed_v) > 0.55:
		for k in 4:
			var ox: float = (hash01(seed_v + float(k) * 3.0) - 0.5) * 80.0 * sc
			var oy: float = -(56.0 + hash01(seed_v + float(k) * 7.0) * 84.0) * sc
			c.draw_circle(base + Vector2(ox, oy), 5.5 * sc,
				Color(0.92, 0.42, 0.30))

func draw_raft(c: Control) -> void:
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0 and hull > 0:
		# blink after a rock hit, but never fully vanish for long
		if int(game_t * 12.0) % 4 != 0:
			pass
		else:
			return
	var centre := Vector2(raft_x, raft_y())
	var ang: float = heading + spin_angle
	var bob: float = sin(game_t * 5.2) * 4.0
	centre.y += bob
	# wake + shadow (unrotated, they belong to the water)
	c.draw_polygon(ellipse_pts(centre + Vector2(4, 18), 62.0, 82.0),
		PackedColorArray([Color(0.06, 0.34, 0.56, 0.45)]))
	for k in 3:
		var wy: float = centre.y + 74.0 + float(k) * 30.0
		var ww: float = 44.0 + float(k) * 22.0 + sin(game_t * 6.0 + float(k)) * 6.0
		c.draw_arc(Vector2(centre.x, wy), ww, PI * 1.12, PI * 1.88, 20,
			Color(1, 1, 1, 0.45 - float(k) * 0.11), 5.0, true)
	# log deck: five lashed logs, bow log raised
	for i in 5:
		var lx: float = -52.0 + float(i) * 26.0
		var log_pts := PackedVector2Array()
		for p in [Vector2(lx - 12, -66), Vector2(lx + 12, -66),
				Vector2(lx + 12, 66), Vector2(lx - 12, 66)]:
			var v: Vector2 = p
			log_pts.append(rot_pt(centre, v, ang))
		c.draw_polygon(log_pts, PackedColorArray([
			Color(0.74, 0.55, 0.33) if i % 2 == 0 else Color(0.66, 0.48, 0.28)]))
		c.draw_line(rot_pt(centre, Vector2(lx, -62), ang),
			rot_pt(centre, Vector2(lx, 62), ang), Color(0.52, 0.38, 0.22), 3.5, true)
		c.draw_circle(rot_pt(centre, Vector2(lx, -66), ang), 11.0,
			Color(0.86, 0.70, 0.48))
		c.draw_arc(rot_pt(centre, Vector2(lx, -66), ang), 6.5, 0, TAU, 14,
			Color(0.64, 0.48, 0.30), 3.0, true)
	for ly in [-44.0, 0.0, 44.0]:
		c.draw_line(rot_pt(centre, Vector2(-62, ly), ang),
			rot_pt(centre, Vector2(62, ly), ang), Color(0.48, 0.34, 0.20), 9.0, true)
	# supply crate + coiled rope at the stern
	var crate_c: Vector2 = rot_pt(centre, Vector2(-34, 40), ang)
	var crate_pts := PackedVector2Array()
	for p in [Vector2(-20, -20), Vector2(20, -20), Vector2(20, 20),
			Vector2(-20, 20)]:
		var v2: Vector2 = p
		crate_pts.append(rot_pt(crate_c, v2, ang))
	c.draw_polygon(crate_pts, PackedColorArray([Color(0.80, 0.62, 0.38)]))
	c.draw_line(rot_pt(crate_c, Vector2(-20, -20), ang),
		rot_pt(crate_c, Vector2(20, 20), ang), Color(0.58, 0.42, 0.24), 5.0, true)
	c.draw_line(rot_pt(crate_c, Vector2(20, -20), ang),
		rot_pt(crate_c, Vector2(-20, 20), ang), Color(0.58, 0.42, 0.24), 5.0, true)
	var rope_c: Vector2 = rot_pt(centre, Vector2(36, 42), ang)
	c.draw_arc(rope_c, 16.0, 0, TAU, 22, Color(0.78, 0.64, 0.40), 7.0, true)
	c.draw_arc(rope_c, 8.0, 0, TAU, 18, Color(0.68, 0.54, 0.32), 6.0, true)
	# flag at the bow
	var flag_base: Vector2 = rot_pt(centre, Vector2(0, -62), ang)
	var flag_top: Vector2 = rot_pt(centre, Vector2(0, -118), ang)
	c.draw_line(flag_base, flag_top, Color(0.45, 0.32, 0.18), 6.0, true)
	var wave: float = sin(game_t * 8.0) * 6.0
	c.draw_polygon(PackedVector2Array([flag_top,
		rot_pt(centre, Vector2(42, -104 + wave), ang),
		rot_pt(centre, Vector2(0, -88), ang)]),
		PackedColorArray([accent()]))
	# rafter: life vest, helmet, paddle on the stroking side
	var body_c: Vector2 = rot_pt(centre, Vector2(0, 6), ang)
	for side in [-1.0, 1.0]:
		var knee: Vector2 = rot_pt(centre, Vector2(side * 30.0, -26.0), ang)
		c.draw_line(body_c, knee, Color(0.22, 0.34, 0.58), 16.0, true)
		c.draw_circle(knee, 10.0, Color(0.30, 0.22, 0.16))
	var torso := PackedVector2Array()
	for i in 20:
		var a: float = float(i) / 20.0 * TAU
		torso.append(rot_pt(centre,
			Vector2(cos(a) * 29.0, 4.0 + sin(a) * 33.0), ang))
	c.draw_polygon(torso, PackedColorArray([Color(0.96, 0.52, 0.16)]))
	c.draw_line(rot_pt(centre, Vector2(0, -24), ang),
		rot_pt(centre, Vector2(0, 34), ang), Color(0.98, 0.82, 0.30), 9.0, true)
	c.draw_line(rot_pt(centre, Vector2(-26, -6), ang),
		rot_pt(centre, Vector2(26, -6), ang), Color(0.30, 0.32, 0.40), 7.0, true)
	# paddle: rests across the lap, dips on the stroking side
	var dip: float = 0.0
	if stroke_anim > 0.0:
		dip = sin((0.30 - stroke_anim) / 0.30 * PI)
	var pside: float = float(stroke_side) if stroke_side != 0 else 1.0
	var grip: Vector2 = rot_pt(centre, Vector2(pside * 26.0, -14.0), ang)
	var blade: Vector2 = rot_pt(centre,
		Vector2(pside * (64.0 + dip * 16.0), 6.0 + dip * 44.0), ang)
	var top_hand: Vector2 = rot_pt(centre, Vector2(-pside * 18.0, -30.0), ang)
	c.draw_line(top_hand, blade, Color(0.55, 0.40, 0.24), 8.0, true)
	var blade_pts := PackedVector2Array()
	for p in [Vector2(-11, -20), Vector2(11, -20), Vector2(8, 22),
			Vector2(-8, 22)]:
		var v3: Vector2 = p
		blade_pts.append(rot_pt(blade, v3, ang + pside * 0.35))
	c.draw_polygon(blade_pts, PackedColorArray([accent2()]))
	c.draw_line(rot_pt(centre, Vector2(pside * 22.0, -10.0), ang), grip,
		Color(0.96, 0.76, 0.58), 13.0, true)
	c.draw_circle(grip, 9.0, Color(0.96, 0.76, 0.58))
	c.draw_line(rot_pt(centre, Vector2(-pside * 22.0, -10.0), ang), top_hand,
		Color(0.96, 0.76, 0.58), 13.0, true)
	c.draw_circle(top_hand, 9.0, Color(0.96, 0.76, 0.58))
	if dip > 0.55:
		c.draw_circle(blade + Vector2(0, 16), 9.0, Color(1, 1, 1, 0.55))
		c.draw_circle(blade + Vector2(-14, 22), 6.0, Color(1, 1, 1, 0.40))
	# head + helmet (dizzy stars while spinning fast)
	var head: Vector2 = rot_pt(centre, Vector2(0, -34), ang)
	c.draw_circle(head, 23.0, Color(0.96, 0.76, 0.58))
	c.draw_arc(head, 23.0, ang + PI * 0.92, ang + PI * 2.08, 20,
		Color(0.92, 0.30, 0.28), 16.0, true)
	c.draw_line(rot_pt(head, Vector2(-24, -8), ang),
		rot_pt(head, Vector2(24, -8), ang), Color(0.74, 0.22, 0.22), 7.0, true)
	var eye_off: Vector2 = Vector2(sin(ang), -cos(ang)) * -2.0
	c.draw_circle(head + rot_pt(Vector2.ZERO, Vector2(-9, -1), ang) + eye_off,
		4.0, Color(0.12, 0.10, 0.14))
	c.draw_circle(head + rot_pt(Vector2.ZERO, Vector2(9, -1), ang) + eye_off,
		4.0, Color(0.12, 0.10, 0.14))
	c.draw_arc(head + rot_pt(Vector2.ZERO, Vector2(0, 5), ang), 9.0,
		ang + 0.25 * PI, ang + 0.75 * PI, 12, Color(0.55, 0.32, 0.20), 4.0, true)
	if absf(spin_vel) > 1.8:
		for k in 3:
			var sa: float = game_t * 7.0 + float(k) * TAU / 3.0
			var sp: Vector2 = head + Vector2(cos(sa) * 38.0, -30.0 + sin(sa) * 10.0)
			c.draw_polygon(star_points(sp, 10.0, 4.5),
				PackedColorArray([Color(1.0, 0.85, 0.35)]))

func draw_progress(c: Control) -> void:
	var w: float = W()
	rrect(c, Rect2(w * 0.5 - 296.0, 112.0, 592.0, 124.0), 24,
		Color(0.05, 0.30, 0.40, 0.84), Color(1, 1, 1, 0.55), 2)
	var dfrac: float = clampf(dist / dist_target, 0.0, 1.0)
	dtext(c, "DIST", Vector2(w * 0.5 - 238.0, 136.0), 26, Color.WHITE)
	var bar := Rect2(w * 0.5 - 160.0, 126.0, 240.0, 18.0)
	rrect(c, bar, 9, Color(0, 0, 0, 0.55))
	if dfrac > 0.015:
		rrect(c, Rect2(bar.position + Vector2(2, 2),
			Vector2((bar.size.x - 4.0) * dfrac, 14.0)), 7, accent2())
	dtext(c, "%d/%dm" % [int(dist / 10.0), int(dist_target / 10.0)],
		Vector2(w * 0.5 + 185.0, 136.0), 26, Color.WHITE)
	var sfrac: float = clampf(float(score) / float(maxi(score_target, 1)), 0.0, 1.0)
	dtext(c, "SCORE", Vector2(w * 0.5 - 238.0, 172.0), 26, Color.WHITE)
	var bar2 := Rect2(w * 0.5 - 160.0, 162.0, 240.0, 18.0)
	rrect(c, bar2, 9, Color(0, 0, 0, 0.55))
	if sfrac > 0.015:
		rrect(c, Rect2(bar2.position + Vector2(2, 2),
			Vector2((bar2.size.x - 4.0) * sfrac, 14.0)), 7,
			Color(0.40, 0.92, 0.50) if score >= score_target else accent())
	dtext(c, "%d/%d" % [score, score_target],
		Vector2(w * 0.5 + 185.0, 172.0), 26, Color.WHITE)
	# race clock + speed as a third row inside the progress pill
	# (the first-play hint pill owns the bottom centre)
	var tcol: Color = Color.WHITE if time_left > 6.0 or finish_d > 0.0 \
		else Color(1.0, 0.55, 0.45)
	var clock_s: String = "%ds   %d km/h" % [int(ceil(time_left)),
		int(speed / 11.0)]
	if rhythm >= 3:
		clock_s += "   RHYTHM x%d" % rhythm
	dtext(c, clock_s, Vector2(w * 0.5, 210.0), 30, tcol)

func draw_paddle_buttons(c: Control) -> void:
	var lr: Rect2 = left_paddle_rect()
	var rr: Rect2 = right_paddle_rect()
	var l_on: bool = held_side == -1 or (stroke_anim > 0.0 and stroke_side == -1)
	var r_on: bool = held_side == 1 or (stroke_anim > 0.0 and stroke_side == 1)
	rrect(c, lr, 28, accent().darkened(0.10) if l_on else panel_col(),
		Color(1, 1, 1, 0.70), 3)
	rrect(c, rr, 28, accent().darkened(0.10) if r_on else panel_col(),
		Color(1, 1, 1, 0.70), 3)
	# paddle glyphs: shaft + blade, mirrored per side
	for side in [-1.0, 1.0]:
		var rect: Rect2 = lr if side < 0.0 else rr
		var ctr: Vector2 = rect.get_center() + Vector2(0, -14)
		var top_p: Vector2 = ctr + Vector2(-side * 26.0, -34.0)
		var blade_p: Vector2 = ctr + Vector2(side * 26.0, 30.0)
		c.draw_line(top_p, blade_p, Color.WHITE, 9.0, true)
		c.draw_polygon(ellipse_pts(blade_p + Vector2(side * 6.0, 8.0), 15.0, 21.0),
			PackedColorArray([Color.WHITE]))
		c.draw_circle(top_p, 8.0, Color.WHITE)
	dtext(c, "PADDLE", lr.get_center() + Vector2(0, 44), 28, Color.WHITE)
	dtext(c, "PADDLE", rr.get_center() + Vector2(0, 44), 28, Color.WHITE)

# ---------------------------------------------------------------- bot
# Picks the safest line like a human racer, then paddles toward
# it: to turn right it paddles on the left, alternating strokes
# for rhythm when running straight. It steers around whirlpool
# centres (clipping the rim is fine) and strokes at a human pace,
# so it is still mid-rapids when the screenshots end.
func selftest_step(_i: int) -> void:
	if finished:
		return
	bot_stroke_cd -= 1
	if bot_stroke_cd > 0:
		return
	var best_x: float = raft_x
	var best_cost: float = 1e18
	for lane in 9:
		var cand: float = 150.0 + float(lane) * 52.5
		var cost: float = absf(cand - raft_x) * 0.55
		for rk in rocks:
			var rel: float = float(rk["d"]) - dist
			if rel < -80.0 or rel > 1150.0:
				continue
			var overlap: float = clampf(
				1.0 - absf(cand - float(rk["x"])) / 155.0, 0.0, 1.0)
			if overlap <= 0.0:
				continue
			var urgency: float = clampf(1.0 - maxf(rel, 0.0) / 1150.0, 0.0, 1.0)
			cost += overlap * overlap * (260.0 + 1700.0 * urgency * urgency)
			if rel < 520.0 and overlap > 0.35:
				cost += 2600.0
			var ox: float = float(rk["x"])
			if rel > -120.0 and rel < 380.0 \
					and ((ox > raft_x + 36.0 and ox < cand - 36.0) \
					or (ox < raft_x - 36.0 and ox > cand + 36.0)):
				cost += 2200.0 * (1.0 - absf(rel) / 460.0)
		# whirlpool centres are costly, rims are survivable
		for pl in pools:
			var pool: Dictionary = pl
			var prel: float = float(pool["d"]) - dist
			if prel < -160.0 or prel > 1250.0:
				continue
			var pover: float = clampf(
				1.0 - absf(cand - float(pool["x"])) / (float(pool["r"]) * 0.95),
				0.0, 1.0)
			if pover > 0.0:
				var purg: float = clampf(1.0 - maxf(prel, 0.0) / 1250.0, 0.0, 1.0)
				cost += pover * pover * (240.0 + 1250.0 * purg * purg)
		for gt in gates:
			var gate: Dictionary = gt
			if bool(gate["done"]):
				continue
			var grel: float = float(gate["d"]) - dist
			if grel > 0.0 and grel < 1500.0:
				cost -= clampf(1.0 - absf(cand - float(gate["cx"])) / 220.0,
					0.0, 1.0) * 90.0
			break
		if cost < best_cost:
			best_cost = cost
			best_x = cand
	# desired sideways velocity toward the chosen line
	var want_vx: float = clampf((best_x - raft_x) * 2.6, -330.0, 330.0)
	var side: int = 0
	if in_pool or absf(spin_vel) > 0.9:
		# paddle with the spin: stroke when facing the way out
		var facing: float = heading + spin_angle
		if sin(facing) * signf(best_x - raft_x) > 0.25:
			side = -last_side if last_side != 0 else 1
		elif absf(best_x - raft_x) > 90.0:
			side = -1 if best_x > raft_x else 1
	elif want_vx > raft_vx + 55.0:
		side = -1  # paddle left to turn right
	elif want_vx < raft_vx - 55.0:
		side = 1   # paddle right to turn left
	else:
		# running true: alternate strokes for the rhythm boost
		side = -last_side if last_side != 0 else -1
	if side != 0:
		do_paddle(side)
		bot_stroke_cd = 5  # a stroke every ~1/6 s: human pace

# Menu motif (extracted verbatim from core draw_menu_art, "riverraft" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# log raft mid-rapids: whirlpool top-left, rocks,
	# buoy gate, rafter paddling, foam and pine banks
	# grassy banks with pines
	for rrf_side in [-1.0, 1.0]:
		var rrf_edge: float = center.x + rrf_side * 138.0
		rrect(c, Rect2(rrf_edge - (44.0 if rrf_side < 0.0 else 0.0),
			center.y - 132.0, 44.0, 264.0), 18, Color(0.36, 0.66, 0.36))
		for rrf_k in 3:
			var rrf_tx: float = rrf_edge + rrf_side * 20.0
			var rrf_ty: float = center.y - 44.0 + float(rrf_k) * 72.0 \
				+ (26.0 if rrf_side > 0.0 else 0.0)
			c.draw_rect(Rect2(rrf_tx - 6, rrf_ty - 22, 12, 26),
				Color(0.42, 0.28, 0.16))
			for rrf_tier in 3:
				var rrf_tw: float = 34.0 - float(rrf_tier) * 8.0
				var rrf_tyy: float = rrf_ty - 10.0 - float(rrf_tier) * 20.0
				c.draw_polygon(PackedVector2Array([
					Vector2(rrf_tx - rrf_tw, rrf_tyy),
					Vector2(rrf_tx + rrf_tw, rrf_tyy),
					Vector2(rrf_tx, rrf_tyy - 34.0)]),
					PackedColorArray([Color(0.16, 0.50, 0.30) \
						if rrf_tier % 2 == 0 else Color(0.22, 0.60, 0.35)]))
	# river channel with current streaks and foam caps
	rrect(c, Rect2(center + Vector2(-138, -132), Vector2(276, 264)), 26,
		Color(0.18, 0.58, 0.80), Color(0.55, 0.82, 0.96, 0.55), 2)
	for rrf_k in 12:
		var rrf_sx: float = -112.0 + sin(float(rrf_k) * 2.7) * 92.0
		var rrf_sy: float = -118.0 + float(rrf_k) * 22.0 \
			+ fmod(time_alive * 46.0, 24.0)
		if rrf_sy < 124.0:
			c.draw_line(center + Vector2(rrf_sx, rrf_sy),
				center + Vector2(rrf_sx, rrf_sy + 30.0),
				Color(1, 1, 1, 0.32), 5.0, true)
	for rrf_k in 6:
		var rrf_fx: float = -96.0 + sin(float(rrf_k) * 3.9) * 84.0
		var rrf_fy: float = -104.0 + float(rrf_k) * 42.0
		c.draw_arc(center + Vector2(rrf_fx, rrf_fy), 16.0,
			PI * 1.08, PI * 1.92, 12, Color(1, 1, 1, 0.55), 5.0, true)
	# whirlpool top-left: dark disc, spiral arms, foam rim
	var rrf_pool: Vector2 = center + Vector2(-72, -70)
	c.draw_circle(rrf_pool, 54.0, Color(0.10, 0.42, 0.68, 0.95))
	c.draw_circle(rrf_pool, 42.0, Color(0.08, 0.36, 0.62))
	c.draw_arc(rrf_pool, 54.0, 0, TAU, 40, Color(1, 1, 1, 0.65), 6.0, true)
	for rrf_arm in 3:
		var rrf_pts := PackedVector2Array()
		for rrf_k in 13:
			var rrf_t: float = float(rrf_k) / 12.0
			var rrf_ang: float = float(rrf_arm) * TAU / 3.0 \
				+ time_alive * 2.4 + rrf_t * 3.6
			var rrf_rad: float = lerpf(50.0, 9.0, rrf_t)
			rrf_pts.append(rrf_pool + Vector2(cos(rrf_ang),
				sin(rrf_ang) * 0.92) * rrf_rad)
		c.draw_polyline(rrf_pts, Color(0.75, 0.92, 1.0, 0.85), 6.5, true)
	c.draw_circle(rrf_pool, 10.0, Color(0.04, 0.22, 0.44))
	c.draw_arc(rrf_pool, 10.0, 0, TAU, 20, Color(0.75, 0.92, 1.0, 0.8), 4.0, true)
	for rrf_k in 7:
		var rrf_ang2: float = time_alive * 2.9 + float(rrf_k) * TAU / 7.0
		c.draw_circle(rrf_pool + Vector2(cos(rrf_ang2),
			sin(rrf_ang2) * 0.92) * 47.0, 5.5, Color(1, 1, 1, 0.88))
	# rocks with foam collars
	var rrf_rocks: Array = [[88.0, -82.0, 0.92], [-98.0, 74.0, 0.85],
		[102.0, 96.0, 0.92]]
	for rrf_ri in 3:
		var rrf_rd: Array = rrf_rocks[rrf_ri]
		var rrf_rp: Vector2 = center + Vector2(float(rrf_rd[0]),
			float(rrf_rd[1]))
		var rrf_rs: float = float(rrf_rd[2])
		c.draw_arc(rrf_rp + Vector2(0, 24) * rrf_rs, 50.0 * rrf_rs,
			PI * 1.02, PI * 1.98, 20, Color(1, 1, 1, 0.70), 6.0, true)
		var rrf_rpts := PackedVector2Array()
		for rrf_k in 9:
			var rrf_ang3: float = float(rrf_k) / 9.0 * TAU
			var rrf_rad2: float = (38.0 + sin(float(rrf_k) * 2.9 \
				+ float(rrf_ri)) * 9.0) * rrf_rs
			rrf_rpts.append(rrf_rp + Vector2(cos(rrf_ang3) * rrf_rad2,
				sin(rrf_ang3) * rrf_rad2 * 0.82 - 8.0 * rrf_rs))
		c.draw_polygon(rrf_rpts, PackedColorArray([Color(0.50, 0.52, 0.56)]))
		var rrf_tpts := PackedVector2Array()
		for rrf_k in 9:
			var rrf_ang4: float = float(rrf_k) / 9.0 * TAU
			var rrf_rad3: float = (28.0 + cos(float(rrf_k) * 2.2) * 7.0) * rrf_rs
			rrf_tpts.append(rrf_rp + Vector2(cos(rrf_ang4) * rrf_rad3,
				sin(rrf_ang4) * rrf_rad3 * 0.72 - 22.0 * rrf_rs))
		c.draw_polygon(rrf_tpts, PackedColorArray([Color(0.66, 0.68, 0.72)]))
		var rrf_mpts := PackedVector2Array()
		for rrf_k in 14:
			var rrf_ang5: float = float(rrf_k) / 14.0 * TAU
			rrf_mpts.append(rrf_rp + Vector2(-10.0 + cos(rrf_ang5) * 15.0,
				-26.0 + sin(rrf_ang5) * 8.0) * rrf_rs)
		c.draw_polygon(rrf_mpts, PackedColorArray([Color(0.36, 0.64, 0.38, 0.9)]))
	# buoy gate across the top of the channel
	for rrf_side in [-1.0, 1.0]:
		var rrf_bp: Vector2 = center + Vector2(rrf_side * 62.0, -88.0) \
			+ Vector2(0, sin(time_alive * 3.4 + rrf_side) * 4.0)
		c.draw_polygon(PackedVector2Array([rrf_bp + Vector2(-21, 16),
			rrf_bp + Vector2(21, 16), rrf_bp + Vector2(11, -26),
			rrf_bp + Vector2(-11, -26)]),
			PackedColorArray([accent() if rrf_side < 0.0 else accent2()]))
		c.draw_rect(Rect2(rrf_bp + Vector2(-16, -7), Vector2(32, 11)),
			Color(1, 1, 1, 0.92))
		c.draw_circle(rrf_bp + Vector2(0, -35), 9.0, Color(1.0, 0.85, 0.35))
	# the raft, tilted into its turn, wake behind
	var rrf_raft: Vector2 = center + Vector2(14, 44) \
		+ Vector2(0, sin(time_alive * 5.2) * 4.0)
	var rrf_ang6: float = 0.30 + sin(time_alive * 1.8) * 0.08
	for rrf_k in 3:
		var rrf_wy: float = rrf_raft.y + 76.0 + float(rrf_k) * 26.0
		c.draw_arc(Vector2(rrf_raft.x, rrf_wy),
			42.0 + float(rrf_k) * 20.0, PI * 1.12, PI * 1.88, 20,
			Color(1, 1, 1, 0.45 - float(rrf_k) * 0.11), 5.0, true)
	for rrf_i in 5:
		var rrf_lx: float = -52.0 + float(rrf_i) * 26.0
		var rrf_lpts := PackedVector2Array()
		for rrf_p in [Vector2(rrf_lx - 12, -66), Vector2(rrf_lx + 12, -66),
				Vector2(rrf_lx + 12, 66), Vector2(rrf_lx - 12, 66)]:
			var rrf_v: Vector2 = rrf_p
			rrf_lpts.append(rrf_raft + rrf_v.rotated(rrf_ang6))
		c.draw_polygon(rrf_lpts, PackedColorArray([
			Color(0.74, 0.55, 0.33) if rrf_i % 2 == 0 \
			else Color(0.66, 0.48, 0.28)]))
		c.draw_circle(rrf_raft + Vector2(rrf_lx, -66).rotated(rrf_ang6),
			11.0, Color(0.86, 0.70, 0.48))
	for rrf_ly in [-44.0, 0.0, 44.0]:
		c.draw_line(rrf_raft + Vector2(-62, rrf_ly).rotated(rrf_ang6),
			rrf_raft + Vector2(62, rrf_ly).rotated(rrf_ang6),
			Color(0.48, 0.34, 0.20), 9.0, true)
	# bow flag
	var rrf_fb: Vector2 = rrf_raft + Vector2(0, -62).rotated(rrf_ang6)
	var rrf_ft: Vector2 = rrf_raft + Vector2(0, -114).rotated(rrf_ang6)
	c.draw_line(rrf_fb, rrf_ft, Color(0.45, 0.32, 0.18), 6.0, true)
	var rrf_wave: float = sin(time_alive * 8.0) * 6.0
	c.draw_polygon(PackedVector2Array([rrf_ft,
		rrf_raft + Vector2(40, -100 + rrf_wave).rotated(rrf_ang6),
		rrf_raft + Vector2(0, -86).rotated(rrf_ang6)]),
		PackedColorArray([accent()]))
	# rafter in life vest + helmet, paddle dipped on the right
	var rrf_torso := PackedVector2Array()
	for rrf_k in 20:
		var rrf_a: float = float(rrf_k) / 20.0 * TAU
		rrf_torso.append(rrf_raft + Vector2(cos(rrf_a) * 29.0,
			4.0 + sin(rrf_a) * 33.0).rotated(rrf_ang6))
	c.draw_polygon(rrf_torso, PackedColorArray([Color(0.96, 0.52, 0.16)]))
	c.draw_line(rrf_raft + Vector2(0, -24).rotated(rrf_ang6),
		rrf_raft + Vector2(0, 34).rotated(rrf_ang6),
		Color(0.98, 0.82, 0.30), 9.0, true)
	var rrf_dip: float = 0.5 + 0.5 * sin(time_alive * 4.6)
	var rrf_grip: Vector2 = rrf_raft + Vector2(26, -14).rotated(rrf_ang6)
	var rrf_blade: Vector2 = rrf_raft + Vector2(70.0 + rrf_dip * 12.0,
		14.0 + rrf_dip * 34.0).rotated(rrf_ang6)
	var rrf_top: Vector2 = rrf_raft + Vector2(-18, -30).rotated(rrf_ang6)
	c.draw_line(rrf_top, rrf_blade, Color(0.55, 0.40, 0.24), 8.0, true)
	var rrf_bpts := PackedVector2Array()
	for rrf_p in [Vector2(-11, -20), Vector2(11, -20), Vector2(8, 22),
			Vector2(-8, 22)]:
		var rrf_v2: Vector2 = rrf_p
		rrf_bpts.append(rrf_blade + rrf_v2.rotated(rrf_ang6 + 0.35))
	c.draw_polygon(rrf_bpts, PackedColorArray([accent2()]))
	c.draw_line(rrf_raft + Vector2(22, -10).rotated(rrf_ang6), rrf_grip,
		Color(0.96, 0.76, 0.58), 13.0, true)
	c.draw_circle(rrf_grip, 9.0, Color(0.96, 0.76, 0.58))
	c.draw_line(rrf_raft + Vector2(-22, -10).rotated(rrf_ang6), rrf_top,
		Color(0.96, 0.76, 0.58), 13.0, true)
	c.draw_circle(rrf_top, 9.0, Color(0.96, 0.76, 0.58))
	var rrf_head: Vector2 = rrf_raft + Vector2(0, -34).rotated(rrf_ang6)
	c.draw_circle(rrf_head, 23.0, Color(0.96, 0.76, 0.58))
	c.draw_arc(rrf_head, 23.0, rrf_ang6 + PI * 0.92,
		rrf_ang6 + PI * 2.08, 20, Color(0.92, 0.30, 0.28), 16.0, true)
	c.draw_circle(rrf_head + Vector2(-9, -1).rotated(rrf_ang6), 4.0,
		Color(0.12, 0.10, 0.14))
	c.draw_circle(rrf_head + Vector2(9, -1).rotated(rrf_ang6), 4.0,
		Color(0.12, 0.10, 0.14))
	c.draw_arc(rrf_head + Vector2(0, 5).rotated(rrf_ang6), 9.0,
		rrf_ang6 + 0.25 * PI, rrf_ang6 + 0.75 * PI, 12,
		Color(0.55, 0.32, 0.20), 4.0, true)
	# dizzy stars from the last whirlpool
	for rrf_k in 3:
		var rrf_sa: float = time_alive * 7.0 + float(rrf_k) * TAU / 3.0
		var rrf_sp: Vector2 = rrf_head + Vector2(cos(rrf_sa) * 38.0,
			-32.0 + sin(rrf_sa) * 10.0)
		c.draw_polygon(star_points(rrf_sp, 10.0, 4.5),
			PackedColorArray([Color(1.0, 0.85, 0.35)]))
