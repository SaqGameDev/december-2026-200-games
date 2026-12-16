# Iceberg Brick Breaker — brick breaker among the bergs. Ice bricks do
# not break on the first hit: they crack and slide one cell sideways,
# changing every angle. A second impact shatters them. Penguin bricks
# drop arctic power-ups (penguin guard, aurora magnet, snowball);
# dark rock bricks never break.
extends "res://scripts/core.gd"

const COLS := 8
const BRICK_H := 46.0
const BRICK_TOP := 208.0
var bricks: Array = []        # {col, row, hp, kind, alive, power, from_col, anim, deep}
var balls: Array = []         # {p, v} — one snowball, kept in an array for safety
var paddle_x: float = 0.0
var paddle_w: float = 176.0
var lives: int = 3
var falling: Array = []       # power-ups {p, kind}
var guard_timer: float = 0.0
var guard_x: float = 0.0
var magnet_timer: float = 0.0
var snow_timer: float = 0.0
var serve_wait: float = 0.0
var paddle_lean: float = 0.0
var ice_cols: Array[Color] = [
	Color(0.62, 0.86, 0.98), Color(0.52, 0.80, 0.96), Color(0.72, 0.91, 1.0),
	Color(0.45, 0.75, 0.94), Color(0.66, 0.89, 0.99)]

func game_config() -> Dictionary:
	return {
		"title": "Iceberg Brick Breaker", "subtitle": "Crack the ice. It slides. Shatter it.",
		"howto": "Drag to move the ice-floe paddle. Keep the snowball bouncing and shatter every ice brick in the berg.\n\nIce never breaks on the first hit: it CRACKS and SLIDES one cell sideways, so angles change under you. A second impact shatters it. If a brick has nowhere to slide, the crack just deepens — it still needs that second hit.\n\nPenguin bricks drop power-ups: a penguin guard that patrols the waterline, an aurora magnet that pulls the ball toward your paddle, and a giant snowball. Dark rock bricks never break — play around them.\n\nClear all the ice to finish the level. Three lives — don't drop the ball in the sea.",
		"hint": "Drag the floe — cracked ice slides sideways!", "motif": "iceberg", "has_levels": true,
		"bg_top": Color(0.165, 0.427, 0.690), "bg_bot": Color(0.043, 0.239, 0.400),
		"accent": Color(1.0, 0.549, 0.259), "accent2": Color(0.498, 0.906, 1.0), "panel": Color(0.043, 0.184, 0.302, 0.94),
	}

func _paddle_y() -> float: return H() - 176.0
func _guard_y() -> float: return H() - 104.0
func _ball_r() -> float: return 25.0 if snow_timer > 0.0 else 15.0

func reset_game() -> void:
	lives = 3
	paddle_x = W() / 2.0
	guard_x = W() / 2.0
	guard_timer = 0.0
	magnet_timer = 0.0
	snow_timer = 0.0
	paddle_lean = 0.0
	falling.clear()
	_build_level()
	_serve()

func _brick_rect(col_i: int, row: int) -> Rect2:
	var bw: float = (W() - 72.0) / COLS
	return Rect2(36.0 + col_i * bw + 4.0, BRICK_TOP + row * (BRICK_H + 8.0), bw - 8.0, BRICK_H)

func _build_level() -> void:
	bricks.clear()
	var rows: int = mini(5 + (level - 1) / 2, 8)
	var r := RandomNumberGenerator.new()
	r.seed = 4000 + level * 101
	var pattern: int = (level - 1) % 6
	for row in rows:
		for col_i in COLS:
			if not _include(pattern, row, col_i, rows):
				continue
			bricks.append({
				"col": col_i, "row": row, "hp": 2, "kind": "ice", "alive": true, "power": "", "from_col": col_i,
				"anim": 0.0, "deep": false, "colr": ice_cols[(row * 2 + col_i + level) % ice_cols.size()], })
	_place_rocks(r)
	_place_penguins(r)

func _include(pattern: int, row: int, col_i: int, rows: int) -> bool:
	match pattern:
		0:  # one great berg, widening downward — gaps at the shoulders
			return absi(col_i * 2 - 7) <= 2 + row
		1:  # twin peaks
			return absi(col_i * 2 - 3) <= 1 + row or absi(col_i * 2 - 11) <= 1 + row
		2:  # scattered floes
			return (col_i + row) % 3 != 0 or row == rows - 1
		3:  # ice arch
			return row == 0 or col_i == 0 or col_i == COLS - 1 or (row + col_i) % 4 == 0
		4:  # frozen shelves
			return row % 2 == 0 or col_i % 3 != 1
		_:  # broken pack ice
			return (col_i * 3 + row * 5) % 6 != 0

func _place_rocks(r: RandomNumberGenerator) -> void:
	var want: int = mini(1 + level, 7)
	var placed: int = 0
	var guard: int = 0
	while placed < want and guard < 200:
		guard += 1
		var br: Dictionary = bricks[r.randi_range(0, bricks.size() - 1)]
		if str(br["kind"]) != "ice":
			continue
		# never wall off a whole row with rock
		var row_rocks: int = 0
		for other in bricks:
			if int(other["row"]) == int(br["row"]) and str(other["kind"]) == "rock":
				row_rocks += 1
		if row_rocks >= 2:
			continue
		br["kind"] = "rock"
		br["hp"] = 999
		placed += 1

func _place_penguins(r: RandomNumberGenerator) -> void:
	# penguin bricks carry the power-ups; guarantee a spread of all three
	var kinds: Array = ["guard", "magnet", "snowball", "guard"]
	var want: int = mini(3 + level / 3, 5)
	var placed: int = 0
	var guard: int = 0
	while placed < want and guard < 300:
		guard += 1
		var br: Dictionary = bricks[r.randi_range(0, bricks.size() - 1)]
		if str(br["kind"]) != "ice":
			continue
		br["kind"] = "penguin"
		br["power"] = kinds[placed % kinds.size()]
		placed += 1

func _serve() -> void:
	balls = [{"p": Vector2(paddle_x, _paddle_y() - 28.0),
		"v": Vector2(rng.randf_range(-0.40, 0.40), -1.0).normalized() * _ball_speed()}]
	serve_wait = 0.35

func _ball_speed() -> float:
	return minf(585.0 + float(level) * 18.0, 770.0)

func _clamp_paddle() -> void:
	paddle_x = clampf(paddle_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)

func press(pos: Vector2) -> void:
	_move_paddle(pos.x)

func release(_pos: Vector2) -> void:
	pass

func drag(pos: Vector2, _rel: Vector2) -> void:
	_move_paddle(pos.x)

func _move_paddle(x: float) -> void:
	paddle_lean = clampf((x - paddle_x) * 0.004, -0.35, 0.35)
	paddle_x = x
	_clamp_paddle()

func tick_game(delta: float) -> void:
	guard_timer = maxf(0.0, guard_timer - delta)
	magnet_timer = maxf(0.0, magnet_timer - delta)
	snow_timer = maxf(0.0, snow_timer - delta)
	paddle_lean = move_toward(paddle_lean, 0.0, delta * 2.2)
	for br in bricks:
		if float(br["anim"]) > 0.0:
			br["anim"] = maxf(0.0, float(br["anim"]) - delta)
	if guard_timer > 0.0 and balls.size() > 0:
		var bx: float = (balls[0]["p"] as Vector2).x
		guard_x = move_toward(guard_x, clampf(bx, 70.0, W() - 70.0), 920.0 * delta)
	if serve_wait > 0.0:
		serve_wait -= delta
		if balls.size() > 0:
			balls[0]["p"] = Vector2(paddle_x, _paddle_y() - 28.0)
		return
	var steps: int = 4
	var sub: float = delta / float(steps)
	for s in steps:
		_move_balls(sub)
		if state != ST_PLAYING:
			return
	var i: int = falling.size() - 1
	while i >= 0:
		var f: Dictionary = falling[i]
		f["p"] = (f["p"] as Vector2) + Vector2(0, 295.0) * delta
		var p: Vector2 = f["p"]
		if p.y > _paddle_y() - 16.0 and p.y < _paddle_y() + 38.0 and absf(p.x - paddle_x) < paddle_w / 2.0 + 24.0:
			_apply_power(str(f["kind"]), p)
			falling.remove_at(i)
		elif p.y > H() + 40.0:
			falling.remove_at(i)
		i -= 1

func _move_balls(delta: float) -> void:
	var i: int = balls.size() - 1
	while i >= 0:
		var b: Dictionary = balls[i]
		var p: Vector2 = b["p"]
		var v: Vector2 = b["v"]
		# aurora magnet: a descending ball curves toward the paddle
		if magnet_timer > 0.0 and v.y > 0.0 and p.y < _paddle_y() and _paddle_y() - p.y < 320.0:
			v.x += signf(paddle_x - p.x) * 1500.0 * delta
		v = v.normalized() * _ball_speed()
		p += v * delta
		var r: float = _ball_r()
		if p.x < r + 10.0:
			p.x = r + 10.0; v.x = absf(v.x); sfx("bounce", 0.9)
		if p.x > W() - r - 10.0:
			p.x = W() - r - 10.0; v.x = -absf(v.x); sfx("bounce", 0.9)
		if p.y < 162.0 + r:
			p.y = 162.0 + r; v.y = absf(v.y); sfx("bounce", 0.9)
		var py: float = _paddle_y()
		if v.y > 0.0 and p.y + r >= py and p.y - r <= py + 28.0 and absf(p.x - paddle_x) <= paddle_w / 2.0 + r:
			var rel: float = clampf((p.x - paddle_x) / (paddle_w / 2.0), -1.0, 1.0)
			var ang: float = -PI / 2.0 + rel * 1.05
			v = Vector2(cos(ang), sin(ang)) * _ball_speed()
			p.y = py - r - 1.0
			sfx("bounce", 1.1)
			burst(p, Color(1, 1, 1, 0.9), 6, 160.0)
		# penguin guard patrols the waterline and saves the ball
		if guard_timer > 0.0 and v.y > 0.0 and p.y + r >= _guard_y() \
				and p.y < _guard_y() + 30.0 and absf(p.x - guard_x) <= 74.0:
			var grel: float = clampf((p.x - guard_x) / 74.0, -1.0, 1.0)
			var gang: float = -PI / 2.0 + grel * 0.95
			v = Vector2(cos(gang), sin(gang)) * _ball_speed()
			p.y = _guard_y() - r - 1.0
			sfx("success", 1.2)
			popup(Vector2(guard_x, _guard_y() - 64.0), "PENGUIN SAVE!", accent())
			burst(p, accent2(), 16, 260.0)
			buzz(25)
		for br in bricks:
			if not br["alive"]:
				continue
			var rect := _brick_rect(int(br["col"]), int(br["row"]))
			if rect.grow(r * 0.72).has_point(p):
				var prev: Vector2 = p - v * delta
				if prev.y + r * 0.72 <= rect.position.y or prev.y - r * 0.72 >= rect.position.y + rect.size.y:
					v.y = -v.y
				else:
					v.x = -v.x
				_hit_brick(br, v)
				break
		b["p"] = p
		b["v"] = v
		if state != ST_PLAYING:
			return
		if p.y > H() - 46.0:
			balls.remove_at(i)
			if balls.is_empty():
				lives -= 1
				sfx("fail")
				buzz(70)
				do_shake(9.0)
				burst(Vector2(p.x, H() - 70.0), accent2(), 26, 300.0)
				if lives <= 0:
					game_over(false, "The last snowball sank into the Arctic sea.")
					return
				popup(Vector2(W() / 2.0, _paddle_y() - 120.0), "%d lives left" % lives, accent())
				_serve()
		i -= 1

func _brick_at(col_i: int, row: int) -> Dictionary:
	for br in bricks:
		if br["alive"] and int(br["col"]) == col_i and int(br["row"]) == row:
			return br
	return {}

func _hit_brick(br: Dictionary, ball_v: Vector2) -> void:
	var rect := _brick_rect(int(br["col"]), int(br["row"]))
	var ctr := rect.get_center()
	var kind: String = str(br["kind"])
	if kind == "rock":
		sfx("hit", 0.65)
		burst(ctr, Color(0.65, 0.68, 0.72), 6, 170.0)
		do_shake(2.0)
		return
	br["hp"] = int(br["hp"]) - 1
	if int(br["hp"]) > 0:
		# first impact: crack, and slide one cell sideways if there is room
		add_score(25, ctr, Color(1, 1, 1, 0.9))
		var slide_dir: int = 1
		if ball_v.x < -40.0:
			slide_dir = -1
		elif absf(ball_v.x) <= 40.0 and int(br["col"]) >= COLS / 2:
			slide_dir = -1
		var dest_col: int = int(br["col"]) + slide_dir
		if dest_col >= 0 and dest_col < COLS and _brick_at(dest_col, int(br["row"])).is_empty():
			br["from_col"] = int(br["col"])
			br["col"] = dest_col
			br["anim"] = 0.30
			var new_ctr := _brick_rect(dest_col, int(br["row"])).get_center()
			popup(new_ctr + Vector2(0, -36), "SLIDE!", accent2())
			burst(new_ctr, Color(1, 1, 1, 0.95), 16, 240.0)
			sfx("bounce", 1.35)
		else:
			br["deep"] = true
			popup(ctr + Vector2(0, -36), "CRACKED!", accent2())
			burst(ctr, Color(1, 1, 1, 0.9), 12, 220.0)
			sfx("hit", 1.25)
		buzz(15)
		return
	# second impact: shatter
	br["alive"] = false
	var pts: int = 150 if kind == "penguin" else 75
	add_score(pts, ctr, accent() if kind == "penguin" else accent2())
	burst(ctr, Color(0.85, 0.96, 1.0), 26, 340.0)
	burst(ctr, accent2(), 12, 240.0)
	sfx("pop", rng.randf_range(1.0, 1.25))
	if kind == "penguin":
		popup(ctr + Vector2(0, -38), "PENGUIN FREED!", accent())
		sfx("collect", 1.2)
	if str(br["power"]) != "":
		falling.append({"p": ctr, "kind": str(br["power"])})
	_check_clear()

func _check_clear() -> void:
	if state != ST_PLAYING:
		return
	for br in bricks:
		if br["alive"] and str(br["kind"]) != "rock":
			return
	add_score(lives * 150, Vector2(W() / 2.0, 320), accent())
	game_over(true, "Berg %d shattered with %d lives to spare." % [level, lives])

func _apply_power(kind: String, p: Vector2) -> void:
	sfx("collect")
	match kind:
		"guard":
			guard_timer = 12.0
			guard_x = paddle_x
			popup(p, "PENGUIN GUARD!", accent())
			burst(p, accent(), 18, 260.0)
		"magnet":
			magnet_timer = 12.0
			popup(p, "AURORA MAGNET!", Color(0.65, 1.0, 0.75))
			burst(p, Color(0.65, 1.0, 0.75), 18, 260.0)
		"snowball":
			snow_timer = 10.0
			popup(p, "GIANT SNOWBALL!", Color.WHITE)
			burst(p, Color.WHITE, 18, 260.0)

func _ice_left() -> int:
	var n: int = 0
	for br in bricks:
		if br["alive"] and str(br["kind"]) != "rock":
			n += 1
	return n

func hud_text() -> String:
	var hs: String = ""
	for i in lives:
		hs += "♥"
	return "Lv %d • %s • %d ice" % [level, hs, _ice_left()]

# ---------------------------------------------------------------- drawing
func draw_game(c: Control) -> void:
	_draw_arctic(c)
	_draw_info_bar(c)
	for br in bricks:
		if br["alive"]:
			_draw_brick(c, br)
	_draw_falling(c)
	_draw_sea(c)
	if guard_timer > 0.0:
		_draw_guard(c)
	_draw_paddle(c)
	for b in balls:
		_draw_ball(c, b)
	if serve_wait > 0.0:
		dtext(c, "Get ready…", Vector2(W() / 2.0, _paddle_y() - 92.0), 34, accent2())

func _draw_info_bar(c: Control) -> void:
	rrect(c, Rect2(28, 98, W() - 56, 52), 24, panel_col(), Color(1, 1, 1, 0.20), 2)
	var active: Array[String] = []
	if guard_timer > 0.0:
		active.append("guard %ds" % int(ceil(guard_timer)))
	if magnet_timer > 0.0:
		active.append("magnet %ds" % int(ceil(magnet_timer)))
	if snow_timer > 0.0:
		active.append("snowball %ds" % int(ceil(snow_timer)))
	if active.size() > 0:
		dtext(c, "★ " + "  •  ".join(active) + " ★", Vector2(W() / 2.0, 124), 28, accent())
	else:
		dtext(c, "1st hit cracks + slides  •  2nd shatters", Vector2(W() / 2.0, 124), 27, Color(1, 1, 1, 0.95))

func _draw_arctic(c: Control) -> void:
	# aurora ribbons
	var aurora_cols: Array[Color] = [Color(0.40, 1.0, 0.65, 0.16),
		Color(0.45, 0.85, 1.0, 0.13), Color(0.75, 0.55, 1.0, 0.11)]
	for band in 3:
		var pts := PackedVector2Array()
		for k in 25:
			var t: float = float(k) / 24.0
			pts.append(Vector2(t * W(), 120.0 + band * 34.0 + sin(t * PI * 2.2 + time_alive * 0.7 + band * 1.4) * 22.0))
		for k in range(24, -1, -1):
			var t2: float = float(k) / 24.0
			pts.append(Vector2(t2 * W(), 168.0 + band * 34.0 + sin(t2 * PI * 2.2 + time_alive * 0.7 + band * 1.4) * 22.0))
		c.draw_polygon(pts, PackedColorArray([aurora_cols[band]]))
	# distant bergs on the horizon
	var horizon: float = H() - 300.0
	for spec in [[70.0, 150.0, 120.0], [250.0, 95.0, 84.0], [520.0, 170.0, 132.0], [668.0, 105.0, 90.0]]:
		var bx: float = float(spec[0])
		var bw2: float = float(spec[1])
		var bh: float = float(spec[2])
		c.draw_polygon(PackedVector2Array([
			Vector2(bx - bw2, horizon), Vector2(bx - bw2 * 0.35, horizon - bh),
			Vector2(bx + bw2 * 0.15, horizon - bh * 0.72), Vector2(bx + bw2, horizon)]),
			PackedColorArray([Color(0.75, 0.89, 0.98, 0.30)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(bx - bw2 * 0.35, horizon - bh), Vector2(bx + bw2 * 0.15, horizon - bh * 0.72),
			Vector2(bx - bw2 * 0.05, horizon - bh * 0.55)]), PackedColorArray([Color(1, 1, 1, 0.40)]))
	# falling snow, fixed pattern drifting down
	for i in 42:
		var fx: float = fmod(float(i) * 0.381 + 0.07, 1.0)
		var fall: float = fmod(time_alive * (34.0 + float(i % 5) * 9.0) + float(i) * 173.0, H())
		var p := Vector2(fx * W() + sin(time_alive * 1.6 + float(i)) * 9.0, fall)
		c.draw_circle(p, 2.4 + float(i % 3) * 1.1, Color(1, 1, 1, 0.55))

func _draw_brick(c: Control, br: Dictionary) -> void:
	var rect := _brick_rect(int(br["col"]), int(br["row"]))
	# slide animation: draw between the old and new cell
	if float(br["anim"]) > 0.0:
		var t: float = 1.0 - float(br["anim"]) / 0.30
		var from_rect := _brick_rect(int(br["from_col"]), int(br["row"]))
		rect.position.x = lerpf(from_rect.position.x, rect.position.x, t)
		rect.position.y -= sin(t * PI) * 7.0
	var kind: String = str(br["kind"])
	var ctr := rect.get_center()
	if kind == "rock":
		rrect(c, rect, 11, Color(0.30, 0.32, 0.37), Color(1, 1, 1, 0.45), 2)
		c.draw_polygon(PackedVector2Array([
			rect.position + Vector2(8, rect.size.y - 6), rect.position + Vector2(rect.size.x * 0.42, 8),
			rect.position + Vector2(rect.size.x * 0.62, 8), rect.position + Vector2(rect.size.x * 0.30, rect.size.y - 6)]),
			PackedColorArray([Color(1, 1, 1, 0.14)]))
		# snow cap + a couple of pebble dots
		rrect(c, Rect2(rect.position + Vector2(4, 2), Vector2(rect.size.x - 8, 11)), 6, Color(0.96, 0.98, 1.0))
		c.draw_circle(ctr + Vector2(-14, 8), 4.0, Color(0.45, 0.47, 0.52))
		c.draw_circle(ctr + Vector2(16, 12), 3.2, Color(0.45, 0.47, 0.52))
		return
	var colr: Color = br["colr"]
	var cracked: bool = int(br["hp"]) <= 1
	if cracked:
		colr = colr.lerp(Color(0.85, 0.94, 1.0), 0.35)
	rrect(c, rect, 11, colr, Color(1, 1, 1, 0.75), 2)
	# iceberg facet shading: bright top, deep blue base
	rrect(c, Rect2(rect.position + Vector2(4, 3), Vector2(rect.size.x - 8, 13)), 7, Color(1, 1, 1, 0.85))
	c.draw_polygon(PackedVector2Array([
		rect.position + Vector2(6, rect.size.y - 4), rect.position + Vector2(rect.size.x * 0.55, rect.size.y * 0.45),
		rect.position + Vector2(rect.size.x - 6, rect.size.y - 4)]), PackedColorArray([Color(0.16, 0.48, 0.78, 0.35)]))
	if kind == "penguin":
		_draw_penguin(c, ctr + Vector2(0, 3), 0.62, sin(time_alive * 5.0 + float(br["col"])) * 0.08)
	if cracked:
		# jagged crack across the brick; deeper if it could not slide
		var crack_col := Color(0.08, 0.28, 0.48, 0.85)
		c.draw_polyline(PackedVector2Array([
			rect.position + Vector2(10, 6), rect.position + Vector2(rect.size.x * 0.38, rect.size.y * 0.52),
			rect.position + Vector2(rect.size.x * 0.55, rect.size.y * 0.30),
			rect.position + Vector2(rect.size.x - 10, rect.size.y - 7)]), crack_col, 3.5, true)
		c.draw_line(rect.position + Vector2(rect.size.x * 0.38, rect.size.y * 0.52),
			rect.position + Vector2(rect.size.x * 0.30, rect.size.y - 6), crack_col, 2.5, true)
		if bool(br["deep"]):
			c.draw_polyline(PackedVector2Array([
				rect.position + Vector2(rect.size.x - 12, 6), rect.position + Vector2(rect.size.x * 0.62, rect.size.y * 0.55),
				rect.position + Vector2(rect.size.x * 0.72, rect.size.y - 6)]), crack_col, 3.0, true)

func _draw_penguin(c: Control, ctr: Vector2, sc: float, lean: float) -> void:
	var body_h: float = 46.0 * sc
	var body_w: float = 34.0 * sc
	var top := ctr + Vector2(lean * 30.0, -body_h * 0.5)
	# feet
	c.draw_circle(ctr + Vector2(-body_w * 0.34, body_h * 0.52), 7.0 * sc, accent())
	c.draw_circle(ctr + Vector2(body_w * 0.34, body_h * 0.52), 7.0 * sc, accent())
	# flippers
	c.draw_line(top + Vector2(-body_w * 0.48, body_h * 0.34),
		ctr + Vector2(-body_w * 0.78, body_h * 0.30), Color(0.13, 0.16, 0.24), 8.0 * sc, true)
	c.draw_line(top + Vector2(body_w * 0.48, body_h * 0.34),
		ctr + Vector2(body_w * 0.78, body_h * 0.30), Color(0.13, 0.16, 0.24), 8.0 * sc, true)
	# body + white belly
	var pts := PackedVector2Array()
	for i in 20:
		var a: float = float(i) / 20.0 * TAU
		pts.append(ctr + Vector2(cos(a) * body_w * 0.55, sin(a) * body_h * 0.55))
	c.draw_polygon(pts, PackedColorArray([Color(0.13, 0.16, 0.24)]))
	var belly := PackedVector2Array()
	for i in 20:
		var a2: float = float(i) / 20.0 * TAU
		belly.append(ctr + Vector2(cos(a2) * body_w * 0.36, body_h * 0.14 + sin(a2) * body_h * 0.38))
	c.draw_polygon(belly, PackedColorArray([Color(0.97, 0.98, 1.0)]))
	# face
	var face := top + Vector2(0, body_h * 0.16)
	c.draw_circle(face + Vector2(-body_w * 0.20, 0), 4.6 * sc, Color.WHITE)
	c.draw_circle(face + Vector2(body_w * 0.20, 0), 4.6 * sc, Color.WHITE)
	c.draw_circle(face + Vector2(-body_w * 0.20, 0), 2.4 * sc, Color(0.08, 0.10, 0.14))
	c.draw_circle(face + Vector2(body_w * 0.20, 0), 2.4 * sc, Color(0.08, 0.10, 0.14))
	c.draw_polygon(PackedVector2Array([
		face + Vector2(-6.0 * sc, 5.0 * sc), face + Vector2(6.0 * sc, 5.0 * sc),
		face + Vector2(0, 12.0 * sc)]), PackedColorArray([accent()]))

func _draw_falling(c: Control) -> void:
	var labels := {"guard": "P", "magnet": "M", "snowball": "S"}
	var cols := {"guard": accent(), "magnet": Color(0.45, 0.92, 0.60), "snowball": Color(0.92, 0.97, 1.0)}
	for f in falling:
		var p: Vector2 = f["p"]
		var kind: String = str(f["kind"])
		var bob: float = sin(time_alive * 6.0) * 2.5
		c.draw_circle(p + Vector2(0, bob), 27.0, Color(cols[kind], 0.30))
		rrect(c, Rect2(p + Vector2(-26, -20 + bob), Vector2(52, 40)), 20, cols[kind], Color.WHITE, 3)
		dtext(c, labels[kind], p + Vector2(0, bob), 30, Color(0.08, 0.16, 0.28))

func _draw_sea(c: Control) -> void:
	var top: float = H() - 84.0
	rrect(c, Rect2(0, top, W(), 84), 0, Color(0.05, 0.32, 0.55))
	rrect(c, Rect2(0, top, W(), 22), 0, Color(0.10, 0.48, 0.72))
	for lane in 2:
		var pts := PackedVector2Array()
		for x in range(0, int(W()) + 40, 40):
			pts.append(Vector2(float(x),
				top + 8.0 + lane * 30.0 + sin(time_alive * 2.6 + float(x) * 0.028 + lane * 2.0) * 4.0))
		c.draw_polyline(pts, Color(0.75, 0.93, 1.0, 0.75 - lane * 0.3), 4.5, true)
	# little floes drifting on the sea
	for i in 5:
		var fx: float = fmod(float(i) * 0.23 + time_alive * 0.006 + 0.04, 1.05)
		var fp := Vector2(fx * W(), top + 44.0 + float(i % 3) * 13.0)
		c.draw_polygon(PackedVector2Array([
			fp + Vector2(-34, 6), fp + Vector2(-16, -7), fp + Vector2(20, -6), fp + Vector2(36, 6)]),
			PackedColorArray([Color(0.88, 0.95, 1.0, 0.85)]))

func _draw_guard(c: Control) -> void:
	var gy: float = _guard_y()
	var blink: bool = guard_timer < 2.5 and int(time_alive * 8.0) % 2 == 0
	var alpha: float = 0.45 if blink else 1.0
	# patrol floe
	c.draw_polygon(PackedVector2Array([
		Vector2(guard_x - 78, gy + 16), Vector2(guard_x - 52, gy - 2),
		Vector2(guard_x + 52, gy - 2), Vector2(guard_x + 78, gy + 16),
		Vector2(guard_x + 40, gy + 28), Vector2(guard_x - 40, gy + 28)]), PackedColorArray([Color(0.82, 0.93, 1.0, alpha)]))
	c.draw_line(Vector2(guard_x - 52, gy - 2), Vector2(guard_x + 52, gy - 2), Color(1, 1, 1, alpha), 5.0, true)
	_draw_penguin(c, Vector2(guard_x, gy - 26), 0.85, sin(time_alive * 7.0) * 0.10)

func _draw_paddle(c: Control) -> void:
	var py: float = _paddle_y()
	var bob: float = sin(time_alive * 2.4) * 3.0
	var rect := Rect2(paddle_x - paddle_w / 2.0, py + bob, paddle_w, 30)
	# floe slab with a jagged underside
	c.draw_polygon(PackedVector2Array([
		rect.position + Vector2(0, 8), rect.position + Vector2(paddle_w, 8),
		rect.position + Vector2(paddle_w - 26, 34), rect.position + Vector2(paddle_w * 0.55, 26),
		rect.position + Vector2(paddle_w * 0.38, 40), rect.position + Vector2(24, 32)]),
		PackedColorArray([Color(0.55, 0.82, 0.97)]))
	rrect(c, Rect2(rect.position, Vector2(paddle_w, 20)), 10, Color(0.90, 0.96, 1.0), Color(1, 1, 1, 0.8), 2)
	if magnet_timer > 0.0:
		# aurora shimmer above the magnet paddle
		for i in 5:
			var mx: float = paddle_x - paddle_w * 0.4 + float(i) * paddle_w * 0.2
			var my: float = py - 26.0 - sin(time_alive * 5.0 + float(i) * 1.3) * 9.0
			c.draw_circle(Vector2(mx, my), 5.0, Color(0.55, 1.0, 0.72, 0.8))
	# penguin rider leaning with the drag
	_draw_penguin(c, Vector2(paddle_x, py + bob - 24.0), 0.78, paddle_lean)

func _draw_ball(c: Control, b: Dictionary) -> void:
	var p: Vector2 = b["p"]
	var v: Vector2 = b["v"]
	var r: float = _ball_r()
	for t in range(4, 0, -1):
		c.draw_circle(p - v.normalized() * float(t) * (r * 0.85),
			r - float(t) * r * 0.16, Color(0.80, 0.93, 1.0, 0.10 + float(4 - t) * 0.05))
	c.draw_circle(p, r + 4.0, Color(0.70, 0.90, 1.0, 0.35))
	c.draw_circle(p, r, Color(0.97, 0.99, 1.0))
	c.draw_arc(p, r, 0, TAU, 28, Color(0.55, 0.80, 0.96), 2.5, true)
	c.draw_circle(p + Vector2(-r * 0.34, -r * 0.38), r * 0.30, Color.WHITE)
	# packed-snow speckles that spin with travel
	var spin: float = time_alive * 6.0
	for i in 3:
		var a: float = spin + float(i) * TAU / 3.0
		c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.55, r * 0.13, Color(0.72, 0.88, 0.98))

# ---------------------------------------------------------------- bot
func selftest_step(_i: int) -> void:
	if balls.is_empty():
		return
	var bp: Vector2 = balls[0]["p"]
	var bv: Vector2 = balls[0]["v"]
	var target_x: float = paddle_x
	if bv.y > 0.0 and bp.y < _paddle_y():
		# predict the landing spot, folding wall bounces back into the field
		var t_hit: float = (_paddle_y() - bp.y) / bv.y
		var raw_x: float = bp.x + bv.x * t_hit
		var lo: float = 26.0
		var span: float = W() - 52.0
		var folded: float = fmod(raw_x - lo, span * 2.0)
		if folded < 0.0:
			folded += span * 2.0
		if folded > span:
			folded = span * 2.0 - folded
		var landing: float = lo + folded
		# aim the return at the lowest surviving ice, cracked bricks first
		var aim_x: float = W() / 2.0
		var best_row: int = -1
		for br in bricks:
			if not br["alive"] or str(br["kind"]) == "rock":
				continue
			var row_score: int = int(br["row"]) * 2 + (1 if int(br["hp"]) <= 1 else 0)
			if row_score > best_row:
				best_row = row_score
				aim_x = _brick_rect(int(br["col"]), int(br["row"])).get_center().x
		var rel: float = clampf((aim_x - landing) / 430.0, -0.78, 0.78)
		target_x = landing - rel * paddle_w * 0.5
	elif falling.size() > 0 and bp.y < 560.0:
		target_x = (falling[0]["p"] as Vector2).x
	else:
		target_x = bp.x * 0.65 + W() * 0.175
	drag(Vector2(target_x, _paddle_y()), Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "iceberg" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# aurora ribbons behind the berg
	for band in 2:
		var apts := PackedVector2Array()
		for k in 17:
			var t := float(k) / 16.0
			apts.append(center + Vector2(-108 + t * 216.0,
				-88.0 + band * 26.0 + sin(t * PI * 2.2 + time_alive * 0.7 + band * 1.4) * 14.0))
		for k in range(16, -1, -1):
			var t2 := float(k) / 16.0
			apts.append(center + Vector2(-108 + t2 * 216.0,
				-58.0 + band * 26.0 + sin(t2 * PI * 2.2 + time_alive * 0.7 + band * 1.4) * 14.0))
		c.draw_polygon(apts, PackedColorArray([
			Color(0.40, 1.0, 0.65, 0.20) if band == 0 else Color(0.45, 0.85, 1.0, 0.16)]))
	# the berg: bright peak, blue facets, cracked face
	c.draw_polygon(PackedVector2Array([center + Vector2(-96, 44), center + Vector2(-38, -46),
		center + Vector2(14, -24), center + Vector2(96, 44)]),
		PackedColorArray([Color(0.62, 0.86, 0.98)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-38, -46), center + Vector2(14, -24),
		center + Vector2(-6, 6), center + Vector2(-44, -2)]),
		PackedColorArray([Color(0.94, 0.98, 1.0)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(14, -24), center + Vector2(96, 44),
		center + Vector2(18, 44), center + Vector2(-6, 6)]),
		PackedColorArray([Color(0.36, 0.68, 0.92)]))
	c.draw_polyline(PackedVector2Array([center + Vector2(26, -8), center + Vector2(44, 14),
		center + Vector2(36, 26), center + Vector2(58, 42)]),
		Color(0.08, 0.28, 0.48, 0.85), 3.5, true)
	c.draw_polyline(PackedVector2Array([center + Vector2(-58, 8), center + Vector2(-40, 24),
		center + Vector2(-48, 42)]), Color(0.08, 0.28, 0.48, 0.6), 3.0, true)
	# penguin standing on the peak
	var pg := center + Vector2(-30, -66)
	c.draw_circle(pg + Vector2(-9, 20), 6, accent())
	c.draw_circle(pg + Vector2(9, 20), 6, accent())
	c.draw_circle(pg, 21, Color(0.13, 0.16, 0.24))
	c.draw_circle(pg + Vector2(0, 7), 13, Color(0.97, 0.98, 1.0))
	c.draw_circle(pg + Vector2(-7, -8), 4.2, Color.WHITE)
	c.draw_circle(pg + Vector2(7, -8), 4.2, Color.WHITE)
	c.draw_circle(pg + Vector2(-7, -8), 2.2, Color(0.08, 0.10, 0.14))
	c.draw_circle(pg + Vector2(7, -8), 2.2, Color(0.08, 0.10, 0.14))
	c.draw_polygon(PackedVector2Array([pg + Vector2(-5, -2), pg + Vector2(5, -2),
		pg + Vector2(0, 4)]), PackedColorArray([accent()]))
	c.draw_line(pg + Vector2(-19, 2), pg + Vector2(-30, 14), Color(0.13, 0.16, 0.24), 7.0, true)
	c.draw_line(pg + Vector2(19, 2), pg + Vector2(30, 14), Color(0.13, 0.16, 0.24), 7.0, true)
	# sea with wave lines
	rrect(c, Rect2(center + Vector2(-108, 44), Vector2(216, 34)), 8, Color(0.05, 0.32, 0.55))
	for lane in 2:
		var wpts := PackedVector2Array()
		for k in 13:
			var t3 := float(k) / 12.0
			wpts.append(center + Vector2(-104 + t3 * 208.0,
				54.0 + lane * 15.0 + sin(t3 * PI * 4.0 + time_alive * 2.6 + lane * 2.0) * 3.5))
		c.draw_polyline(wpts, Color(0.75, 0.93, 1.0, 0.8 - lane * 0.3), 4.0, true)
	# snowball and floe paddle below
	c.draw_circle(center + Vector2(52, 96), 15, Color(0.97, 0.99, 1.0))
	c.draw_arc(center + Vector2(52, 96), 15, 0, TAU, 24, accent2(), 2.5, true)
	c.draw_circle(center + Vector2(47, 90), 5, Color.WHITE)
	rrect(c, Rect2(center + Vector2(-84, 104), Vector2(168, 18)), 9,
		Color(0.90, 0.96, 1.0), Color(1, 1, 1, 0.8), 2)
	c.draw_polygon(star_points(center + Vector2(88, -84), 20, 9), PackedColorArray([accent2()]))
