# Honeycomb Brick Hive — brick breaker in a bee hive. Hexagonal honey
# bricks drip falling honey: a drip that coats the paddle makes it sticky
# and slow, a drip that hits the ball slows the ball. Clearing every brick
# of the marked comb ring releases bonus bees that chip other bricks.
extends "res://scripts/core.gd"

const COLS := 7
const HEX_R := 40.0
const BALL_R := 15.0
var bricks: Array = []   # {c:Vector2, col_i,row, hp,maxhp, kind, alive, ring, colr}
var ball_p := Vector2.ZERO
var ball_v := Vector2.ZERO
var paddle_x: float = 0.0
var paddle_target: float = 0.0
var paddle_w: float = 172.0
var lives: int = 3
var drips: Array = []    # {p:Vector2, wob:float}
var bees: Array = []     # {p:Vector2, target:int, t:float}
var bee_timer: float = 0.0
var sticky_timer: float = 0.0
var slow_timer: float = 0.0
var serve_wait: float = 0.0
var ring_total: int = 0
var ring_left: int = 0
var splats: Array = []   # {p:Vector2, t:float}
var wax_cols: Array[Color] = [Color(1.0, 0.72, 0.20), Color(0.98, 0.60, 0.16),
	Color(1.0, 0.82, 0.32), Color(0.94, 0.52, 0.14), Color(1.0, 0.66, 0.28)]

func game_config() -> Dictionary:
	return {
		"title": "Honeycomb Brick Hive",
		"subtitle": "Break the comb. Dodge the honey.",
		"howto": "Drag to move the paddle and bounce the ball into the hexagonal comb.\n\nHONEY bricks drip when hit. A falling drip that coats your paddle makes it sticky and slow for a few seconds; a drip that lands on the ball slows the ball down. Dodge the drips — or use a slow ball to line up a careful shot.\n\nThe bricks outlined in green form a comb ring: clear every ring brick and bonus bees pour out, chipping away at other bricks for you. Waxy bricks take two hits. Clear the whole comb to finish the level.\n\nHigher levels: more rows, faster ball, more honey.",
		"hint": "Drag paddle — dodge honey drips!",
		"motif": "honeycomb",
		"has_levels": true,
		"bg_top": Color(0.200, 0.122, 0.031), "bg_bot": Color(0.361, 0.227, 0.063),
		"accent": Color(1.0, 0.722, 0.110), "accent2": Color(0.561, 0.820, 0.310),
		"panel": Color(0.239, 0.145, 0.039, 0.94),
	}

func _paddle_y() -> float:
	return H() - 165.0

func _hex_center(col_i: int, row: int) -> Vector2:
	# centred on W() so the comb stays under the ball at any aspect
	var x: float = W() / 2.0 - 246.0 + float(col_i) * 82.0 + (41.0 if row % 2 == 1 else 0.0)
	var y: float = 252.0 + float(row) * 64.0
	return Vector2(x, y)

func _hex_points(ctr: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var a: float = float(i) * TAU / 6.0
		pts.append(ctr + Vector2(cos(a), sin(a)) * r)
	return pts

func reset_game() -> void:
	lives = 3
	paddle_x = W() / 2.0
	paddle_target = paddle_x
	drips.clear()
	bees.clear()
	splats.clear()
	bee_timer = 0.0
	sticky_timer = 0.0
	slow_timer = 0.0
	_build_level()
	_serve()

func _build_level() -> void:
	bricks.clear()
	var rows: int = mini(6 + (level - 1) / 2, 8)
	var r := RandomNumberGenerator.new()
	r.seed = 6600 + level * 131
	var pattern: int = (level - 1) % 4
	for row in rows:
		for col_i in COLS:
			if row % 2 == 1 and col_i == COLS - 1:
				continue  # offset row would spill off the right wall
			var include: bool = true
			match pattern:
				0: include = true
				1: include = not (row == 2 and (col_i == 2 or col_i == 4))
				2: include = (row + col_i) % 5 != 0 or row < 2
				3: include = not (col_i == 3 and row > 1 and row < rows - 1)
			if not include:
				continue
			var roll: float = r.randf()
			var kind: String = "wax"
			var hp: int = 1
			if roll < 0.34 + float(mini(level, 6)) * 0.015:
				kind = "honey"
			elif roll > 0.86:
				kind = "sturdy"
				hp = 2
			bricks.append({
				"c": _hex_center(col_i, row), "col_i": col_i, "row": row,
				"hp": hp, "maxhp": hp, "kind": kind, "alive": true, "ring": false,
				"colr": wax_cols[(row + col_i) % wax_cols.size()],
			})
	_mark_ring()

func _neighbours(col_i: int, row: int) -> Array:
	# hex neighbours for offset rows (odd rows shifted right)
	if row % 2 == 0:
		return [[col_i - 1, row], [col_i + 1, row], [col_i - 1, row - 1],
			[col_i, row - 1], [col_i - 1, row + 1], [col_i, row + 1]]
	return [[col_i - 1, row], [col_i + 1, row], [col_i, row - 1],
		[col_i + 1, row - 1], [col_i, row + 1], [col_i + 1, row + 1]]

func _brick_at(col_i: int, row: int) -> int:
	for i in bricks.size():
		if int(bricks[i]["col_i"]) == col_i and int(bricks[i]["row"]) == row and bool(bricks[i]["alive"]):
			return i
	return -1

func _mark_ring() -> void:
	for br in bricks:
		br["ring"] = false
	ring_total = 0
	ring_left = 0
	# prefer a low, central ring so it is reachable early; require 5+ live neighbours
	var best: Array = []
	var best_score: float = -1e9
	for br in bricks:
		if not bool(br["alive"]):
			continue
		var ci: int = int(br["col_i"])
		var rw: int = int(br["row"])
		var idxs: Array = []
		for nb in _neighbours(ci, rw):
			var bi: int = _brick_at(int(nb[0]), int(nb[1]))
			if bi >= 0:
				idxs.append(bi)
		if idxs.size() < 5:
			continue
		var ctr: Vector2 = br["c"]
		var sc: float = ctr.y - absf(ctr.x - W() / 2.0) * 0.8 + float(idxs.size()) * 30.0
		if sc > best_score:
			best_score = sc
			best = idxs
	for bi in best:
		bricks[int(bi)]["ring"] = true
	ring_total = best.size()
	ring_left = best.size()

func _serve() -> void:
	ball_p = Vector2(paddle_x, _paddle_y() - 28.0)
	var ang: float = rng.randf_range(-0.42, 0.42)
	ball_v = Vector2(sin(ang), -cos(ang)) * _ball_speed()
	serve_wait = 0.45
	drips.clear()

func _ball_speed() -> float:
	var base: float = minf(880.0, 645.0 + float(level) * 22.0)
	return base * (0.62 if slow_timer > 0.0 else 1.0)

func press(pos: Vector2) -> void:
	paddle_target = clampf(pos.x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)

func drag(pos: Vector2, _rel: Vector2) -> void:
	paddle_target = clampf(pos.x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)

func tick_game(delta: float) -> void:
	sticky_timer = maxf(0.0, sticky_timer - delta)
	slow_timer = maxf(0.0, slow_timer - delta)
	# paddle chases the finger; honey coating makes it crawl
	var max_step: float = (720.0 if sticky_timer > 0.0 else 2600.0) * delta
	paddle_x += clampf(paddle_target - paddle_x, -max_step, max_step)
	paddle_x = clampf(paddle_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)
	_update_drips(delta)
	_update_bees(delta)
	var si: int = splats.size() - 1
	while si >= 0:
		splats[si]["t"] = float(splats[si]["t"]) + delta
		if float(splats[si]["t"]) > 1.6:
			splats.remove_at(si)
		si -= 1
	if serve_wait > 0.0:
		serve_wait -= delta
		ball_p = Vector2(paddle_x, _paddle_y() - 28.0)
		return
	var steps: int = 4
	var sub: float = delta / float(steps)
	for s in steps:
		_move_ball(sub)
		if state != ST_PLAYING:
			return

func _move_ball(delta: float) -> void:
	ball_v = ball_v.normalized() * _ball_speed()
	ball_p += ball_v * delta
	if ball_p.x < BALL_R + 10.0:
		ball_p.x = BALL_R + 10.0
		ball_v.x = absf(ball_v.x)
		sfx("bounce", 0.9)
	if ball_p.x > W() - BALL_R - 10.0:
		ball_p.x = W() - BALL_R - 10.0
		ball_v.x = -absf(ball_v.x)
		sfx("bounce", 0.9)
	if ball_p.y < 150.0 + BALL_R:
		ball_p.y = 150.0 + BALL_R
		ball_v.y = absf(ball_v.y)
		sfx("bounce", 0.9)
	# paddle
	var py: float = _paddle_y()
	if ball_v.y > 0.0 and ball_p.y + BALL_R >= py and ball_p.y - BALL_R <= py + 26.0 \
			and absf(ball_p.x - paddle_x) <= paddle_w / 2.0 + BALL_R:
		var rel: float = clampf((ball_p.x - paddle_x) / (paddle_w / 2.0), -1.0, 1.0)
		var ang: float = -PI / 2.0 + rel * 1.02
		ball_v = Vector2(cos(ang), sin(ang)) * _ball_speed()
		ball_p.y = py - BALL_R - 1.0
		sfx("bounce", 1.1)
		burst(ball_p, accent(), 5, 150.0)
	# hex bricks: circle-vs-circle around each hex centre, reflect on normal
	for i in bricks.size():
		var br: Dictionary = bricks[i]
		if not bool(br["alive"]):
			continue
		var ctr: Vector2 = br["c"]
		var reach: float = HEX_R * 0.88 + BALL_R
		var dist: float = ball_p.distance_to(ctr)
		if dist < reach and dist > 0.001:
			var normal: Vector2 = (ball_p - ctr) / dist
			ball_p = ctr + normal * (reach + 1.0)
			if ball_v.dot(normal) < 0.0:
				ball_v = ball_v.bounce(normal)
			_keep_vertical()
			_hit_brick(i, false)
			break
	if ball_p.y > H() + 30.0:
		lives -= 1
		sfx("fail")
		buzz(70)
		do_shake(9.0)
		if lives <= 0:
			game_over(false, "The last ball rolled out of the hive.")
			return
		popup(Vector2(W() / 2, _paddle_y() - 110), "BALL LOST", Color(1, 0.60, 0.55))
		_serve()

func _keep_vertical() -> void:
	# never let the ball settle into a flat sideways loop
	var sp: float = _ball_speed()
	if absf(ball_v.y) < sp * 0.34:
		var sy: float = -1.0 if ball_v.y <= 0.0 else 1.0
		var sx: float = -1.0 if ball_v.x < 0.0 else 1.0
		ball_v = Vector2(sx * sp * 0.94, sy * sp * 0.34).normalized() * sp

func _hit_brick(i: int, by_bee: bool) -> void:
	var br: Dictionary = bricks[i]
	if not bool(br["alive"]):
		return
	br["hp"] = int(br["hp"]) - 1
	var ctr: Vector2 = br["c"]
	var kind: String = str(br["kind"])
	if kind == "honey" and drips.size() < 7:
		drips.append({"p": ctr + Vector2(rng.randf_range(-12.0, 12.0), HEX_R * 0.7),
			"wob": rng.randf() * TAU})
	if int(br["hp"]) <= 0:
		br["alive"] = false
		var pts: int = 70 if kind == "honey" else (90 if kind == "sturdy" else 50)
		if by_bee:
			pts = 40
		add_score(pts, ctr + Vector2(0, -30), accent())
		burst(ctr, br["colr"], 16, 280.0)
		sfx("pop", rng.randf_range(0.95, 1.2))
		if bool(br["ring"]):
			br["ring"] = false
			ring_left = maxi(0, ring_left - 1)
			if ring_left <= 0 and ring_total > 0:
				_release_bees(ctr)
		if _all_cleared():
			add_score(lives * 200, Vector2(W() / 2, 700), accent())
			game_over(true, "Comb %d cleared with %d lives to spare." % [level, lives])
	else:
		add_score(15, ctr + Vector2(0, -30), Color(1, 1, 1, 0.85))
		sfx("hit", 1.25)
		burst(ctr, br["colr"], 6, 180.0)

func _all_cleared() -> bool:
	for br in bricks:
		if bool(br["alive"]):
			return false
	return true

func _release_bees(at: Vector2) -> void:
	add_score(300, Vector2(W() / 2, 760), accent())
	popup(Vector2(W() / 2, 820), "BEES RELEASED!", Color(1.0, 0.88, 0.40))
	burst(at, accent(), 30, 340.0)
	sfx("success")
	buzz(50)
	bee_timer = 6.5
	for k in 3:
		bees.append({"p": at + Vector2(rng.randf_range(-40.0, 40.0), rng.randf_range(-20.0, 20.0)),
			"target": -1, "t": rng.randf_range(0.0, 0.5)})
	_mark_ring()

func _update_bees(delta: float) -> void:
	if bee_timer > 0.0:
		bee_timer -= delta
		if bee_timer <= 0.0:
			bees.clear()
			return
	var i: int = bees.size() - 1
	while i >= 0:
		var bee: Dictionary = bees[i]
		var bp: Vector2 = bee["p"]
		var tgt: int = int(bee["target"])
		if tgt < 0 or tgt >= bricks.size() or not bool(bricks[tgt]["alive"]):
			tgt = _random_brick()
			bee["target"] = tgt
		if tgt < 0:
			bees.remove_at(i)
			i -= 1
			continue
		var ctr: Vector2 = bricks[tgt]["c"]
		var to: Vector2 = ctr - bp
		var dist: float = to.length()
		if dist < 30.0:
			bee["t"] = float(bee["t"]) + delta
			bp += Vector2(sin(time_alive * 22.0 + float(i) * 2.0) * 60.0, -26.0) * delta
			if float(bee["t"]) >= 0.85:
				bee["t"] = 0.0
				bee["target"] = -1
				_hit_brick(tgt, true)
				if state != ST_PLAYING:
					return
		else:
			bp += to / dist * 430.0 * delta
			bp.y += sin(time_alive * 18.0 + float(i) * 2.4) * 26.0 * delta
		bee["p"] = bp
		i -= 1

func _random_brick() -> int:
	var alive: Array = []
	for i in bricks.size():
		if bool(bricks[i]["alive"]):
			alive.append(i)
	if alive.is_empty():
		return -1
	return int(alive[rng.randi_range(0, alive.size() - 1)])

func _update_drips(delta: float) -> void:
	var i: int = drips.size() - 1
	while i >= 0:
		var d: Dictionary = drips[i]
		var p: Vector2 = d["p"]
		p.y += 305.0 * delta
		p.x += sin(time_alive * 3.2 + float(d["wob"])) * 14.0 * delta
		d["p"] = p
		var py: float = _paddle_y()
		if serve_wait <= 0.0 and p.distance_to(ball_p) < 30.0:
			slow_timer = 3.0
			popup(Vector2(clampf(p.x, 150.0, W() - 150.0), maxf(p.y - 44.0, 190.0)),
				"HONEY SLOW!", accent())
			burst(p, accent(), 12, 200.0)
			sfx("merge", 0.8)
			drips.remove_at(i)
		elif p.y > py - 8.0 and p.y < py + 34.0 and absf(p.x - paddle_x) < paddle_w / 2.0 + 14.0:
			sticky_timer = 4.0
			popup(Vector2(clampf(p.x, 160.0, W() - 160.0), py - 64.0),
				"STICKY PADDLE!", accent())
			burst(p, accent(), 12, 200.0)
			sfx("merge", 0.65)
			buzz(30)
			drips.remove_at(i)
		elif p.y > H() - 56.0:
			splats.append({"p": Vector2(p.x, H() - 52.0), "t": 0.0})
			drips.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Lv%d  ♥%d  Ring %d" % [level, lives, ring_left]

func draw_game(c: Control) -> void:
	# info strip under the HUD
	rrect(c, Rect2(W() / 2 - 300, 98, 600, 44), 22, panel_col(), Color(1, 1, 1, 0.22), 2)
	var info: String = "Comb ring left: %d" % ring_left
	if sticky_timer > 0.0:
		info = "STICKY PADDLE %.0fs" % ceil(sticky_timer)
	elif slow_timer > 0.0:
		info = "HONEY SLOW %.0fs" % ceil(slow_timer)
	elif bee_timer > 0.0:
		info = "BEES AT WORK %.0fs" % ceil(bee_timer)
	dtext(c, info, Vector2(W() / 2, 120), 27, Color.WHITE)
	# faint background comb
	for row in 9:
		for col_i in 8:
			var ctr := Vector2(40.0 + float(col_i) * 92.0 + (46.0 if row % 2 == 1 else 0.0),
				210.0 + float(row) * 118.0)
			c.draw_polyline(_hex_points(ctr, 52.0) + PackedVector2Array([_hex_points(ctr, 52.0)[0]]),
				Color(1.0, 0.78, 0.30, 0.07), 3.0, true)
	# splats on the floor
	for s in splats:
		var sp: Vector2 = s["p"]
		var a: float = clampf(0.55 - float(s["t"]) * 0.3, 0.0, 0.55)
		c.draw_circle(sp, 30.0, Color(1.0, 0.70, 0.16, a))
		c.draw_circle(sp + Vector2(22, 4), 16.0, Color(1.0, 0.70, 0.16, a))
	# bricks
	for br in bricks:
		if not bool(br["alive"]):
			continue
		var ctr: Vector2 = br["c"]
		var kind: String = str(br["kind"])
		var colr: Color = br["colr"]
		if kind == "sturdy":
			colr = Color(0.72, 0.46, 0.20)
		var dmg: float = 1.0 - float(br["hp"]) / float(br["maxhp"])
		var pts := _hex_points(ctr, HEX_R - 3.0)
		c.draw_polygon(pts, PackedColorArray([colr.darkened(dmg * 0.35)]))
		var outline := pts + PackedVector2Array([pts[0]])
		if bool(br["ring"]):
			var pulse: float = 0.70 + sin(time_alive * 5.0) * 0.30
			c.draw_polyline(outline, Color(0.35, 1.0, 0.45, pulse), 7.0, true)
			c.draw_polyline(_hex_points(ctr, HEX_R - 9.0) + PackedVector2Array([_hex_points(ctr, HEX_R - 9.0)[0]]),
				Color(1, 1, 1, pulse * 0.8), 2.5, true)
		else:
			c.draw_polyline(outline, Color(0.42, 0.26, 0.06, 0.85), 3.0, true)
		c.draw_polygon(_hex_points(ctr + Vector2(-7, -9), HEX_R * 0.52),
			PackedColorArray([Color(1, 1, 1, 0.22)]))
		if kind == "honey":
			# glossy honey pool + drip nub at the bottom point
			c.draw_circle(ctr + Vector2(0, 4), 17.0, Color(1.0, 0.62, 0.08))
			c.draw_circle(ctr + Vector2(-6, -3), 6.5, Color(1.0, 0.92, 0.55))
			c.draw_circle(ctr + Vector2(0, HEX_R - 8.0), 7.0 + sin(time_alive * 4.0 + ctr.x) * 1.8,
				Color(1.0, 0.66, 0.10))
		elif kind == "sturdy":
			dtext(c, str(int(br["hp"])), ctr, 28, Color(1, 1, 1, 0.95))
		if dmg > 0.0:
			c.draw_line(ctr + Vector2(-20, -16), ctr + Vector2(2, 6), Color(0.25, 0.15, 0.04, 0.7), 3.0, true)
			c.draw_line(ctr + Vector2(2, 6), ctr + Vector2(20, -8), Color(0.25, 0.15, 0.04, 0.7), 3.0, true)
	# falling honey drips
	for d in drips:
		var p: Vector2 = d["p"]
		c.draw_circle(p, 13.0, Color(1.0, 0.68, 0.10))
		c.draw_polygon(PackedVector2Array([p + Vector2(-9, -4), p + Vector2(9, -4),
			p + Vector2(0, -30)]), PackedColorArray([Color(1.0, 0.68, 0.10)]))
		c.draw_circle(p + Vector2(-4, -4), 4.5, Color(1.0, 0.94, 0.60))
	# bees
	for bee in bees:
		var bp: Vector2 = bee["p"]
		var flap: float = sin(time_alive * 40.0) * 5.0
		c.draw_circle(bp + Vector2(-11, -12 - flap), 10.0, Color(1, 1, 1, 0.75))
		c.draw_circle(bp + Vector2(11, -12 + flap), 10.0, Color(1, 1, 1, 0.65))
		c.draw_circle(bp, 16.0, Color(1.0, 0.78, 0.18))
		c.draw_line(bp + Vector2(-5, -14), bp + Vector2(-5, 14), Color(0.22, 0.16, 0.08), 6.0, true)
		c.draw_line(bp + Vector2(6, -13), bp + Vector2(6, 13), Color(0.22, 0.16, 0.08), 6.0, true)
		c.draw_circle(bp + Vector2(15, -3), 8.5, Color(0.25, 0.18, 0.10))
	# paddle (honey-coated while sticky)
	var py: float = _paddle_y()
	var pcol: Color = Color(0.98, 0.66, 0.14) if sticky_timer > 0.0 else Color(0.55, 0.36, 0.18)
	rrect(c, Rect2(paddle_x - paddle_w / 2.0, py, paddle_w, 30), 15, pcol, Color(1, 1, 1, 0.65), 2)
	rrect(c, Rect2(paddle_x - paddle_w / 2.0 + 8, py + 4, paddle_w - 16, 10), 5, Color(1, 1, 1, 0.38))
	if sticky_timer > 0.0:
		for k in 4:
			var dx: float = paddle_x - paddle_w * 0.36 + float(k) * paddle_w * 0.24
			c.draw_circle(Vector2(dx, py + 34.0 + sin(time_alive * 5.0 + float(k)) * 3.0), 8.0,
				Color(1.0, 0.68, 0.10))
	# ball with honey trail while slowed
	var trail_col: Color = Color(1.0, 0.72, 0.16, 0.35) if slow_timer > 0.0 else Color(1, 1, 1, 0.12)
	for t in range(4, 0, -1):
		c.draw_circle(ball_p - ball_v.normalized() * float(t) * 13.0, BALL_R - float(t) * 2.6, trail_col)
	c.draw_circle(ball_p, BALL_R, Color(1.0, 0.88, 0.45) if slow_timer > 0.0 else Color.WHITE)
	c.draw_circle(ball_p + Vector2(-5, -5), 5.5, Color(1.0, 0.72, 0.20))
	if serve_wait > 0.0:
		dtext(c, "Get ready…", Vector2(W() / 2, py - 90), 34, accent())

func selftest_step(_i: int) -> void:
	# bot: predict where the ball crosses the paddle line (wall bounces only),
	# then stand off-centre so the rebound aims at the lowest ring brick
	var py: float = _paddle_y()
	var target_x: float = ball_p.x
	if ball_v.y > 0.0 and serve_wait <= 0.0:
		var t_hit: float = (py - ball_p.y) / ball_v.y
		var raw: float = ball_p.x + ball_v.x * t_hit
		var span: float = W() - 2.0 * (BALL_R + 10.0)
		var rel: float = fmod(raw - (BALL_R + 10.0), span * 2.0)
		if rel < 0.0:
			rel += span * 2.0
		if rel > span:
			rel = span * 2.0 - rel
		target_x = (BALL_R + 10.0) + rel
		# aim the rebound toward the lowest marked ring brick
		var aim_x: float = W() / 2.0
		var lowest: float = -1.0
		for br in bricks:
			if bool(br["alive"]) and bool(br["ring"]):
				var ctr: Vector2 = br["c"]
				if ctr.y > lowest:
					lowest = ctr.y
					aim_x = ctr.x
		var want_rel: float = clampf((aim_x - target_x) / 620.0, -0.72, 0.72)
		target_x -= want_rel * (paddle_w / 2.0)
	else:
		# shadow the ball, dodging any drip about to land on the paddle
		for d in drips:
			var dp: Vector2 = d["p"]
			if dp.y > py - 260.0 and absf(dp.x - target_x) < 110.0:
				target_x += 190.0 if dp.x < W() / 2.0 else -190.0
	drag(Vector2(clampf(target_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0), py),
		Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "honeycomb" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# hex comb cluster with a green ring, honey drip, bees, paddle + ball
	var hc_cells: Array = [[Vector2(0, -58), true], [Vector2(-62, -24), true],
		[Vector2(62, -24), true], [Vector2(0, -24), false],
		[Vector2(-62, 44), true], [Vector2(62, 44), true],
		[Vector2(0, 44), true], [Vector2(-124, 10), false],
		[Vector2(124, 10), false]]
	for hc_spec in hc_cells:
		var hc_ctr: Vector2 = center + (hc_spec[0] as Vector2)
		var hc_ring: bool = bool(hc_spec[1])
		var hc_pts := PackedVector2Array()
		for hc_k in 6:
			var hc_a: float = float(hc_k) * TAU / 6.0
			hc_pts.append(hc_ctr + Vector2(cos(hc_a), sin(hc_a)) * 38.0)
		c.draw_polygon(hc_pts, PackedColorArray([
			Color(1.0, 0.72, 0.20) if hc_ring else Color(0.98, 0.60, 0.16)]))
		c.draw_polyline(hc_pts + PackedVector2Array([hc_pts[0]]),
			Color(0.35, 1.0, 0.45) if hc_ring else Color(0.42, 0.26, 0.06),
			5.0 if hc_ring else 3.0, true)
		c.draw_circle(hc_ctr + Vector2(0, 3), 15.0, Color(1.0, 0.62, 0.08))
		c.draw_circle(hc_ctr + Vector2(-5, -3), 6.0, Color(1.0, 0.92, 0.55))
	# falling honey drip under the comb
	var hc_drip: Vector2 = center + Vector2(-30, 108 + sin(time_alive * 3.0) * 5.0)
	c.draw_circle(hc_drip, 13.0, Color(1.0, 0.68, 0.10))
	c.draw_polygon(PackedVector2Array([hc_drip + Vector2(-9, -4),
		hc_drip + Vector2(9, -4), hc_drip + Vector2(0, -32)]),
		PackedColorArray([Color(1.0, 0.68, 0.10)]))
	c.draw_circle(hc_drip + Vector2(-4, -4), 4.5, Color(1.0, 0.94, 0.60))
	# paddle + ball
	rrect(c, Rect2(center + Vector2(-78, 128), Vector2(156, 26)), 13,
		Color(0.55, 0.36, 0.18), Color(1, 1, 1, 0.65), 2)
	rrect(c, Rect2(center + Vector2(-70, 132), Vector2(140, 9)), 4,
		Color(1, 1, 1, 0.38))
	c.draw_circle(center + Vector2(46, 104), 15.0, Color.WHITE)
	c.draw_circle(center + Vector2(41, 99), 5.5, Color(1.0, 0.72, 0.20))
	# bonus bees looping out of the ring
	for hc_i in 2:
		var hc_ph: float = time_alive * 1.9 + float(hc_i) * 3.1
		var hc_bp: Vector2 = center + Vector2(cos(hc_ph) * 112.0,
			-96.0 + sin(hc_ph * 1.6) * 26.0)
		c.draw_circle(hc_bp + Vector2(-10, -12), 10.0, Color(1, 1, 1, 0.75))
		c.draw_circle(hc_bp + Vector2(10, -12), 10.0, Color(1, 1, 1, 0.65))
		c.draw_circle(hc_bp, 16.0, Color(1.0, 0.78, 0.18))
		c.draw_line(hc_bp + Vector2(-5, -14), hc_bp + Vector2(-5, 14),
			Color(0.22, 0.16, 0.08), 6.0, true)
		c.draw_line(hc_bp + Vector2(6, -13), hc_bp + Vector2(6, 13),
			Color(0.22, 0.16, 0.08), 6.0, true)
		c.draw_circle(hc_bp + Vector2(15, -3), 8.5, Color(0.25, 0.18, 0.10))
	c.draw_polygon(star_points(center + Vector2(118, 96), 15, 7),
		PackedColorArray([accent()]))
