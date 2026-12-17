# Lantern Festival Match — swap-adjacent match-3 under festival strings.
# Matched lanterns light the cells they sat on; when every cell in a row
# has been lit, sky lanterns launch and clear a whole random column.
# Launch the level's sky lanterns and reach the score target in time.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 8
const TYPES := 5
const MAX_LAUNCH_PER_MOVE := 4

var grid: Array = []          # grid[y][x] = lantern type, -1 empty
var lit: Array = []           # lit[y][x] = cell has glowed this row cycle
var cell: float = 88.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 28
var target_score: int = 3500
var launch_goal: int = 3
var launched: int = 0
var busy: float = 0.0
var fall_off: Dictionary = {} # "x,y" -> pixel offset animating to 0
var sky: Array = []           # rising sky lanterns {p: Vector2, t: float, c: Color}
var flash_col: int = -1       # column just cleared by a launch, for the flash
var flash_t: float = 0.0
var lantern_cols: Array[Color] = [
	Color(0.94, 0.26, 0.24), Color(1.0, 0.76, 0.30), Color(0.98, 0.48, 0.62),
	Color(0.30, 0.85, 0.62), Color(0.42, 0.66, 1.0)]
var lantern_names := ["Crimson", "Gold", "Blossom", "Jade", "Sky"]

func game_config() -> Dictionary:
	return {
		"title": "Lantern Festival Match",
		"subtitle": "Light every row. Launch the sky lanterns.",
		"howto": "Swap neighbouring lanterns to line up 3 or more of a kind. Tap a lantern then a neighbour, or drag across.\n\nMatched lanterns light the cells they sat on — lit cells keep a warm glow. When every cell in a row has been lit, that row launches sky lanterns into the night, and the launch clears a whole random column for bonus points. The row then goes dark, ready to light again.\n\nLaunch the level's sky lanterns and reach the score target before your moves run out. Cascades multiply your score, so aim matches at rows that are nearly lit!",
		"hint": "Swap lanterns — light a whole row to launch",
		"motif": "lantern",
		"has_levels": true,
		"bg_top": Color(0.063, 0.055, 0.200), "bg_bot": Color(0.169, 0.078, 0.314),
		"accent": Color(1.0, 0.761, 0.302), "accent2": Color(1.0, 0.353, 0.302),
		"panel": Color(0.114, 0.090, 0.282, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 104.0) / COLS, (H() - 560.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0 - 12.0, 302.0)

func reset_game() -> void:
	_layout()
	moves_left = 24 + mini(level, 6)
	target_score = 4000 + mini(level, 4) * 1100  # cap 8400: 10600 in 30 moves sat at the bot median (9575-18045), above human reach (Pass 10)
	launch_goal = 3 + mini(level / 2, 5)
	launched = 0
	selected = Vector2i(-1, -1)
	busy = 0.0
	flash_col = -1
	flash_t = 0.0
	fall_off.clear()
	sky.clear()
	lit.clear()
	for y in ROWS:
		var lrow: Array = []
		for x in COLS:
			lrow.append(false)
		lit.append(lrow)
	_fill_board()

func _rand_type_avoid(x: int, y: int) -> int:
	for tries in 24:
		var t := rng.randi_range(0, TYPES - 1)
		if x >= 2 and grid[y][x - 1] == t and grid[y][x - 2] == t:
			continue
		if y >= 2 and grid[y - 1][x] == t and grid[y - 2][x] == t:
			continue
		return t
	return rng.randi_range(0, TYPES - 1)

func _fill_board() -> void:
	grid.clear()
	for y in ROWS:
		var row: Array = []
		for x in COLS:
			row.append(0)
		grid.append(row)
	for y in ROWS:
		for x in COLS:
			grid[y][x] = _rand_type_avoid(x, y)
	if not _has_move():
		_fill_board()

func _find_matches() -> Dictionary:
	var matched := {}
	for y in ROWS:
		var run := 1
		for x in range(1, COLS + 1):
			if x < COLS and grid[y][x] == grid[y][x - 1] and grid[y][x] >= 0:
				run += 1
			else:
				if run >= 3 and grid[y][x - 1] >= 0:
					for k in range(x - run, x):
						matched[Vector2i(k, y)] = run
				run = 1
	for x in COLS:
		var run := 1
		for y in range(1, ROWS + 1):
			if y < ROWS and grid[y][x] == grid[y - 1][x] and grid[y][x] >= 0:
				run += 1
			else:
				if run >= 3 and grid[y - 1][x] >= 0:
					for k in range(y - run, y):
						matched[Vector2i(x, k)] = maxi(int(matched.get(Vector2i(x, k), 0)), run)
				run = 1
	return matched

func _swap_cells(a: Vector2i, b: Vector2i) -> void:
	var t: int = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = t

func _has_move() -> bool:
	for y in ROWS:
		for x in COLS:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= COLS or ny >= ROWS:
					continue
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				var ok := not _find_matches().is_empty()
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				if ok:
					return true
	return false

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _center(cpos: Vector2i) -> Vector2:
	return origin + Vector2((cpos.x + 0.5) * cell, (cpos.y + 0.5) * cell)

func _row_lit_count(y: int) -> int:
	var n := 0
	for x in COLS:
		if lit[y][x]:
			n += 1
	return n

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0:
		return
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		return
	if selected.x < 0:
		selected = cpos
		sfx("tap", 1.15)
		return
	if cpos == selected:
		selected = Vector2i(-1, -1)
		return
	if absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)
	else:
		selected = cpos
		sfx("tap", 1.15)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0 or selected.x < 0:
		return
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func release(_pos: Vector2) -> void:
	pass

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	_swap_cells(a, b)
	var matched := _find_matches()
	if matched.is_empty():
		_swap_cells(a, b)
		sfx("fail", 1.3)
		buzz(18)
		return
	moves_left -= 1
	sfx("select")
	_resolve(matched, b)

# Light the given cells; returns how many rows just became fully lit.
# A completed row goes dark again so it can be lit for another launch.
func _light_cells(cells: Array) -> int:
	for p in cells:
		var pp: Vector2i = p
		lit[pp.y][pp.x] = true
	var completed := 0
	for y in ROWS:
		if _row_lit_count(y) >= COLS:
			completed += 1
			for x in COLS:
				lit[y][x] = false
			burst(Vector2(origin.x + cell * COLS / 2.0, origin.y + (y + 0.5) * cell),
				Color(1.0, 0.82, 0.40), 22, 300.0)
	return completed

func _launch_sky_lanterns(from_row: int) -> void:
	for i in 5:
		var sx := origin.x + cell * (0.6 + float(i) * 1.45) + rng.randf_range(-14.0, 14.0)
		var sy := origin.y + (from_row + 0.5) * cell
		sky.append({"p": Vector2(sx, sy), "t": rng.randf_range(0.0, 0.35),
			"c": lantern_cols[rng.randi_range(0, TYPES - 1)],
			"drift": rng.randf_range(-26.0, 26.0)})

# A launch clears one random column for bonus points, then collapse.
# Cleared cells do not light up: only matches light rows, so launches
# are earned by matching, never chained for free by a previous launch.
func _clear_random_column(cascade: int) -> int:
	var col := rng.randi_range(0, COLS - 1)
	flash_col = col
	flash_t = 0.55
	var gained := 200
	for y in ROWS:
		var t: int = grid[y][col]
		if t >= 0:
			gained += 35 * mini(cascade, 3)
			burst(_center(Vector2i(col, y)), lantern_cols[t], 8, 240.0)
			grid[y][col] = -1
	launched += 1
	add_score(gained, Vector2(origin.x + (col + 0.5) * cell, origin.y - 40.0),
		Color(1.0, 0.85, 0.45))
	popup(Vector2(W() / 2.0, origin.y - 92.0), "Sky lanterns away! ★", accent())
	sfx("levelup", 1.15)
	buzz(40)
	do_shake(5.0)
	return 0

func _resolve(matched: Dictionary, focus: Vector2i) -> void:
	busy = 0.30
	var cascade := 0
	var current := matched
	var launches_done := 0
	var pending_launches := 0
	var pending_row := 0
	while not current.is_empty() or pending_launches > 0:
		cascade += 1
		if not current.is_empty():
			var cells: Array = []
			var gained := 0
			for key in current.keys():
				var p: Vector2i = key
				var t: int = grid[p.y][p.x]
				if t >= 0:
					gained += 25 * mini(cascade, 4)
					if int(current[key]) >= 4:
						gained += 40
					burst(_center(p), lantern_cols[t], 7, 210.0)
					grid[p.y][p.x] = -1
					cells.append(p)
			if gained > 0:
				add_score(gained, _center(focus) if focus.x >= 0 else Vector2(W() / 2.0, 240.0))
			sfx("pop", 0.95 + cascade * 0.12)
			if cascade >= 3:
				popup(Vector2(W() / 2.0, origin.y - 56.0), "Cascade x%d!" % cascade, accent())
			var done_rows := _light_cells(cells)
			if done_rows > 0 and launches_done + pending_launches < MAX_LAUNCH_PER_MOVE:
				pending_launches += done_rows
				var first_cell: Vector2i = cells[0] if cells.size() > 0 else Vector2i.ZERO
				pending_row = first_cell.y
			_collapse()
		if pending_launches > 0 and launches_done < MAX_LAUNCH_PER_MOVE:
			pending_launches -= 1
			launches_done += 1
			_launch_sky_lanterns(pending_row)
			var chained := _clear_random_column(cascade)
			if chained > 0 and launches_done + pending_launches < MAX_LAUNCH_PER_MOVE:
				pending_launches += chained
			_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	if not _has_move():
		popup(Vector2(W() / 2.0, origin.y - 56.0), "No swaps — restringing!", accent())
		_fill_board()
	_check_end()

func _collapse() -> void:
	for x in COLS:
		var write := ROWS - 1
		for y in range(ROWS - 1, -1, -1):
			if grid[y][x] >= 0:
				if write != y:
					grid[write][x] = grid[y][x]
					fall_off["%d,%d" % [x, write]] = float(write - y) * cell
					grid[y][x] = -1
				write -= 1
		var spawn := 0
		while write >= 0:
			spawn += 1
			grid[write][x] = rng.randi_range(0, TYPES - 1)
			fall_off["%d,%d" % [x, write]] = float(spawn + 1) * cell
			write -= 1

func _check_end() -> void:
	if launched >= launch_goal and score >= target_score:
		game_over(true, "%d sky lanterns launched over the festival. Score %d!" % [launched, score])
	elif moves_left <= 0:
		if launched >= launch_goal:
			game_over(false, "Lanterns launched, but score %d missed the %d target." % [score, target_score])
		elif score >= target_score:
			game_over(false, "Score reached, but only %d of %d sky lanterns launched. Light whole rows!" % [launched, launch_goal])
		else:
			game_over(false, "The festival winds down: %d of %d lanterns launched, score %d of %d." % [launched, launch_goal, score, target_score])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	flash_t = maxf(0.0, flash_t - delta)
	var done: Array = []
	for k in fall_off.keys():
		fall_off[k] = maxf(0.0, float(fall_off[k]) - delta * cell * 7.5)
		if float(fall_off[k]) <= 0.0:
			done.append(k)
	for k in done:
		fall_off.erase(k)
	var i := sky.size() - 1
	while i >= 0:
		var s: Dictionary = sky[i]
		s["t"] = float(s["t"]) + delta
		var p: Vector2 = s["p"]
		p.y -= delta * (150.0 + float(s["t"]) * 60.0)
		p.x += (float(s["drift"]) + sin(time_alive * 2.0 + float(i)) * 18.0) * delta
		s["p"] = p
		if p.y < -70.0:
			sky.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Level %d" % level

func _draw_lantern(c: Control, center: Vector2, t: int, r: float, sway: float) -> void:
	var colr: Color = lantern_cols[t]
	var ctr := center + Vector2(sway, 0.0)
	# hanging string + caps
	c.draw_line(ctr + Vector2(0, -r * 1.45), ctr + Vector2(0, -r * 0.92), Color(1, 0.9, 0.7, 0.65), 3.0, true)
	rrect(c, Rect2(ctr + Vector2(-r * 0.42, -r * 1.02), Vector2(r * 0.84, r * 0.24)), 5,
		Color(0.45, 0.28, 0.14), Color(1, 0.9, 0.7, 0.7), 2)
	rrect(c, Rect2(ctr + Vector2(-r * 0.42, r * 0.80), Vector2(r * 0.84, r * 0.24)), 5,
		Color(0.45, 0.28, 0.14), Color(1, 0.9, 0.7, 0.7), 2)
	# body shape differs per type so colour is never the only cue
	match t:
		0: # crimson round
			c.draw_circle(ctr, r * 0.92, colr)
			c.draw_arc(ctr, r * 0.92, 0, TAU, 36, Color(1, 1, 1, 0.45), 2.5, true)
			for k in [-0.55, 0.0, 0.55]:
				c.draw_arc(ctr + Vector2(k * r, 0), r * 0.92 * sqrt(1.0 - k * k),
					-PI / 2.0, PI / 2.0, 20, Color(0, 0, 0, 0.18), 2.5, true)
			dtext(c, "●", ctr, int(r * 0.9), Color(1, 0.92, 0.75))
		1: # gold oval
			var pts := PackedVector2Array()
			for k in 24:
				var a := float(k) / 24.0 * TAU
				pts.append(ctr + Vector2(cos(a) * r * 0.72, sin(a) * r * 0.98))
			c.draw_polygon(pts, PackedColorArray([colr]))
			var outline := PackedVector2Array(pts)
			outline.append(pts[0])
			c.draw_polyline(outline, Color(1, 1, 1, 0.5), 2.5, true)
			c.draw_polygon(star_points(ctr, r * 0.44, r * 0.20), PackedColorArray([Color(0.55, 0.30, 0.08)]))
		2: # blossom diamond
			var pts2 := PackedVector2Array([ctr + Vector2(0, -r * 1.0), ctr + Vector2(r * 0.82, 0),
				ctr + Vector2(0, r * 1.0), ctr + Vector2(-r * 0.82, 0)])
			c.draw_polygon(pts2, PackedColorArray([colr]))
			var outline2 := PackedVector2Array(pts2)
			outline2.append(pts2[0])
			c.draw_polyline(outline2, Color(1, 1, 1, 0.5), 2.5, true)
			c.draw_polygon(heart_points(ctr + Vector2(0, -r * 0.06), r * 0.42),
				PackedColorArray([Color(1, 0.94, 0.90)]))
		3: # jade hexagon
			var pts3 := PackedVector2Array()
			for k in 6:
				var a2 := float(k) * TAU / 6.0 + PI / 6.0
				pts3.append(ctr + Vector2(cos(a2), sin(a2)) * r * 0.95)
			c.draw_polygon(pts3, PackedColorArray([colr]))
			var outline3 := PackedVector2Array(pts3)
			outline3.append(pts3[0])
			c.draw_polyline(outline3, Color(1, 1, 1, 0.5), 2.5, true)
			dtext(c, "★", ctr, int(r * 0.95), Color(0.06, 0.35, 0.24))
		_: # sky teardrop
			var pts4 := PackedVector2Array()
			for k in 24:
				var a3 := float(k) / 24.0 * TAU
				var rr := r * (0.70 + 0.34 * sin(a3))
				pts4.append(ctr + Vector2(cos(a3) * rr * 0.86, -sin(a3) * rr))
			c.draw_polygon(pts4, PackedColorArray([colr]))
			var outline4 := PackedVector2Array(pts4)
			outline4.append(pts4[0])
			c.draw_polyline(outline4, Color(1, 1, 1, 0.5), 2.5, true)
			c.draw_circle(ctr + Vector2(0, r * 0.16), r * 0.30, Color(0.92, 0.97, 1.0))
			c.draw_circle(ctr + Vector2(r * 0.16, r * 0.04), r * 0.25, colr)
	# warm core glow + tassel
	c.draw_circle(ctr + Vector2(-r * 0.30, -r * 0.36), r * 0.20, Color(1, 1, 1, 0.45))
	c.draw_line(ctr + Vector2(0, r * 1.04), ctr + Vector2(sway * 0.6, r * 1.38), accent(), 4.0, true)
	c.draw_circle(ctr + Vector2(sway * 0.6, r * 1.42), r * 0.13, accent())

func _draw_sky_lantern(c: Control, p: Vector2, colr: Color, s: float) -> void:
	c.draw_circle(p, s * 1.55, Color(colr, 0.20))
	var pts := PackedVector2Array([p + Vector2(-s * 0.72, s * 0.85), p + Vector2(-s * 0.95, -s * 0.25),
		p + Vector2(-s * 0.55, -s * 0.95), p + Vector2(s * 0.55, -s * 0.95),
		p + Vector2(s * 0.95, -s * 0.25), p + Vector2(s * 0.72, s * 0.85)])
	c.draw_polygon(pts, PackedColorArray([colr.lightened(0.10)]))
	var outline := PackedVector2Array(pts)
	outline.append(pts[0])
	c.draw_polyline(outline, Color(1, 0.95, 0.80, 0.8), 2.5, true)
	c.draw_circle(p + Vector2(0, s * 0.55), s * 0.30, Color(1.0, 0.85, 0.45))
	c.draw_circle(p + Vector2(0, s * 0.62), s * 0.16, Color(1.0, 0.98, 0.88))

func _draw_festival_backdrop(c: Control) -> void:
	var w := W()
	var h := H()
	# moon
	c.draw_circle(Vector2(w - 92.0, 168.0), 44.0, Color(1.0, 0.94, 0.78, 0.92))
	c.draw_circle(Vector2(w - 108.0, 154.0), 38.0, Color(0.10, 0.08, 0.28))
	# strings of small lanterns sagging across the top
	for strand in 2:
		var y0 := 100.0 + strand * 38.0
		var sag := 26.0 + strand * 6.0
		var prev := Vector2(-10.0, y0)
		for k in range(1, 25):
			var t := float(k) / 24.0
			var p := Vector2(-10.0 + t * (w + 20.0), y0 + sin(t * PI) * sag)
			c.draw_line(prev, p, Color(1, 0.9, 0.7, 0.35), 2.5, true)
			prev = p
		for k in 7:
			var t2 := (float(k) + 0.5) / 7.0
			var p2 := Vector2(-10.0 + t2 * (w + 20.0),
				y0 + sin(t2 * PI) * sag + 16.0 + sin(time_alive * 2.0 + k * 1.7 + strand) * 3.0)
			var colr: Color = lantern_cols[(k + strand * 2) % TYPES]
			c.draw_circle(p2, 17.0, Color(colr, 0.28))
			c.draw_circle(p2, 11.0, colr)
			c.draw_circle(p2 + Vector2(-4, -4), 4.0, Color(1, 1, 1, 0.6))
	# rooftop + festival gate silhouettes along the bottom
	var base := h - 6.0
	var sil := Color(0.05, 0.04, 0.14, 0.95)
	c.draw_polygon(PackedVector2Array([Vector2(0, base), Vector2(0, base - 74),
		Vector2(120, base - 118), Vector2(240, base - 74), Vector2(240, base)]),
		PackedColorArray([sil]))
	c.draw_polygon(PackedVector2Array([Vector2(w - 250, base), Vector2(w - 250, base - 66),
		Vector2(w - 125, base - 108), Vector2(w, base - 66), Vector2(w, base)]),
		PackedColorArray([sil]))
	var gx := w / 2.0
	rrect(c, Rect2(gx - 96, base - 128, 192, 20), 8, Color(0.42, 0.12, 0.14, 0.95))
	rrect(c, Rect2(gx - 78, base - 96, 156, 14), 6, Color(0.42, 0.12, 0.14, 0.95))
	rrect(c, Rect2(gx - 84, base - 128, 18, 128), 6, Color(0.36, 0.10, 0.12, 0.95))
	rrect(c, Rect2(gx + 66, base - 128, 18, 128), 6, Color(0.36, 0.10, 0.12, 0.95))
	for k in 5:
		var wx := gx - 64.0 + k * 32.0
		c.draw_circle(Vector2(wx, base - 74.0 + sin(time_alive * 2.4 + k) * 2.0), 9.0,
			lantern_cols[k % TYPES])
	# crowd heads
	for k in 12:
		var hx := 26.0 + k * (w - 52.0) / 11.0
		c.draw_circle(Vector2(hx, base - 16.0 + sin(time_alive * 3.0 + k * 2.1) * 3.0), 15.0, sil)

# Patch Pass 4 viewport: scene block centred vertically on tall
# screens (oy() = half the height beyond the 1280/720 base);
# draw_game draws at +_scene_off() after the backdrop, press/drag
# subtract it, burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(0.0, oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	_layout()
	_draw_festival_backdrop(c)
	c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	# board frame
	rrect(c, Rect2(origin - Vector2(14, 14), Vector2(cell * COLS + 64, cell * ROWS + 28)), 28,
		Color(0.07, 0.05, 0.20, 0.82), Color(1, 0.85, 0.55, 0.30), 2)
	# launch flash down the cleared column
	if flash_t > 0.0 and flash_col >= 0:
		var fa := clampf(flash_t / 0.55, 0.0, 1.0) * 0.40
		rrect(c, Rect2(origin + Vector2(flash_col * cell + 2, 2), Vector2(cell - 4, cell * ROWS - 4)),
			16, Color(1.0, 0.85, 0.45, fa))
	for y in ROWS:
		for x in COLS:
			var ctr := _center(Vector2i(x, y))
			var rect := Rect2(origin + Vector2(x * cell + 3, y * cell + 3), Vector2(cell - 6, cell - 6))
			if lit[y][x]:
				var glow := 0.22 + 0.08 * sin(time_alive * 3.0 + float(x + y))
				rrect(c, rect, 15, Color(1.0, 0.72, 0.30, glow), Color(1.0, 0.82, 0.45, 0.75), 2)
				c.draw_circle(rect.position + Vector2(rect.size.x - 13, rect.size.y - 13), 6.0,
					Color(1.0, 0.88, 0.50))
			elif (x + y) % 2 == 0:
				rrect(c, rect, 15, Color(1, 1, 1, 0.055))
			if selected == Vector2i(x, y):
				var pulse := 1.0 + sin(time_alive * 7.0) * 0.05
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48 * pulse, Vector2(cell, cell) * 0.96 * pulse), 16,
					Color(1, 0.9, 0.4, 0.30), Color(1, 0.9, 0.4), 3)
			var t: int = grid[y][x]
			if t >= 0:
				var off := float(fall_off.get("%d,%d" % [x, y], 0.0))
				var sway := sin(time_alive * 2.2 + float(x * 3 + y * 5)) * 2.5
				_draw_lantern(c, ctr - Vector2(0, off), t, cell * 0.36, sway)
		# row glow meter: one pip per lit cell, in the right gutter
		var mx := origin.x + cell * COLS + 16.0
		var my := origin.y + y * cell + 8.0
		var lit_n := _row_lit_count(y)
		for k in COLS:
			var pip_y := my + float(k) * (cell - 16.0) / float(COLS - 1)
			if k < lit_n:
				c.draw_circle(Vector2(mx, pip_y), 7.0, Color(1.0, 0.80, 0.40))
			else:
				c.draw_circle(Vector2(mx, pip_y), 5.0, Color(1, 1, 1, 0.22))
		if lit_n >= COLS - 1:
			c.draw_arc(Vector2(mx, origin.y + (y + 0.5) * cell), 15.0, 0, TAU, 24,
				Color(1.0, 0.85, 0.45, 0.7 + 0.3 * sin(time_alive * 6.0)), 3.0, true)
	dtext(c, "Glow", Vector2(origin.x + cell * COLS + 16.0, origin.y + cell * ROWS + 36.0), 26, accent())
	# rising sky lanterns above everything
	for s in sky:
		var d: Dictionary = s
		var p: Vector2 = d["p"]
		var colr: Color = d["c"]
		_draw_sky_lantern(c, p, colr, 25.0)
	# goal card last: falling/rising lanterns pass behind it, never over its text
	# goal card
	rrect(c, Rect2(28, 196, W() - 56, 92), 26, panel_col(), Color(1, 1, 1, 0.22), 2)
	_draw_sky_lantern(c, Vector2(84, 242), accent(), 30.0)
	dtext(c, "Launch %d / %d sky lanterns" % [launched, launch_goal], Vector2(W() / 2.0 + 26, 228), 32, ink())
	dtext(c, "Target %d" % target_score, Vector2(W() / 2.0 - 96, 266), 28, Color(1, 1, 1, 0.85), false)
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 122, 266), 30,
		Color(1, 0.6, 0.55) if moves_left <= 5 else accent())
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	if i % 6 != 0 or busy > 0.0:
		return
	# Greedy bot: prefer swaps matching many lanterns, lighting new cells,
	# and especially finishing a nearly-lit row so launches happen.
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -1
	for y in ROWS:
		for x in COLS:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= COLS or ny >= ROWS:
					continue
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				var matched := _find_matches()
				_swap_cells(Vector2i(x, y), Vector2i(nx, ny))
				if matched.is_empty():
					continue
				var value := matched.size() * 10
				var rows_touched := {}
				for key in matched.keys():
					var p: Vector2i = key
					if not lit[p.y][p.x]:
						value += 6
					rows_touched[p.y] = true
				for ry in rows_touched.keys():
					var row_i: int = ry
					value += _row_lit_count(row_i) * 4
				if value > best_value:
					best_value = value
					best_a = Vector2i(x, y)
					best_b = Vector2i(nx, ny)
	if best_a.x >= 0:
		press(_scene_off() + (_center(best_a)))
		press(_scene_off() + (_center(best_b)))

# Menu motif (extracted verbatim from core draw_menu_art, "lantern" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# sagging string of festival lanterns over a big round lantern,
	# with two sky lanterns rising at the sides
	var strand_prev := center + Vector2(-112, -88)
	for k in range(1, 17):
		var st := float(k) / 16.0
		var sp := center + Vector2(-112 + st * 224.0, -88.0 + sin(st * PI) * 30.0)
		c.draw_line(strand_prev, sp, Color(1, 0.9, 0.7, 0.55), 3.0, true)
		strand_prev = sp
	var mini_cols: Array[Color] = [accent2(), accent(), Color(0.98, 0.48, 0.62),
		Color(0.30, 0.85, 0.62), Color(0.42, 0.66, 1.0)]
	for k in 5:
		var mt := (float(k) + 0.5) / 5.0
		var mp := center + Vector2(-112 + mt * 224.0,
			-88.0 + sin(mt * PI) * 30.0 + 24.0 + sin(time_alive * 2.4 + k * 1.6) * 3.0)
		c.draw_circle(mp, 21.0, Color(mini_cols[k], 0.28))
		c.draw_circle(mp, 14.0, mini_cols[k])
		c.draw_circle(mp + Vector2(-5, -5), 5.0, Color(1, 1, 1, 0.6))
		c.draw_line(mp + Vector2(0, -14), mp + Vector2(0, -24), Color(1, 0.9, 0.7, 0.7), 3.0, true)
	var big := center + Vector2(0, 26)
	c.draw_circle(big, 76.0, Color(accent2(), 0.22))
	c.draw_circle(big, 58.0, accent2())
	c.draw_arc(big, 58.0, 0, TAU, 44, Color(1, 1, 1, 0.55), 3.0, true)
	for k in [-0.58, -0.29, 0.0, 0.29, 0.58]:
		var rib_h := 58.0 * sqrt(1.0 - k * k)
		c.draw_arc(big + Vector2(k * 58.0, 0), rib_h, -PI / 2.0, PI / 2.0, 24,
			Color(0, 0, 0, 0.20), 3.0, true)
	rrect(c, Rect2(big + Vector2(-26, -70), Vector2(52, 16)), 6,
		Color(0.45, 0.28, 0.14), Color(1, 0.9, 0.7, 0.8), 2)
	rrect(c, Rect2(big + Vector2(-26, 54), Vector2(52, 16)), 6,
		Color(0.45, 0.28, 0.14), Color(1, 0.9, 0.7, 0.8), 2)
	c.draw_line(big + Vector2(0, -70), big + Vector2(0, -92), Color(1, 0.9, 0.7, 0.8), 3.0, true)
	dtext(c, "★", big + Vector2(0, 2), 54, Color(1, 0.92, 0.70))
	c.draw_circle(big + Vector2(-22, -26), 13.0, Color(1, 1, 1, 0.40))
	var tassel_x := sin(time_alive * 2.6) * 6.0
	c.draw_line(big + Vector2(0, 70), big + Vector2(tassel_x, 102), accent(), 5.0, true)
	c.draw_circle(big + Vector2(tassel_x, 106), 8.0, accent())
	for spec in [[-92.0, 58.0, accent()], [92.0, 30.0, Color(1, 0.62, 0.40)]]:
		var sky_p := center + Vector2(float(spec[0]),
			float(spec[1]) + sin(time_alive * 1.8 + float(spec[0])) * 6.0)
		var sky_c: Color = spec[2]
		c.draw_circle(sky_p, 34.0, Color(sky_c, 0.22))
		var sky_pts := PackedVector2Array([sky_p + Vector2(-17, 20), sky_p + Vector2(-22, -6),
			sky_p + Vector2(-13, -23), sky_p + Vector2(13, -23),
			sky_p + Vector2(22, -6), sky_p + Vector2(17, 20)])
		c.draw_polygon(sky_pts, PackedColorArray([sky_c.lightened(0.22)]))
		c.draw_circle(sky_p + Vector2(0, 12), 7.0, Color(1.0, 0.88, 0.50))
	c.draw_polygon(star_points(center + Vector2(-96, -34), 17, 8),
		PackedColorArray([Color(1, 0.90, 0.55)]))
	c.draw_polygon(star_points(center + Vector2(98, -52), 14, 7),
		PackedColorArray([Color(1, 1, 1, 0.9)]))
