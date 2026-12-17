# Desert Oasis Gems — match-3 against rising sand.
# Swap neighbouring gems to match 3+, but the desert fights back:
# the bottom row starts buried under sand and the row above dusted,
# and after every third move the sand rises — the lowest exposed
# gem in every column gains a layer (dusted, then buried). Buried
# gems cannot swap or match. Matches next to buried sand dig it
# away and reveal the gem underneath; matches of 4+ dig diagonally
# too. Glowing oasis gems hide under the sand — dig one out, then
# match it before the sand buries it again to collect it. Collect the goal number
# of oasis gems before your moves run out or the sand reaches the
# top of the board.
extends "res://scripts/core.gd"

const COLS := 7
const ROWS := 8
const SAND_EVERY := 3      # sand rises after every 3rd move

var grid: Array = []       # grid[y][x] = gem type, -1 empty
var sand: Array = []       # sand[y][x] = 0 clear, 1 dusted, 2 buried
var oasis: Array = []      # oasis[y][x] = glowing oasis gem flag
var types: int = 5
var cell: float = 84.0
var origin := Vector2.ZERO
var selected := Vector2i(-1, -1)
var moves_left: int = 24
var moves_made: int = 0
var collected: int = 0
var goal: int = 5
var phase: String = "idle" # idle / settle
var phase_t: float = 0.0
var ended: bool = false
var fall_off: Dictionary = {}
var move_dug: int = 0
var move_oasis: int = 0
var move_revealed: int = 0
var gem_cols: Array[Color] = [
	Color(0.95, 0.30, 0.38), Color(0.30, 0.62, 0.98),
	Color(0.30, 0.88, 0.52), Color(0.99, 0.72, 0.24),
	Color(0.72, 0.48, 0.98), Color(0.96, 0.92, 0.85)]
var gem_names := ["Ruby", "Sapphire", "Emerald", "Amber", "Amethyst", "Pearl"]

func game_config() -> Dictionary:
	return {
		"title": "Desert Oasis Gems",
		"subtitle": "Dig the gems out of the sand.",
		"howto": "Swap neighbouring gems to line up 3 or more of a kind. Glowing oasis gems are hidden under the sand — dig one out, then match it before the sand buries it again to collect it. Collect the goal number before your moves run out.\n\nThe desert fights back: the lowest rows start buried and dusted (deeper from level 2), and after every third move the sand rises, adding a layer to the lowest exposed gem in every column. Dusted gems still play, but buried gems cannot swap or match — and if the sand reaches the top row, the oasis is lost.\n\nMatches next to buried sand dig it away and reveal the gem underneath, and matches of 4 or more dig diagonally too. Keep digging near the glowing spots, and never let a column climb unwatched!",
		"hint": "Match beside sand to dig",
		"motif": "desertoasisgems",
		"has_levels": true,
		"bg_top": Color(0.16, 0.09, 0.05), "bg_bot": Color(0.35, 0.18, 0.07),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.25, 0.90, 0.80),
		"panel": Color(0.24, 0.14, 0.07, 0.94),
	}

func _layout() -> void:
	cell = minf((W() - 110.0) / COLS, (H() - 470.0) / ROWS)
	origin = Vector2((W() - cell * COLS) / 2.0, 292.0)

func reset_game() -> void:
	_layout()
	# Patch 13: six types made cap levels near-unwinnable
	# (greedy-bot probe 0/48 wins); five types, goal cap 5
	# and more moves give bot wins 29-54% across levels.
	types = 5
	moves_left = 32 + mini(level, 4) * 2
	moves_made = 0
	collected = 0
	goal = 3 + mini(level, 2)
	selected = Vector2i(-1, -1)
	phase = "idle"
	phase_t = 0.0
	ended = false
	fall_off.clear()
	_fill_board()
	# the desert already holds the lowest rows
	for x in COLS:
		sand[ROWS - 1][x] = 2
		sand[ROWS - 2][x] = 1
	if level >= 2:
		# deeper starting drifts: the top row can bury in time
		for x in COLS:
			sand[ROWS - 2][x] = 2
			sand[ROWS - 3][x] = 1
	_ensure_oasis()

func _rand_type_avoid(x: int, y: int) -> int:
	for tries in 24:
		var t := rng.randi_range(0, types - 1)
		if x >= 2 and int(grid[y][x - 1]) == t and int(grid[y][x - 2]) == t:
			continue
		if y >= 2 and int(grid[y - 1][x]) == t and int(grid[y - 2][x]) == t:
			continue
		return t
	return rng.randi_range(0, types - 1)

func _fill_board() -> void:
	for attempt in 80:
		grid.clear()
		sand.clear()
		oasis.clear()
		for y in ROWS:
			var row: Array = []
			var srow: Array = []
			var orow: Array = []
			for x in COLS:
				row.append(0)
				srow.append(0)
				orow.append(false)
			grid.append(row)
			sand.append(srow)
			oasis.append(orow)
		for y in ROWS:
			for x in COLS:
				grid[y][x] = _rand_type_avoid(x, y)
		if _has_move():
			break

func _buried(x: int, y: int) -> bool:
	return int(sand[y][x]) >= 2

func _find_matches() -> Dictionary:
	var matched := {}
	for y in ROWS:
		var run := 1
		for x in range(1, COLS + 1):
			if x < COLS and int(grid[y][x]) >= 0 and not _buried(x, y) \
					and int(grid[y][x]) == int(grid[y][x - 1]) \
					and not _buried(x - 1, y):
				run += 1
			else:
				if run >= 3 and int(grid[y][x - 1]) >= 0 \
						and not _buried(x - 1, y):
					for k in range(x - run, x):
						matched[Vector2i(k, y)] = run
				run = 1
	for x in COLS:
		var run2 := 1
		for y in range(1, ROWS + 1):
			if y < ROWS and int(grid[y][x]) >= 0 and not _buried(x, y) \
					and int(grid[y][x]) == int(grid[y - 1][x]) \
					and not _buried(x, y - 1):
				run2 += 1
			else:
				if run2 >= 3 and int(grid[y - 1][x]) >= 0 \
						and not _buried(x, y - 1):
					for k in range(y - run2, y):
						matched[Vector2i(x, k)] = maxi(
							int(matched.get(Vector2i(x, k), 0)), run2)
				run2 = 1
	return matched

func _swap_cells(a: Vector2i, b: Vector2i) -> void:
	var t: int = grid[a.y][a.x]
	grid[a.y][a.x] = grid[b.y][b.x]
	grid[b.y][b.x] = t
	var o: bool = oasis[a.y][a.x]
	oasis[a.y][a.x] = oasis[b.y][b.x]
	oasis[b.y][b.x] = o

func _legal_swaps() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if _buried(x, y):
				continue
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var dv: Vector2i = d
				var nx: int = x + dv.x
				var ny: int = y + dv.y
				if nx < COLS and ny < ROWS and not _buried(nx, ny):
					out.append([Vector2i(x, y), Vector2i(nx, ny)])
	return out

func _has_move() -> bool:
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_cells(a, b)
		var ok := not _find_matches().is_empty()
		_swap_cells(a, b)
		if ok:
			return true
	return false

func _reshuffle() -> void:
	var spots: Array = []
	var tiles: Array = []
	for y in ROWS:
		for x in COLS:
			if not _buried(x, y):
				spots.append(Vector2i(x, y))
				tiles.append(int(grid[y][x]))
	for attempt in 300:
		tiles.shuffle()
		for i in spots.size():
			var p: Vector2i = spots[i]
			grid[p.y][p.x] = int(tiles[i])
		if _find_matches().is_empty() and _has_move():
			return
	for p2 in spots:
		var pp: Vector2i = p2
		grid[pp.y][pp.x] = _rand_type_avoid(pp.x, pp.y)

# Keep enough glowing oasis gems in play to finish the level,
# preferring to hide them under buried sand.
func _ensure_oasis() -> void:
	var onboard := 0
	for y in ROWS:
		for x in COLS:
			if bool(oasis[y][x]):
				onboard += 1
	var want := mini(goal - collected, 3)
	var guard := 0
	while onboard < want and guard < 60:
		guard += 1
		var buried_spots: Array = []
		var dusted_spots: Array = []
		var clear_spots: Array = []
		for y in ROWS:
			for x in COLS:
				if bool(oasis[y][x]):
					continue
				if _buried(x, y):
					buried_spots.append(Vector2i(x, y))
				elif int(sand[y][x]) == 1:
					dusted_spots.append(Vector2i(x, y))
				else:
					clear_spots.append(Vector2i(x, y))
		var pool: Array = buried_spots
		if pool.is_empty():
			pool = dusted_spots
		if pool.is_empty():
			pool = clear_spots
		if pool.is_empty():
			return
		var p: Vector2i = pool[rng.randi_range(0, pool.size() - 1)]
		oasis[p.y][p.x] = true
		onboard += 1

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _center(cpos: Vector2i) -> Vector2:
	return origin + Vector2((cpos.x + 0.5) * cell, (cpos.y + 0.5) * cell)

func press(pos: Vector2) -> void:
	if phase != "idle":
		return
	_layout()
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		return
	if _buried(cpos.x, cpos.y):
		sfx("fail", 0.8)
		buzz(15)
		return
	if selected.x < 0:
		selected = cpos
		sfx("tap", 1.1)
		return
	if cpos == selected:
		selected = Vector2i(-1, -1)
		return
	if absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)
	else:
		selected = cpos
		sfx("tap", 1.1)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if phase != "idle" or selected.x < 0:
		return
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and not _buried(cpos.x, cpos.y) \
			and absi(cpos.x - selected.x) + absi(cpos.y - selected.y) == 1:
		_try_swap(selected, cpos)
		selected = Vector2i(-1, -1)

func _try_swap(a: Vector2i, b: Vector2i) -> void:
	_swap_cells(a, b)
	var matched := _find_matches()
	if matched.is_empty():
		_swap_cells(a, b)
		sfx("fail", 1.3)
		buzz(18)
		return
	moves_left -= 1
	moves_made += 1
	move_dug = 0
	move_oasis = 0
	move_revealed = 0
	sfx("select")
	_resolve(matched, b)
	var below := origin.y + cell * ROWS
	if move_dug > 0:
		popup(Vector2(W() / 2, below + 54),
			"Dug out %d buried gem%s!" % [move_dug,
			"s" if move_dug > 1 else ""], Color(1.0, 0.85, 0.55))
	if move_oasis > 0:
		popup(Vector2(W() / 2, below + 116),
			"Oasis gem collected! %d/%d" % [collected, goal], accent2())
	elif move_revealed > 0:
		popup(Vector2(W() / 2, below + 116),
			"Oasis gem revealed - match it!", accent2())
	phase = "settle"
	phase_t = 0.45

# Resolve matches and cascades. Every buried cell touching a match
# is dug clear (diagonals too on a 4+ match); oasis gems are
# collected by matching them once revealed.
func _resolve(matched: Dictionary, focus: Vector2i) -> void:
	var cascade := 0
	var current := matched
	while not current.is_empty():
		cascade += 1
		var big := false
		for key in current.keys():
			if int(current[key]) >= 4:
				big = true
		# dig first, so revealed gems can join the next cascade
		var dig_set := {}
		var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0),
			Vector2i(0, 1), Vector2i(0, -1)]
		if big:
			dirs.append_array([Vector2i(1, 1), Vector2i(1, -1),
				Vector2i(-1, 1), Vector2i(-1, -1)])
		for key2 in current.keys():
			var p: Vector2i = key2
			for d in dirs:
				var dv: Vector2i = d
				var nx: int = p.x + dv.x
				var ny: int = p.y + dv.y
				if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS \
						and _buried(nx, ny):
					dig_set[Vector2i(nx, ny)] = true
		for key3 in dig_set.keys():
			var dp: Vector2i = key3
			sand[dp.y][dp.x] = 0
			move_dug += 1
			burst(_center(dp), Color(0.92, 0.76, 0.48), 14, 230.0)
			add_score(25, _center(dp) + Vector2(0, -30),
				Color(1.0, 0.88, 0.60))
			if bool(oasis[dp.y][dp.x]):
				# revealed, not collected: match it before it reburies
				move_revealed += 1
				burst(_center(dp), accent2(), 22, 300.0)
		if not dig_set.is_empty():
			sfx("hit", 0.85)
			buzz(24)
		var gained := 0
		for key4 in current.keys():
			var mp: Vector2i = key4
			var t: int = grid[mp.y][mp.x]
			if t < 0:
				continue
			gained += 20 * mini(cascade, 3)
			if int(current[key4]) >= 4:
				gained += 60
			burst(_center(mp), gem_cols[t], 8, 220.0)
			if bool(oasis[mp.y][mp.x]):
				oasis[mp.y][mp.x] = false
				collected += 1
				move_oasis += 1
				burst(_center(mp), accent2(), 22, 300.0)
				add_score(150, _center(mp) + Vector2(0, -62), accent2())
			grid[mp.y][mp.x] = -1
		add_score(gained, _center(focus) + Vector2(0, -36) if focus.x >= 0
			else Vector2(W() / 2, origin.y + cell * ROWS - 24))
		sfx("pop", 0.9 + cascade * 0.14)
		_collapse()
		current = _find_matches()
		focus = Vector2i(-1, -1)
	if cascade >= 2 and move_dug == 0 and move_oasis == 0:
		popup(Vector2(W() / 2, origin.y + cell * ROWS + 54),
			"Cascade x%d!" % cascade, accent())

# Gems fall within each exposed segment of a column; buried gems
# stay put and act as the floor of the segment above them.
func _collapse() -> void:
	for x in COLS:
		var y := ROWS - 1
		while y >= 0:
			if _buried(x, y):
				y -= 1
				continue
			var seg_bot := y
			while y >= 0 and not _buried(x, y):
				y -= 1
			var seg_top := y + 1
			var kept_types: Array = []
			var kept_oasis: Array = []
			for sy in range(seg_bot, seg_top - 1, -1):
				if int(grid[sy][x]) >= 0:
					kept_types.append(int(grid[sy][x]))
					kept_oasis.append(bool(oasis[sy][x]))
			var write := seg_bot
			for i in kept_types.size():
				grid[write][x] = int(kept_types[i])
				oasis[write][x] = bool(kept_oasis[i])
				write -= 1
			var spawn := 0
			while write >= seg_top:
				spawn += 1
				grid[write][x] = _rand_type_avoid(x, write)
				oasis[write][x] = false
				fall_off["%d,%d" % [x, write]] = minf(
					float(spawn + 1), 1.6) * cell
				write -= 1

# The sand rises: the lowest exposed gem in every column gains a
# layer. Dusted gems bury; clear gems dust over as a warning.
func _sand_rise() -> void:
	var buried_now := 0
	for x in COLS:
		for y in range(ROWS - 1, -1, -1):
			if not _buried(x, y):
				sand[y][x] = int(sand[y][x]) + 1
				burst(_center(Vector2i(x, y)) + Vector2(0, cell * 0.3),
					Color(0.92, 0.76, 0.48), 6, 160.0)
				if _buried(x, y):
					buried_now += 1
				break
	sfx("bounce", 0.65)
	buzz(30)
	do_shake(4.0)
	var shown := (1 if move_dug > 0 else 0) \
		+ (1 if move_oasis > 0 or move_revealed > 0 else 0)
	if buried_now > 0 and shown < 2:
		# anchor clear of this move's dig / oasis popups
		var anchor := 54.0 if shown == 0 else 116.0
		popup(Vector2(W() / 2, origin.y + cell * ROWS + anchor),
			"The sand rises - %d buried!" % buried_now,
			Color(1.0, 0.72, 0.45))

func _buried_count() -> int:
	var n := 0
	for y in ROWS:
		for x in COLS:
			if _buried(x, y):
				n += 1
	return n

func _after_move() -> void:
	phase = "idle"
	if collected >= goal:
		_check_end()
		return
	if moves_made % SAND_EVERY == 0:
		_sand_rise()
	_ensure_oasis()
	if not _has_move() and not ended:
		if move_oasis == 0:
			popup(Vector2(W() / 2, origin.y + cell * ROWS + 116),
				"No moves - reshuffling!", accent())
		_reshuffle()
	_check_end()

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if collected >= goal:
		ended = true
		if moves_left > 0:
			add_score(moves_left * 40,
				Vector2(W() / 2, origin.y + cell * ROWS + 54), accent())
		game_over(true, "The oasis is yours! %d oasis gems collected with %d moves to spare."
			% [collected, moves_left])
		return
	var sand_topped := false
	for x in COLS:
		if _buried(x, 0):
			sand_topped = true
	if sand_topped:
		ended = true
		game_over(false, "The sand reached the top and swallowed the oasis. You collected %d of %d oasis gems - dig beside the glowing spots sooner."
			% [collected, goal])
	elif moves_left <= 0:
		ended = true
		game_over(false, "Out of moves. You collected %d of %d oasis gems - matches beside buried sand dig it away."
			% [collected, goal])

func tick_game(delta: float) -> void:
	var done: Array = []
	for k in fall_off.keys():
		fall_off[k] = maxf(0.0, float(fall_off[k]) - delta * cell * 9.0)
		if float(fall_off[k]) <= 0.0:
			done.append(k)
	for k2 in done:
		fall_off.erase(k2)
	if phase == "settle" and not ended:
		phase_t -= delta
		if phase_t <= 0.0:
			_after_move()

func hud_text() -> String:
	return "Lv%d Oasis %d/%d" % [level, collected, goal]

func _draw_gem(c: Control, ctr: Vector2, r: float, t: int) -> void:
	var colr: Color = gem_cols[t]
	match t:
		0: # ruby diamond
			c.draw_polygon(PackedVector2Array([ctr + Vector2(0, -r),
				ctr + Vector2(r * 0.78, 0), ctr + Vector2(0, r),
				ctr + Vector2(-r * 0.78, 0)]), PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([ctr + Vector2(0, -r),
				ctr + Vector2(r * 0.42, -r * 0.1), ctr + Vector2(0, r * 0.4),
				ctr + Vector2(-r * 0.42, -r * 0.1)]),
				PackedColorArray([colr.lightened(0.30)]))
		1: # sapphire droplet
			c.draw_circle(ctr + Vector2(0, r * 0.28), r * 0.72, colr)
			c.draw_polygon(PackedVector2Array([ctr + Vector2(0, -r),
				ctr + Vector2(r * 0.55, r * 0.45),
				ctr + Vector2(-r * 0.55, r * 0.45)]),
				PackedColorArray([colr]))
			c.draw_circle(ctr + Vector2(-r * 0.28, r * 0.05), r * 0.22,
				colr.lightened(0.35))
		2: # emerald hexagon
			var pts := PackedVector2Array()
			for i in 6:
				var a := float(i) * TAU / 6.0 + PI / 6.0
				pts.append(ctr + Vector2(cos(a), sin(a)) * r)
			c.draw_polygon(pts, PackedColorArray([colr]))
			var pts2 := PackedVector2Array()
			for i in 6:
				var a2 := float(i) * TAU / 6.0 + PI / 6.0
				pts2.append(ctr + Vector2(cos(a2), sin(a2)) * r * 0.55)
			c.draw_polygon(pts2, PackedColorArray([colr.lightened(0.28)]))
		3: # amber sun
			for i in 8:
				var a := float(i) * TAU / 8.0
				c.draw_line(ctr + Vector2(cos(a), sin(a)) * r * 0.72,
					ctr + Vector2(cos(a), sin(a)) * r, colr, 6.0, true)
			c.draw_circle(ctr, r * 0.70, colr)
			c.draw_circle(ctr, r * 0.42, colr.lightened(0.32))
		4: # amethyst triangle
			c.draw_polygon(PackedVector2Array([ctr + Vector2(0, -r),
				ctr + Vector2(r * 0.88, r * 0.78),
				ctr + Vector2(-r * 0.88, r * 0.78)]),
				PackedColorArray([colr]))
			c.draw_polygon(PackedVector2Array([ctr + Vector2(0, -r * 0.45),
				ctr + Vector2(r * 0.45, r * 0.78),
				ctr + Vector2(-r * 0.45, r * 0.78)]),
				PackedColorArray([colr.lightened(0.28)]))
		_: # pearl star
			c.draw_polygon(star_points(ctr, r, r * 0.48),
				PackedColorArray([colr]))
			c.draw_circle(ctr, r * 0.30, Color(0.85, 0.78, 0.68))
	c.draw_circle(ctr + Vector2(-r * 0.32, -r * 0.38), r * 0.13,
		Color(1, 1, 1, 0.65))

func _draw_sand_cell(c: Control, x: int, y: int) -> void:
	var rect := Rect2(origin + Vector2(x * cell + 3, y * cell + 3),
		Vector2(cell - 6, cell - 6))
	var ctr := _center(Vector2i(x, y))
	if int(sand[y][x]) == 1:
		# dusted: a warning mound creeping up the gem
		var mound := PackedVector2Array()
		for i in 13:
			var fx := float(i) / 12.0
			mound.append(Vector2(rect.position.x + fx * rect.size.x,
				rect.position.y + rect.size.y
				- (0.30 + 0.14 * sin(fx * PI + float(x))) * rect.size.y))
		mound.append(rect.position + rect.size)
		mound.append(Vector2(rect.position.x,
			rect.position.y + rect.size.y))
		c.draw_polygon(mound, PackedColorArray([Color(0.92, 0.74, 0.44, 0.88)]))
		return
	# buried: full dune with a faint gem silhouette under it
	rrect(c, rect, 14, Color(0.88, 0.68, 0.38),
		Color(0.62, 0.44, 0.20), 2)
	var dune := PackedVector2Array()
	for i in 13:
		var fx2 := float(i) / 12.0
		dune.append(Vector2(rect.position.x + fx2 * rect.size.x,
			rect.position.y + (0.34 - 0.16 * sin(fx2 * PI
			+ float(x * 2 + y))) * rect.size.y))
	dune.append(Vector2(rect.position.x + rect.size.x, rect.position.y))
	dune.append(rect.position)
	c.draw_polygon(dune, PackedColorArray([Color(0.96, 0.79, 0.50)]))
	for i in 5:
		var sx := rect.position.x + fmod(float((x * 37 + y * 53 + i * 29) % 70),
			rect.size.x - 12.0) + 6.0
		var sy := rect.position.y + fmod(float((x * 17 + y * 41 + i * 23) % 60),
			rect.size.y - 14.0) + 8.0
		c.draw_circle(Vector2(sx, sy), 2.6, Color(0.70, 0.50, 0.24, 0.8))
	var t: int = grid[y][x]
	if t >= 0:
		_draw_gem(c, ctr + Vector2(0, 4), cell * 0.30, t)
		rrect(c, rect, 14, Color(0.88, 0.68, 0.38, 0.55))
	if bool(oasis[y][x]):
		var glow := 0.45 + sin(time_alive * 4.0 + float(x)) * 0.25
		c.draw_circle(ctr, cell * 0.34, Color(accent2(), glow * 0.55))
		c.draw_polygon(star_points(ctr, cell * 0.20, cell * 0.09),
			PackedColorArray([Color(accent2(), 0.95)]))

func draw_game(c: Control) -> void:
	_layout()
	# oasis card: goal progress + moves + sand countdown
	rrect(c, Rect2(28, 96, W() - 56, 168), 26, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	c.draw_circle(Vector2(90, 180), 44.0, Color(accent2(), 0.30))
	_draw_gem(c, Vector2(90, 180), 34.0, 2)
	c.draw_arc(Vector2(90, 180), 46.0, 0, TAU, 36, accent2(), 4.0, true)
	dtext(c, "Collect oasis gems", Vector2(W() / 2 - 40, 138), 33, ink())
	var frac := clampf(float(collected) / float(goal), 0.0, 1.0)
	rrect(c, Rect2(164, 164, W() - 380, 26), 13, Color(0, 0, 0, 0.45))
	if frac > 0.0:
		rrect(c, Rect2(164, 164, (W() - 380) * frac, 26), 13, accent2())
	dtext(c, "%d / %d oasis gems" % [collected, goal],
		Vector2(W() / 2 - 16, 222), 29, accent2())
	dtext(c, "Moves %d" % moves_left, Vector2(W() - 118, 122), 29,
		Color(1, 0.6, 0.55) if moves_left <= 5 else ink())
	var sand_in := SAND_EVERY - (moves_made % SAND_EVERY)
	dtext(c, "Sand in %d" % sand_in, Vector2(W() - 118, 172), 27,
		Color(1.0, 0.72, 0.45) if sand_in == 1 else Color(1, 1, 1, 0.85))
	dtext(c, "Buried %d" % _buried_count(), Vector2(W() - 118, 220), 27,
		Color.WHITE)
	# the board: shaded pit walls around sandy tiles
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.20, 0.12, 0.06, 0.95), Color(0.95, 0.72, 0.38, 0.55), 3)
	for y in ROWS:
		for x in COLS:
			var ctr := _center(Vector2i(x, y))
			var tile_rect := Rect2(origin + Vector2(x * cell + 3, y * cell + 3),
				Vector2(cell - 6, cell - 6))
			rrect(c, tile_rect, 14,
				Color(0.34, 0.22, 0.12) if (x + y) % 2 == 0
				else Color(0.29, 0.18, 0.10),
				Color(1, 1, 1, 0.08), 1)
			if selected == Vector2i(x, y):
				var sp := 1.0 + sin(time_alive * 7.0) * 0.05
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.48 * sp,
					Vector2(cell, cell) * 0.96 * sp), 16,
					Color(1, 0.9, 0.4, 0.30), Color(1, 0.9, 0.4), 3)
			var t: int = grid[y][x]
			if t >= 0 and not _buried(x, y):
				var draw_ctr := ctr - Vector2(0,
					float(fall_off.get("%d,%d" % [x, y], 0.0)))
				if draw_ctr.y >= origin.y + cell * 0.30:
					_draw_gem(c, draw_ctr, cell * 0.36, t)
					if bool(oasis[y][x]):
						c.draw_arc(draw_ctr, cell * 0.44, 0, TAU, 36,
							Color(accent2(), 0.9), 4.0, true)
						c.draw_polygon(star_points(
							draw_ctr + Vector2(cell * 0.34, -cell * 0.34),
							10.0, 4.5), PackedColorArray([accent2()]))
			if int(sand[y][x]) > 0:
				_draw_sand_cell(c, x, y)
	var hint := "Match beside sand to dig"
	if sand_in == 1:
		hint = "Sand rises after this move!"
	elif moves_left <= 5:
		hint = "Few moves - dig the glow!"
	dtext(c, hint, Vector2(W() / 2, origin.y + cell * ROWS + 166), 27,
		Color.WHITE, false)

func selftest_step(i: int) -> void:
	if i % 18 != 0 or phase != "idle":
		return
	# bot: value swaps by match size, digging (buried neighbours of
	# the match) and oasis gems above all, so it excavates like a
	# human chasing the glow instead of matching at the surface
	var best_a := Vector2i(-1, -1)
	var best_b := Vector2i(-1, -1)
	var best_value := -100000
	for pair in _legal_swaps():
		var a: Vector2i = pair[0]
		var b: Vector2i = pair[1]
		_swap_cells(a, b)
		var matched := _find_matches()
		var value := 0
		if not matched.is_empty():
			var dig_seen := {}
			for key in matched.keys():
				var p: Vector2i = key
				value += 30
				if int(matched[key]) >= 4:
					value += 45
				if bool(oasis[p.y][p.x]):
					value += 1000  # collect revealed oasis first
				for d in [Vector2i(1, 0), Vector2i(-1, 0),
						Vector2i(0, 1), Vector2i(0, -1)]:
					var dv: Vector2i = d
					var nx: int = p.x + dv.x
					var ny: int = p.y + dv.y
					if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS \
							and _buried(nx, ny) \
							and not dig_seen.has(Vector2i(nx, ny)):
						dig_seen[Vector2i(nx, ny)] = true
						value += 70
						if bool(oasis[ny][nx]):
							value += 100
			# prefer digging low, where the sand is deepest
			value += b.y * 2
		_swap_cells(a, b)
		if not matched.is_empty() and value > best_value:
			best_value = value
			best_a = a
			best_b = b
	if best_a.x >= 0:
		press(_center(best_a))
		press(_center(best_b))

# Menu motif (extracted verbatim from core draw_menu_art, "desertoasisgems" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 18
	# oasis panel: sunset dunes, a teal pool, palms, and
	# gems half-buried in the foreground sand
	var deo_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, deo_panel, 30, Color(0.98, 0.62, 0.34))
	rrect(c, Rect2(center + Vector2(-196, -152),
		Vector2(392, 96)), 30, Color(0.85, 0.42, 0.30))
	var deo_sun: Vector2 = center + Vector2(-118, -88)
	c.draw_circle(deo_sun, 52.0, Color(1.0, 0.85, 0.45, 0.35))
	c.draw_circle(deo_sun, 38.0, Color(1.0, 0.88, 0.52))
	# far dune ridge
	var deo_dune := PackedVector2Array()
	for deo_k in 17:
		var deo_fx: float = float(deo_k) / 16.0
		deo_dune.append(center + Vector2(-196.0 + deo_fx * 392.0,
			-34.0 - sin(deo_fx * PI * 1.6 + 0.6) * 30.0))
	deo_dune.append(center + Vector2(188, 146))
	deo_dune.append(center + Vector2(-188, 146))
	c.draw_polygon(deo_dune, PackedColorArray([Color(0.93, 0.66, 0.36)]))
	# oasis pool
	var deo_pool: Vector2 = center + Vector2(34, 66)
	var deo_pool_pts := PackedVector2Array()
	for deo_k2 in 28:
		var deo_a: float = float(deo_k2) / 28.0 * TAU
		deo_pool_pts.append(deo_pool + Vector2(cos(deo_a) * 128.0,
			sin(deo_a) * 40.0))
	c.draw_polygon(deo_pool_pts,
		PackedColorArray([Color(0.16, 0.78, 0.74)]))
	var deo_pool2 := PackedVector2Array()
	for deo_k3 in 28:
		var deo_a2: float = float(deo_k3) / 28.0 * TAU
		deo_pool2.append(deo_pool + Vector2(cos(deo_a2) * 96.0,
			sin(deo_a2) * 28.0 - 4.0))
	c.draw_polygon(deo_pool2,
		PackedColorArray([Color(0.35, 0.92, 0.86)]))
	for deo_k4 in 3:
		var deo_rip: float = fmod(time_alive * 0.5
			+ float(deo_k4) / 3.0, 1.0)
		var deo_rip_pts := PackedVector2Array()
		for deo_k5 in 24:
			var deo_a3: float = float(deo_k5) / 24.0 * TAU
			deo_rip_pts.append(deo_pool + Vector2(
				cos(deo_a3) * (24.0 + deo_rip * 84.0),
				sin(deo_a3) * (8.0 + deo_rip * 26.0)))
		deo_rip_pts.append(deo_rip_pts[0])
		c.draw_polyline(deo_rip_pts,
			Color(1, 1, 1, 0.55 - deo_rip * 0.45), 3.0, true)
	# palms leaning over the pool
	for deo_side in [-1.0, 1.0]:
		var deo_base: Vector2 = center + Vector2(
			deo_side * 150.0, 92.0)
		var deo_top: Vector2 = deo_base + Vector2(
			-deo_side * 34.0, -118.0)
		c.draw_line(deo_base, deo_top, Color(0.42, 0.28, 0.16), 13.0, true)
		for deo_k6 in 6:
			var deo_a4: float = -PI / 2.0 \
				+ (float(deo_k6) - 2.5) * 0.52 \
				+ sin(time_alive * 1.7 + float(deo_k6)) * 0.04
			var deo_tip: Vector2 = deo_top + Vector2(
				cos(deo_a4), sin(deo_a4)) * 66.0 + Vector2(0, 30)
			c.draw_line(deo_top, deo_tip,
				Color(0.16, 0.52, 0.26), 8.0, true)
		c.draw_circle(deo_top + Vector2(-8, 10), 8.0,
			Color(0.50, 0.34, 0.18))
		c.draw_circle(deo_top + Vector2(9, 12), 8.0,
			Color(0.50, 0.34, 0.18))
	# foreground sand mound burying the gem row
	var deo_mound := PackedVector2Array()
	for deo_k7 in 17:
		var deo_fx2: float = float(deo_k7) / 16.0
		deo_mound.append(center + Vector2(-196.0 + deo_fx2 * 392.0,
			118.0 - sin(deo_fx2 * PI) * 26.0))
	deo_mound.append(center + Vector2(188, 146))
	deo_mound.append(center + Vector2(-188, 146))
	c.draw_polygon(deo_mound,
		PackedColorArray([Color(0.96, 0.78, 0.47)]))
	# half-buried gems: ruby, glowing oasis emerald, amber
	var deo_gems: Array = [
		[Vector2(-104, 104), Color(0.95, 0.30, 0.38), false],
		[Vector2(0, 92), Color(0.30, 0.88, 0.52), true],
		[Vector2(104, 104), Color(0.99, 0.72, 0.24), false]]
	for deo_g in deo_gems:
		var deo_gp: Vector2 = center + (deo_g[0] as Vector2)
		var deo_gc: Color = deo_g[1]
		if bool(deo_g[2]):
			var deo_glow: float = 0.40 \
				+ sin(time_alive * 4.0) * 0.18
			c.draw_circle(deo_gp, 52.0, Color(accent2(), deo_glow))
		c.draw_polygon(PackedVector2Array([
			deo_gp + Vector2(0, -40), deo_gp + Vector2(31, 0),
			deo_gp + Vector2(0, 40), deo_gp + Vector2(-31, 0)]),
			PackedColorArray([deo_gc]))
		c.draw_polygon(PackedVector2Array([
			deo_gp + Vector2(0, -40), deo_gp + Vector2(17, -4),
			deo_gp + Vector2(0, 16), deo_gp + Vector2(-17, -4)]),
			PackedColorArray([deo_gc.lightened(0.30)]))
		c.draw_circle(deo_gp + Vector2(-12, -16), 5.0,
			Color(1, 1, 1, 0.75))
		if bool(deo_g[2]):
			c.draw_arc(deo_gp, 48.0, 0, TAU, 40,
				Color(accent2(), 0.95), 5.0, true)
			c.draw_polygon(star_points(
				deo_gp + Vector2(40, -40), 13.0, 5.5),
				PackedColorArray([accent2()]))
	# sand lip over the buried gem bases
	var deo_lip := PackedVector2Array()
	for deo_k8 in 17:
		var deo_fx3: float = float(deo_k8) / 16.0
		deo_lip.append(center + Vector2(-196.0 + deo_fx3 * 392.0,
			132.0 - sin(deo_fx3 * PI * 2.0) * 7.0))
	deo_lip.append(center + Vector2(188, 146))
	deo_lip.append(center + Vector2(-188, 146))
	c.draw_polygon(deo_lip,
		PackedColorArray([Color(0.90, 0.68, 0.38)]))
	rrect(c, deo_panel, 30, Color(0, 0, 0, 0),
		Color(0.45, 0.26, 0.10), 8)
