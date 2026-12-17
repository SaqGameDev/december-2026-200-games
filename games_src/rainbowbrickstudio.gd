# Rainbow Brick Studio — brick breaker where colour is the key. A brick
# only breaks when the ball matches its colour; a mismatched hit just
# bounces off. Paint drops fall from broken bricks and from paint-pot
# bricks (which crack on any hit) — catch a drop to recolour the ball.
# A paint pot is guaranteed for every colour on the wall, and the studio
# assistant tosses a fresh drop whenever your colour matches nothing --
# or when no brick has broken for a while and you are stuck behind the
# wrong colours. A mismatched hit can also splash that brick's paint
# loose as a falling drop (Patch Pass 4 pace fix: sessions ran past
# 300 s without finishing, mostly stalled on shielded colours).
extends "res://scripts/core.gd"

const COLS := 8
const BALL_R := 15.0
const COL_NAMES: Array[String] = ["RED", "YELLOW", "GREEN", "BLUE", "PURPLE"]
var paint_cols: Array[Color] = [Color(0.92, 0.28, 0.32), Color(0.98, 0.80, 0.20),
	Color(0.30, 0.82, 0.42), Color(0.28, 0.55, 0.98), Color(0.66, 0.40, 0.92)]
var bricks: Array = []  # {rect, col_i, row, hp, maxhp, colour, pot, alive, flash}
var ball_p := Vector2.ZERO
var ball_v := Vector2.ZERO
var ball_colour: int = 0
var paddle_x: float = 0.0
var paddle_target: float = 0.0
var paddle_w: float = 202.0  # Patch 4 round 2: was 184 (bot/human ball losses)
var lives: int = 4  # Patch 4 round 2: was 3
var drops: Array = []  # {p:Vector2, colour:int}
var serve_wait: float = 0.0
var n_colours: int = 4
var assist_timer: float = 0.0
var stall_t: float = 0.0  # seconds since a brick last broke
var bricks_left: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Rainbow Brick Studio",
		"subtitle": "Match the colour. Break the brick.",
		"howto": "Drag to move the artist's palette and bounce the paint ball into the brick wall. A brick ONLY breaks when the ball matches its colour — a mismatched hit just bounces off harmlessly.\n\nCatch falling paint drops to recolour the ball. Broken bricks often drop paint of their own colour, a mismatched hit can splash that brick's paint loose, and white PAINT-POT bricks crack on any hit and always drop their colour, so every colour on the wall can always be reached. If your ball's colour matches nothing left — or no brick has broken for a while — the studio assistant tosses you a fresh drop. Each colour also carries its own shape mark.\n\nBreak every brick to finish the painting. Higher levels: more colours, taller walls, tougher two-coat bricks.",
		"hint": "Catch paint to match bricks!",
		"motif": "rainbowbrick",
		"has_levels": true,
		"bg_top": Color(0.110, 0.086, 0.235), "bg_bot": Color(0.263, 0.165, 0.380),
		"accent": Color(1.0, 0.761, 0.239), "accent2": Color(0.373, 0.839, 0.475),
		"panel": Color(0.129, 0.102, 0.271, 0.94),
	}

func _paddle_y() -> float:
	return H() - 165.0

func reset_game() -> void:
	lives = 4
	paddle_x = W() / 2.0
	paddle_target = paddle_x
	drops.clear()
	assist_timer = 0.0
	stall_t = 0.0
	_build_level()
	_serve()

func _brick_rect(col_i: int, row: int) -> Rect2:
	var bw: float = (W() - 64.0) / COLS
	var bh: float = 48.0
	return Rect2(32.0 + float(col_i) * bw + 3.0, 196.0 + float(row) * (bh + 6.0), bw - 6.0, bh)

func _build_level() -> void:
	bricks.clear()
	n_colours = 4 if level < 5 else 5  # Patch 4: was level < 3
	var rows: int = mini(4 + (level - 1) / 3, 6)  # Patch 4: was /2 cap 7
	var r := RandomNumberGenerator.new()
	r.seed = 11800 + level * 271
	var pattern: int = (level - 1) % 4
	for row in rows:
		for col_i in COLS:
			var include: bool = true
			match pattern:
				1: include = not (row == 2 and (col_i == 2 or col_i == 5))
				2: include = (row + col_i) % 7 != 0
				3: include = not (col_i == 3 and row > 2)
			if row == 0 and pattern == 0:
				include = col_i % 2 == 0  # easel-top gaps
			if not include:
				continue
			# colour bands with seeded mixing so every colour is plentiful
			var colour: int = (row + (1 if r.randf() < 0.30 else 0)) % n_colours
			if r.randf() < 0.18:
				colour = r.randi_range(0, n_colours - 1)
			var hp: int = 2 if (level >= 3 and r.randf() < 0.12) else 1  # Patch 4: was >=2, 0.16
			bricks.append({
				"rect": _brick_rect(col_i, row), "col_i": col_i, "row": row,
				"hp": hp, "maxhp": hp, "colour": colour, "pot": false,
				"alive": true, "flash": 0.0,
			})
	_place_paint_pots(r, rows)
	# the ball starts a colour that is definitely on the wall
	ball_colour = int(bricks[bricks.size() - 1]["colour"]) if not bricks.is_empty() else 0
	_recount()

func _place_paint_pots(r: RandomNumberGenerator, rows: int) -> void:
	# guarantee: at least one paint-pot brick per colour present, placed in
	# the lower half of the wall so it is easy to crack open early
	var present: Dictionary = {}
	for br in bricks:
		present[int(br["colour"])] = true
	for colour in present.keys():
		var candidates: Array = []
		for i in bricks.size():
			var br: Dictionary = bricks[i]
			if int(br["colour"]) == int(colour) and int(br["row"]) >= rows - 3 \
					and not bool(br["pot"]):
				candidates.append(i)
		if candidates.is_empty():
			for i in bricks.size():
				var br2: Dictionary = bricks[i]
				if int(br2["colour"]) == int(colour) and not bool(br2["pot"]):
					candidates.append(i)
		if candidates.is_empty():
			continue
		var pick: int = int(candidates[r.randi_range(0, candidates.size() - 1)])
		bricks[pick]["pot"] = true
		bricks[pick]["hp"] = 1
		bricks[pick]["maxhp"] = 1
		# a second pot per colour on taller walls
		if rows >= 6 and candidates.size() > 2:  # Patch 4: was rows >= 8 (unreachable)
			var pick2: int = int(candidates[r.randi_range(0, candidates.size() - 1)])
			if pick2 != pick:
				bricks[pick2]["pot"] = true
				bricks[pick2]["hp"] = 1
				bricks[pick2]["maxhp"] = 1

func _recount() -> void:
	bricks_left = 0
	for br in bricks:
		if bool(br["alive"]):
			bricks_left += 1

func _colours_remaining() -> Array[int]:
	var seen: Dictionary = {}
	for br in bricks:
		if bool(br["alive"]):
			seen[int(br["colour"])] = true
	var out: Array[int] = []
	for k in seen.keys():
		out.append(int(k))
	return out

func _serve() -> void:
	ball_p = Vector2(paddle_x, _paddle_y() - 30.0)
	var ang: float = rng.randf_range(-0.40, 0.40)
	ball_v = Vector2(sin(ang), -cos(ang)) * _ball_speed()
	serve_wait = 0.5

func _ball_speed() -> float:
	return minf(840.0, 580.0 + float(level) * 22.0)

func press(pos: Vector2) -> void:
	paddle_target = clampf(pos.x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)

func drag(pos: Vector2, _rel: Vector2) -> void:
	paddle_target = clampf(pos.x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)

func tick_game(delta: float) -> void:
	var max_step: float = 2600.0 * delta
	paddle_x += clampf(paddle_target - paddle_x, -max_step, max_step)
	paddle_x = clampf(paddle_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0)
	for br in bricks:
		if float(br["flash"]) > 0.0:
			br["flash"] = maxf(0.0, float(br["flash"]) - delta)
	_update_drops(delta)
	_update_assistant(delta)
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

func _update_assistant(delta: float) -> void:
	# completability guarantee: if the ball's colour matches no remaining
	# brick and no useful paint is falling, the assistant tosses a drop of
	# a colour that is still on the wall. Patch 4: same rescue when no
	# brick has broken for 14 s (matching bricks shielded behind other
	# colours), preferring a colour from the lowest remaining row.
	stall_t += delta
	var remaining: Array[int] = _colours_remaining()
	var stalled: bool = stall_t >= 14.0
	if remaining.is_empty() or (ball_colour in remaining and not stalled):
		assist_timer = 0.0
		return
	for d in drops:
		if int(d["colour"]) in remaining and int(d["colour"]) != ball_colour:
			assist_timer = 0.0
			return
	assist_timer += delta
	if assist_timer >= 1.2:
		assist_timer = 0.0
		stall_t = 0.0
		var colour: int = remaining[rng.randi_range(0, remaining.size() - 1)]
		if stalled:
			var lowest_row: int = -1
			for br in bricks:
				if bool(br["alive"]):
					lowest_row = maxi(lowest_row, int(br["row"]))
			var low_colours: Array[int] = []
			for br in bricks:
				if bool(br["alive"]) and int(br["row"]) == lowest_row \
						and int(br["colour"]) != ball_colour \
						and not (int(br["colour"]) in low_colours):
					low_colours.append(int(br["colour"]))
			if not low_colours.is_empty():
				colour = low_colours[rng.randi_range(0, low_colours.size() - 1)]
		var from_x: float = clampf(paddle_x + rng.randf_range(-160.0, 160.0), 70.0, W() - 70.0)
		drops.append({"p": Vector2(from_x, 176.0), "colour": colour})
		popup(Vector2(W() / 2, 252.0), "FRESH PAINT!", paint_cols[colour])
		sfx("pop", 1.3)

func _update_drops(delta: float) -> void:
	var py: float = _paddle_y()
	var i: int = drops.size() - 1
	while i >= 0:
		var d: Dictionary = drops[i]
		var p: Vector2 = d["p"]
		p.y += 310.0 * delta
		p.x += sin(time_alive * 3.0 + p.y * 0.02) * 16.0 * delta
		# Patch 4: gentle magnet so paint is catchable without
		# abandoning the ball for long
		if p.y > py - 360.0 and absf(p.x - paddle_x) < 150.0:
			p.x += clampf(paddle_x - p.x, -95.0 * delta, 95.0 * delta)
		d["p"] = p
		if p.y > py - 12.0 and p.y < py + 44.0 and absf(p.x - paddle_x) < paddle_w / 2.0 + 22.0:
			_catch_paint(int(d["colour"]), p)
			drops.remove_at(i)
		elif p.y > H() - 36.0:
			burst(Vector2(clampf(p.x, 30.0, W() - 30.0), H() - 42.0),
				paint_cols[int(d["colour"])], 8, 150.0)
			drops.remove_at(i)
		i -= 1

func _catch_paint(colour: int, at: Vector2) -> void:
	var changed: bool = colour != ball_colour
	ball_colour = colour
	popup(Vector2(clampf(paddle_x, 170.0, W() - 170.0), _paddle_y() - 80.0),
		COL_NAMES[colour] + (" BALL!" if changed else " AGAIN"), paint_cols[colour])
	burst(at, paint_cols[colour], 16, 240.0)
	sfx("collect", 1.05 + float(colour) * 0.08)
	buzz(25)
	if changed:
		add_score(20, Vector2(clampf(paddle_x, 170.0, W() - 170.0), _paddle_y() - 146.0),
			paint_cols[colour])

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
		burst(ball_p, paint_cols[ball_colour], 5, 150.0)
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
			game_over(false, "The last paint ball rolled under the easel.")
			return
		popup(Vector2(W() / 2, _paddle_y() - 216.0), "BALL LOST", Color(1.0, 0.60, 0.55))
		# re-serve in a colour that is still on the wall
		var remaining: Array[int] = _colours_remaining()
		if not remaining.is_empty() and not (ball_colour in remaining):
			ball_colour = remaining[0]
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
	var rect: Rect2 = br["rect"]
	var ctr: Vector2 = rect.get_center()
	var colour: int = int(br["colour"])
	var is_pot: bool = bool(br["pot"])
	if not is_pot and colour != ball_colour:
		# mismatched colour: harmless bounce, tiny score, grey splash;
		# Patch 4: sometimes splashes that brick's paint loose so the
		# shielding colour itself becomes reachable
		br["flash"] = 0.30
		if drops.size() < 5 and rng.randf() < 0.30:
			drops.append({"p": ctr, "colour": colour})
		add_score(5, Vector2(ctr.x, maxf(ctr.y - 42.0, 196.0)), Color(1, 1, 1, 0.75))
		burst(ball_p, Color(0.80, 0.80, 0.85), 6, 160.0)
		sfx("bounce", 0.65)
		return
	br["hp"] = int(br["hp"]) - 1
	if int(br["hp"]) <= 0:
		br["alive"] = false
		stall_t = 0.0
		_recount()
		var pts: int = 90 if is_pot else 60
		add_score(pts, Vector2(ctr.x, maxf(ctr.y - 42.0, 196.0)), paint_cols[colour])
		burst(ctr, paint_cols[colour], 18, 280.0)
		sfx("pop", rng.randf_range(0.95, 1.2))
		buzz(18)
		# paint drops: pots always, plain bricks often (own colour)
		if drops.size() < 5 and (is_pot or rng.randf() < 0.55):  # Patch 4: was <4, 0.38
			drops.append({"p": ctr, "colour": colour})
		if bricks_left <= 0:
			add_score(lives * 200, Vector2(W() / 2, 800.0), accent())
			popup(Vector2(W() / 2, 868.0), "MASTERPIECE!", accent2())
			game_over(true, "Studio %d finished with %d lives to spare." % [level, lives])
	else:
		# first coat cracked on a two-coat brick
		add_score(20, Vector2(ctr.x, maxf(ctr.y - 42.0, 196.0)), Color.WHITE)
		burst(ctr, paint_cols[colour], 8, 190.0)
		sfx("hit", 1.2)

func hud_text() -> String:
	return "Lv%d ♥%d Bricks %d" % [level, lives, bricks_left]

func draw_game(c: Control) -> void:
	rrect(c, Rect2(W() / 2 - 310, 98, 620, 44), 22, panel_col(), Color(1, 1, 1, 0.22), 2)
	var remaining: Array[int] = _colours_remaining()
	var info: String
	if ball_colour in remaining:
		info = "Ball: %s    Bricks: %d" % [COL_NAMES[ball_colour], bricks_left]
	else:
		info = "Ball: %s — catch paint!" % COL_NAMES[ball_colour]
	dtext(c, info, Vector2(W() / 2, 120), 27,
		paint_cols[ball_colour].lightened(0.25) if ball_colour in remaining else Color(1.0, 0.72, 0.55))
	_draw_backdrop(c)
	for br in bricks:
		if bool(br["alive"]):
			_draw_brick(c, br)
	for d in drops:
		_draw_drop(c, d["p"], int(d["colour"]), 17.0)
	_draw_palette(c)
	# glossy paint ball with a coloured trail and its shape mark
	var bcol: Color = paint_cols[ball_colour]
	for t in range(4, 0, -1):
		c.draw_circle(ball_p - ball_v.normalized() * float(t) * 13.0,
			BALL_R - float(t) * 2.6, Color(bcol, 0.16))
	c.draw_circle(ball_p, BALL_R, bcol)
	c.draw_arc(ball_p, BALL_R, 0, TAU, 28, Color.WHITE, 3.0, true)
	c.draw_circle(ball_p + Vector2(-5, -5), 5.5, Color(1, 1, 1, 0.9))
	_draw_mark(c, ball_p + Vector2(3, 4), ball_colour, 6.5, Color(1, 1, 1, 0.95))
	if serve_wait > 0.0:
		dtext(c, COL_NAMES[ball_colour] + " ball ready…", Vector2(W() / 2, _paddle_y() - 92), 34, bcol.lightened(0.45))

func _draw_backdrop(c: Control) -> void:
	# rainbow arcs over the studio, easel legs, paint-pot shelf
	var rainbow: Array[Color] = [Color(0.92, 0.30, 0.32, 0.30), Color(0.98, 0.62, 0.22, 0.28),
		Color(0.98, 0.85, 0.25, 0.26), Color(0.35, 0.85, 0.45, 0.24),
		Color(0.32, 0.60, 0.98, 0.24), Color(0.68, 0.45, 0.95, 0.22)]
	for k in rainbow.size():
		c.draw_arc(Vector2(W() / 2, 760), 470.0 - float(k) * 30.0, PI, TAU, 48, rainbow[k], 26.0, true)
	# easel legs behind the wall
	c.draw_line(Vector2(96, 190), Vector2(52, H() - 60), Color(0.45, 0.30, 0.17, 0.65), 16.0, true)
	c.draw_line(Vector2(W() - 96, 190), Vector2(W() - 52, H() - 60), Color(0.45, 0.30, 0.17, 0.65), 16.0, true)
	c.draw_line(Vector2(70, H() - 210), Vector2(W() - 70, H() - 210), Color(0.45, 0.30, 0.17, 0.45), 12.0, true)
	# canvas sheet behind the bricks
	rrect(c, Rect2(20, 182, W() - 40, 560), 18, Color(0.97, 0.95, 0.90, 0.10),
		Color(1, 1, 1, 0.16), 2)
	# paint pots on the floor shelf, one per colour in play
	rrect(c, Rect2(0, H() - 44, W(), 44), 0, Color(0.30, 0.20, 0.13, 0.90))
	for k in n_colours:
		var px: float = W() / 2 + (float(k) - float(n_colours - 1) / 2.0) * 92.0
		_draw_pot(c, Vector2(px, H() - 66), k, 26.0, k == ball_colour)

func _draw_pot(c: Control, ctr: Vector2, colour: int, s: float, active: bool) -> void:
	if active:
		c.draw_circle(ctr + Vector2(0, -4), s * 1.35, Color(paint_cols[colour], 0.28))
	rrect(c, Rect2(ctr + Vector2(-s * 0.85, -s * 0.55), Vector2(s * 1.7, s * 1.25)), 8,
		Color(0.96, 0.94, 0.90), Color(0.35, 0.28, 0.22, 0.8), 2)
	rrect(c, Rect2(ctr + Vector2(-s * 0.85, -s * 0.55), Vector2(s * 1.7, s * 0.42)), 8,
		paint_cols[colour])
	c.draw_circle(ctr + Vector2(0, -s * 0.34), s * 0.30, paint_cols[colour].lightened(0.18))
	_draw_mark(c, ctr + Vector2(0, s * 0.34), colour, s * 0.34, paint_cols[colour])

func _draw_mark(c: Control, ctr: Vector2, colour: int, s: float, col: Color) -> void:
	# one shape per colour, so matching never relies on colour alone
	match colour:
		0:  # circle
			c.draw_arc(ctr, s, 0, TAU, 20, col, 3.5, true)
		1:  # triangle
			c.draw_polyline(PackedVector2Array([ctr + Vector2(0, -s),
				ctr + Vector2(s * 0.9, s * 0.75), ctr + Vector2(-s * 0.9, s * 0.75),
				ctr + Vector2(0, -s)]), col, 3.5, true)
		2:  # square
			c.draw_polyline(PackedVector2Array([ctr + Vector2(-s * 0.8, -s * 0.8),
				ctr + Vector2(s * 0.8, -s * 0.8), ctr + Vector2(s * 0.8, s * 0.8),
				ctr + Vector2(-s * 0.8, s * 0.8), ctr + Vector2(-s * 0.8, -s * 0.8)]), col, 3.5, true)
		3:  # diamond
			c.draw_polyline(PackedVector2Array([ctr + Vector2(0, -s),
				ctr + Vector2(s * 0.8, 0), ctr + Vector2(0, s),
				ctr + Vector2(-s * 0.8, 0), ctr + Vector2(0, -s)]), col, 3.5, true)
		_:  # star
			c.draw_polygon(star_points(ctr, s, s * 0.45), PackedColorArray([col]))

func _draw_brick(c: Control, br: Dictionary) -> void:
	var rect: Rect2 = br["rect"]
	var colour: int = int(br["colour"])
	var ctr: Vector2 = rect.get_center()
	var flash: float = float(br["flash"])
	if bool(br["pot"]):
		# paint-pot brick: white pot, coloured paint surface, droplet badge
		rrect(c, rect, 10, Color(0.97, 0.95, 0.91), Color(0.35, 0.28, 0.22, 0.9), 2)
		rrect(c, Rect2(rect.position + Vector2(4, 4), Vector2(rect.size.x - 8, 16)), 7,
			paint_cols[colour])
		c.draw_circle(ctr + Vector2(-rect.size.x * 0.28, 8), 7.0, paint_cols[colour].lightened(0.15))
		_draw_drop(c, ctr + Vector2(rect.size.x * 0.22, 6), colour, 11.0)
		_draw_mark(c, ctr + Vector2(-rect.size.x * 0.02, 9), colour, 8.0, paint_cols[colour])
		return
	var base: Color = paint_cols[colour]
	if flash > 0.0:
		base = base.lerp(Color(0.85, 0.85, 0.88), flash * 1.8)
	var dmg: float = 1.0 - float(br["hp"]) / float(br["maxhp"])
	rrect(c, rect, 10, base.darkened(dmg * 0.28), Color(0.16, 0.12, 0.24, 0.85), 2)
	# glossy top + paint drip down the face
	rrect(c, Rect2(rect.position + Vector2(6, 5), Vector2(rect.size.x - 12, 11)), 5,
		Color(1, 1, 1, 0.38))
	var drip_x: float = rect.position.x + rect.size.x * (0.30 + 0.13 * float(int(br["col_i"]) % 3))
	c.draw_line(Vector2(drip_x, rect.position.y + 12), Vector2(drip_x, rect.position.y + 30),
		Color(1, 1, 1, 0.45), 5.0, true)
	c.draw_circle(Vector2(drip_x, rect.position.y + 33), 4.5, Color(1, 1, 1, 0.45))
	_draw_mark(c, ctr + Vector2(rect.size.x * 0.30, 4), colour, 9.0, Color(1, 1, 1, 0.92))
	if int(br["maxhp"]) > 1:
		var hp_ctr := ctr + Vector2(-rect.size.x * 0.34, 6)
		rrect(c, Rect2(hp_ctr - Vector2(17, 17), Vector2(34, 34)), 17,
			Color(0, 0, 0, 0.58))
		dtext(c, str(int(br["hp"])), hp_ctr, 25, Color.WHITE)
	if dmg > 0.0:
		c.draw_line(rect.position + Vector2(12, 8), ctr + Vector2(-4, 4),
			Color(0.18, 0.14, 0.24, 0.7), 3.0, true)
		c.draw_line(ctr + Vector2(-4, 4), rect.position + Vector2(rect.size.x - 14, rect.size.y - 10),
			Color(0.18, 0.14, 0.24, 0.7), 3.0, true)

func _draw_drop(c: Control, p: Vector2, colour: int, s: float) -> void:
	var col: Color = paint_cols[colour]
	c.draw_circle(p, s * 1.30, Color(col, 0.25))
	c.draw_polygon(PackedVector2Array([p + Vector2(0, -s * 1.25),
		p + Vector2(s * 0.78, s * 0.25), p + Vector2(s * 0.45, s * 0.95),
		p + Vector2(-s * 0.45, s * 0.95), p + Vector2(-s * 0.78, s * 0.25)]),
		PackedColorArray([col]))
	c.draw_circle(p + Vector2(0, s * 0.42), s * 0.72, col)
	c.draw_circle(p + Vector2(-s * 0.28, s * 0.18), s * 0.24, Color(1, 1, 1, 0.85))
	_draw_mark(c, p + Vector2(s * 0.12, s * 0.55), colour, s * 0.34, Color(1, 1, 1, 0.95))

func _draw_palette(c: Control) -> void:
	var py: float = _paddle_y()
	var cx: float = paddle_x
	# wooden artist palette as the paddle, paint blobs along it, brush rest
	rrect(c, Rect2(cx - paddle_w / 2.0, py, paddle_w, 34), 16, Color(0.78, 0.58, 0.36),
		Color(1, 1, 1, 0.55), 2)
	rrect(c, Rect2(cx - paddle_w / 2.0 + 8, py + 4, paddle_w - 16, 10), 5, Color(1, 1, 1, 0.30))
	for k in n_colours:
		var bx: float = cx - paddle_w / 2.0 + 30.0 + float(k) * (paddle_w - 60.0) / float(maxi(n_colours - 1, 1))
		var rad: float = 13.0 if k == ball_colour else 10.0
		c.draw_circle(Vector2(bx, py + 20), rad, paint_cols[k])
		c.draw_circle(Vector2(bx - 3, py + 16), 3.5, Color(1, 1, 1, 0.85))
		if k == ball_colour:
			c.draw_arc(Vector2(bx, py + 20), rad + 4.0, 0, TAU, 24, Color.WHITE, 3.0, true)
	# thumb hole
	c.draw_circle(Vector2(cx + paddle_w * 0.38, py + 12), 7.0, Color(0.45, 0.32, 0.20))
	# brush leaning on the palette, bristles loaded with the ball colour
	var brush_base := Vector2(cx - paddle_w * 0.40, py + 30)
	var brush_tip := Vector2(cx - paddle_w * 0.40 - 34.0, py - 44.0)
	c.draw_line(brush_base, brush_tip, Color(0.55, 0.38, 0.22), 9.0, true)
	c.draw_line(brush_tip, brush_tip + Vector2(-9, -20), Color(0.80, 0.82, 0.88), 11.0, true)
	c.draw_polygon(PackedVector2Array([brush_tip + Vector2(-14, -18),
		brush_tip + Vector2(-2, -22), brush_tip + Vector2(-12, -42)]),
		PackedColorArray([paint_cols[ball_colour]]))

func selftest_step(_i: int) -> void:
	# bot: predict the landing, aim the rebound at the lowest brick the
	# ball can actually break (matching colour, else a paint pot), and
	# detour to catch useful paint when the ball is not imminent
	var py: float = _paddle_y()
	var target_x: float = ball_p.x
	var ball_imminent: bool = false
	var t_hit: float = 99.0
	if ball_v.y > 0.0 and serve_wait <= 0.0:
		t_hit = (py - ball_p.y) / ball_v.y
		ball_imminent = t_hit < 0.55
		var raw: float = ball_p.x + ball_v.x * t_hit
		var span: float = W() - 2.0 * (BALL_R + 10.0)
		var rel: float = fmod(raw - (BALL_R + 10.0), span * 2.0)
		if rel < 0.0:
			rel += span * 2.0
		if rel > span:
			rel = span * 2.0 - rel
		target_x = (BALL_R + 10.0) + rel
		# aim: a low matching brick near the landing spot, else a paint
		# pot, else the lowest brick of any kind
		var aim_x: float = W() / 2.0
		for pass_kind in ["match", "pot", "any"]:
			var lowest: float = -1.0
			for br in bricks:
				if not bool(br["alive"]):
					continue
				if pass_kind == "match" and (int(br["colour"]) != ball_colour or bool(br["pot"])):
					continue
				if pass_kind == "pot" and not bool(br["pot"]):
					continue
				var rect: Rect2 = br["rect"]
				lowest = maxf(lowest, rect.get_center().y)
			if lowest < 0.0:
				continue
			var best_cost: float = 1e9
			for br in bricks:
				if not bool(br["alive"]):
					continue
				if pass_kind == "match" and (int(br["colour"]) != ball_colour or bool(br["pot"])):
					continue
				if pass_kind == "pot" and not bool(br["pot"]):
					continue
				var rect2: Rect2 = br["rect"]
				var cost: float = absf(rect2.get_center().x - target_x) \
					+ (lowest - rect2.get_center().y) * 0.55
				if cost < best_cost:
					best_cost = cost
					aim_x = rect2.get_center().x
			break
		var want_rel: float = clampf((aim_x - target_x) / 620.0, -0.72, 0.72)
		target_x -= want_rel * (paddle_w / 2.0)
	# paint detour: a useful drop (different colour, still on the wall)
	# wins unless the ball lands sooner than the drop can be caught
	var remaining: Array[int] = _colours_remaining()
	var matching_left: int = 0
	for br in bricks:
		if bool(br["alive"]) and int(br["colour"]) == ball_colour and not bool(br["pot"]):
			matching_left += 1
	# only detour for paint when the current colour is nearly spent,
	# otherwise keep working the matching bricks
	var need_paint: bool = not (ball_colour in remaining) or matching_left <= 3
	if not need_paint:
		drag(Vector2(clampf(target_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0), py),
			Vector2.ZERO)
		return
	for d in drops:
		var dc: int = int(d["colour"])
		if dc == ball_colour or not (dc in remaining):
			continue
		var dp: Vector2 = d["p"]
		var t_drop: float = (py - dp.y) / 310.0
		if t_drop < -0.1 or t_drop > 1.6:
			continue
		if ball_imminent and not need_paint:
			continue
		if t_hit < t_drop - 0.25 and not need_paint:
			continue
		target_x = dp.x
		break
	drag(Vector2(clampf(target_x, paddle_w / 2.0 + 8.0, W() - paddle_w / 2.0 - 8.0), py),
		Vector2.ZERO)

# Menu motif (extracted verbatim from core draw_menu_art, "rainbowbrick" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# rainbow over a colour-brick wall with a paint-pot brick,
	# falling paint drop, glossy ball and palette paddle
	var rbs_cols: Array[Color] = [Color(0.92, 0.28, 0.32),
		Color(0.98, 0.80, 0.20), Color(0.30, 0.82, 0.42),
		Color(0.28, 0.55, 0.98), Color(0.66, 0.40, 0.92)]
	for rbs_k in 5:
		c.draw_arc(center + Vector2(0, 52), 158.0 - float(rbs_k) * 24.0,
			PI, TAU, 44, Color(rbs_cols[rbs_k], 0.30), 20.0, true)
	# easel legs
	c.draw_line(center + Vector2(-152, -104), center + Vector2(-168, 132),
		Color(0.45, 0.30, 0.17, 0.8), 13.0, true)
	c.draw_line(center + Vector2(152, -104), center + Vector2(168, 132),
		Color(0.45, 0.30, 0.17, 0.8), 13.0, true)
	# brick wall: 3 rows x 4, one white paint-pot brick
	for rbs_row in 3:
		for rbs_col in 4:
			var rbs_ci: int = (rbs_row + rbs_col) % 4
			var rbs_rect := Rect2(center + Vector2(
				-145.0 + float(rbs_col) * 74.0,
				-122.0 + float(rbs_row) * 44.0), Vector2(68, 38))
			var rbs_ctr: Vector2 = rbs_rect.get_center()
			if rbs_row == 2 and rbs_col == 2:
				rrect(c, rbs_rect, 9, Color(0.97, 0.95, 0.91),
					Color(0.35, 0.28, 0.22, 0.9), 2)
				rrect(c, Rect2(rbs_rect.position + Vector2(4, 4),
					Vector2(60, 13)), 6, rbs_cols[3])
				c.draw_circle(rbs_ctr + Vector2(0, 9), 9.0, rbs_cols[3])
				c.draw_polygon(PackedVector2Array([
					rbs_ctr + Vector2(0, -6), rbs_ctr + Vector2(7, 8),
					rbs_ctr + Vector2(-7, 8)]),
					PackedColorArray([rbs_cols[3]]))
				c.draw_circle(rbs_ctr + Vector2(-3, 6), 2.8,
					Color(1, 1, 1, 0.85))
			else:
				rrect(c, rbs_rect, 9, rbs_cols[rbs_ci],
					Color(0.16, 0.12, 0.24, 0.85), 2)
				rrect(c, Rect2(rbs_rect.position + Vector2(5, 4),
					Vector2(58, 9)), 4, Color(1, 1, 1, 0.38))
				c.draw_arc(rbs_ctr + Vector2(16, 5), 7.5, 0, TAU, 18,
					Color(1, 1, 1, 0.92), 3.0, true)
	# falling blue paint drop
	var rbs_drop: Vector2 = center + Vector2(-74,
		34 + sin(time_alive * 2.6) * 6.0)
	c.draw_circle(rbs_drop, 24.0, Color(rbs_cols[3], 0.25))
	c.draw_polygon(PackedVector2Array([rbs_drop + Vector2(0, -22),
		rbs_drop + Vector2(14, 5), rbs_drop + Vector2(-14, 5)]),
		PackedColorArray([rbs_cols[3]]))
	c.draw_circle(rbs_drop + Vector2(0, 7), 13.0, rbs_cols[3])
	c.draw_circle(rbs_drop + Vector2(-5, 2), 4.2, Color(1, 1, 1, 0.85))
	# glossy red ball with trail
	var rbs_ball: Vector2 = center + Vector2(44,
		52 + sin(time_alive * 3.1) * 5.0)
	for rbs_k in range(3, 0, -1):
		c.draw_circle(rbs_ball - Vector2(float(rbs_k) * 15.0,
			float(rbs_k) * 11.0), 19.0 - float(rbs_k) * 4.0,
			Color(rbs_cols[0], 0.18))
	c.draw_circle(rbs_ball, 20.0, rbs_cols[0])
	c.draw_arc(rbs_ball, 20.0, 0, TAU, 28, Color.WHITE, 3.0, true)
	c.draw_circle(rbs_ball + Vector2(-7, -7), 6.0, Color(1, 1, 1, 0.9))
	c.draw_arc(rbs_ball + Vector2(4, 5), 7.0, 0, TAU, 18,
		Color(1, 1, 1, 0.95), 3.0, true)
	# palette paddle with paint blobs and a loaded brush
	var rbs_pal := Rect2(center + Vector2(-108, 104), Vector2(216, 32))
	rrect(c, rbs_pal, 16, Color(0.78, 0.58, 0.36),
		Color(1, 1, 1, 0.55), 2)
	rrect(c, Rect2(rbs_pal.position + Vector2(8, 4), Vector2(200, 9)), 4,
		Color(1, 1, 1, 0.30))
	for rbs_k in 4:
		var rbs_bx: float = rbs_pal.position.x + 34.0 + float(rbs_k) * 49.0
		var rbs_br: float = 13.0 if rbs_k == 0 else 10.0
		c.draw_circle(Vector2(rbs_bx, rbs_pal.position.y + 20), rbs_br,
			rbs_cols[rbs_k])
		c.draw_circle(Vector2(rbs_bx - 3, rbs_pal.position.y + 16), 3.5,
			Color(1, 1, 1, 0.85))
		if rbs_k == 0:
			c.draw_arc(Vector2(rbs_bx, rbs_pal.position.y + 20),
				rbs_br + 4.0, 0, TAU, 24, Color.WHITE, 3.0, true)
	var rbs_brush_a: Vector2 = center + Vector2(-92, 132)
	var rbs_brush_b: Vector2 = center + Vector2(-128, 76)
	c.draw_line(rbs_brush_a, rbs_brush_b, Color(0.55, 0.38, 0.22), 9.0, true)
	c.draw_line(rbs_brush_b, rbs_brush_b + Vector2(-8, -18),
		Color(0.80, 0.82, 0.88), 11.0, true)
	c.draw_polygon(PackedVector2Array([rbs_brush_b + Vector2(-13, -16),
		rbs_brush_b + Vector2(-1, -20), rbs_brush_b + Vector2(-11, -40)]),
		PackedColorArray([rbs_cols[0]]))
