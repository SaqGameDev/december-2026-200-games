# Castle Wall Breaker — brick breaker against a defended castle wall.
# Bricks are castle stones: battlements, tower blocks, a portcullis gate
# and a keep. Archer bricks man the wall — each one telegraphs its aim,
# then looses an arrow at your battering-ram paddle. Dodge the arrows,
# catch shield crests to block a hit, and silence the archers first:
# a hit stuns the ram while the ball is still live.
extends "res://scripts/core.gd"

const COLS := 8
const BALL_R := 15.0
var bricks: Array = []   # {rect:Rect2, col_i,row, hp,maxhp, kind, alive, shoot_cd, aim_t}
var ball_p := Vector2.ZERO
var ball_v := Vector2.ZERO
var paddle_x: float = 0.0
var paddle_target: float = 0.0
var paddle_w: float = 176.0
var lives: int = 3
var arrows: Array = []   # {p:Vector2, v:Vector2}
var crests: Array = []   # falling shield crests {p:Vector2}
var shield: int = 0
var stun_timer: float = 0.0
var serve_wait: float = 0.0
var archers_total: int = 0
var archers_left: int = 0
var archers_bonus_paid: bool = false
var stone_cols: Array[Color] = [Color(0.62, 0.66, 0.74), Color(0.56, 0.60, 0.70),
	Color(0.68, 0.70, 0.78), Color(0.52, 0.56, 0.66)]

func game_config() -> Dictionary:
	return {
		"title": "Castle Wall Breaker",
		"subtitle": "Silence the archers. Breach the wall.",
		"howto": "Drag to move the battering-ram paddle and bounce the iron ball into the castle wall. Break every stone to breach the castle — but you only have four iron balls, so do not let them roll into the moat.\n\nARCHER bricks man the wall. Each archer flashes an aim line, then looses an arrow straight at your ram — dodge it, because a hit stuns the ram for over a second while the ball stays live. Break archer bricks first to stop the volleys, and catch falling shield crests: each crest blocks one arrow. An arrow that strikes the ball shatters for bonus points.\n\nArcher and tower stones take two hits, the portcullis gate and the keep take three. Higher levels: taller walls, more archers, faster volleys.",
		"hint": "Drag ram — dodge archer arrows!",
		"motif": "castlewall",
		"has_levels": true,
		"bg_top": Color(0.078, 0.110, 0.200), "bg_bot": Color(0.173, 0.227, 0.369),
		"accent": Color(1.0, 0.788, 0.235), "accent2": Color(0.902, 0.231, 0.306),
		"panel": Color(0.086, 0.118, 0.220, 0.94),
	}

func _paddle_y() -> float:
	return H() - 165.0

func reset_game() -> void:
	lives = 4
	paddle_x = W() / 2.0
	paddle_target = paddle_x
	arrows.clear()
	crests.clear()
	shield = 0
	stun_timer = 0.0
	archers_bonus_paid = false
	_build_level()
	_serve()

func _brick_rect(col_i: int, row: int) -> Rect2:
	var bw: float = (W() - 64.0) / COLS
	var bh: float = 48.0
	return Rect2(32.0 + float(col_i) * bw + 3.0, 196.0 + float(row) * (bh + 6.0), bw - 6.0, bh)

func _build_level() -> void:
	bricks.clear()
	var rows: int = mini(6 + (level - 1) / 2, 9)
	var r := RandomNumberGenerator.new()
	r.seed = 9200 + level * 211
	var pattern: int = (level - 1) % 4
	var gate_row: int = rows - 1
	for row in rows:
		for col_i in COLS:
			var include: bool = true
			var kind: String = "stone"
			var hp: int = 1
			# battlements: top row is merlons with gaps between them
			if row == 0:
				include = col_i % 2 == 0 or pattern == 2
				kind = "merlon"
			# twin towers down both edges
			elif col_i == 0 or col_i == COLS - 1:
				kind = "tower"
				hp = 2
			# portcullis gate at the foot of the wall
			elif row == gate_row and (col_i == 3 or col_i == 4):
				kind = "gate"
				hp = 3
			# the keep: a hard heart in the middle rows
			elif row >= 2 and row <= 3 and (col_i == 3 or col_i == 4):
				kind = "keep"
				hp = 3
			else:
				match pattern:
					1: include = not (row == 2 and (col_i == 2 or col_i == 5))
					2: include = (row + col_i) % 6 != 0
					3: include = not (col_i == 3 and row > 3 and row < gate_row)
				if r.randf() > 0.86:
					kind = "tower"
					hp = 2
			if not include:
				continue
			bricks.append({
				"rect": _brick_rect(col_i, row), "col_i": col_i, "row": row,
				"hp": hp, "maxhp": hp, "kind": kind, "alive": true,
				"shoot_cd": 0.0, "aim_t": 0.0,
			})
	_place_archers(r)

func _place_archers(r: RandomNumberGenerator) -> void:
	# archers man plain stones in the upper wall so their arrows have room
	var want: int = mini(2 + level, 6)
	var candidates: Array = []
	for i in bricks.size():
		var br: Dictionary = bricks[i]
		if str(br["kind"]) == "stone" and int(br["row"]) <= 3:
			candidates.append(i)
	# seeded pick below for a stable wall per level (Patch 4: removed
	# unseeded shuffle that broke per-level determinism)
	var seeded: Array = []
	var pool: Array = candidates.duplicate()
	while not pool.is_empty():
		var pick: int = r.randi_range(0, pool.size() - 1)
		seeded.append(pool[pick])
		pool.remove_at(pick)
	archers_total = 0
	for k in mini(want, seeded.size()):
		var br: Dictionary = bricks[int(seeded[k])]
		br["kind"] = "archer"
		br["hp"] = 2
		br["maxhp"] = 2
		# staggered first volleys so arrows never arrive as one wall
		br["shoot_cd"] = 2.2 + float(k) * 1.35 + r.randf_range(0.0, 0.8)
		archers_total += 1
	archers_left = archers_total

func _serve() -> void:
	ball_p = Vector2(paddle_x, _paddle_y() - 30.0)
	var ang: float = rng.randf_range(-0.40, 0.40)
	ball_v = Vector2(sin(ang), -cos(ang)) * _ball_speed()
	serve_wait = 0.5
	arrows.clear()

func _ball_speed() -> float:
	return minf(800.0, 640.0 + float(level) * 18.0)

func press(pos: Vector2) -> void:
	paddle_target = clampf(pos.x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)

func drag(pos: Vector2, _rel: Vector2) -> void:
	paddle_target = clampf(pos.x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)

func tick_game(delta: float) -> void:
	stun_timer = maxf(0.0, stun_timer - delta)
	if stun_timer <= 0.0:
		var max_step: float = 2600.0 * delta
		paddle_x += clampf(paddle_target - paddle_x, -max_step, max_step)
		paddle_x = clampf(paddle_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)
	_update_archers(delta)
	_update_arrows(delta)
	_update_crests(delta)
	if state != ST_PLAYING:
		return
	if serve_wait > 0.0:
		serve_wait -= delta
		ball_p = Vector2(paddle_x, _paddle_y() - 30.0)
		return
	var steps: int = 4
	var sub: float = delta / float(steps)
	for s in steps:
		_move_ball(sub)
		if state != ST_PLAYING:
			return

func _update_archers(delta: float) -> void:
	if serve_wait > 0.0:
		return
	for br in bricks:
		if not bool(br["alive"]) or str(br["kind"]) != "archer":
			continue
		if float(br["aim_t"]) > 0.0:
			br["aim_t"] = float(br["aim_t"]) - delta
			if float(br["aim_t"]) <= 0.0:
				_loose_arrow(br)
				br["shoot_cd"] = maxf(3.8, 5.4 - float(level) * 0.28) \
					+ rng.randf_range(0.0, 1.4)
		else:
			br["shoot_cd"] = float(br["shoot_cd"]) - delta
			if float(br["shoot_cd"]) <= 0.0 and arrows.size() < 6:
				br["aim_t"] = 0.85  # telegraph: aim line + glint before loosing
				sfx("tap", 1.9)

func _loose_arrow(br: Dictionary) -> void:
	var rect: Rect2 = br["rect"]
	var from: Vector2 = rect.get_center() + Vector2(0, rect.size.y * 0.5)
	# aim at where the ram is now, leading it a touch if it is moving
	var lead: float = clampf(paddle_target - paddle_x, -90.0, 90.0) * 0.45
	var target := Vector2(paddle_x + lead, _paddle_y() + 14.0)
	var vel: Vector2 = (target - from).normalized() * minf(520.0, 470.0 + float(level) * 12.0)
	arrows.append({"p": from, "v": vel})
	sfx("bounce", 1.7)

func _update_arrows(delta: float) -> void:
	var py: float = _paddle_y()
	var i: int = arrows.size() - 1
	while i >= 0:
		var ar: Dictionary = arrows[i]
		var p: Vector2 = ar["p"]
		var v: Vector2 = ar["v"]
		p += v * delta
		ar["p"] = p
		var dead: bool = false
		# arrow shatters on the iron ball
		if serve_wait <= 0.0 and p.distance_to(ball_p) < BALL_R + 12.0:
			add_score(25, Vector2(clampf(p.x, 120.0, W() - 120.0), maxf(p.y - 44.0, 190.0)),
				accent())
			burst(p, Color(0.95, 0.85, 0.60), 10, 220.0)
			sfx("hit", 1.5)
			dead = true
		# arrow strikes the ram
		elif p.y > py - 6.0 and p.y < py + 40.0 and absf(p.x - paddle_x) < paddle_w / 2.0 + 6.0:
			_arrow_hit_ram(p)
			dead = true
		elif p.y > H() - 40.0 or p.x < -30.0 or p.x > W() + 30.0:
			burst(Vector2(clampf(p.x, 30.0, W() - 30.0), H() - 46.0),
				Color(0.80, 0.70, 0.55), 6, 140.0)
			dead = true
		if dead:
			arrows.remove_at(i)
		i -= 1

func _arrow_hit_ram(at: Vector2) -> void:
	if shield > 0:
		shield -= 1
		popup(Vector2(clampf(paddle_x, 170.0, W() - 170.0), _paddle_y() - 78.0),
			"SHIELD BLOCKS!", Color(0.55, 0.90, 1.0))
		burst(at, Color(0.55, 0.90, 1.0), 16, 260.0)
		sfx("hit", 0.8)
		buzz(25)
	else:
		stun_timer = 1.25
		popup(Vector2(clampf(paddle_x, 150.0, W() - 150.0), _paddle_y() - 78.0),
			"RAM STUNNED!", Color(1.0, 0.55, 0.45))
		burst(at, Color(1.0, 0.60, 0.40), 18, 280.0)
		do_shake(7.0)
		sfx("fail", 1.1)
		buzz(60)

func _update_crests(delta: float) -> void:
	var py: float = _paddle_y()
	var i: int = crests.size() - 1
	while i >= 0:
		var cr: Dictionary = crests[i]
		var p: Vector2 = cr["p"]
		p.y += 300.0 * delta
		p.x += sin(time_alive * 3.0 + p.y * 0.02) * 18.0 * delta
		cr["p"] = p
		if p.y > py - 10.0 and p.y < py + 42.0 and absf(p.x - paddle_x) < paddle_w / 2.0 + 20.0:
			shield = mini(shield + 1, 2)
			popup(Vector2(clampf(paddle_x, 170.0, W() - 170.0), py - 78.0),
				"SHIELD +1", Color(0.55, 0.90, 1.0))
			burst(p, Color(0.55, 0.90, 1.0), 14, 230.0)
			sfx("collect", 1.2)
			crests.remove_at(i)
		elif p.y > H() - 36.0:
			crests.remove_at(i)
		i -= 1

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
	var py: float = _paddle_y()
	if ball_v.y > 0.0 and ball_p.y + BALL_R >= py and ball_p.y - BALL_R <= py + 28.0 \
			and absf(ball_p.x - paddle_x) <= paddle_w / 2.0 + BALL_R:
		var rel: float = clampf((ball_p.x - paddle_x) / (paddle_w / 2.0), -1.0, 1.0)
		var ang: float = -PI / 2.0 + rel * 1.02
		ball_v = Vector2(cos(ang), sin(ang)) * _ball_speed()
		ball_p.y = py - BALL_R - 1.0
		sfx("bounce", 1.1)
		burst(ball_p, accent(), 5, 150.0)
	# castle stones: circle vs rect, reflect on the shallower axis
	for i in bricks.size():
		var br: Dictionary = bricks[i]
		if not bool(br["alive"]):
			continue
		var rect: Rect2 = br["rect"]
		var closest := Vector2(clampf(ball_p.x, rect.position.x, rect.position.x + rect.size.x),
			clampf(ball_p.y, rect.position.y, rect.position.y + rect.size.y))
		var dist: float = ball_p.distance_to(closest)
		if dist < BALL_R:
			var dx: float = minf(ball_p.x - rect.position.x,
				rect.position.x + rect.size.x - ball_p.x)
			var dy: float = minf(ball_p.y - rect.position.y,
				rect.position.y + rect.size.y - ball_p.y)
			if dist > 0.001 and closest != ball_p:
				var normal: Vector2 = (ball_p - closest) / dist
				ball_p = closest + normal * (BALL_R + 1.0)
				if ball_v.dot(normal) < 0.0:
					ball_v = ball_v.bounce(normal)
			elif dx < dy:
				ball_v.x = -ball_v.x
				ball_p.x += signf(ball_v.x) * 3.0
			else:
				ball_v.y = -ball_v.y
				ball_p.y += signf(ball_v.y) * 3.0
			_keep_vertical()
			_hit_brick(i)
			break
	if ball_p.y > H() + 30.0:
		lives -= 1
		sfx("fail")
		buzz(70)
		do_shake(9.0)
		if lives <= 0:
			game_over(false, "The last iron ball rolled into the moat.")
			return
		popup(Vector2(W() / 2, _paddle_y() - 112), "BALL LOST", Color(1.0, 0.60, 0.55))
		stun_timer = 0.0
		_serve()

func _keep_vertical() -> void:
	var sp: float = _ball_speed()
	if absf(ball_v.y) < sp * 0.34:
		var sy: float = -1.0 if ball_v.y <= 0.0 else 1.0
		var sx: float = -1.0 if ball_v.x < 0.0 else 1.0
		ball_v = Vector2(sx * sp * 0.94, sy * sp * 0.34).normalized() * sp

func _hit_brick(i: int) -> void:
	var br: Dictionary = bricks[i]
	if not bool(br["alive"]):
		return
	br["hp"] = int(br["hp"]) - 1
	var rect: Rect2 = br["rect"]
	var ctr: Vector2 = rect.get_center()
	var kind: String = str(br["kind"])
	if int(br["hp"]) <= 0:
		br["alive"] = false
		var pts: int = 50
		match kind:
			"archer": pts = 150
			"gate", "keep": pts = 200
			"tower": pts = 90
			"merlon": pts = 60
		add_score(pts, ctr + Vector2(0, -36), accent() if kind == "archer" else Color.WHITE)
		burst(ctr, Color(0.75, 0.78, 0.86), 16, 280.0)
		sfx("pop", rng.randf_range(0.95, 1.2))
		if kind == "archer":
			archers_left = maxi(0, archers_left - 1)
			burst(ctr, accent2(), 14, 260.0)
			if archers_left <= 0 and not archers_bonus_paid:
				archers_bonus_paid = true
				add_score(300, Vector2(W() / 2, 780), accent())
				popup(Vector2(W() / 2, 848), "ARCHERS SILENCED!", Color(0.60, 1.0, 0.70))
				sfx("success")
				buzz(45)
		# fallen defenders and the gate sometimes drop a shield crest
		if (kind == "archer" or kind == "gate" or kind == "keep") \
				and crests.size() < 2 and rng.randf() < 0.55:
			crests.append({"p": ctr})
		if _all_cleared():
			add_score(lives * 200, Vector2(W() / 2, 780), accent())
			game_over(true, "Castle %d breached with %d lives to spare." % [level, lives])
	else:
		add_score(15, ctr + Vector2(0, -36), Color(1, 1, 1, 0.85))
		sfx("hit", 1.2)
		burst(ctr, Color(0.80, 0.83, 0.90), 6, 180.0)

func _all_cleared() -> bool:
	for br in bricks:
		if bool(br["alive"]):
			return false
	return true

func hud_text() -> String:
	return "Lv%d ♥%d Arch %d" % [level, lives, archers_left]

func draw_game(c: Control) -> void:
	# info strip under the HUD
	rrect(c, Rect2(W() / 2 - 310, 98, 620, 44), 22, panel_col(), Color(1, 1, 1, 0.22), 2)
	var info: String
	if stun_timer > 0.0:
		info = "RAM STUNNED!  %.0fs" % ceil(stun_timer)
	elif archers_left > 0:
		info = "Archers left: %d    Shield: %d" % [archers_left, shield]
	else:
		info = "Wall undefended — breach it!  Shield: %d" % shield
	dtext(c, info, Vector2(W() / 2, 120), 27,
		Color(1.0, 0.62, 0.52) if stun_timer > 0.0 else Color.WHITE)
	_draw_backdrop(c)
	# aim telegraphs under the bricks
	for br in bricks:
		if bool(br["alive"]) and str(br["kind"]) == "archer" and float(br["aim_t"]) > 0.0:
			var rect: Rect2 = br["rect"]
			var from: Vector2 = rect.get_center() + Vector2(0, rect.size.y * 0.5)
			var to := Vector2(paddle_x, _paddle_y() + 14.0)
			var blink: float = 0.35 + 0.45 * absf(sin(time_alive * 14.0))
			var segs: int = 14
			for k in segs:
				if k % 2 == 1:
					continue
				var a: Vector2 = from.lerp(to, float(k) / float(segs))
				var b: Vector2 = from.lerp(to, float(k + 1) / float(segs))
				c.draw_line(a, b, Color(1.0, 0.35, 0.30, blink), 3.5, true)
			c.draw_arc(to, 26.0, 0, TAU, 24, Color(1.0, 0.35, 0.30, blink + 0.2), 3.5, true)
	for br in bricks:
		if bool(br["alive"]):
			_draw_brick(c, br)
	# falling shield crests
	for cr in crests:
		var p: Vector2 = cr["p"]
		_draw_crest(c, p, 24.0)
	# arrows in flight
	for ar in arrows:
		var p: Vector2 = ar["p"]
		var v: Vector2 = ar["v"]
		var dirn: Vector2 = v.normalized()
		var side := Vector2(-dirn.y, dirn.x)
		var tail: Vector2 = p - dirn * 44.0
		c.draw_line(tail, p, Color(0.85, 0.68, 0.42), 5.0, true)
		c.draw_polygon(PackedVector2Array([
			p + dirn * 16.0, p + side * 8.0, p - side * 8.0]),
			PackedColorArray([Color(0.92, 0.94, 0.98)]))
		c.draw_polygon(PackedVector2Array([
			tail, tail - dirn * 12.0 + side * 11.0, tail - dirn * 4.0]),
			PackedColorArray([accent2()]))
		c.draw_polygon(PackedVector2Array([
			tail, tail - dirn * 12.0 - side * 11.0, tail - dirn * 4.0]),
			PackedColorArray([accent2()]))
	_draw_ram(c)
	# iron ball with a short trail
	for t in range(4, 0, -1):
		c.draw_circle(ball_p - ball_v.normalized() * float(t) * 13.0,
			BALL_R - float(t) * 2.6, Color(1, 1, 1, 0.12))
	c.draw_circle(ball_p, BALL_R, Color(0.30, 0.32, 0.40))
	c.draw_arc(ball_p, BALL_R, 0, TAU, 28, Color(0.75, 0.80, 0.90), 3.0, true)
	c.draw_circle(ball_p + Vector2(-5, -5), 5.5, Color(0.95, 0.97, 1.0))
	if serve_wait > 0.0:
		dtext(c, "Ready the ram…", Vector2(W() / 2, _paddle_y() - 92), 34, accent())

func _draw_backdrop(c: Control) -> void:
	# distant keep silhouette, moon and banners behind the wall
	c.draw_circle(Vector2(W() - 96, 212), 42.0, Color(0.95, 0.94, 0.85, 0.85))
	c.draw_circle(Vector2(W() - 112, 200), 36.0, Color(bg_top(), 0.55))
	var sil := Color(0.10, 0.13, 0.26, 0.75)
	rrect(c, Rect2(18, 560, 92, 560), 8, sil)
	rrect(c, Rect2(W() - 110, 520, 92, 600), 8, sil)
	for k in 3:
		rrect(c, Rect2(18 + float(k) * 34.0, 528, 22, 36), 4, sil)
		rrect(c, Rect2(W() - 110 + float(k) * 34.0, 488, 22, 36), 4, sil)
	for k in 3:
		var wy: float = 640.0 + float(k) * 130.0
		var flick: float = 0.55 + 0.35 * sin(time_alive * 3.0 + float(k) * 2.2)
		rrect(c, Rect2(52, wy, 24, 36), 10, Color(1.0, 0.78, 0.35, flick))
		rrect(c, Rect2(W() - 76, wy - 40.0, 24, 36), 10, Color(1.0, 0.78, 0.35, flick))
	# moat strip along the floor
	rrect(c, Rect2(0, H() - 44, W(), 44), 0, Color(0.10, 0.30, 0.48, 0.85))
	for k in 9:
		var mx: float = 40.0 + float(k) * 80.0 + sin(time_alive * 2.4 + float(k)) * 10.0
		c.draw_line(Vector2(mx, H() - 24), Vector2(mx + 42, H() - 24),
			Color(0.55, 0.85, 1.0, 0.5), 4.0, true)

func _draw_brick(c: Control, br: Dictionary) -> void:
	var rect: Rect2 = br["rect"]
	var kind: String = str(br["kind"])
	var ctr: Vector2 = rect.get_center()
	var dmg: float = 1.0 - float(br["hp"]) / float(br["maxhp"])
	var base: Color = stone_cols[(int(br["row"]) + int(br["col_i"])) % stone_cols.size()]
	if kind == "tower":
		base = Color(0.48, 0.52, 0.64)
	elif kind == "keep":
		base = Color(0.55, 0.50, 0.66)
	elif kind == "gate":
		base = Color(0.42, 0.34, 0.28)
	elif kind == "archer":
		base = Color(0.66, 0.60, 0.52)
	rrect(c, rect, 8, base.darkened(dmg * 0.30), Color(0.16, 0.18, 0.28, 0.9), 2)
	# mortar joints + top highlight
	c.draw_line(rect.position + Vector2(6, rect.size.y * 0.52),
		rect.position + Vector2(rect.size.x - 6, rect.size.y * 0.52),
		Color(0.20, 0.22, 0.32, 0.55), 2.5, true)
	var joint_x: float = rect.position.x + rect.size.x * (0.34 if int(br["row"]) % 2 == 0 else 0.66)
	c.draw_line(Vector2(joint_x, rect.position.y + 4), Vector2(joint_x, rect.position.y + rect.size.y * 0.52),
		Color(0.20, 0.22, 0.32, 0.55), 2.5, true)
	c.draw_line(rect.position + Vector2(6, 5), rect.position + Vector2(rect.size.x - 6, 5),
		Color(1, 1, 1, 0.35), 3.0, true)
	match kind:
		"merlon":
			# crenellation teeth on the battlement stone
			for k in 3:
				var tx: float = rect.position.x + 8.0 + float(k) * (rect.size.x - 16.0) / 3.0
				rrect(c, Rect2(tx, rect.position.y - 12, (rect.size.x - 16.0) / 3.0 - 6.0, 14),
					3, base.darkened(dmg * 0.30), Color(0.16, 0.18, 0.28, 0.9), 2)
		"gate":
			# portcullis bars + arch
			for k in 4:
				var bx: float = rect.position.x + 10.0 + float(k) * (rect.size.x - 20.0) / 3.0
				c.draw_line(Vector2(bx, rect.position.y + 6),
					Vector2(bx, rect.position.y + rect.size.y - 6),
					Color(0.78, 0.80, 0.86), 5.0, true)
			c.draw_arc(ctr + Vector2(0, rect.size.y * 0.30), rect.size.x * 0.34,
				PI, TAU, 20, accent(), 4.0, true)
		"keep":
			# banner + crown mark
			c.draw_polygon(PackedVector2Array([
				ctr + Vector2(-13, -16), ctr + Vector2(13, -16), ctr + Vector2(13, 12),
				ctr + Vector2(0, 4), ctr + Vector2(-13, 12)]),
				PackedColorArray([accent2()]))
			c.draw_polygon(star_points(ctr + Vector2(0, -4), 9.0, 4.0),
				PackedColorArray([accent()]))
		"tower":
			# arrow slit
			rrect(c, Rect2(ctr + Vector2(-4, -15), Vector2(8, 30)), 4, Color(0.12, 0.14, 0.22))
		"archer":
			_draw_archer(c, br, ctr)
	if int(br["maxhp"]) > 1 and kind != "archer":
		c.draw_circle(ctr + Vector2(rect.size.x * 0.36, rect.size.y * 0.30),
			15.0, Color(0, 0, 0, 0.58))
		dtext(c, str(int(br["hp"])), ctr + Vector2(rect.size.x * 0.36, rect.size.y * 0.30),
			26, Color(1, 1, 1))
	if dmg > 0.0:
		c.draw_line(rect.position + Vector2(12, 8), ctr + Vector2(-4, 4),
			Color(0.14, 0.15, 0.22, 0.7), 3.0, true)
		c.draw_line(ctr + Vector2(-4, 4), rect.position + Vector2(rect.size.x - 14, rect.size.y - 10),
			Color(0.14, 0.15, 0.22, 0.7), 3.0, true)

func _draw_archer(c: Control, br: Dictionary, ctr: Vector2) -> void:
	var aiming: bool = float(br["aim_t"]) > 0.0
	var lean: float = clampf((paddle_x - ctr.x) / 500.0, -1.0, 1.0) * 7.0
	var body: Vector2 = ctr + Vector2(lean, 4)
	# hood, face, tunic
	c.draw_circle(body + Vector2(0, -13), 12.5, Color(0.25, 0.48, 0.30))
	c.draw_circle(body + Vector2(0, -10), 8.5, Color(1.0, 0.85, 0.68))
	c.draw_arc(body + Vector2(0, -12), 12.5, PI * 0.95, PI * 2.05, 16, Color(0.16, 0.34, 0.20), 5.0, true)
	rrect(c, Rect2(body + Vector2(-11, -3), Vector2(22, 22)), 7, Color(0.30, 0.55, 0.34))
	c.draw_line(body + Vector2(-11, 8), body + Vector2(11, 8), Color(0.45, 0.30, 0.16), 4.0, true)
	# bow held toward the ram; glints while aiming
	var bow_ctr: Vector2 = body + Vector2(16, 2)
	var bow_col: Color = Color(1.0, 0.85, 0.40) if aiming else Color(0.55, 0.38, 0.20)
	c.draw_arc(bow_ctr, 17.0, -1.25, 1.25, 18, bow_col, 4.5, true)
	var tip_a: Vector2 = bow_ctr + Vector2(cos(-1.25), sin(-1.25)) * 17.0
	var tip_b: Vector2 = bow_ctr + Vector2(cos(1.25), sin(1.25)) * 17.0
	c.draw_line(tip_a, tip_b, Color(1, 1, 1, 0.75), 2.0, true)
	if aiming:
		var glint: float = 0.6 + 0.4 * sin(time_alive * 16.0)
		c.draw_polygon(star_points(bow_ctr + Vector2(10, -14), 11.0 * glint, 4.5),
			PackedColorArray([Color(1.0, 0.92, 0.55)]))
		c.draw_circle(ctr + Vector2(-26, -14), 16.0, Color(0, 0, 0, 0.62))
		dtext(c, "!", ctr + Vector2(-26, -14), 30, Color(1.0, 0.62, 0.55))
	# hp pips under the archer
	for k in int(br["maxhp"]):
		var pip: Vector2 = ctr + Vector2(-10.0 + float(k) * 20.0, 20)
		if k < int(br["hp"]):
			c.draw_circle(pip, 5.0, accent2())
		else:
			c.draw_arc(pip, 5.0, 0, TAU, 12, Color(1, 1, 1, 0.45), 2.0, true)

func _draw_crest(c: Control, p: Vector2, s: float) -> void:
	c.draw_circle(p, s * 1.25, Color(0.55, 0.90, 1.0, 0.25))
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-s * 0.8, -s * 0.9), p + Vector2(s * 0.8, -s * 0.9),
		p + Vector2(s * 0.8, s * 0.1), p + Vector2(0, s * 1.05),
		p + Vector2(-s * 0.8, s * 0.1)]),
		PackedColorArray([Color(0.30, 0.62, 0.95)]))
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-s * 0.55, -s * 0.65), p + Vector2(s * 0.55, -s * 0.65),
		p + Vector2(s * 0.55, s * 0.05), p + Vector2(0, s * 0.75),
		p + Vector2(-s * 0.55, s * 0.05)]),
		PackedColorArray([Color(0.85, 0.94, 1.0)]))
	c.draw_polygon(star_points(p + Vector2(0, -s * 0.1), s * 0.42, s * 0.18),
		PackedColorArray([accent()]))

func _draw_ram(c: Control) -> void:
	var py: float = _paddle_y()
	var wobble: float = sin(time_alive * 30.0) * 3.0 if stun_timer > 0.0 else 0.0
	var cx: float = paddle_x + wobble
	# wheels
	for sgn in [-1.0, 1.0]:
		var wheel := Vector2(cx + sgn * paddle_w * 0.34, py + 36)
		c.draw_circle(wheel, 17.0, Color(0.35, 0.24, 0.15))
		c.draw_arc(wheel, 17.0, 0, TAU, 22, Color(0.70, 0.52, 0.32), 4.0, true)
		c.draw_circle(wheel, 5.5, Color(0.85, 0.70, 0.45))
	# timber body with iron bands and a ram head at the centre
	var body_col: Color = Color(0.62, 0.44, 0.26) if stun_timer <= 0.0 else Color(0.50, 0.38, 0.28)
	rrect(c, Rect2(cx - paddle_w / 2.0, py, paddle_w, 32), 14, body_col,
		Color(1, 1, 1, 0.55), 2)
	for k in 5:
		var bx: float = cx - paddle_w / 2.0 + 14.0 + float(k) * (paddle_w - 28.0) / 4.0
		c.draw_line(Vector2(bx, py + 3), Vector2(bx, py + 29), Color(0.30, 0.32, 0.40), 6.0, true)
	rrect(c, Rect2(cx - paddle_w / 2.0 + 8, py + 4, paddle_w - 16, 9), 4, Color(1, 1, 1, 0.35))
	c.draw_circle(Vector2(cx, py + 16), 15.0, Color(0.42, 0.45, 0.55))
	c.draw_arc(Vector2(cx, py + 16), 15.0, 0, TAU, 22, Color(0.85, 0.88, 0.95), 3.0, true)
	# shield charges shown as crests riding on the ram
	for k in shield:
		_draw_crest(c, Vector2(cx - paddle_w * 0.36 + float(k) * 44.0, py - 26), 17.0)
	if stun_timer > 0.0:
		for k in 3:
			var a: float = time_alive * 5.0 + float(k) * TAU / 3.0
			var sp: Vector2 = Vector2(cx, py - 34) + Vector2(cos(a) * 44.0, sin(a) * 12.0)
			c.draw_polygon(star_points(sp, 11.0, 4.5), PackedColorArray([accent()]))

func selftest_step(_i: int) -> void:
	# bot: predict the ball's landing, aim the rebound at the lowest archer
	# (silence them first), and sidestep arrows when the ball is not imminent
	var py: float = _paddle_y()
	var target_x: float = ball_p.x
	var ball_imminent: bool = false
	if ball_v.y > 0.0 and serve_wait <= 0.0:
		var t_hit: float = (py - ball_p.y) / ball_v.y
		ball_imminent = t_hit < 0.55
		var raw: float = ball_p.x + ball_v.x * t_hit
		var span: float = W() - 2.0 * (BALL_R + 10.0)
		var rel: float = fmod(raw - (BALL_R + 10.0), span * 2.0)
		if rel < 0.0:
			rel += span * 2.0
		if rel > span:
			rel = span * 2.0 - rel
		target_x = (BALL_R + 10.0) + rel
		# aim at the lowest archer brick, else the lowest brick of any kind
		var aim_x: float = W() / 2.0
		var lowest: float = -1.0
		for pass_kind in ["archer", "any"]:
			lowest = -1.0
			for br in bricks:
				if not bool(br["alive"]):
					continue
				if pass_kind == "archer" and str(br["kind"]) != "archer":
					continue
				var rect: Rect2 = br["rect"]
				if rect.get_center().y > lowest:
					lowest = rect.get_center().y
					aim_x = rect.get_center().x
			if lowest > 0.0:
				break
		var want_rel: float = clampf((aim_x - target_x) / 620.0, -0.72, 0.72)
		target_x -= want_rel * (paddle_w / 2.0)
	# dodge: an arrow about to land on the ram wins over shadowing the ball
	if not ball_imminent:
		for ar in arrows:
			var ap: Vector2 = ar["p"]
			var av: Vector2 = ar["v"]
			if av.y <= 0.0:
				continue
			var t_land: float = (py - ap.y) / av.y
			if t_land < 0.0 or t_land > 0.85:
				continue
			var land_x: float = ap.x + av.x * t_land
			if absf(land_x - target_x) < paddle_w * 0.62:
				target_x = land_x + (paddle_w * 0.95 if land_x < W() / 2.0 else -paddle_w * 0.95)
	drag(Vector2(clampf(target_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0), py),
		Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "castlewall" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# defended castle wall: towers, archer loosing at the ram below
	var cw_moon := center + Vector2(128, -118)
	c.draw_circle(cw_moon, 30.0, Color(0.95, 0.94, 0.85, 0.9))
	c.draw_circle(cw_moon + Vector2(-13, -8), 25.0, Color(bg_top(), 0.85))
	for cw_st in 6:
		var cw_sp := center + Vector2(-150.0 + float(cw_st) * 46.0,
			-128.0 + float(cw_st % 3) * 22.0)
		c.draw_polygon(star_points(cw_sp, 7.0, 3.0),
			PackedColorArray([Color(1, 1, 1, 0.75)]))
	# twin towers with cone roofs and pennants
	for cw_side in [-1.0, 1.0]:
		var cw_tx: float = center.x + cw_side * 126.0
		rrect(c, Rect2(cw_tx - 34, center.y - 58, 68, 196), 8,
			Color(0.48, 0.52, 0.64), Color(0.16, 0.18, 0.28), 3)
		for cw_row in 4:
			var cw_ry: float = center.y - 18.0 + float(cw_row) * 44.0
			c.draw_line(Vector2(cw_tx - 30, cw_ry), Vector2(cw_tx + 30, cw_ry),
				Color(0.20, 0.22, 0.32, 0.6), 3.0, true)
		rrect(c, Rect2(cw_tx - 5, center.y - 34, 10, 34), 5,
			Color(0.12, 0.14, 0.22))
		rrect(c, Rect2(cw_tx - 13, center.y + 52, 26, 38), 12,
			Color(1.0, 0.78, 0.35, 0.55 + 0.35 * sin(time_alive * 3.0 + cw_side)))
		c.draw_polygon(PackedVector2Array([
			Vector2(cw_tx - 44, center.y - 56), Vector2(cw_tx, center.y - 122),
			Vector2(cw_tx + 44, center.y - 56)]),
			PackedColorArray([Color(0.78, 0.24, 0.30)]))
		c.draw_line(Vector2(cw_tx, center.y - 122), Vector2(cw_tx, center.y - 152),
			Color(0.85, 0.88, 0.92), 4.0, true)
		var cw_wave: float = sin(time_alive * 6.0 + cw_side * 2.0) * 5.0
		c.draw_polygon(PackedVector2Array([
			Vector2(cw_tx, center.y - 152),
			Vector2(cw_tx + cw_side * 34.0, center.y - 144 + cw_wave),
			Vector2(cw_tx, center.y - 134)]),
			PackedColorArray([accent()]))
	# main wall: three courses of castle stones
	var cw_stone_cols: Array = [Color(0.62, 0.66, 0.74), Color(0.56, 0.60, 0.70),
		Color(0.68, 0.70, 0.78), Color(0.52, 0.56, 0.66)]
	for cw_row2 in 3:
		for cw_col in 4:
			var cw_rect := Rect2(center + Vector2(-96.0 + float(cw_col) * 48.0,
				-64.0 + float(cw_row2) * 52.0), Vector2(44, 48))
			var cw_base: Color = cw_stone_cols[(cw_row2 + cw_col) % 4]
			rrect(c, cw_rect, 7, cw_base, Color(0.16, 0.18, 0.28, 0.9), 2)
			c.draw_line(cw_rect.position + Vector2(5, 24),
				cw_rect.position + Vector2(39, 24),
				Color(0.20, 0.22, 0.32, 0.55), 2.5, true)
			c.draw_line(cw_rect.position + Vector2(5, 5),
				cw_rect.position + Vector2(39, 5), Color(1, 1, 1, 0.35), 3.0, true)
	# battlements along the wall top
	for cw_mer in 4:
		var cw_mx: float = center.x - 96.0 + float(cw_mer) * 48.0
		rrect(c, Rect2(cw_mx + 4, center.y - 88, 36, 26), 5,
			Color(0.62, 0.66, 0.74), Color(0.16, 0.18, 0.28, 0.9), 2)
	# portcullis gate at the foot of the wall
	var cw_gate := Rect2(center + Vector2(-42, 44), Vector2(84, 94))
	rrect(c, cw_gate, 10, Color(0.42, 0.34, 0.28), Color(0.16, 0.18, 0.28), 3)
	for cw_bar in 4:
		var cw_bx: float = cw_gate.position.x + 14.0 + float(cw_bar) * 19.0
		c.draw_line(Vector2(cw_bx, cw_gate.position.y + 8),
			Vector2(cw_bx, cw_gate.position.y + 86),
			Color(0.78, 0.80, 0.86), 6.0, true)
	c.draw_arc(center + Vector2(0, 96), 34.0, PI, TAU, 24, accent(), 5.0, true)
	# banner with a gold star over the gate
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-17, -8), center + Vector2(17, -8),
		center + Vector2(17, 34), center + Vector2(0, 22),
		center + Vector2(-17, 34)]), PackedColorArray([accent2()]))
	c.draw_polygon(star_points(center + Vector2(0, 8), 11.0, 5.0),
		PackedColorArray([accent()]))
	# archer manning the battlements, bow drawn
	var cw_arch := center + Vector2(-52, -92)
	c.draw_circle(cw_arch + Vector2(0, -14), 15.0, Color(0.25, 0.48, 0.30))
	c.draw_circle(cw_arch + Vector2(0, -10), 10.0, Color(1.0, 0.85, 0.68))
	c.draw_arc(cw_arch + Vector2(0, -13), 15.0, PI * 0.95, PI * 2.05, 18,
		Color(0.16, 0.34, 0.20), 6.0, true)
	rrect(c, Rect2(cw_arch + Vector2(-13, -2), Vector2(26, 26)), 8,
		Color(0.30, 0.55, 0.34))
	c.draw_line(cw_arch + Vector2(-13, 12), cw_arch + Vector2(13, 12),
		Color(0.45, 0.30, 0.16), 5.0, true)
	var cw_bow := cw_arch + Vector2(24, 2)
	c.draw_arc(cw_bow, 24.0, -1.25, 1.25, 20, Color(1.0, 0.85, 0.40), 5.5, true)
	c.draw_line(cw_bow + Vector2(cos(-1.25), sin(-1.25)) * 24.0,
		cw_bow + Vector2(cos(1.25), sin(1.25)) * 24.0,
		Color(1, 1, 1, 0.8), 2.5, true)
	var cw_glint: float = 0.7 + 0.3 * sin(time_alive * 8.0)
	c.draw_polygon(star_points(cw_bow + Vector2(14, -20), 12.0 * cw_glint, 5.0),
		PackedColorArray([Color(1.0, 0.92, 0.55)]))
	dtext(c, "!", cw_arch + Vector2(-28, -18), 36, Color(1.0, 0.45, 0.38))
	# arrow in flight toward the ram, dashed aim trail behind it
	var cw_from := cw_bow + Vector2(16, 6)
	var cw_to := center + Vector2(58, 150)
	var cw_fly: float = fmod(time_alive * 0.55, 1.0)
	for cw_seg in 7:
		if cw_seg % 2 == 1:
			continue
		var cw_pa: Vector2 = cw_from.lerp(cw_to, float(cw_seg) / 8.0)
		var cw_pb: Vector2 = cw_from.lerp(cw_to, float(cw_seg + 1) / 8.0)
		c.draw_line(cw_pa, cw_pb, Color(1.0, 0.40, 0.34, 0.55), 3.5, true)
	var cw_arrow_p: Vector2 = cw_from.lerp(cw_to, cw_fly)
	var cw_arrow_d: Vector2 = (cw_to - cw_from).normalized()
	var cw_arrow_s := Vector2(-cw_arrow_d.y, cw_arrow_d.x)
	c.draw_line(cw_arrow_p - cw_arrow_d * 46.0, cw_arrow_p,
		Color(0.85, 0.68, 0.42), 6.0, true)
	c.draw_polygon(PackedVector2Array([
		cw_arrow_p + cw_arrow_d * 18.0, cw_arrow_p + cw_arrow_s * 9.0,
		cw_arrow_p - cw_arrow_s * 9.0]),
		PackedColorArray([Color(0.92, 0.94, 0.98)]))
	c.draw_polygon(PackedVector2Array([
		cw_arrow_p - cw_arrow_d * 46.0,
		cw_arrow_p - cw_arrow_d * 58.0 + cw_arrow_s * 13.0,
		cw_arrow_p - cw_arrow_d * 38.0]),
		PackedColorArray([accent2()]))
	# iron ball cracking a loose stone at lower left
	var cw_ball := center + Vector2(-118, 118)
	c.draw_circle(cw_ball, 21.0, Color(0.30, 0.32, 0.40))
	c.draw_arc(cw_ball, 21.0, 0, TAU, 28, Color(0.75, 0.80, 0.90), 3.5, true)
	c.draw_circle(cw_ball + Vector2(-7, -7), 7.0, Color(0.95, 0.97, 1.0))
	for cw_cr in 4:
		var cw_ca: float = -2.4 + float(cw_cr) * 0.6
		c.draw_line(cw_ball + Vector2(cos(cw_ca), sin(cw_ca)) * 28.0,
			cw_ball + Vector2(cos(cw_ca), sin(cw_ca)) * 42.0,
			Color(1.0, 0.85, 0.40), 4.0, true)
	# battering ram with shield crest at lower right
	var cw_ram := center + Vector2(72, 158)
	for cw_wside in [-1.0, 1.0]:
		var cw_wheel := cw_ram + Vector2(cw_wside * 44.0, 22)
		c.draw_circle(cw_wheel, 16.0, Color(0.35, 0.24, 0.15))
		c.draw_arc(cw_wheel, 16.0, 0, TAU, 22, Color(0.70, 0.52, 0.32), 4.0, true)
		c.draw_circle(cw_wheel, 5.0, Color(0.85, 0.70, 0.45))
	rrect(c, Rect2(cw_ram + Vector2(-72, -14), Vector2(144, 30)), 14,
		Color(0.62, 0.44, 0.26), Color(1, 1, 1, 0.55), 2)
	for cw_band in 4:
		var cw_bandx: float = cw_ram.x - 52.0 + float(cw_band) * 35.0
		c.draw_line(Vector2(cw_bandx, cw_ram.y - 11), Vector2(cw_bandx, cw_ram.y + 13),
			Color(0.30, 0.32, 0.40), 6.0, true)
	c.draw_circle(cw_ram + Vector2(0, 1), 14.0, Color(0.42, 0.45, 0.55))
	c.draw_arc(cw_ram + Vector2(0, 1), 14.0, 0, TAU, 22,
		Color(0.85, 0.88, 0.95), 3.0, true)
	var cw_crest := cw_ram + Vector2(-52, -38)
	c.draw_circle(cw_crest, 24.0, Color(0.55, 0.90, 1.0, 0.28))
	c.draw_polygon(PackedVector2Array([
		cw_crest + Vector2(-15, -17), cw_crest + Vector2(15, -17),
		cw_crest + Vector2(15, 2), cw_crest + Vector2(0, 20),
		cw_crest + Vector2(-15, 2)]),
		PackedColorArray([Color(0.30, 0.62, 0.95)]))
	c.draw_polygon(star_points(cw_crest + Vector2(0, -2), 9.0, 4.0),
		PackedColorArray([accent()]))
