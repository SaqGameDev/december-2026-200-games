# Aurora Serpent Sky — landscape snake under the northern lights. Three
# coloured aurora bands cross the sky; flying through a band recolours the
# serpent, and only stars of your current colour can be eaten. Wrong-colour
# stars burn tail segments. Eat the goal before dawn breaks.
extends "res://scripts/core.gd"

const COLS := 26
const ROWS := 12
# band colour per row range: violet rows 1-2, emerald 5-6, rose 9-10
const BAND_TOP := [5, 1, 9]          # top row of each colour's band
var band_cols: Array[Color] = [
	Color(0.18, 0.95, 0.42),         # 0 emerald
	Color(0.72, 0.38, 1.00),         # 1 violet
	Color(1.00, 0.38, 0.55)]         # 2 rose
var band_names: Array[String] = ["EMERALD", "VIOLET", "ROSE"]

var snake: Array[Vector2i] = []
var dir := Vector2i(1, 0)
var dir_queue: Array[Vector2i] = []
var colour: int = 0
var stars: Array = []                # {p: Vector2i, col: int}, 3 per colour
var cell: float = 43.0
var origin := Vector2.ZERO
var step_timer: float = 0.0
var step_interval: float = 0.122
var eaten: int = 0
var goal: int = 9
var time_left: float = 90.0
var time_total: float = 90.0
var dawn_warned: bool = false
var chain: int = 0
var chain_timer: float = 0.0
var burn_cooldown: float = 0.0
var burn_flash: float = 0.0
var swipe_start := Vector2.ZERO
var bot_target := Vector2i(-1, -1)

func game_config() -> Dictionary:
	return {
		"title": "Aurora Serpent Sky",
		"subtitle": "Cross the lights. Eat only your colour.",
		"howto": "Swipe (or tap a side of the sky) to steer the sky serpent.\n\nThree aurora bands cross the sky — emerald, violet and rose. Flying through a band changes your colour to match it.\n\nOnly stars of your current colour can be eaten; they glow with a white ring. Flying through a wrong-colour star burns two tail segments, so change colour first. There are always three stars of every colour in the sky.\n\nEat the goal number of stars before dawn. Walls and your own tail end the flight. Higher levels: faster serpent, shorter night, more stars.",
		"hint": "Swipe — match the star colour!",
		"motif": "auroraserpent",
		"has_levels": true,
		"bg_top": Color(0.04, 0.08, 0.22), "bg_bot": Color(0.10, 0.16, 0.38),
		"accent": Color(0.18, 0.95, 0.42), "accent2": Color(0.72, 0.38, 1.00),
		"panel": Color(0.05, 0.09, 0.24, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 160.0) / COLS, (H() - 190.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 110.0 + oy())  # Patch Pass 4 viewport

func _band_of_row(y: int) -> int:
	for ci in 3:
		if y >= BAND_TOP[ci] and y <= BAND_TOP[ci] + 1:
			return ci
	return -1

func reset_game() -> void:
	_layout()
	snake = [Vector2i(8, 5), Vector2i(7, 5), Vector2i(6, 5),
		Vector2i(5, 5), Vector2i(4, 5)]
	dir = Vector2i(1, 0)
	dir_queue.clear()
	colour = 0
	eaten = 0
	goal = 6 + mini(level, 10) * 2  # cap 26 (Patch 12: 30/45s dawn-timed-out bot 6/8 at cap)
	step_interval = maxf(0.075, 0.120 - level * 0.006)
	step_timer = 0.0
	time_total = maxf(50.0, 95.0 - level * 5.0)
	time_left = time_total
	dawn_warned = false
	chain = 0
	chain_timer = 0.0
	burn_cooldown = 0.0
	burn_flash = 0.0
	bot_target = Vector2i(-1, -1)
	stars.clear()
	for ci in 3:
		_spawn_star(ci)
		_spawn_star(ci)
		_spawn_star(ci)

func _spawn_star(ci: int) -> void:
	for tries in 400:
		var p := Vector2i(rng.randi_range(0, COLS - 1),
			rng.randi_range(0, ROWS - 1))
		if p in snake:
			continue
		var dist := absi(p.x - snake[0].x) + absi(p.y - snake[0].y)
		if dist < 4 or dist > 9:
			continue
		# never inside a foreign band: it could never be eaten there
		var row_band := _band_of_row(p.y)
		if row_band >= 0 and row_band != ci:
			continue
		var clash := false
		for st in stars:
			var sp: Vector2i = st["p"]
			if absi(sp.x - p.x) + absi(sp.y - p.y) < 4:
				clash = true
				break
		if clash:
			continue
		stars.append({"p": p, "col": ci})
		return
	# Patch 12 fallback: never leave a colour short of three stars
	# (the strict spacing/distance rules can all fail late-game).
	for tries in 400:
		var p2 := Vector2i(rng.randi_range(0, COLS - 1),
			rng.randi_range(0, ROWS - 1))
		if p2 in snake:
			continue
		var row_band2 := _band_of_row(p2.y)
		if row_band2 >= 0 and row_band2 != ci:
			continue
		var clash2 := false
		for st in stars:
			if (st["p"] as Vector2i) == p2:
				clash2 = true
				break
		if clash2:
			continue
		stars.append({"p": p2, "col": ci})
		return

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _set_dir(d: Vector2i) -> void:
	if d == Vector2i.ZERO:
		return
	var last: Vector2i = dir_queue[dir_queue.size() - 1] \
		if dir_queue.size() > 0 else dir
	if d == last or d == -last:
		return
	if dir_queue.size() < 2:
		dir_queue.append(d)

func press(pos: Vector2) -> void:
	swipe_start = pos
	var head := _center(snake[0])
	var delta := pos - head
	if delta.length() > 60.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))

func drag(pos: Vector2, _rel: Vector2) -> void:
	var delta := pos - swipe_start
	if delta.length() > 46.0:
		if absf(delta.x) > absf(delta.y):
			_set_dir(Vector2i(1 if delta.x > 0 else -1, 0))
		else:
			_set_dir(Vector2i(0, 1 if delta.y > 0 else -1))
		swipe_start = pos

func tick_game(delta: float) -> void:
	time_left -= delta
	chain_timer = maxf(0.0, chain_timer - delta)
	if chain_timer <= 0.0:
		chain = 0
	burn_cooldown = maxf(0.0, burn_cooldown - delta)
	burn_flash = maxf(0.0, burn_flash - delta * 2.2)
	if time_left <= 10.0 and not dawn_warned and time_left > 0.0:
		dawn_warned = true
		popup(Vector2(W() / 2, 150.0 + oy()), "DAWN SOON!", Color(1.0, 0.75, 0.40))
		sfx("fail", 1.2)
	if time_left <= 0.0:
		time_left = 0.0
		_die("Dawn broke over the Arctic sky.")
		return
	step_timer += delta
	while step_timer >= step_interval:
		step_timer -= step_interval
		_step()
		if state != ST_PLAYING:
			return

func _step() -> void:
	if dir_queue.size() > 0:
		dir = dir_queue.pop_front()
	var head: Vector2i = snake[0] + dir
	if head.x < 0 or head.y < 0 or head.x >= COLS or head.y >= ROWS:
		_die("You flew beyond the edge of the sky.")
		return
	# crossing an aurora band recolours the serpent first
	var band := _band_of_row(head.y)
	if band >= 0 and band != colour:
		colour = band
		popup(_center(head) + Vector2(0, -cell * 1.15),
			band_names[colour] + "!", band_cols[colour].lightened(0.25))
		burst(_center(head), band_cols[colour], 14, 220.0)
		sfx("select", 0.9 + colour * 0.18)
	# which star (if any) sits on the new head cell?
	var star_idx := -1
	for i in stars.size():
		if (stars[i]["p"] as Vector2i) == head:
			star_idx = i
			break
	var eating := star_idx >= 0 and int(stars[star_idx]["col"]) == colour
	var body_to_check := snake if eating else snake.slice(0, snake.size() - 1)
	if head in body_to_check:
		_die("You tangled into your own tail.")
		return
	snake.push_front(head)
	if eating:
		var star_col := int(stars[star_idx]["col"])
		stars.remove_at(star_idx)
		eaten += 1
		chain = chain + 1 if chain_timer > 0.0 else 1
		chain_timer = 4.0
		var bonus := mini((chain - 1) * 25, 100)
		add_score(100 + bonus, _center(head), band_cols[star_col].lightened(0.3))
		burst(_center(head), band_cols[star_col], 22, 300.0)
		sfx("collect", 0.95 + mini(chain, 6) * 0.05)
		buzz(18)
		if eaten >= goal:
			add_score(int(time_left) * 10, Vector2(W() / 2, 150.0 + oy()), accent())
			game_over(true, "All %d stars gathered under the aurora." % goal)
			return
		_spawn_star(star_col)
	else:
		snake.pop_back()
		if star_idx >= 0 and burn_cooldown <= 0.0:
			# wrong-colour star: it stays, your tail burns
			burn_cooldown = 1.6
			burn_flash = 1.0
			var removed := 0
			while removed < 2 and snake.size() > 4:
				snake.pop_back()
				removed += 1
			do_shake(7.0)
			buzz(60)
			sfx("hit", 0.8)
			burst(_center(head), Color(1.0, 0.45, 0.35), 18, 260.0)
			if removed > 0:
				popup(_center(head) + Vector2(0, -cell * 1.15),
					"WRONG COLOUR! -%d TAIL" % removed, Color(1.0, 0.55, 0.45))
			else:
				add_score(-40, _center(head) + Vector2(0, -cell * 0.6),
					Color(1.0, 0.55, 0.45))
				score = maxi(0, score)
				_update_hud()
				popup(_center(head) + Vector2(0, -cell * 1.6),
					"WRONG COLOUR!", Color(1.0, 0.55, 0.45))

func _die(msg: String) -> void:
	do_shake(10.0)
	burst(_center(snake[0]), band_cols[colour], 30, 320.0)
	game_over(false, msg + " Stars: %d / %d." % [eaten, goal])

func hud_text() -> String:
	return "Lv %d  •  %s  •  ★ %d/%d  •  %ds" % [
		level, band_names[colour], eaten, goal, int(ceil(time_left))]

func _glyph(c: Control, ctr: Vector2, ci: int, r: float, colr: Color) -> void:
	# shape coding so colour is never the only signal
	if ci == 0:
		c.draw_circle(ctr, r, colr)
	elif ci == 1:
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(0, -r * 1.25), ctr + Vector2(r * 1.15, r * 0.95),
			ctr + Vector2(-r * 1.15, r * 0.95)]), PackedColorArray([colr]))
	else:
		c.draw_polygon(PackedVector2Array([
			ctr + Vector2(0, -r * 1.3), ctr + Vector2(r, 0),
			ctr + Vector2(0, r * 1.3), ctr + Vector2(-r, 0)]),
			PackedColorArray([colr]))

func draw_game(c: Control) -> void:
	_layout()
	var board := Rect2(origin - Vector2(12, 12),
		Vector2(cell * COLS + 24, cell * ROWS + 24))
	# dawn bar above the board
	var frac := clampf(time_left / time_total, 0.0, 1.0)
	rrect(c, Rect2(origin.x, origin.y - 24.0, cell * COLS, 14), 7,
		Color(0.05, 0.09, 0.24, 0.85), Color(1, 1, 1, 0.20), 1)
	if frac > 0.01:
		var dawn_col := Color(0.45, 0.75, 1.0) if frac > 0.18 \
			else Color(1.0, 0.55, 0.35)
		rrect(c, Rect2(origin.x + 2, origin.y - 22.0, (cell * COLS - 4) * frac, 10), 5,
			dawn_col)
	c.draw_circle(Vector2(origin.x + cell * COLS * frac, origin.y - 17.0), 11.0,
		Color(1.0, 0.85, 0.45))
	# sky board
	rrect(c, board, 24, Color(0.04, 0.07, 0.20, 0.92),
		Color(0.55, 0.75, 1.0, 0.35), 2)
	for y in ROWS:
		for x in COLS:
			if (x + y) % 2 == 0:
				rrect(c, Rect2(origin + Vector2(x * cell + 2, y * cell + 2),
					Vector2(cell - 4, cell - 4)), 8, Color(1, 1, 1, 0.030))
	# twinkling background stars (deterministic per cell)
	for y in ROWS:
		for x in COLS:
			var hsh := (x * 37 + y * 91) % 13
			if hsh == 0:
				var tw := 0.35 + 0.30 * sin(time_alive * 2.6 + float(x + y * 3))
				c.draw_circle(origin + Vector2((x + 0.30) * cell,
					(y + 0.68) * cell), 2.4, Color(1, 1, 1, tw))
	# aurora bands: wavy translucent ribbons with curtain rays
	for ci in 3:
		var top_y: float = origin.y + BAND_TOP[ci] * cell
		var band_col := band_cols[ci]
		var active := ci == colour
		var pts_top := PackedVector2Array()
		var pts_bot := PackedVector2Array()
		for k in 53:
			var fx := float(k) / 52.0
			var px := origin.x + fx * cell * COLS
			var wave := sin(fx * 9.0 + time_alive * 0.9 + ci * 2.1) * cell * 0.16
			pts_top.append(Vector2(px, top_y + wave))
			pts_bot.append(Vector2(px, top_y + cell * 2.0 + wave))
		var ribbon := PackedVector2Array(pts_top)
		for k in range(pts_bot.size() - 1, -1, -1):
			ribbon.append(pts_bot[k])
		c.draw_polygon(ribbon, PackedColorArray([
			Color(band_col, 0.30 if active else 0.17)]))
		# brighter core strip + hanging rays
		for k in 53:
			var fx := float(k) / 52.0
			var px := origin.x + fx * cell * COLS
			var wave := sin(fx * 9.0 + time_alive * 0.9 + ci * 2.1) * cell * 0.16
			var ray_a := (0.20 if active else 0.11) * \
				(0.6 + 0.4 * sin(fx * 40.0 + time_alive * 2.0 + ci))
			c.draw_line(Vector2(px, top_y + wave + 4),
				Vector2(px, top_y + cell * 2.0 + wave - 4),
				Color(band_col.lightened(0.35), ray_a), 5.0, true)
		c.draw_polyline(pts_top, Color(band_col.lightened(0.4),
			0.85 if active else 0.45), 3.5, true)
		# band name pill at the left edge
		var pill := Rect2(origin.x + 8, top_y + cell - 20, 172, 40)
		rrect(c, pill, 20, Color(0.03, 0.05, 0.14, 0.78),
			Color(band_col, 0.9 if active else 0.45), 2)
		_glyph(c, pill.position + Vector2(24, 20), ci, 7.0,
			band_col.lightened(0.3))
		dtext(c, band_names[ci], pill.position + Vector2(102, 20), 24,
			Color(1, 1, 1, 0.95 if active else 0.85))
	# snowy ridge + pines along the bottom of the sky
	var ridge := PackedVector2Array()
	for k in 27:
		var fx := float(k) / 26.0
		ridge.append(Vector2(origin.x + fx * cell * COLS,
			origin.y + cell * ROWS - 14.0
			- absf(sin(fx * 11.0)) * cell * 0.55))
	ridge.append(Vector2(origin.x + cell * COLS, origin.y + cell * ROWS))
	ridge.append(Vector2(origin.x, origin.y + cell * ROWS))
	c.draw_polygon(ridge, PackedColorArray([Color(0.10, 0.16, 0.30, 0.85)]))
	for k in 9:
		var px := origin.x + (float(k) + 0.5) / 9.0 * cell * COLS
		var py := origin.y + cell * ROWS - 16.0 \
			- absf(sin(float(k) / 9.0 * 11.0)) * cell * 0.4
		c.draw_polygon(PackedVector2Array([
			Vector2(px, py - 34), Vector2(px + 13, py),
			Vector2(px - 13, py)]),
			PackedColorArray([Color(0.05, 0.14, 0.18, 0.95)]))
	# stars: matching ones glow with a white ring, others stay dim
	for st in stars:
		var p: Vector2i = st["p"]
		var ci := int(st["col"])
		var ctr := _center(p)
		var match_col := ci == colour
		var pulse := 1.0 + sin(time_alive * 4.5 + float(p.x + p.y)) * 0.10
		var r_out := cell * (0.42 if match_col else 0.34) * pulse
		if match_col:
			c.draw_circle(ctr, r_out * 1.55, Color(band_cols[ci], 0.20))
			c.draw_arc(ctr, r_out * 1.28, 0, TAU, 36,
				Color(1, 1, 1, 0.85), 3.0, true)
		var scol := band_cols[ci]
		if not match_col:
			scol = Color(scol.darkened(0.25), 0.55)
		c.draw_polygon(star_points(ctr, r_out, r_out * 0.48,
			-PI / 2.0 + sin(time_alive * 1.8 + float(p.x)) * 0.15),
			PackedColorArray([scol]))
		_glyph(c, ctr, ci, cell * 0.11,
			Color(1, 1, 1, 0.95 if match_col else 0.55))
	# serpent (tail to head), fins along the body
	var body_col := band_cols[colour]
	if burn_flash > 0.0:
		body_col = body_col.lerp(Color(1.0, 0.40, 0.32), burn_flash * 0.65)
	for i in range(snake.size() - 1, -1, -1):
		var ctr := _center(snake[i])
		var t := float(i) / float(maxi(snake.size() - 1, 1))
		var seg_col := body_col.lerp(body_col.darkened(0.55), t)
		var r := cell * (0.47 - t * 0.17)
		if i > 0 and i % 3 == 0:
			var toward := Vector2(snake[i - 1] - snake[i])
			var side := toward.rotated(PI / 2.0)
			for s in [-1.0, 1.0]:
				c.draw_polygon(PackedVector2Array([
					ctr + toward * r * 0.5,
					ctr - toward * r * 0.7 + side * s * r * 1.5,
					ctr - toward * r * 1.1]),
					PackedColorArray([Color(seg_col.lightened(0.35), 0.55)]))
		c.draw_circle(ctr, r, seg_col)
		c.draw_circle(ctr + Vector2(-r * 0.3, -r * 0.34), r * 0.34,
			Color(1, 1, 1, 0.30))
	# head: horns, eyes, colour glyph, occasional tongue
	var head_ctr := _center(snake[0])
	var fwd := Vector2(dir)
	var sidev := fwd.rotated(PI / 2.0)
	for s in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			head_ctr - fwd * cell * 0.18 + sidev * s * cell * 0.30,
			head_ctr - fwd * cell * 0.72 + sidev * s * cell * 0.52,
			head_ctr - fwd * cell * 0.42 + sidev * s * cell * 0.10]),
			PackedColorArray([Color(0.95, 0.90, 0.75)]))
	if sin(time_alive * 3.1) > 0.72:
		var tongue_base := head_ctr + fwd * cell * 0.48
		c.draw_line(tongue_base, tongue_base + fwd * cell * 0.34,
			Color(1.0, 0.45, 0.55), 4.0, true)
		c.draw_line(tongue_base + fwd * cell * 0.34,
			tongue_base + fwd * cell * 0.48 + sidev * cell * 0.10,
			Color(1.0, 0.45, 0.55), 3.0, true)
		c.draw_line(tongue_base + fwd * cell * 0.34,
			tongue_base + fwd * cell * 0.48 - sidev * cell * 0.10,
			Color(1.0, 0.45, 0.55), 3.0, true)
	for s in [-1.0, 1.0]:
		var e: Vector2 = head_ctr + sidev * s * cell * 0.19 + fwd * cell * 0.16
		c.draw_circle(e, cell * 0.125, Color.WHITE)
		c.draw_circle(e + fwd * cell * 0.05, cell * 0.065,
			Color(0.05, 0.08, 0.16))
	_glyph(c, head_ctr - fwd * cell * 0.16, colour, cell * 0.13,
		Color(1, 1, 1, 0.92))

func selftest_step(_i: int) -> void:
	dir_queue.clear()  # bot replans every tick; never execute stale turns
	# commit to one star until eaten: switching targets wastes legs
	var target_alive := false
	for st in stars:
		if (st["p"] as Vector2i) == bot_target:
			target_alive = true
	if not target_alive:
		bot_target = Vector2i(-1, -1)
	# BFS over (cell, colour): bands recolour en route, wrong-colour stars
	# are blocked, goal is any star matching the colour on arrival.
	var head: Vector2i = snake[0]
	var blocked := {}
	for i in range(0, snake.size() - 1):
		blocked[snake[i]] = true
	var star_col_at := {}
	for st in stars:
		star_col_at[st["p"]] = int(st["col"])
	var start_key := (head.y * COLS + head.x) * 3 + colour
	var first_dir := {start_key: Vector2i.ZERO}
	var queue: Array = [[head, colour]]
	var qi := 0
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0),
		Vector2i(0, 1), Vector2i(0, -1)]
	while qi < queue.size():
		var cur: Array = queue[qi]
		qi += 1
		var pos: Vector2i = cur[0]
		var col_now: int = cur[1]
		var cur_key := (pos.y * COLS + pos.x) * 3 + col_now
		for d in dirs:
			if cur_key == start_key and d == -dir:
				continue
			var n: Vector2i = pos + d
			if n.x < 0 or n.y < 0 or n.x >= COLS or n.y >= ROWS:
				continue
			if blocked.has(n):
				continue
			var ncol := col_now
			var band := _band_of_row(n.y)
			if band >= 0:
				ncol = band
			if star_col_at.has(n) and int(star_col_at[n]) != ncol:
				continue
			var nkey := (n.y * COLS + n.x) * 3 + ncol
			if first_dir.has(nkey):
				continue
			first_dir[nkey] = d if cur_key == start_key else first_dir[cur_key]
			if star_col_at.has(n) and (bot_target.x < 0 or n == bot_target):
				bot_target = n
				_set_dir(first_dir[nkey])
				return
			queue.append([n, ncol])
	bot_target = Vector2i(-1, -1)  # unreachable: repick next tick
	# no safe route to a star: pick the move with the most open space
	var best := dir
	var best_space := -1
	for d in dirs:
		if d == -dir:
			continue
		var n: Vector2i = head + d
		if n.x < 0 or n.y < 0 or n.x >= COLS or n.y >= ROWS:
			continue
		if blocked.has(n):
			continue
		var ncol := colour
		var band := _band_of_row(n.y)
		if band >= 0:
			ncol = band
		if star_col_at.has(n) and int(star_col_at[n]) != ncol:
			continue
		var space := _flood(n, blocked)
		if space > best_space:
			best_space = space
			best = d
	_set_dir(best)

func _flood(start: Vector2i, blocked: Dictionary) -> int:
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	var qi := 0
	while qi < queue.size() and seen.size() < 140:
		var pos: Vector2i = queue[qi]
		qi += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1),
				Vector2i(0, -1)]:
			var n: Vector2i = pos + d
			if n.x < 0 or n.y < 0 or n.x >= COLS or n.y >= ROWS:
				continue
			if blocked.has(n) or seen.has(n):
				continue
			seen[n] = true
			queue.append(n)
	return seen.size()

# Menu motif (extracted verbatim from core draw_menu_art, "auroraserpent" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# night-sky panel: three aurora ribbons, the emerald
	# serpent flying between them, matching stars ringed
	var aur_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, aur_panel, 30, Color(0.04, 0.07, 0.20))
	for aur_k in 26:
		var aur_sx: float = -182.0 + fmod(float(aur_k) * 67.0, 364.0)
		var aur_sy: float = -138.0 + fmod(float(aur_k) * 43.0, 196.0)
		var aur_tw: float = 0.35 + 0.30 * sin(
			time_alive * 2.6 + float(aur_k) * 1.7)
		c.draw_circle(center + Vector2(aur_sx, aur_sy), 2.4,
			Color(1, 1, 1, aur_tw))
	# crescent moon, top right
	c.draw_circle(center + Vector2(152, -116), 26.0,
		Color(0.96, 0.94, 0.82))
	c.draw_circle(center + Vector2(166, -124), 22.0,
		Color(0.04, 0.07, 0.20))
	# aurora ribbons: violet, emerald, rose
	var aur_bands: Array = [
		[-104.0, Color(0.72, 0.38, 1.00)],
		[-30.0, Color(0.18, 0.95, 0.42)],
		[46.0, Color(1.00, 0.38, 0.55)]]
	for aur_b in aur_bands:
		var aur_by: float = aur_b[0]
		var aur_bc: Color = aur_b[1]
		var aur_top := PackedVector2Array()
		var aur_bot := PackedVector2Array()
		for aur_k in 25:
			var aur_fx: float = float(aur_k) / 24.0
			var aur_px: float = -186.0 + aur_fx * 372.0
			var aur_wave: float = sin(aur_fx * 9.0
				+ time_alive * 0.9 + aur_by * 0.05) * 7.0
			aur_top.append(center + Vector2(aur_px,
				aur_by + aur_wave))
			aur_bot.append(center + Vector2(aur_px,
				aur_by + 36.0 + aur_wave))
		var aur_ribbon := PackedVector2Array(aur_top)
		for aur_k in range(aur_bot.size() - 1, -1, -1):
			aur_ribbon.append(aur_bot[aur_k])
		c.draw_polygon(aur_ribbon,
			PackedColorArray([Color(aur_bc, 0.30)]))
		for aur_k in 25:
			var aur_fx2: float = float(aur_k) / 24.0
			var aur_px2: float = -186.0 + aur_fx2 * 372.0
			var aur_wave2: float = sin(aur_fx2 * 9.0
				+ time_alive * 0.9 + aur_by * 0.05) * 7.0
			c.draw_line(center + Vector2(aur_px2,
				aur_by + aur_wave2 + 3.0),
				center + Vector2(aur_px2,
				aur_by + 33.0 + aur_wave2),
				Color(aur_bc.lightened(0.35), 0.20), 5.0, true)
		c.draw_polyline(aur_top,
			Color(aur_bc.lightened(0.4), 0.85), 3.5, true)
	# ringed stars, one per colour
	var aur_stars: Array = [
		[Vector2(-132, -88), Color(0.72, 0.38, 1.00)],
		[Vector2(104, -14), Color(0.18, 0.95, 0.42)],
		[Vector2(138, 66), Color(1.00, 0.38, 0.55)]]
	for aur_st in aur_stars:
		var aur_sp: Vector2 = center + (aur_st[0] as Vector2)
		var aur_sc: Color = aur_st[1]
		c.draw_circle(aur_sp, 26.0, Color(aur_sc, 0.20))
		c.draw_arc(aur_sp, 21.0, 0, TAU, 32,
			Color(1, 1, 1, 0.85), 3.0, true)
		c.draw_polygon(star_points(aur_sp, 16.0, 7.5),
			PackedColorArray([aur_sc]))
		c.draw_circle(aur_sp, 4.0, Color.WHITE)
	# the emerald serpent, tail to head
	var aur_head := Vector2.ZERO
	for aur_i in range(17, -1, -1):
		var aur_t: float = float(aur_i) / 17.0
		var aur_p: Vector2 = center + Vector2(
			-152.0 + aur_t * 282.0,
			6.0 + sin(aur_t * PI * 2.0) * 34.0)
		var aur_r: float = 8.0 + aur_t * 9.0
		var aur_seg: Color = Color(0.18, 0.95, 0.42).lerp(
			Color(0.07, 0.42, 0.20), 1.0 - aur_t)
		if aur_i > 0 and aur_i % 3 == 0:
			for aur_side in [-1.0, 1.0]:
				c.draw_polygon(PackedVector2Array([
					aur_p + Vector2(6, 0),
					aur_p + Vector2(-8, aur_side * aur_r * 1.7),
					aur_p + Vector2(-13, 0)]),
					PackedColorArray([Color(
						aur_seg.lightened(0.35), 0.55)]))
		c.draw_circle(aur_p, aur_r, aur_seg)
		c.draw_circle(aur_p + Vector2(-aur_r * 0.3,
			-aur_r * 0.34), aur_r * 0.34, Color(1, 1, 1, 0.30))
		if aur_i == 17:
			aur_head = aur_p
	for aur_side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			aur_head + Vector2(-4, aur_side * 13),
			aur_head + Vector2(-30, aur_side * 23),
			aur_head + Vector2(-17, aur_side * 4)]),
			PackedColorArray([Color(0.95, 0.90, 0.75)]))
		var aur_eye: Vector2 = aur_head + Vector2(7,
			aur_side * 8)
		c.draw_circle(aur_eye, 5.5, Color.WHITE)
		c.draw_circle(aur_eye + Vector2(2, 0), 2.8,
			Color(0.05, 0.08, 0.16))
	c.draw_circle(aur_head + Vector2(-6, 0), 5.0, Color.WHITE)
	# snowy ridge and pines along the bottom
	var aur_ridge := PackedVector2Array()
	for aur_k in 15:
		var aur_fx3: float = float(aur_k) / 14.0
		aur_ridge.append(center + Vector2(-186.0 + aur_fx3 * 372.0,
			138.0 - absf(sin(aur_fx3 * 11.0)) * 26.0))
	aur_ridge.append(center + Vector2(186, 146))
	aur_ridge.append(center + Vector2(-186, 146))
	c.draw_polygon(aur_ridge,
		PackedColorArray([Color(0.10, 0.16, 0.30)]))
	for aur_k in 7:
		var aur_tx: float = -160.0 + float(aur_k) * 52.0
		var aur_ty: float = 140.0 - absf(sin(
			float(aur_k) / 7.0 * 11.0)) * 18.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(aur_tx, aur_ty - 34),
			center + Vector2(aur_tx + 13, aur_ty),
			center + Vector2(aur_tx - 13, aur_ty)]),
			PackedColorArray([Color(0.05, 0.14, 0.18)]))
	rrect(c, aur_panel, 30, Color(0, 0, 0, 0),
		Color(0.55, 0.75, 1.0), 8)
