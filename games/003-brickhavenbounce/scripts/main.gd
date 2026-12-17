# Brickhaven Bounce — brick breaker with hand-patterned harbours, power-ups
# (wide paddle, multi-ball, slow tide, extra life) and 30+ levels.
extends "res://scripts/core.gd"

const COLS := 8
var bricks: Array = []        # {rect, hp, maxhp, col, alive, power}
var balls: Array = []         # {p, v}
var paddle_x: float = 0.0
var paddle_w: float = 168.0
var paddle_base_w: float = 168.0
var wide_timer: float = 0.0
var slow_timer: float = 0.0
var lives: int = 3
var falling: Array = []       # power-ups {p, kind}
var serve_wait: float = 0.0
var brick_cols: Array[Color] = [
	Color(0.95, 0.35, 0.40), Color(1.0, 0.62, 0.25), Color(1.0, 0.85, 0.30),
	Color(0.40, 0.90, 0.50), Color(0.30, 0.75, 0.95), Color(0.70, 0.50, 1.0)]

func game_config() -> Dictionary:
	return {
		"title": "Brickhaven Bounce",
		"subtitle": "Break the harbour walls, brick by brick.",
		"howto": "Drag to move the paddle. Smash\nevery brick to clear the harbour.\nDropping the ball costs one of 3\nlives.\n\nCatch falling power-ups: W wide\npaddle, M multi-ball, S slow tide,\n+ extra life.\n\nSturdy bricks take extra hits.\nAngle shots off the paddle edges\nfor corners. Harbours cycle six\npatterns, faster and sturdier\nover the first dozen levels.",
		"hint": "Drag to move the paddle",
		"motif": "bricks",
		"has_levels": true,
		"bg_top": Color(0.05, 0.16, 0.34), "bg_bot": Color(0.07, 0.34, 0.48),
		"accent": Color(1.0, 0.62, 0.25), "accent2": Color(0.35, 0.90, 0.85),
		"panel": Color(0.06, 0.20, 0.36, 0.94),
	}

func _paddle_y() -> float: return H() - 150.0

func reset_game() -> void:
	lives = 3
	paddle_x = W() / 2.0
	paddle_w = paddle_base_w
	wide_timer = 0.0
	slow_timer = 0.0
	falling.clear()
	_build_level()
	_serve()

func _build_level() -> void:
	bricks.clear()
	var bw := (W() - 72.0) / COLS
	var bh := 46.0
	var top := 210.0
	var rows := mini(5 + (level - 1) / 2, 9)
	var r := RandomNumberGenerator.new()
	r.seed = 1000 + level * 77
	var pattern := (level - 1) % 6
	for row in rows:
		for col_i in COLS:
			var include := true
			match pattern:
				0: include = true                                   # full wall
				1: include = (row + col_i) % 2 == 0 or row < 2      # checker harbour
				2: include = absi(col_i - 3) + absi(col_i - 4) <= row + 2  # pyramid
				3: include = col_i != 3 and col_i != 4 or row % 2 == 0     # twin towers
				4: include = (col_i * col_i + row * 3) % 5 != 0     # scattered reef
				5: include = row == 0 or row == rows - 1 or col_i == 0 or col_i == COLS - 1 or (row + col_i) % 3 == 0  # fortress
			if not include:
				continue
			var hp := 1
			if level >= 3 and r.randf() < 0.16 + mini(level, 12) * 0.008:  # cap L12 (Pass 15: prob. rose past L100)
				hp = 2
			if level >= 8 and r.randf() < 0.07:
				hp = 3
			var power := ""
			if r.randf() < 0.14:
				power = ["wide", "multi", "slow", "life"][r.randi_range(0, 3)]
			bricks.append({
				"rect": Rect2(36 + col_i * bw + 4, top + row * (bh + 8), bw - 8, bh),
				"hp": hp, "maxhp": hp, "alive": true, "power": power,
				"col": brick_cols[(row + (level - 1)) % brick_cols.size()],
			})

func _serve() -> void:
	balls = [{"p": Vector2(paddle_x, _paddle_y() - 26.0),
		"v": Vector2(rng.randf_range(-0.45, 0.45), -1.0).normalized() * _ball_speed()}]
	serve_wait = 0.55

func _ball_speed() -> float:
	return minf(560.0 + level * 22.0, 824.0) * (0.62 if slow_timer > 0.0 else 1.0)  # cap = L12 speed (Pass 15: was 860 at L14; Pass 10 capped 1110px/s at L25)

func press(pos: Vector2) -> void:
	paddle_x = clampf(pos.x, paddle_w / 2.0 + 8, W() - paddle_w / 2.0 - 8)
func drag(pos: Vector2, _rel: Vector2) -> void:
	paddle_x = clampf(pos.x, paddle_w / 2.0 + 8, W() - paddle_w / 2.0 - 8)

func tick_game(delta: float) -> void:
	wide_timer = maxf(0.0, wide_timer - delta)
	slow_timer = maxf(0.0, slow_timer - delta)
	paddle_w = paddle_base_w * (1.55 if wide_timer > 0.0 else 1.0)
	if serve_wait > 0.0:
		serve_wait -= delta
		if balls.size() > 0:
			balls[0]["p"] = Vector2(paddle_x, _paddle_y() - 26.0)
		return
	var steps := 3
	var sub := delta / steps
	for s in steps:
		_move_balls(sub)
		if state != ST_PLAYING:
			return
	# falling power-ups
	var i := falling.size() - 1
	while i >= 0:
		var f: Dictionary = falling[i]
		f["p"] = (f["p"] as Vector2) + Vector2(0, 300.0) * delta
		var p: Vector2 = f["p"]
		if p.y > _paddle_y() - 16 and p.y < _paddle_y() + 34 and absf(p.x - paddle_x) < paddle_w / 2.0 + 24:
			_apply_power(str(f["kind"]), p)
			falling.remove_at(i)
		elif p.y > H() + 40:
			falling.remove_at(i)
		i -= 1

func _move_balls(delta: float) -> void:
	var i := balls.size() - 1
	while i >= 0:
		var b: Dictionary = balls[i]
		var p: Vector2 = b["p"]
		var v: Vector2 = b["v"]
		# keep speed constant (slow-tide aware)
		v = v.normalized() * _ball_speed()
		p += v * delta
		var r := 15.0
		if p.x < r + 10:
			p.x = r + 10; v.x = absf(v.x); sfx("bounce", 0.9)
		if p.x > W() - r - 10:
			p.x = W() - r - 10; v.x = -absf(v.x); sfx("bounce", 0.9)
		if p.y < 120.0 + r:
			p.y = 120.0 + r; v.y = absf(v.y); sfx("bounce", 0.9)
		# paddle
		var py := _paddle_y()
		if v.y > 0 and p.y + r >= py and p.y - r <= py + 26 and absf(p.x - paddle_x) <= paddle_w / 2.0 + r:
			var rel := clampf((p.x - paddle_x) / (paddle_w / 2.0), -1.0, 1.0)
			var ang := -PI / 2.0 + rel * 1.05
			v = Vector2(cos(ang), sin(ang)) * _ball_speed()
			p.y = py - r - 1
			sfx("bounce", 1.1)
			burst(p, accent2(), 5, 150.0)
		# bricks
		for br in bricks:
			if not br["alive"]:
				continue
			var rect: Rect2 = br["rect"]
			if rect.grow(r * 0.72).has_point(p):
				var prev := p - v * delta
				if prev.y + r * 0.72 <= rect.position.y or prev.y - r * 0.72 >= rect.position.y + rect.size.y:
					v.y = -v.y
				else:
					v.x = -v.x
				_hit_brick(br)
				break
		b["p"] = p
		b["v"] = v
		if p.y > H() + 30:
			balls.remove_at(i)
			if balls.is_empty():
				lives -= 1
				sfx("fail")
				buzz(70)
				do_shake(9.0)
				if lives <= 0:
					game_over(false, "The last ball slipped into the harbour.")
					return
				_serve()
		i -= 1

func _hit_brick(br: Dictionary) -> void:
	br["hp"] = int(br["hp"]) - 1
	var rect: Rect2 = br["rect"]
	var ctr := rect.get_center()
	if int(br["hp"]) <= 0:
		br["alive"] = false
		add_score(50 + int(br["maxhp"]) * 25, ctr, br["col"])
		burst(ctr, br["col"], 14, 260.0)
		sfx("pop", rng.randf_range(0.95, 1.2))
		if str(br["power"]) != "":
			falling.append({"p": ctr, "kind": str(br["power"])})
		if bricks.all(func(x: Dictionary) -> bool: return not x["alive"]):
			add_score(lives * 200, Vector2(W() / 2, 300), accent())
			game_over(true, "Harbour %d cleared with %d lives to spare." % [level, lives])
	else:
		add_score(15, ctr, Color(1, 1, 1, 0.8))
		sfx("hit", 1.25)
		burst(ctr, br["col"], 6, 180.0)

func _apply_power(kind: String, p: Vector2) -> void:
	sfx("collect")
	match kind:
		"wide":
			wide_timer = 14.0
			popup(p, "WIDE PADDLE!", accent2())
		"slow":
			slow_timer = 10.0
			popup(p, "SLOW TIDE!", accent2())
		"life":
			lives = mini(lives + 1, 6)
			popup(p, "+1 LIFE!", Color(0.5, 1, 0.6))
		"multi":
			popup(p, "MULTI-BALL!", accent())
			var extra: Array = []
			for b in balls:
				for ang in [-0.5, 0.5]:
					extra.append({"p": b["p"], "v": (b["v"] as Vector2).rotated(ang)})
			balls.append_array(extra.slice(0, maxi(0, 9 - balls.size())))  # cap 9 balls (Pass 15)

func hud_text() -> String:
	return "Level %d  •  ♥ %d" % [level, lives]

func draw_game(c: Control) -> void:
	# water shimmer at bottom
	for i in 3:
		var y := H() - 66.0 + i * 18.0
		var pts := PackedVector2Array()
		for x in range(0, int(W()) + 40, 40):
			pts.append(Vector2(x, y + sin(time_alive * 2.4 + x * 0.02 + i) * 5.0))
		c.draw_polyline(pts, Color(0.5, 0.95, 1.0, 0.20 - i * 0.05), 4.0, true)
	# bricks
	for br in bricks:
		if not br["alive"]:
			continue
		var rect: Rect2 = br["rect"]
		var colr: Color = br["col"]
		var dmg := 1.0 - float(br["hp"]) / float(br["maxhp"])
		rrect(c, rect, 12, colr.darkened(dmg * 0.35), Color(1, 1, 1, 0.55), 2)
		rrect(c, Rect2(rect.position + Vector2(5, 4), Vector2(rect.size.x - 10, rect.size.y * 0.36)), 8, Color(1, 1, 1, 0.28))
		if int(br["maxhp"]) > 1:
			dtext(c, str(br["hp"]), rect.get_center(), 26, Color(1, 1, 1, 0.92))
		if dmg > 0.0:
			c.draw_line(rect.position + Vector2(8, 6), rect.position + Vector2(rect.size.x * 0.5, rect.size.y - 6), Color(0, 0, 0, 0.4), 2.5, true)
			c.draw_line(rect.position + Vector2(rect.size.x * 0.5, rect.size.y - 6), rect.position + Vector2(rect.size.x - 10, 8), Color(0, 0, 0, 0.4), 2.5, true)
	# falling power-ups
	var labels := {"wide": "W", "multi": "M", "slow": "S", "life": "+"}
	for f in falling:
		var p: Vector2 = f["p"]
		c.draw_circle(p, 25.0 + sin(time_alive * 6.0) * 2.5, accent())
		c.draw_arc(p, 25.0, 0, TAU, 28, Color.WHITE, 3.0, true)
		dtext(c, labels[str(f["kind"])], p, 30, Color(0.12, 0.10, 0.05))
	# paddle
	var py := _paddle_y()
	rrect(c, Rect2(paddle_x - paddle_w / 2, py, paddle_w, 30), 15, accent(), Color(1, 1, 1, 0.65), 2)
	rrect(c, Rect2(paddle_x - paddle_w / 2 + 8, py + 4, paddle_w - 16, 10), 5, Color(1, 1, 1, 0.4))
	# balls with trail
	for b in balls:
		var p: Vector2 = b["p"]
		var v: Vector2 = b["v"]
		for t in range(4, 0, -1):
			c.draw_circle(p - v.normalized() * t * 13.0, 15.0 - t * 2.6, Color(1, 1, 1, 0.10 + (4 - t) * 0.05))
		c.draw_circle(p, 15.0, Color.WHITE)
		c.draw_circle(p + Vector2(-5, -5), 5.5, Color(1, 0.85, 0.6))
	if serve_wait > 0.0:
		dtext(c, "Get ready…", Vector2(W() / 2, py - 90), 34, accent())

func selftest_step(_i: int) -> void:
	if balls.size() > 0:
		var target: Vector2 = balls[0]["p"]
		for b in balls:
			if (b["p"] as Vector2).y > target.y:
				target = b["p"]
		drag(Vector2(target.x + sin(time_alive * 3.0) * 30.0, _paddle_y()), Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "bricks" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	var cols: Array[Color] = [accent(), accent2(), Color(1, 0.55, 0.7), Color(0.45, 0.9, 0.55)]
	for row in 3:
		for col_i in 3:
			rrect(c, Rect2(center + Vector2(-96 + col_i * 66 + (row % 2) * 16, -74 + row * 40),
				Vector2(58, 32)), 9, cols[(row * 3 + col_i) % 4], Color(1, 1, 1, 0.6), 2)
	c.draw_circle(center + Vector2(38, 52), 17, Color.WHITE)
	rrect(c, Rect2(center + Vector2(-84, 78), Vector2(168, 24)), 12, accent(), Color(1, 1, 1, 0.6), 2)
